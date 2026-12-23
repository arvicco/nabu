# frozen_string_literal: true

require "digest"

require_relative "hgds"
require_relative "omagyar_tsv_parser"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # omagyar — the Old Hungarian Corpus (Ómagyar korpusz) of the MGTSZ
    # project (Hungarian Generative Diachronic Syntax, Research Institute
    # for Linguistics, Budapest; omagyarkorpusz.nytud.hu): the texts it
    # serves BEYOND the 47 codices `hgds` holds — the Old Hungarian minor
    # texts (the Funeral Sermon and Prayer of c. 1195, the Old Hungarian
    # Lament of Mary, the Königsberg Fragment, songs, spells, the
    # Rotenburg manual), the medieval Hungarian letters (1474–1541), and
    # the five Middle Hungarian New Testaments (Pesti 1536, Sylvester 1541,
    # Heltai 1565, Károli 1590, Káldi 1626).
    #
    # == Upstream (censused 2026-12-23)
    #
    # The site's Texts pages list each text; a small script builds the
    # download line per text from fixed paths under documents/<lib>/<sigle>/:
    # scan/<s>.pdf, 3a/<s>_3a.txt (original orthography), norm/<s>_4.txt
    # (normalized), morf/<s>_univ.txt (CoNLL-U, codices only) and rmkinput —
    # "a tsv file containing every text processing level and metadata".
    # Three libraries: kodexek/ (the 47 codices — held through hgds, NOT
    # fetched here), kisebbek/ (25 minor-text entries, one of them the
    # letters collection "Level"), bibliak/ (5 Bibles). No robots file is
    # served (404). This adapter takes ONE grain per text, the tsv: it
    # carries the original word, its normalized form and the locus columns
    # (line, stanza, page, book_chapter, verse, letter number, origin,
    # title) that the plain files lack. The 3a/norm plain files and the
    # PDFs are the same text again (not fetched). No lemma or morphology
    # is filled in for these 30 texts (the columns exist, empty).
    #
    # == Documents and passages
    #
    #   minor text   urn:nabu:omagyar:<sigle> (HB, OMS, KTSz …); passage =
    #                one tsv sentence (blank-line delimited), :<n> 1-based;
    #                the first word's locus rides "locus" ({"sor" => "3"}).
    #   letter       urn:nabu:omagyar:Level.<n> (1–244, upstream's own
    #                numbering); the Level tsv has no sentence breaks and no
    #                normalization, so the letter is ONE passage (:1) —
    #                declared coarse.
    #   Bible book   urn:nabu:omagyar:<Bible>.<book> (Karoli.Mt, Pesti.Jn,
    #                Sylvester.ErtRom — upstream's book keys verbatim,
    #                paratexts included); passage = one verse,
    #                :<chapter>.<verse>; words outside any verse (titles,
    #                prefaces, verse "-") form passages per sentence,
    #                :<chapter>.s<k>.
    #
    # Text = the original-orthography words joined by single spaces
    # (editor-supplied punctuation has no original form and is absent);
    # "normalized" = the normalized forms joined likewise (searchable,
    # AnnotationKeys). Both NFC'd at the boundary. Language hu throughout;
    # the letters are largely Latin with Hungarian sentences (declared
    # coarse).
    #
    # == Axes
    #
    # Dates: the minor texts and Bibles carry the date the site's own list
    # gives (TEXTS, transcribed verbatim, banded by the hgds thirds
    # convention); each letter its "keletkezés" (origin) column —
    # "Várkony, 1485. március 31.", "[1481 előtt]", "[1505 körül]": the
    # years found bound it ("előtt" before, "után" after, "körül" ±25 —
    # the POMIC "c." convention), and the place before the first comma or
    # stop is the letter's place (bracketed = supplied by the editors,
    # kept verbatim in raw). Lect hu by date band (hu:old to 1526, hu:mid
    # after). Kind: the library facet "collection" (minor texts / letters /
    # Bible translations), folded in kind_map.yml.
    #
    # == Reconciliation
    #
    # The site's description: "47 Old Hungarian codices, 24 Old Hungarian
    # minor texts, 244 letters, and 5 Bible translations from the Middle
    # Hungarian period". The minor-texts page lists 25 entries — the 24
    # minor texts and the letters collection; the Level tsv numbers
    # exactly 244 letters. Dry parse 2026-12-23 of the 30 tsv files: 434
    # documents (24 minor texts, 244 letters, 166 Bible books) / 48,304
    # passages (1,044 / 244 / 47,016), 47,849 with the normalized layer,
    # 0 errors; two items undated (the Marosvásárhely Lines, which the
    # list dates not at all, and letter 244, an account fragment).
    #
    # == License (read 2026-12-23)
    #
    # The site's contact page: "If you use Old and Middle Hungarian texts
    # processed and published by us please cite the following article:
    # Eszter Simon: Corpus building from Old Hungarian codices. In: Katalin
    # É. Kiss (ed.): The Evolution of Functional Left Peripheries in
    # Hungarian Syntax. Oxford: Oxford University Press, 2014." — a
    # citation request, the only term stated (the same project's codices
    # are CC BY 4.0 on HistCorp's Zenodo deposit) → attribution.
    class Omagyar < Nabu::Adapter
      BASE_URL = "https://omagyarkorpusz.nytud.hu/documents"
      TSV = "rmkinput"
      LANGUAGE = "hu"
      URN_PREFIX = "urn:nabu:omagyar:"
      LETTERS = "Level"

      Text = Data.define(:lib, :title, :date_raw)

      # The site's own lists (en-fragments.html, en-bible_translations.html,
      # read 2026-12-23), verbatim.
      TEXTS = {
        "Bag" => Text.new(lib: "kisebbek", title: "Bagonya Spells", date_raw: "1488"),
        "Cant" => Text.new(lib: "kisebbek", title: "Mihály Szabatkai: Cantio Petri Berizlo", date_raw: "1515"),
        "Csi" => Text.new(lib: "kisebbek", title: "Cisio", date_raw: "last quarter of the 15th century"),
        "Cze" => Text.new(lib: "kisebbek", title: "Czestochowa Language Record", date_raw: "1501"),
        "Dal" => Text.new(lib: "kisebbek", title: "Folk Song Fragment", date_raw: "first half of the 16th century"),
        "GLe" => Text.new(lib: "kisebbek", title: "Song of László Geszti", date_raw: "1525"),
        "GyS" => Text.new(lib: "kisebbek", title: "Gyulafehérvár Lines", date_raw: "first half of the 14th century"),
        "Hadi" => Text.new(lib: "kisebbek", title: "Wartime Invictive", date_raw: "around 1479"),
        "HB" => Text.new(lib: "kisebbek", title: "Funeral Sermon and Prayer", date_raw: "around 1195"),
        "HNe" => Text.new(lib: "kisebbek", title: "Easter Folk Song", date_raw: "1437–1440"),
        "Jak" => Text.new(lib: "kisebbek", title: "Gergely’s Song on the Peril of Demeter Jaksics",
                          date_raw: "around 1490"),
        "Jog" => Text.new(lib: "kisebbek", title: "Rule of Law", date_raw: "1476–1490"),
        "Korm" => Text.new(lib: "kisebbek", title: "Körmöcbánya Dance Yell",
                           date_raw: "first half of the 16th century"),
        "KTSz" => Text.new(lib: "kisebbek", title: "Königsberg Fragment and its Ribbons",
                           date_raw: "middle of the 14th century"),
        "LaskS" => Text.new(lib: "kisebbek", title: "Laska Lines", date_raw: "1433"),
        LETTERS => Text.new(lib: "kisebbek", title: "Hungarian Medieval Letters", date_raw: "1474–1541"),
        "ME" => Text.new(lib: "kisebbek", title: "Munich Language Record", date_raw: "beginning of the 16th century"),
        "MS" => Text.new(lib: "kisebbek", title: "Marosvásárhely Lines", date_raw: nil),
        "OMS" => Text.new(lib: "kisebbek", title: "Old Hungarian Lamentations of Mary",
                          date_raw: "end of the 13th century"),
        "Orv" => Text.new(lib: "kisebbek", title: "Medical Prescriptions",
                          date_raw: "before 1416 and first half of the 16th century"),
        "Pann" => Text.new(lib: "kisebbek", title: "Demeter Csáti: Song on the Conquest of Pannonia",
                           date_raw: "around 1526"),
        "Rot" => Text.new(lib: "kisebbek", title: "Hungarian Manual of the Scribe János Rotenburg",
                          date_raw: "1418–1422"),
        "Sop" => Text.new(lib: "kisebbek", title: "Sopron Flower Song", date_raw: "around 1490"),
        "SztMik" => Text.new(lib: "kisebbek", title: "Ferenc Péchy: Praise of Saint Nicholas", date_raw: "1529"),
        "SzV" => Text.new(lib: "kisebbek", title: "Conquest of Szabács", date_raw: "1476"),
        "Heltai" => Text.new(lib: "bibliak", title: "Heltai, Gáspár: A IESVS CHRISTVSNAC WY TESTAMENtoma",
                             date_raw: "1565"),
        "Kaldi" => Text.new(lib: "bibliak", title: "Káldi, György: SZENT BIBLIA", date_raw: "1626"),
        "Karoli" => Text.new(lib: "bibliak", title: "Károli, Gáspár: SZENT BIBLIA", date_raw: "1590"),
        "Pesti" => Text.new(lib: "bibliak", title: "Pesti, Gábor: Novum Testamentum", date_raw: "1536"),
        "Sylvester" => Text.new(lib: "bibliak", title: "Sylvester, János: Uy Teſtamentū", date_raw: "1541")
      }.freeze

      COLLECTIONS = {
        "kisebbek" => "Miscellaneous Minor Texts", "bibliak" => "Middle Hungarian Bible Translations"
      }.freeze
      LETTERS_COLLECTION = "Hungarian Medieval Letters"

      # Century phrases → bounds by the thirds convention (Hgds::DATE_PHRASES
      # carries the 15th/16th-century rows; these are the minor texts' own).
      DATE_PHRASES = Hgds::DATE_PHRASES.merge(
        "last quarter of the 15th century" => [1476, 1500],
        "first half of the 14th century" => [1301, 1350],
        "middle of the 14th century" => [1334, 1367],
        "end of the 13th century" => [1267, 1300],
        "before 1416 and first half of the 16th century" => [nil, 1550]
      ).freeze

      AROUND = 25 # "around"/"körül" ±25 years — the POMIC "c. YEAR" convention

      MANIFEST = Nabu::SourceManifest.new(
        id: "omagyar",
        name: "Ómagyar korpusz — the Old Hungarian minor texts, medieval letters and Middle Hungarian " \
              "New Testaments (MGTSZ, Research Institute for Linguistics)",
        license: "Attribution — the corpus's only stated term, on its contact page: \"If you use Old " \
                 "and Middle Hungarian texts processed and published by us please cite the following " \
                 "article: Eszter Simon: Corpus building from Old Hungarian codices. In: Katalin É. " \
                 "Kiss (ed.): The Evolution of Functional Left Peripheries in Hungarian Syntax. Oxford: " \
                 "Oxford University Press, 2014.\" Read 2026-12-23.",
        license_class: "attribution",
        upstream_url: "https://omagyarkorpusz.nytud.hu/en-texts.html",
        parser_family: "omagyar-tsv"
      )

      def self.manifest = MANIFEST

      def self.tsv_url(sigle) = "#{BASE_URL}/#{TEXTS.fetch(sigle).lib}/#{sigle}/#{TSV}"

      def self.subdir(sigle) = File.join(TEXTS.fetch(sigle).lib, sigle)

      # Plain-file fetches, not git: one probe target per text file, each
      # against the FileFetch state its own directory holds.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        TEXTS.keys.map do |sigle|
          Nabu::Adapter::HttpProbeTarget.new(
            label: "#{sigle}/#{TSV}", zip_url: tsv_url(sigle), metadata_url: nil,
            state_subdir: subdir(sigle), state_file: Nabu::FileFetch::STATE_FILE
          )
        end
      end

      def initialize
        super
        @parser = OmagyarTsvParser.new
        @cache = nil
      end

      # One FileFetch per text (a FileFetch owns its directory: <lib>/<sigle>/);
      # every text is prepared and the breaker sees the combined doomed set
      # BEFORE any tree changes. A living site — no sha pins; Last-Modified
      # drives 304s.
      def fetch(workdir, progress: nil, force: false)
        fetches = TEXTS.keys.to_h do |sigle|
          subdir = self.class.subdir(sigle)
          [sigle, Nabu::FileFetch.new(url: self.class.tsv_url(sigle), dir: File.join(workdir, subdir),
                                      filename: TSV, attic_dir: File.join(workdir, ATTIC_DIRNAME, subdir),
                                      progress: progress)]
        end
        fetches.each_value(&:prepare!)
        guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
        fetches.each_value(&:complete!)
        modified = fetches.values.count { |f| !f.not_modified? }
        notes = ["#{modified} of #{fetches.size} tsv files fetched", attic_notes(fetches.values.flat_map(&:atticked))]
        # the pin: one digest over the 30 files' body shas, in TEXTS order
        sha = Digest::SHA256.hexdigest(fetches.values.map(&:sha).join(" "))
        Nabu::FetchReport.new(sha: sha, fetched_at: Time.now, notes: notes.compact.join("; "))
      rescue Nabu::FileFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "omagyar fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        TEXTS.each do |sigle, text|
          path = File.join(workdir, self.class.subdir(sigle), TSV)
          next unless File.file?(path)

          units(path, sigle, text).each do |unit|
            yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{unit}",
                                        path: File.expand_path(path), metadata: { "sigle" => sigle, "unit" => unit })
          end
        end
      end

      def parse(document_ref)
        unit = document_ref.id.delete_prefix(URN_PREFIX)
        sigle = unit.split(".", 2).first
        text = TEXTS.fetch(sigle) { raise Nabu::ParseError, "#{document_ref.id}: no such text" }
        result = parsed(document_ref.path)
        document = if sigle == LETTERS
                     letter_document(document_ref, unit.split(".", 2).last)
                   elsif text.lib == "bibliak"
                     book_document(document_ref, text, unit.split(".", 2).last)
                   else
                     minor_document(document_ref, result, text, sigle)
                   end
        raise Nabu::ParseError, "#{document_ref.id}: no words" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      # The parse of one tsv, kept for the run of refs discover yields from
      # the same file (a Bible's books, the letters) — one file at a time.
      def parsed(path) = cached(path)[:result]

      def cached(path)
        @cache = { path: path, result: @parser.parse(path) } unless @cache && @cache[:path] == path
        @cache
      end

      # letter number => its words, in order (one pass per file)
      def letters(path)
        cached(path)[:letters] ||= parsed(path).sentences.flatten.group_by { |t| t.loci[0] }
      end

      # book key => [[word, opens-a-sentence?], …] in order (one pass per file)
      def books(path)
        cached(path)[:books] ||= parsed(path).sentences
                                             .flat_map { |s| s.map.with_index { |t, i| [t, i.zero?] } }
                                             .group_by { |(t, _)| book_of(t.loci[1]) }
      end

      def units(path, sigle, text)
        return [sigle] unless sigle == LETTERS || text.lib == "bibliak"

        keys = sigle == LETTERS ? letters(path).keys : books(path).keys
        keys.map { |key| "#{sigle}.#{key}" }
      end

      # "Mt_5" → ["Mt", "5"]; "Bev_1" → ["Bev", "1"]; "-" (a heading
      # outside any book key, Heltai's book titles) → ["nobook", "0"].
      def book_of(key) = split_key(key).first

      def split_key(key)
        match = key.to_s.match(/\A(?<book>.+)_(?<chapter>[^_]+)\z/)
        match ? [match[:book], match[:chapter]] : %w[nobook 0]
      end

      def minor_document(ref, result, text, sigle)
        document = new_document(ref, title: text.title,
                                     metadata: base_metadata(text.lib, sigle, date_for(text.date_raw)))
        result.sentences.each_with_index do |tokens, index|
          locus = result.locus_names.zip(tokens.first.loci).to_h
          add_passage(document, "#{ref.id}:#{index + 1}", tokens, { "locus" => locus })
        end
        document
      end

      def letter_document(ref, number)
        tokens = letters(ref.path).fetch(number)
        origin, title = letter_columns(tokens.first)
        date = letter_date(origin)
        meta = base_metadata("kisebbek", LETTERS, date)
        meta["collection"] = LETTERS_COLLECTION
        meta.merge!("letter_no" => Integer(number, 10), "origin" => origin, "letter_title" => title)
        place = date && letter_place(origin)
        meta["place"] = place if place
        document = new_document(ref, title: "#{number}. #{title.empty? ? origin : title}", metadata: meta.compact)
        add_passage(document, "#{ref.id}:1", tokens, {})
        document
      end

      def book_document(ref, text, book)
        tokens = books(ref.path).fetch(book)
        meta = base_metadata("bibliak", TEXTS.key(text), date_for(text.date_raw)).merge("book" => book)
        document = new_document(ref, title: "#{text.title} — #{book}", metadata: meta)
        runs(tokens).each { |citation, run| add_passage(document, "#{ref.id}:#{citation}", run, page(run)) }
        document
      end

      # Verse runs: consecutive words sharing book_chapter + verse; words
      # outside a verse ("-") split further at sentence starts. A verse key
      # met again after an interruption continues under "<c>.<v>-2" (urns
      # stay unique).
      def runs(tokens)
        runs = []
        seen = Hash.new(0)
        ordinals = Hash.new(0)
        tokens.each do |token, sentence_start|
          chapter = split_key(token.loci[1]).last
          verse = token.loci[2].to_s
          key = verse == "-" || verse.empty? ? nil : "#{chapter}.#{verse}"
          last = runs.last
          if last && last[:key] == key && last[:chapter] == chapter && (key || !sentence_start)
            last[:tokens] << token
            next
          end
          citation = key || "#{chapter}.s#{ordinals[chapter] += 1}"
          repeat = (seen[citation] += 1)
          citation = "#{citation}-#{repeat}" if repeat > 1
          runs << { key: key, chapter: chapter, citation: citation, tokens: [token] }
        end
        runs.map { |run| [run[:citation], run[:tokens]] }
      end

      def page(run) = { "page" => run.first.loci[0] }

      def add_passage(document, urn, tokens, annotations)
        text = tokens.map(&:orig).reject { |w| w.strip.empty? }.join(" ")
        return if text.strip.empty?

        normalized = tokens.map(&:norm).reject { |w| w.strip.empty? }.join(" ")
        annotations = annotations.merge("normalized" => Normalize.nfc(normalized)) if normalized.match?(/\p{L}/)
        document << Nabu::Passage.new(urn: urn, language: LANGUAGE, text: Normalize.nfc(text),
                                      sequence: document.passages.size, annotations: annotations)
      end

      def new_document(ref, title:, metadata:)
        Nabu::Document.new(urn: ref.id, language: LANGUAGE, canonical_path: ref.path,
                           title: Normalize.nfc(title), metadata: metadata)
      end

      def base_metadata(lib, sigle, date)
        { "sigle" => sigle, "collection" => COLLECTIONS.fetch(lib), "date" => date }.compact
      end

      def date_for(raw)
        return nil if raw.nil?

        bounds = case raw
                 when /\A(\d{4})\z/ then [Integer(::Regexp.last_match(1), 10)] * 2
                 when /\A(\d{4})–(\d{4})\z/
                   [Integer(::Regexp.last_match(1), 10), Integer(::Regexp.last_match(2), 10)]
                 when /\Aaround (\d{4})\z/
                   year = Integer(::Regexp.last_match(1), 10)
                   [year - AROUND, year + AROUND]
                 else DATE_PHRASES[raw]
                 end
        bounds && { "not_before" => bounds[0], "not_after" => bounds[1], "raw" => raw }.compact
      end

      # [origin, title] — the keletkezés and cím columns. Letter 30 ships
      # its "Erdőd, 1514. február 8." in the title column with the origin
      # empty: a yearless origin beside a dated title takes the title's
      # value (the title is then empty).
      def letter_columns(token)
        origin = Normalize.nfc(token.loci[1].to_s.strip)
        title = Normalize.nfc(token.loci[2].to_s.strip)
        return [title, ""] if origin.empty? && title.match?(/\d{4}/)

        [origin, title]
      end

      # A letter's origin column: the years bound it (editor-restored
      # digits in brackets count: "15[2]9" is 1529); előtt = before, után
      # = after, körül = around; "XVI. sz. eleje" (the 16th century's
      # beginning) closes at 1533. No year, no date — and no place.
      def letter_date(origin)
        years = origin.delete("[]").scan(/(?<!\d)(\d{4})(?!\d)/).flatten.map { |y| Integer(y, 10) }
        years << 1533 if origin.include?("XVI. sz. eleje")
        return nil if years.empty?

        bounds = if years.size == 1 && origin.include?("előtt") then [nil, years.first]
                 elsif years.size == 1 && origin.include?("után") then [years.first, nil]
                 elsif years.size == 1 && origin.include?("körül") then [years.first - AROUND, years.first + AROUND]
                 else years.minmax
                 end
        { "not_before" => bounds[0], "not_after" => bounds[1], "raw" => origin }.compact
      end

      # "Várkony, 1485. március 31." → "Várkony"; "[Visegrád. 1479-1490.]"
      # → "Visegrád"; a column opening with a year or a bracketed year
      # names no place.
      def letter_place(origin)
        head = origin.delete_prefix("[").split(/[,.]/, 2).first.to_s.strip
        head.match?(/\A\p{L}/) ? head : nil
      end
    end
  end
end
