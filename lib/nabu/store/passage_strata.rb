# frozen_string_literal: true

require "digest"
require "json"

require_relative "../script_check"
require_relative "../query/date_basis"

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
    # The stamps record what the build read: each source's last sync time
    # and last replay stamp, the highest passage id, a checksum of the
    # timeline's document-grain dates, the code that computes the keys, and
    # CAP. The command compares them before drawing (a few small reads and
    # one pass over the date rows); any difference — a sync of any source,
    # a replay, a new passage, a re-dated document, an edit to this code —
    # reads as stale, and the command draws by its full scan and says why.
    # Conservative by design: a sync that changed nothing still stales the
    # table until the next build.
    #
    # == Placement and cost
    #
    # Wholesale in the full rebuild (behind the century words); refresh!
    # in the incremental (on the century words' trigger) and in `rake
    # builders:passage_strata` re-reads only the sources whose stamps
    # moved — everything when the dates, the code or the cap moved, or new
    # passages appeared with no source's stamp moving. The build reads
    # every live passage's text once (the script key), source by source;
    # ScriptCheck.dominant_tag keeps that to 4–50 microseconds a passage
    # (short lines to long scanned pages; measured on the live library).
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
      # const: rows per pool insert batch
      INSERT_BATCH = 10_000

      # The files whose code decides a passage's keys: an edit to any of
      # them stales the table.
      CODE_FILES = %w[store/passage_strata.rb script_check.rb query/date_basis.rb].freeze

      Summary = Data.define(:sources, :cells, :pooled, :passages, :seconds)
      State = Data.define(:ready, :reason, :cap)

      KEY_FIELDS = %i[language century script ocr license_class unproofread_document unproofread_page].freeze

      module_function

      def available?(catalog)
        [CELLS, POOL, DOCUMENTS, STAMPS].all? { |table| catalog.table_exists?(table) }
      end

      # Wholesale re-derivation. +progress+ (callable) receives
      # (slug, passages, seconds) after each source.
      def rebuild!(catalog:, cap: CAP, progress: nil)
        started = clock
        return Summary.new(sources: 0, cells: 0, pooled: 0, passages: 0, seconds: 0.0) unless available?(catalog)

        catalog.transaction do
          catalog[STAMPS].delete
          [POOL, CELLS, DOCUMENTS].each { |table| catalog[table].delete }
        end
        sources = catalog[:sources].order(:id).select_map(%i[id slug])
        passages = sources.sum { |id, slug| build_source(catalog, id, slug, cap, progress) }
        write_stamps!(catalog, cap)
        summary(catalog, sources.size, passages, started)
      end

      # Re-read only what moved: the sources whose stamps differ, the rows of
      # vanished sources dropped. Wholesale when nothing is built yet, when
      # the dates, the code or the cap moved, or when new passages appeared
      # with no source's stamp moving (a writer that is not a sync).
      def refresh!(catalog:, cap: CAP, progress: nil)
        started = clock
        return Summary.new(sources: 0, cells: 0, pooled: 0, passages: 0, seconds: 0.0) unless available?(catalog)

        stored = catalog[STAMPS].to_hash(:key, :value)
        current = global_stamps(catalog, cap)
        now = source_stamps(catalog)
        moved = now.reject { |key, value| stored[key] == value }.keys
        wholesale = %w[cap code dates].any? { |key| stored[key] != current[key] } ||
                    (moved.empty? && stored["passages"] != current["passages"])
        return rebuild!(catalog: catalog, cap: cap, progress: progress) if wholesale

        gone = stored.keys.grep(/\Asource:/) - now.keys
        (moved + gone).each { |key| catalog[STAMPS].where(key: key).delete }
        gone.each { |key| clear_source(catalog, Integer(key.delete_prefix("source:"))) }
        slugs = catalog[:sources].to_hash(:id, :slug)
        passages = moved.sum do |key|
          id = Integer(key.delete_prefix("source:"))
          build_source(catalog, id, slugs.fetch(id), cap, progress)
        end
        write_stamps!(catalog, cap)
        summary(catalog, moved.size, passages, started)
      end

      # Whether the table can answer now: State(ready, reason, cap).
      def state(catalog)
        return State.new(ready: false, reason: "the prepared strata are not built", cap: nil) unless available?(catalog)

        stored = catalog[STAMPS].to_hash(:key, :value)
        cap = stored["cap"]&.to_i
        return State.new(ready: false, reason: "the prepared strata are not built", cap: nil) unless cap

        State.new(ready: false, reason: stale_reason(catalog, stored, cap), cap: cap).then do |found|
          found.reason ? found : State.new(ready: true, reason: nil, cap: cap)
        end
      end

      # One line for the builder reports.
      def report_line(summary)
        "passage strata #{summary.sources} sources · #{summary.passages} passages read · " \
          "#{summary.cells} cells · #{summary.pooled} pooled (#{summary.seconds.round(1)}s)"
      end

      # The seed-independent pool rank of a passage urn (class note).
      def pool_rank(urn) = Digest::SHA256.hexdigest("pool:#{urn}")[0, 15].to_i(16)

      # -- the build ---------------------------------------------------------

      # One source's cells, pool and document counts; returns its passages.
      def build_source(catalog, source_id, slug, cap, progress)
        started = clock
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
        write_source(catalog, source_id, counts, pools, documents)
        total = counts.values.sum
        progress&.call(slug, total, clock - started)
        total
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

      def write_stamps!(catalog, cap)
        rows = global_stamps(catalog, cap).merge(source_stamps(catalog))
        catalog.transaction do
          catalog[STAMPS].delete
          catalog[STAMPS].import(%i[key value], rows.to_a)
        end
      end

      def global_stamps(catalog, cap)
        { "cap" => cap.to_s, "code" => code_digest, "passages" => catalog[:passages].max(:id).to_i.to_s,
          "dates" => dates_checksum(catalog) }
      end

      # "source:<id>" => "<last sync>|<last replay stamp>" for every source.
      def source_stamps(catalog)
        replays = if catalog.table_exists?(:derivation_stamps)
                    catalog[:derivation_stamps].to_hash(:slug,
                                                        :stamped_at)
                  else
                    {}
                  end
        catalog[:sources].select(:id, :slug, :last_sync_at).to_h do |row|
          ["source:#{row[:id]}", "#{moment(row[:last_sync_at])}|#{moment(replays[row[:slug]])}"]
        end
      end

      def moment(value) = value.respond_to?(:strftime) ? value.strftime("%Y-%m-%dT%H:%M:%S.%N") : value.to_s

      # An order-independent integer checksum of the document-grain date
      # rows the century key reads (one pass, about a second over the
      # library's few million rows).
      def dates_checksum(catalog)
        return "none" unless catalog.table_exists?(:document_axes)

        modulus = 1_000_000_007
        mix = Sequel.lit("((document_id % #{modulus}) * 7919 + (coalesce(not_before, 0) + 4000) * 31 + " \
                         "(coalesce(not_after, 0) + 4000) * 131 + length(coalesce(date_class, '')) * 7 + " \
                         "length(coalesce(axis_source, '')) * 3) % #{modulus}")
        row = catalog[:document_axes].where(passage_seq_from: nil)
                                     .select(Sequel.function(:count).*.as(:rows), Sequel.function(:sum, mix).as(:sum))
                                     .first
        "#{row[:rows]}:#{row[:sum].to_i}"
      end

      def code_digest
        root = File.expand_path("..", __dir__)
        Digest::SHA256.hexdigest(CODE_FILES.map { |file| File.read(File.join(root, file)) }.join("\0"))[0, 16]
      end

      def stale_reason(catalog, stored, cap)
        global = global_stamps(catalog, cap)
        return "the prepared strata were built by other code" if stored["code"] != global["code"]

        moved = source_stamps(catalog).reject { |key, value| stored[key] == value }.keys
        unless moved.empty?
          slugs = catalog[:sources].where(id: moved.map { |key| Integer(key.delete_prefix("source:")) })
                                   .order(:slug).select_map(:slug)
          more = slugs.size > 3 ? " and #{slugs.size - 3} more" : ""
          return "the prepared strata predate the last sync of #{slugs.first(3).join(', ')}#{more}"
        end
        return "the prepared strata predate new passages" if stored["passages"] != global["passages"]
        return "the prepared strata predate a change of document dates" if stored["dates"] != global["dates"]

        nil
      end

      def summary(catalog, sources, passages, started)
        Summary.new(sources: sources, cells: catalog[CELLS].count, pooled: catalog[POOL].count, passages: passages,
                    seconds: clock - started)
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :build_source, :document_keys, :live_passages, :passage_key, :page_quality, :offer,
                           :write_source, :clear_source, :write_stamps!, :global_stamps, :source_stamps, :moment,
                           :dates_checksum, :code_digest, :stale_reason, :summary, :clock
    end
  end
end
