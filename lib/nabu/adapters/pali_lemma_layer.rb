# frozen_string_literal: true

require "json"
require "zlib"

require_relative "../errors"
require_relative "source_read"

module Nabu
  module Adapters
    # The read seam over the lemmatized Pāli canon (dangerzig/pali-canon,
    # fetched by Adapters::PaliCanonLemmas into canonical/pali-canon-lemmas/):
    # SuttaCentral's Mahāsaṅgīti root text lemmatized token by token against
    # the Digital Pāli Dictionary, keyed by SuttaCentral's own segment ids —
    # the ids the held suttacentral passages already carry. Read-only; the
    # module mints no documents.
    #
    # == What upstream serves (the delivery grains)
    #
    # - data/lemmatized/<basket>/<book>.json — one file per book, three
    #   container shapes: a whole text ({"id", "segments"}: dn20, and every
    #   abhidhamma/vinaya book, whose segments span many SuttaCentral texts),
    #   or a list of texts ("suttas": an1, sn1…; "items": kp, dhp…), each
    #   {"id" => SuttaCentral text uid, "segments"}. The JOIN never trusts the
    #   container id: a segment's own id ("dhp21:1", "dt1:0.1") is the key.
    #   Each segment: {"id", "pali", "tokens" => [{"word", "lemma", "pos",
    #   "root"?, "lemma_alternatives"?}]} (a sandhi token carries "sandhi" +
    #   "components" instead of a lemma) — tokens are the segment's words
    #   lowercased with punctuation stripped, written with ṃ where the held
    #   text writes ṁ. ACCEPTED: the silver layer.
    # - data/lemmatized/_stats.json — the run's provenance (lemmatizer and
    #   DPD versions, word totals). Read as provenance, never as rows.
    # - evaluation/heldout-dpd/gold_items.jsonl.gz — one line per word DPD's
    #   editor bolded in an example sentence, with its headword. ACCEPTED when
    #   located (seg_id + tok_idx) with no "reason"; a line carrying "reason"
    #   (upstream could not place it: a grammar-book example, a partial bold
    #   with no matching sandhi part…) is SKIPPED BY RULE and counted. A
    #   located item may name a compound COMPONENT of its token (comp_idx),
    #   and one token may carry several items — so gold rides a token as a
    #   LIST ("gold"), never as a replacement of the silver lemma.
    #
    # == Alignment (asserted, never forced)
    #
    # A segment's tokens join the held segment text word by word: the held
    # text's letter runs, lowercased and with ṃ folded to ṁ, must equal the
    # upstream words folded the same way, in order. Equal → each token keeps
    # the HELD surface form (case and ṁ as held) beside its lemma; unequal →
    # the segment yields no tokens and is counted as a mismatch. A segment
    # with no held text (upstream keeps SuttaCentral's blank layout
    # segments; SuttaCentral's parser skips them) is counted as unheld.
    class PaliLemmaLayer
      LEMMATIZED_DIR = File.join("data", "lemmatized")
      STATS_FILE = File.join(LEMMATIZED_DIR, "_stats.json")
      GOLD_FILE = File.join("evaluation", "heldout-dpd", "gold_items.jsonl.gz")
      CONTAINER_KEYS = %w[suttas items].freeze
      WORD = /[\p{L}\p{M}]+/

      # A file the seam cannot read faithfully.
      class FormatError < Nabu::Error; end

      Provenance = Data.define(:lemmatizer_version, :dpd_version, :total_words, :unique_words)

      # One upstream segment: its SuttaCentral id, upstream's copy of the
      # text, and the raw token hashes.
      Segment = Data.define(:id, :text, :tokens, :file)

      # One located gold judgment: the token it names and DPD's headword.
      GoldItem = Data.define(:segment_id, :token_index, :lemma, :pos, :component)

      # The gold file read whole: located items by segment, and the census.
      Gold = Data.define(:by_segment, :lines, :located, :skipped_by_reason) do
        def for(segment_id) = by_segment.fetch(segment_id, {})
      end

      # What align returns: annotation tokens, or nil with the reason.
      Alignment = Data.define(:tokens, :status)

      # Counts over a whole join (align_all).
      Census = Data.define(:segments, :aligned, :mismatched, :unheld, :tokens, :gold_attached)

      def self.fold(word) = word.downcase.tr("ṃ", "ṁ")

      def initialize(dir)
        @dir = dir
      end

      attr_reader :dir

      def provenance
        stats = read_json(File.join(@dir, STATS_FILE))
        Provenance.new(lemmatizer_version: stats["lemmatizer_version"], dpd_version: stats["dpd_version"],
                       total_words: stats["total_words"], unique_words: stats["unique_words"])
      end

      # The book files, sorted, relative to the tree (the stats file excluded).
      def files
        base = File.join(@dir, LEMMATIZED_DIR)
        Dir.glob("**/*.json", base: base).reject { |rel| rel == File.basename(STATS_FILE) }.sort
      end

      # Every segment of every book, file order then upstream order. One
      # book is parsed at a time (the largest is 83 MB).
      def each_segment
        return enum_for(:each_segment) unless block_given?

        files.each do |rel|
          units(read_json(File.join(@dir, LEMMATIZED_DIR, rel)), rel).each do |unit|
            Array(unit["segments"]).each do |segment|
              yield Segment.new(id: segment.fetch("id"), text: segment["pali"].to_s,
                                tokens: Array(segment["tokens"]), file: rel)
            end
          end
        end
      end

      def gold
        @gold ||= read_gold
      end

      # Join one upstream +segment+ onto the held segment text (class note).
      def align(segment, held_text, gold_items: gold.for(segment.id))
        return Alignment.new(tokens: nil, status: :unheld) if held_text.nil? || held_text.strip.empty?

        held = held_text.unicode_normalize(:nfc).scan(WORD)
        words = segment.tokens.map { |token| self.class.fold(token.fetch("word")) }
        return Alignment.new(tokens: nil, status: :mismatch) unless held.map { |w| self.class.fold(w) } == words

        tokens = segment.tokens.each_with_index.map do |token, index|
          annotation_token(token, held[index], gold_items.fetch(index, []))
        end
        Alignment.new(tokens: tokens, status: :aligned)
      end

      # Join every segment against +held+ (anything answering [] by segment
      # id with the held text, or nil), yielding (segment, tokens) for the
      # aligned ones; returns the Census.
      def align_all(held)
        counts = Hash.new(0)
        each_segment do |segment|
          counts[:segments] += 1
          result = align(segment, held[segment.id])
          counts[result.status] += 1
          next unless result.status == :aligned

          counts[:tokens] += result.tokens.size
          counts[:gold_attached] += result.tokens.sum { |token| token.fetch("gold", []).size }
          yield segment, result.tokens if block_given?
        end
        Census.new(segments: counts[:segments], aligned: counts[:aligned], mismatched: counts[:mismatch],
                   unheld: counts[:unheld], tokens: counts[:tokens], gold_attached: counts[:gold_attached])
      end

      private

      def units(data, rel)
        return [data] if data.key?("segments")

        key = CONTAINER_KEYS.find { |name| data.key?(name) }
        raise FormatError, "#{rel}: no segments, suttas or items" unless key

        data.fetch(key)
      end

      # The annotations "tokens" contract: form (the held surface word),
      # lemma (the DPD headword, silver), pos (DPD's part of speech), root
      # and alternatives when upstream gives them, and gold — DPD's editor's
      # headwords for this token, when any. A sandhi token (about one in
      # ten: "pabbataṭṭhova" = pabbataṭṭho + iva) usually has NO lemma of its
      # own: upstream's split ("sandhi") and its lemmatized parts
      # ("components", each in the same shape) are kept as given. "editorial"
      # is upstream's mark on the abbreviation "pe" (peyyāla). A word DPD does
      # not know keeps its form alone.
      def annotation_token(token, form, gold_items)
        lexical_fields(form, token).merge(
          "sandhi" => token["sandhi"], "editorial" => token["editorial"],
          "components" => token["components"]&.map { |part| lexical_fields(part["word"], part).compact },
          "gold" => (gold_items.map(&:lemma).uniq unless gold_items.empty?)
        ).compact
      end

      def lexical_fields(form, token)
        { "form" => form, "lemma" => token["lemma"], "pos" => token["pos"], "root" => token["root"],
          "alternatives" => token["lemma_alternatives"] }
      end

      def read_gold
        path = File.join(@dir, GOLD_FILE)
        by_segment = {}
        counts = Hash.new(0)
        SourceRead.utf8_lines(path, label: "pali-canon-lemmas gold", gzip: true).with_index(1) do |line, lineno|
          counts[:lines] += 1
          item = parse_gold_line(line, lineno)
          next counts[:skipped] += 1 if item.nil?

          counts[:located] += 1
          ((by_segment[item.segment_id] ||= {})[item.token_index] ||= []) << item
        end
        Gold.new(by_segment: by_segment, lines: counts[:lines], located: counts[:located],
                 skipped_by_reason: counts[:skipped])
      rescue Zlib::Error, Errno::ENOENT, Nabu::ParseError => e
        raise FormatError, "#{path}: #{e.message}"
      end

      # nil = skipped by rule (upstream's own "reason", or no location).
      def parse_gold_line(line, lineno)
        raw = JSON.parse(line)
        return nil if raw["reason"] || raw["seg_id"].nil? || raw["tok_idx"].nil?

        GoldItem.new(segment_id: raw["seg_id"], token_index: Integer(raw["tok_idx"]),
                     lemma: raw.fetch("gold_mapped"), pos: raw["gold_mapped_pos"], component: raw["comp_idx"])
      rescue JSON::ParserError, KeyError, ArgumentError, TypeError => e
        raise FormatError, "#{GOLD_FILE}:#{lineno}: #{e.message}"
      end

      def read_json(path)
        JSON.parse(SourceRead.utf8_file(path, label: "pali-canon-lemmas"))
      rescue JSON::ParserError, Errno::ENOENT, Nabu::ParseError => e
        raise FormatError, "#{path}: #{e.message}"
      end
    end
  end
end
