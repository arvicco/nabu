# frozen_string_literal: true

require_relative "../normalize"
require_relative "../languages"
require_relative "../alignment_registry"
require_relative "language_aliases"
require_relative "lemma_key_scope"
require_relative "hiero_card"

module Nabu
  module Query
    # The one box's decision: whatever a reader typed → the screen that
    # answers it, what the input was taken for, and the other readings it
    # also has. Served beside the reference normalizer's reading (Clarify),
    # whose answer it reuses for addresses and citations; the pages follow
    # it, the command line prints it, the assistants read it.
    #
    # Deterministic and ordered: the first rule that holds decides the
    # screen; every other reading that would answer is offered in +also+,
    # never chosen silently. When no reading can be chosen (an address the
    # library does not hold, a citation several editions hold) +screen+ is
    # nil and the readings are all in +also+.
    #
    #   1. an address (urn:…) the library holds → Read;
    #   2. a code point (U+1202D) → Signs;
    #   3. one character that is not a plain Latin letter or digit → Signs;
    #   4. a reconstruction (*bʰer-) → Descent;
    #   5. a sign code: a hieroglyph code (G5), a compound (|ŠEŠ.AB|) or a
    #      name in capitals the sign list holds (AN, DINGIR, MZL10) → Signs;
    #   6. a source's short name (perseus-greek) → the source card;
    #   7. a language name (Gothic, Old English) → the language card; a
    #      language code (got, grc:koi) → the language card, unless a
    #      dictionary holds the very word as typed: then the word wins and
    #      the language is offered;
    #   8. a citation (a title or book and a number: Iliad 1.1, MATT 19:28)
    #      that one held document holds → Read; that an aligned work's
    #      witnesses hold → Witnesses; that several documents hold → no
    #      choice, each offered;
    #   9. the exact title of one held document → Read;
    #  10. a place the gazetteer knows, typed with a capital and not
    #      spelled so as an ordinary word in any dictionary → the place
    #      card (otherwise the place is offered);
    #  11. one word a dictionary holds → Dictionary;
    #  12. anything else (a word no dictionary holds, a phrase) → Search,
    #      with the titles the reference reader finds by a near spelling
    #      (Ilaid → Iliad) offered.
    #
    # Beside the chosen screen, a word is offered as a search, as a
    # dictionary headword, as a lemma of the lemmatized texts and with its
    # descent — each only when that lookup would answer; cuneiform
    # transliteration ({d}en-lil₂, szu-nu-tag4) is offered sign by sign.
    #
    # Every probe is one bounded, indexed read: the catalogue's unique
    # source slugs, the clarify lane's name B-tree (exact folded name), the
    # lemma rollup's lemma index, the reflex index under the headword's own
    # languages, the alignment index under each work; the registry and the
    # sign list are in memory. Nothing scans.
    class Route
      # One reading: the screen, the arguments its address takes (the
      # page's own parameter names) and the words a reader sees.
      Choice = Data.define(:screen, :args, :label)

      # The decision: +screen+/+args+ (nil when nothing can be chosen),
      # +took_as+ (one line, what the input was taken for), +rule+ (which
      # rule decided — a stable word), +also+ (the other readings, in
      # order).
      Decision = Data.define(:input, :screen, :args, :took_as, :rule, :also)

      # Never served unless include_restricted (Clarify's stance).
      # const: the license model's private classes (Model::Validation)
      EXCLUDED = %w[research_private restricted].freeze

      # const: probe bounds, not corpus claims
      NAME_POOL = 200
      OFFERED_TITLES = 6
      OFFERED_TOTAL = 10
      NEAR_TITLES = 3

      CODE_POINT = /\A[Uu]\+(?<hex>[0-9A-Fa-f]{4,6})\z/
      COMPOUND = /\A\|[^|]+\|\z/
      # A sign name as the sign list spells it: capitals, digits and the
      # list's operators, at least one capital.
      SIGN_NAME = /\A(?=.*\p{Lu})[\p{Lu}\p{N}×.&%@~+-]+\z/
      LANGUAGE_CODE = %r{\A[a-z]{2,3}(?:[-:/][a-z0-9]{2,8})*\z}
      # ATF transliteration: a determinative in braces before or after a
      # sign; syllables joined by a hyphen, one carrying a sign index.
      ATF_DETERMINATIVE = /\{[\p{L}\p{N}₀-₉ₓ]+\}[\p{L}\p{N}]|[\p{L}\p{N}]\{[\p{L}\p{N}₀-₉ₓ]+\}/
      ATF_INDEXED = /\p{Ll}(?:[0-9]+|[₀-₉ₓ]+)-\p{Ll}|\p{Ll}-\p{Ll}+(?:[0-9]+|[₀-₉ₓ]+)(?!\p{L})/
      # A trailing token carrying a digit reads as a citation (Clarify's
      # own split).
      CITATION = /\A(?<title>.+?)\s+(?<citation>[\p{L}\p{N}.:-]*\p{N}[\p{L}\p{N}.:-]*)\z/

      # +lects+: the lect registry (nil = no names, codes by the
      # catalogue only). +sign_list+: a sign list or a callable giving
      # one (loaded only for an input in capitals). +alignments+: the
      # alignment registry (nil = no aligned works).
      def initialize(catalog:, fulltext:, lects: nil, sign_list: nil, alignments: nil)
        @catalog = catalog
        @fulltext = fulltext
        @lects = lects
        @sign_list = sign_list
        @alignments = alignments
      end

      # name (downcased) → [code, name] over the registry's anchors and
      # their stages, built once per registry.
      def self.language_names(lects)
        @language_names ||= {}.compare_by_identity
        @language_names[lects] ||= lects.anchor_codes.each_with_object({}) do |code, map|
          ([lects.lect(code)] + lects.stages_of(code)).compact.each do |record|
            map[record.name.downcase] ||= [record.id, record.name]
          end
        end
      end

      # +clarify+: Clarify's result for the same input (its address and
      # citation reading). Raises ArgumentError on an empty input.
      def run(input, clarify:, include_restricted: false)
        text = Nabu::Normalize.nfc(input.to_s.strip)
        raise ArgumentError, "give something to look up" if text.empty?

        @include_restricted = include_restricted
        @text = text
        @clarify = clarify
        decide
      end

      private

      # -- the rules, in order --------------------------------------------------

      def decide
        return address if @text.start_with?("urn:")
        return code_point if @text.match?(CODE_POINT)
        return one_sign if one_character?
        return reconstruction if @text.start_with?("*") && @text.length > 1

        sign_code || source || language || citation || title || place || word
      end

      def address
        ref = @clarify&.ref
        if ref && @clarify.resolved_urn
          what = { "passage" => "a passage address", "document" => "a document address",
                   "range" => "a range of passages", "citation_prefix" => "a part of a document" }
                 .fetch(ref.kind, "an address")
          title = ref.title ? " in #{ref.title}" : ""
          return decision("read", { "urn" => ref.urn }, "#{what}#{title}", "address")
        end

        offered = Array(@clarify&.completions).first(OFFERED_TITLES).map do |c|
          Choice.new(screen: "read", args: { "urn" => c.key }, label: c.title)
        end
        took = offered.empty? ? "an address the library does not hold" : "the start of addresses the library holds"
        decision(nil, {}, took, "address", offered)
      end

      def code_point
        char = [@text.match(CODE_POINT)[:hex].to_i(16)].pack("U")
        decision("sign", { "q" => @text }, "a code point (#{char})", "code_point")
      rescue RangeError
        decision("sign", { "q" => @text }, "a code point", "code_point")
      end

      def one_character?
        @text.grapheme_clusters.size == 1 && !@text.match?(/\A[A-Za-z0-9]\z/)
      end

      def one_sign
        decision("sign", { "q" => @text }, "one character", "character")
      end

      def reconstruction
        decision("descent", { "w" => @text }, "a reconstructed form", "reconstruction")
      end

      def sign_code
        return nil if @text.include?(" ")

        kind = if @text.match?(COMPOUND) then "a compound sign"
               elsif @text.match?(HieroCard::CODE) then "a hieroglyph code"
               elsif @text.match?(SIGN_NAME) && sign_named?(@text) then "a sign name"
               end
        return nil unless kind

        decision("sign", { "q" => @text }, kind, "sign", word_offers(primary: "sign"))
      end

      def source
        row = @catalog[:sources].where(slug: @text).select(:slug, :name).first or return nil

        name = row[:name] && row[:name] != row[:slug] ? ": #{row[:name]}" : ""
        decision("source", { "slug" => row[:slug] }, "a source of the library#{name}", "source",
                 word_offers(primary: "source"))
      end

      def language
        named = language_named(@text)
        if named
          return decision("language", { "code" => named[0] }, "a language: #{named[1]}", "language_name",
                          word_offers(primary: "language"))
        end
        return nil unless @text.match?(LANGUAGE_CODE)

        name = language_code_name(@text) or return nil
        # A word a dictionary holds as typed wins; the language is offered.
        return nil if headword_as_typed?

        decision("language", { "code" => @text }, "a language code: #{name}", "language_code",
                 word_offers(primary: "language"))
      end

      def citation
        return nil unless @text.match?(CITATION)

        held = Array(@clarify&.completions).select { |c| c.ref_urn && c.match == "exact" }
        if @clarify&.resolved_urn
          ref = @clarify.ref
          return decision("read", { "urn" => @clarify.resolved_urn },
                          "a citation#{" in #{ref.title}" if ref&.title}", "citation",
                          aligned_works.map { |work| witness_choice(work) })
        end

        aligned = aligned_works
        if aligned.size == 1
          work = aligned.first
          return decision("align", { "ref" => @text, "work" => work.id },
                          "a reference in #{work.title || work.id}, held in several witnesses", "aligned",
                          held.map { |c| edition_choice(c) })
        end
        readings = held.map { |c| edition_choice(c) } + aligned.map { |work| witness_choice(work) }
        return nil if readings.empty?

        decision(nil, {}, "a citation several texts hold", "citation", readings)
      end

      def edition_choice(candidate)
        Choice.new(screen: "read", args: { "urn" => candidate.ref_urn },
                   label: [candidate.title, candidate.language, candidate.source].compact.join(" · "))
      end

      def witness_choice(work)
        Choice.new(screen: "align", args: { "ref" => @text, "work" => work.id },
                   label: "every witness of #{work.title || work.id}")
      end

      def title
        titles = names_of("document")
        return nil unless titles.size == 1

        doc = titles.first
        decision("read", { "urn" => doc[:key] }, "the title of a held text", "title",
                 word_offers(primary: "read"))
      end

      def place
        places = names_of("place")
        return nil if places.empty?
        return nil unless @text.match?(/\A\p{Lu}/) && !headword_spelled_exactly?

        decision("place", { "q" => @text }, "a place the gazetteer knows", "place", word_offers(primary: "place"))
      end

      def word
        single = !@text.match?(/\s/)
        if single && headwords.any?
          return decision("define", { "w" => @text }, "a word the dictionaries hold", "headword",
                          word_offers(primary: "define"))
        end

        took = single ? "a word" : "words to search for"
        decision("search", { "q" => @text }, took, single ? "word" : "phrase",
                 word_offers(primary: "search") + near_titles)
      end

      # A title the reference reader finds by a near spelling (Ilaid →
      # Iliad) or as the start of a title, offered beside the search —
      # never opened in its place.
      def near_titles
        Array(@clarify&.completions).select { |c| c.type == "document" && %w[prefix fuzzy].include?(c.match) }
                                    .first(NEAR_TITLES).map do |c|
          Choice.new(screen: "read", args: { "urn" => c.key },
                     label: "#{[c.title, c.language, c.source].compact.join(' · ')} (a near title)")
        end
      end

      # -- the other readings ---------------------------------------------------

      # A word's other readings, each only when its lookup would answer:
      # search, dictionary, lemma, descent, the place, the titles, the
      # language a code names, a sign.
      def word_offers(primary:)
        offers = []
        offers << Choice.new(screen: "search", args: { "q" => @text }, label: "as a search") unless primary == "search"
        if primary != "define" && headwords.any?
          offers << Choice.new(screen: "define", args: { "w" => @text }, label: "as a dictionary headword")
        end
        offers << Choice.new(screen: "lemma", args: { "w" => @text }, label: "as a lemma") if lemma?
        offers << Choice.new(screen: "descent", args: { "w" => @text }, label: "its descent") if descent?
        if primary != "place" && names_of("place").any?
          offers << Choice.new(screen: "place", args: { "q" => @text }, label: "the place")
        end
        offers.concat(language_offer) unless primary == "language"
        offers.concat(title_offers) unless primary == "read"
        if primary != "sign" && @text.match?(/\A[A-Za-z0-9]\z/)
          offers << Choice.new(screen: "sign", args: { "q" => @text }, label: "the character")
        end
        offers << Choice.new(screen: "signs", args: { "q" => @text }, label: "sign by sign") if transliteration?
        offers.first(OFFERED_TOTAL)
      end

      # Cuneiform transliteration as ATF spells it: a determinative in
      # braces ({d}en-lil₂), or syllables joined by hyphens with a sign
      # index on one of them (szu-nu-tag4, lil₂-la) — read sign by sign
      # where a sign list is held.
      def transliteration?
        return false unless @text.match?(ATF_DETERMINATIVE) || @text.match?(ATF_INDEXED)

        list = @sign_list.respond_to?(:call) ? @sign_list.call : @sign_list
        !list.nil?
      end

      def language_offer
        named = language_named(@text)
        if named
          return [Choice.new(screen: "language", args: { "code" => named[0] },
                             label: "the language #{named[1]}")]
        end
        return [] unless @text.match?(LANGUAGE_CODE)

        name = language_code_name(@text) or return []
        [Choice.new(screen: "language", args: { "code" => @text }, label: "the language #{name}")]
      end

      def title_offers
        names_of("document").first(OFFERED_TITLES).map do |doc|
          Choice.new(screen: "read", args: { "urn" => doc[:key] },
                     label: [doc[:name], doc[:language], doc[:source]].compact.join(" · "))
        end
      end

      # -- the probes -----------------------------------------------------------

      # The clarify lane's entries whose name (or alias) folds to the
      # input's fold exactly — one range probe on the names' B-tree, the
      # entries read by id; licence-gated as Clarify gates them.
      def exact_names
        @exact_names ||= begin
          primary = exact_ids
          primary.empty? ? [] : exact_entries(primary)
        end
      end

      # entry id → whether the matched name is the entry's own (not an alias).
      def exact_ids
        folded = Nabu::Store::Indexer.clarify_fold(@text)
        lane = Nabu::Store::Indexer::CLARIFY_NAMES_TABLE
        return {} if folded.empty? || @fulltext.nil? || !@fulltext.table_exists?(lane)

        @fulltext[lane].where(folded: folded).limit(NAME_POOL).select_map(%i[entry_id is_primary])
                       .each_with_object({}) { |(id, flag), map| map[id] ||= [true, 1].include?(flag) }
      end

      def exact_entries(primary)
        rows = @fulltext[Nabu::Store::Indexer::CLARIFY_TABLE].where(id: primary.keys)
        unless @include_restricted
          rows = rows.where(Sequel.|({ license_class: nil },
                                     Sequel.~(license_class: EXCLUDED)))
        end
        rows.order(:id).all.map { |row| row.merge(primary: primary.fetch(row[:id])) }
      end

      def names_of(type)
        exact_names.select { |row| row[:type] == type }
      end

      # Dictionary headwords whose own spelling folds to the input (an
      # alias — a raw key — is not the word).
      def headwords
        names_of("lemma").select { |row| row[:primary] }
      end

      # A headword spelled as typed, marks included, case aside.
      def headword_as_typed?
        wanted = @text.downcase
        headwords.any? { |row| Nabu::Normalize.nfc(row[:name].to_s).downcase == wanted }
      end

      # A headword spelled exactly as typed, capital included: the input is
      # an ordinary word of some language, not only a name.
      def headword_spelled_exactly?
        headwords.any? { |row| Nabu::Normalize.nfc(row[:name].to_s) == @text }
      end

      # The lemmatized texts file a lemma under the input's keys — one
      # probe of the lemma rollup's lemma index.
      def lemma?
        return @lemma if defined?(@lemma)

        table = :lemma_rollup
        @lemma = !@text.match?(/\s/) && @catalog.table_exists?(table) &&
                 !@catalog[table].where(LemmaKeyScope.condition(@text)).limit(1).empty?
      end

      # A dictionary states a reflex spelled as the input in one of the
      # languages its headwords are filed under — the reflex index (language,
      # folded word), read under those languages only.
      def descent?
        return @descent if defined?(@descent)

        languages = headwords.filter_map { |row| row[:language] }.uniq
                             .flat_map { |code| LanguageAliases.variants(code) }.uniq
        @descent = if languages.empty? || !@catalog.table_exists?(:dictionary_reflexes) then false
                   else
                     !@catalog[:dictionary_reflexes].where(language: languages,
                                                           word_folded: Nabu::Normalize.query_forms(@text))
                                                    .limit(1).empty?
                   end
      end

      # The aligned works whose witnesses hold the citation — one probe of
      # the alignment index per registered work.
      def aligned_works
        @aligned_works ||= begin
          table = :alignment_refs
          ref = AlignmentRegistry.normalize_ref(@text)
          if @alignments.nil? || ref.nil? || @fulltext.nil? || !@fulltext.table_exists?(table)
            []
          else
            @alignments.works.select { |work| @fulltext[table].where(work: work.id, ref: ref).limit(1).any? }
          end
        end
      end

      def sign_named?(text)
        list = @sign_list.respond_to?(:call) ? @sign_list.call : @sign_list
        return false if list.nil?

        !list.sign(text).nil? || list.signs_for_list_number(text).any?
      end

      # [code, name] for a language NAME the registry holds (case aside).
      def language_named(text)
        return nil if @lects.nil?

        self.class.language_names(@lects)[text.downcase]
      end

      # The name of a language CODE, as `nabu info` decides it: the
      # registry's lect, else the catalogue's census of names.
      def language_code_name(code)
        @lects&.lect(code)&.name || Nabu::Languages.new(catalog: @catalog).name(code)
      end

      def decision(screen, args, took_as, rule, also = [])
        also = also.uniq { |c| [c.screen, c.args] }.reject { |c| c.screen == screen && c.args == args }
        Decision.new(input: @text, screen: screen, args: args, took_as: took_as, rule: rule, also: distinct(also))
      end

      # Two readings a reader could not tell apart (two English Iliads)
      # carry the part of their addresses that differs (perseus-eng3:1.1,
      # perseus-eng4:1.1).
      def distinct(choices)
        tails = {}
        choices.group_by(&:label).each_value do |group|
          urns = group.filter_map { |c| c.args["urn"] }
          next if group.size < 2 || urns.size < group.size

          head = common_head(urns)
          urns.each { |urn| tails[urn] = urn.delete_prefix(head) }
        end
        choices.map { |c| tails[c.args["urn"]] ? c.with(label: "#{c.label} · #{tails[c.args['urn']]}") : c }
      end

      # The longest common start of +urns+, cut back to a separator.
      def common_head(urns)
        first = urns.min
        last = urns.max
        same = (0...first.size).find { |i| first[i] != last[i] } || first.size
        head = first[0, same]
        head[0, (head.rindex(/[:.]/) || -1) + 1]
      end
    end
  end
end
