# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"
require_relative "../lemma_keys"
require_relative "../adapters/source_read"

module Nabu
  module Store
    # The BOMM Flamenca lemma layer's projection (Store::LemmaLayers
    # registers it): the 15,030 lemmatised tokens of the opening of Flamenca
    # in BOMM's xml/Flamenca.xml laid on the held Carcassonne manuscript of
    # the romance (cometa, urn:nabu:cometa:bmc-34) — the only manuscript of
    # Flamenca, so both are the same text: BOMM's tokens are the edition's
    # words with modern punctuation and the enclitics cut off ("no -m"),
    # COMETA's lines the manuscript's ("nom"), one verse a passage.
    #
    # == The join
    #
    # Both sides are reduced to their letters (search-folded, u/v and i/j
    # merged, everything that is not a letter dropped) and read as two
    # streams, each letter remembering its token or its line. The streams
    # are walked together from the manuscript's first line: equal letters
    # advance both; at a difference the walk looks ahead for the next
    # ANCHOR letters of one stream in the next REACH letters of the other
    # and resumes there (an editor's added or omitted letter, a different
    # word division costs nothing; a passage one side lacks is stepped
    # over). A token lands on the line that holds all its letters; a token
    # with a letter left unmatched, or one that straddles two lines, lands
    # nothing and is counted (mismatched). Punctuation tokens and numerals
    # carry no lemma and are not read.
    #
    # == The rows
    #
    # One row per folded lemma per line, tier silver (the file is the
    # training table of an automatic lemmatiser; its lemmas are not stated
    # to be checked by hand, and its tags carry evident errors), surface
    # forms the BOMM words, the DOM's homograph numbers stripped as in the
    # bomm source's own index (LemmaKeys).
    module BommFlamencaProjection
      FILE = File.join("xml", "Flamenca.xml")
      DOCUMENT = "bmc-34"
      # const: letters that must agree to resume the walk after a difference
      ANCHOR = 12
      # const: how far ahead (letters) the walk looks for the resumption
      REACH = 400

      Token = Data.define(:form, :lemma)
      Census = Data.define(:landed, :mismatched)

      module_function

      # Lay the layer on the held manuscript (only on +ids+ when given).
      # Returns a LemmaLayers::Result.
      def apply_layer!(catalog, fulltext, layer, source_id, target_id, ids)
        path = File.join(layer.dir, FILE)
        empty = LemmaLayers::Result.new(passages: 0, rows: 0, mismatched: 0, gold_items: 0)
        return empty unless File.file?(path)

        passages = held_passages(catalog, layer, target_id)
        return empty if passages.empty?

        landed, census = join(tokens(path), passages.map { |passage| passage.fetch(:text) })
        wanted = ids&.to_set
        rows = rows_for(landed, passages, wanted, source_id: source_id, language: layer.language)
        written = LemmaLayers.insert_rows!(fulltext, rows)
        LemmaLayers::Result.new(passages: rows.map { |row| row[:passage_id] }.uniq.size, rows: written,
                                mismatched: census.mismatched, gold_items: 0)
      end

      # The lemma-bearing tokens of the file, in order.
      def tokens(path)
        doc = Nokogiri::XML(Adapters::SourceRead.utf8_file(path, label: path), &:nonet)
        doc.remove_namespaces!
        doc.xpath("//body//w").filter_map do |node|
          form = node.text.strip
          next if form.empty? || letters(form).empty? || node["type"].to_s.start_with?("POS=PON")

          Token.new(form: form, lemma: node["lemma"].to_s.strip)
        end
      end

      # [{ line index => [token, …] }, Census] for +tokens+ over the held
      # lines' texts.
      def join(tokens, lines)
        upper, upper_owner = stream(tokens.map(&:form))
        lower, lower_owner = stream(lines)
        matched = walk(upper, lower)
        landed = Hash.new { |hash, key| hash[key] = [] }
        missed = 0
        spans(upper_owner).each do |index, range|
          owners = range.map { |at| matched[at] && lower_owner[matched[at]] }
          next missed += 1 if owners.any?(&:nil?) || owners.uniq.size != 1

          landed[owners.first] << tokens.fetch(index)
        end
        [landed, Census.new(landed: tokens.size - missed, mismatched: missed)]
      end

      # [letters, owner index per letter] of a list of strings.
      def stream(texts)
        out = +""
        owners = []
        texts.each_with_index do |text, index|
          folded = letters(text)
          out << folded
          owners.concat([index] * folded.length)
        end
        [out, owners]
      end

      # The folded letters of +text+.
      def letters(text)
        Normalize.search_form(text.to_s, language: "pro").downcase.tr("vj", "ui").gsub(/[^[:alpha:]]/, "")
      end

      # { upper position => lower position } for the letters the walk pairs.
      def walk(upper, lower)
        pairs = {}
        i = 0
        j = 0
        while i < upper.length && j < lower.length
          if upper[i] == lower[j]
            pairs[i] = j
            i += 1
            j += 1
          else
            i, j = resume(upper, lower, i, j)
            break if i.nil?
          end
        end
        pairs
      end

      # The cheapest pair of positions at or after (from_upper, from_lower)
      # where ANCHOR letters agree — the fewest letters stepped over on both
      # sides together, REACH at most on either; [nil, nil] when none.
      def resume(upper, lower, from_upper, from_lower)
        window = lower[from_lower, REACH + ANCHOR].to_s
        best = nil
        (0..REACH).each do |skip|
          break if best && skip >= best.sum - from_upper - from_lower

          probe = upper[from_upper + skip, ANCHOR]
          break unless probe && probe.length == ANCHOR

          found = window.index(probe) or next
          candidate = [from_upper + skip, from_lower + found]
          best = candidate if best.nil? || candidate.sum < best.sum
        end
        best || [nil, nil]
      end

      # { token index => range of its letter positions }.
      def spans(owners)
        owners.each_with_index.with_object({}) do |(owner, at), out|
          out[owner] = out.key?(owner) ? (out[owner].first..at) : (at..at)
        end
      end

      def held_passages(catalog, layer, target_id)
        urn = "urn:nabu:#{layer.target}:#{DOCUMENT}"
        document_id = catalog[:documents].where(source_id: target_id, urn: urn, withdrawn: false).get(:id)
        return [] unless document_id

        catalog[:passages].where(document_id: document_id, withdrawn: false).order(:sequence)
                          .select(:id, :text, :language).all
      end

      def rows_for(landed, passages, wanted, source_id:, language:)
        spec = LemmaKeys.spec_for("bomm")
        landed.flat_map do |index, tokens|
          passage = passages.fetch(index)
          next [] if wanted && !wanted.include?(passage.fetch(:id))

          grouped = {}
          tokens.each do |token|
            LemmaKeys.lemmas({ "lemma" => token.lemma }, spec).each do |lemma|
              folded = LemmaKeys.fold(lemma, language: language)
              next if folded.empty?

              entry = grouped[folded] ||= { raw: lemma, forms: [], tokens: 0 }
              entry[:forms] << token.form unless entry[:forms].include?(token.form)
              entry[:tokens] += 1
            end
          end
          grouped.map do |folded, entry|
            { lemma_folded: folded, lemma_raw: entry[:raw], passage_id: passage.fetch(:id),
              language: passage.fetch(:language), surface_forms: entry[:forms].join(", "),
              tier: SilverLemmaIndexer::TIER, tokens: entry[:tokens], LemmaLayers::COLUMN => source_id }
          end
        end
      end

      private_class_method :held_passages, :rows_for, :walk, :resume, :spans, :stream
    end
  end
end
