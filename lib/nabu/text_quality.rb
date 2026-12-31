# frozen_string_literal: true

module Nabu
  # The text-quality label of a source (architecture §5, "Text quality"):
  # how the words a reader sees came to be — an editor's text, a hand
  # transcription, OCR with or without correction, a model's reading of a
  # scan, a machine translation. Declared per source in
  # config/sources/<slug>.yml (`text_quality:`), whole-source grain: a
  # mixed source carries its dominant class and says so in a comment. The
  # label is read from the registry at render time (TierList), so it
  # reaches every hit, card and tool result with no catalogue column and
  # no rebuild, and the `--quality` filter is a source-set restriction on
  # the catalogue side, with no index change.
  module TextQuality
    # The values, best first — the ladder --min-quality reads. edited:
    # established by an editor or project (an edition, a curated database,
    # an annotated corpus, a born-digital reference work); transcribed:
    # keyed by hand from the print or manuscript, without an editor's
    # establishment; corrected-ocr: OCR or HTR the upstream states was
    # corrected; machine-read: read from the scans by a language or vision
    # model; raw-ocr: OCR or HTR as the engine read it (correction
    # unstated counts as none); machine-translated: a machine's
    # translation, not the original's words. A model's reading sits above
    # raw OCR: it reads the page as a reader would, where an OCR engine
    # reads glyphs.
    VALUES = %w[edited transcribed corrected-ocr machine-read raw-ocr machine-translated].freeze

    # What a reader is told each value is.
    LABELS = {
      "edited" => "edited text (an edition, a curated database or an annotated corpus)",
      "transcribed" => "transcribed by hand from the print or manuscript",
      "corrected-ocr" => "OCR or handwriting recognition, corrected",
      "machine-read" => "read from the scans by a language model, uncorrected",
      "raw-ocr" => "OCR or handwriting recognition, uncorrected",
      "machine-translated" => "machine translation"
    }.freeze

    # The kinds of registry row that carry no label: a module holds no
    # catalogue rows, and the shelves other than the library shelf hold
    # the owner's own notes, dossiers and lists, not a witness's text.
    # Every other row must declare one (test/source_text_quality_test.rb).
    EXEMPT_KINDS = %w[module].freeze
    EXEMPT_SHELVES = %w[local-language local-lemmas local-notes local-source].freeze

    module_function

    # The short tag a hit carries, or nil for edited text and for a
    # source without a label — ordinary output does not grow.
    def tag(value)
      return nil if value.nil? || value == "edited"

      value
    end

    def label(value) = LABELS[value]

    def rank(value) = VALUES.index(value) || VALUES.size

    # The values a reader's `--quality` list names ("edited,transcribed"),
    # or those at or above +min+ (`--min-quality`); nil when neither is
    # given. An unknown value raises Nabu::Error naming the set.
    def wanted(quality: nil, min: nil)
      return nil if blank?(quality) && blank?(min)

      listed = blank?(quality) ? VALUES : quality.to_s.split(",").map { |value| known!(value.strip) }
      return listed.uniq if blank?(min)

      floor = rank(known!(min.to_s.strip))
      listed.uniq.select { |value| rank(value) <= floor }
    end

    # The catalogue filter for +wanted+ values over +qualities+ ({slug =>
    # value}): { exclude_quality: [slugs] } — the labelled sources whose
    # value is not wanted; {} when nothing is asked or nothing is left
    # out. A source without a label is never left out by the list (it
    # makes no claim); the guard keeps the shipped tree fully labelled.
    def filter(wanted, qualities)
      return {} if wanted.nil?

      excluded = qualities.reject { |_slug, value| value.nil? || wanted.include?(value) }.keys.sort
      excluded.empty? ? {} : { exclude_quality: excluded }
    end

    def known!(value)
      return value if VALUES.include?(value)

      raise Nabu::Error, "quality must be one of #{VALUES.join(', ')}, got #{value.inspect}"
    end

    def blank?(value) = value.nil? || value.to_s.strip.empty?
  end
end
