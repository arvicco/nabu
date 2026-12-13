# frozen_string_literal: true

require "csv"
require "nokogiri"

require_relative "mhdbdb_tei_parser"
require_relative "../fetch/zip_fetch"

module Nabu
  module Adapters
    # mhdbdb — the Mittelhochdeutsche Begriffsdatenbank (MHDBDB, Universität
    # Salzburg), TEI-XML repository v1.1.0: 667 Middle High German texts
    # from the Annolied to the fifteenth-century cookbooks and chronicles —
    # Parzival, Iwein, Tristan, the Nibelungenlied in four editions,
    # Minnesang, Mären and Bîspel, sermons, mystics, law books — every word
    # a <w> with a lemma, a part of speech and, where disambiguated, a
    # sense that links into the project's concept system. The library's
    # largest lemmatized corpus of Middle High German.
    #
    # == The deposit (Zenodo 23153903, read first-hand 2026-12-13)
    #
    # One file, DigitalHumanitiesCraft/mhdbdb-tei-only-v1.1.0.zip
    # (218,684,946 B, md5 cb11020103e6e11a85a2130c11c19da8 as the record
    # lists it, sha256 353d7d75…f18b9b measured on the download): the
    # project's whole GitHub repository at tag v1.1.0 under one top
    # directory, which ZipFetch strips. Delivery grains:
    #
    #   tei/<SIGLE>.tei.xml       667 texts                 THE DOCUMENT
    #   authority-files/*.xml     lexicon, concepts, genres,
    #                             works, persons, names,
    #                             variants, contributors    read: lexicon.xml
    #                                                       resolves lemmas
    #                                                       and senses
    #   data/*.json.gz            4 pre-built search
    #                             indexes derived from the
    #                             two trees above            rejected, counted
    #   api/texts/<SIGLE>.json    one metadata record per
    #                             text (a projection of the
    #                             TEI header)                rejected, counted
    #   docs/data/linecode-templates.csv  the project's
    #                             per-text working table     read: its
    #                                                        composition dates
    #   everything else           the web application, its
    #                             build scripts and docs     not text
    #
    # The zip is unpacked (ZipFetch, sha256-pinned, stream mode) rather
    # than kept verbatim and read in-process the cometa way: the texts are
    # 1.3 GB unpacked (OVG alone 63 MB), so the body is streamed with
    # XML::Reader straight from disk instead of first inflating each member
    # into a Ruby string, and the member names are plain ASCII (no CP850
    # quirk to work around).
    #
    # == Identity and grain
    #
    #   document  urn:nabu:mhdbdb:<sigle downcased>   one per TEI file
    #             (pz, nlc, abg — the sigle is the file name and the
    #             header's idno[@type="sigle"], identical on all 667)
    #   passage   <document>:<ref>   one per edition line (MhdbdbTeiParser):
    #             verse  <div @n>.<lg @n>.<l @n>   (pz:1.1, nlc:1.1)
    #             prose  <page>.<lb @n>            (abg:401.1)
    #
    # The line is the grain upstream marks for citation in both kinds:
    # verse is <l n> in stanzas and sections, prose is <lb n/> under
    # <pb n/>. The paragraphs are no grain — census 2026-12-13: 45 of the
    # 67 prose texts hold a <p> of more than 500 words, the whole of a
    # text in one <p> in 15 — and sentences are not marked. The verse
    # texts (600 with <l>) wrap their lines in <p> too. Each text picks
    # its citation scheme from its own numbering (MhdbdbTeiParser::cite).
    # A ref that
    # repeats inside a document (an edition's line numbers restarting
    # without an element to say why) takes the house ":b2" suffix.
    #
    # == Tokens and the lemma tier
    #
    # Each <w> rides the passage as {form, lemma, lemma_id, pos, sense,
    # concepts}: lemma is the <orth> of the lexicon.xml entry @lemmaRef
    # points at, lemma_id that entry's id (homographs share an orth),
    # pos upstream's tag verbatim (the 19-tag set plus legacy ART/GRA and
    # compound "NOM ADJ" values, docs/POS-TAGSET.md), sense the @ana
    # sense id and concepts the 8-digit codes of the concepts.xml
    # categories that sense points at — the token's link into the
    # Begriffssystem. The orthographic-variant pointer (@corresp into
    # variants.xml) and the token's xml:id are not carried: both are
    # derivable from the held tree, and at 9.4M tokens each would add
    # a sizeable payload for no reading use.
    #
    # The lemma tier is SILVER. The deposit does not say how the legacy
    # annotation migrated from Salzburg's database was made; what it does
    # say is the current pipeline (docs/DATA-MODEL.md, "Phase 1:
    # lemmatization"): "1a auto-match → 1b LLM/human disambiguation" —
    # "the script writes every unambiguously decidable case straight into
    # the TEI and emits the ambiguous ones as a pending TSV … an LLM
    # and/or a human fill the resolution columns" — and the files'
    # revisionDesc logs corpus-wide re-annotation by "LLM-Batch". The
    # help page adds "Lemmatisierung nicht vollständig. Nicht jedes Wort
    # im Korpus ist lemmatisiert". Semi-automatic and LLM-assisted
    # annotation without a stated verification pass is not gold.
    #
    # == Availability: the restricted texts (skipped by rule)
    #
    # Every file's <availability> says the annotations stand under the
    # dataset licence and "Die zugrunde liegenden E-Texte stammen aus
    # unterschiedlichen Editionen und unterliegen je nach Quelle eigenen
    # rechtlichen Bedingungen." Nine files go further: <availability
    # status="restricted"> with <ab type="display" n="no-print"/> and "Die
    # zugrundeliegende Edition dieses Werks ist jedoch urheberrechtlich
    # beschränkt. Eine vollständige Fassung der Edition inkl. Apparat kann
    # daher nicht angeboten werden." Those nine (HUB1, HUB2, MAI, MML, MRL,
    # MRS, MSB1, NEI, RLS) are skipped by rule and named in
    # discovery_skips; the other 658 are taken as the dataset licence
    # states. Seven files name "CC BY-NC-SA 3.0 AT" in <licence>; that
    # wording rides metadata "licence" verbatim.
    #
    # == Reconciliation (dry parse of the full zip, 2026-12-13)
    #
    # Upstream advertises 667 texts (the record, the README, api/index.json
    # "texts" count 667): 658 taken + 9 restricted = 667, 0 unrecognized.
    # The 667 files hold 9,431,311 <w>, 7,545,736 with @lemmaRef (the
    # record's "9.43M"; docs/TEI-MODEL.md measured 9,431,294 / 7,532,982
    # on 2026-07-31, before later corrections); the 658 taken hold
    # 9,265,938 tokens, 7,413,179 lemmatized (80.0%), 5,876,456 with
    # concepts, 66 lemmaRefs naming no lexicon entry (the token keeps its
    # lemma_id, no lemma). 1,500,502 passages; the scheme census: numbered
    # 598 texts, page 38, ordinal 11, page-ordinal 9, page-column 2.
    # 14,592 refs (1.0%, 91 texts) repeat where an edition restarts its
    # line numbers with no element saying why (the cookbooks' recipes
    # among them) and carry ":b2"…; 220 loose, 166 note and 130
    # head units; 1,911 gaps; 379 bare text pieces.
    #
    # == Axes
    #
    # Language gmh on every text: each file's langUsage says
    # <language ident="gmh">Mittelhochdeutsch</language> (WZB adds la and
    # cs for its rubrics and glosses). Late texts (the Augsburg print of
    # 1476, the fifteenth-century cookbooks) are not marked Early New High
    # German by upstream, so no stage is claimed.
    #
    # Dates: composition dates where the project states one — the header's
    # own editorial note "Entstanden ca./um <year>[-<year>]" (7 texts),
    # else the per-text working table's "Datum von"/"Datum bis" columns
    # (docs/data/linecode-templates.csv: 22 rows, 21 used — Lanzelet's
    # header already dates it; the Verfasserlexikon or GND quotation rides
    # "quote") — as class composition; otherwise the edition's imprint
    # year (biblStruct monogr/imprint/date) as class edition (559 texts;
    # 71 imprint dates are not a clean year or span and stay undated).
    # The e-texts' digitization dates are not text dates.
    #
    # Places: none. The authority files carry imprint places of modern
    # editions and no place of composition; the working table's ORIGIN
    # column is free prose. Genre: the header's classDecl categories
    # (upstream's Textreihentypologie, glosses in German) ride "genres"
    # (leaf categories, "; "-joined; the parent categories when a text
    # has no leaf) and fold through config/kind_map.yml.
    #
    # == Overlap with held Middle High German
    #
    # The Referenzkorpus Mittelhochdeutsch (rem) transcribes manuscripts
    # diplomatically; this source annotates printed editions. The same
    # works stand in both (title and author compared 2026-12-13): the
    # Annolied, Eilhart's Tristrant, Graf Rudolf, Reinhart Fuchs, Herzog
    # Ernst, Himmel und Hölle, Die jüngere Judith, the Kaiserchronik,
    # Priester Konrad's sermons, the Rolandslied, König Rother, Dietrichs
    # Flucht, Flore und Blanscheflur, Iwein, Frauendienst, the
    # Nibelungenlied, Parzival, the Renner, Gottfried's and Heinrich von
    # Freiberg's Tristan, Rennewart, the Engelthal Schwesternbuch, the
    # Prosa-Lancelot, Christi Hort, Sigenot, the Buch von guter Speise,
    # the Liet von Troye, the Leben des heiligen Ulrich and Hagen's Cologne
    # rhyme chronicle. Both are kept: a witness's diplomatic text and an
    # edition's critical text are different layers, and the annotations
    # differ (ReM's gold MWB lemmas, this source's concept links).
    #
    # == License (read first-hand 2026-12-13)
    #
    # LICENSE-DATA: "Data License: Creative Commons Attribution-
    # NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0)",
    # scope "tei/ … authority-files/ … data/"; the record's license field
    # cc-by-nc-sa-4.0 → nc.
    class Mhdbdb < Nabu::Adapter
      SLUG = "mhdbdb"
      LANGUAGE = "gmh"
      URN_PREFIX = "urn:nabu:mhdbdb:"
      RECORD = "23153903"
      RECORD_URL = "https://zenodo.org/records/#{RECORD}".freeze
      ZIP_NAME = "mhdbdb-tei-only-v1.1.0.zip"
      ZIP_URL = "https://zenodo.org/api/records/#{RECORD}/files/DigitalHumanitiesCraft/#{ZIP_NAME}/content".freeze
      # sha256 of the 218,684,946-byte zip, measured on the 2026-12-13
      # download (the record's md5 cb11020103e6e11a85a2130c11c19da8 agreed).
      RELEASE_SHA256 = "353d7d753d9ec8ae14dc6a93565bf69806ec4f7b15550f252746e9a0f1f18b9b"

      TEI_DIR = "tei"
      TEXT_FILE = /\A([A-Za-z0-9_]+)\.tei\.xml\z/
      LEXICON = File.join("authority-files", "lexicon.xml")
      WORKING_TABLE = File.join("docs", "data", "linecode-templates.csv")
      # The rejected grains (class note), counted by discovery_skips.
      REJECTED = {
        File.join("data", "*.json.gz") =>
          "pre-built search index derived from tei/ and authority-files/ (not text)",
        File.join("api", "texts", "*.json") =>
          "per-text JSON record, a projection of the TEI header (not text)"
      }.freeze

      # "Entstanden ca. 1200-1210." / "Entstanden um 1200/10." in the
      # header's editorial notes.
      COMPOSED = %r{\AEntstanden (?:ca\.|um) (\d{3,4})(?:\s*[-–/]\s*(\d{2,4}))?}
      YEARS = /\A(\d{4})(?:\s*[-–]\s*(\d{4}))?\z/

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "MHDBDB — Mittelhochdeutsche Begriffsdatenbank (Salzburg), TEI-XML repository v1.1.0",
        license: "CC BY-NC-SA 4.0 (LICENSE-DATA: \"Creative Commons Attribution-NonCommercial-ShareAlike " \
                 "4.0 International (CC BY-NC-SA 4.0)\" on tei/, authority-files/ and data/; Zenodo record " \
                 "23153903 license field cc-by-nc-sa-4.0; read 2026-12-13). The underlying e-texts stand " \
                 "under edition-specific rights; the nine texts marked restricted are not ingested. Cite: " \
                 "Zeppezauer-Wachauer, Katharina; Schmidt, Klaus M.: Mittelhochdeutsche Begriffsdatenbank " \
                 "(MHDBDB) – TEI-XML Repository, v1.1.0, 2026, doi:10.5281/zenodo.23153903",
        license_class: "nc",
        upstream_url: RECORD_URL,
        parser_family: "mhdbdb-tei",
        credit: "Mittelhochdeutsche Begriffsdatenbank (MHDBDB), Universität Salzburg — Zenodo 23153903."
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: ZIP_NAME, zip_url: ZIP_URL, metadata_url: nil,
                                            state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE)]
      end

      # +pin+ overrides the release sha (tests; a re-pin on a new version).
      def initialize(pin: RELEASE_SHA256)
        super()
        @pin = pin
      end

      # One ref per TEI text whose header does not restrict it, by urn.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir)[:taken].each(&block)
      end

      def discovery_skips(workdir)
        found = census(workdir)
        rejected = REJECTED.flat_map do |glob, why|
          files = Dir.glob(File.join(workdir, glob)).reject { |path| File.basename(path) == "index.json" }
          files.empty? ? [] : [[files.size, "#{File.dirname(glob)}/: #{files.size} × #{why}"]]
        end
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: found[:restricted].size + rejected.sum(&:first),
          unrecognized: found[:strays].size,
          notes: found[:restricted] + rejected.map(&:last) +
                 found[:strays].map { |name| "#{TEI_DIR}/#{name}: not a <SIGLE>.tei.xml text" }
        )
      end

      def parse(document_ref)
        workdir = File.dirname(document_ref.path, 2)
        lexicon = lexicon(workdir)
        parser = MhdbdbTeiParser.new(token: ->(attrs, form) { token(attrs, form, lexicon) })
        header = parser.header(document_ref.path)
        units = []
        census = parser.body(document_ref.path) { |unit| units << unit }
        raise ParseError, "#{document_ref.path}: no lines in <body>" if units.empty?

        refs, scheme, repeats = MhdbdbTeiParser.cite(units)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path, title: title(header),
          metadata: metadata(header, census, workdir).merge("citation" => scheme, "citation_repeats" => repeats)
        )
        seen = Hash.new(0)
        units.zip(refs).each { |unit, ref| document << passage(document_ref.id, unit, ref, seen, document.size) }
        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      # One immutable Zenodo zip, sha256-verified between download and any
      # tree mutation; a 304 replays the stored pin and touches nothing.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir, stream: true,
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: fetch_notes(fetch))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "mhdbdb fetch failed into #{workdir}: #{e.message}"
      end

      # lemma_id → orth and sense id → concept codes, from lexicon.xml
      # (32 MB upstream — streamed).
      class Lexicon
        CONCEPT = /concept_(\d+)\z/

        def initialize(path)
          @orths = {}
          @concepts = {}
          read(path) if File.file?(path)
        end

        def orth(lemma_id) = @orths[lemma_id]

        def concepts(sense_id) = @concepts[sense_id]

        def size = @orths.size

        private

        def read(path)
          entry = sense = nil
          orth = nil
          SourceRead.binary_file(path) do |io|
            Nokogiri::XML::Reader(io, path).each do |node|
              case node.node_type
              when Nokogiri::XML::Reader::TYPE_ELEMENT
                case node.local_name
                when "entry" then entry = node.attribute("xml:id")
                when "orth" then orth = +"" unless @orths.key?(entry)
                when "sense" then sense = node.attribute("xml:id")
                when "ptr"
                  code = node.attribute("target").to_s[CONCEPT, 1]
                  (@concepts[sense] ||= []) << code if sense && code
                end
              when Nokogiri::XML::Reader::TYPE_TEXT
                orth << node.value if orth
              when Nokogiri::XML::Reader::TYPE_END_ELEMENT
                case node.local_name
                when "orth"
                  @orths[entry] = Normalize.nfc(orth.strip) if orth && entry
                  orth = nil
                when "sense" then sense = nil
                when "entry" then entry = nil
                end
              end
            end
          end
        end
      end

      private

      def census(workdir)
        @censuses ||= {}
        dir = File.join(workdir, TEI_DIR)
        @censuses[[File.expand_path(workdir), Dir.exist?(dir) && File.mtime(dir)]] ||= build_census(dir)
      end

      def build_census(dir)
        found = { taken: [], restricted: [], strays: [] }
        return found unless Dir.exist?(dir)

        parser = MhdbdbTeiParser.new
        Dir.children(dir).sort.each do |name|
          path = File.join(dir, name)
          next unless File.file?(path)

          match = TEXT_FILE.match(name)
          next found[:strays] << name unless match

          header = parser.header(path)
          if header.status == "restricted"
            found[:restricted] << restricted_note(name, header)
          else
            found[:taken] << Nabu::DocumentRef.new(
              source_id: SLUG, id: "#{URN_PREFIX}#{match[1].downcase}", path: File.expand_path(path),
              metadata: { "sigle" => match[1] }
            )
          end
        end
        found[:taken].sort_by!(&:id)
        found
      end

      def restricted_note(name, header)
        "#{TEI_DIR}/#{name}: <availability status=\"restricted\"> (display #{header.display_marker.inspect}) — " \
          "the underlying edition is under copyright; the file restricts reuse beyond the dataset licence"
      end

      def lexicon(workdir)
        path = File.join(workdir, LEXICON)
        @lexicons ||= {}
        @lexicons[[path, File.file?(path) && File.mtime(path)]] ||= Lexicon.new(path)
      end

      # {form, lemma, lemma_id, pos, sense, concepts} (class note), nils dropped.
      def token(attrs, form, lexicon)
        lemma_id = attrs["lemmaRef"]&.split("#")&.last
        senses = attrs["ana"].to_s.split.map { |ref| ref.split("#").last }
        concepts = senses.flat_map { |sense| lexicon.concepts(sense) || [] }.uniq
        {
          "form" => Normalize.nfc(form), "lemma" => lemma_id && lexicon.orth(lemma_id),
          "lemma_id" => lemma_id, "pos" => attrs["pos"],
          "sense" => (senses.join(" ") unless senses.empty?),
          "concepts" => (concepts unless concepts.empty?)
        }.compact
      end

      def passage(urn, unit, ref, seen, sequence)
        count = (seen[ref] += 1)
        ref = "#{ref}:b#{count}" if count > 1
        annotations = { "tokens" => unit.tokens }
        annotations["unit"] = unit.kind.to_s unless %i[verse line].include?(unit.kind)
        Nabu::Passage.new(urn: "#{urn}:#{ref}", language: LANGUAGE, text: Normalize.nfc(unit.text),
                          annotations: annotations, sequence: sequence)
      end

      def title(header)
        author = header.authors.map { |a| a["name"] }.reject { |name| name.empty? || name == "Anonym" }
        base = author.empty? ? header.title : "#{author.join(' & ')}: #{header.title}"
        "#{base} [#{header.sigle}]"
      end

      def metadata(header, census, workdir)
        {
          "sigle" => header.sigle, "work_id" => header.work_id,
          "titles" => header.titles.uniq,
          "author" => header.authors.map { |a| a["name"] }.join(" & "),
          "author_refs" => header.authors.filter_map { |a| a["ref"]&.split("#")&.last },
          "ids" => (header.ids unless header.ids.empty?),
          "edition" => (header.edition unless header.edition.empty?), "etext" => header.etext,
          "licence" => header.licence, "languages" => (header.languages if header.languages != [LANGUAGE]),
          "genres" => genre_value(header), "editorial_notes" => (header.notes unless header.notes.empty?),
          "date" => date(header, workdir),
          "tokens" => census.words, "lemmatized_tokens" => census.lemmatized,
          "bare_text_pieces" => (census.bare_text if census.bare_text.positive?),
          "gaps" => (census.gaps if census.gaps.positive?),
          "zenodo_record" => RECORD
        }.compact
      end

      def genre_value(header)
        labels = header.genres.empty? ? header.genre_parents : header.genres
        labels.empty? ? nil : labels.uniq.join("; ")
      end

      # Composition (the header's note, else the working table) before the
      # edition's imprint year (class note).
      def date(header, workdir)
        header_composition(header) || table_composition(header.sigle, workdir) || edition_date(header)
      end

      def header_composition(header)
        header.notes.each do |note|
          match = COMPOSED.match(note) or next
          first = Integer(match[1], 10)
          last = match[2] ? widen(first, match[2]) : first
          return { "not_before" => first, "not_after" => last, "class" => "composition", "raw" => note }
        end
        nil
      end

      # "1200/10" → 1210: a short second year completes the first's century.
      def widen(first, digits)
        return Integer(digits, 10) if digits.size == 4

        Integer(first.to_s[0, 4 - digits.size] + digits, 10)
      end

      def table_composition(sigle, workdir)
        row = working_table(workdir)[sigle] or return nil
        from = row["Datum von"].to_s.strip
        to = row["Datum bis"].to_s.strip
        return nil unless from.match?(/\A\d{3,4}\z/) && to.match?(/\A\d{3,4}\z/)

        quote = [row["Datum Zitat VL"], row["Datum Zitat GND"]].map { |q| q.to_s.gsub(/\s+/, " ").strip }
                                                               .find { |q| q.size > 1 }
        deviation = row["Datum Abweichung"].to_s.strip
        raw = "Datum von #{from} bis #{to}#{", Abweichung #{deviation}" unless deviation.empty?}"
        { "not_before" => Integer(from, 10), "not_after" => Integer(to, 10), "class" => "composition",
          "raw" => raw, "quote" => quote }.compact
      end

      def edition_date(header)
        year = header.edition["year"] or return nil
        match = YEARS.match(year) or return nil
        { "not_before" => Integer(match[1], 10), "not_after" => Integer(match[2] || match[1], 10),
          "class" => "edition", "raw" => year }
      end

      # sigle → row of the project's working table (docs/data/linecode-templates.csv).
      def working_table(workdir)
        path = File.join(workdir, WORKING_TABLE)
        @tables ||= {}
        @tables[[path, File.file?(path) && File.mtime(path)]] ||=
          if File.file?(path)
            CSV.parse(SourceRead.utf8_file(path, label: "MHDBDB working table"), col_sep: ";", headers: true)
               .to_h { |row| [row["ID"], row.to_h] }
          else
            {}
          end
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "mhdbdb: downloaded #{ZIP_NAME} misses the release sha256 pin (expected #{@pin}, got " \
              "#{fetch.sha}) — Zenodo record #{RECORD} is versioned-immutable; read #{RECORD_URL} and " \
              "re-pin only after re-censusing"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "zenodo #{RECORD} sha256 pin verified (md5 #{fetch.md5})"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
