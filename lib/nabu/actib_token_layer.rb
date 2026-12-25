# frozen_string_literal: true

require_relative "errors"

module Nabu
  # ACTib's part-of-speech layer laid on the held Derge Kangyur, with a
  # lookup lemma per token — the Classical Tibetan lane of the silver lemma
  # machine (`nabu lemma-enrich xct`, run through
  # script/actib_lemma_worker.rb). No model runs: the tags are ACTib's own
  # and the lemma is a dictionary lookup.
  #
  # == The three held inputs (nothing is fetched)
  #
  # - ACTib v2.0 (Meelen, Hill & Faggionato; Zenodo record 3951503, CC BY
  #   4.0 on the record), the `actib` module's pos/ layer: 103 BDRC volume
  #   files, one utterance per line, tokens `form/tag` in the SOAS tagset
  #   (n.count, v.past, case.gen …), inline `p<N>/page.num` and
  #   `ln<N>/line.num` markers, `<utt>` breaks. The annotation is automatic:
  #   the record says "post-processing was still done automatically and no
  #   manual correction was involved", and the method paper's abstract
  #   gives "end-to-end accuracy of our entire automatic pipeline of
  #   91.99%" (Meelen, Roux & Hill 2021, TALLIP 20).
  # - The anchor map Nabu publishes as nabu-data `xct/actib-anchors`
  #   (consumed back from canonical/nabu-data): one row per Kangyur passage
  #   URN → (ACTib_Volume, ACTib_Page, ACTib_Line). It is the join key.
  # - The lemma lookup tables of the held Classical Tibetan Corpus
  #   (canonical/classical-tibetan/archive/, CC BY): nonverbs-with-lemmas
  #   and verbs-with-lemmas, keyed by form + SOAS tag.
  #
  # == The join (asserted, never forced)
  #
  # A passage's anchor names one ACTib line; that line's tokens are the
  # passage's tokens only when their forms, concatenated, equal the
  # passage's letters with whitespace removed (token parity). Anything else
  # lands nothing and is counted by reason: no anchor row (refs the anchor
  # grammar could not place), no ACTib tokens at the anchored line, or
  # parity failed (ACTib's text differs from the held text there).
  # Measured 2026-12-25 over all 458,972 live Kangyur passages: 456,692
  # joined — exactly the anchor map's own exact rows — 2,176 parity
  # (its near + partial rows), 101 no line, 3 no anchor.
  #
  # Some upstream tokens carry a doubled slash (`བསྟུ//n.prop`,
  # `ln5//line.num`); upstream documents no meaning for it. The form is
  # read without the extra slash (the seg layer writes the bare form) and
  # the tag is kept; how many tokens carried it is counted.
  #
  # == The lemma (a lookup without context)
  #
  # Upstream's own rule (classical-tibetan-corpus archive/README.md), form
  # and tag as the key: the non-verb table first; else the verb table,
  # which may list several lemmas for one key, all kept (one token triple
  # per candidate, the SEDRA lane's "all" precedent); else the form itself.
  # It is a form + tag → lemma lookup with no further context, so a verb
  # homograph's candidates are not resolved. Punctuation (tag `punc`) gets
  # no lemma. A lemma's FINAL tsheg is dropped, so ཤེས་ and ཤེས are one
  # lemma; upstream's marked lemmas (གྱི་√case, ཀླུབ་√1) are kept verbatim —
  # their tsheg is not final, and they then equal the held
  # classical-tibetan source's own lemma rows.
  #
  # Each token is a [form, lemma, tag] triple — the local-lemmas shelf's
  # token shape, the third slot carrying ACTib's tag verbatim.
  class ActibTokenLayer
    LANGUAGE = "xct"
    # The record's licence (cc-by-4.0) and the lookup tables' (CC BY 4.0).
    LICENSE_CLASS = "attribution"
    VERSION = "2.0"

    POS_DIRNAME = "pos"
    POS_FILE_FORMAT = "UT4CZ5369-%s-0000.txt"
    LEXICON_FILES = [File.join("archive", "nonverbs-with-lemmas.txt"),
                     File.join("archive", "verbs-with-lemmas.txt")].freeze
    ANCHOR_COLUMNS = %w[URN ACTib_Volume ACTib_Page ACTib_Line].freeze

    PUNCT_TAG = "punc"
    UTTERANCE = "<utt>"
    # Page and line markers are known by their form: upstream tags 1,494
    # line markers (of 460,539) n.count, numeral, n.prop or adj instead of
    # line.num (censused over all 103 volumes, 2026-12-25); read as tokens
    # they would merge two lines and break both joins. No Tibetan token is
    # spelled in Latin letters.
    PAGE = /\Ap(\d+)\z/
    LINE = /\Aln(\d+)\z/
    PAGE_TAG = "page.num"
    LINE_TAG = "line.num"
    TSHEG = "་"

    # Parsed volumes kept in memory at once (passages arrive in catalog
    # order, which walks the volumes nearly in sequence).
    VOLUME_CACHE = 4

    FAILURES = %i[no_anchor no_line parity].freeze

    class FormatError < Nabu::Error; end

    # One passage's answer: the token triples, or nil with the reason.
    Resolution = Data.define(:tokens, :failure)

    attr_reader :stats

    def self.load(actib_dir:, anchors_dir:, lexicon_dir:)
      pos_dir = File.join(actib_dir.to_s, POS_DIRNAME)
      raise Nabu::Error, "no ACTib pos layer at #{pos_dir} — sync actib first" unless Dir.exist?(pos_dir)

      anchors = Dir.glob(File.join(anchors_dir.to_s, "*.csv"))
      raise Nabu::Error, "no ACTib anchor map at #{anchors_dir} — sync nabu-data first" if anchors.empty?

      lexicons = LEXICON_FILES.map { |name| File.join(lexicon_dir.to_s, name) }
      lexicons.each do |path|
        raise Nabu::Error, "no lemma table at #{path} — sync classical-tibetan first" unless File.file?(path)
      end
      new(pos_dir: pos_dir, anchors: read_anchors(anchors),
          nonverbs: read_lexicon(lexicons[0]), verbs: read_lexicon(lexicons[1]))
    end

    # { urn => [volume, page, line_or_nil] } over every anchor shard.
    def self.read_anchors(paths)
      paths.sort.each_with_object({}) do |path, anchors|
        index = nil
        File.foreach(path, encoding: Encoding::UTF_8) do |line|
          cells = line.chomp.split(",", -1)
          if index.nil?
            index = ANCHOR_COLUMNS.map { |name| cells.index(name) }
            raise FormatError, "#{path}: anchor header lacks #{ANCHOR_COLUMNS.join('/')}" if index.any?(&:nil?)

            next
          end
          urn, volume, page, row_line = index.map { |i| cells[i] }
          next if page.to_s.empty?

          anchors[urn] = [volume, page.to_i, row_line.to_s.empty? ? nil : row_line.to_i]
        end
      end
    end

    # { "form\ttag" => [lemma, …] } in file order, duplicates dropped.
    def self.read_lexicon(path)
      File.foreach(path, encoding: Encoding::UTF_8).with_object({}) do |line, table|
        form, tag, lemma = line.chomp.split("\t")
        next if form.to_s.empty? || tag.to_s.empty? || lemma.to_s.empty?

        list = table["#{form}\t#{tag}"] ||= []
        list << lemma unless list.include?(lemma)
      end
    end

    # One raw pos token → [form, tag, doubled_slash?]. The tag follows the
    # last slash; the extra slash of a doubled one is dropped.
    def self.split_token(raw)
      cut = raw.rindex("/")
      raise FormatError, "an ACTib token without a tag: #{raw.inspect}" if cut.nil? || cut.zero?

      form = raw[0...cut]
      doubled = form.end_with?("/")
      [form.sub(%r{/+\z}, ""), raw[(cut + 1)..], doubled]
    end

    def initialize(pos_dir:, anchors:, nonverbs:, verbs:)
      @pos_dir = pos_dir
      @anchors = anchors
      @nonverbs = nonverbs
      @verbs = verbs
      @volumes = {}
      @stats = Hash.new(0)
    end

    def anchor_count = @anchors.size

    # The passage's tokens through its anchor, or the failure reason.
    def resolve(urn, text)
      anchor = @anchors[urn]
      return fail_with(:no_anchor) if anchor.nil?

      volume, page, line = anchor
      tokens = volume_lines(volume)[[page, line]]
      return fail_with(:no_line) if tokens.nil? || tokens.empty?
      return fail_with(:parity) unless tokens.map(&:first).join == letters(text)

      @stats[:joined] += 1
      Resolution.new(tokens: tokens.flat_map { |form, tag| triples(form, tag) }, failure: nil)
    end

    # The lemmas of one form + tag by upstream's rule (see class note);
    # [] for punctuation.
    def lemmas(form, tag)
      return [] if tag == PUNCT_TAG

      found = @nonverbs["#{form}\t#{tag}"] || @verbs["#{form}\t#{tag}"] || [form]
      found.map { |lemma| drop_final_tsheg(lemma) }.uniq
    end

    private

    def fail_with(reason)
      @stats[reason] += 1
      Resolution.new(tokens: nil, failure: reason)
    end

    def triples(form, tag)
      found = lemmas(form, tag)
      return [[form, nil, tag]] if found.empty?

      found.map { |lemma| [form, lemma, tag] }
    end

    def drop_final_tsheg(lemma)
      lemma.end_with?(TSHEG) ? lemma.delete_suffix(TSHEG) : lemma
    end

    # The comparison form: the held text's letters, whitespace removed
    # (catalog text is NFC at the adapter boundary).
    def letters(text) = text.to_s.gsub(/\s+/, "")

    # { [page, line_or_nil] => [[form, tag], …] } for one volume, parsed on
    # first use; an absent file is an empty volume.
    def volume_lines(volume)
      cached = @volumes.delete(volume)
      cached ||= parse_volume(volume)
      @volumes[volume] = cached
      @volumes.delete(@volumes.keys.first) while @volumes.size > VOLUME_CACHE
      cached
    end

    def parse_volume(volume)
      path = File.join(@pos_dir, format(POS_FILE_FORMAT, volume))
      return {} unless File.file?(path)

      lines = Hash.new { |hash, key| hash[key] = [] }
      page = nil
      line = nil
      File.foreach(path, encoding: Encoding::UTF_8) do |raw_line|
        raw_line.split.each do |raw|
          next if raw == UTTERANCE

          form, tag, doubled = self.class.split_token(raw)
          @stats[:doubled_slash] += 1 if doubled
          if (match = PAGE.match(form))
            @stats[:mistagged_marker] += 1 unless tag == PAGE_TAG
            page = match[1].to_i
            line = nil
          elsif (match = LINE.match(form))
            @stats[:mistagged_marker] += 1 unless tag == LINE_TAG
            line = match[1].to_i
          else
            lines[[page, line]] << [form.unicode_normalize(:nfc), tag]
          end
        end
      end
      lines.default_proc = nil
      lines
    end
  end
end
