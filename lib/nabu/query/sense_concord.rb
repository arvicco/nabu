# frozen_string_literal: true

require "json"
require_relative "senses"
require_relative "concord"

module Nabu
  module Query
    # The concordance by sense (`nabu concord --sense TERM [--lemma FORM]`):
    # keyword-in-context lines for a word in ONE dictionary sense, where the
    # annotated corpus carries token senses (the DCS gold tokens' WordSem
    # ids, and the UD Sanskrit-Vedic treebank's under the declared
    # inference — Query::Senses' class note).
    #
    # TERM selects the sense as `nabu sense` does (an id, a comma-joined
    # list, or a sense name); a name that names several senses is refused
    # with their ids, never mixed into one concordance. The passages come
    # from the precompiled sense facet pairs (passage grain), in corpus
    # order; the KEYWORD is token grain: read back off each shown passage's
    # stored tokens, it is the token citing the sense — with --lemma, the
    # token of that lemma citing it, so a passage citing one sense through
    # two words shows the word asked for — and the line is cut around that
    # token's own written occurrence (Concord#token_line).
    #
    # Without a lemma the total is the sense's passage count, exact, and
    # only the shown passages are read. With a lemma the pairs cannot say
    # which word cites the sense, so the sense's passages are read (up to
    # Concord::POOL_CEILING, the concordance's own read grain): the total
    # counts those whose citing tokens include the
    # lemma — exact within the pool, a floor past it — and the rest are
    # tallied by the words they cite the sense through (+others+).
    #
    # An absent or unbuilt sense index is Senses' honest error, never a scan.
    class SenseConcord
      # A passage as the line cutter takes it.
      Hit = Data.define(:urn, :text, :language, :license_class)
      # One line: the Concord::Row and the token it shows (its lemma, its
      # form as stored, every sense id it cites).
      Line = Data.define(:row, :lemma, :form, :ids)
      # +senses+: the Senses::Sense rows TERM selected (one, or the ids
      # typed); +total+: the passages with a line (+bounded+: a floor);
      # +read+: the sense's passages read, of +passages+ (all it has);
      # +others+: {lemma => passages} citing the sense through another word
      # (with a lemma only).
      Page = Data.define(:query, :senses, :lemma, :lines, :total, :bounded, :read, :passages, :others)

      # Senses named when a name is refused for naming several.
      # const: a render bound on the refusal, not a corpus claim
      REFUSAL_LIMIT = 8
      # Passages read per statement.
      # const: a statement-size bound (bound parameters per read), not a corpus claim
      SLICE = 500

      def initialize(catalog:, facet_map:, concord: nil)
        @catalog = catalog
        @senses = Senses.new(catalog: catalog, facet_map: facet_map)
        @concord = concord || Concord.new(catalog: catalog, fulltext: nil)
      end

      def page(term, lemma: nil, source: nil, limit: 20, offset: 0, width: Concord::DEFAULT_WIDTH,
               pool: Concord::POOL_CEILING)
        chosen = @senses.select(term, source: source)
        refuse_several!(chosen) unless Senses.id_list?(chosen.term)
        wanted = chosen.values.select_map(:value).to_set
        ids = chosen.pairs.select(:passage_id).distinct.order(:passage_id)
        lemma = Nabu::Normalize.nfc(lemma.to_s.strip) unless lemma.nil? || lemma.to_s.strip.empty?
        base = { query: chosen.term, senses: chosen.senses, lemma: lemma, passages: ids.count }
        return lemma_page(base, ids, wanted, limit: limit, offset: offset, width: width, pool: pool) if lemma

        lines = passages(ids.offset(offset).limit(limit).select_map(:passage_id)).map do |row|
          line_for(row, citing(row, wanted).first, width)
        end
        Page.new(**base, lines: lines, total: base[:passages], bounded: false, read: lines.size, others: {})
      end

      private

      # A name that names several senses: refused, the senses listed with
      # their ids (the most attested first) so the next command is typed.
      def refuse_several!(chosen)
        return if chosen.sense_total <= 1

        listed = chosen.senses.first(REFUSAL_LIMIT).map do |sense|
          label = [sense.headword, sense.gloss].compact.join(" — ")
          "#{sense.id} #{label.empty? ? '(not in a loaded shelf)' : label} (#{sense.passages} passages)"
        end
        more = chosen.sense_total - listed.size
        listed << "… #{more} more (`nabu sense #{chosen.term}` lists them)" if more.positive?
        raise Senses::Error, "concord: #{chosen.term.inspect} names #{chosen.sense_total} senses — give one id " \
                             "(--sense ID): #{listed.join('; ')}"
      end

      def lemma_page(base, ids, wanted, limit:, offset:, width:, pool:)
        read = ids.limit(pool + 1).select_map(:passage_id)
        bounded = read.size > pool
        read = read.first(pool)
        found = []
        others = Hash.new(0)
        read.each_slice(SLICE) do |slice|
          passages(slice).each do |row|
            cited = citing(row, wanted)
            own = cited.select { |token, _ids| same_lemma?(token["lemma"], base[:lemma]) }
            if own.empty?
              cited.map { |token, _ids| token["lemma"].to_s }.uniq.each { |word| others[word] += 1 }
            else
              found << [row, own.first]
            end
          end
        end
        lines = found.drop(offset).first(limit).map { |row, token| line_for(row, token, width) }
        Page.new(**base, lines: lines, total: found.size, bounded: bounded, read: read.size,
                         others: others.sort_by { |word, count| [-count, word] }.to_h)
      end

      def same_lemma?(stored, lemma)
        return false if stored.nil?

        stored = Nabu::Normalize.nfc(stored.to_s)
        stored == lemma || stored.downcase == lemma.downcase
      end

      # The [token, ids] pairs of +row+'s stored tokens citing a wanted id.
      def citing(row, wanted)
        annotations = JSON.parse(row[:json].to_s)
        @senses.token_senses(annotations, source: row[:source])
               .select { |_token, ids| ids.any? { |id| wanted.include?(id) } }
      rescue JSON::ParserError
        []
      end

      # The line for +row+ around +cited+ ([token, ids]; nil when no stored
      # token cites the sense — an unlocated row, said so like any other).
      def line_for(row, cited, width)
        hit = Hit.new(urn: row[:urn], text: row[:text], language: row[:language],
                      license_class: row[:license_class])
        token, ids = cited
        terms = [token&.dig("form"), token&.dig("lemma")].compact.uniq
        unless terms.empty?
          result = @concord.token_line(hit, [terms.first], occurrence: occurrence(row, token), width: width)
          result = @concord.token_line(hit, [terms.last], width: width) if !result.located && terms.size > 1
        end
        result ||= Concord::Row.new(urn: hit.urn, language: hit.language, license_class: hit.license_class,
                                    left: "", keyword: "", right: "", located: false)
        Line.new(row: result.with(source: row[:source]), lemma: token&.dig("lemma"), form: token&.dig("form"),
                 ids: ids || [])
      end

      # How many tokens before +token+ carry the same written form: the
      # written occurrence its line is cut around.
      def occurrence(row, token)
        tokens = JSON.parse(row[:json].to_s)["tokens"]
        return 0 unless tokens.is_a?(Array)

        position = tokens.index(token) || 0
        form = token["form"]
        tokens.first(position).count { |other| other.is_a?(Hash) && other["form"] == form }
      rescue JSON::ParserError
        0
      end

      # The passages +ids+ in id order, with what a line needs.
      def passages(ids)
        return [] if ids.empty?

        @catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                           .join(:sources, id: Sequel[:documents][:source_id])
                           .where(Sequel[:passages][:id] => ids, Sequel[:passages][:withdrawn] => false)
                           .order(Sequel[:passages][:id])
                           .select(Sequel[:passages][:urn], Sequel[:passages][:text], Sequel[:passages][:language],
                                   Sequel[:sources][:slug].as(:source),
                                   Sequel.function(:coalesce, Sequel[:documents][:license_override],
                                                   Sequel[:sources][:license_class]).as(:license_class),
                                   Sequel[:passages][:annotations_json].as(:json))
                           .all
      end
    end
  end
end
