# frozen_string_literal: true

require_relative "catalog_join"
require_relative "gloss_mend"
require_relative "lect_filter"
require_relative "lemma_layers"
require_relative "../store/lemma_frequencies"

module Nabu
  module Query
    # `nabu cognates <work-or-ref>` (P15-3, intertext design §6): the
    # comparativist's join no other tool holds both halves of — verses of an
    # alignment work where witnesses in TWO OR MORE languages use reflexes of
    # the same reconstruction root (got salt ~ chu соль under PIE *sḗh₂l in
    # the salt saying). The hub (§10) says which passages share a verse; the
    # crosswalk closure (Store::ReflexRootsIndexer, §12) says which gold
    # lemmas share a root; this class is the GROUP BY that marries them.
    #
    # == Honesty rules (design §6 + the fable closure review)
    #
    # - A root is a hit only when ≥2 DISTINCT languages reach it — two codices
    #   of one language sharing a word is transmission, not comparison.
    # - The meet SHELF is part of the answer: two words meeting at a gem-pro
    #   entry while one witness is Slavic is very likely a BORROWING
    #   (Wiktionary descendants trees include loans — hlaifs ~ хлѣбъ), and
    #   renderers must be able to say so. Root.shelf carries it. Since
    #   P17-3 the closure also carries the per-edge `borrowed` flag
    #   (WitnessWord.borrowed → "(loan)" labels); the shelf heuristic stays
    #   the caption for unflagged/NULL edges — upstream flags are
    #   high-precision, low-recall.
    # - Common-word suppression: a participating lemma attested in ≥
    #   max(50, 10% of its language's gold passages) is dropped by default
    #   (grc ὁ at 72% and got sa at 36% would otherwise flood every verse);
    #   `all: true` lifts it and `suppressed` counts what fell. Frequency is
    #   a coarse proxy — богъ (4.9%) and нъ (4.7%) are inseparable by df —
    #   so the note in renderers says "common-word", never "function-word".
    # - Roots are stored as URNs and resolved against the CURRENT catalog
    #   with the withdrawn filter: a root withdrawn since the index was
    #   built silently vanishes rather than serving stale content.
    # - Grouping is duplicate-proof by construction (P18-3, the prīmus ×3
    #   audit): the accumulator is hash-keyed at every level — (ref, root
    #   urn) → language → folded lemma — and surfaces/documents/passages
    #   are Sets, so duplicate closure rows or repeated lemma rows can only
    #   MERGE into a witness word, never render it twice (pinned by test).
    #   A word/roman double-fold cannot double-match either: the closure
    #   keys word and roman folds as distinct lemma_folded strings and a
    #   gold lemma carries exactly one folded form.
    # - GOLD TIER ONLY (P26-4, the P26-0 journaled decision): cognates is
    #   RECONSTRUCTION EVIDENCE — a witness word claims "this verse attests
    #   a reflex of this root", and an automatic (silver) lemmatization is
    #   not that claim. Both the witness lookup and the suppression df are
    #   scoped to gold rows, matching ReflexRootsIndexer's gold-scoped
    #   closure and stats (numerator and denominator agree). A silver
    #   witness edition simply contributes no cognate evidence — honest
    #   absence, exactly like a witness with no annotations at all. A
    #   pre-tier index has no tier column and reads all-gold (the
    #   borrowed_column? precedent).
    class Cognates
      # A caller-fixable problem (unknown work, unattested ref, index not
      # built): CLI/MCP turn the message into exit 1 / isError.
      class Error < Nabu::Error; end

      # One language's use of the root at this verse: the display lemma, the
      # distinct attested surface forms, and the attesting witness documents
      # and passages (+passage_urns+ — the edge-grain anchor BatchCognates
      # persists; hits are pre-filtered to surviving documents, so these urns
      # never leak an excluded witness). +borrowed+ (P17-3) is the closure's
      # path-ORed loan flag for THIS witness's lemma→root edge: true = the
      # crosswalk marks the descent a borrowing (renderers label "(loan)" —
      # chu хлѣбъ (loan) ~ got hlaifs at *hlaibaz), false = parsed unflagged
      # (the meet-shelf heuristic still applies), nil = the closure predates
      # the flag (honest unknown).
      WitnessWord = Data.define(:language, :lemma, :surfaces, :document_urns,
                                :passage_urns, :borrowed)

      # The reconstruction entry the witnesses meet at. +shelf+ is the
      # dictionary language (ine-pro/gem-pro/sla-pro) — the borrowing signal.
      Root = Data.define(:urn, :headword, :shelf, :dictionary_title, :gloss,
                         :license, :license_class, :source_slug)

      # One (verse, root) hit with its per-language witness words.
      Group = Data.define(:ref, :root, :witnesses)

      # +documents+ maps witness document urns to their catalog identity
      # (title/language/license_class/source_slug) for label rendering.
      # +suppressed+ counts groups dropped by common-word suppression.
      Result = Data.define(:work, :query, :groups, :total, :truncated,
                           :suppressed, :documents)

      # Rendered-group ceiling for the compact default (house rule, as
      # align's MAX_REFS): --long lifts it.
      # const: compact-render ceiling, announced via truncated: and lifted by
      # --long — a UX bound, not a corpus claim
      MAX_GROUPS = 200

      # Common-word suppression: df ≥ max(STOP_MIN_DF, STOP_RATIO × the
      # language's gold passages). The ratio is calibrated on the live corpus
      # (function words 36–72%, wanted cognates ≤ 8.4%); the absolute floor
      # keeps tiny gold corpora (uga: 125 passages) from judging everything
      # common. The ratio is corpus-RELATIVE by design; the absolute floor
      # binds only tiny gold corpora and LOOSENS (not tightens) as they grow.
      # Re-stamped from the live reflex_root_stats table (the per-language
      # gold-passage totals this suppression reads).
      # census: 117497186, 2026-10-22, live fulltext gold lemmas: 52 gold
      # languages (37 at the 2026-09-04 census, 23 at 24.4M), counts spanning
      # sux 1,284,696 and san 807,107 … down to the tiny floors — uga 125
      # (the calibration example, STILL unchanged), elx 162, xhu 247, and the
      # micro-corpora below the floor line (hlu 7, qur 8, axm 27, gn 58);
      # arc has grown off the floor (268 → 6,381). The mechanism is
      # scale-safe by design: the ratio binds large corpora, the absolute
      # floor binds tiny ones and only LOOSENS as they grow. P15-3 stands.
      STOP_RATIO = 0.10
      STOP_MIN_DF = 50

      # passage-urn IN() batching (SQLite bound-parameter comfort).
      # const: SQLite bound-parameter comfort, not a corpus claim
      URN_BATCH = 500

      include CatalogJoin
      include LectFilter

      # +lects+ (P59-3) is the `lect:` resolution seam — the same
      # :auto/loaded/nil contract as Search's (LectFilter).
      def initialize(catalog:, fulltext:, registry:, lects: :auto)
        @catalog = catalog
        @fulltext = fulltext
        @registry = registry
        @lects = lects
      end

      # +target+ is a registered work id ("nt" — batch the whole work), a
      # citation ref ("LUKE 14.34"), a chapter ("LUKE 14"), or a book
      # ("LUKE"). +langs+ restricts the comparison to the named languages
      # (≥2). +all+ lifts common-word suppression; +long+ lifts the group
      # ceiling. +exclude_license+ drops witness documents of those effective
      # license classes before joining (the MCP restricted contract).
      def run(target, work: nil, langs: nil, all: false, long: false, exclude_license: [], lect: nil)
        ensure_ready!
        langs = validate_langs(langs)
        target_work, query, hits = resolve_target(target.to_s.strip, work)
        documents = witness_documents(hits, exclude_license)
        @exclude_license = exclude_license
        documents = lect_scope_witnesses(documents, lect) if lect
        hits = hits.select { |hit| documents.key?(hit.fetch(:document_urn)) }
        groups, suppressed = build_groups(hits, documents, langs: langs, all: all)
        total = groups.size
        truncated = !long && total > MAX_GROUPS
        Result.new(work: target_work.id, query: query,
                   groups: truncated ? groups.first(MAX_GROUPS) : groups,
                   total: total, truncated: truncated, suppressed: suppressed,
                   documents: documents)
      end

      private

      def ensure_ready!
        if @registry.empty?
          raise Error, "no alignment works registered — add one to config/alignments.yml " \
                       "(architecture §10)"
        end
        unless @fulltext.table_exists?(Store::AlignmentIndexer::TABLE)
          raise Error, "alignment index not built — run nabu sync or nabu rebuild"
        end
        return if @fulltext.table_exists?(Store::ReflexRootsIndexer::TABLE)

        raise Error, "cognate root index not built — run nabu sync or nabu rebuild " \
                     "(and sync wiktionary-recon if the shelf is missing)"
      end

      def validate_langs(langs)
        return nil if langs.nil? || langs.empty?

        cleaned = langs.map(&:to_s).map(&:strip).reject(&:empty?).uniq
        raise Error, "cognates: give at least two languages to compare (e.g. got,chu)" if cleaned.size < 2

        cleaned
      end

      # -- target resolution ---------------------------------------------------

      # [work, normalized query string, alignment_refs hit rows].
      def resolve_target(target, work_id)
        raise Error, "cognates: give a work id (nt) or a citation ref (LUKE 14.34)" if target.empty?

        if work_id.nil? && (whole = @registry.work(target))
          return [whole, whole.id, ref_hits(whole)]
        end

        norm = AlignmentRegistry.normalize_ref(target) or
          raise Error, "cognates: give a work id (#{@registry.works.map(&:id).join(', ')}) " \
                       "or a citation ref (e.g. LUKE 14.34)"
        target_work = resolve_work(norm, work_id)
        hits = ref_hits(target_work, norm)
        if hits.empty?
          raise Error, "#{norm} is not attested in work #{target_work.id.inspect} — check the " \
                       "ref, or that its witnesses are synced (nabu status)"
        end
        [target_work, norm, hits]
      end

      # Explicit --work wins; a sole registered work needs no choosing;
      # otherwise the works attesting the ref decide (align's semantics).
      def resolve_work(norm, work_id)
        if work_id
          return @registry.work(work_id) ||
                 raise(Error, "unknown alignment work #{work_id.inspect} — registered: " \
                              "#{@registry.works.map(&:id).join(', ')}")
        end
        return @registry.sole_work if @registry.sole_work

        attesters = @registry.works.select { |candidate| ref_hits(candidate, norm).any? }
        case attesters.size
        when 1 then attesters.first
        when 0
          raise Error, "#{norm} is not attested in any registered work " \
                       "(#{@registry.works.map(&:id).join(', ')}) — check the reference, or " \
                       "name the work"
        else
          raise Error, "several works attest #{norm} (#{attesters.map(&:id).join(', ')}) — " \
                       "name one of them as the work"
        end
      end

      # The work's alignment rows for the query grain: whole work (norm nil),
      # exact verse ("LUKE 14.34"), or chapter/book prefix ("LUKE 14",
      # "LUKE"). Book tokens are alphanumeric, so the LIKE patterns carry no
      # metacharacters.
      def ref_hits(work, norm = nil)
        dataset = @fulltext[Store::AlignmentIndexer::TABLE].where(work: work.id)
        unless norm.nil?
          dataset = if norm.include?(" ")
                      dataset.where(Sequel.|({ ref: norm }, Sequel.like(:ref, "#{norm}.%")))
                    else
                      dataset.where(Sequel.like(:ref, "#{norm} %"))
                    end
        end
        dataset.select(:ref, :passage_urn, :document_urn).all
      end

      # -- the join --------------------------------------------------------------

      # Witness documents by urn with effective license, excluded classes
      # dropped (their hits vanish before the lemma fetch — restricted
      # material never even joins).
      def witness_documents(hits, exclude_license)
        urns = hits.map { |hit| hit.fetch(:document_urn) }.uniq
        rows = @catalog[:documents]
               .join(:sources, id: Sequel[:documents][:source_id])
               .where(Sequel[:documents][:urn] => urns, Sequel[:documents][:withdrawn] => false)
               .select(Sequel[:documents][:urn], Sequel[:documents][:title],
                       Sequel[:documents][:language], Sequel[:sources][:slug].as(:source_slug),
                       license_expr.as(:license_class))
        rows.each_with_object({}) do |row, map|
          next if exclude_license.include?(row.fetch(:license_class))

          map[row.fetch(:urn)] = { title: row.fetch(:title), language: row.fetch(:language),
                                   license_class: row.fetch(:license_class),
                                   source_slug: row.fetch(:source_slug) }
        end
      end

      # The anchor-scoped lect filter (P59-3): only witnesses OF THE LECT'S
      # ANCHOR LANGUAGE are subject to it — a blanket filter would kill
      # every cross-language group, since only one language can sit under
      # one lect ("cognate sets where the Greek witness is specifically
      # Koine"). Resolution per document: the materialized lect facet row
      # when one exists (journal rulings ride it), else the (language,
      # source) resolution. Other-anchor witnesses pass untouched; the
      # ≥2-languages group rule re-judges downstream. Module absent: loud.
      def lect_scope_witnesses(documents, target)
        seam = lects_seam
        raise Nabu::Error, LectFilter::LECT_MODULE_MISSING unless seam

        anchor = target.to_s[/\A[a-z0-9-]+/]
        facet_values = witness_lect_facets(documents.keys)
        documents.select do |urn, doc|
          resolved = facet_values[urn] || seam.resolve(doc.fetch(:language), source: doc.fetch(:source_slug))
          own = Nabu::Lects.parse_id(resolved)
          next true unless own && own[:anchor] == anchor

          lect_matches_target?(resolved, target.to_s)
        end
      end

      # {document urn => materialized lect facet value} for the witness set.
      def witness_lect_facets(urns)
        return {} if urns.empty? || !@catalog.table_exists?(:document_facets)

        @catalog[:document_facets]
          .join(:documents, id: Sequel[:document_facets][:document_id])
          .where(Sequel[:documents][:urn] => urns, Sequel[:document_facets][:facet] => "lect")
          .select_hash(Sequel[:documents][:urn], Sequel[:document_facets][:value])
      end

      # [sorted groups, suppressed count].
      def build_groups(hits, documents, langs:, all:)
        lemma_rows = lemma_rows_for(hits, langs)
        roots = roots_for(lemma_rows)
        common = all ? {} : common_pairs(lemma_rows)
        doc_of = hits.to_h { |hit| [hit.fetch(:passage_urn), hit.fetch(:document_urn)] }
        raw = accumulate(hits, lemma_rows, roots, doc_of)
        finish_groups(raw, common, documents)
      end

      # passage_urn => its GOLD lemma index rows (language-filtered when
      # --langs is active; silver rows are not reconstruction evidence —
      # class note). Batched IN() — a whole-work query holds ~65k urns. The
      # lemma table keys passages by id (Store::Indexer class note), so each
      # batch resolves its urns through the catalog first; a retired v1
      # table refuses (Store::Indexer.require_v2_lemmas!).
      def lemma_rows_for(hits, langs)
        rows = Hash.new { |hash, key| hash[key] = [] }
        Store::Indexer.require_v2_lemmas!(@fulltext)
        hits.map { |hit| hit.fetch(:passage_urn) }.uniq.each_slice(URN_BATCH) do |batch|
          urn_of = @catalog[:passages].where(urn: batch).select_hash(:id, :urn)
          dataset = gold_lemma_rows.where(passage_id: urn_of.keys)
          dataset = dataset.where(language: langs) if langs
          # A lemma layer's row held out by its OWN licence (LemmaLayers):
          # the witness documents are screened by theirs above.
          dataset = layers.screen(dataset, exclude: Array(@exclude_license))
          dataset.select(:passage_id, :language, :lemma_folded, :lemma_raw, :surface_forms)
                 .each { |row| rows[urn_of.fetch(row.fetch(:passage_id))] << row }
        end
        rows
      end

      # (language, lemma_folded) => [[root urn, borrowed], …], one query per
      # language. On a closure built before the P17-3 flag the column is
      # absent and every flag reads nil (honest unknown, no crash — the
      # read-surface migration stance).
      def roots_for(lemma_rows)
        columns = %i[lemma_folded root_urn]
        columns << :borrowed if @fulltext[Store::ReflexRootsIndexer::TABLE].columns.include?(:borrowed)
        pairs = lemma_rows.values.flatten.group_by { |row| row.fetch(:language) }
        pairs.each_with_object({}) do |(language, rows), map|
          @fulltext[Store::ReflexRootsIndexer::TABLE]
            .where(language: language, lemma_folded: rows.map { |row| row.fetch(:lemma_folded) }.uniq)
            .select(*columns)
            .each do |row|
              (map[[language, row.fetch(:lemma_folded)]] ||= []) << [row.fetch(:root_urn), row[:borrowed]]
            end
        end
      end

      # The (language, lemma_folded) pairs the suppression judges common:
      # corpus GOLD df ≥ max(floor, ratio × the language's gold passages) —
      # tier-scoped on both sides of the division (the stats table is
      # gold-scoped too), so a silver flood can never re-judge a word common.
      def common_pairs(lemma_rows)
        totals = @fulltext[Store::ReflexRootsIndexer::STATS_TABLE].as_hash(:language, :gold_passages)
        lemma_rows.values.flatten.group_by { |row| row.fetch(:language) }
                                 .each_with_object({}) do |(language, rows), common|
          threshold = [STOP_MIN_DF, (totals.fetch(language, 0) * STOP_RATIO)].max
          gold_df(language, rows.map { |row| row.fetch(:lemma_folded) }.uniq).each do |folded, count|
            common[[language, folded]] = true if count >= threshold
          end
        end
      end

      # { lemma_folded => gold passage count } for one language. The
      # precompiled lemma_frequencies table (Store::LemmaFrequencies, kept
      # in the same transaction as the postings) answers by one point
      # lookup per lemma; a count over the passage_lemmas postings read a
      # function word's whole posting list (hundreds of thousands of rows,
      # 8.8 s cold for one verse). A fulltext predating the table counts
      # the postings, the same number.
      def gold_df(language, folded)
        unless Store::LemmaFrequencies.available?(@fulltext)
          return gold_lemma_rows.where(language: language, lemma_folded: folded)
                                .group_and_count(:lemma_folded).as_hash(:lemma_folded, :count)
        end

        Store::LemmaFrequencies.language_tier_counts(@fulltext, language: language, folded: folded)
                               .transform_values { |tiers| tiers.fetch(Store::Indexer::GOLD_TIER, 0) }
      end

      # (ref, root_urn) => language => lemma_folded => { lemma:, surfaces:,
      # documents: } — the raw meet accumulator. Only (ref, root) meets that
      # at least two languages reach are built: a one-language meet can be
      # neither a group nor a suppressed group (#finish_groups), and on a
      # whole book they are the great majority (LUKE: about 164,000 of
      # 182,000). So the walk goes verse by verse: it collects the verse's
      # (passage, lemma row, root) matches and the languages reaching each
      # root, then builds entries for the multi-language roots only.
      def accumulate(hits, lemma_rows, roots, doc_of)
        raw = {}
        hits.group_by { |hit| hit.fetch(:ref) }.each do |ref, verse_hits|
          matches, reach = verse_matches(verse_hits, lemma_rows, roots)
          matches.each do |urn, row, root_urn, borrowed|
            next unless reach[root_urn] == MANY

            slot = ((raw[[ref, root_urn]] ||= {})[row.fetch(:language)] ||= {})
            add_witness(slot, row, urn, borrowed, doc_of)
          end
        end
        raw
      end

      # Marks a root that two or more languages reach in one verse.
      MANY = Object.new.freeze
      private_constant :MANY

      # One verse's [matches, root urn => first language | MANY].
      def verse_matches(verse_hits, lemma_rows, roots)
        matches = []
        reach = {}
        verse_hits.each do |hit|
          urn = hit.fetch(:passage_urn)
          lemma_rows.fetch(urn, []).each do |row|
            language = row.fetch(:language)
            roots.fetch([language, row.fetch(:lemma_folded)], []).each do |root_urn, borrowed|
              matches << [urn, row, root_urn, borrowed]
              seen = (reach[root_urn] ||= language)
              reach[root_urn] = MANY unless seen == language
            end
          end
        end
        [matches, reach]
      end

      def add_witness(slot, row, urn, borrowed, doc_of)
        entry = slot[row.fetch(:lemma_folded)] ||=
          { lemma: row.fetch(:lemma_raw), borrowed: borrowed,
            surfaces: Set.new, documents: Set.new, passages: Set.new }
        entry[:surfaces].merge(row.fetch(:surface_forms).split(", ").reject(&:empty?))
        entry[:documents].add(doc_of.fetch(urn))
        entry[:passages].add(urn)
      end

      # The gold-tier lemma dataset (class note; P26-4). A pre-tier index
      # has no tier column — and no silver rows — so the unfiltered dataset
      # is the same gold-only set (the borrowed_column? precedent).
      def layers
        @layers ||= LemmaLayers.new(catalog: @catalog, fulltext: @fulltext)
      end

      def gold_lemma_rows
        dataset = @fulltext[Store::Indexer::LEMMA_TABLE]
        return dataset unless tier_column?

        dataset.where(tier: Store::Indexer::GOLD_TIER)
      end

      def tier_column?
        return @tier_column unless @tier_column.nil?

        @tier_column = @fulltext[Store::Indexer::LEMMA_TABLE].columns.include?(:tier)
      end

      # The ≥2-distinct-languages rule goes lect-aware (P69-4, the P58-6
      # deferral): distinctness is judged by LECT ANCHOR, not raw code —
      # gkm beside grc is Byzantine Greek beside Greek, transmission not
      # comparison (the same honesty the raw rule applies to two codices
      # of one code). Registry absent → raw-code distinctness, the
      # module-off lane rule. Public: the semantic is pinned directly.
      public

      def distinct_anchor_count(codes)
        seam = lects_seam
        return codes.uniq.size unless seam

        codes.map do |code|
          resolved = seam.resolve(code)
          (Nabu::Lects.parse_id(resolved) || {})[:anchor] || code.to_s
        end.uniq.size
      end

      private

      # Apply suppression + the ≥2-distinct-languages rule (anchor-judged,
      # see #distinct_anchor_count), resolve roots, sort by citation then
      # headword. Returns [groups, suppressed count].
      def finish_groups(raw, common, documents)
        suppressed = 0
        kept = raw.filter_map do |(ref, root_urn), by_language|
          survivors = prune_common(by_language, common)
          if survivors.size < 2 || distinct_anchor_count(survivors.keys) < 2
            suppressed += 1 if by_language.size >= 2
            next
          end
          [ref, root_urn, survivors]
        end
        resolved = resolve_roots(kept.map { |_, root_urn, _| root_urn }.uniq)
        groups = kept.filter_map do |ref, root_urn, survivors|
          root = resolved[root_urn] or next # withdrawn since the index build
          Group.new(ref: ref, root: root, witnesses: witness_words(survivors, documents))
        end
        [groups.sort_by { |group| [cite_key(group.ref), group.root.headword] }, suppressed]
      end

      def prune_common(by_language, common)
        by_language.each_with_object({}) do |(language, lemmas), out|
          keep = lemmas.reject { |folded, _| common[[language, folded]] }
          out[language] = keep unless keep.empty?
        end
      end

      def witness_words(survivors, documents)
        survivors.flat_map do |language, lemmas|
          lemmas.map do |_, entry|
            WitnessWord.new(language: language, lemma: entry.fetch(:lemma),
                            surfaces: entry.fetch(:surfaces).sort,
                            document_urns: entry.fetch(:documents).to_a.sort
                                                .select { |urn| documents.key?(urn) },
                            passage_urns: entry.fetch(:passages).to_a.sort,
                            borrowed: entry.fetch(:borrowed))
          end
        end.sort_by(&:language)
      end

      # root urn => Root, resolved against the LIVE shelf (withdrawn out).
      def resolve_roots(urns)
        return {} if urns.empty?

        rows = @catalog[:dictionary_entries]
               .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
               .join(:sources, id: Sequel[:dictionaries][:source_id])
               .where(Sequel[:dictionary_entries][:urn] => urns,
                      Sequel[:dictionary_entries][:withdrawn] => false)
               .select(Sequel[:dictionary_entries][:id].as(:entry_row_id),
                       Sequel[:dictionary_entries][:urn], Sequel[:dictionary_entries][:headword],
                       Sequel[:dictionary_entries][:gloss],
                       Sequel[:dictionaries][:language].as(:shelf),
                       Sequel[:dictionaries][:title].as(:dictionary_title),
                       Sequel[:sources][:license], Sequel[:sources][:license_class],
                       Sequel[:sources][:slug].as(:source_slug))
               .all
        # A gloss cut inside its entry's leading note reads as define shows it (GlossMend).
        GlossMend.rows(@catalog, rows, id_key: :entry_row_id).to_h do |row|
          [row.fetch(:urn),
           Root.new(urn: row.fetch(:urn), headword: "*#{row.fetch(:headword)}",
                    shelf: row.fetch(:shelf), dictionary_title: row.fetch(:dictionary_title),
                    gloss: row.fetch(:gloss), license: row.fetch(:license),
                    license_class: row.fetch(:license_class),
                    source_slug: row.fetch(:source_slug))]
        end
      end

      # Citation sort key: book token alphabetical, then citation segments in
      # numeric document order (align's cite semantics; "1.9" before "1.10").
      # Mixed segments compare as [numeric-flag, value] pairs so integers and
      # subverse strings never collide in the sort.
      def cite_key(ref)
        book, cite = ref.split(" ", 2)
        segments = (cite || "").split(".").map do |segment|
          segment.match?(/\A\d+\z/) ? [0, segment.to_i] : [1, segment]
        end
        [book.to_s, segments]
      end
    end
  end
end
