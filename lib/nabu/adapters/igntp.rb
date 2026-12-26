# frozen_string_literal: true

require_relative "igntp_deposits"

module Nabu
  module Adapters
    # igntp: the International Greek New Testament Project's transcriptions
    # of Greek New Testament manuscripts, deposited in the University of
    # Birmingham's eData repository — the Pauline letters transcribed for the
    # Editio Critica Maior by IGNTP volunteers and the ERC CATENA project,
    # each file two independent transcriptions reconciled against the images
    # and proofread (deposited by H. A. G. Houghton, A. Myshrall and C. J.
    # Smith, R. Kevern for Galatians), and one gospel book transcribed whole
    # for a Birmingham thesis: papyri, majuscules, minuscules (commentary
    # manuscripts among them) and lectionaries, each verse as the scribe
    # wrote it, with the correctors' readings beside it.
    #
    # == Deposits (each read first-hand)
    #
    # - eph — record 1109, doi:10.25500/edata.bham.00001109 (2024-05-16):
    #   "XML transcriptions of 163 manuscripts of Ephesians"; read 2026-12-20.
    # - gal — record 1107, doi:10.25500/edata.bham.00001107 (2024-05-13):
    #   "XML transcriptions of 226 manuscripts of Galatians … created by
    #   volunteers for the International Greek New Testament Project and
    #   members of the ERC CATENA Project between 2012 and 2020"; read
    #   2026-12-26.
    # - rom — record 1111, doi:10.25500/edata.bham.00001111 (2024-05-17):
    #   "XML transcriptions of 166 manuscripts of Romans … between 2018 and
    #   2023"; read 2026-12-26.
    # - ga655 — record 1367, doi:10.25500/edata.bham.00001367 (2025-09-26),
    #   G. Oberholzer: "Transcriptions of the four gospels in this gospel
    #   book copied in the tenth or eleventh century" (Berlin, Staatsbibliothek,
    #   Graec. 4º 39); four files, one per gospel; read 2026-12-26.
    #
    # == License (read first-hand)
    #
    # Every record states "Licence: Creative Commons: Attribution 4.0"
    # (creativecommons.org/licenses/by/4.0) on the zip and on every file
    # (DC.rights cc_by_4). The headers say so in words ("Attribution 4.0
    # International (CC BY 4.0) …", "Licensed under a Creative Commons
    # Attribution 4.0 International License (CC BY 4.0) …", the INTF's
    # "This work is licensed under a Creative Commons Attribution 4.0
    # Unported License"). Some headers still read "Available for
    # noncommercial re-use provided attribution is made to the original
    # creators and the subsequent derivative is licensed as ShareAlike
    # (Creative Commons by-nc-sa)": 6 of Ephesians (GA 1, 33, 665, 0320,
    # 1240, 1837), 36 of Galatians, 9 of Romans and all four GA 655 files.
    # The records license the same files CC BY; the stricter statement is
    # carried honestly: those documents take license_override "nc" (the
    # hrcak-marulana per-record precedent), the rest the source class
    # (attribution). Credit the IGNTP and the transcribers each header names
    # (metadata "credits").
    # REJECTED by rule (Ephesians specimen under local/fixtures): each zip's
    # NT_GRC_basetext_<Book>.xml, the ECM's base text — an edition, not a
    # manuscript, its header reserving the Novum Testamentum Graece text to
    # the German Bible Society.
    #
    # == Delivery grains (enumerated per record)
    #
    # - the ZIP of each Pauline record (eph 23,289,211 B; gal 34,820,922 B;
    #   rom 68,958,953 B, each md5 = the record's stated checksum) — TAKEN:
    #   ecm_<book>/ holds the manuscript files + the base text
    #   (NT_GRC_<GA>_<Book>.xml), beside the depositor's .git/ repository,
    #   .DS_Store, .gitignore and __MACOSX/ forks. Only the NT_GRC_*_<Book>.xml
    #   members are unpacked: a .git/ under canonical/ would turn the tree
    #   into an embedded repo for the identity walk.
    # - the manuscript files one by one — the same transcriptions; subsumed
    #   by the zip, never fetched.
    # - each record's synopsis (<Book>-synopsis.xml / .html, every
    #   manuscript's reading verse by verse) — derived from these files.
    # - GA 655's four TEI files — TAKEN one by one (no zip of them); the
    #   record's GA655-PDF-transcriptions.zip is the same text as PDF.
    # - the IGNTP encoding guidelines (ePapers 4301) — documentation.
    #
    # == Reconciliation
    #
    # eph (2026-12-20): 163 manuscript files listed, the zip's 164 members =
    # those + the base text; 163 accepted (157 attribution + 6 nc) + 1 skipped
    # by rule; dry parse 22,820 passages, 356,729 tokens.
    # gal (2026-12-26): the description says 226 manuscripts; the record
    # lists 226 manuscript files, one of them GA 33 twice (files 49 and 50)
    # — 225 distinct; the zip's 228 NT_GRC_*_Gal.xml members are those 225 +
    # GA 177 and GA 2892 (in the zip, not listed one by one) + the base text.
    # Accepted 227 (191 attribution + 36 nc) + 1 skipped by rule.
    # rom (2026-12-26): 166 described and listed; the zip's 167 members =
    # those + the base text. Accepted 166 (157 attribution + 9 nc) + 1 skipped.
    # ga655: 4 files listed, 4 accepted (nc).
    # Dry parse of the new 397 (2026-12-26, 0 errors, 49 nc): Galatians
    # 30,965 passages, Romans 58,105, GA 655 3,820 (Matt 1,072, Mark 680,
    # Luke 1,188, John 880) — 92,890 passages, 1,487,922 tokens.
    #
    # == Documents and passages
    #
    # Document = one manuscript's book, urn urn:nabu:igntp:<book>:<GA slug>
    # (the file's GA token downcased: p46, 01, 075s — a supplement written by
    # a later hand into GA 075 —, 1739, l156; GA 655's gospels
    # urn:nabu:igntp:matt:655 …); passage = verse (…:eph.1.1), the title and
    # colophon (…:eph.inscriptio / eph.subscriptio), a further occurrence
    # lettered (…:eph.4.16.b). Text and annotations: NtvmrTeiParser. Every
    # witness is registered in the nt alignment hub (config/alignments.yml).
    #
    # == Axes (aggressive mining)
    #
    # - date — none in the deposits: the headers date the transcription and
    #   its archiving only. The manuscripts' dates come at the timeline from
    #   the Gregory–Aland reference table (config/gregory_aland_dates.yml)
    #   keyed on metadata "ga" — class attributed; a supplement stays undated.
    # - place — none: msIdentifier (and msFrag) is the PRESENT holding,
    #   metadata only.
    # - category — papyrus / majuscule / minuscule / lectionary from the
    #   INTF Liste docID (the title's key, or GA 655's altIdentifier).
    class Igntp < IgntpDeposits
      SLUG = "igntp"
      LANGUAGE = "grc"
      CATEGORIES = { "1" => "papyrus", "2" => "majuscule", "3" => "minuscule", "4" => "lectionary" }.freeze
      LISTE_KEY = /\A[1-4]\d{4}\z/
      # A later hand's supplement: 075S, or numbered when there are several
      # (1523S1, 1523S2 in Galatians, 1991S1/S2 in Romans).
      SUPPLEMENT = /\A(.+)S\d*\z/
      BASE_TEXT = "basetext"
      # The file names' book words → the urn's book stem (= the directory).
      BOOKS = { "Eph" => "eph", "Gal" => "gal", "Rom" => "rom", "Matt" => "matt", "Mark" => "mark",
                "Luke" => "luke", "John" => "john" }.freeze
      FILE_NAME = /\ANT_GRC_(.+)_(#{BOOKS.keys.join('|')})\.xml\z/
      URN_PREFIX = "urn:nabu:igntp:"

      # One Pauline record's zip: ecm_<letter>/NT_GRC_*_<Book>.xml into <id>/.
      def self.zip_deposit(id:, record:, file:, letter:, book:, sha256:, members:, state_file: nil)
        Deposit.new(id: id, record: "https://edata.bham.ac.uk/#{record}/",
                    doi: format("10.25500/edata.bham.%08d", record),
                    zip_url: "https://edata.bham.ac.uk/#{record}/#{file}", zip_sha256: sha256,
                    zip_top: "ecm_#{letter}", member_glob: "NT_GRC_*_#{book}.xml", member_count: members, dir: id,
                    state_file: state_file)
      end

      GA655_FILES = {
        "Matt" => [4, "b6e7ed1cee21046845500ecd96d27362216158069684827ae4c1b2c458c90f51"],
        "Mark" => [3, "fda64ea4cac2ba4d73d82f03c073deba8cc85bc9643f307f74b83a8b3465a742"],
        "Luke" => [2, "ea3faaeb0a9f3f4e699546e5427c92e5dbaa4b8a45ec01c180ecb605870b82e4"],
        "John" => [1, "ad2c49fd7d075b534fed3e741469f745c1538253f5b0b77ee3b33e92d945d623"]
      }.freeze

      DEPOSITS = [
        # sha256 of the zips downloaded 2026-12-20 (eph) and 2026-12-26 (gal,
        # rom); each md5 matched the record's stated checksum. The Ephesians
        # deposit keeps its first state file name.
        zip_deposit(id: "eph", record: 1109, file: "7/Ephesians-transcriptions.zip", letter: "ephesians",
                    book: "Eph", members: 164,
                    sha256: "e631ea6a649579f3bb584d623938bee88f56862a908fa35b0907781cfd41dce9",
                    state_file: ".igntp-fetch.json"),
        zip_deposit(id: "gal", record: 1107, file: "7/Galatians-transcriptions.zip", letter: "galatians",
                    book: "Gal", members: 228,
                    sha256: "0936872604212a85339cf3025c94e16e026f4b9e192b985b55d591a0fdda699e"),
        zip_deposit(id: "rom", record: 1111, file: "5/Romans-transcriptions.zip", letter: "romans",
                    book: "Rom", members: 167,
                    sha256: "0ad29f5a4c09be3da4bbc4e3400441aa949c3ef653dca2364bcaec0ad12a43a5"),
        Deposit.new(id: "ga655", record: "https://edata.bham.ac.uk/1367/", doi: "10.25500/edata.bham.00001367",
                    files: GA655_FILES.map do |book, (number, sha)|
                      { url: "https://edata.bham.ac.uk/1367/#{number}/NT_GRC_655_#{book}.xml", sha256: sha,
                        path: "#{BOOKS.fetch(book)}/NT_GRC_655_#{book}.xml" }
                    end)
      ].freeze

      # Back-compatible names of the first deposit (probes, docs).
      RECORD_URL = DEPOSITS.first.record
      DOI = DEPOSITS.first.doi
      ZIP_URL = DEPOSITS.first.zip_url

      CREDIT = "The International Greek New Testament Project (IGNTP) and the transcribers each file names; " \
               "deposited by H. A. G. Houghton, A. Myshrall and C. J. Smith (with R. Kevern for Galatians; " \
               "G. Oberholzer for GA 655), University of Birmingham eData (doi:10.25500/edata.bham.00001109, " \
               "doi:10.25500/edata.bham.00001107, doi:10.25500/edata.bham.00001111, " \
               "doi:10.25500/edata.bham.00001367)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "IGNTP — transcriptions of Greek New Testament manuscripts (Ephesians, Galatians, Romans; GA 655)",
        license: "Creative Commons Attribution 4.0 (each eData record, on every file: \"Licence: Creative " \
                 "Commons Attribution 4.0\", https://creativecommons.org/licenses/by/4.0; the headers: " \
                 "\"Attribution 4.0 International (CC BY 4.0) Available for re-use under a creative commons " \
                 "license provided attribution is made to the original creators\"). Credit the IGNTP and the " \
                 "named transcribers. Files whose headers read \"Creative Commons by-nc-sa\" (6 of Ephesians, " \
                 "36 of Galatians, 9 of Romans, the four of GA 655) carry that stricter licence per document " \
                 "(class nc). The ECM base texts are not used",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "ntvmr-tei",
        credit: CREDIT
      )

      def self.manifest = MANIFEST

      # The urn slug of a GA token: downcased, whitespace removed.
      def self.ga_slug(token) = siglum_slug(token)

      # The header's GA number as the file names it ("GA655" → "655").
      def self.header_ga(header) = header.ga&.delete_prefix("GA")

      def parse(document_ref)
        result = transcription(document_ref, "igntp transcription")
        header = result.header
        admit!(document_ref, header)
        build(document_ref, result, language: LANGUAGE, title: title_for(header, document_ref),
                                    metadata: metadata_for(header, result, document_ref),
                                    license_override: header.noncommercial ? NONCOMMERCIAL_CLASS : nil)
      end

      private

      def classify(rel, path)
        dir, name = rel.split("/", 2)
        return [:unknown, "#{rel}: non-corpus file"] unless name && BOOKS.value?(dir) && !name.include?("/")

        token, book = name.match(FILE_NAME)&.captures
        if token.nil? || BOOKS.fetch(book) != dir
          [:unknown, "#{rel}: not an NT_GRC_<GA>_<Book>.xml transcription of #{dir}/"]
        elsif token == BASE_TEXT
          [:skip, "#{rel}: the ECM base text — an edition, not a manuscript (its header reserves the " \
                  "Novum Testamentum Graece text to the German Bible Society) — skipped by rule"]
        else
          [:ref, Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{dir}:#{self.class.ga_slug(token)}",
                                       path: path, metadata: { "ga" => token, "book" => dir })]
        end
      end

      # The defenses: the header names the file's own manuscript and states
      # its licence (CC BY, or the NonCommercial statement → class nc).
      def admit!(document_ref, header)
        ga = document_ref.metadata.fetch("ga")
        unless self.class.header_ga(header) == ga
          raise ParseError, "#{document_ref.path}: the header names GA #{header.ga.inspect}, the file name #{ga}"
        end

        admit_license!(document_ref, header)
      end

      def title_for(header, document_ref)
        book = BOOK_NAMES.fetch(document_ref.metadata.fetch("book"))
        ga = self.class.header_ga(header)
        place = holding(header)
        place.empty? ? "GA #{ga}, #{book}" : "GA #{ga}, #{book} (#{place})"
      end

      def metadata_for(header, result, document_ref)
        key = header.key
        category = key&.match?(LISTE_KEY) ? CATEGORIES.fetch(key[0]) : nil
        ga = self.class.header_ga(header)
        {
          "ga" => ga, "liste_doc_id" => key, "category" => category, "supplement_of" => ga[SUPPLEMENT, 1],
          "book" => document_ref.metadata.fetch("book"), **header_metadata(header), **verse_counts(result),
          "record" => deposit_for(document_ref).record, "doi" => deposit_for(document_ref).doi,
          "facets" => category ? { "category" => { "values" => [category] } } : nil
        }.compact
      end

      # The declared record a document comes from (GA 655's gospels: 1367).
      def deposit_for(document_ref)
        book = document_ref.metadata.fetch("book")
        DEPOSITS.find { |deposit| deposit.id == book } || DEPOSITS.last
      end
    end
  end
end
