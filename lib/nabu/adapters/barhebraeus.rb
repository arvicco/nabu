# frozen_string_literal: true

require_relative "source_read"
require_relative "../normalize"

module Nabu
  module Adapters
    # barhebraeus — Gregory Barhebraeus (1226–1286), the Chronography
    # (ܡܟܬܒܢܘܬ ܙܒܢܐ, the secular first part of his Chronicon Syriacum): the
    # Syriac text of Paul Bedjan's edition (Paris: Maisonneuve, 1890), read
    # by OCR in the Open Seforim project (github.com/openseforim/barhebraeus,
    # ed. Ezra Brand; Zenodo doi:10.5281/zenodo.24458149). The library held
    # no Barhebraeus title before it.
    #
    # == Text quality (stated on every document)
    #
    # UNCORRECTED MACHINE READING: Kraken 7.1.1 with Beth Mardutho's Qoruyo
    # models (segmentation syr_print_seg03_91, recognition SyrEastSyr_01_18)
    # over the Toronto scan, turned into logical order; no page is proofread.
    # The project's own measured checks (README, read 2026-12-26): on the
    # pilot year AD 784 (p. 128) 55 of 58 words agree on consonants with an
    # independent hand transcription (95%; of the 3 differences 2 were the
    # reference's errors); Kraken drops the first letter of 1.2% of
    # line-initial words (460 pages measured, against 0.28% mid-line); 16
    # Bedjan readings confirmed wrong against the 1789 Bruns-Kirsch edition
    # (data/qa/confirmed.tsv); the vowel points and year digits are not
    # checked; the page number, running head and Bedjan's footnotes come out
    # as text lines. TEXT_QUALITY carries this on every document.
    #
    # == Delivery grains (the repo at tag v2026.11.23, read 2026-12-26)
    #
    # data/text/pNNN.txt — the OCR text of one page in logical order, one
    # printed line per line (TAKEN: one document per page). Not fetched (the
    # sparse cone): data/kraken/ (the same OCR in visual order, a duplicate),
    # data/translation/ (a machine English translation by a language model —
    # not this source's text), data/ft/ and data/translate_test/ (training
    # and model-test material), data/qa/ (the check tables), docs/ (the
    # rendered reader).
    #
    # == Documents and passages
    #
    # One document per page file (urn:nabu:barhebraeus:pNNN, the file's
    # number the printed page), one passage per OCR line, verbatim. The
    # page number, the running head and Bedjan's footnotes are not told
    # from the text: measured over the 599 pages (2026-12-26), 174 open
    # with a bare number, and only 28 of those numbers are the page's own —
    # the rest are note numbers or misreadings — so no line is classed by
    # position. A line that is a bare number carries annotation kind
    # "number" (a page or note number as read).
    #
    # == License
    #
    # "The OCR text, the transliteration, the corrections and the build
    # scripts: CC BY-SA 4.0 (see LICENSE), © 2026 Ezra Brand. Bedjan's
    # edition (Paris 1890) is in the public domain." (README, verbatim) →
    # attribution.
    class Barhebraeus < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "barhebraeus",
        name: "Barhebraeus, Chronography — the Syriac text of Bedjan's edition (1890), OCR (Open Seforim)",
        license: "CC BY-SA 4.0 (README, verbatim: \"The OCR text, the transliteration, the corrections and " \
                 "the build scripts: CC BY-SA 4.0 (see LICENSE), © 2026 Ezra Brand. Bedjan's edition (Paris " \
                 "1890) is in the public domain.\")",
        license_class: "attribution",
        upstream_url: "https://github.com/openseforim/barhebraeus",
        parser_family: "ocr-page-text",
        credit: "Barhebraeus, Chronicon Syriacum, ed. Bedjan (1890), OCR text, ed. Ezra Brand, Open Seforim " \
                "(doi:10.5281/zenodo.24458149), CC BY-SA 4.0"
      )

      RELEASE_TAG = "v2026.11.23" # the Zenodo release; its data/text tree (d96527ec) equals main's on 2026-12-26
      SPARSE_PATHS = ["/data/text/", "/README.md", "/LICENSE"].freeze
      TEXT_DIR = File.join("data", "text")
      REJECTED_DIRS = %w[kraken translation ft translate_test qa].freeze
      PAGE_FILE = /\Ap(\d{3})\.txt\z/
      URN_PREFIX = "urn:nabu:barhebraeus:"
      LANGUAGE = "syc"
      TITLE = "Barhebraeus, Chronography (ed. Bedjan 1890)"
      TEXT_QUALITY = "uncorrected machine reading: Kraken 7.1.1 with Beth Mardutho's Qoruyo East Syriac " \
                     "models, no page proofread. The project's measured checks: 55 of 58 words (95%) agree " \
                     "on consonants with an independent transcription of p. 128; 1.2% of line-initial words " \
                     "lose their first letter (460 pages measured); 16 readings confirmed wrong against the " \
                     "1789 edition; vowel points and year digits not checked; page numbers, running heads " \
                     "and footnotes come out as text lines"
      DATE = { "not_before" => 1264, "not_after" => 1286, "class" => "composition",
               "raw" => "Barhebraeus (1226–1286), maphrian of the East from 1264, wrote the Chronography " \
                        "in his last decades; its last pages are a continuation by another hand" }.freeze
      PLACE = "Maragha (Azerbaijan) — attributed: Barhebraeus's seat and the Ilkhanid library he worked in"
      BASE = "Paul Bedjan, Gregorii Barhebraei Chronicon Syriacum (Paris: Maisonneuve, 1890), the " \
             "University of Toronto scan (archive.org ketabademadatbez00barhuoft)"

      def self.manifest = MANIFEST

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: manifest.upstream_url, workdir: workdir, progress: progress, force: force,
                   ref: RELEASE_TAG, sparse: SPARSE_PATHS)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        page_paths(workdir).each do |path|
          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{File.basename(path, '.txt')}",
                                      path: File.expand_path(path), metadata: {})
        end
      end

      def parse(document_ref)
        number = Integer(File.basename(document_ref.path)[PAGE_FILE, 1], 10)
        lines = SourceRead.utf8_lines(document_ref.path, label: "barhebraeus")
                          .map { |line| Nabu::Normalize.nfc(line.strip) }.reject(&:empty?)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, title: "#{TITLE}, p. #{number}",
          canonical_path: document_ref.path, metadata: metadata(number)
        )
        lines.each_with_index do |text, index|
          annotations = { "line" => (index + 1).to_s }
          annotations["kind"] = "number" if text.match?(/\A\d+\z/)
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{index + 1}", language: LANGUAGE, text: text,
                                        sequence: index + 1, annotations: annotations)
        end
        document
      end

      # The rejected grains are outside the sparse cone, so a fetched tree
      # holds none; a tree that does (a full clone) counts them here.
      def discovery_skips(workdir)
        others = REJECTED_DIRS.sum { |dir| Dir.glob(File.join(workdir, "data", dir, "*")).count { |f| File.file?(f) } }
        notes = others.positive? ? ["#{others} file(s) of the rejected grains (#{REJECTED_DIRS.join(', ')})"] : []
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: others, unrecognized: 0, notes: notes)
      end

      private

      def page_paths(workdir)
        Dir.glob(File.join(workdir, TEXT_DIR, "p*.txt")).select { |path| File.basename(path).match?(PAGE_FILE) }.sort
      end

      def metadata(number)
        {
          "work" => "chronography", "work_title" => "Chronography (ܡܟܬܒܢܘܬ ܙܒܢܐ), the Chronicon Syriacum",
          "author" => "Gregory Barhebraeus (1226–1286)", "page" => number,
          "date" => DATE, "place" => PLACE, "genre" => "chronicle",
          "facets" => { "genre" => { "value" => "chronicle" } }, "base_edition" => BASE,
          "text_quality" => TEXT_QUALITY, "script" => "Syrc (East Syriac, vocalised)"
        }.compact
      end
    end
  end
end
