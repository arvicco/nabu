# frozen_string_literal: true

require_relative "../lemma_keys"
require_relative "../lects"
require_relative "../normalize"
require_relative "../store/reflex_descent"
require_relative "../store/reflex_roots_indexer"
require_relative "reflex_views"
require_relative "etymon_ascent"
require_relative "gloss_mend"
require_relative "language_aliases"
require_relative "mimation"

module Nabu
  module Query
    # The comparativist's walk (P14-1, architecture §12; multi-hop P17-3):
    # `nabu etym богъ` takes an ATTESTED lemma, finds every reconstruction
    # entry naming it as a descendant reflex (folded match on the
    # crosswalk's word_folded OR roman_folded — the script bridge that lets
    # got guþ reach *gudą through 𐌲𐌿𐌸), and returns each proto entry with
    # its full cognate list (corpus attestation counts resolved at query
    # time via ReflexViews) plus the ASCENT CHAIN: entries of OTHER shelves
    # whose descendants name this entry, recursively — the same
    # shelf-visited walk as Store::ReflexRootsIndexer (each dictionary
    # language enterable once per walk, so the recursion provably
    # terminates and degenerates to the old one-hop report when no
    # intermediate shelf exists). With Proto-Balto-Slavic on the shelf the
    # chain runs богъ → *bogъ → *bogù → *bʰag- end to end; each ancestor
    # carries `edge_borrowed`, the loan flag of the reflex edge that names
    # it (renderers label "(loan)" per edge — P17-3's borrowed flag).
    #
    # A leading asterisk skips the attested side: `etym *bogъ` looks the
    # reconstruction headword up directly (same strip-the-asterisk
    # convention as `define *bogъ`; upstream stores headwords bare).
    #
    # Since P16-5 the attested wiktionary-cu entries carry reflexes too
    # (the descendants backfill), so the reflex walk can land on an OCS
    # entry: orv/sl lemmas reach their OCS ancestor, whose own ancestors
    # ride the same walk. Attested entries render WITHOUT the display
    # asterisk — only the -pro shelves earn it.
    #
    # Degradation is graceful everywhere: a catalog predating migration 007
    # (or with no shelves) returns []; without a fulltext handle the walk
    # works and every attestation count is an honest nil; reflex rows
    # predating migration 010 carry borrowed nil ("not yet reparsed").
    class Etym
      # How the walk entered this entry: the reflex that matched the query
      # (nil for direct asterisk lookups). +borrowed+ is that edge's loan
      # flag (true/false, nil when the row predates the flag reparse).
      # +lect_id+/+lect_name+ (P57-4, display-only): the resolved nabu-lects
      # id and its composed registry name for +language+, or nil/nil when
      # Lects is absent OR the resolved id has no registry entry (an honest
      # miss — e.g. a reflex language never minted as a lects.yml anchor).
      # The raw stored +language+ is never touched.
      # +uncertain+ (P76 U-6) mirrors +borrowed+: the kaikki doubt tag on
      # the matched edge, nil pre-migration-029 or pre-reparse.
      MatchedVia = Data.define(:language, :word, :roman, :borrowed, :uncertain, :lect_id, :lect_name) do
        def initialize(lect_id: nil, lect_name: nil, uncertain: nil, **rest)
          super(**rest, lect_id: lect_id, lect_name: lect_name, uncertain: uncertain)
        end
      end

      # One entry on the walk. +headword+ carries the display asterisk
      # (P57-4: earned via Nabu::Lects#reconstructed? when present, the old
      # "-pro shelf" string test as fallback — #reconstructed_language?);
      # +cognates+ are ReflexViews::View values in stored order; +ancestors+
      # are Results one shelf-visited hop up, recursively (empty when no
      # unvisited shelf names this entry). +edge_borrowed+ is the loan flag
      # of the reflex edge CONNECTING this entry to the descendant it was
      # reached from — nil on top-level results (no connecting edge; the
      # direct edge's flag lives on matched_reflex). +lect_id+/+lect_name+
      # (P57-4, display-only) mirror MatchedVia's, resolved for +language+
      # WITH its +source_slug+ (the dictionary's own source — the per-source
      # override seam). +etymons+ (EtymonAscent::Step values) is the entry's
      # OWN stated etymology climbed up the shelf — the typed UP edges the
      # descent walk deliberately skips; [] when the entry states none.
      Result = Data.define(:urn, :dictionary_slug, :dictionary_title, :language,
                           :headword, :gloss, :license, :license_class, :source_slug,
                           :matched_reflex, :edge_borrowed, :cognates, :ancestors,
                           :lect_id, :lect_name, :etymons) do
        def initialize(lect_id: nil, lect_name: nil, etymons: [], **rest)
          super(**rest, lect_id: lect_id, lect_name: lect_name, etymons: etymons)
        end
      end

      DEFAULT_LIMIT = 5
      # The Akkadian code a reflex row is filed under, asked the other
      # spelling of a citation form (Query::Mimation).
      # const: the one code the crosswalk stores Akkadian under, not a census
      AKKADIAN = %w[akk].freeze

      # +lects+ (P57-4) is the recon-predicate/display-mapping seam: :auto
      # feature-detects Nabu::Lects.load_default LAZILY on first use (the
      # define.rb/search.rb :auto contract — absent canonical/nabu-lects,
      # byte-identical behavior), a loaded Nabu::Lects (tests, or a caller
      # that already resolved one), or nil (the bare fallback, forced).
      def initialize(catalog:, fulltext: nil, lects: :auto)
        @catalog = catalog
        @views = ReflexViews.new(catalog: catalog, fulltext: fulltext)
        @etymons = EtymonAscent.new(catalog: catalog)
        @lects = lects
      end

      def run(lemma, lang: nil, limit: DEFAULT_LIMIT)
        return [] unless shelf?

        term = lemma.to_s.strip
        direct = term.delete_prefix("*")
        return [] if direct.strip.empty?

        return headword_results(direct, limit: limit) if term.start_with?("*")

        reflex = proto_rows_by_reflex(term, lang: lang, limit: limit)
                 .map { |row, matched| build_result(row, matched: matched) }
        return reflex unless reflex.empty?

        # Bare-form fallback (P14-10): the reflex path missed, so the user most
        # likely typed the RECONSTRUCTION form itself (bʰewgʰ, or ASCII bhewgh)
        # rather than an attested descendant. Try the -pro shelves' own
        # headwords — asterisk optional (zsh globs a bare *), trailing-hyphen
        # tolerant (root entries store *bʰewgʰ-), folded through §9. An
        # explicit --lang stays honored: the fallback is UNfiltered by design
        # (headwords have no reflex language), so a lang-scoped miss is an
        # honest empty — newly load-bearing since P27-2, when the cross-script
        # fold made Cyrillic spellings reach Latin proto headwords directly.
        lang ? [] : headword_results(direct, limit: limit)
      end

      # The shelves actually present in the crosswalk (P24-2): distinct
      # dictionary languages holding reflex rows, db-derived so a miss
      # message never rots into a hardcoded enumeration (the P11
      # DEFINE_LANGS lesson — a shelf added to the catalog appears with
      # zero code change). Sorted for determinism; [] on a catalog
      # predating migration 007. Read from the reflex rows' distinct
      # entries (one walk of their entry index, then one lookup per entry
      # that states reflexes): joined the other way, the planner walked
      # every entry of every dictionary to find the few that state any.
      def crosswalk_shelves
        return [] unless shelf?

        stating = @catalog[:dictionary_reflexes].distinct.select(Sequel[:dictionary_entry_id].as(:stating_id))
        @catalog.from(stating.as(:stating))
                .join(:dictionary_entries, id: Sequel[:stating][:stating_id])
                .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
                .where(Sequel[:dictionary_entries][:withdrawn] => false)
                .distinct
                .select_map(Sequel[:dictionaries][:language])
                .sort
      end

      private

      def headword_results(headword, limit:)
        proto_rows_by_headword(headword, limit: limit)
          .map { |row| build_result(row, matched: nil) }
      end

      def shelf?
        @catalog.table_exists?(:dictionary_entries) && @views.available?
      end

      # The ids of the reflex rows whose folded word or romanization is one
      # of +variants+ (a subquery; each half read from its own index).
      def reflexes_spelled(variants, mimated = [], crossed: [], term: nil)
        reflexes = @catalog[:dictionary_reflexes]
        spelled = reflexes.where(word_folded: variants).select(:id)
                          .union(reflexes.where(roman_folded: variants).select(:id), from_self: false)
        unless crossed.empty?
          own = crossed_languages(term)
          spelled = spelled.union(reflexes.where(language: own, word_folded: crossed).select(:id), from_self: false)
                           .union(reflexes.where(language: own, roman_folded: crossed).select(:id), from_self: false)
        end
        return spelled if mimated.empty?

        spelled.union(reflexes.where(language: AKKADIAN, roman_folded: mimated).select(:id), from_self: false)
      end

      # +variants+ split into those written in the script +term+ was typed
      # in and those a script fold transliterated into another (ཆོས →
      # chos). A transliterated spelling names the word of the languages
      # whose fold made it, never a look-alike in another language written
      # that way: Wylie chos is Tibetan chos, not a Kiranti chös- in the
      # same Sino-Tibetan list. Typed in Latin letters, nothing is crossed.
      def split_by_script(term, variants)
        typed = Normalize.query_script(Normalize.nfc(term).downcase)
        return [variants, []] if %i[latin unknown].include?(typed)

        variants.partition { |form| [typed, :unknown].include?(Normalize.query_script(form)) }
      end

      # The codes of the languages whose script fold reads the script +term+
      # is typed in (Tibetan → xct, bod, otb and their aliases bo, tib),
      # under every code the language filter knows.
      def crossed_languages(term)
        typed = Normalize.query_script(Normalize.nfc(term).downcase)
        Normalize::QUERY_NEUTRALIZATION_SCRIPTS.select { |_, scripts| scripts.include?(typed) }
                                               .keys.flat_map { |code| LanguageAliases.variants(code) }.uniq
      end

      # The other spelling of each variant, with or without the final -m,
      # asked of Akkadian rows only — none when the language named is not
      # Akkadian.
      def mimation_variants(variants, lang)
        return [] if lang && !Mimation.akkadian?(LanguageAliases.canonical(lang))

        variants.flat_map { |form| Mimation.variants(form, language: "akk") }.uniq - variants
      end

      # -- entry finders -----------------------------------------------------------

      # Attested → proto: reflex rows whose word_folded/roman_folded hits the
      # query_forms union, deduplicated to entries (first matching reflex in
      # stored order wins as the MatchedVia).
      def proto_rows_by_reflex(term, lang:, limit:)
        variants = Nabu::LemmaKeys.query_variants(term)
        mimated = mimation_variants(variants, lang)
        variants, crossed = split_by_script(term, variants)
        spelled = Sequel.|({ Sequel[:dictionary_reflexes][:word_folded] => variants },
                           { Sequel[:dictionary_reflexes][:roman_folded] => variants })
        unless crossed.empty?
          spelled = Sequel.|(spelled, Sequel.&({ Sequel[:dictionary_reflexes][:language] => crossed_languages(term) },
                                               Sequel.|({ Sequel[:dictionary_reflexes][:word_folded] => crossed },
                                                        { Sequel[:dictionary_reflexes][:roman_folded] => crossed })))
        end
        unless mimated.empty?
          spelled = Sequel.|(spelled, Sequel.&({ Sequel[:dictionary_reflexes][:language] => AKKADIAN },
                                               { Sequel[:dictionary_reflexes][:roman_folded] => mimated }))
        end
        dataset = descent(entry_dataset.join(:dictionary_reflexes,
                                             dictionary_entry_id: Sequel[:dictionary_entries][:id]))
                  .where(spelled)
        # A language under any of its codes (Latin as la or lat): the alias
        # table every language filter expands through.
        dataset = dataset.where(Sequel[:dictionary_reflexes][:language] => LanguageAliases.variants(lang)) if lang
        # Without a language the folded-word indexes (language first) are
        # out of the planner's reach through the join, and it walked every
        # entry of every dictionary: the matching reflex rows are named
        # first, from those indexes alone, and the join starts from them.
        unless lang
          dataset = dataset.where(Sequel[:dictionary_reflexes][:id] =>
                                    reflexes_spelled(variants, mimated, crossed: crossed, term: term))
        end
        rows = dataset.order(Sequel[:dictionaries][:slug], Sequel[:dictionary_entries][:entry_id],
                             Sequel[:dictionary_reflexes][:seq])
                      .select(*entry_columns,
                              Sequel[:dictionary_reflexes][:language].as(:reflex_language),
                              Sequel[:dictionary_reflexes][:word].as(:reflex_word),
                              Sequel[:dictionary_reflexes][:roman].as(:reflex_roman),
                              *borrowed_select, *uncertain_select)
                      .all
        # A loan edge (a later language borrowing the word — JMdict's
        # パーテル under Latin pater) is not the word's ancestry: entries
        # reached over one follow the inherited ones, stored order kept
        # within each group.
        # And a reconstruction shelf's entry — the word's own line of
        # descent — leads a word list or another language's dictionary
        # that merely lists the word (a Swadesh class, a Latin entry naming
        # an English cognate): the language filter takes every code of a
        # language, so it reaches those shelves too, and the slug order
        # alone would put them first.
        rows = rows.each_with_index.sort_by do |row, index|
          [row[:reflex_borrowed] ? 1 : 0, reconstruction_row?(row) ? 0 : 1, index]
        end.map(&:first)
        rows.uniq { |row| row.fetch(:entry_row_id) }.first(limit).map do |row|
          # No source is known for a reflex row's OWN language (reflexes
          # carry no source column — the per-source override seam cannot
          # engage here; codemap/identity only, class doc).
          lect = lect_display(row.fetch(:reflex_language), source: nil)
          [row, MatchedVia.new(language: row.fetch(:reflex_language),
                               word: row.fetch(:reflex_word), roman: row.fetch(:reflex_roman),
                               borrowed: row[:reflex_borrowed],
                               uncertain: row[:reflex_uncertain], **lect)]
        end
      end

      # Migration-010 guard (the pre-006 precedent): a READ surface can
      # never migrate, so on an older catalog the loan flag is simply
      # unselected and every edge reads nil — honest unknown, no crash.
      def borrowed_select
        @borrowed_select ||=
          if @catalog[:dictionary_reflexes].columns.include?(:borrowed)
            [Sequel[:dictionary_reflexes][:borrowed].as(:reflex_borrowed)]
          else
            []
          end
      end

      # Migration-029 guard, the same pre-006 precedent as borrowed_select.
      def uncertain_select
        @uncertain_select ||=
          if @catalog[:dictionary_reflexes].columns.include?(:uncertain)
            [Sequel[:dictionary_reflexes][:uncertain].as(:reflex_uncertain)]
          else
            []
          end
      end

      # Direct `*headword` lookup — reconstruction shelves only. P57-4: with
      # Lects present the SQL "-pro" scope is dropped in favor of a Ruby-side
      # filter over #reconstructed_language? (the class-doc closure-ascent
      # correction — a headword_folded hit is already narrow, so loading the
      # small candidate set before filtering costs nothing measurable);
      # absent Lects, the old SQL scope is untouched (the fallback, forced).
      def proto_rows_by_headword(headword, limit:)
        dataset = entry_dataset
                  .where(Sequel[:dictionary_entries][:headword_folded] => headword_variants(headword))
        dataset = dataset.where(Sequel.like(Sequel[:dictionaries][:language], "%-pro")) unless lects_seam
        rows = dataset.order(Sequel[:dictionaries][:slug], Sequel[:dictionary_entries][:entry_id])
                      .select(*entry_columns)
                      .all
        if lects_seam
          rows = rows.select { |row| reconstructed_language?(row.fetch(:language), source: row.fetch(:source_slug)) }
        end
        # The form as typed outranks its hyphen variants: *kalb- is the
        # Proto-Semitic root before the Proto-West Germanic *kalb "calf"
        # its stripped variant also reaches (stable within each group).
        exact = Nabu::LemmaKeys.query_variants(headword)
        rows.each_with_index.sort_by { |row, index| [exact.include?(row.fetch(:headword_folded)) ? 0 : 1, index] }
                            .map(&:first).first(limit)
      end

      # Folded lookup variants, trailing-hyphen tolerant (P14-10): a
      # reconstruction ROOT stores its headword with a trailing hyphen
      # (*bʰewgʰ-), so a query typed without it (bʰewgʰ, bhewgh) must still
      # reach the entry — and vice versa. Try each §9 fold variant as-is, with
      # a trailing hyphen appended, and with one stripped.
      def headword_variants(headword)
        Nabu::LemmaKeys.query_variants(headword)
                       .flat_map { |form| [form, "#{form}-", form.chomp("-")] }
                       .uniq
      end

      # One shelf-visited round up: reflex rows of dictionaries in UNVISITED
      # languages naming this entry's language + folded headword. Every
      # ancestor of the round shares +visited+; all their shelves are marked
      # before recursing (the indexer's breadth-first-round rule, so the
      # rendered tree is walk-order independent). Duplicate naming edges
      # from one ancestor collapse, their loan flags merged true > false >
      # nil.
      def ancestors_of(row, visited)
        rows = descent(entry_dataset.join(:dictionary_reflexes,
                                          dictionary_entry_id: Sequel[:dictionary_entries][:id]))
               .where(Sequel[:dictionary_reflexes][:language] => row.fetch(:language),
                      Sequel[:dictionary_reflexes][:word_folded] => row.fetch(:headword_folded))
               .exclude(Sequel[:dictionaries][:language] => visited.to_a)
               .order(Sequel[:dictionaries][:slug], Sequel[:dictionary_entries][:entry_id])
               .select(*entry_columns, *borrowed_select)
               .all
        grouped = rows.group_by { |ancestor| ancestor.fetch(:entry_row_id) }.values
        round = visited + grouped.map { |dups| dups.first.fetch(:language) }
        grouped.map do |dups|
          build_result(dups.first, matched: nil, visited: round,
                                   edge_borrowed: dups.map { |dup| dup[:reflex_borrowed] }
                                                      .reduce { |a, b| Store::ReflexRootsIndexer.max_flag(a, b) })
        end
      end

      # Migration 046's direction rule: the walk follows descent rows only
      # (an etymon row names its entry's OWN ancestor — Store::ReflexDescent).
      def descent(dataset) = Store::ReflexDescent.scope(dataset, catalog: @catalog)

      def entry_dataset
        @catalog[:dictionary_entries]
          .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
          .join(:sources, id: Sequel[:dictionaries][:source_id])
          .where(Sequel[:dictionary_entries][:withdrawn] => false)
      end

      def entry_columns
        [Sequel[:dictionary_entries][:id].as(:entry_row_id),
         Sequel[:dictionary_entries][:urn], Sequel[:dictionary_entries][:entry_id],
         Sequel[:dictionary_entries][:headword], Sequel[:dictionary_entries][:headword_folded],
         Sequel[:dictionary_entries][:gloss],
         Sequel[:dictionaries][:slug].as(:dictionary_slug),
         Sequel[:dictionaries][:title].as(:dictionary_title),
         Sequel[:dictionaries][:language],
         Sequel[:sources][:license], Sequel[:sources][:license_class],
         Sequel[:sources][:slug].as(:source_slug)]
      end

      # -- result assembly ----------------------------------------------------------

      # +visited+ seeds the shelf-visited walk with this entry's own
      # dictionary language (the same-language/derivational exclusion, and
      # the cycle bound: a shelf already on the path never re-enters).
      # A gloss laid cut inside its entry's leading note reads as define
      # shows it (GlossMend); the body is fetched for such a row only.
      def mended_gloss(row)
        GlossMend.rows(@catalog, [row.slice(:entry_row_id, :gloss)], id_key: :entry_row_id).first[:gloss]
      end

      def build_result(row, matched:, visited: nil, edge_borrowed: nil)
        visited ||= Set[row.fetch(:language)]
        Result.new(
          urn: row.fetch(:urn), dictionary_slug: row.fetch(:dictionary_slug),
          dictionary_title: row.fetch(:dictionary_title), language: row.fetch(:language),
          headword: display_headword(row), gloss: mended_gloss(row),
          license: row.fetch(:license), license_class: row.fetch(:license_class),
          source_slug: row.fetch(:source_slug),
          matched_reflex: matched, edge_borrowed: edge_borrowed,
          cognates: @views.for_entry(row.fetch(:entry_row_id)),
          ancestors: row.fetch(:headword_folded) ? ancestors_of(row, visited) : [],
          etymons: @etymons.for_entry(row.fetch(:entry_row_id)),
          **lect_display(row.fetch(:language), source: row.fetch(:source_slug))
        )
      end

      # The display asterisk is the reconstruction convention, earned by
      # #reconstructed_language? (P57-4: Lects#reconstructed? when present,
      # the old "-pro shelf" string test as fallback). An attested
      # (wiktionary-cu) entry on the walk is attested, not reconstructed,
      # and must not read as one.
      def display_headword(row)
        headword = row.fetch(:headword)
        reconstructed_language?(row.fetch(:language), source: row.fetch(:source_slug)) ? "*#{headword}" : headword
      end

      # -- P57-4: the Lects seam (recon predicate by mode + display mapping) -------

      # Feature-detect + memoize (the tibetan_words/:auto contract, Query::Search
      # precedent): loaded from canonical/nabu-lects on first use, nil while
      # absent (re-detected per call, so a mid-session `nabu sync nabu-lects`
      # is picked up without a restart).
      def lects_seam
        return @lects unless @lects == :auto

        loaded = Nabu::Lects.load_default
        @lects = loaded if loaded
        loaded
      end

      # THE reconstruction predicate (class doc): resolve +language+ (with
      # +source+ when known — the per-source override seam) and ask
      # #reconstructed? when Lects is present; the old "-pro suffix" string
      # test, UNCHANGED, when it is not (fallback, never removed).
      def reconstructed_language?(language, source: nil)
        seam = lects_seam
        return language.to_s.end_with?("-pro") unless seam

        seam.reconstructed?(seam.resolve(language, source: source))
      end

      # Whether a matched row's entry stands on a reconstruction shelf, one
      # predicate call per shelf language and source.
      def reconstruction_row?(row)
        @reconstruction_rows ||= {}
        key = [row.fetch(:language), row.fetch(:source_slug)]
        return @reconstruction_rows[key] if @reconstruction_rows.key?(key)

        @reconstruction_rows[key] = reconstructed_language?(key.first, source: key.last)
      end

      # {lect_id:, lect_name:} for +code+ — both nil when Lects is absent OR
      # the resolved id has no registry entry (an honest miss, never an
      # error: e.g. a reflex language nabu-lects has not minted an anchor
      # for). Display-only; the raw stored code is never touched.
      def lect_display(code, source: nil)
        seam = lects_seam
        return { lect_id: nil, lect_name: nil } unless seam

        resolved = seam.resolve(code, source: source)
        lect = seam.lect(resolved)
        { lect_id: lect ? resolved : nil, lect_name: lect&.name }
      end
    end
  end
end
