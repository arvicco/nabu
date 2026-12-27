# frozen_string_literal: true

require "digest"
require "json"

require_relative "../script_check"
require_relative "../query/date_basis"
require_relative "../reuse_pool"
require_relative "../catalog_write_lock"

module Nabu
  module Store
    # The prepared strata of the live passages (migration 073): what
    # `export passages --stratum ...` draws its seeded sample from, so a
    # sample over a large language (Latin, eleven million passages) reads a
    # few thousand prepared rows per cell instead of every passage.
    #
    # == Fine cells
    #
    # Every live passage of a live document falls in one fine cell: its
    # source, its language (the passage's own, the document's when unset),
    # the century of the midpoint of its document's primary dated row (the
    # exported envelope: Query::DateBasis.primary_rows and .century), the
    # dominant script of its held bytes, the raw-OCR flag of its document,
    # its document's effective licence class, and the two ProofreadPage
    # flags (a document whose lowest text level is 1; on the per-page
    # sources a level-1 page). These are exactly the keys the sample's
    # strata and filters read, computed by the same code (century and
    # script below are the sample's own), so every cell the command can
    # form — any choice of strata, any --lang / --source / --exclude-source
    # / --license-class / --exclude-ocr / --exclude-unproofread — is a union
    # of fine cells, and its population is the sum of theirs.
    #
    # == The pool, and why a draw from it stays uniform
    #
    # Each passage gets a seed-independent POOL RANK: the first 60 bits of
    # sha256("pool:<urn>") — stable across rebuilds because urns are. A
    # fine cell keeps the CAP passages of lowest pool rank (all of them
    # when it holds fewer). The command, for one of its cells (a union of
    # fine cells), takes the CAP lowest pool ranks over the union. The CAP
    # lowest of a union are always among the CAP lowest of each part (the
    # bottom-k sketch merge), so this is exactly the union's own bottom-CAP
    # by pool rank: with a uniform hash, a uniformly random subset of
    # min(population, CAP) passages of the cell. From that pool the draw is
    # the existing seeded one — the quota lowest by sha256("<seed>:<urn>"),
    # an independent hash — a uniform subset of the pool, so of the cell:
    # every passage of a cell is drawn with probability quota / population,
    # and the inverse-inclusion weight the rows carry stays exact. Two
    # draws with different seeds share the one pool, so they overlap more
    # than two draws from the whole cell would (about quota² / CAP passages
    # in common rather than quota² / population); each alone is uniform.
    # A cell under CAP is held whole, and there the draw is identical to
    # the full scan's. A quota above CAP cannot be served from the pool;
    # the command then scans, and says so.
    #
    # == Staleness
    #
    # The stamps record what the build read: per source what it holds (its
    # live document and passage counts, kept at write time in
    # source_aggregates), its last replay stamp and a checksum of its
    # documents' date rows — never when it was last synced; globally the
    # code that computes the keys, and CAP. A sync whose load changed
    # anything the strata read (added, revised or withdrawn passages, a
    # metadata or licence reconcile) also drops that source's stamp
    # (source_changed!, called by the sync runner); a sync that changed
    # nothing leaves the build current. state names the sources whose
    # stamps differ; the sample reads those live and draws the rest from
    # the table (the passage sample's note). Only an absent build or
    # other code makes the table unusable.
    #
    # == Placement and cost
    #
    # Wholesale in the full rebuild (behind the century words); refresh!
    # in the incremental (on the century words' trigger) and in `rake
    # builders:passage_strata` re-reads only the sources whose stamps
    # moved — everything when the dates, the code or the cap moved, or new
    # passages appeared with no source's stamp moving. The build reads
    # every live passage's text once (the script key), source by source,
    # in forked workers (Nabu::ReusePool: cores − 1, at most 8; largest
    # sources first) with this process the one writer;
    # ScriptCheck.dominant_tag keeps the read to 4–50 microseconds a
    # passage (short lines to long scanned pages; measured on the live
    # library).
    # The pool is about 2,000 × the cells over the cap plus the smaller
    # cells whole — a few million rows, not one per passage.
    module PassageStrata
      CELLS = :passage_strata_cells
      POOL = :passage_strata
      DOCUMENTS = :passage_strata_documents
      STAMPS = :passage_strata_stamps

      # const: the pool's per-cell cap — twenty times the sample's default quota (class note), not a corpus claim
      CAP = 2_000
      # The text_nature labels that mark raw machine-read text (the sample's --exclude-ocr).
      OCR_NATURES = %w[machine-ocr uncorrected-ocr machine-htr].freeze
      # ProofreadPage level 1 — "Not proofread".
      UNPROOFREAD_LEVEL = 1
      # Sources whose passage annotation "quality" is that page's own ProofreadPage level.
      PAGE_QUALITY_SOURCES = %w[ban-wikisource].freeze
      # const: documents per batched axis read, well under SQLite's variable cap
      SLICE = 1_000
      # const: below this many passages to read, forking costs more than it saves (one process reads)
      FORK_FLOOR = 1_000_000
      # const: how long one write of the build waits on a locked catalogue (seconds) before leaving its source stale
      WRITE_WAIT_S = 600
      # const: rows per pool insert batch
      INSERT_BATCH = 10_000

      # The files whose code decides a passage's keys: an edit to any of
      # them stales the table.
      CODE_FILES = %w[store/passage_strata.rb script_check.rb query/date_basis.rb].freeze

      Summary = Data.define(:sources, :cells, :pooled, :passages, :seconds, :unwritten)
      State = Data.define(:ready, :reason, :cap, :stale)

      # A write that could not get the catalogue within its wait.
      class WriteTimeout < Nabu::Error; end

      KEY_FIELDS = %i[language century script ocr license_class unproofread_document unproofread_page].freeze

      module_function

      def available?(catalog)
        [CELLS, POOL, DOCUMENTS, STAMPS].all? { |table| catalog.table_exists?(table) }
      end

      # Wholesale re-derivation. +progress+ (callable) receives
      # (slug, passages, seconds) after each source. +workers+ forked
      # readers (ReusePool; one writer, this process) read the sources from
      # +read_path+ — the catalog's own file by default; 1, or a catalog
      # with no file, reads in-process. Every write waits for the catalogue
      # (write_window): up to +wait+ seconds per source, then that source is
      # left unwritten — still stale, never half-written — and +announce+
      # (a callable, warn by default) gets one line naming it.
      #
      # Nothing is cleared before it is replaced: each source's rows are
      # replaced in one transaction as its read arrives, the rows of
      # vanished sources and of sources that read no passage are dropped at
      # the end, and a build that reads no passage at all where the pool
      # held rows writes nothing and fails (BuilderWrite::EmptyBuild). A
      # single source with no live passage holds no strata: legitimate.
      def rebuild!(catalog:, cap: CAP, progress: nil, workers: nil, read_path: nil, wait: WRITE_WAIT_S,
                   announce: nil)
        started = clock
        unless available?(catalog)
          return Summary.new(sources: 0, cells: 0, pooled: 0, passages: 0, seconds: 0.0,
                             unwritten: [])
        end

        sources = catalog[:sources].select_map(%i[id slug])
        passages, unwritten, emptied = build_sources(catalog, sources, cap, progress, workers, read_path, wait,
                                                     announce)
        BuilderWrite.empty_build!("passage strata") if passages.zero? && !catalog[POOL].empty?
        write_window(catalog, "the emptied sources", wait) do
          (emptied + vanished_sources(catalog)).uniq.each { |source_id| clear_source(catalog, source_id) }
        end
        write_window(catalog, "the stamps", wait) { write_stamps!(catalog, cap, unwritten) }
        summary(catalog, sources.size, passages, started, unwritten)
      end

      # Re-read only what moved: the sources whose stamps differ (their
      # holdings, their replay, their documents' dates), the rows of vanished
      # sources dropped. Wholesale when nothing is built yet, or the code or
      # the cap moved.
      def refresh!(catalog:, cap: CAP, progress: nil, workers: nil, read_path: nil, wait: WRITE_WAIT_S,
                   announce: nil)
        started = clock
        unless available?(catalog)
          return Summary.new(sources: 0, cells: 0, pooled: 0, passages: 0, seconds: 0.0,
                             unwritten: [])
        end

        stored = catalog[STAMPS].to_hash(:key, :value)
        current = global_stamps(cap)
        if current.any? { |key, value| stored[key] != value }
          return rebuild!(catalog: catalog, cap: cap, progress: progress, workers: workers, read_path: read_path,
                          wait: wait, announce: announce)
        end

        now = source_stamps(catalog)
        moved = now.reject { |key, value| stored[key] == value }.keys
        gone = stored.keys.grep(/\Asource:/) - now.keys
        write_window(catalog, "the vanished sources", wait) do
          catalog.transaction do
            (moved + gone).each { |key| catalog[STAMPS].where(key: key).delete }
            gone.each { |key| clear_source(catalog, Integer(key.delete_prefix("source:"))) }
          end
        end
        ids = moved.map { |key| Integer(key.delete_prefix("source:")) }
        sources = catalog[:sources].where(id: ids).select_map(%i[id slug])
        passages, unwritten, emptied = build_sources(catalog, sources, cap, progress, workers, read_path, wait,
                                                     announce)
        write_window(catalog, "the emptied sources", wait) do
          emptied.each { |source_id| clear_source(catalog, source_id) }
        end
        write_window(catalog, "the stamps", wait) { write_stamps!(catalog, cap, unwritten) }
        summary(catalog, moved.size, passages, started, unwritten)
      end

      # Did a sync's load change what the strata read? Any added, revised
      # or withdrawn passage, or a metadata or licence reconcile (updated).
      def changes?(report)
        return false unless report

        (report.added + report.updated + report.revised + report.withdrawn + report.parse_withdrawn).positive?
      end

      # The sync seam: a load that changed the source (changes?) drops its
      # stamp, so that source alone reads stale until the next build.
      def source_changed!(catalog, source_id)
        return unless catalog.table_exists?(STAMPS)

        catalog[STAMPS].where(key: "source:#{source_id}").delete
      end

      # Whether the table can answer now: State(ready, reason, cap, stale).
      # +stale+ lists the [id, slug] of the sources that changed since the
      # build (or vanished — their rows must not be drawn): the draw reads
      # those live and the table for the rest. Not ready only when nothing is
      # built, or the code or the cap differs.
      def state(catalog)
        not_built = State.new(ready: false, reason: "the prepared strata are not built", cap: nil, stale: [])
        return not_built unless available?(catalog)

        stored = catalog[STAMPS].to_hash(:key, :value)
        cap = stored["cap"]&.to_i
        return not_built unless cap
        if stored["code"] != code_digest
          return State.new(ready: false, reason: "the prepared strata were built by other code", cap: cap, stale: [])
        end

        State.new(ready: true, reason: nil, cap: cap, stale: stale_sources(catalog, stored))
      end

      # [id, slug] of every source whose stamp differs from the build's,
      # vanished sources included (slug nil), ordered by slug.
      def stale_sources(catalog, stored)
        now = source_stamps(catalog)
        ids = now.reject { |key, value| stored[key] == value }.keys + (stored.keys.grep(/\Asource:/) - now.keys)
        ids = ids.map { |key| Integer(key.delete_prefix("source:")) }
        slugs = catalog[:sources].where(id: ids).to_hash(:id, :slug)
        ids.map { |id| [id, slugs[id]] }.sort_by { |id, slug| [slug.to_s, id] }
      end

      # One line for the builder reports.
      def report_line(summary)
        line = "passage strata #{summary.sources} sources · #{summary.passages} passages read · " \
               "#{summary.cells} cells · #{summary.pooled} pooled (#{summary.seconds.round(1)}s)"
        return line if summary.unwritten.empty?

        "#{line} · left stale, the catalogue stayed locked: #{summary.unwritten.join(', ')}"
      end

      # The seed-independent pool rank of a passage urn (class note).
      def pool_rank(urn) = Digest::SHA256.hexdigest("pool:#{urn}")[0, 15].to_i(16)

      # -- the build ---------------------------------------------------------

      # Read +sources+ ([id, slug] pairs), largest first, in forked
      # workers or in-process, and write each source's rows here as its
      # result arrives. A source that read no passage is not written: it is
      # returned among the emptied, for the caller to clear once it knows
      # the build is not empty as a whole. Returns [passages read, slugs
      # left unwritten, ids of the emptied sources].
      def build_sources(catalog, sources, cap, progress, workers, read_path, wait, announce)
        sizes = source_sizes(catalog)
        tasks = sources.sort_by { |id, _slug| [-sizes.fetch(id, 0).to_i, id] }
        path = read_path || catalog_file(catalog)
        workers ||= tasks.sum { |id, _slug| sizes.fetch(id, 0).to_i } >= FORK_FLOOR ? ReusePool.default_workers : 1
        workers = 1 unless path
        setup = ->(_index) { workers > 1 ? Store.connect(path, readonly: true) : catalog }
        work = lambda do |db, (id, slug)|
          started = clock
          [id, slug, scan_source(db, id, slug, cap), clock - started]
        end
        finish = ->(db) { db.disconnect unless db.equal?(catalog) }
        total = 0
        unwritten = []
        emptied = []
        pool = ReusePool.new(workers: workers, setup: setup, work: work, finish: finish)
        pool.map(tasks) do |id, slug, scan, seconds|
          if scan.first.empty?
            emptied << id
            next
          end

          begin
            write_window(catalog, slug, wait) { write_source(catalog, id, *scan) }
          rescue WriteTimeout => e
            (announce || ->(line) { warn(line) }).call(e.message)
            unwritten << slug
            next
          end
          passages = scan.first.values.sum
          total += passages
          progress&.call(slug, passages, seconds)
        end
        [total, unwritten, emptied]
      end

      # The sources whose rows the table holds but the catalogue no longer
      # names.
      def vanished_sources(catalog)
        known = catalog[:sources].select(:id)
        (catalog[CELLS].exclude(source_id: known).distinct.select_map(:source_id) +
          catalog[DOCUMENTS].exclude(source_id: known).distinct.select_map(:source_id)).uniq
      end

      # Run one write of the build in the catalogue's write window, retried
      # on a busy catalogue — the builders' one write step
      # (BuilderWrite.write!): every write is one transaction, so a retry
      # never finds half of it. Past +wait+ seconds (in the window's queue,
      # or against a writer outside it) it raises WriteTimeout naming
      # +what+.
      def write_window(catalog, what, wait, &)
        BuilderWrite.write!(catalog, builder: "passage strata", wait: wait, window_wait: wait, &)
      rescue CatalogWriteLock::Timeout, BuilderWrite::Locked
        raise WriteTimeout, timeout_line(what, wait)
      end

      def timeout_line(what, wait)
        "passage strata: could not write #{what} — the catalogue stayed locked for #{wait.round}s; " \
          "it stays stale until the next build"
      end

      def source_sizes(catalog)
        return {} unless catalog.table_exists?(:source_aggregates)

        catalog[:source_aggregates].to_hash(:source_id, :passages_count)
      end

      def catalog_file(catalog)
        file = catalog.opts[:database].to_s
        file.empty? || file.include?(":memory:") || !File.file?(file) ? nil : file
      end

      # One source's [cell counts, pools, document keys].
      def scan_source(catalog, source_id, slug, cap)
        documents = document_keys(catalog, source_id)
        counts = Hash.new(0)
        pools = Hash.new { |hash, key| hash[key] = [] }
        page_grain = PAGE_QUALITY_SOURCES.include?(slug)
        live_passages(catalog, source_id, page_grain).each do |row|
          doc = documents.fetch(row[:document_id])
          key = passage_key(row, doc, page_grain)
          counts[key] += 1
          offer(pools[key], [pool_rank(row[:urn]), row[:urn]], cap)
        end
        [{}.merge(counts), {}.merge(pools), documents]
      end

      # { document_id => keys } for the source's live documents.
      def document_keys(catalog, source_id)
        nature = Sequel.function(:json_extract, Sequel[:documents][:metadata_json], "$.text_nature")
        level = Sequel.function(:json_extract, Sequel[:documents][:metadata_json], "$.proofread.lowest_text_level")
        license = Sequel.function(:coalesce, Sequel[:documents][:license_override], Sequel[:sources][:license_class])
        rows = catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                                  .where(Sequel[:documents][:source_id] => source_id,
                                         Sequel[:documents][:withdrawn] => false)
                                  .select(Sequel[:documents][:id], Sequel[:documents][:language],
                                          license.as(:license_class), nature.as(:nature), level.as(:level))
                                  .all
        centuries = {}
        rows.map { |row| row[:id] }.each_slice(SLICE) do |ids|
          Query::DateBasis.primary_rows(catalog, ids).each do |id, row|
            centuries[id] = Query::DateBasis.century(row[:not_before], row[:not_after])
          end
        end
        rows.to_h do |row|
          [row[:id], { language: row[:language], license_class: row[:license_class], century: centuries[row[:id]],
                       ocr: OCR_NATURES.include?(row[:nature]), unproofread: row[:level] == UNPROOFREAD_LEVEL }]
        end
      end

      def live_passages(catalog, source_id, page_grain)
        documents = catalog[:documents].where(source_id: source_id, withdrawn: false).select(:id)
        columns = %i[urn document_id language text]
        columns << :annotations_json if page_grain
        catalog[:passages].where(document_id: documents, withdrawn: false).select(*columns)
      end

      def passage_key(row, doc, page_grain)
        page = page_grain && !doc[:unproofread] && page_quality(row[:annotations_json]) == UNPROOFREAD_LEVEL
        [row[:language] || doc[:language], doc[:century], ScriptCheck.dominant_tag(row[:text].to_s), doc[:ocr],
         doc[:license_class], doc[:unproofread], page]
      end

      def page_quality(json)
        JSON.parse(json.to_s.empty? ? "{}" : json)["quality"]
      rescue JSON::ParserError
        nil
      end

      # Keep +pool+ the +cap+ lowest [rank, urn] pairs, sorted.
      def offer(pool, entry, cap)
        return if pool.size >= cap && (entry <=> pool.last) >= 0

        at = pool.bsearch_index { |held| (held <=> entry).positive? } || pool.size
        pool.insert(at, entry)
        pool.pop if pool.size > cap
      end

      def write_source(catalog, source_id, counts, pools, documents)
        catalog.transaction do
          clear_source(catalog, source_id)
          counts.each do |key, population|
            fields = KEY_FIELDS.zip(key).to_h
            cell_id = catalog[CELLS].insert(source_id: source_id, population: population,
                                            pooled: pools[key].size, **fields)
            pools[key].each_slice(INSERT_BATCH) do |batch|
              catalog[POOL].import(%i[cell_id pool_rank urn], batch.map { |rank, urn| [cell_id, rank, urn] })
            end
          end
          documents.values.group_by { |doc| doc[:license_class] }.each do |license, docs|
            catalog[DOCUMENTS].insert(source_id: source_id, license_class: license,
                                      ocr: docs.count { |doc| doc[:ocr] },
                                      unproofread: docs.count { |doc| doc[:unproofread] })
          end
        end
      end

      def clear_source(catalog, source_id)
        cells = catalog[CELLS].where(source_id: source_id).select(:id)
        catalog[POOL].where(cell_id: cells).delete
        catalog[CELLS].where(source_id: source_id).delete
        catalog[DOCUMENTS].where(source_id: source_id).delete
      end

      # -- the stamps --------------------------------------------------------

      # The stamps of this build; a source left +unwritten+ gets none (it
      # reads stale).
      def write_stamps!(catalog, cap, unwritten = [])
        skipped = catalog[:sources].where(slug: unwritten).select_map(:id).map { |id| "source:#{id}" }
        rows = global_stamps(cap).merge(source_stamps(catalog)).except(*skipped)
        catalog.transaction do
          catalog[STAMPS].delete
          catalog[STAMPS].import(%i[key value], rows.to_a)
        end
      end

      def global_stamps(cap) = { "cap" => cap.to_s, "code" => code_digest }

      # "source:<id>" => "<live documents>|<live passages>|<last replay>|
      # <dates checksum>" for every source: what the source holds and how
      # its documents are dated, never when it was last synced — a sync
      # that changed nothing moves none of it (a changing sync drops the
      # stamp itself: source_changed!).
      def source_stamps(catalog)
        replays = if catalog.table_exists?(:derivation_stamps)
                    catalog[:derivation_stamps].to_hash(:slug,
                                                        :stamped_at)
                  else
                    {}
                  end
        counts = if catalog.table_exists?(:source_aggregates)
                   catalog[:source_aggregates].to_hash(:source_id, %i[documents_count passages_count])
                 else
                   {}
                 end
        dates = dates_checksums(catalog)
        catalog[:sources].select(:id, :slug).to_h do |row|
          held = Array(counts[row[:id]]).join("|")
          ["source:#{row[:id]}", "#{held}|#{moment(replays[row[:slug]])}|#{dates[row[:id]]}"]
        end
      end

      def moment(value) = value.respond_to?(:strftime) ? value.strftime("%Y-%m-%dT%H:%M:%S.%N") : value.to_s

      # Per source, an order-independent integer checksum of the
      # document-grain date rows the century key reads (one grouped pass,
      # about two seconds over the library's few million rows).
      def dates_checksums(catalog)
        return {} unless catalog.table_exists?(:document_axes)

        modulus = 1_000_000_007
        axes = "document_axes"
        mix = Sequel.lit("((#{axes}.document_id % #{modulus}) * 7919 + " \
                         "(coalesce(#{axes}.not_before, 0) + 4000) * 31 + " \
                         "(coalesce(#{axes}.not_after, 0) + 4000) * 131 + " \
                         "length(coalesce(#{axes}.date_class, '')) * 7 + " \
                         "length(coalesce(#{axes}.axis_source, '')) * 3) % #{modulus}")
        catalog[:document_axes].join(:documents, id: Sequel[:document_axes][:document_id])
                               .where(Sequel[:document_axes][:passage_seq_from] => nil)
                               .group(Sequel[:documents][:source_id])
                               .select(Sequel[:documents][:source_id], Sequel.function(:count).*.as(:rows),
                                       Sequel.function(:sum, mix).as(:sum))
                               .to_h { |row| [row[:source_id], "#{row[:rows]}:#{row[:sum].to_i}"] }
      end

      def code_digest
        root = File.expand_path("..", __dir__)
        Digest::SHA256.hexdigest(CODE_FILES.map { |file| File.read(File.join(root, file)) }.join("\0"))[0, 16]
      end

      def summary(catalog, sources, passages, started, unwritten)
        Summary.new(sources: sources, cells: catalog[CELLS].count, pooled: catalog[POOL].count, passages: passages,
                    seconds: clock - started, unwritten: unwritten)
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :build_sources, :source_sizes, :catalog_file, :scan_source, :document_keys,
                           :live_passages, :passage_key, :page_quality, :write_source, :clear_source,
                           :write_stamps!, :write_window, :timeout_line, :vanished_sources, :global_stamps,
                           :source_stamps, :moment, :dates_checksums, :code_digest, :summary, :clock
    end
  end
end
