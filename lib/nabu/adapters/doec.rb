# frozen_string_literal: true

require_relative "doec_sgml_parser"

module Nabu
  module Adapters
    # DOEC — the Dictionary of Old English Corpus in Electronic Form, 2000
    # release (Dictionary of Old English project, University of Toronto; ed.
    # Antonette diPaolo Healey; computing Richard L. Venezky and Peter
    # Mielke): "a complete record of surviving Old English except for some
    # variant manuscripts of individual texts" (doc/corpus.pdf) — 3,037
    # texts, poetry, prose, interlinear glosses, glossaries and inscriptions
    # from c. 600 to c. 1150, each in the edition the Healey-Venezky List of
    # Texts names. Deposited in the Oxford Text Archive (OTA 2488, the
    # corpus header's own idno OTA 163) and served from the Oxford LLDS
    # repository.
    #
    # == Upstream's delivery grains (the pinned zip, census 2026-12-20)
    #
    # 2488.zip unpacks flat (no wrapper directory): 6,139 files under four
    # directories and the CD-ROM's root.
    # - sgml-corpus/T<number>.sgml (3,037) → THE DOCUMENT GRAIN: one TEI P3
    #   text per file, read by DoecSgmlParser. urn:nabu:doec:<Cameron
    #   number> (T00160.sgml → urn:nabu:doec:A3.6): the number in the
    #   header's <idno>, Cameron's "A List of Old English Texts" (1973) —
    #   the identifier the Dictionary, YCOE's Text Information records and
    #   ASPR's poem ids all cite. Unique across the 3,037 (census), verbatim
    #   (case and dots: B2.4.2.A). The text number T00160 rides as metadata.
    # - sgml-corpus/corpus.sgml, corpus.ent, textlist.sgml (3) → skipped by
    #   rule: the corpus header that includes every text by entity, the
    #   entity declarations (the reader's decoding table) and the text list
    #   (entity → Cameron number and short title — what each text's own
    #   header states).
    # - html/T<number>.htm (3,037) → skipped by rule: the HTML rendering of
    #   the same texts; html/toc-*.htm (27), changes.htm and credits.htm →
    #   the HTML index and documentation pages.
    # - doc/ (8: the corpus manual and the change list, PDF and PostScript),
    #   images/ (21: the HTML rendering's glyph images) and the four root
    #   files (README.txt, corpus.htm, AUTORUN.INF, autorun.exe) →
    #   documentation and CD-ROM furniture, skipped by rule.
    # Reconciliation: 3,037 accepted + 3,102 skipped by rule (3 + 3,066 + 8
    # + 21 + 4) = the 6,139 files; 3,037 = the corpus header's own count
    # ("ca. 40Mb, 3037 texts, 202251 citations"), the manual's ("There are
    # 3037 texts in the corpus") and the 3,037 entities of textlist.sgml.
    # The LLDS record's extent "Text data (288 files : ca. 66.7 MB)" does not
    # describe this zip (6,139 files, 79.8 MB unpacked) — recorded, not
    # reconciled. Passages: one per <s> segment, 202,251 — the header's
    # "202251 citations" exactly (dry parse of the pinned zip, 0 errors).
    #
    # == Passages
    #
    # A segment's id is the text code plus "six digits giving the sequence
    # number of the segment within the text" (corpus.sgml refsDecl): steps
    # of 100, with insertions between (000101 …). The passage urn appends
    # that sequence number as an integer (urn:nabu:doec:A3.6:100) — upstream's
    # own stable segment key, where n (the citation in the text's reference
    # system — line, gloss, section, charter clause, stated in words by the
    # header's refsdecl) repeats within a text (two segments may begin on one
    # line). Annotations: ref (the n verbatim), segment (the id), and the
    # inline layers the reader collects — foreign (Latin or Greek, "no
    # attempt is made to distinguish"), corr (words unclear in the
    # manuscript or emended in the edition) and rune (text originally in
    # runic script, transliterated). A segment whose every letter sits
    # inside <foreign> (an unglossed Latin lemma in a gloss text, a Latin
    # rubric — 11,772 corpus-wide, 10,536 of them in gloss texts) is passage
    # language lat; the corpus does not mark its few Greek words apart
    # (declared coarse). Everything else is ang.
    #
    # == Mined axes (the per-text header)
    #
    # - title: the bibl's opening words — the work's name in the List of
    #   Texts ("The Wanderer", "King Æthelwulf to Winchester Cathedral");
    #   the short title when the bibl opens with its editor (one text).
    #   Short title, short short title, extent, reference system, the bibl
    #   itself and its editors' citations (author n: "Krapp and Dobbie
    #   1936") → metadata.
    # - kind: text_type, the Cameron letter's text type in the manual's
    #   table (A Poetry, B Prose, C Interlinear Glosses, D Glossaries, E
    #   Runic Inscriptions, F Inscriptions in the Latin Alphabet), and
    #   title_stem, the short title's head ("ÆCHom", "Ch", "LawNorthu") —
    #   both folded in config/kind_map.yml. category is the header's own
    #   catref (corpus.sgml's taxonomy: Gloss / Prose / Verse) → facet.
    # - date: none. The 2000 release "Removed date and location categories
    #   from classification" (corpus.sgml revisionDesc); the editors' years
    #   date the printed editions, not the texts, and ride only inside the
    #   editions list. Posture undatable (config/postures/doec.yml).
    # - lect: bare ang (the registry has no Old English stage nodes).
    #
    # == The same text in other held sources
    #
    # The Cameron number is the join, declared in the work registry
    # (Store::WorkRegistry, the cameron family): ASPR holds 189 of the 202
    # poems under the same number (and Waldere A/B as A8.1/A8.2 where DOEC
    # numbers them A8/A8.1 — a numbering difference the registry maps);
    # its Paris Psalter, Meters of Boethius and psalm fragments are split
    # per piece (A5.x, A6.x, A24.x) where DOEC holds each as one text — not
    # joined (part and whole, declared coarse). YCOE's Text Information
    # records name a single Cameron number for 82 of its 100 files, 78 of
    # them DOEC texts (the other 4 name a parent number); the 18 files that
    # bundle several texts are not joined. YCOEP has no per-text record.
    # Both copies are kept and shown: the same-sentence link
    # (config/same_sentence.yml) counts GOLD-lemma sentences once, and
    # neither DOEC nor the York corpora carry lemmas, so it has nothing to
    # declare here.
    #
    # == License (research_private)
    #
    # Every text header: "We ask that you not copy and/or (re)distribute the
    # corpus without the written consent of the Dictionary of Old English."
    # The HTML headers and the manual add: "This material may not be made
    # available on the internet". The LLDS record: "Academic Use",
    # licensed under the Oxford Text Archive User Agreement ("non-commercial
    # use only with prior permission of the depositor"; personal copies for
    # non-commercial research or teaching). Statements verbatim in TERMS.
    # The repo is public, so no corpus bytes enter git: fixtures live under
    # the gitignored local/fixtures/doec/.
    #
    # == Fetch
    #
    # One pinned zip through Nabu::ZipFetch (the YCOE choreography: prepare →
    # verify the sha256 pin → mass-deletion breaker → complete; a mismatch
    # aborts with the tree untouched). The unpacked zip IS upstream's tree.
    # A frozen 2000 release → sync_policy frozen.
    class Doec < Nabu::Adapter
      SLUG = "doec"
      URN_PREFIX = "urn:nabu:doec:"
      LANGUAGE = "ang"
      FOREIGN_LANGUAGE = "lat"
      RECORD_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/2488"
      ZIP_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/2488/" \
                "2488.zip?sequence=4&isAllowed=y"
      # sha256 of the 27,797,075-byte zip (Last-Modified 2022-08-31),
      # downloaded 2026-12-20.
      ZIP_SHA256 = "29e5b3443024ce34e2b3fddf679477f11e134ec659b4f98d33727ce5331fe508"

      TEXT_FILE = %r{\Asgml-corpus/T\d{5}\.sgml\z}

      # The Cameron letter → the manual's text type (doc/corpus.pdf §3).
      TEXT_TYPES = { "A" => "Poetry", "B" => "Prose", "C" => "Interlinear Glosses", "D" => "Glossaries",
                     "E" => "Runic Inscriptions", "F" => "Inscriptions in the Latin Alphabet" }.freeze

      TERMS = [
        "Every text header of the corpus: \"We ask that you not copy and/or (re)distribute the corpus " \
        "without the written consent of the Dictionary of Old English. The individual scholar must take " \
        "responsibility for clearing copyright with the editors and publishers of the editions used in " \
        "his/her own citations of the material.\" The HTML headers and the corpus manual add: \"This " \
        "material may not be made available on the internet, but can be put on webservers that are " \
        "accessible only to the users within the institution.\"",
        "The LLDS record (#{RECORD_URL}): \"This item is Academic Use and licensed under: Oxford Text " \
        "Archive\"; its rights statement: \"available for non-commercial use only with prior permission of " \
        "the depositor and on condition that this header is included in its entirety with any copy " \
        "distributed.\" The University of Oxford Text Archive User Agreement " \
        "(https://llds.ling-phil.ox.ac.uk/llds/xmlui/page/licence-ota): \"To use and to make personal " \
        "copies of any part of the data collections only for the purposes of non-commercial research or " \
        "teaching.\""
      ].join(" ").freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "DOEC — Dictionary of Old English Corpus in Electronic Form (2000)",
        license: "#{TERMS} Read 2026-12-20 → local research ingest only, never redistributed",
        license_class: "research_private",
        upstream_url: RECORD_URL,
        parser_family: "doec-sgml",
        credit: "Dictionary of Old English Corpus in Electronic Form, 2000 release, ed. Antonette diPaolo " \
                "Healey (Dictionary of Old English Project, University of Toronto); Oxford Text Archive"
      )

      def self.manifest = MANIFEST

      def self.materialized_paths = []

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "2488.zip", zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      # +pin+ overrides the zip's sha256 (tests; a re-pin drill).
      def initialize(pin: ZIP_SHA256)
        super()
        @pin = pin
        @parser = DoecSgmlParser.new
      end

      # One ref per text file, in text-number order (the corpus's own, which
      # is Cameron order). The Cameron number is read from the header here,
      # so the ref id is the document urn.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        seen = {}
        text_files(workdir).each do |rel|
          path = File.join(workdir, rel)
          cameron = cameron_number(path)
          if (other = seen[cameron])
            raise Nabu::ParseError, "#{SLUG}: Cameron number #{cameron} in both #{other} and #{rel}"
          end

          seen[cameron] = rel
          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{cameron}",
                                           path: File.expand_path(path), metadata: { "file" => rel }))
        end
      end

      def discovery_skips(workdir)
        notes = tree_files(workdir).grep_v(TEXT_FILE).map { |rel| [rel, grain_note(rel)] }
        known, unknown = notes.partition { |_rel, note| note }
        DiscoverySkips.new(skipped_by_rule: known.size, unrecognized: unknown.size,
                           notes: known.map { |rel, note| "#{rel}: #{note}" } +
                                  unknown.map { |rel, _| "#{rel}: not a corpus file — unrecognized, review" })
      end

      def parse(document_ref)
        text = @parser.parse(SourceRead.utf8_file(document_ref.path, label: SLUG), label: document_ref.path)
        urn = "#{URN_PREFIX}#{text.cameron}"
        raise Nabu::ParseError, "#{document_ref.path}: header names #{urn}, discover #{document_ref.id}" unless
          urn == document_ref.id

        document = Nabu::Document.new(urn: urn, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: text.title || text.short_title, metadata: metadata(text))
        text.segments.each_with_index { |segment, index| document << passage(urn, segment, index) }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
                                   progress: progress)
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
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def passage(urn, segment, index)
        annotations = { "ref" => segment.ref, "segment" => segment.id }.merge(segment.layers)
        Nabu::Passage.new(urn: "#{urn}:#{segment.sequence}", sequence: index,
                          language: segment.foreign_only ? FOREIGN_LANGUAGE : LANGUAGE,
                          text: Nabu::Normalize.nfc(segment.text), annotations: annotations)
      end

      def metadata(text)
        {
          "file" => "sgml-corpus/#{text.text_id}.sgml", "text_number" => text.text_id,
          "cameron_number" => text.cameron, "short_title" => text.short_title,
          "short_short_title" => text.short_short_title, "title_stem" => title_stem(text.short_title),
          "category" => text.category, "text_type" => TEXT_TYPES[text.cameron[0]],
          "bibliography" => text.bibl, "editions" => text.editions, "extent" => text.extent,
          "reference_system" => text.reference_system,
          "foreign_only_segments" => text.segments.count(&:foreign_only)
        }.reject { |_key, value| value.nil? || value == [] }.transform_values { |value| nfc(value) }
      end

      # The short title's head: its leading run up to a space, digit,
      # parenthesis or comma ("ÆCHom I, 1" → ÆCHom; "Ch 325 (Birch 493)" →
      # Ch; "GenA,B" → GenA).
      def title_stem(short_title) = short_title[/\A[^\s\d(,]+/]

      def nfc(value)
        case value
        when String then Nabu::Normalize.nfc(value)
        when Array then value.map { |item| nfc(item) }
        else value
        end
      end

      def cameron_number(path)
        header = SourceRead.binary_file(path) do |io|
          SourceRead.utf8(io.gets("</idno>").to_s, label: "doec header: #{path}")
        end
        number = header[%r{<idno>([^<]+)</idno>\z}, 1] or
          raise Nabu::ParseError, "#{path}: no <idno> (Cameron number) in the header"
        number.strip
      end

      def text_files(workdir) = tree_files(workdir).grep(TEXT_FILE)

      # Every file under the workdir, relative, minus dot-entries (the attic,
      # the ZipFetch state file).
      def tree_files(workdir)
        return [] unless Dir.exist?(workdir)

        Dir.glob("**/*", base: workdir).sort.select { |rel| File.file?(File.join(workdir, rel)) }
      end

      def grain_note(rel)
        case rel
        when "sgml-corpus/corpus.sgml" then "the corpus header (includes every text by entity) — documentation"
        when "sgml-corpus/corpus.ent" then "the entity declarations — the reader's decoding table"
        when "sgml-corpus/textlist.sgml"
          "the text list (entity → Cameron number, short title) — what each text's header states"
        when %r{\Ahtml/T\d{5}\.htm\z} then "the HTML rendering of the same text"
        when %r{\Ahtml/[^/]+\.htm\z} then "an index or documentation page of the HTML rendering"
        when %r{\Adoc/[^/]+\z} then "the corpus manual and change list (PDF/PostScript) — documentation"
        when %r{\Aimages/[^/]+\z} then "a glyph image of the HTML rendering"
        when "README.txt", "corpus.htm", "AUTORUN.INF", "autorun.exe"
          "the CD-ROM's root file — documentation and launcher"
        end
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "#{SLUG}: downloaded artifact misses the sha256 pin (expected #{@pin}, got #{fetch.sha}) — the " \
              "deposit is frozen, so this is corruption or a re-deposit; read #{RECORD_URL} before re-pinning"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "LLDS deposit sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
