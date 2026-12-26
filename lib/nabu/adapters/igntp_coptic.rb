# frozen_string_literal: true

require_relative "igntp_deposits"
require_relative "source_read"

module Nabu
  module Adapters
    # igntp-coptic: transcriptions of Coptic New Testament manuscripts
    # deposited in the University of Birmingham's eData repository for the
    # Editio Critica Maior — the Gospel of John in 150 Sahidic manuscripts
    # (Hans Förster and colleagues, University of Vienna, 2010–15, converted
    # to XML at Birmingham in 2023), and the Pauline letters in Sahidic (and
    # one Lycopolitan) manuscripts and lectionaries made by the AHRC-DFG
    # project "The Earliest Translations of the Pauline Epistles"
    # (Göttingen / Münster — J. Delhez, S. Moawad, F. Feder, H. Strutwolf,
    # 2022–25): every verse as the scribe wrote it, with correctors'
    # readings, damaged letters and lacunae.
    #
    # == Deposits (read first-hand 2026-12-26)
    #
    # - john — record 1042, doi:10.25500/edata.bham.00001042 (2023-12-19):
    #   "XML transcriptions of 150 Sahidic manuscripts of the Gospel according
    #   to John produced by Dr. Hans Förster and colleagues at the University
    #   of Vienna"; one zip (sahidic-john-transcriptions.zip).
    # - gal — record 1271 (2025-05-02): "Transcriptions of Galatians in the
    #   following Coptic manuscripts: sa 4, sa 16L, sa 35, sa 37, sa 38, sa 90,
    #   sa 96, sa 97, sa 98, sa 291L, sa 292L, sa 293L, sa 296L, sa 371, sa
    #   400, ly 3, with a verse-by-verse synopsis"; 16 files.
    # - eph — record 1272 (2025-05-07): the same for Ephesians, 16 files (sa
    #   4, 16L, 35, 37, 38, 39, 90, 96, 97, 291L, 293L, 296L, 304L, 371, 400,
    #   507).
    # - paul — record 1273 (2025-05-08): "Complete transcriptions of the
    #   following thirteen Coptic manuscripts: ly3, sa 4, sa 35, sa 37, sa 38,
    #   sa 39, sa 90, sa 96, sa 97, sa 98, sa 371, sa 400, sa 507" — every
    #   Pauline book each manuscript holds (Romans to Hebrews).
    #
    # == License (read first-hand)
    #
    # Every record: "Licence: Creative Commons: Attribution 4.0"
    # (creativecommons.org/licenses/by/4.0, DC.rights cc_by_4). The John
    # headers: "Licensed under a Creative Commons Attribution 4.0
    # International License (CC BY 4.0)"; the Pauline headers: "This work is
    # licensed under a Creative Commons Attribution-ShareAlike 4.0
    # International License" (a link to the by-sa deed), "(C) 2025 Akademie
    # der Wissenschaften zu Göttingen", "(C) 2025 AHRC-DFG Project The
    # Earliest Translations of the Pauline Epistles". Both → attribution
    # (ShareAlike rides the statement each document carries). Credit the
    # transcribers each header names and the projects.
    #
    # == Delivery grains
    #
    # - record 1042's zip (1,440,101 B, md5 = the record's): TAKEN —
    #   sahidic-john-transcriptions/04_<siglum>.xml (150) beside coptic.xsl
    #   (a stylesheet) and __MACOSX/ (never unpacked).
    # - records 1271/1272's per-book files NT_COP_<siglum>_<Book>.xml: TAKEN
    #   one by one (no zip) — one document each.
    # - record 1273's whole-manuscript files <siglum>.xml: TAKEN, cut into
    #   one document per Pauline book the manuscript holds; a book that
    #   records 1271/1272 serve for the same manuscript (Galatians, Ephesians)
    #   is taken from that per-book file and skipped here by rule (the
    #   per-book files are the edition's — they keep 8 verses of sa 39's
    #   Ephesians the whole-manuscript file lacks).
    # - the synopses (Galatians-synopsis.xml/.html, Ephesians-synopsis…) —
    #   derived; not fetched.
    #
    # == Reconciliation (2026-12-26)
    #
    # john: 150 described = the zip's 150 04_*.xml, 150 accepted; ONE is
    # refused at parse: 04_sa296.xml carries sa296's text (its pages
    # "P65r-sa296" …) under a header copied from sa294 (title, n, smr and
    # NTVMR id 620294, msIdentifier) — the header-names-the-file defense
    # quarantines it, so 149 load. gal 16 and eph 16 files listed and
    # accepted. paul: 13 files → 21 manuscript × book documents (Romans to
    # Hebrews) + 22 manuscript × book pairs skipped as served by 1271/1272.
    # Dry parse: 202 documents / 15,572 passages / 233,072 tokens (John 149 /
    # 12,364; Galatians 16 / 986; Ephesians 16 / 1,001; the other Pauline
    # books 21 / 1,221).
    #
    # == Documents and passages
    #
    # Document = one manuscript's book, urn urn:nabu:igntp-coptic:<book>:
    # <siglum> (sa58, sa16l, ly3); passage = verse (…:john.19.7), a book's
    # incipit/explicit (…:gal.incipit), a further occurrence lettered. Text:
    # NtvmrTeiParser, the first hand. Every witness joins the nt hub.
    #
    # == Axes
    #
    # - dialect — the siglum's own claim: sa = Sahidic, ly = Lycopolitan
    #   (facet dialect → lect by rule).
    # - date — none in the deposits (the headers date the transcription).
    # - place — msIdentifier is the PRESENT holding, metadata only.
    class IgntpCoptic < IgntpDeposits
      SLUG = "igntp-coptic"
      LANGUAGE = "cop"
      URN_PREFIX = "urn:nabu:igntp-coptic:"
      DIALECTS = { "sa" => "Sahidic", "ly" => "Lycopolitan" }.freeze
      SIGLUM = /\A(sa|ly)\s*(\d+[A-Z]?)\z/i
      PER_BOOK = { "gal" => "Gal", "eph" => "Eph" }.freeze
      PER_BOOK_FILE = /\ANT_COP_(.+)_(Gal|Eph)\.xml\z/
      JOHN_FILE = /\A04_(.+)\.xml\z/
      WHOLE_FILE = /\A((?:sa|ly)\d+[A-Z]?)\.xml\z/
      # Every book key an ab or a paratext div names ("Rom.1.1",
      # "Gal.incipit").
      BOOK_KEY = /\bn="([1-3]?[A-Z][a-z]+)\.(?:\d+\.\d+|inscriptio|subscriptio|incipit|explicit)"/

      # One record's single files ([record file path, sha256]) into <id>/.
      def self.files_deposit(id:, record:, files:)
        Deposit.new(id: id, record: "https://edata.bham.ac.uk/#{record}/",
                    doi: format("10.25500/edata.bham.%08d", record),
                    files: files.map do |file, sha|
                      { url: "https://edata.bham.ac.uk/#{record}/#{file}", sha256: sha,
                        path: "#{id}/#{File.basename(file)}" }
                    end)
      end

      # sha256 of the files downloaded 2026-12-26 (records 1271, 1272, 1273).
      GAL_FILES = [
        ["55/NT_COP_ly3_Gal.xml", "04c4d2d807d23116bfc7b143386606ecc75d4dcbab88ab10099b9d15a4856436"],
        ["53/NT_COP_sa16L_Gal.xml", "b01681356f265ba46e7fd78a15c7f9a91e765b90c80abaaf99a1b09694b1f465"],
        ["45/NT_COP_sa291L_Gal.xml", "5cef9ed58f6fdfa87617c054a07b91c5a86449697e7cfec6a24f7106489afd3e"],
        ["44/NT_COP_sa292L_Gal.xml", "a5ceab34a7717a329c78894b321f8c5ac432145de233e037446e033fe7a7c5b4"],
        ["43/NT_COP_sa293L_Gal.xml", "f55202b612d8716b7f178111c57e514a5a0323cf46a8cd00ecc656a3465af7c6"],
        ["42/NT_COP_sa296L_Gal.xml", "0ca142acb0bbe80b596673db7b33b94af729555eaf9cb8ea37e46c54984208b9"],
        ["52/NT_COP_sa35_Gal.xml", "4abb971df2ad288370d26f1939de489f0395a39b6dfc352f05b04ebd68ab36a6"],
        ["41/NT_COP_sa371_Gal.xml", "6d6c9d661eb117b67ae6fad309dfba2c4bf1cb5376c6ffb28e898d13ad543c83"],
        ["51/NT_COP_sa37_Gal.xml", "f4156a87f3ec81729d274b3996ba2acc13c244ee9a4b9c15374382e19248d4b7"],
        ["50/NT_COP_sa38_Gal.xml", "949bacebcf9b70d8404c06a6300578be9a41daa86ef757ed08fb848567218418"],
        ["40/NT_COP_sa400_Gal.xml", "c70b07ab88df6039bac9bf6f275e8be6f3b2caf8dc939c9b13a6b5ac5c095445"],
        ["54/NT_COP_sa4_Gal.xml", "df5674ce80023f6f6d504bd7534cffea77a6ea0f95289710e31a52608d4f90ec"],
        ["49/NT_COP_sa90_Gal.xml", "ec4d205f48b19df3a5435d5e5a8ba9b72648f4e17e00a4a38c95c106ffe1ff67"],
        ["48/NT_COP_sa96_Gal.xml", "28b945fdfeae64feca81f6a89a35b5e6bcbd4c6d175a321382c3747f98dc1c94"],
        ["47/NT_COP_sa97_Gal.xml", "53d20805a9f249f4cd32e1e4edd919adacffc426b60520f2e2cca3876be0c41d"],
        ["46/NT_COP_sa98_Gal.xml", "a99bc3d9ee11f95b70b729041c4e104b0ac842af5fe043e23fda9cfb6c5b7339"]
      ].freeze

      EPH_FILES = [
        ["34/NT_COP_sa16L_Eph.xml", "37720b42595cdbe9433caff4b72a683159bd226ad203e319ecd453d5bf47ae2d"],
        ["26/NT_COP_sa291L_Eph.xml", "7b5918d2065a3e9a4739b3fd6c40c9fac05dc3dfbfd8aca1a6762fed681adcae"],
        ["25/NT_COP_sa293L_Eph.xml", "7d00759498051b0f0c542aa9008dc85e00904bd46663f9e3e6d867b3853bbbaa"],
        ["24/NT_COP_sa296L_Eph.xml", "8d4a8457cf51a341765689e5e1985d8353a147510ea9d63d2298dd736458ef31"],
        ["23/NT_COP_sa304L_Eph.xml", "ecbc52aca3fff7ff9ee8666499926f2385e67146e43f57b938531fd7e6b79889"],
        ["33/NT_COP_sa35_Eph.xml", "e8c9f7c6e81e88dd19e82d65f3ae025aad6ea9196f117636c0707796a13c3a5e"],
        ["22/NT_COP_sa371_Eph.xml", "7ad405efd7fc6212975db178c476da0a5e6e0182589fdd26fd0dc700126d38e0"],
        ["32/NT_COP_sa37_Eph.xml", "3f652015eb93961a0a982d6c82f6874376471fe0f34ff54eb040b9aed9074399"],
        ["31/NT_COP_sa38_Eph.xml", "f0b50f4acf8a3d7d5ef270551596a8a0532c17ad050c2ba8135f255f2a067829"],
        ["30/NT_COP_sa39_Eph.xml", "3e5dd6745dfda5138a5b166b36848e91da5b011bbcbc2b92693beda94b3d56e4"],
        ["21/NT_COP_sa400_Eph.xml", "2c12cade6eadcb9d86acf9a614c7f1e916a4e98380b609021f366c5536f801a6"],
        ["35/NT_COP_sa4_Eph.xml", "9b769da8efcc6c99c4489c925401722fc2caf51b976b76ef42bd12f7a9ea8227"],
        ["20/NT_COP_sa507_Eph.xml", "073ccaf4363ffed979a721628c14bc1edf1173f1755d758606b59a6ab24b17a1"],
        ["29/NT_COP_sa90_Eph.xml", "863b28a6f6fdb0646f47ad6b70da4ec7f4f3def6bd72130253c18855cd3f6984"],
        ["28/NT_COP_sa96_Eph.xml", "fae026ad2f0131dd3506bd324b13b1d5eed1947561577818972777bd06e4e494"],
        ["27/NT_COP_sa97_Eph.xml", "e769a755b8e0ce669f340c3221fdce9c598987b3fa01a66448f9d525fee26ea7"]
      ].freeze

      PAUL_FILES = [
        ["14/ly3.xml", "e9e2485ac745dd66adddf356ba6ff1a33f7fff07f11a3cbe2d18323c3c5887fb"],
        ["12/sa35.xml", "39f6b7a6beecb1e2db13ce3fe2bd5e103d10be550a99bed815f2cf01332f2ef6"],
        ["11/sa37.xml", "b758c797f5c473c70b873b5fd0dcee3c0cdaf704eda8b466c58a43f9b9c875cf"],
        ["3/sa371.xml", "225cdbf8a7347022824816bb25381a70d4e8465a554a0d6ec72290f21cd0595d"],
        ["10/sa38.xml", "1bc0a3609e55f73484665d98091496e093bdcc62581ccff3e36b945a6fa86a6b"],
        ["9/sa39.xml", "e3883979e211c44979fa1b29960e16855e4108c089a5c5726feaefa0d17028b0"],
        ["13/sa4.xml", "ef51689273e385c21011eb2503f7e275ad253c02819795424041eac8c50b6704"],
        ["2/sa400.xml", "76b849f34c0f46e8a14e6cc351f08e149a1fff57a9f5ae9b9578abd552accc35"],
        ["1/sa507.xml", "a7b1620ee1ad5336836ba7799399d9a2603bc09db7876ca86b8362ad9bd1f089"],
        ["8/sa90.xml", "770a2419d20d57a3e90ad3f64b75ab378135588cece42c7984439d7271c6c3f5"],
        ["7/sa96.xml", "75fb9a413f3cc6c3a5d4272c89bbb0ec483d8f4b0dac50fb148023d54fdaf89c"],
        ["5/sa97.xml", "00a2a1fd9dc73ada455c0bfd286ff70eed9aef1ee6003af7992d5a6d654682c3"],
        ["4/sa98.xml", "ec9bced1456984d55b376ac0150a7dde4b611403d939dee2df26d5d5d0c16a49"]
      ].freeze

      # sha256 of the zip downloaded 2026-12-26 (its md5 = the record's).
      DEPOSITS = [
        Deposit.new(id: "john", record: "https://edata.bham.ac.uk/1042/", doi: "10.25500/edata.bham.00001042",
                    zip_url: "https://edata.bham.ac.uk/1042/1/sahidic-john-transcriptions.zip",
                    zip_sha256: "a6320dcf335565a053db70fa1a9a62e750b2880581ac3e2a84a4d958e55033da",
                    zip_top: "sahidic-john-transcriptions", member_glob: "04_*.xml", member_count: 150, dir: "john"),
        files_deposit(id: "gal", record: 1271, files: GAL_FILES),
        files_deposit(id: "eph", record: 1272, files: EPH_FILES),
        files_deposit(id: "paul", record: 1273, files: PAUL_FILES)
      ].freeze

      CREDIT = "John: Hans Förster and colleagues (University of Vienna), for the IGNTP Editio Critica Maior; " \
               "the Pauline letters: J. Delhez, S. Moawad, F. Feder and H. Strutwolf, the AHRC-DFG project The " \
               "Earliest Translations of the Pauline Epistles (Akademie der Wissenschaften zu Göttingen); the " \
               "transcribers each file names. University of Birmingham eData (doi:10.25500/edata.bham.00001042, " \
               "doi:10.25500/edata.bham.00001271, doi:10.25500/edata.bham.00001272, " \
               "doi:10.25500/edata.bham.00001273)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Coptic New Testament manuscripts for the Editio Critica Maior — Sahidic John; Sahidic and " \
              "Lycopolitan Paul",
        license: "Creative Commons Attribution 4.0 (each eData record, on every file: \"Licence: Creative " \
                 "Commons: Attribution 4.0\", https://creativecommons.org/licenses/by/4.0). The John headers: " \
                 "\"Licensed under a Creative Commons Attribution 4.0 International License (CC BY 4.0)\"; the " \
                 "Pauline headers: \"This work is licensed under a Creative Commons Attribution-ShareAlike 4.0 " \
                 "International License\" (https://creativecommons.org/licenses/by-sa/4.0/), (C) 2025 " \
                 "Akademie der Wissenschaften zu Göttingen and the AHRC-DFG project — share alike for those. " \
                 "Credit the transcribers and projects named",
        license_class: "attribution",
        upstream_url: DEPOSITS.first.record,
        parser_family: "ntvmr-tei",
        credit: CREDIT
      )

      def self.manifest = MANIFEST

      # "sa16L" → "sa 16L" (the IGNTP's own spacing of the siglum).
      def self.display_siglum(token)
        match = SIGLUM.match(token.to_s)
        match ? "#{match[1].downcase} #{match[2]}" : token.to_s
      end

      def parse(document_ref)
        result = transcription(document_ref, "igntp-coptic transcription")
        header = result.header
        admit!(document_ref, header)
        build(document_ref, result, language: LANGUAGE, title: title_for(header, document_ref),
                                    metadata: metadata_for(header, result, document_ref), license_override: nil)
      end

      private

      def classify(rel, path)
        dir, name = rel.split("/", 2)
        return [:unknown, "#{rel}: non-corpus file"] unless name && !name.include?("/")

        case dir
        when "john" then john_ref(rel, name, path)
        when *PER_BOOK.keys then per_book_ref(rel, dir, name, path)
        when "paul" then whole_refs(rel, name, path)
        else [:unknown, "#{rel}: non-corpus file"]
        end
      end

      def john_ref(rel, name, path)
        token = name[JOHN_FILE, 1]
        return [:unknown, "#{rel}: not a 04_<siglum>.xml transcription of John"] unless token&.match?(SIGLUM)

        [:ref, ref("john", token, path)]
      end

      def per_book_ref(rel, dir, name, path)
        token, book = name.match(PER_BOOK_FILE)&.captures
        unless token&.match?(SIGLUM) && PER_BOOK[dir] == book
          return [:unknown, "#{rel}: not an NT_COP_<siglum>_#{PER_BOOK[dir]}.xml transcription"]
        end

        [:ref, ref(dir, token, path)]
      end

      # A whole manuscript → one ref per book it holds; a book the per-book
      # records serve for the same manuscript is skipped (counted once, the
      # file's note naming the books).
      def whole_refs(rel, name, path)
        token = name[WHOLE_FILE, 1]
        return [:unknown, "#{rel}: not a <siglum>.xml whole-manuscript transcription"] unless token

        workdir = File.dirname(path, 2)
        books = SourceRead.utf8_file(path, label: "igntp-coptic transcription").scan(BOOK_KEY).flatten.uniq
        stems = books.filter_map { |osis| book_stem(osis) }.uniq
        served = stems.select { |stem| PER_BOOK.key?(stem) && File.file?(per_book_path(workdir, stem, token)) }
        refs = (stems - served).map { |stem| ref(stem, token, path, only_book: stem) }
        @served_notes&.push(*served.map { |stem| "#{rel}: #{stem} — served by its per-book file; skipped by rule" })
        [:ref, refs]
      end

      def per_book_path(workdir, stem, token)
        File.join(workdir, stem, "NT_COP_#{token}_#{PER_BOOK.fetch(stem)}.xml")
      end

      def book_stem(osis)
        number = NtvmrTeiParser::OSIS[osis]
        number && BOOK_STEMS[number]
      end

      def ref(book, token, path, only_book: nil)
        Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{book}:#{self.class.siglum_slug(token)}",
                              path: path, metadata: { "siglum" => token, "book" => book,
                                                      "only_book" => only_book }.compact)
      end

      # The served-by-per-book skips join the file-level skips.
      def scan(workdir)
        @served_notes = []
        result = super
        result[:skipped].concat(@served_notes)
        result
      ensure
        @served_notes = nil
      end

      def admit!(document_ref, header)
        token = document_ref.metadata.fetch("siglum")
        unless self.class.siglum_slug(header.ga.to_s) == self.class.siglum_slug(token)
          raise ParseError, "#{document_ref.path}: the header names #{header.ga.inspect}, the file name #{token}"
        end

        admit_license!(document_ref, header)
      end

      def title_for(header, document_ref)
        name = "#{self.class.display_siglum(document_ref.metadata.fetch('siglum'))}, " \
               "#{BOOK_NAMES.fetch(document_ref.metadata.fetch('book'))}"
        place = holding(header)
        place.empty? ? name : "#{name} (#{place})"
      end

      def metadata_for(header, result, document_ref)
        token = document_ref.metadata.fetch("siglum")
        dialect = DIALECTS.fetch(token[SIGLUM, 1].downcase)
        alt = header.alt_identifiers || {}
        deposit = deposit_for(document_ref)
        {
          "siglum" => self.class.display_siglum(token), "dialect" => dialect,
          "lectionary" => token.end_with?("L") || nil, "book" => document_ref.metadata.fetch("book"),
          "whole_manuscript_file" => document_ref.metadata["only_book"] ? true : nil,
          "ntvmr_doc_id" => alt["NTVMR"], **header_metadata(header), **verse_counts(result),
          "record" => deposit.record, "doi" => deposit.doi,
          "facets" => { "dialect" => { "values" => [dialect] } }
        }.compact
      end

      def deposit_for(document_ref)
        return DEPOSITS.last if document_ref.metadata["only_book"]

        DEPOSITS.find { |deposit| deposit.id == document_ref.metadata.fetch("book") }
      end
    end
  end
end
