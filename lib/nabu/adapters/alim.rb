# frozen_string_literal: true

require "json"
require "nokogiri"
require_relative "../normalize"
require_relative "../fetch/alim_fetch"

module Nabu
  module Adapters
    # ALIM — Archivio della Latinità Italiana del Medioevo (Università di
    # Siena with Verona, Venezia, Palermo, Suor Orsola Benincasa, Basilicata,
    # under the Unione Accademica Nazionale): the Latin written in Italy
    # between the 8th and the 15th century, keyed from the printed editions —
    # the literary works (letters, chronicles, saints' lives, rhetoric,
    # verse, treatises) and the charters of the great southern diplomatic
    # editions (Codex diplomaticus Cavensis, the Codici diplomatici Barese,
    # Pugliese and Verginiano, the Regii Neapolitani Archivi Monumenta,
    # Trani, Arezzo, Lucca).
    #
    # == Terms
    #
    # The archive "intende offrire alla libera consultazione, sulla rete
    # Internet, tutti i testi in latino composti in Italia nel corso del
    # medioevo" (il-progetto page); its encoding manual is written "per chi
    # voglia scaricare e riutilizzare i testi"; the digital library's footer
    # carries the Creative Commons BY-NC badge (read 2026-12-24) → `nc`.
    # robots.txt (alim.unisi.it) bars only /wp-admin/ for all agents; the
    # Solr host serves no robots file (403).
    #
    # == Delivery grains (census 2026-12-24) and the reconciliation
    #
    # The Solr core answers numFound 7,439 records, every one class
    # AgoraBook: 785 literary works (isdocument_b absent) and 6,654 charters
    # (isdocument_b true, each carrying its edition volume and its anchor
    # in it). Both grains are documents. Fetched per grain
    # (Nabu::AlimFetch): the works with their per-work HTML rendering
    # (html_content_t — the plain-text field glues verse lines and headings
    # into the next word), the charters with their plain text
    # (text_content_t — their HTML field is the WHOLE volume, repeated on
    # every charter, never requested).
    #
    # Skipped by rule: the TWINS — works already held as the same work by
    # the same author (corpus-corporum, or a held MGH volume in openmgh),
    # each named in TWINS with the held urn; the overlap census of
    # 2026-12-24 (titles and authors of all 785 works against every held
    # Latin title, author-checked on each candidate) found 30, and no
    # charter collection is held. Skipped by rule too: the records upstream
    # serves WITHOUT TEXT (a work with no html_content_t, a charter whose
    # text_content_t is only whitespace) — 4 in the tree of 2026-12-24
    # (AgoraBook_13317, 12619, 20801, 9330), which the first sync
    # quarantined. RECONCILED: 7,439 records → 7,405 documents (754 works +
    # 6,651 charters), 34 skipped by rule (30 twins, 4 without text).
    #
    # == Passages
    #
    # A work: one passage per page of the printed edition (the rendering's
    # "[Page N]" breaks, urn tail p<N>); a work without page breaks: one
    # passage per text block (b<n>). The residue "[<PRE>]"/"[</PRE>]" of the
    # HTML generation is stripped (markup, not text); block boundaries and
    # line breaks become spaces. A charter: one passage per printed line
    # (l<n>); a line that is only a number is the edition's page number and
    # rides the following lines' `page` annotation.
    #
    # == Axes mined
    #
    # - date: a charter's period_s year (1157), year range (942-943) or
    #   year with its reckoning ("1195, secondo l'anno romano" → 1195, raw
    #   kept) → :structured, no class; "Data sconosciuta" → none. A work's
    #   period_s century ("XIII") → the century envelope, class
    #   composition; a 4-digit year on a work (one record, "1942") is no
    #   medieval date → none.
    # - place: a charter's publishing_place_s (the place of issue, verbatim
    #   with its modern province sigla, "Avellino (AV)"); works carry none.
    # - kind: genre = book_type_s, else genere_s (Epistolografia,
    #   Storiografia, Agiografia …), the charters "Fonti documentarie" (the
    #   archive's own section name) — folded in config/kind_map.yml.
    # - author (author_s; "Anonimo" is upstream's no-author marker and mints
    #   none), form (forma_s), the edition (fonte_s), the collection
    #   (corpus_title_s) and its anchor, ALIM collections (wp_collections_ss).
    class Alim < Nabu::Adapter
      SLUG = "alim"
      LANGUAGE = "lat"
      URN_PREFIX = "urn:nabu:alim:"
      SITE_URL = "https://alim.unisi.it/"

      META_FIELDS = %w[sf_unique_id sf_meta_id title_s author_s period_s isdocument_b corpus_title_s
                       anchor_in_corpus_s publishing_place_s genre_s genere_s book_type_s tipologia_s
                       forma_s tipo_s consistenza_s fonte_s note_s wp_collections_ss].freeze
      GRAINS = [
        Nabu::AlimFetch::Grain.new(name: "works", filter: "-isdocument_b:true",
                                   fields: META_FIELDS + %w[html_content_t], rows: 25),
        Nabu::AlimFetch::Grain.new(name: "charters", filter: "isdocument_b:true",
                                   fields: META_FIELDS + %w[text_content_t], rows: 200)
      ].freeze
      TEXT_FIELDS = { "works" => "html_content_t", "charters" => "text_content_t" }.freeze

      CHARTER_GENRE = "Fonti documentarie"
      NO_AUTHOR = /\Aanonim[oiu]s?\z/i
      NO_DATE = "Data sconosciuta"
      ROMAN = { "I" => 1, "V" => 5, "X" => 10, "L" => 50 }.freeze
      PRE_RESIDUE = %r{\[</?PRE>\]}
      PAGE_LABEL = /\[Page\s+([^\]]+?)\s*\]/

      # The overlap census of 2026-12-24: ALIM work → the held urn of the
      # same work by the same author (corpus-corporum: the Patrologia text;
      # openmgh: the MGH volume carrying the work).
      TWINS = {
        "AgoraBook_187" => "urn:nabu:openmgh:bsb00000713",    # Benzo Albensis, Ad Heinricum IV.
        "AgoraBook_190" => "urn:nabu:openmgh:bsb00000635",    # Valla, De falso credita … donatione
        "AgoraBook_201" => "urn:nabu:openmgh:bsb00000858",    # Paulus Diaconus, Historia Langobardorum
        "AgoraBook_209" => "urn:nabu:corpus-corporum:10366",  # Lanfrancus, De corpore et sanguine Domini
        "AgoraBook_210" => "urn:nabu:corpus-corporum:10367",  # Lanfrancus, Decreta pro ordine S. Benedicti
        "AgoraBook_219" => "urn:nabu:openmgh:bsb00000624",    # Adalbertus Samaritanus, Praecepta dictaminum
        "AgoraBook_255" => "urn:nabu:openmgh:bsb00000687",    # Otto Morena, Historia Frederici I
        "AgoraBook_304" => "urn:nabu:openmgh:bsb00000715",    # Arnulfus Mediolanensis, Liber gestorum recentium
        "AgoraBook_306" => "urn:nabu:openmgh:bsb00000828",    # Bonizo, Liber ad amicum (MGH Ldl 1)
        "AgoraBook_311" => "urn:nabu:corpus-corporum:10165",  # Alphanus Salernitanus, Sermo super evangelium
        "AgoraBook_312" => "urn:nabu:corpus-corporum:10166",  # Alphanus Salernitanus, Vita et passio S. Christinae
        "AgoraBook_316" => "urn:nabu:corpus-corporum:10631",  # Anselmus Cantuariensis, Proslogion
        "AgoraBook_3454" => "urn:nabu:corpus-corporum:11020", # Petrus Diaconus, Chronica Casinensis IV 58
        "AgoraBook_3475" => "urn:nabu:corpus-corporum:8662",  # Paulinus Aquileiensis, Contra Felicem
        "AgoraBook_3480" => "urn:nabu:corpus-corporum:8385",  # Gregorius III papa, Epistolae
        "AgoraBook_3483" => "urn:nabu:corpus-corporum:8390",  # Paulus I papa, Epistolae
        "AgoraBook_418" => "urn:nabu:corpus-corporum:10381",  # Rufinus Sorrentinus, De bono pacis
        "AgoraBook_4425" => "urn:nabu:openmgh:bsb00000710",   # Carmen de gestis Frederici I in Lombardia
        "AgoraBook_4428" => "urn:nabu:corpus-corporum:10238", # Bardo, Vita Anselmi Lucensis
        "AgoraBook_521" => "urn:nabu:corpus-corporum:11574",  # Gotifredus Viterbiensis, Pantheon
        "AgoraBook_529" => "urn:nabu:corpus-corporum:10219",  # Guaiferius Casinensis, Passio s. Lucii
        "AgoraBook_547" => "urn:nabu:openmgh:bsb00000771",    # Paulus Diaconus, Historia Romana
        "AgoraBook_564" => "urn:nabu:corpus-corporum:10051",  # Petrus Damiani, Vita beati Romualdi
        "AgoraBook_601" => "urn:nabu:corpus-corporum:10227",  # Landulphus Senior, Historia Mediolanensis
        "AgoraBook_6511" => "urn:nabu:corpus-corporum:8395",  # Stephanus III papa, Epistolae
        "AgoraBook_13389" => "urn:nabu:openmgh:bsb00000858",  # Historia Langobardorum Codicis Gothani
        "AgoraBook_13393" => "urn:nabu:corpus-corporum:9487", # Ratherius Veronensis, Qualitatis coniectura
        "AgoraBook_13398" => "urn:nabu:openmgh:bsb00000858",  # Origo gentis Langobardorum
        "AgoraBook_13400" => "urn:nabu:openmgh:bsb00000858",  # Andreas Bergomas, Historia
        "AgoraBook_23758" => "urn:nabu:openmgh:bsb00000858"   # Agnellus Ravennas, Liber pontificalis
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "ALIM — Archivio della Latinità Italiana del Medioevo",
        license: "CC BY-NC (the digital library's footer badge, read 2026-12-24; the project offers the " \
                 "texts \"alla libera consultazione\"). Credit ALIM — Archivio della Latinità Italiana " \
                 "del Medioevo (Università di Siena et al., Unione Accademica Nazionale), alim.unisi.it",
        license_class: "nc",
        upstream_url: SITE_URL,
        parser_family: "alim-solr"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "ALIM Solr count", zip_url: "#{Nabu::AlimFetch::SELECT_URL}?q=*:*&rows=0&wt=json",
          metadata_url: nil, state_subdir: "", liveness_only: true
        )]
      end

      def initialize(delay: Nabu::AlimFetch::DELAY)
        super()
        @delay = delay
      end

      def discover(workdir)
        textless = textless_ids(workdir)
        record_paths(workdir).filter_map do |grain, path|
          id = File.basename(path, ".json")
          next if TWINS.key?(id) || textless.include?(id)

          Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{id.delete_prefix('AgoraBook_')}",
                                path: path, metadata: { "grain" => grain })
        end
      end

      def discovery_skips(workdir)
        twins = record_paths(workdir).map { |_, path| File.basename(path, ".json") }.select { TWINS.key?(_1) }
        textless = textless_ids(workdir)
        notes = twins.map { |id| "#{id}: twin of the held #{TWINS[id]}" } +
                textless.map { |id| "#{id}: upstream serves the record without text" }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: twins.size + textless.size, unrecognized: 0,
                                          notes: notes)
      end

      def parse(document_ref)
        record = read(document_ref.path)
        grain = document_ref.metadata.fetch("grain")
        segments = grain == "works" ? work_segments(record) : charter_lines(record)
        raise Nabu::ParseError, "alim: no text in #{document_ref.path}" if segments.empty?

        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: clean(record["title_s"]), metadata: metadata(record, grain)
        )
        seen = Hash.new(0)
        segments.each_with_index do |(tail, text, annotations), sequence|
          occurrence = (seen[tail] += 1)
          urn_tail = occurrence > 1 ? "#{tail}##{occurrence}" : tail
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{urn_tail}", language: LANGUAGE, text: text,
                                        sequence: sequence, annotations: annotations)
        end
        document
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::AlimFetch.sync!(
          dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME), grains: GRAINS, delay: @delay,
          progress: progress, guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        notes = ["harvested #{result.records} records (#{result.counts.map { |g, n| "#{g} #{n}" }.join(', ')})",
                 attic_notes(result.atticked)].compact.join("; ")
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: notes)
      rescue Nabu::AlimFetch::Error => e
        raise Nabu::FetchError, "alim fetch failed into #{workdir}: #{e.message}"
      end

      MONTHS = "gennaio|febbraio|marzo|aprile|maggio|giugno|luglio|agosto|settembre|ottobre|novembre|dicembre"
      YEARS = /\A(\d{3,4})(?:\s*-\s*(\d{3,4}))?(?=\z|[,\s])/
      DAY_MONTH_YEAR = /\A(?:\d{1,2}\s+)?(?:#{MONTHS})\s+(\d{3,4})\z/i
      CIRCA_YEAR = /\Averso il (\d{3,4})\z/i
      CENTURY = /\A(?:sec\.\s*([IVXL]+)|([IVXL]+)\s+secolo)\z/i

      # A charter's period_s: "1157", "942-943" (a pair written later-first,
      # "915-911", is the same envelope), "1195, secondo l'anno romano" (the
      # reckoning rides raw), "22 febbraio 1165", "verso il 1200" (the year,
      # the hedge raw), "sec. XI" / "XI secolo" (the century). "Data
      # sconosciuta", "prima del 1182", "11..", half-centuries: nothing.
      def self.charter_date(raw)
        raw = raw.to_s.strip
        return nil if raw.empty? || raw == NO_DATE

        if (match = raw.match(YEARS))
          years = [match[1], match[2] || match[1]].map { Integer(_1, 10) }.minmax
        elsif (match = raw.match(DAY_MONTH_YEAR) || raw.match(CIRCA_YEAR))
          years = [Integer(match[1], 10)] * 2
        elsif (match = raw.match(CENTURY))
          return century_envelope(match[1] || match[2], raw)
        end
        years && { "not_before" => years.first, "not_after" => years.last, "raw" => raw }
      end

      # A work's period_s century in Roman numerals → its envelope, class
      # composition (the work's era, not a witness's).
      def self.work_date(raw)
        raw = raw.to_s.strip
        return nil unless raw.match?(/\A[IVXL]+\z/)

        century_envelope(raw, raw).merge("class" => "composition")
      end

      def self.century_envelope(numeral, raw)
        values = numeral.upcase.chars.map { ROMAN.fetch(_1) }
        century = values.each_with_index.sum { |value, i| values[i + 1].to_i > value ? -value : value }
        { "not_before" => ((century - 1) * 100) + 1, "not_after" => century * 100, "raw" => raw }
      end

      BLOCKS = %w[p div h1 h2 h3 h4 h5 h6 li ul ol table tr address lg l].freeze

      private

      def record_paths(workdir)
        GRAINS.flat_map do |grain|
          Dir.glob(File.join(workdir, Nabu::AlimFetch::RECORDS_DIR, grain.name, "*.json")).map do |path|
            [grain.name, path]
          end
        end
      end

      # The record ids (twins aside) upstream serves with no text in the
      # grain's text field — a work without html_content_t, a charter whose
      # text_content_t is only whitespace. Read once per workdir (the whole
      # tree parses in well under a second).
      def textless_ids(workdir)
        (@textless ||= {})[workdir.to_s] ||= record_paths(workdir).filter_map do |grain, path|
          id = File.basename(path, ".json")
          next if TWINS.key?(id)

          id if read(path)[TEXT_FIELDS.fetch(grain)].to_s.strip.empty?
        end
      end

      def read(path)
        JSON.parse(SourceRead.utf8_file(path, label: "alim"))
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "alim: malformed record #{path}: #{e.message}"
      end

      def clean(text) = Nabu::Normalize.nfc(text.to_s.gsub(/\p{Space}+/, " ").strip)

      # -- metadata ----------------------------------------------------------------

      def metadata(record, grain)
        author = clean(record["author_s"])
        genre = grain == "works" ? clean(record["book_type_s"] || record["genere_s"]) : CHARTER_GENRE
        {
          "record" => record["sf_unique_id"], "grain" => grain,
          "author" => (author unless author.empty? || author.match?(NO_AUTHOR)),
          "date" => grain == "works" ? work_date(record["period_s"]) : charter_date(record["period_s"]),
          "place" => presence(record["publishing_place_s"]),
          "genre" => presence(genre), "form" => presence(record["forma_s"]),
          "edition" => presence(Nokogiri::HTML.fragment(record["fonte_s"].to_s).text),
          "collection" => presence(record["corpus_title_s"]), "anchor" => presence(record["anchor_in_corpus_s"]),
          "alim_collections" => collections(record["wp_collections_ss"])
        }.compact
      end

      def collections(value)
        value && Array(value).map { |name| clean(name) }.uniq
      end

      def presence(value)
        text = clean(value)
        text.empty? ? nil : text
      end

      def charter_date(raw) = self.class.charter_date(raw)
      def work_date(raw) = self.class.work_date(raw)

      # -- a charter: printed lines --------------------------------------------------

      def charter_lines(record)
        page = nil
        number = 0
        record["text_content_t"].to_s.each_line.filter_map do |line|
          text = clean(line)
          next if text.empty?

          if text.match?(/\A\d{1,4}\z/)
            page = text
            next
          end
          number += 1
          ["l#{number}", text, page ? { "page" => page } : {}]
        end
      end

      # -- a work: pages of the edition ----------------------------------------------

      def work_segments(record)
        body = Nokogiri::HTML(record["html_content_t"].to_s).at("body")
        return [] unless body

        body.css("div.stdheader, div.stdfooter, ul.toc, span.headingNumber, script, style").each(&:remove)
        body.css("h2").each { |h| h.remove if h.text.strip.casecmp?("Table of contents") }
        segments = collect(body)
        paged = segments.any? { |label, _| label }
        grouped = paged ? group_by_page(segments) : segments.each_with_index.map { |(_, t), i| ["b#{i + 1}", t] }
        grouped.filter_map do |tail, text|
          text = clean(text.gsub(PRE_RESIDUE, " "))
          [tail, text, {}] if text.match?(/[\p{L}\p{N}]/)
        end
      end

      # [[page label or nil, block text], …] in document order; a page break
      # closes the open block.
      def collect(body)
        state = { out: [], label: nil, buffer: +"" }
        walk(body, state)
        flush(state)
        state[:out]
      end

      def walk(node, state)
        node.children.each do |child|
          if child.text?
            state[:buffer] << child.text
          elsif child.element?
            if child["class"].to_s.split.include?("pagebreak")
              flush(state)
              state[:label] = child.text[PAGE_LABEL, 1] || child["id"].to_s.delete_prefix("pb")
            elsif child.name == "br"
              state[:buffer] << " "
            else
              block = BLOCKS.include?(child.name)
              flush(state) if block
              walk(child, state)
              flush(state) if block
            end
          end
        end
      end

      def flush(state)
        text = state[:buffer]
        state[:out] << [state[:label], text.dup] unless text.strip.empty?
        state[:buffer] = +""
      end

      def group_by_page(segments)
        segments.chunk_while { |a, b| a.first == b.first }.map do |run|
          label = run.first.first
          tail = label ? "p#{label.gsub(/[^\p{Alnum}._-]+/, '_')}" : "front"
          [tail, run.map(&:last).join(" ")]
        end
      end
    end
  end
end
