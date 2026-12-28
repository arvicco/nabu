# frozen_string_literal: true

require "json"
require_relative "source_read"
require_relative "corpus_masoreticum_notes"

module Nabu
  module Adapters
    # The Masorah notes of Corpus Masoreticum (Heidelberg Center for Jewish
    # Studies), as published in its edition platform BIMA and exported as
    # an offline text dataset by Igor Mendel Itkin (Zenodo record 25022112,
    # v1.0.0, 2026-12-09; BIMA snapshot of 2026-11-24): the Masora parva,
    # magna and finalis written in the margins of 1,550 published pages of
    # 18 Hebrew Bible manuscripts — the counts of words and spellings, the
    # lists of the verses sharing a form, the notes on accents and on
    # defective and plene writing that the Masoretes kept beside the text.
    # The library held no Masorah in any form before it.
    #
    # == Where a note lives: a source of its own, linked to the held verse
    #
    # A note is not a reading of the Leningrad text the library holds
    # (oshb): it is the margin of ANOTHER manuscript, one of eighteen, and
    # it often speaks of verses far from its page (an Mm list cites a
    # dozen books). So the notes are held whole as their own source — one
    # DOCUMENT per manuscript, one PASSAGE per note — and each note carries
    # the verse it is written on as a link to the held Leningrad verse
    # (urn:nabu:oshb:<book>:<chapter>.<verse>). The links ride the links
    # journal through this adapter's reference producer
    # (CorpusMasoreticumNotes): kind "masorah" from the note to the verse
    # it is on, kind "reference" from the note to every verse it cites —
    # so `nabu links urn:nabu:oshb:gen:1.2` lists the notes on Genesis 1:2
    # in every manuscript and the Masora magna lists citing it, with no new
    # store machinery (the journal's kinds are open strings).
    #
    # == Upstream / grains (the zip, whole-file census 2026-12-28)
    #
    # The record serves one zip, mitkin89/masora-1.0.0.zip (52,144,533
    # bytes, md5 73a42582… as the record states; one top folder). Inside:
    #
    #   data/manuscripts/<ms>.json  18 files — ACCEPTED, one DOCUMENT each
    #       (urn:nabu:corpus-masoreticum:<file stem, slugged>). Each holds
    #       the manuscript's published pages; each page its BIMA url, the
    #       chapters of its main text and its "contexts" — the transcribed
    #       regions of the page, each a list of readings.
    #     contexts of type mp / mm / mf (Masora parva / magna / finalis):
    #       ACCEPTED, one PASSAGE per note: 26,985 contexts, of which 16
    #       carry no transcribed reading (skipped by rule, counted) —
    #       26,969 notes, upstream's own "26,969 transcribed notes".
    #     contexts of other types — SKIPPED BY RULE, counted per type in
    #       #discovery_skips: BibleText (1,279: the page's main Bible text
    #       — the manuscript's own witness, a text layer for another
    #       packet), uncategorized (1,313), gl (241 glosses), sn (25), cm (2).
    #   data/translations-de/<ms>.json — the German working translation of
    #       every note, keyed by note uuid, per reading: ANNOTATIONS of the
    #       note ("translation_de", its status, the quoted German Bible
    #       edition). Made with AI assistance, every reading marked draft
    #       or partial by its maker — it never replaces the Hebrew.
    #   reports/word-links-audit.json — per note (26,969 rows) the verses
    #       of the page's own Bible text where the note's lemma stands
    #       ("source"; the Westminster text's coverage, "mt", as the
    #       fallback) and the verdict (sourceUnique 18,737 · sourceAmbiguous
    #       2,738 · mtUnique 474 · mtAmbiguous 130 · noMtMatch 3,115 ·
    #       unparsedLabel 1,775): READ for the note's target verses.
    #   data/word-links.json — the word positions in the Westminster
    #       Leningrad Codex: "notes" (the 604 MT-fallback notes, verse and
    #       word index) and "citations" (the cited verses' words, keyed by
    #       the citing reading): READ for the word indexes (0-based, words
    #       split at spaces and maqaf, as upstream counts).
    #   SKIPPED BY RULE (the same data again, or not data): data/notes.tsv
    #       (one row per reading — the same notes flattened), data/index.json
    #       (the catalogue and chapter index of the same pages),
    #       reports/citation-audit.json and reports/import-report.json
    #       (the reference audit and the source responses' hashes),
    #       scripts/ (the build code, MIT), manifest.json, CITATION.cff.
    #
    # Reconciliation: 18 documents = upstream's "18 Hebrew Bible
    # manuscripts"; 26,969 passages = its "26,969 transcribed notes"
    # (26,985 masora contexts less the 16 without a reading).
    #
    # == The note as a passage
    #
    # Text: the note's readings verbatim, in upstream order, joined by
    # " · " (a reading is one written segment: "גׄ", the count; "כי אל#",
    # a catchword of a cited verse — "#" marks a gap in the transcription).
    # Language hbo — Hebrew is stored byte-verbatim (the NFC exemption).
    # The notes' terms are partly Aramaic (לית, דסמיכ, בטעמ); the deposit
    # marks no language per note or reading, so none is claimed. The
    # BIMA label (the lemma the note is on, with its edition reference —
    # "מי אנכי Weil #386") rides verbatim as "label", its Hebrew head as
    # "lemma"; the note type as "type" (mp/mm/mf, upstream's code) and
    # "note_type" (its name, the passage facet); the page's label, BIMA url
    # and chapters; "on" (the target verses: ref, urn, word when known, and
    # "on_basis" the audit's verdict) and "cites" (each reading reference:
    # ref verbatim, urn, word when matched).
    #
    # == Axes
    #
    # The deposit carries no manuscript date or place: dating and places
    # stay undatable/unplaced (a follow-up may type the manuscripts'
    # catalogued dates from the holding libraries). The holding library is
    # carried where the label or upstream's attribution names it.
    #
    # == License
    #
    # The record's licence field "cc-by-sa-4.0"; LICENSE.md: "The Hebrew
    # transcriptions in data/manuscripts/ and the catalogue in
    # data/index.json come from Corpus Masoreticum, Heidelberg Center for
    # Jewish Studies, published in BIMA … under the Creative Commons
    # Attribution-ShareAlike 4.0 International License (CC BY-SA 4.0)",
    # and the translations and word references "are licensed under the
    # same CC BY-SA 4.0" → attribution.
    class CorpusMasoreticum < Nabu::Adapter
      RECORD = "25022112"
      RECORD_URL = "https://zenodo.org/records/#{RECORD}".freeze
      ZIP_NAME = "masora-1.0.0.zip"
      URL = "https://zenodo.org/api/records/#{RECORD}/files/mitkin89/#{ZIP_NAME}/content".freeze
      SHA256 = "d7553ef458c048225abb567f7402e7d3787241d3d2075d48ee38a8b4f8ca0712" # md5 73a42582… (the record's)
      URN_PREFIX = "urn:nabu:corpus-masoreticum:"
      LANGUAGE = "hbo"
      MANUSCRIPTS = File.join("data", "manuscripts")
      TRANSLATIONS = File.join("data", "translations-de")
      AUDIT = File.join("reports", "word-links-audit.json")
      WORD_LINKS = File.join("data", "word-links.json")
      NOTE_TYPES = { "mp" => "Masora parva", "mm" => "Masora magna", "mf" => "Masora finalis" }.freeze
      READING_JOIN = " · "
      SKIPPED_PATHS = {
        "data/notes.tsv" => "the same notes flattened, one row per reading (upstream)",
        "data/index.json" => "the catalogue and chapter index of the same pages (upstream)",
        "reports/citation-audit.json" => "the audit of the reading references (the matches ride word-links.json)",
        "reports/import-report.json" => "the hashes of the source responses (provenance, not data)",
        "scripts" => "the build code (MIT)"
      }.freeze
      TEXT_QUALITY = "Hebrew: the Corpus Masoreticum project's own transcription of the manuscripts' " \
                     "Masorah, keyed by hand in BIMA (only pages the project marked published; \"#\" marks " \
                     "a gap). German: a working translation made with AI assistance, every reading marked " \
                     "draft or partial by its maker — a reading aid, not a scholarly rendering. Word links: " \
                     "automatic exact matches of the note's lemma in the page's text, not verified anchors"

      # The holding library, where the manuscript's label or upstream's
      # attribution names it (the stem is the deposit's file name). Not
      # carried where neither does (Okhla.Halle.4, Valmadonna.Ms.1: the
      # attribution reads "not provided").
      REPOSITORIES = {
        "B32inf." => "Veneranda Biblioteca Ambrosiana, Milan",
        "Berlin.Ms.or.fol.1213_Bibel_mit_Masora" => "Staatsbibliothek zu Berlin",
        "Berlin.Ms.or.quart.9.HD" => "Staatsbibliothek zu Berlin",
        "BnF.Hebreu.6" => "Bibliothèque nationale de France, Paris",
        "BnF._Departement_des_manuscrits._Hebreu_5" => "Bibliothèque nationale de France, Paris",
        "British.Library.Add.Ms.15282_Duke_of_Sussex" => "British Library, London",
        "British.Library.Add.Ms.21160_Yonah_Pentateuch" => "British Library, London",
        "British.Library.Or.2091" => "British Library, London",
        "Codex.Parma.3289" => "Biblioteca Palatina, Parma",
        "Copenhagen.Cod.Heb.11.Ebermannstadt_Pentateuch" => "Det Kongelige Bibliotek, Copenhagen",
        "Munich.Cod.hebr.2" => "Bayerische Staatsbibliothek, Munich",
        "Oxford.Bodleian.Library.MS.Canonici.Or.137" => "Bodleian Libraries, Oxford",
        "Vat.Urb.ebr.1" => "Biblioteca Apostolica Vaticana",
        "Vat.ebr.14" => "Biblioteca Apostolica Vaticana",
        "Vat.ebr.468" => "Biblioteca Apostolica Vaticana",
        "Wien.Codex.Hebr.016" => "Österreichische Nationalbibliothek, Vienna"
      }.freeze

      # The held Leningrad text's documents (oshb, urn:nabu:oshb:<stem>),
      # by the two spellings the deposit uses: the full book names of its
      # word links ("II Samuel") and BIMA's own reference abbreviations
      # ("2 Sam", "Ex", "Am", "Jon"; the census of all 66,678 references,
      # 2026-12-28 — every one is a "<book> <c>:<v>" in these 39 books but
      # one, "Rashi on Deut 26:14:3", counted unresolved).
      OSHB_BOOKS = [
        %w[gen Genesis Gen], %w[exod Exodus Ex], %w[lev Leviticus Lev], %w[num Numbers Num],
        %w[deut Deuteronomy Deut], %w[josh Joshua Josh], %w[judg Judges Judg], ["1sam", "I Samuel", "1 Sam"],
        ["2sam", "II Samuel", "2 Sam"], ["1kgs", "I Kings", "1 Kings"], ["2kgs", "II Kings", "2 Kings"],
        %w[isa Isaiah Isa], %w[jer Jeremiah Jer], %w[ezek Ezekiel Ezek], %w[hos Hosea Hos], %w[joel Joel Joel],
        %w[amos Amos Am], %w[obad Obadiah Ob], %w[jonah Jonah Jon], %w[mic Micah Mic], %w[nah Nahum Nah],
        %w[hab Habakkuk Hab], %w[zeph Zephaniah Zeph], %w[hag Haggai Hag], %w[zech Zechariah Zech],
        %w[mal Malachi Mal], %w[ps Psalms Ps], %w[prov Proverbs Prov], %w[job Job Job],
        ["song", "Song of Songs", "Song"], %w[ruth Ruth Ruth], %w[lam Lamentations Lam],
        %w[eccl Ecclesiastes Eccl], %w[esth Esther Esth], %w[dan Daniel Dan], %w[ezra Ezra Ezra],
        %w[neh Nehemiah Neh], ["1chr", "I Chronicles", "1 Chr"], ["2chr", "II Chronicles", "2 Chr"]
      ].each_with_object({}) do |(stem, *names), map|
        names.each { |name| map[name] = "urn:nabu:oshb:#{stem}" }
      end.freeze

      VERSE_REF = /\A(.+?)\s+(\d+):(\d+)\z/
      # A single verse written into a BIMA label: one of the abbreviations
      # above, chapter:verse, not followed by a range or list mark.
      LABEL_VERSE = /(?<![A-Za-z0-9])((?:\d )?[A-Z][a-z]+)\s+(\d+):(\d+)(?![\d,\-–])/
      # The lemma: the label's head up to its first Latin letter or digit
      # (the edition reference — "Weil #386", "OH 2 #2U", "Gen 1:7").
      LEMMA_HEAD = /\A[^A-Za-z0-9]+/

      MANIFEST = Nabu::SourceManifest.new(
        id: "corpus-masoreticum",
        name: "Masorah notes of Corpus Masoreticum (BIMA), with German working translations",
        license: "CC BY-SA 4.0 — the Zenodo record's licence field \"cc-by-sa-4.0\"; LICENSE.md: the Hebrew " \
                 "transcriptions \"come from Corpus Masoreticum, Heidelberg Center for Jewish Studies, published " \
                 "in BIMA … under the Creative Commons Attribution-ShareAlike 4.0 International License (CC BY-SA " \
                 "4.0)\"; the German translations and word references \"are licensed under the same CC BY-SA 4.0\"",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "corpus-masoreticum-json",
        credit: "Corpus Masoreticum, Heidelberg Center for Jewish Studies (BIMA transcriptions); Igor Mendel " \
                "Itkin (ed.), Masorah notes from Corpus Masoreticum with German working translations, v1.0.0, " \
                "Zenodo, doi:10.5281/zenodo.25022112"
      )

      def self.manifest = MANIFEST

      def self.materialized_paths = [Nabu::ZipFetch::STATE_FILE]

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: ZIP_NAME, zip_url: URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      # The links to the held Leningrad verses ride the journal (class note).
      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        CorpusMasoreticumNotes.new(catalog: catalog, journal: journal)
      end

      def self.urn_for(stem) = "#{URN_PREFIX}#{slug(stem)}"

      def self.slug(label) = label.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")

      # "Genesis 1:2" / "Gen 1:2" → urn:nabu:oshb:gen:1.2, or nil.
      def self.verse_urn(ref)
        match = ref.to_s.strip.match(VERSE_REF) or return nil
        document = OSHB_BOOKS[match[1]] or return nil
        "#{document}:#{Integer(match[2], 10)}.#{Integer(match[3], 10)}"
      end

      def self.lemma(label)
        head = label.to_s[LEMMA_HEAD].to_s.strip
        head.empty? ? nil : head
      end

      # +sha256+ exists for the WebMock'd fetch tests; real syncs keep the pin.
      def initialize(sha256: SHA256)
        super()
        @sha256 = sha256
        @lookups = {}
      end

      def fetch(workdir, progress: nil, force: false)
        zip = Nabu::ZipFetch.new(url: URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
                                 progress: progress)
        begin
          zip.prepare!
          verify_pin!(zip)
          guard_mass_deletion!(workdir, zip.doomed_paths, force: force) unless zip.not_modified?
          zip.complete!
        ensure
          zip.cleanup!
        end
        @lookups = {}
        Nabu::FetchReport.new(sha: zip.sha, fetched_at: Time.now,
                              notes: ["#{ZIP_NAME} (record #{RECORD})", attic_notes(zip.atticked)].compact.join("; "))
      rescue Nabu::ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "corpus-masoreticum fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        manuscript_paths(workdir).each do |path|
          stem = File.basename(path, ".json")
          yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: self.class.urn_for(stem),
                                      path: File.expand_path(path), metadata: { "stem" => stem })
        end
      end

      # Counted at the CONTEXT grain (the rejected context types and the
      # masora contexts without a reading), plus the rejected files.
      def discovery_skips(workdir)
        counts = Hash.new(0)
        manuscript_paths(workdir).each do |path|
          read_json(path).fetch("pages").each do |page|
            page.fetch("contexts").each do |context|
              if !NOTE_TYPES.key?(context["type"])
                counts["#{context['type']} context(s) — not a Masorah note"] += 1
              elsif readings(context).empty?
                counts["Masorah context(s) without a transcribed reading"] += 1
              end
            end
          end
        end
        present = SKIPPED_PATHS.select { |rel, _| File.exist?(File.join(workdir, rel)) }
        notes = counts.sort.map { |what, count| "#{count} #{what} — skipped by rule" }
        notes += present.map { |rel, why| "#{rel}: #{why} — skipped by rule" }
        DiscoverySkips.new(skipped_by_rule: counts.values.sum + present.size, unrecognized: 0, notes: notes)
      end

      def parse(document_ref)
        stem = document_ref.metadata.fetch("stem")
        workdir = File.dirname(document_ref.path, 3)
        manuscript = read_json(document_ref.path)
        german = translations(workdir, stem)
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: "Masorah of #{manuscript.fetch('label')} (Corpus Masoreticum)",
                                      metadata: metadata(stem, manuscript))
        sequence = 0
        manuscript.fetch("pages").each do |page|
          page_slug = self.class.slug(page.fetch("label"))
          page.fetch("contexts").each_with_index do |context, index|
            next unless NOTE_TYPES.key?(context["type"])

            text = readings(context).map { |reading| reading.fetch("text").strip }.join(READING_JOIN)
            next if text.empty?

            sequence += 1
            document << Nabu::Passage.new(
              urn: "#{document_ref.id}:#{page_slug}.#{index + 1}", language: LANGUAGE, text: text,
              sequence: sequence, annotations: note_annotations(workdir, page, context, german[context["uuid"]])
            )
          end
        end
        document
      rescue JSON::ParserError, KeyError, ArgumentError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      def verify_pin!(zip)
        return if zip.not_modified? || zip.sha == @sha256

        raise Nabu::FetchError, "corpus-masoreticum: #{ZIP_NAME} misses its sha256 pin — fetched #{zip.sha}, " \
                                "pinned #{@sha256}; review the record and re-pin"
      end

      def manuscript_paths(workdir) = Dir.glob(File.join(workdir, MANUSCRIPTS, "*.json"))

      def read_json(path) = JSON.parse(SourceRead.utf8_file(path, label: MANIFEST.id))

      # The readings that carry transcribed text, in upstream order.
      def readings(context)
        Array(context["readings"]).select { |reading| reading["text"].is_a?(String) && !reading["text"].strip.empty? }
      end

      def metadata(stem, manuscript)
        pages = manuscript.fetch("pages")
        books = pages.flat_map { |page| Array(page["chapters"]) }.map { |chapter| chapter.sub(/\s+\d+\z/, "") }.uniq
        {
          "manuscript" => manuscript.fetch("label"), "shelfmark" => presence(manuscript["shelfmark"]),
          "attribution" => presence(manuscript["attribution"]), "repository" => REPOSITORIES[stem],
          "bima_id" => manuscript["id"], "pages" => pages.map { |page| page.fetch("label") },
          "books" => books, "record_url" => RECORD_URL, "text_quality" => TEXT_QUALITY
        }.compact
      end

      def note_annotations(workdir, page, context, german)
        label = context["label"].to_s
        targets = targets(workdir, context["uuid"], label)
        {
          "uuid" => context["uuid"], "type" => context["type"], "note_type" => NOTE_TYPES.fetch(context["type"]),
          "label" => presence(label), "lemma" => self.class.lemma(label),
          "page" => page.fetch("label"), "page_url" => page["url"],
          "page_chapters" => presence(Array(page["chapters"])),
          "on" => presence(targets[:on]), "on_basis" => targets[:basis],
          "cites" => presence(citations(workdir, context)),
          **german_annotations(context, german)
        }.compact
      end

      # The verses the note is ON: the audit's page-text verses, else its
      # Westminster fallback (with the word index word-links.json gives).
      #
      # Where the audit found none, the verse the transcribers wrote into
      # the label itself ("בראשית Gen 1:1; Ginsburg Resh #147") is their
      # own claim and is taken, basis "label" — only a single verse, never
      # a range or a list ("Note on Gen 46:8-27"; 19 labels in the deposit,
      # census 2026-12-28).
      def targets(workdir, uuid, label)
        row = audit(workdir)[uuid] or return { on: [], basis: nil }
        words = mt_words(workdir)[uuid] || {}
        refs = row["source"].to_a.empty? ? row["mt"].to_a : row["source"].to_a
        on = refs.map do |ref|
          { "ref" => ref, "urn" => self.class.verse_urn(ref), "word" => words[ref] }.compact
        end.uniq
        return { on: on, basis: row["reason"] } unless on.empty?

        stated = label_verse(label)
        stated ? { on: [stated], basis: "label" } : { on: [], basis: row["reason"] }
      end

      def label_verse(label)
        found = label.to_s.scan(LABEL_VERSE)
        return nil unless found.size == 1

        ref = "#{found[0][0]} #{found[0][1]}:#{found[0][2]}"
        urn = self.class.verse_urn(ref)
        urn ? { "ref" => ref, "urn" => urn } : nil
      end

      # Each reading reference, with the word index word-links.json matched
      # for it ("westminster-cited-*"), de-duplicated per (urn, word).
      def citations(workdir, context)
        words = cited_words(workdir)
        cites = readings(context).flat_map do |reading|
          Array(reading["references"]).map do |reference|
            ref = reference.fetch("label")
            { "ref" => ref, "urn" => self.class.verse_urn(ref), "word" => words[[reading["uuid"], ref]] }.compact
          end
        end
        cites.uniq { |cite| [cite["urn"] || cite["ref"], cite["word"]] }
      end

      def german_annotations(context, german)
        return {} unless german

        by_uuid = Array(german["readings"]).to_h { |reading| [reading["uuid"], reading] }
        rendered = readings(context).filter_map { |reading| by_uuid[reading["uuid"]] }
        texts = rendered.map { |reading| reading["de"].to_s.strip }.reject(&:empty?)
        return {} if texts.empty?

        {
          "translation_de" => texts.join(READING_JOIN),
          "translation_status" => rendered.any? { |reading| reading["status"] == "partial" } ? "partial" : "draft",
          "translation_editions" => presence(rendered.filter_map { |reading| reading["edition"] }.uniq),
          "uncertain" => presence(rendered.flat_map { |reading| Array(reading["uncertain"]) }.uniq)
        }.compact
      end

      def translations(workdir, stem)
        path = File.join(workdir, TRANSLATIONS, "#{stem}.json")
        File.file?(path) ? read_json(path).fetch("notes", {}) : {}
      end

      def audit(workdir)
        lookup(workdir, :audit) do
          path = File.join(workdir, AUDIT)
          rows = File.file?(path) ? read_json(path).fetch("rows") : []
          rows.to_h { |row| [row.fetch("uuid"), row] }
        end
      end

      # { note uuid => { "Psalms 2:2" => word index } } for the MT fallback.
      def mt_words(workdir)
        word_links(workdir)[:notes]
      end

      # { [reading uuid, reference label] => word index }.
      def cited_words(workdir)
        word_links(workdir)[:citations]
      end

      def word_links(workdir)
        lookup(workdir, :word_links) do
          path = File.join(workdir, WORD_LINKS)
          data = File.file?(path) ? read_json(path) : {}
          notes = data.fetch("notes", {}).transform_values do |note|
            Array(note["locations"]).to_h { |location| [location.fetch("label"), location["wordIndex"]] }
          end
          citations = {}
          data.fetch("citations", {}).each_value do |entry|
            Array(entry["locations"]).each do |location|
              key = [location["sourceReading"], location["sourceReference"]]
              citations[key] ||= location["wordIndex"]
            end
          end
          { notes: notes, citations: citations }
        end
      end

      def lookup(workdir, name)
        @lookups[[workdir, name]] ||= yield
      end

      def presence(value)
        return nil if value.nil?
        return (value.strip.empty? ? nil : value.strip) if value.is_a?(String)

        value.empty? ? nil : value
      end
    end
  end
end
