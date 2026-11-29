# frozen_string_literal: true

require "nokogiri"
require_relative "york_parsed_corpus"

module Nabu
  module Adapters
    # YCOE — the York-Toronto-Helsinki Parsed Corpus of Old English Prose
    # (Ann Taylor, Anthony Warner, Susan Pintzuk, Frank Beths; University of
    # York, 2003): 1.5 million words of Old English prose, c. 600–1150,
    # every sentence hand-parsed in the PPCME2 scheme adapted to Old
    # English. 100 texts on the Toronto Dictionary of Old English e-texts:
    # Ælfric's Catholic Homilies and Lives of Saints, Wulfstan, the Old
    # English Bede, Orosius, Boethius and Pastoral Care, the West Saxon
    # Gospels, five manuscripts of the Anglo-Saxon Chronicle, the laws,
    # charters and wills, the Blickling and Vercelli homilies, Bald's
    # Leechbook, Apollonius of Tyre. The shared York layer
    # (YorkParsedCorpus) holds the character decoding, the tree pass and the
    # fetch; this class holds the zip's layout and the mined metadata.
    #
    # == Upstream's delivery grains (the zip, census 2026-11-29)
    #
    # 2462.zip unpacks to one top-level ycoe/ directory (unwrapped by
    # ZipFetch): 288 files.
    # - psd/*.psd (100) → THE DOCUMENT GRAIN, urn:nabu:ycoe:<file name>
    #   (cocathom1.o3.psd → urn:nabu:ycoe:cocathom1.o3) — the corpus's own
    #   text key (its Text Information "File name"). The Helsinki period
    #   extension cannot leave the urn: codocu2.o12/codocu2.o2 and
    #   codocu3.o23/codocu3.o3 are different files whose tree IDs share the
    #   bare name (codocu2,…). The deposit is frozen, so the extension
    #   never moves.
    # - pos/*.pos (100) → REJECTED, skipped by rule: the same text as
    #   word_TAG pairs. The .psd carries every form and every tag the .pos
    #   does (and the trees, empties and codes), and the .pos carries no
    #   lemma — there is nothing to join.
    # - info/YcoeTextInfo.htm → MINED (the per-text record, below), never a
    #   document; the five other info/ pages (by name, by Cameron number, by
    #   file name, the bibliography, the index) list the same texts —
    #   skipped by rule.
    # - doc/ (74: the annotation manuals, CorpusSearch manuals, images) and
    #   the eight top-level pages (README, home, conditions, copyright,
    #   contents, file names, getting started, the order form) →
    #   documentation, skipped by rule.
    # Reconciliation: 100 accepted + 188 skipped by rule = the 288 files;
    # 100 = the "Texts by filename" list (info/YcoeTextFile.htm) and the
    # 100 records of info/YcoeTextInfo.htm (one record is filed as
    # cosolsat1.ox4 for the file cosolsat1.o4.psd — the record's spelling
    # rides as metadata "info_file_name"; the join is on the bare name).
    #
    # == Dry parse of the pinned zip (2026-11-29)
    #
    # 100 documents, 0 errors, 109,657 passages (one per tree) from 110,136
    # top-level blocks (the rest: title, scribe and interpolation markers,
    # the 47 set-aside trees, trees with no surface); 1,639,694 tokens with
    # a form, 1,450,863 of them words (punctuation tags aside — the Text
    # Information records' word counts sum to 1,450,376); 9,121 emended
    # tokens; 47 trees set aside by rule (25 files), 1 unnumbered tree, 1
    # unwrapped block; undefined codes: +E 5; skipped by rule 188, 0
    # unrecognized; ~31 s single-process. No urn repeats across the corpus.
    # See the shared layer for the rules.
    #
    # == Mined axes (info/YcoeTextInfo.htm, one record per text)
    #
    # Text name → the document title; DOE short title, Cameron number,
    # Manuscript, Manuscript date, Dialect, Genre, Latin translation (Yes /
    # No / ?), Word count, Edition, Remarks, Sawyer number (charters) →
    # metadata, labels verbatim, values whitespace-collapsed, NFC. The page
    # says: dialect comes from the Helsinki Corpus (71 records carry one;
    # "X as a dialect designation indicates unknown"), genre is Helsinki's
    # or the YCOE team's, the manuscript date is Ker's (1957).
    # - date: Ker's manuscript date (YorkParsedCorpus.ker_date — century,
    #   half, quarter; in./med./ex. declared coarse), the date of the
    #   witness the e-text transcribes (92 texts; one of them, coexodusP,
    #   in words: "probably second half of the eleventh century" (not in
    #   Ker)); where the record has none (8 texts: coaelhom and cowulf,
    #   whose editions draw on several manuscripts, and the six charter
    #   files, which carry Sawyer numbers instead) the Helsinki period of
    #   composition, class composition; else the manuscript period.
    #   composition_period and manuscript_period ride beside it from the
    #   file name (YcoeFiles.htm: "the first being period of composition,
    #   and second, period of manuscript"; one period = both).
    # - genre → config/kind_map.yml; dialect, genre, Helsinki period →
    #   facets (config/facet_map.yml).
    # - lect: bare ang. The registry (nabu-lects) has no Old English stage or
    #   dialect nodes; the period and dialect claims ride as metadata until
    #   it does.
    #
    # == License (research_private)
    #
    # The LLDS record: "This item is Academic Use and licensed under: Oxford
    # Text Archive" — the University of Oxford Text Archive User Agreement
    # (https://llds.ling-phil.ox.ac.uk/llds/xmlui/page/licence-ota). The
    # corpus's own YcoeConditions.htm adds: private scholarly research only,
    # no redistribution beyond scholarly citation, and "In the event of
    # differences between these and (1-5) above, the more restrictive shall
    # apply". Statements verbatim in TERMS. The repo is public, so no corpus
    # bytes enter git: fixtures live under the gitignored local/fixtures/ycoe/.
    class Ycoe < YorkParsedCorpus
      SLUG = "ycoe"
      URN_PREFIX = "urn:nabu:ycoe:"
      RECORD_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/2462"
      ZIP_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/2462/" \
                "2462.zip?sequence=4&isAllowed=y"
      # sha256 of the 14,940,476-byte zip (Last-Modified 2022-08-31),
      # downloaded 2026-11-29.
      ZIP_SHA256 = "cf2befe23e8f5a97cd541e25b4ce5857e997f2263e7232ec5251e490b72eb460"

      PSD_DIR = "psd"
      TEXT_INFO = "info/YcoeTextInfo.htm"

      # The record labels (whitespace-collapsed, verbatim) → metadata keys.
      FIELDS = {
        "DOE short title" => "doe_short_title", "Cameron number" => "cameron_number",
        "Manuscript" => "manuscript", "Manuscript date" => "manuscript_date", "Dialect" => "dialect",
        "Genre" => "genre", "Latin translation" => "latin_translation", "Word count" => "word_count",
        "Edition" => "edition", "Remarks" => "remarks", "Sawyer number" => "sawyer_number"
      }.freeze

      TERMS = [
        "The LLDS record (#{RECORD_URL}): \"This item is Academic Use and licensed under: Oxford Text " \
        "Archive\". The University of Oxford Text Archive User Agreement " \
        "(https://llds.ling-phil.ox.ac.uk/llds/xmlui/page/licence-ota): \"duplication or sale of all or " \
        "part of any of the data collections is not permitted, except that material may be duplicated by " \
        "you for your research use or educational purposes in electronic or print form\"; \"To use and to " \
        "make personal copies of any part of the data collections only for the purposes of non-commercial " \
        "research or teaching.\"",
        "The corpus's own Conditions of Use (YcoeConditions.htm, in the zip): \"User will make no " \
        "commercial use of the YCOE. User will use the YCOE only for private scholarly research, or for " \
        "scholarly research conducted within a research group.\" \"User will not redistribute the YCOE " \
        "to others except in limited passages under the ordinary standards of scholarly citation.\" " \
        "\"User will acknowledge the YCOE in any written work or oral presentations based on research " \
        "using these materials.\"",
        "The corpus home page (YcoeHome.htm): \"We hold copyright in the annotations, and freely grant " \
        "users permission to reproduce the annotations in the course of non-commercial scholarly " \
        "activity.\""
      ].join(" ").freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "YCOE — York-Toronto-Helsinki Parsed Corpus of Old English Prose",
        license: "#{TERMS} Read 2026-11-29 → local research ingest only, never redistributed",
        license_class: "research_private",
        upstream_url: RECORD_URL,
        parser_family: "penn-psd",
        credit: "Ann Taylor, Anthony Warner, Susan Pintzuk and Frank Beths, The York-Toronto-Helsinki " \
                "Parsed Corpus of Old English Prose (University of York, 2003); Oxford Text Archive"
      )

      def self.manifest = MANIFEST

      private

      def psd_dir = PSD_DIR

      def grain_note(rel)
        if rel.start_with?("pos/") && rel.end_with?(".pos")
          "the part-of-speech view of the same text (word_TAG, no lemma) — the .psd carries every form and tag"
        elsif rel == TEXT_INFO
          "the per-text information page — mined into each document's metadata, not a document"
        elsif rel.start_with?("info/") then "a listing of the same texts — documentation"
        elsif rel.start_with?("doc/") then "the annotation and CorpusSearch manuals — documentation"
        elsif !rel.include?("/") && rel.end_with?(".htm") then "a page of the distribution's documentation"
        end
      end

      def document_title(document_ref, _extras)
        record(document_ref)&.fetch("Text name", nil) || super
      end

      def document_metadata(document_ref)
        metadata = super
        record = record(document_ref) || {}
        FIELDS.each { |label, key| metadata[key] = record[label] if record[label] }
        metadata["word_count"] = Integer(metadata["word_count"].delete(","), 10) if metadata["word_count"]
        info_name = record["File name"]
        metadata["info_file_name"] = info_name if info_name && info_name != document_ref.metadata.fetch("name")
        metadata.merge(period_metadata(document_ref.metadata["helsinki_period"], metadata["manuscript_date"]))
      end

      def period_metadata(extension, manuscript_date)
        composition, manuscript = self.class.period_digits(extension)
        periods = { "helsinki_period" => extension,
                    "composition_period" => composition && self.class.helsinki_period(composition),
                    "manuscript_period" => manuscript && self.class.helsinki_period(manuscript) }.compact
        periods["date"] = document_date(manuscript_date, periods)
        periods.compact
      end

      def document_date(manuscript_date, periods)
        ker = self.class.ker_date(manuscript_date)
        return ker if ker

        if (period = periods["composition_period"])
          return period_date(period, "Helsinki period of composition").merge("class" => "composition")
        end

        periods["manuscript_period"] && period_date(periods["manuscript_period"], "Helsinki period of the manuscript")
      end

      def period_date(period, what)
        { "not_before" => period["not_before"], "not_after" => period["not_after"],
          "raw" => "#{period['label']} (#{what})" }.compact
      end

      # The Text Information record for the ref: the record of the same
      # file name, else the one record sharing its bare name (cosolsat1.ox4
      # for cosolsat1.o4 — class notes); nil when neither exists.
      def record(document_ref)
        workdir = File.dirname(document_ref.path, 2)
        records = (@records ||= {})[workdir] ||= text_info(workdir)
        records.fetch(document_ref.metadata.fetch("name")) do
          stem = document_ref.metadata.fetch("stem")
          candidates = records.select { |name, _| name.split(".", 2).first == stem }.values
          candidates.first if candidates.size == 1
        end
      end

      # record name => { label => value } from info/YcoeTextInfo.htm.
      def text_info(workdir)
        path = File.join(workdir, TEXT_INFO)
        return {} unless File.file?(path)

        page = Nokogiri::HTML(SourceRead.utf8_file(path, label: SLUG), nil, "UTF-8")
        page.css("h2 a[name]").each_with_object({}) do |anchor, records|
          table = anchor.parent.xpath("following-sibling::table[1]").first or next
          records[anchor["name"]] = table.css("tr").filter_map do |row|
            cells = row.css("td")
            [clean(cells[0].text), clean(cells[1].text)] if cells.size == 2
          end.to_h
        end
      end

      def clean(text) = Nabu::Normalize.nfc(text.gsub(/\s+/, " ").strip)
    end
  end
end
