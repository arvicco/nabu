# frozen_string_literal: true

require_relative "../normalize"
require_relative "../atf_tokenizer"
require_relative "../char_dispatch"
require_relative "../store/sign_search"
require_relative "sign_glyph"

module Nabu
  module Query
    # Signs SEARCHED, not only looked up: every sign containing given
    # components, every sign meaning a word, every Han character read a
    # given way in Cantonese, Korean, Vietnamese, Middle or Old Chinese —
    # each answer one counted list grouped by script, read from the
    # precompiled sign search index (Store::SignSearch), never from the
    # shelves at question time.
    #
    # One code path for the command line (`nabu char --as component`), the
    # assistants' sign tool and the sign screen of `nabu server`: the
    # lenses below are registered in SignLookup::LENSES, and each group's
    # record (.json_payload) is what all three show.
    class SignSearch
      Store = Nabu::Store::SignSearch

      # The scripts in the order a list shows them, with what their signs
      # are called and the qualifier that opens one sign's card.
      SCRIPTS = {
        "cuneiform" => ["cuneiform signs", "sign-name"],
        "hieroglyph" => ["Egyptian hieroglyphs", "hieroglyph"],
        "han" => ["Han characters", "han"]
      }.freeze

      # The data behind each field, by catalogue shelf or held module.
      FIELD_SOURCES = {
        "ids" => %w[dictionary babelstone-ids], "kradfile" => %w[dictionary kradfile],
        "Unihan" => %w[dictionary unihan], "KANJIDIC2" => %w[dictionary kanjidic2],
        "Baxter–Sagart" => %w[dictionary baxter-sagart-oc], "TLS concept" => %w[dictionary tls-words],
        "Wiktionary" => %w[dictionary wiktionary-sux], "CDLI" => %w[module osl], "osl" => %w[module osl],
        "function" => %w[module unikemet], "description" => %w[module unikemet], "unikemet" => %w[module unikemet],
        "cantonese" => %w[dictionary unihan], "korean" => %w[dictionary unihan],
        "vietnamese" => %w[dictionary unihan], "middle-chinese" => %w[dictionary baxter-sagart-oc],
        "old-chinese" => %w[dictionary baxter-sagart-oc]
      }.freeze

      # How a field is named to the reader.
      FIELD_LABELS = {
        "Unihan" => "Unihan definition", "KANJIDIC2" => "KANJIDIC2 meaning", "Baxter–Sagart" => "Baxter–Sagart gloss",
        "TLS concept" => "TLS concept", "CDLI" => "CDLI gloss", "Wiktionary" => "Wiktionary sense",
        "function" => "function", "description" => "depicts", "ids" => "decomposition",
        "kradfile" => "KRADFILE component", "osl" => "compound", "unikemet" => "names"
      }.freeze
      # const: the gloss fields the builder files, ranked among one sign's
      # glosses (the first is shown) — a display order, not a census
      FIELD_RANK = ["Unihan", "KANJIDIC2", "CDLI", "function", "Wiktionary", "Baxter–Sagart", "TLS concept",
                    "description"].freeze
      FIELD_ORDER = FIELD_RANK.each_with_index.to_h.freeze

      # const: the page a list shows when no limit is asked (the command
      # line) — a display choice; a list says its full count.
      DEFAULT_PAGE = 100
      # One sign found: +rank+ orders the list (lower first), +weight+ (how
      # many held passages carry the glyph) orders equals.
      # +code+ is a hieroglyph's Gardiner code (N35), filled for the page
      # shown: most machines draw no glyph of the extended block, so the
      # code names the sign beside it.
      Hit = Data.define(:sign, :glyph, :field, :text, :depth, :rank, :weight, :code) do
        def initialize(sign:, glyph:, field:, text:, depth:, rank:, weight:, code: nil)
          super
        end
      end
      Script = Data.define(:script, :label, :as, :count, :hits)
      Result = Data.define(:search, :input, :language, :terms, :scripts, :total, :offset, :limit, :note,
                           :order, :sources)

      # A sign name, value, glyph or hieroglyph code the reader types is
      # resolved through the index's own name rows (kind "name"), so no sign
      # list is loaded at question time.
      def initialize(catalog:)
        @catalog = catalog
      end

      def built? = !@catalog.nil? && Store.built?(@catalog)

      # -- component ----------------------------------------------------------

      # Every sign containing ALL the components in +input+ ("氵青",
      # "氵 青", "AN", "ŠEŠ KI", "𒀭", "N35"), per script.
      def components(input, offset: 0, limit: nil)
        terms = component_terms(input)
        first_keys = {}
        by_script = SCRIPTS.keys.to_h do |script|
          keys = terms.map { |term| term[script] }
          next [script, []] if keys.empty? || keys.any?(&:nil?)

          first_keys[script] = keys.first
          next [script, single_component(script, keys.first)] if keys.one?

          [script, intersect(keys.map { |key| component_rows(script, key) })]
        end
        # Only the page shown is read whole (glyph, decomposition): a
        # component held by tens of thousands of characters stays cheap.
        hydrate = lambda do |script, hits|
          rows = index.where(kind: "component", script: script, key: first_keys.fetch(script), sign: hits.map(&:sign))
                      .select_map(%i[sign glyph text]).to_h { |sign, glyph, text| [sign, [glyph, text]] }
          hits.map { |hit| hit.with(glyph: rows.dig(hit.sign, 0), text: rows.dig(hit.sign, 1)) }
        end
        build(search: "component", input: input, terms: terms.map { |term| term[:label] },
              hits: by_script, offset: offset, limit: limit, hydrate: hydrate)
      end

      # -- sense -----------------------------------------------------------------

      # Every sign one of whose glosses carries all the words of +input+.
      def senses(input, offset: 0, limit: nil)
        words = Store.words(input)
        by_script = SCRIPTS.keys.to_h { |script| [script, []] }
        unless words.empty?
          rarest = words.min_by { |word| index.where(kind: "sense", key: word).count }
          index.where(kind: "sense", key: rarest).select_map(%i[script sign glyph field text depth weight])
               .each do |script, sign, glyph, field, text, depth, weight|
            next unless (words - Store.words(text)).empty?

            by_script[script] << Hit.new(sign, glyph, field, text, depth, sense_rank(words, text, depth), weight)
          end
        end
        build(search: "sense", input: input, terms: words, hits: by_script.transform_values { |hits| best(hits) },
              offset: offset, limit: limit)
      end

      # -- reading -----------------------------------------------------------------

      # Every Han character read +input+ in +language+ (a key of
      # Store::SignSearch::READING_LANGUAGES). A tone the reader typed — a
      # Cantonese tone digit, Vietnamese tone marks, Baxter's X/H — keeps
      # only the readings spelled so.
      def readings(language, input, offset: 0, limit: nil)
        input = Nabu::Normalize.nfc(input.to_s.strip)
        key = Store.reading_key(language, input)
        rows = if key.empty?
                 []
               else
                 index.where(kind: "reading", key: key, field: language)
                      .select_map(%i[sign glyph text weight])
               end
        exact = exact_reading(language, input, key)
        rows = rows.select { |_sign, _glyph, text, _weight| exact.call(text) } if exact
        hits = rows.map { |sign, glyph, text, weight| Hit.new(sign, glyph, language, text, 1, 0, weight) }
        build(search: "reading", input: input, language: language, terms: [input],
              hits: { "han" => best(hits) }, offset: offset, limit: limit)
      end

      # -- the machine record ----------------------------------------------------

      def self.json_payload(result)
        {
          "kind" => "sign-search", "search" => result.search, "input" => result.input,
          "language" => result.language, "terms" => result.terms, "total" => result.total,
          "offset" => result.offset, "limit" => result.limit, "order" => result.order,
          "scripts" => result.scripts.map do |script|
            { "script" => script.script, "label" => script.label, "as" => script.as, "count" => script.count,
              "hits" => script.hits.map do |hit|
                glyph = shown_glyph(hit.glyph)
                row = { "sign" => hit.sign, "glyph" => glyph, "codepoint" => codepoints(glyph),
                        "field" => FIELD_LABELS.fetch(hit.field, hit.field),
                        "text" => hit.text, "depth" => hit.depth }
                row["code"] = hit.code if hit.code
                partial_glyph?(hit.glyph) ? row.merge("glyph_partial" => true) : row
              end }
          end,
          "sources" => result.sources, "note" => result.note
        }
      end

      # The sign list writes a part of a compound's glyph that Unicode does
      # not encode as a Latin letter (|AN.GU×KAK| is "𒀭X"); the letter is no
      # character of the sign.
      # The glyph with the placeholder letters taken out (nil when nothing
      # encoded is left) — defined once in SignGlyph.
      def self.shown_glyph(glyph) = SignGlyph.shown(glyph)

      # Whether part of the glyph has no character (the record's
      # glyph_partial).
      def self.partial_glyph?(glyph) = SignGlyph.partial?(glyph)

      # "U+6E05", or the code points of a compound's glyphs; nil without a glyph.
      def self.codepoints(glyph)
        glyph && glyph.each_char.map { |char| format("U+%04X", char.ord) }.join(" ")
      end

      private

      def index = @catalog[Store::TABLE]

      # -- component terms ---------------------------------------------------------

      # Each term the input names, keyed by the script it is a component
      # in ({"han" => "氵", label: "氵"}); a term no script files has no
      # script keys and so empties the answer.
      def component_terms(input)
        text = Nabu::Normalize.nfc(input.to_s.strip)
        text.split(/[\s,+]+/).reject(&:empty?).flat_map do |token|
          case Nabu::CharDispatch.lane(token)
          when :cuneiform then cuneiform_glyph_terms(token)
          when :hieroglyphic then token.each_char.map { |char| { "hieroglyph" => char, label: char } }
          else
            if token.match?(/\A[^\p{ASCII}]+\z/) && token.match?(/\p{Han}|[\u{2E80}-\u{2FDF}\u{31C0}-\u{31EF}]/)
              token.each_char.map { |char| han_term(char) }
            else
              [name_term(token)]
            end
          end
        end
      end

      # A Kangxi or radical-supplement form answers as its unified
      # character (⽔ → 水), the form the decomposition data spells.
      def han_term(char)
        key = char.ord.between?(0x2F00, 0x2FDF) ? char.unicode_normalize(:nfkc) : char
        { "han" => key, label: char }
      end

      # A cuneiform glyph names its sign (a compound's glyphs together, or
      # each glyph alone).
      def cuneiform_glyph_terms(token)
        whole = named("cuneiform", token, field: "glyph")
        return [{ "cuneiform" => whole, label: "#{token} #{whole}" }] if whole

        token.each_char.map do |char|
          name = named("cuneiform", char, field: "glyph")
          { "cuneiform" => name, label: name ? "#{char} #{name}" : char }
        end
      end

      # A typed name: a cuneiform sign (its name, an @aka or a value of one
      # sign — the C-ATF ASCII fold applies: szesz is ŠEŠ) and a hieroglyph
      # code.
      def name_term(token)
        term = { label: token }
        if (name = cuneiform_name(token))
          term["cuneiform"] = name
          term[:label] = name
        end
        if (glyph = named("hieroglyph", token, field: "code"))
          term["hieroglyph"] = glyph
        end
        term
      end

      def cuneiform_name(token)
        folded = Nabu::AtfTokenizer.new(dialect: :catf).fold_name(token)
        [folded, folded.upcase].uniq.each do |name|
          return name unless index.where(kind: "component", script: "cuneiform", key: name).empty?
        end
        signs = index.where(kind: "name", script: "cuneiform", key: [folded, folded.downcase, folded.upcase])
                     .exclude(field: "glyph").select_map(:sign).uniq
        signs.one? ? signs.first : nil
      end

      # The one sign a name row files under +key+, or nil (none, or several).
      def named(script, key, field:)
        signs = index.where(kind: "name", script: script, key: key, field: field).select_map(:sign).uniq
        signs.one? ? signs.first : nil
      end

      # One component asked: counted and paged by the index itself (the
      # direct holders first, then the most attested), so a component held
      # by tens of thousands of characters answers as fast as a rare one.
      # A callable (offset, limit) → [count, page].
      def single_component(script, key)
        dataset = index.where(kind: "component", script: script, key: key)
        lambda do |offset, limit|
          page = dataset.order(:depth, Sequel.desc(:weight), :sign).limit(limit, offset)
                        .select_map(%i[sign glyph field text depth weight])
          [dataset.count, page.map do |sign, glyph, field, text, depth, weight|
            Hit.new(sign, glyph, field, text, depth, depth, weight)
          end]
        end
      end

      # {sign => [depth, field, weight]}, the shallowest row of each sign.
      def component_rows(script, key)
        index.where(kind: "component", script: script, key: key).select_map(%i[sign depth field weight])
             .each_with_object({}) do |(sign, depth, field, weight), found|
          found[sign] = [depth, field, weight] if !found.key?(sign) || depth < found[sign][0]
        end
      end

      # The signs every term's rows hold; a sign's depth is its deepest term.
      def intersect(maps)
        common = maps.map(&:keys).reduce(:&) || []
        common.map do |sign|
          depth = maps.map { |map| map[sign][0] }.max
          _depth, field, weight = maps.first[sign]
          Hit.new(sign, nil, field, nil, depth, depth, weight)
        end
      end

      # One hit per sign: its best-ranked row.
      def best(hits)
        hits.group_by(&:sign).map do |_sign, rows|
          rows.min_by { |hit| [hit.rank, FIELD_ORDER.fetch(hit.field, FIELD_RANK.size)] }
        end
      end

      # 0: a gloss segment says exactly the words asked ("water" in "water,
      # liquid"); 1: the words stand inside a longer gloss; 2: only what the
      # sign depicts carries them.
      def sense_rank(words, text, depth)
        return 2 if depth.positive?

        segments = text.to_s.split(/[;,]|\s—\s|:\s/).map { |segment| Store.words(segment) }
        segments.include?(words) ? 0 : 1
      end

      # A spelled tone narrows the folded match, or nil.
      def exact_reading(language, input, key)
        case language
        when "cantonese"
          ->(text) { text.downcase == input.downcase } if input.match?(/[1-6]\z/)
        when "middle-chinese"
          ->(text) { text == input } if input.match?(/[XH]\z/)
        when "vietnamese"
          if input.downcase != key
            lambda { |text|
              Nabu::Normalize.nfc(text.downcase) == Nabu::Normalize.nfc(input.downcase)
            }
          end
        end
      end

      # -- the list ----------------------------------------------------------------

      def build(search:, input:, terms:, hits:, offset:, limit:, language: nil, hydrate: nil)
        offset = offset.to_i
        limit ||= DEFAULT_PAGE
        order = nil
        scripts = SCRIPTS.filter_map do |script, (label, as)|
          rows = hits.fetch(script, [])
          if rows.respond_to?(:call)
            count, page = rows.call(offset, limit)
          else
            rows = ordered(rows)
            count = rows.size
            page = rows.drop(offset).first(limit)
            page = hydrate.call(script, page) if hydrate && page.any?
          end
          next if count.zero?

          page = with_codes(page) if script == "hieroglyph"
          order ||= "attestation" if script == "han" && page.any? { |hit| hit.weight.positive? }
          Script.new(script: script, label: label, as: as, count: count, hits: page)
        end
        total = scripts.sum(&:count)
        Result.new(search: search, input: Nabu::Normalize.nfc(input.to_s.strip), language: language, terms: terms,
                   scripts: scripts, total: total, offset: offset, limit: limit,
                   note: total.zero? ? miss_note(search, input, language) : nil,
                   order: order, sources: sources_of(scripts))
      end

      # Each hieroglyph of the page with its Gardiner code, read from the
      # index's own name rows (the first code in code order when a sign
      # carries two).
      def with_codes(page)
        glyphs = page.map { |hit| hit.glyph || hit.sign }.uniq
        codes = index.where(kind: "name", script: "hieroglyph", field: "code", sign: glyphs)
                     .select_map(%i[sign key]).group_by(&:first)
                     .transform_values { |rows| rows.map(&:last).min }
        page.map { |hit| hit.with(code: codes[hit.glyph || hit.sign]) }
      end

      # Ranked first; among equals the signs the library's texts carry most
      # (the weight the index was built with), then by sign.
      def ordered(rows)
        rows.sort_by { |hit| [hit.rank, FIELD_ORDER.fetch(hit.field, FIELD_RANK.size), -hit.weight, hit.sign] }
      end

      def sources_of(scripts)
        scripts.flat_map { |script| script.hits.map(&:field) }.uniq
               .filter_map { |field| FIELD_SOURCES[field] }.uniq
               .map { |kind, slug| { "kind" => kind, "slug" => slug } }
      end

      def miss_note(search, input, language)
        case search
        when "component" then "No held sign contains #{input}."
        when "sense" then "No held sign has a gloss meaning #{input}."
        else "No Han character is read #{input} in #{Store::READING_LANGUAGES.fetch(language, language)}."
        end
      end
    end
  end
end
