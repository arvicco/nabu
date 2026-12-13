# frozen_string_literal: true

require "digest"
require "stringio"
require_relative "penn_psd_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # POMIC — the Parsed Old and Middle Irish Corpus (Elliott Lash, School of
    # Celtic Studies, Dublin Institute for Advanced Studies; version 0.1,
    # 2014). Fourteen Irish texts of c. 700 to c. 1100 — the Cambrai Homily,
    # the Armagh Additamenta, the Lambeth Commentary, the Table of
    # Penitential Commutations, the treatises on the Mass and the Psalter,
    # the West Munster Synod, the Monastery of Tallaght, the Old Irish
    # Homily, the Vision of Laisrén, Fingal Rónáin, Finn and Gráinne, the
    # Irish prefaces of the Liber Hymnorum and the Three Drinking Horns of
    # Cormac — POS-tagged and parsed in the Penn historical-corpora scheme,
    # every tree with the editor's English translation. The only
    # constituency treebank of early Irish.
    #
    # == Upstream's delivery grains (census 2026-12-13)
    #
    # The corpus page (dias.ie, "Parsed Old and Middle Irish Corpus
    # (POMIC)") links three kinds of download:
    # - the 14 corpus files, <stem>.psd under dias.ie/wp-content/uploads/
    #   2014/04/ (cam arm lc com mass ps wms mt hom lais fr fg lh tdh) —
    #   THE DOCUMENT GRAIN, one text each, urn:nabu:pomic:<stem>;
    # - POMICAnnotationManual.pdf, the (incomplete) annotation manual — NOT
    #   FETCHED (documentation; its list of texts, with each text's edition,
    #   manuscript and date, is transcribed into TEXTS below, cited);
    # - CS_2.003.04.jar, the CorpusSearch query program — NOT FETCHED
    #   (software, not corpus text).
    # Each file is FileFetched into its own folder (<stem>/<stem>.psd) and
    # sha256-pinned: the uploads date from 2014 and a changed byte is a
    # re-pin decision, never a silent update.
    #
    # Reconciliation (dry parse of the 14 files, 2026-12-13): upstream
    # advertises "14 texts"; 14 fetched, 14 documents. Inside them 2,618
    # trees: 2,578 mint a passage; 40 are trees of CODE leaves only
    # ("poetry_omitted", "hymn_omitted" — the editor's placeholders for
    # verse left out of the parse) and mint nothing by rule. 2,512 trees
    # carry a translation. Upstream's numbering repeats three IDs (fr.140
    # ×5 and lh.323 ×2, all omitted-poem placeholders, and mass.37 ×2, two
    # real trees): the second mass.37 is …:mass:37~2.
    #
    # == Text and encoding
    #
    # The page says the files are "encoded in Mac OS Roman, at present";
    # the bytes say otherwise — all 14 are valid UTF-8 (ī ē ā ō ū é á …;
    # Greek ψ α λ μ in two), and already NFC. They are read as UTF-8
    # through the read belt (an invalid byte quarantines the file) and
    # normalized at this boundary as everywhere. The surface is the penn-
    # psd :pomic rendering — the corpus's own word division ("all mutations
    # count as separate words": "cach n ōen"), the unwritten lenition
    # silent, "7" the Tironian note for ocus, kept as written; the
    # translation rides "translation", the tree verbatim.
    #
    # == Language, dates, places
    #
    # The manual dates every text but one (TEXTS, the manual's DATE line
    # verbatim as "raw"; "late/early/mid Nth century" → the last/first/
    # middle third of the century, "c. YEAR" → ±25 years). Language
    # follows the registry's bands: sga (Old Irish, to 900) where the date
    # ends by 900; mga (Middle Irish, 900–1200) where it starts at 900 or
    # later (Fingal Rónáin, the Liber Hymnorum prefaces); a text whose
    # date straddles 900 (Laisrén, Finn and Gráinne) or is not given (the
    # Three Drinking Horns) stays on sga, the registry's parent of mga —
    # declared coarse. A tree whose every word sits in a LATIN constituent
    # (the scripture and liturgy the homilies, commentaries and prefaces
    # quote) is a Latin passage, lat — 362 of 2,578 (sga 1,598 · mga 618);
    # Latin words inside an Irish sentence ride it. The manual names
    # manuscripts (their present libraries: "manuscript"),
    # never a place of composition — unplaced.
    #
    # == License
    #
    # None stated. The page asks only: "If using this corpus for research
    # purposes, please cite it as: Lash, Elliott. 2014. The Parsed Old and
    # Middle Irish Corpus (POMIC). Version 0.1." (the site footer reads
    # "Copyright 2026 All Rights Reserved"). Pre-modern texts, credited,
    # held for private research → research_private.
    class Pomic < Nabu::Adapter
      PAGE_URL = "https://www.dias.ie/celt/celt-publications-2/celt-the-parsed-old-and-middle-irish-corpus-pomic/"
      FILE_BASE = "https://www.dias.ie/wp-content/uploads/2014/04/"
      URN_PREFIX = "urn:nabu:pomic:"
      CITATION = "Lash, Elliott. 2014. The Parsed Old and Middle Irish Corpus (POMIC). Version 0.1."

      # stem => the page's download title, the manual's edition / manuscript
      # / DATE lines (verbatim, trimmed of their bibliography tails), and
      # the bounds the date reads as (nil: the manual gives none).
      TEXTS = {
        "cam" => { title: "Cambrai Homily", date: "late 7th century", bounds: [667, 700],
                   manuscript: "Cambrai, Bibliothèque Municipale, MS. 679 (formerly 619), ff. 37rb-38rb",
                   edition: "Thurneysen, Rudolf, 1949 (1981). Old Irish Reader, pp. 35-6" },
        "arm" => { title: "Additamenta from the Book of Armagh", date: "c. 700", bounds: [675, 725],
                   manuscript: "Book of Armagh (TCD 52, fol. 16rb – 18vb)",
                   edition: "Bieler, Ludwig, 1979 (2004). The Patrician Texts in the Book of Armagh, pp. 166-179" },
        "lc" => { title: "Lambeth Commentary on the Sermon on the Mount",
                  date: "c.725 (or first quarter of the 8th century)", bounds: [700, 725],
                  manuscript: "London, Lambeth Palace, Fragments 1229, fol. 7-8",
                  edition: "Bieler, Ludwig and James Carney, 1972. The Lambeth Commentary. Ériu 23: 1-55" },
        "com" => { title: "Old Irish Table of Penitential Commutations", date: "c. 751-800", bounds: [751, 800],
                   manuscript: "Oxford, Bodleian Library, Rawlinson B 512, ff. 42c - 44a; RIA 3 B 23",
                   edition: "Binchy, D.A. 1962. The Old-Irish Table of Penitential Commutations. Ériu 19: 47-72" },
        "mass" => { title: "The Treatise on the Mass", date: "late 8th or early 9th century", bounds: [767, 833],
                    manuscript: "Dublin, Royal Irish Academy, MS D ii 3 (1238) = Stowe Missal, ff. 65v-67r",
                    edition: "Stokes, Whitley and John Strachan, Thesaurus palaeohibernicus, vol. II" },
        "ps" => { title: "The Treatise on the Psalter", date: "early 9th century", bounds: [800, 833],
                  manuscript: "Oxford, Bodleian Library, Rawlinson B 512, ff. 45a-47b",
                  edition: "Meyer, Kuno, 1984. An Old Irish Treatise on the Psalter. Hibernica Minora, pp. 20-27" },
        "wms" => { title: "The West Munster Synod", date: "no later than the 9th century, probably early 9th",
                   bounds: [800, 900], manuscript: "Laud Misc. 610, ff. 102 – 104",
                   edition: "Meyer, Kuno, 1912. The Laud genealogies and tribal histories, ZCP 8: 315-316" },
        "mt" => { title: "The Monastery of Tallaght", date: "c. 830-840", bounds: [830, 840],
                  manuscript: "Dublin, RIA 3 B 23, ff. 33a-47a22",
                  edition: "Gwynn, E.J. and W.J. Purton, 1911-1912. The Monastery of Tallaght. PRIA 29C: 115-180" },
        "hom" => { title: "The Old Irish Homily", date: "possibly mid-9th century", bounds: [833, 867],
                   manuscript: "Dublin, RIA 23 P 2 (Yellow Book of Lecan, co. 397sq.)",
                   edition: "Strachan, John, 1907. An Old-Irish Homily. Ériu 3: 1-10" },
        "lais" => { title: "The Vision of Laisrén", date: "Late 9th or early 10th century", bounds: [867, 933],
                    manuscript: "Oxford, Bodleian Library, Rawlinson B 512, f.44",
                    edition: "Meyer, Kuno, 1899. The vision of Laisrén, Otia Merseiana 1: 113-28" },
        "fr" => { title: "Fingal Rónáin", date: "Early 10th century", bounds: [900, 933],
                  manuscript: "LL fols. 271-3; H 3.18 749-54",
                  edition: "Greene, David, 1975. Fingal Rónáin and other Stories, pp. 3-15" },
        "fg" => { title: "The Story of Finn and Gráinne",
                  date: "either late 9th or early 10th century, or 10th or 11th century", bounds: [867, 1100],
                  manuscript: "Dublin, RIA, Great Book of Lecan, ff. 181 a 2",
                  edition: "Meyer, Kuno, 1897. Finn and Grainne. ZCP 1: 460-1" },
        "lh" => { title: "The Irish prefaces from the Liber Hymnorum",
                  date: "end of 11th or beginning of the 12th century", bounds: [1067, 1133],
                  manuscript: "Dublin, TCD E. 42",
                  edition: "Bernard, John Henry and Robert Atkinson, 1898. The Liber Hymnorum; Stokes and " \
                           "Strachan, Thesaurus palaeohibernicus, vol. II, pp. 298-354" },
        "tdh" => { title: "The Three Drinking Horns of Cormac úa Cuinn", date: nil, bounds: nil,
                   manuscript: "Dublin, Royal Irish Academy, 23 O 48 (Liber Flavus Fergusiorum)",
                   edition: "Gwynn, E.J. 1905. The Three Drinking Horns of Cormac úa Cuinn. Ériu 2: 186-188" }
      }.freeze

      # sha256 of each file as served, 2026-12-13.
      PINS = {
        "cam" => "481e27acf4751808445f29f96ad8615c4f07383d1bf94881abb9c3534cc12187",
        "arm" => "1a1c3ec52afb71c22b9ac7f804824a679ba0c4f3b8b972a917f98b80657f6db9",
        "lc" => "6d776f7cfc13f064a87a968e9a13355f826c84f507652214c9f02b98ced15957",
        "com" => "3233516ed712b672b9840d52312590cd2b4b994871f9352b035b6d6053b3bc8f",
        "mass" => "bcd93ccd1ff0a72b9023c97be536fe81b529ce10c710421fe601b23430918499",
        "ps" => "3dd2c1481cfc29b55f961b4ed48ac3f0efe0df8100967d3c4109ddb83f5fa30b",
        "wms" => "f766dffb1e553569597e418b4c396c7f7b601b247fc0e9c192659db53ccf1394",
        "mt" => "f21ad437f3ce82dee170ef642c6575d171be1b4cd47927b7af48bdc97c00692a",
        "hom" => "4511e6b07344a9f0c532b6aecd5faed703483c49755d25dbc527db95554ba2c2",
        "lais" => "d49c1a5203aa2faa85843367eb24dca9fa20d0493366ff1dfbb07496a2b6dbab",
        "fr" => "7e23b60ac0eaac75612ad91f89ce3a3c8df54588de70947fc7ed2d3a0d24fa41",
        "fg" => "37f87ab9ec889c4343dd3cb438face175e537540f2ebbbeef3f7fd978ce0d3ed",
        "lh" => "a150a7582ea992a113426404711c325758c6527932e34f82a5db6e1a1cc00522",
        "tdh" => "f5272a5711144f39429fdec83ae9657cca2d1535453550e579c93fa2c4f13edf"
      }.freeze

      OLD_IRISH = "sga"
      MIDDLE_IRISH = "mga"
      MIDDLE_IRISH_FROM = 900 # the registry's band edge (sga to 900, mga 900–1200)
      # This directory's own files in a fixture tree — never upstream data.
      FIXTURE_FILES = %w[README.md manifest.yml].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "pomic",
        name: "POMIC — Parsed Old and Middle Irish Corpus, version 0.1 (Lash, DIAS 2014)",
        license: "No licence stated (corpus page read 2026-12-13). The page asks: \"If using this corpus for " \
                 "research purposes, please cite it as: #{CITATION}\" The texts are pre-modern; the parse is " \
                 "Elliott Lash's work, held in a private research library, credited, never republished.",
        license_class: "research_private",
        upstream_url: PAGE_URL,
        parser_family: "penn-psd",
        credit: "Elliott Lash, The Parsed Old and Middle Irish Corpus (POMIC), version 0.1 (DIAS, 2014)"
      )

      def self.manifest = MANIFEST

      def self.file_url(stem) = "#{FILE_BASE}#{stem}.psd"

      # The text's language by the registry's bands (class notes).
      def self.language_for(bounds)
        return OLD_IRISH if bounds.nil?

        bounds.first >= MIDDLE_IRISH_FROM ? MIDDLE_IRISH : OLD_IRISH
      end

      # One HEAD per corpus file against its own folder's FileFetch state;
      # the sha256 pins are the real drift guard.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        TEXTS.keys.map do |stem|
          Nabu::Adapter::HttpProbeTarget.new(label: "#{stem}.psd", zip_url: file_url(stem), metadata_url: nil,
                                             state_subdir: stem, state_file: Nabu::FileFetch::STATE_FILE)
        end
      end

      # +stems+/+pins+ exist for the WebMock'd fetch tests.
      def initialize(stems: TEXTS.keys, pins: PINS)
        super()
        @stems = stems
        @pins = pins
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        TEXTS.each_key do |stem|
          path = File.join(workdir, stem, "#{stem}.psd")
          next unless File.file?(path)

          yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{stem}",
                                      path: File.expand_path(path), metadata: { "stem" => stem })
        end
      end

      # Anything in the tree that is not a known text's file (or fetch
      # bookkeeping) is a stranger.
      def discovery_skips(workdir)
        expected = TEXTS.keys.map { |stem| File.join(stem, "#{stem}.psd") }
        strangers = Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).select do |rel|
          File.file?(File.join(workdir, rel)) && !expected.include?(rel) && !FIXTURE_FILES.include?(rel) &&
            File.basename(rel) != Nabu::FileFetch::STATE_FILE && !rel.start_with?("#{ATTIC_DIRNAME}/")
        end
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: 0, unrecognized: strangers.size,
          notes: strangers.sort.map { |rel| "#{rel}: not a POMIC corpus file — unrecognized, review" }
        )
      end

      def parse(document_ref)
        stem = document_ref.metadata.fetch("stem")
        text = TEXTS.fetch(stem)
        content = SourceRead.utf8_file(document_ref.path, label: "pomic")
        PennPsdParser.new.parse(
          StringIO.new(content), urn: document_ref.id, language: self.class.language_for(text[:bounds]),
                                 title: text[:title], canonical_path: document_ref.path, id_prefix: stem,
                                 conventions: :pomic, metadata: document_metadata(stem, text)
        )
      end

      # Every file two-phase (the early-irish-glossaries choreography): all
      # prepare with the tree untouched, the pins verify, the breaker sees
      # the combined doomed set, then all complete.
      def fetch(workdir, progress: nil, force: false)
        fetches = @stems.to_h do |stem|
          [stem, Nabu::FileFetch.new(url: self.class.file_url(stem), dir: File.join(workdir, stem),
                                     filename: "#{stem}.psd",
                                     attic_dir: File.join(workdir, ATTIC_DIRNAME, stem), progress: progress)]
        end
        fetches.each_value(&:prepare!)
        verify_pins!(fetches)
        guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
        fetches.each_value(&:complete!)
        combined = Digest::SHA256.hexdigest(fetches.map { |stem, fetch| "#{stem} #{fetch.sha}\n" }.join)
        FetchReport.new(sha: combined, fetched_at: Time.now,
                        notes: [attic_notes(fetches.values.flat_map(&:atticked))].compact)
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "pomic fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pins!(fetches)
        fetches.each do |stem, fetch|
          next if fetch.not_modified?

          expected = @pins.fetch(stem)
          next if fetch.sha == expected

          raise Nabu::FetchError,
                "pomic: #{stem}.psd drifted — fetched sha256 #{fetch.sha} != pinned #{expected}; " \
                "review upstream before re-pinning"
        end
      end

      def document_metadata(stem, text)
        metadata = { "file" => "#{stem}.psd", "work" => text[:title], "manuscript" => text[:manuscript],
                     "edition" => text[:edition], "citation" => CITATION }
        if text[:bounds]
          metadata["date"] = { "not_before" => text[:bounds][0], "not_after" => text[:bounds][1],
                               "class" => "composition", "raw" => text[:date] }
        end
        metadata
      end
    end
  end
end
