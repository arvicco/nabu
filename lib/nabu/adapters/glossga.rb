# frozen_string_literal: true

require "json"

require_relative "glossga_fetch"
require_relative "source_read"
require_relative "../arabic_roots"
require_relative "../normalize"

module Nabu
  module Adapters
    # glossga: the Glossarium Græco-Arabicum (glossga.bbaw.de) — the
    # word-by-word record of how the Arabic translators of the eighth to
    # tenth centuries rendered Greek: each record pairs a Greek lexeme (and
    # the expression it occurs in, at its Greek locus) with the Arabic word
    # and expression that translates it (at the Arabic edition's locus),
    # with the Arabic root, both parts of speech and the filecard image. The
    # files of the lexical project begun at Bochum (Gerhard Endreß, Rüdiger
    # Arnzen, Yury Arzhanov), built and served by the BBAW's TELOTA team.
    #
    # == Licence (read on upstream's own surfaces 2026-12-21)
    #
    # Every API body carries "license":{"name":"CC BY 4.0","url":
    # "https://creativecommons.org/licenses/by/4.0/","attribution":
    # "Glossarium Græco-Arabicum, Berlin-Brandenburg Academy of Sciences and
    # Humanities"}; the site's footer: "GlossGA of the Berlin-Brandenburg
    # Academy of Sciences and Humanities - Telota DH is licensed under CC BY
    # 4.0". robots.txt: "User-agent: * / Disallow:" (nothing disallowed).
    # Class attribution; the fetch refuses any body whose licence object
    # names anything else.
    #
    # == Upstream's delivery grains (the API index, 2026-12-21)
    #
    # - /api/words (paged, 500 max) — TAKEN: the word record is the entry.
    # - /api/sources and /api/authors (one page each) — TAKEN as sidecars:
    #   the work's title, edition and Arabic witness; the persons' role
    #   (background greek = author, arabic = translator) and lifespan.
    # - /api/filecards (81,577 card records: an image URL per scanned card)
    #   — REJECTED: images, not text; each word record already carries its
    #   card's image URL, kept as an annotation.
    # - /api/words/{id}, /words/greek[/letter], /words/arabic[/letter],
    #   /words/arabic/roots…, /words/pos/…, /words/sources/{id} — REJECTED:
    #   alternative views of the same word records.
    # Rejected grains are never requested, so none reaches disk.
    #
    # == Reconciliation (first sync 2026-12-21; re-counted on the held read 2026-12-23)
    #
    # Upstream advertises 108,459 word records (meta.total) over 80
    # sources whose own words_count sum to 108,456 — three records name no
    # source (records/unsourced.jsonl, loaded like the rest). The fetch
    # refuses a read whose distinct ids differ from meta.total; the held
    # read lands all 108,459 in 64 work files and the unsourced file (the
    # other 16 listed works carry no record). Every record with a Greek lexeme or expression is one
    # entry; a record with neither carries no Greek headword and is
    # skipped by rule at parse, counted in discovery_skips by class:
    #
    #   108,459 records = 82,033 entries
    #                   + 18,598 with an Arabic word but no Greek (the
    #                     card's Arabic side keyed, its Greek side never —
    #                     7,264 of them in Aristotle's Parts of Animals,
    #                     5,017 in Artemidorus)
    #                   +  7,828 with no word on either side (empty file
    #                     cards: 7,762 carry only the card image link)
    #
    # Nothing upstream serves is unaccounted. The Arabic-only records do
    # carry content (an Arabic lexeme and root); filing them would need
    # an Arabic-headword shelf, which this adapter does not build.
    #
    # == Documents and entries
    #
    # Document = one Greek work's record file (records/<source id>.jsonl);
    # every document fills the one shelf `glossga`, language grc — the
    # glossary's own ordering: a Greek lexeme and how it was translated.
    # Entry = one word record:
    #
    #   entry_id   the record id ("100001"), upstream's stable key
    #   key_raw    gr_lexeme verbatim (gr_expression when the lexeme is empty)
    #              — upstream's Greek is often NOT NFC (decomposed accents
    #              in most of the sample records; one translator's name too)
    #   headword   the same, NFC; headword_folded its grc search form
    #   gloss      the Arabic lexeme in Arabic script (ar_expression, in
    #              DMG transliteration, when the lexeme is empty)
    #   body       head line (Greek lexeme and POS → Arabic lexeme, POS,
    #              root), the Greek expression and locus, the Greek quotation,
    #              the Arabic expression and locus, the Arabic quotation, the
    #              work with its Greek author(s) and Arabic translator(s) and
    #              their lifespans as upstream states them
    #   citations  the Greek locus ("Aelian. Tact. 384b21") as a display
    #              citation without a work key — the Bekker/Kühn/edition-page
    #              loci are not CTS citations; a crosswalk is a later lane
    #   annotations  root (the DMG radicals converted to Arabic script, a
    #              plain entry facet in config/facet_map.yml — deliberately
    #              not keyed into define --root, see the row there), root_dmg verbatim,
    #              greek_pos, arabic_pos, arabic_lexeme, arabic_stem, work,
    #              work_title, greek_authors, translators, translator_lifespans,
    #              arabic_reference, filecard (the card image URL)
    #
    # == Mined axes (declared)
    #
    # Dating: the works are datable translations — upstream states each
    # translator's lifespan (Isḥāq b. Ḥunayn "c. 830 – c. 910/11 AD") and
    # each Greek author's; both ride every entry (annotations and body).
    # A dictionary shelf has no document row to carry a date, so nothing
    # more is claimed. Places: none in the asset. Lect: grc, the headword
    # language; the Greek spans Plato to Philoponus, so no one stage fits.
    class Glossga < Nabu::Adapter
      SLUG = "glossga"
      LANGUAGE = "grc"
      TITLE = "Glossarium Græco-Arabicum — Greek words and their Arabic renderings in the " \
              "medieval translations (BBAW)"
      CREDIT = "Glossarium Græco-Arabicum, Berlin-Brandenburg Academy of Sciences and Humanities " \
               "(glossga.bbaw.de; Gerhard Endreß, Rüdiger Arnzen, Yury Arzhanov and the TELOTA team)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Glossarium Græco-Arabicum (BBAW) — the Greek–Arabic translation glossary",
        license: "CC BY 4.0 (every API body, verbatim: \"license\":{\"name\":\"CC BY 4.0\",\"url\":" \
                 "\"https://creativecommons.org/licenses/by/4.0/\",\"attribution\":\"Glossarium Græco-Arabicum, " \
                 "Berlin-Brandenburg Academy of Sciences and Humanities\"}; site footer: \"GlossGA of the " \
                 "Berlin-Brandenburg Academy of Sciences and Humanities - Telota DH is licensed under CC BY " \
                 "4.0\"; read 2026-12-21)",
        license_class: "attribution",
        upstream_url: GlossgaFetch::API,
        parser_family: "glossga-json",
        credit: CREDIT
      )

      def self.manifest = MANIFEST

      # Entries, not passages — SyncRunner/Rebuild load through
      # Store::DictionaryLoader (architecture §11).
      def self.content_kind = :dictionary

      def self.remote_probe_strategy = :http_zip

      # Liveness only: upstream states no revision or Last-Modified; the
      # read's state is its own aggregate sha.
      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "GlossGA API index", zip_url: GlossgaFetch::API, metadata_url: nil,
          state_subdir: "", liveness_only: true
        )]
      end

      # The tree is the read's own plain directory (no git, no upstream
      # tree beside it), so the identity walker hashes all of it.
      def self.materialized_paths = []

      # +delay+ exists for the WebMock'd tests (0); real syncs keep the
      # polite default.
      def initialize(delay: GlossgaFetch::DELAY)
        super()
        @delay = delay
      end

      def fetch(workdir, progress: nil, force: false)
        result = GlossgaFetch.sync!(
          dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME), delay: @delay, progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        notes = "#{result.records} word record(s) of #{result.advertised} advertised in #{result.documents} " \
                "work file(s) (#{result.unsourced} naming no work); #{result.requests} request(s)"
        notes = [notes, attic_notes(result.atticked)].compact.join("; ")
        progress&.call("#{notes}\n")
        Nabu::FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: notes)
      rescue GlossgaFetch::Error => e
        raise Nabu::FetchError, "glossga fetch failed into #{workdir}: #{e.message}"
      end

      # The record-grain census: the word records that mint no entry, by
      # class (Record.skip_class), each counted with its note. Reads every
      # record line once (about 100 MB, a few seconds, once per sync).
      SKIP_NOTES = {
        arabic_only: "with an Arabic word but no Greek lexeme or expression skipped by rule — the card's " \
                     "Greek side was never keyed, so no Greek headword files it",
        empty: "with no word on either side skipped by rule — empty file cards"
      }.freeze

      def discovery_skips(workdir)
        census = Hash.new(0)
        discover(workdir).each { |ref| census_records(ref.path, census) }
        notes = SKIP_NOTES.filter_map do |klass, note|
          next unless census[klass].positive?

          line = "#{census[klass]} word record(s) #{note}"
          klass == :empty ? "#{line} (#{census[:card_only]} carrying only the card image)" : line
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: census[:arabic_only] + census[:empty], notes: notes)
      end

      # One ref per work file, id order of the file names.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, GlossgaFetch::RECORDS_DIR, "*.jsonl")).each do |path|
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{SLUG}:#{File.basename(path, '.jsonl')}",
                                      path: File.expand_path(path))
        end
      end

      def parse(document_ref)
        context = Context.new(File.dirname(document_ref.path, 2))
        document = Nabu::DictionaryDocument.new(slug: SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        SourceRead.utf8_file(document_ref.path, label: "glossga records").each_line do |line|
          next if line.strip.empty?

          entry = Record.new(JSON.parse(line), context).entry
          document << entry if entry
        end
        document
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "glossga: #{document_ref.id}: a record line is not JSON (#{e.message})"
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "glossga: #{document_ref.id}: #{e.message}"
      end

      # The sidecars a parse reads: the works (by id) and the persons (by id).
      class Context
        def initialize(workdir)
          @sources = listing(workdir, "sources")
          @authors = listing(workdir, "authors")
        end

        def source(id) = @sources[id]

        # [greek authors, arabic translators] of a work: the persons the
        # work links, split by upstream's own "background".
        def persons(source_id)
          linked = Array(source(source_id)&.fetch("authors", nil)).filter_map { |a| @authors[a["id"]] }
          [linked.select { |a| a["background"] == "greek" }, linked.select { |a| a["background"] == "arabic" }]
        end

        private

        def listing(workdir, name)
          path = File.join(workdir, GlossgaFetch::SIDECARS.fetch(name))
          raise Nabu::ParseError, "glossga: #{name} sidecar missing at #{path}" unless File.file?(path)

          JSON.parse(SourceRead.utf8_file(path, label: "glossga #{name}")).fetch("data").to_h { |row| [row["id"], row] }
        rescue JSON::ParserError, KeyError => e
          raise Nabu::ParseError, "glossga: #{name} sidecar unreadable (#{e.message})"
        end
      end

      # One word record → its DictionaryEntry (nil when the record carries
      # no Greek at all).
      class Record
        GREEK = %w[gr_lexeme gr_expression].freeze
        ARABIC = %w[ar_lexeme ar_expression].freeze

        # Why a raw record mints no entry: :arabic_only, :empty, or nil
        # when it carries Greek (and so is an entry).
        def self.skip_class(record)
          present = ->(field) { !record[field].to_s.strip.empty? }
          return nil if GREEK.any?(&present)

          ARABIC.any?(&present) ? :arabic_only : :empty
        end

        def initialize(record, context)
          @r = record
          @context = context
        end

        def entry
          field = GREEK.find { |name| text(name) }
          return nil unless field

          key = text(field)
          Nabu::DictionaryEntry.new(
            entry_id: @r.fetch("id").to_s, key_raw: @r[field].to_s.strip, language: LANGUAGE, headword: key,
            headword_folded: folded(key), gloss: text("ar_lexeme") || text("ar_expression"),
            body: body(key), citations: citations, annotations: annotations
          )
        end

        private

        def text(field)
          value = @r[field]
          value = value.to_s.strip
          value.empty? ? nil : Nabu::Normalize.nfc(value)
        end

        def pos(side) = (title = @r.dig(side, "title").to_s.strip).empty? ? nil : title

        def folded(key)
          form = Nabu::Normalize.search_form(key, language: LANGUAGE)
          form.to_s.empty? ? key : form
        end

        def source_id = @r.dig("source", "id")
        def work = @r.dig("source", "abbreviation")&.then { |a| Nabu::Normalize.nfc(a) }
        def work_title = @r.dig("source", "name")&.then { |n| Nabu::Normalize.nfc(n) }
        def greek_authors = @context.persons(source_id).first
        def translators = @context.persons(source_id).last

        def arabic_root
          dmg = text("ar_root")
          dmg && ArabicRoots.to_arabic(dmg, scheme: :dmg)
        end

        def lifespan(person)
          span = person["lifespan"].to_s.strip
          name = Nabu::Normalize.nfc(person["full_name"].to_s)
          span.empty? ? name : "#{name} (#{Nabu::Normalize.nfc(span)})"
        end

        def body(key)
          [head_line(key), side_line("Greek", "gr", text("gr_reference")), quotation("Greek text", "gr_quotation"),
           side_line("Arabic", "ar", text("ar_reference")&.then { |ref| "Arabic edition #{ref}" }),
           quotation("Arabic text", "ar_quotation"), work_line].compact.join("\n")
        end

        def head_line(key)
          greek = [key, pos("greek_pos")].compact.join(" ")
          root = text("ar_root")&.then { |dmg| "root #{dmg}" }
          arabic = [text("ar_lexeme"), pos("arabic_pos"), root].compact.join(", ")
          arabic.empty? ? greek : "#{greek} → #{arabic}"
        end

        def side_line(label, side, locus)
          expression = text("#{side}_expression")
          note = text("#{side}_annotation")&.then { |a| "(#{a})" }
          parts = [expression, note].compact.join(" ")
          parts = [parts.empty? ? nil : parts, locus].compact.join(" — ")
          parts.empty? ? nil : "#{label}: #{parts}"
        end

        def quotation(label, field) = text(field)&.then { |q| "#{label}: #{q}" }

        def work_line
          return nil unless work

          line = [work, work_title].compact.uniq.join(" = ")
          authors = greek_authors.map { |a| lifespan(a) }
          line += "; by #{authors.join(', ')}" unless authors.empty?
          names = translators.map { |a| lifespan(a) }
          line += "; Arabic by #{names.join(', ')}" unless names.empty?
          "Work: #{line}"
        end

        def citations
          locus = text("gr_reference") or return []
          [Nabu::DictionaryCitation.new(urn_raw: locus, cts_work: nil, citation: nil, label: locus)]
        end

        def annotations
          {
            "root" => arabic_root, "root_dmg" => text("ar_root"), "greek_pos" => pos("greek_pos"),
            "arabic_pos" => pos("arabic_pos"), "arabic_lexeme" => text("ar_lexeme"), "arabic_stem" => @r["ar_stem"],
            "work" => work, "work_title" => work_title,
            "greek_authors" => names(greek_authors), "translators" => names(translators),
            "translator_lifespans" => names(translators) && translators.map { |a| lifespan(a) },
            "arabic_reference" => text("ar_reference"), "filecard" => @r.dig("filecard", "image_url")
          }.compact
        end

        def names(persons)
          list = persons.map { |a| Nabu::Normalize.nfc(a["full_name"].to_s) }.reject(&:empty?)
          list.empty? ? nil : list
        end
      end

      private

      def census_records(path, census)
        SourceRead.utf8_file(path, label: "glossga records").each_line do |line|
          next if line.strip.empty?

          record = JSON.parse(line)
          klass = Record.skip_class(record) or next
          census[klass] += 1
          census[:card_only] += 1 if klass == :empty && record.dig("filecard", "image_url")
        end
      rescue JSON::ParserError
        nil # the parse quarantines the file and names the line
      end
    end
  end
end
