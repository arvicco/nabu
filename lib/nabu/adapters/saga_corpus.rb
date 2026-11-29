# frozen_string_literal: true

require_relative "mim_xml_parser"

module Nabu
  module Adapters
    # The Saga Corpus (Fornritin) — Sigrún Helgadóttir and Starkaður
    # Barkarson, the Árni Magnússon Institute for Icelandic Studies
    # (CLARIN-IS hdl 20.500.12537/32, issued 2018-06-01): the Old Icelandic
    # narrative prose — the family sagas and þættir of the Svart á hvítu
    # Íslendinga sögur (1985–1986), Sturlunga saga (1988), Snorri's
    # Heimskringla (Mál og menning 1991) and Landnámabók in Sturlubók
    # (Jakob Benediktsson 1968) — 1,511,275 words, every word POS-tagged
    # (Stagger, MIM-GOLD-trained; the release estimates 93.5% accuracy)
    # and lemmatized (Nefnir). Tagged and lemmatized only: no syntax.
    #
    # == SPELLING: normalized to MODERN Icelandic — declared
    #
    # The deposit, verbatim: "The spelling was normalized to Modern
    # Icelandic spelling and some inflectional endings were changed to
    # Modern Icelandic form" (Landnámabók "normalized to Modern Icelandic
    # spelling in the same way as the other texts"). The words and syntax
    # are the medieval works'; the orthography — and some endings — are the
    # reading editions' modern Icelandic. Every document says so in
    # metadata "orthography" (modernized) and "rendering"; this is never a
    # diplomatic or normalized-Old-Norse witness, and canonical means this
    # edition's spelling, held verbatim.
    #
    # == Upstream's delivery grains (census of the release, 2026-11-29)
    #
    # The item serves two bitstreams: "Saga Corpus.zip" (9,599,684 bytes,
    # "pos-tagged and lemmatized xml files", MD5 79cd7028…) and
    # saga_corpus_metadata.zip (one 12,799-byte xlsx text list — the same
    # titles the file headers carry; not fetched). The zip holds one top
    # directory, "Saga Corpus/", with 50 files:
    # - F<2 chars>.xml (49) — one text each → THE DOCUMENT GRAIN,
    #   urn:nabu:saga-corpus:<mimDoc id downcased> (urn:nabu:saga-corpus:f04,
    #   Brennu-Njáls saga). The id is upstream's own (idno type="mim").
    # - sagHdr.xml — the corpus header (project description, tagset
    #   legend, no text): SKIPPED BY RULE, read for these notes.
    # Anything else counts UNRECOGNIZED.
    #
    # == Grain: one passage per sentence
    #
    # A file is <div1 part> → <div2 chapter> → <p> → <s> → <w>/<c>. The
    # sentence is the corpus's own analysis unit (IceNLP's segmentation,
    # what the tagger read) and the finest numbered element; a chapter
    # averages 465 words, too coarse to cite. Passage urns:
    # <doc-urn>:<part ordinal>.<chapter n>.<p n>.<s n> — the part is the
    # 1-based <div1> ordinal (its n is a name: "main", Heimskringla's
    # 18 sagas, Íslendinga þættir's 58 tales), the part name rides the
    # passage annotations; <s> numbering restarts per paragraph, so the
    # paragraph stays in the urn. Two chapter labels are not numbers
    # (Gunnlaugs saga's "Formáli", Landnámabók's "179_2"): folded to a
    # urn-safe slug (formali, 179_2), verbatim in the annotations.
    # Sentences of punctuation only (51 in the release) mint no passage —
    # counted on their documents as "punctuation_only_sentences".
    #
    # == Reconciliation (dry parse of the pinned zip, 2026-11-29)
    #
    # The deposit advertises "41 texts" of family sagas plus Sturlunga,
    # Heimskringla and Landnámabók and 1,511,275 words; the corpus header
    # says "This corpus contains 49 texts … each text in one file": 49
    # documents (the 46 Íslendingasögur files carry Gísla and Ljósvetninga
    # saga in two redactions, Hallfreðar saga from two manuscripts, two
    # single þættir and the Íslendinga þættir collection as files of their
    # own; plus Heimskringla, Sturlunga, Landnámabók), 101,308 passages from
    # 101,359 sentences (51 punctuation-only), 1,511,275 words — the
    # deposit's own size, every word lemmatized; 1 skipped by rule
    # (sagHdr.xml), 0 unrecognized, 0 errors. Every file's word count
    # equals its header's tagUsage declaration ("declared_words").
    #
    # == Mined axes
    #
    # - Date: the files carry no date of composition — only the modern
    #   edition's imprint year (1968–1991) and the 2018 processing date.
    #   The imprint year rides as the :structured envelope with class
    #   EDITION (the jaschke/aozora precedent: it dates the print, never
    #   the text — lect date-banding ignores the edition class); a
    #   composition-era table is not upstream's to give.
    # - Kind: the monograph the text comes from ("collection":
    #   Íslendingasögur I/II, Sturlunga saga, Heimskringla, Landnámabók -
    #   Sturlubók), folded in config/kind_map.yml.
    # - Title, work title, author (Heimskringla's Snorri Sturluson, the one
    #   named), editors, publisher, imprint place: verbatim from the header.
    # - Lect: isl, bare (below). Place: none — the imprint place is the
    #   edition's (Reykjavík), never the work's.
    #
    # == License
    #
    # The CLARIN-IS record: "Creative Commons - Attribution 4.0
    # International (CC BY 4.0)" — the deposit's licence, the one this
    # source takes. The file headers say CC BY 3.0 and the corpus header
    # CC_BY-SA_3.0 (both verbatim in MANIFEST.license); every one is an
    # attribution licence → attribution.
    #
    # == fetch / sync policy
    #
    # ONE zip, sha256-pinned and checked BETWEEN download and any tree
    # mutation (the icepahc ZipFetch mold); the single top directory maps
    # onto the workdir. The deposit is a frozen 2018 release → frozen.
    class SagaCorpus < Nabu::Adapter
      SLUG = "saga-corpus"
      ZIP_URL = "https://repository.clarin.is/repository/xmlui/bitstream/handle/20.500.12537/32/" \
                "Saga%20Corpus.zip?sequence=1&isAllowed=y"
      # sha256 of the 9,599,684-byte "Saga Corpus.zip" (MD5
      # 79cd702887219a36d150f743396b5fb2, as the record states),
      # downloaded 2026-11-29.
      RELEASE_SHA256 = "8f148ce4ccf9991b633322b9c681079d46dd524e0ef350af1bafd13667fa50ce"
      LANGUAGE = "isl"
      URN_PREFIX = "urn:nabu:saga-corpus:"
      TEXT_FILE = /\AF[0-9A-Z]{2}\.xml\z/
      CORPUS_HEADER = "sagHdr.xml"
      HOUSEKEEPING = [ATTIC_DIRNAME, Nabu::ZipFetch::STATE_FILE].freeze

      RENDERING = "The spelling was normalized to Modern Icelandic spelling and some inflectional endings " \
                  "were changed to Modern Icelandic form."

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "The Saga Corpus (Fornritin) — Old Icelandic sagas, tagged and lemmatized, modern spelling",
        license: "CC BY 4.0. The CLARIN-IS record (hdl 20.500.12537/32), verbatim: \"This item is Publicly " \
                 "Available and licensed under: Creative Commons - Attribution 4.0 International (CC BY 4.0)\". " \
                 "The file headers: \"This text is available for use in language research and language " \
                 "technology projects world wide with the CC BY 3.0 license\"; the corpus header sagHdr.xml: " \
                 "\"CC_BY-SA_3.0\". Publisher: the Árni Magnússon Institute for Icelandic Studies",
        license_class: "attribution",
        upstream_url: "http://hdl.handle.net/20.500.12537/32",
        parser_family: "mim-xml",
        credit: "Sigrún Helgadóttir and Starkaður Barkarson, The Saga Corpus (Fornritin), CLARIN-IS, the Árni " \
                "Magnússon Institute for Icelandic Studies, 2018 (hdl 20.500.12537/32)"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "Saga Corpus.zip", zip_url: ZIP_URL, metadata_url: nil, state_subdir: ""
        )]
      end

      # The letters a diacritic strip leaves outside ASCII.
      URN_LETTERS = { "þ" => "th", "ð" => "d", "æ" => "ae", "ø" => "o", "ö" => "o" }.freeze

      # A non-numeric chapter label → a urn-safe slug ("Formáli" →
      # formali); digits and underscores pass unchanged.
      def self.urn_segment(label)
        Normalize.nfc(label.to_s).downcase.gsub(/[þðæøö]/, URN_LETTERS).unicode_normalize(:nfd)
                 .gsub(/\p{Mn}/, "").gsub(/[^a-z0-9_]+/, "-").gsub(/\A-|-\z/, "")
      end

      # +pin+ overrides the release sha (tests; a future re-pin drill).
      def initialize(pin: RELEASE_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        texts(workdir).each do |name|
          id = name.delete_suffix(".xml")
          block.call(Nabu::DocumentRef.new(
                       source_id: SLUG, id: "#{URN_PREFIX}#{id.downcase}",
                       path: File.expand_path(File.join(workdir, name)), metadata: { "file" => name, "mim_id" => id }
                     ))
        end
      end

      def discovery_skips(workdir)
        skipped = []
        unknown = []
        files(workdir).each do |rel|
          next if TEXT_FILE.match?(rel)
          next skipped << "#{rel}: the corpus-level header (project, tagset legend) — no text" if rel == CORPUS_HEADER

          unknown << "#{rel}: not a release grain — unrecognized, review"
        end
        DiscoverySkips.new(skipped_by_rule: skipped.size, unrecognized: unknown.size, notes: skipped + unknown)
      end

      def parse(document_ref)
        parser = MimXmlParser.new(document_ref.path)
        sentences = []
        punctuation_only = 0
        header = parser.each_sentence do |sentence|
          next punctuation_only += 1 if sentence.tokens.none? { |token| token.key?("lemma") }

          sentences << sentence
        end
        raise ParseError, "#{document_ref.path}: no teiHeader" unless header

        build(document_ref, header, sentences, punctuation_only)
      rescue MimXmlParser::Error, Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir,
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
        raise Nabu::FetchError, "saga-corpus fetch failed into #{workdir}: #{e.message}"
      end

      private

      def build(document_ref, header, sentences, punctuation_only)
        fields = header.fields
        if header.id && header.id != document_ref.metadata.fetch("mim_id")
          raise ParseError, "#{document_ref.path}: header idno #{header.id} disagrees with the file name"
        end

        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: fields["title"],
                                      canonical_path: document_ref.path,
                                      metadata: document_metadata(document_ref, fields, sentences, punctuation_only))
        sentences.each_with_index do |sentence, sequence|
          document << passage(document_ref.id, sentence, sequence)
        end
        document
      end

      def document_metadata(document_ref, fields, sentences, punctuation_only)
        metadata = fields.except("mim_id", "declared_words", "edition_year")
        metadata["file"] = document_ref.metadata.fetch("file")
        metadata["mim_id"] = document_ref.metadata.fetch("mim_id")
        metadata["orthography"] = "modernized"
        metadata["rendering"] = RENDERING
        metadata["words"] = sentences.sum { |s| s.tokens.count { |token| token.key?("lemma") } }
        declared = fields["declared_words"]
        metadata["declared_words"] = Integer(declared, 10) if declared&.match?(/\A\d+\z/)
        metadata["punctuation_only_sentences"] = punctuation_only if punctuation_only.positive?
        year = fields["edition_year"]
        if year&.match?(/\A\d{4}\z/)
          metadata["edition_year"] = Integer(year, 10)
          metadata["date"] = { "not_before" => Integer(year, 10), "not_after" => Integer(year, 10),
                               "raw" => "#{year} (the edition's imprint)", "class" => "edition" }
        end
        metadata
      end

      def passage(doc_urn, sentence, sequence)
        chapter = sentence.chapter.to_s
        tail = [sentence.part, self.class.urn_segment(chapter), sentence.paragraph, sentence.number].join(".")
        annotations = { "part" => sentence.part_name, "chapter" => chapter, "paragraph" => sentence.paragraph,
                        "sentence" => sentence.number, "tokens" => sentence.tokens }.compact
        Nabu::Passage.new(urn: "#{doc_urn}:#{tail}", language: LANGUAGE, text: sentence.text,
                          annotations: annotations, sequence: sequence)
      end

      def texts(workdir)
        files(workdir).grep(TEXT_FILE)
      end

      def files(workdir)
        return [] unless File.directory?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).sort.select do |rel|
          File.file?(File.join(workdir, rel)) && HOUSEKEEPING.none? { |h| rel == h || rel.start_with?("#{h}/") }
        end
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "saga-corpus: downloaded zip misses its sha256 pin (expected #{@pin}, got #{fetch.sha}) — the " \
              "bitstream at #{ZIP_URL} changed; review the CLARIN-IS record and re-pin RELEASE_SHA256 only " \
              "after reading it (owner decision)"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "Saga Corpus.zip sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
