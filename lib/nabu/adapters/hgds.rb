# frozen_string_literal: true

require_relative "sentence_lines_parser"
require_relative "../fetch/zip_fetch"

module Nabu
  module Adapters
    # hgds — the Old Hungarian codices of the Hungarian Generative
    # Diachronic Syntax project (HGDS; Research Institute for Linguistics
    # of the Hungarian Academy of Sciences, 2009–2013, OTKA 78074) as
    # packaged by HistCorp (Uppsala, E. Pettersson): Zenodo record 10017218
    # "The HistCorp Collection of Historical Corpora and Resources - Part
    # II" (2018-03-09), the Hungarian member hungarian-HGDS-all.zip. The
    # library's first Hungarian text: the codex literature of 1440–1539 —
    # legends, sermons, the Hussite Bible fragments (Munich, Vienna), the
    # Jordánszky Bible, prayer books and rules of the convents.
    #
    # == Shape (censused 2026-12-23 from the one zip)
    #
    # hungarian-HGDS-all.zip (25,214,824 bytes, md5
    # 5c70c489cc7a6cfa6dc30dbe13b1ece0) — ONE top dir hungarian/ (ZipFetch
    # strips it) holding hungarian-readme-HGDS and HGDS/ with four grains:
    #
    #   txt/<date>-<sigle>_orig.txt   47 — the codex in its original
    #       orthography under a TEI-style "# key: value" header (title,
    #       edition, printedDate, words, sentences, transcription
    #       principles). THE DOCUMENT. Two line shapes, both upstream's:
    #       the 12 codices of the normalized subcorpus are split one
    #       SENTENCE per line (17–187 words a line); the other 35 keep the
    #       MANUSCRIPT line (3–12 words, "-" carrying a split word over).
    #       Either way the passage is upstream's line. (The header's
    #       "sentences" count matches neither shape — 23,328 over the 47
    #       against 301,647 lines; kept verbatim as upstream's claim.)
    #   norm/<date>-<sigle>_norm.txt  12 — the same sentences in the
    #       project's hand-normalized modern spelling. A LAYER of its
    #       codex (annotation "normalized"), never a document.
    #   tok/<date>-<sigle>_orig.txt   47 — the txt files re-cut one token
    #       per line by HistCorp's UDPipe run: derived from txt, a
    #       discovery skip by rule.
    #   anno/<date>-<sigle>_conll.txt  5 — CoNLL-U lemma/POS/morphology
    #       for five codices, segmented into ~3x more sentences than the
    #       txt lines (Könyvecse: 1,811 vs 575), so it does not align to
    #       the passages; a discovery skip by rule (the lemma layer rides
    #       the Old Hungarian Corpus's per-text tsv instead, declared).
    #   norm/experiments/  21 — HistCorp's spelling-normalization
    #       train/dev/test splits (Pettersson et al. 2014): an NLP
    #       experiment set, not text; skipped by rule.
    #
    # Reconciliation: the readme states "50 texts, with a total of
    # 2,217,071 tokens"; the zip serves 47 text files, and the
    # project's own site lists exactly 47 codices — the 47 are the whole
    # codex corpus (the readme's 50 is not reproduced by any grain of the
    # zip); the 47 headers' word counts sum to exactly 2,217,071. Dry
    # parse of the whole zip 2026-12-23: 47 documents / 301,647 passages,
    # 13,985 carrying the normalized layer (11 codices), 0 errors; 73
    # rule skips (47 tok, 5 anno, 21 experiments), 0 unrecognized.
    #
    # == Identity
    #
    #   document urn  urn:nabu:hgds:<sigle>     (BirkK, JokK, MunchK, …)
    #   passage urn   <document urn>:<n>        (the line's PHYSICAL number
    #                                            in the txt file — the
    #                                            sentence-lines family)
    #
    # The sigle is the project's own abbreviation (unique across the 47);
    # the date prefix of the file stem is metadata, never identity.
    #
    # == Text
    #
    # Verbatim, NFC'd at the boundary (12 files ship non-NFC). The
    # project's editorial marks stay in the text as transcribed: {12r}
    # folio loci, [deleted], <inserted>, <<rubric>>, (illegible), "-@@"
    # and "== ==" line-break joins, ⁊, ꝑ and the other abbreviation
    # letters. The locus in force at each line's start rides "folio";
    # further loci opened inside the line ride "folio_breaks". Latin
    # rubrics stay inside the Hungarian lines (declared coarse: language
    # hu throughout).
    #
    # == The normalized layer
    #
    # Where a norm file exists AND its sentence count equals the txt's,
    # sentence n's normalized form rides annotation "normalized" (searchable,
    # AnnotationKeys). 11 of the 12 align exactly; the Birk Codex's norm
    # file splits one sentence where the txt does not (160 vs 161 lines,
    # drifting from sentence 133), so it is NOT attached — misattaching a
    # normalization to its neighbour is worse than none; the document
    # records "normalized_skipped" with both counts.
    #
    # == Axes
    #
    # Date: the header's printedDate (the manuscript's date as the project
    # states it) on the :structured lane — years and ranges exactly;
    # century phrases by the POMIC thirds convention ("beginning of the
    # 16th century" → 1501–1533, "middle of the 15th" → 1434–1467, "first
    # quarter" → 1501–1525, "first half" → 1501–1550); "before 1508" is
    # open below. Lect: hu by date band (hu:old to 1526, hu:mid after).
    # Place: none in the asset (the header's location field is empty in
    # all 47). Title: the header's, with two upstream slips corrected
    # from the project's own codex list (TITLE_ERRATA).
    #
    # == License (read 2026-12-23)
    #
    # Zenodo record license field cc-by-4.0; the readme: "Free, please
    # cite Eszter Simon: Corpus building from Old Hungarian codices. In:
    # Katalin É. Kiss (ed.): The Evolution of Functional Left Peripheries
    # in Hungarian Syntax. Oxford University Press." → attribution.
    class Hgds < Nabu::Adapter
      ZIP_NAME = "hungarian-HGDS-all.zip"
      ZIP_URL = "https://zenodo.org/records/10017218/files/#{ZIP_NAME}".freeze

      LANGUAGE = "hu"
      URN_PREFIX = "urn:nabu:hgds:"
      TXT_DIR = File.join("HGDS", "txt")
      NORM_DIR = File.join("HGDS", "norm")
      TXT_SUFFIX = "_orig.txt"
      NORM_SUFFIX = "_norm.txt"

      # The grains read for nothing, each a counted discovery skip.
      SKIPPED_GRAINS = {
        File.join("HGDS", "tok", "*") => "tok — the txt re-cut one token per line (derived)",
        File.join("HGDS", "anno", "*") => "anno — CoNLL-U for five codices, not aligned to the sentences",
        File.join("HGDS", "norm", "experiments", "*") => "norm/experiments — normalization train/dev/test splits"
      }.freeze

      # file stem: "<date>-<sigle>_orig.txt"; the sigle is the last
      # hyphen-free run (dates carry hyphens: "1492-1494-FestK").
      STEM = /\A(?<date>.+)-(?<sigle>[^-]+)\z/

      # A folio/page locus as the project marks it ({1a}, {12r}, {52v},
      # {3rb}); other braces are expansions ({er}, {etc.}) and stay text.
      LOCUS = /\{(\d+(?:[rv][ab]?|[ab])?)\}/

      # Two header titles the project's own codex list (omagyarkorpusz.
      # nytud.hu/en-codices.html, read 2026-12-23) names otherwise: ErsK is
      # the Érsekújvár Codex (the header repeats SzekK's title) and PeerK
      # the Peer Codex (the header repeats BodK's). The header's title
      # rides "upstream_title".
      TITLE_ERRATA = { "ErsK" => "Érsekújvár Codex", "PeerK" => "Peer Codex" }.freeze

      # Century phrases → [not_before, not_after], the POMIC thirds
      # convention (a century's beginning/middle/end = its first/middle/
      # last third).
      DATE_PHRASES = {
        "end of the 15th century -- beginning of the 16th century" => [1467, 1533],
        "turn of the 15th and 16th centuries" => [1467, 1533],
        "middle of the 15th century" => [1434, 1467],
        "beginning of the 16th century" => [1501, 1533],
        "first quarter of the 16th century" => [1501, 1525],
        "first half of the 16th century" => [1501, 1550]
      }.freeze

      # Header fields mined into document metadata (empty ones dropped).
      HEADER_FIELDS = {
        "ID" => "histcorp_id", "sourceDescription" => "edition", "genre" => "genre",
        "transcriptionPrinciples" => "transcription_principles", "words" => "words",
        "sentences" => "sentences", "retrievedFrom" => "retrieved_from",
        "retrieveDate" => "retrieve_date", "availability" => "availability"
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "hgds",
        name: "HGDS — the Old Hungarian codices (Hungarian Generative Diachronic Syntax, via HistCorp)",
        license: "CC BY 4.0 — the Zenodo record's license field (cc-by-4.0, record 10017218, " \
                 "\"The HistCorp Collection of Historical Corpora and Resources - Part II\", " \
                 "E. Pettersson, 2018); the readme: \"Free, please cite Eszter Simon: Corpus " \
                 "building from Old Hungarian codices. In: Katalin É. Kiss (ed.): The Evolution " \
                 "of Functional Left Peripheries in Hungarian Syntax. Oxford University Press.\" " \
                 "Read 2026-12-23.",
        license_class: "attribution",
        upstream_url: "https://doi.org/10.5281/zenodo.10017218",
        parser_family: "sentence-lines"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: ZIP_NAME, zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      def initialize
        super
        @parser = SentenceLinesParser.new
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::ZipFetch.sync!(
          url: ZIP_URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
          progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        notes = [result.not_modified ? "not modified (304)" : "#{ZIP_NAME} unpacked",
                 attic_notes(result.atticked)].compact.join("; ")
        Nabu::FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: notes)
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "hgds fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, TXT_DIR, "*#{TXT_SUFFIX}")).each do |path|
          stem = File.basename(path, TXT_SUFFIX)
          match = STEM.match(stem) or next
          yield Nabu::DocumentRef.new(
            source_id: MANIFEST.id, id: "#{URN_PREFIX}#{match[:sigle]}", path: File.expand_path(path),
            metadata: { "stem" => stem, "sigle" => match[:sigle] }
          )
        end
      end

      def discovery_skips(workdir)
        notes = []
        skipped = SKIPPED_GRAINS.sum do |glob, note|
          count = Dir.glob(File.join(workdir, glob)).count { |path| File.file?(path) }
          notes << "#{count} × #{note}" if count.positive?
          count
        end
        stray = Dir.glob(File.join(workdir, TXT_DIR, "*")).reject do |path|
          path.end_with?(TXT_SUFFIX) && STEM.match?(File.basename(path, TXT_SUFFIX))
        end
        notes.concat(stray.map { |path| "unrecognized txt member: #{File.basename(path)}" })
        DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: stray.size, notes: notes)
      end

      def parse(document_ref)
        stem = document_ref.metadata.fetch("stem") { File.basename(document_ref.path, TXT_SUFFIX) }
        sigle = document_ref.metadata.fetch("sigle") { STEM.match(stem)[:sigle] }
        header, sentences = read(document_ref.path)
        normalized, norm_note = normalized_layer(document_ref.path, stem, sentences.size)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: TITLE_ERRATA.fetch(sigle, header["title"] || sigle),
          metadata: metadata_for(header, sigle, stem, norm_note)
        )
        locus = nil
        sentences.each_with_index do |(number, text), index|
          loci = text.scan(LOCUS).flatten
          start_locus = text.match?(/\A\s*#{LOCUS}/o) ? loci.first : locus
          annotations = {}
          annotations["folio"] = start_locus if start_locus
          breaks = text.match?(/\A\s*#{LOCUS}/o) ? loci.drop(1) : loci
          annotations["folio_breaks"] = breaks unless breaks.empty?
          # a normalized Latin rubric is a bare "." — no letter, no layer
          annotations["normalized"] = normalized[index] if normalized&.[](index)&.match?(/\p{L}/)
          locus = loci.last || locus
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{number}", language: LANGUAGE,
                                        text: Normalize.nfc(text.strip), sequence: index,
                                        annotations: annotations)
        end
        raise Nabu::ParseError, "#{document_ref.id}: no sentences" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      # [header hash, [[physical line, text], …]] — the leading "# key:
      # value" block is the header; every later non-blank line a sentence.
      def read(path)
        header = {}
        sentences = []
        in_header = true
        @parser.each_sentence(path) do |number, text|
          if in_header && (field = text.match(/\A# (?<key>[A-Za-z]+):\s?(?<value>.*)\z/))
            value = field[:value].strip
            header[field[:key]] = Normalize.nfc(value) unless value.empty?
            next
          end
          in_header = false
          sentences << [number, text]
        end
        [header, sentences]
      end

      # [normalized sentence texts or nil, the skip note or nil].
      def normalized_layer(txt_path, stem, count)
        norm_path = File.join(File.dirname(txt_path), "..", "norm", "#{stem}#{NORM_SUFFIX}")
        return [nil, nil] unless File.file?(norm_path)

        _header, norm = read(norm_path)
        if norm.size != count
          return [nil, { "txt_sentences" => count, "norm_sentences" => norm.size,
                         "reason" => "sentence counts differ — the layer would misalign" }]
        end

        [norm.map { |_number, text| Normalize.nfc(text.strip) }, nil]
      end

      def metadata_for(header, sigle, stem, norm_note)
        meta = { "sigle" => sigle, "file_stem" => stem }
        meta["upstream_title"] = header["title"] if TITLE_ERRATA.key?(sigle)
        HEADER_FIELDS.each { |field, key| meta[key] = header[field] if header[field] }
        date = date_for(header["printedDate"])
        meta["date"] = date if date
        meta["normalized_skipped"] = norm_note if norm_note
        meta
      end

      def date_for(raw)
        return nil if raw.nil?

        bounds = case raw
                 when /\A(\d{4})\z/ then [Integer(::Regexp.last_match(1), 10)] * 2
                 when /\A(\d{4})\s*--?\s*(\d{4})\z/
                   [Integer(::Regexp.last_match(1), 10), Integer(::Regexp.last_match(2), 10)]
                 when /\Abefore (\d{4})\z/ then [nil, Integer(::Regexp.last_match(1), 10)]
                 else DATE_PHRASES[raw]
                 end
        return nil unless bounds

        { "not_before" => bounds[0], "not_after" => bounds[1], "raw" => raw }.compact
      end
    end
  end
end
