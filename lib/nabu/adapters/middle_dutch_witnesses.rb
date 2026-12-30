# frozen_string_literal: true

require_relative "mvn_tei_parser"
require_relative "../fetch/file_fetch"
require_relative "../zip_reader"

module Nabu
  module Adapters
    # middle-dutch-witnesses — "Witnessing Middle Dutch Textual Traditions.
    # Diplomatic Transcriptions of Dietsche Catoen, Scolastica, and Karel
    # ende Elegast" (Sofie Moors, Nicky Voorneveld; data paper Moors,
    # Voorneveld & Van Dalen-Oskam 2025), the controlcorpus repository as
    # archived on Zenodo, record 15064631 (DOI 10.5281/zenodo.15064631, v1,
    # 2025-03-21; concept DOI 10.5281/zenodo.10245412). Every surviving
    # manuscript and printed witness of two Middle Dutch texts and five
    # samples of a third, transcribed letter for letter: the Dietsche Catoen
    # (the Disticha Catonis in Middle Dutch verse; 19 witnesses, from the
    # Oudenaarde miscellany of about 1290 to the censored prints), Karel ende
    # Elegast (the Charlemagne romance; 14 witnesses, the Vercelli fragment
    # to the Antwerp prints of the sixteenth century) and Jacob van
    # Maerlant's Rijmbijbel, called Scolastica (15 manuscripts, five passages
    # each: Eve, Deborah, Judith, the New Testament, Josephus). About 29,000
    # verses; the library had no witness-by-witness Middle Dutch literature
    # before.
    #
    # == What the text is (the README and the files, read 2026-12-30)
    #
    # "hyper-diplomatic transcriptions": the editors keyed each witness by
    # hand in a marked-up working text (rich_txt) and generated MVN TEI
    # from it (the txt2xml notebook); the Elegast witnesses are "based on
    # Duinhoven, A. M. (1969). Karel ende Elegast. Diplomatische uitgave"
    # (each header's publicationStmt). Abbreviations are kept AND expanded
    # (<choice><abbr>/<expan>), capitals sized (<hi rend="capitalsizeN">),
    # damage, deletions, additions and doubtful letters marked. The passage
    # text is the READING form — the editors' expansions, deletions left
    # out, a wholly damaged verse "[...]" — so a search finds "ende" where
    # the scribe wrote en̄; the DIPLOMATIC form (the abbreviation marks as
    # written, by the MVN character declaration) rides annotation
    # "diplomatic" whenever it differs (the mvn-tei family). Nothing else is
    # changed: spelling, capitals and punctuation are the witness's.
    #
    # == Delivery grains (the record's one file, censused 2026-12-30)
    #
    # The record serves one zip, SofieMoors/controlcorpus-v1.zip (8,477,837
    # B), a git archive of the repository: 525 files under
    # SofieMoors-controlcorpus-19898df/. ACCEPTED: <work>/data/xml/xml_<sigil>.xml
    # (48: 19 Catoen, 14 Elegast, 15 Scolastica), the one form carrying folio,
    # line, strophe and both readings. Skipped by rule, each a rendering of
    # the same witnesses or the tooling: plain_txt (48, text exports made
    # from the xml), rich_txt (101, the editors' working transcriptions the
    # xml is generated from, with headers and footers), tmp (55, the export
    # notebook's intermediate copies), html (192, abbreviated and expanded
    # renderings), xlsx (3, the synoptic tables), viz (9, plots), mvn (48,
    # the encoding framework), the xml folder's charDecl and HTML previews
    # (7), scripts (12 notebooks), the README and .gitignore. Anything else
    # is unrecognized.
    #
    # == Identity: document = witness
    #
    # urn:nabu:middle-dutch-witnesses:<work>-<sigil> (catoen, elegast,
    # scolastica; the editors' sigla verbatim, case kept: catoen-D is the
    # 1500 Antwerp incunable, catoen-d1 a later print). Passage = verse,
    # cited by the editors' verse number with the sigil dropped — KE_0001,
    # III.22_0002, sample3_17635 ("," → ".") — so one citation names the
    # same verse in every witness of a work: the synoptic key. A verse the
    # witness writes twice (a distich copied again; 21 cases) keeps both
    # copies, the second cited "-2". A verse the witness lacks is an
    # upstream note ("Line_number 0041 is missing"): no passage, counted in
    # metadata verses_missing.
    #
    # == Reconciliation (the full zip, 2026-12-30)
    #
    # 48 xml files = 48 documents; 28,643 verses = 28,643 passages (the
    # README's "almost 29,000 verses"); 477 members skipped by rule, 0
    # unrecognized.
    #
    # == Axes
    #
    # Date: each witness's origDate — its typed notBefore/notAfter when both
    # are filled, else the wording ("1380-1400", "ca. 1478", "Around 1400",
    # "After 1350 or 1400-1450" → the envelope of the alternatives); the
    # copying or printing date of the witness (:structured, no class). 41
    # of 48 dated; the seven later Catoen prints (d1–d6, G) state no year.
    # Place: origPlace, the witness's origin as the editors give it
    # ("Delft", "Brabant(?)", "Southwest-Brabant"), uncertainty marks kept;
    # the holding library rides "shelfmark"/"holdings", never a place.
    # Lect: dum (Middle Dutch) for every witness dated to 1500 or earlier —
    # the registry band's ceiling, the dbnl convention; nl for the witnesses
    # dated after 1500 (staged into nl:early by their dates) and for the
    # seven undated prints, which open with a censor's approbation ("Dit
    # boecxken is gheuisiteert … byden eerweerdighen heer Symon de Planen")
    # and come from the Verdussen and Stroobant presses — early-modern
    # printings (UNDATED_PRINTS). Kind: the work (kind_map).
    #
    # == License (read first-hand 2026-12-30)
    #
    # The record's license field reads cc-by-4.0; its description (and the
    # README) say "licensed under a CC-BY-SA license". The stricter reading
    # is taken: CC BY-SA → attribution.
    class MiddleDutchWitnesses < Nabu::Adapter
      URN_PREFIX = "urn:nabu:middle-dutch-witnesses:"
      RECORD = "15064631"
      DOI = "10.5281/zenodo.15064631"
      ZIP_NAME = "controlcorpus-v1.zip"
      ZIP_URL = "https://zenodo.org/api/records/#{RECORD}/files/SofieMoors/#{ZIP_NAME}/content".freeze
      # The record's own published checksum (2026-12-30 download).
      ZIP_MD5 = "021b05ee23e93ff1017784a01570728e"

      MIDDLE_DUTCH = "dum"
      DUTCH = "nl"
      # The registry's dum band ceiling (nabu-lects: Middle Dutch to ca. 1500).
      MIDDLE_DUTCH_CEILING = 1500

      Work = Data.define(:folder, :key, :title)
      WORKS = {
        "dietschecatoen" => Work.new(folder: "dietschecatoen", key: "catoen", title: "Dietsche Catoen"),
        "karelendeelegast" => Work.new(folder: "karelendeelegast", key: "elegast", title: "Karel ende Elegast"),
        "scolastica" => Work.new(folder: "scolastica", key: "scolastica", title: "Rijmbijbel (Scolastica)")
      }.freeze

      # The undated Catoen prints (msName "Print Verdussen, d1", "Print
      # Stroobant, edition 1, d3" …; G in the same Liberna collection) —
      # each opens with the censor's approbation.
      UNDATED_PRINTS = %w[catoen-d1 catoen-d2 catoen-d3 catoen-d4 catoen-d5 catoen-d6 catoen-G].freeze

      WITNESS_MEMBER = %r{\A[^/]+/(dietschecatoen|karelendeelegast|scolastica)/data/xml/xml_([A-Za-z0-9]+)\.xml\z}
      SKIPPED = [
        [%r{\A[^/]+/[^/]+/data/plain_txt/}, "plain-text export generated from the xml"],
        [%r{\A[^/]+/[^/]+/data/rich_txt/}, "the editors' working transcription the xml is generated from"],
        [%r{\A[^/]+/[^/]+/data/tmp/}, "the export notebook's intermediate copy of the xml"],
        [%r{\A[^/]+/[^/]+/data/html/}, "an HTML rendering of a witness"],
        [%r{\A[^/]+/[^/]+/data/xlsx/}, "the synoptic table of the witnesses"],
        [%r{\A[^/]+/[^/]+/data/viz/}, "a plot"],
        [%r{\A[^/]+/[^/]+/data/mvn/}, "the MVN encoding framework"],
        [%r{\A[^/]+/[^/]+/data/xml/(charDecl/|simple(html)?\.html\z)}, "a character declaration or HTML preview"],
        [%r{\A[^/]+/[^/]+/scripts/}, "a conversion notebook"],
        [%r{\A[^/]+/(README\.md|\.gitignore)\z}, "repository furniture"]
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "middle-dutch-witnesses",
        name: "Witnessing Middle Dutch Textual Traditions — diplomatic transcriptions of the Dietsche " \
              "Catoen, Karel ende Elegast and the Rijmbijbel (Moors, Voorneveld)",
        license: "CC BY-SA — the record's description and README (\"licensed under a CC-BY-SA license\"; " \
                 "the record's license field reads cc-by-4.0, the stricter reading is taken), read " \
                 "2026-12-30. Cite: Moors, S., Voorneveld, N. & Van Dalen-Oskam, K. (2025), Witnessing " \
                 "Middle Dutch Textual Traditions. Diplomatic Transcriptions of Dietsche Catoen, Scolastica, " \
                 "and Karel ende Elegast; data https://zenodo.org/records/15064631, doi:10.5281/zenodo.15064631.",
        license_class: "attribution",
        upstream_url: "https://zenodo.org/records/#{RECORD}",
        parser_family: "mvn-tei"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: ZIP_NAME, zip_url: ZIP_URL, metadata_url: nil,
                                            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE)]
      end

      # Year bounds of an origDate's wording: [first, last] over every
      # four-digit year it names (dates written d/m/yyyy included); a single
      # year is a one-year envelope unless the wording leaves it open
      # ("1493-", "after 07/1496" → [year, nil]). nil when no year is named.
      def self.year_bounds(raw)
        years = raw.to_s.scan(/(?<!\d)(\d{4})(?!\d)/).flatten.map { |y| Integer(y, 10) }
        return nil if years.empty?
        return [years.first, nil] if years.size == 1 && raw.match?(/\A\s*after\b|-\s*\z/i)

        years.minmax
      end

      # +pin+ overrides the zip's md5 (tests; a re-pin on a new record version).
      def initialize(pin: ZIP_MD5)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = zip_path(workdir) or return
        census(path)[:witnesses].map do |key, (folder, sigil, _entry)|
          Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{key}", path: File.expand_path(path),
                                metadata: { "work" => folder, "witness" => sigil })
        end.sort_by(&:id).each(&block)
      end

      def discovery_skips(workdir)
        path = zip_path(workdir) or return DiscoverySkips.new
        census = census(path)
        DiscoverySkips.new(
          skipped_by_rule: census[:skipped].size, unrecognized: census[:strays].size,
          notes: census[:skipped].map { |name, why| "#{name}: #{why}" } +
                 census[:strays].map { |name| "#{name}: not a witness file of the corpus" }
        )
      end

      def parse(document_ref)
        work = WORKS.fetch(document_ref.metadata.fetch("work"))
        sigil = document_ref.metadata.fetch("witness")
        key = "#{work.key}-#{sigil}"
        _, _, entry = census(document_ref.path)[:witnesses].fetch(key)
        xml = SourceRead.utf8_member(reader_for(document_ref.path), entry, label: document_ref.path)
        witness = MvnTeiParser.new.parse_xml(xml, label: "#{work.folder} #{sigil}")
        date = date_of(witness)
        language = language_for(key, date)
        document = Nabu::Document.new(urn: document_ref.id, language: language, canonical_path: document_ref.path,
                                      title: title_for(work, sigil, witness),
                                      metadata: metadata_for(work, sigil, witness, date))
        append_verses(document, witness, sigil, language)
        raise Nabu::ParseError, "#{document_ref.id}: no verses" if document.empty?

        document
      rescue Nabu::ZipReader::Error, Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      # One zip, md5-verified against the record BETWEEN download and any
      # tree mutation; a 304 replays the stored pin and touches nothing.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::FileFetch.new(url: ZIP_URL, dir: workdir, filename: ZIP_NAME,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        notes = fetch.not_modified? ? "not modified (304)" : "md5 pin verified, sha256 #{fetch.sha}"
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now,
                              notes: [notes, attic_notes(fetch.atticked)].compact.join("; "))
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "middle-dutch-witnesses fetch failed into #{workdir}: #{e.message}"
      end

      private

      def zip_path(workdir)
        path = File.join(workdir, ZIP_NAME)
        File.file?(path) ? path : nil
      end

      def reader_for(path)
        @readers ||= {}
        @readers[[path, File.mtime(path)]] ||= SourceRead.zip_file(path)
      end

      # {witnesses: {key => [folder, sigil, entry]}, skipped: [[name, why]], strays: [names]}.
      def census(path)
        @censuses ||= {}
        @censuses[[path, File.mtime(path)]] ||= build_census(reader_for(path))
      end

      def build_census(reader)
        witnesses = {}
        skipped = []
        strays = []
        reader.entries.each do |entry|
          name = entry.name.dup.force_encoding(Encoding::UTF_8)
          next if name.end_with?("/")

          if (match = WITNESS_MEMBER.match(name))
            witnesses["#{WORKS.fetch(match[1]).key}-#{match[2]}"] = [match[1], match[2], entry]
          elsif (rule = SKIPPED.find { |pattern, _| pattern.match?(name) })
            skipped << [name, rule.last]
          else
            strays << name
          end
        end
        { witnesses: witnesses, skipped: skipped.sort, strays: strays.sort }
      end

      # The typed bounds when both are filled, else the wording's years.
      def date_of(witness)
        raw = witness.orig_date.to_s
        typed = [witness.not_before, witness.not_after].map { |v| v.to_s.strip }
        bounds = if typed.all? { |v| v.match?(/\A\d{4}\z/) }
                   typed.map { |v| Integer(v, 10) }
                 else
                   self.class.year_bounds(raw)
                 end
        return nil if bounds.nil?

        { "not_before" => bounds.first, "not_after" => bounds.last, "raw" => raw }
      end

      def language_for(key, date)
        return DUTCH if date.nil? && UNDATED_PRINTS.include?(key)
        return MIDDLE_DUTCH if date.nil?

        date.fetch("not_before") <= MIDDLE_DUTCH_CEILING ? MIDDLE_DUTCH : DUTCH
      end

      def shelfmark(holding)
        [holding.settlement, holding.institution, holding.idno].compact.reject(&:empty?).join(", ")
      end

      def title_for(work, sigil, witness)
        first = witness.holdings.first
        where = first ? " (#{shelfmark(first)})" : ""
        "#{work.title} — witness #{sigil}#{where}"
      end

      def metadata_for(work, sigil, witness, date)
        first = witness.holdings.first
        {
          "work" => work.title,
          "witness" => sigil,
          "ms_name" => witness.ms_name,
          "shelfmark" => first && shelfmark(first),
          "other_copies" => (witness.holdings.drop(1).map { |h| shelfmark(h) } if witness.holdings.size > 1),
          "form" => witness.form.to_s.empty? ? nil : witness.form,
          "date" => date,
          "orig_place" => witness.orig_place.to_s.empty? ? nil : witness.orig_place,
          "verses_missing" => (witness.missing if witness.missing.positive?),
          "zenodo_record" => RECORD,
          "doi" => DOI
        }.compact
      end

      def append_verses(document, witness, sigil, language)
        seen = Hash.new(0)
        witness.verses.each do |verse|
          base = verse.n.delete_prefix("#{sigil}_").tr(",", ".")
          seen[base] += 1
          citation = seen[base] == 1 ? base : "#{base}-#{seen[base]}"
          append(document, citation, verse, language)
        end
      end

      def append(document, citation, verse, language)
        text = Normalize.nfc(verse.reading)
        diplomatic = Normalize.nfc(verse.diplomatic)
        annotations = { "verse" => verse.n, "folio" => verse.folio, "line" => verse.line,
                        "strophe" => verse.strophe, "part" => verse.part }.compact
        annotations["diplomatic"] = diplomatic unless diplomatic == text
        annotations["deleted"] = verse.deleted unless verse.deleted.empty?
        urn = "#{document.urn}:#{citation}"
        document << Nabu::Passage.new(
          urn: urn, language: language, text: text,
          text_normalized: Normalize.passage_form(text, language: language, urn: urn),
          annotations: annotations, sequence: document.size
        )
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.md5 == @pin

        raise Nabu::FetchError,
              "middle-dutch-witnesses: #{ZIP_NAME} misses the record's published md5 (expected #{@pin}, got " \
              "#{fetch.md5}) — Zenodo files are immutable, so this is corruption or a new record " \
              "version; read https://doi.org/#{DOI} and re-pin ZIP_MD5 only after re-censusing"
      end
    end
  end
end
