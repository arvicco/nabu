# frozen_string_literal: true

require_relative "../normalize"
require_relative "catalog_join"
require_relative "lect_filter"
require_relative "lemma_layers"
require_relative "grams"
require_relative "search"

module Nabu
  module Query
    # Passage-anchored intertext: "who quotes THIS passage? where does this line
    # echo?" (P15-1, docs/intertext-design.md §1). Not to be confused with
    # Query::Parallel (the translation-column hub) — this is the classicist's
    # quotation/allusion finder, query-time over the SAME FTS index Search and
    # Proximity use, with NO new n-gram schema (the design's measured verdict:
    # per-gram phrase probes answer 1–111 ms/passage on the live 3.76M-passage
    # index, so Phase 15 ships a query surface, not a materialized gram table).
    #
    # == The engine (design §1 option (b): query-time per-gram FTS phrase probes)
    #
    # Fold the anchor passage to its stored search form (already minted at the
    # adapter boundary — text_normalized), emit its word 4-grams, and run each as
    # a quoted FTS5 phrase MATCH against the index. A passage that shares a gram
    # is a candidate; score candidates by shared-gram count WEIGHTED BY RARITY
    # (1/document-frequency — the df is the probe's own hit count, free), so a
    # rare shared phrase (a real quotation) outscores a pile of common function-
    # word grams. Measured on the live index: Odyssey 1.1 → Polybius 12.27.10
    # quoting the proem (top hit); John 1:1 → the Fathers' reception; Matthew 4:4
    # → Luke 4:4 and, once elision marks are folded, LXX Deuteronomy 8:3.
    #
    # == Rider (i): elision folding at gram-build (the measured edition gap)
    #
    # The elision apostrophe splits editions: SBLGNT writes it U+02BC (MODIFIER
    # LETTER APOSTROPHE — a LETTER to unicode61, so "επʼ" indexes as ONE token
    # "επʼ") while First1KGreek/Swete writes U+2019 (punctuation — "επ’" indexes
    # as the bare token "επ"). A surface gram built from an SBLGNT anchor
    # therefore misses its U+2019 twin until the apostrophe is stripped at
    # gram-build time — measured, without the strip LXX Deut 8:3 shares only 3
    # grams with Matthew 4:4; with it, 9 (tying canonical Matthew). We strip
    # every elision apostrophe (both encodings + ASCII/oxia relatives) here, in
    # the gram builder — the cheapest fix, local to this query. (Folding U+02BC
    # in text_normalized itself is the deeper fix but re-mints shas — a fable
    # decision, not this packet's; design §1 rider i.)
    #
    # == Rider (ii): duplicate witnesses → group to document grain
    #
    # The corpus deliberately holds texts more than once (PROIEL greek-nt ≡ UD
    # greek-proiel; multi-edition works). Every probe's top ranks fill with them,
    # so candidates GROUP BY document: one hit per document, its best-scoring
    # passage the representative, sibling loci counted (`loci`). Cross-source
    # identical texts stay TWO hits (they are two documents; we hold no
    # cross-source work identity) — stated honestly, not hidden.
    #
    # == The exclusion set, argued
    #
    # Only the anchor's OWN document is excluded. Everything else the design's
    # "trivially expected" worry names is handled by the surface-gram mechanic
    # itself: a translation (or any other-language witness) shares no folded
    # tokens with the anchor's language, so it self-excludes — no rule needed.
    # Same-work SAME-language editions (a second Greek Matthew) are NOT excluded:
    # they are exactly the corroborating parallels the design wants surfaced (its
    # Matt 4:4 probe measures LXX Deut 8:3 "tying canonical Matthew", i.e. a
    # different Greek edition of the anchor's own work is a wanted hit).
    #
    # == Second signal (design §1 option (c)): rare-lemma co-occurrence
    #
    # Surface grams catch verbatim quotation; re-inflected or reordered allusion
    # slips them. For the gold-lemmatized slice (10.3% of the corpus), a
    # Tesserae-style pass rides along: take the anchor's folded lemmas, keep the
    # RARE ones (global df below a cap), and find passages sharing ≥2 of them,
    # rarity-weighted the same way. It fires only when the anchor carries gold
    # lemmas (else the anchor-lemma lookup returns empty and we skip in one
    # query); its speed depends on the passage_lemmas passage-key index this packet
    # adds (Indexer#create_lemma_table). Rendered as a separate "lemma echoes"
    # section so the two signals never masquerade as one.
    class Parallels
      include CatalogJoin
      include LectFilter
      include Grams

      # The gram size the design measured (4-grams: Odyssey 8 tokens → 5 grams,
      # John 17 → 14, Thucydides 120 → 117 — all n−4+1).
      # const: a text property (shingle arithmetic), not a corpus count
      GRAM_SIZE = 4

      # A gram in ≥ the corpus-relative cutoff many passages is not distinctive
      # evidence (its rank weight 1/df ≈ 0) AND enumerating its hits would be
      # wasteful — so we cap the probe there and drop the gram from scoring.
      #
      # D36-a (owner ruling 2026-07-20): the cutoff is CORPUS-RELATIVE, a fixed
      # fraction of the live passage count snapshot once per run
      # (#snapshot_cutoffs → max(COMMON_GRAM_DF, round(RATIO × count))). An
      # ABSOLUTE cutoff narrows recall as the corpus grows — 500 was 133 ppm of
      # the 3.76M tuning corpus but had decayed to 20 ppm at the settled 24.4M —
      # so the ratio holds the tuning-era selectivity as the corpus scales. This
      # RATIO is the tuning numerator (500 grams of 3.76M): a fixed corpus
      # property, so a derived-expression const, not a census measurement.
      # const: the D36-a tuning ratio — 500 distinctive grams of the 3.76M
      # tuning corpus (≈133 ppm), invariant under corpus growth
      COMMON_GRAM_DF_RATIO = Rational(500, 3_760_000)

      # The absolute floor AND the unavailable-count fallback: the tuning-era
      # cutoff, binding only for corpora below the tuning size (where the
      # relative cutoff would over-prune) and when the live count cannot be read.
      # P96 audit re-stamp (mechanisms verified scale-safe at 106.9M).
      # census: 106877441, 2026-09-04, live fulltext passages (P57 full rebuild);
      # tuned at 3.76M where 500 grams ≈ 133 ppm, re-affirmed at 24.4M and 68.4M
      # as an ABSOLUTE df floor (D36-a) — at today's scale 500 df ≈ 7.3 ppm, so
      # the floor binds ever more conservatively, never silently looser
      COMMON_GRAM_DF = 500

      # Join+dedupe this many top-scored candidate passages to fill the page
      # (enough that document-grain grouping still yields `limit` documents).
      # P96 audit re-stamp (mechanisms verified scale-safe at 106.9M).
      # census: 106877441, 2026-09-04, live passages; page-fill overfetch (the
      # INNER_LIMIT_FACTOR class — document grouping thins candidates)
      CANDIDATE_FACTOR = 30
      MIN_CANDIDATES = 300

      # The default candidate pool for a +limit+-hit page — the overfetch
      # above. Public so the batch producer can record the EFFECTIVE pool in
      # its run provenance (P122-2).
      def self.candidate_cap(limit) = [limit * CANDIDATE_FACTOR, MIN_CANDIDATES].max

      # A rarity cap on the lemma-co-occurrence signal, CORPUS-RELATIVE exactly
      # like COMMON_GRAM_DF (D36-a): a lemma attested in more than this fraction
      # of the corpus is too common to diagnose an echo (and bounds the IN-list
      # probe). Runtime cutoff max(RARE_LEMMA_DF, round(RATIO × count)), snapshot
      # per run. Content words in the live corpus sit well under it.
      # const: the D36-a tuning ratio — 2,000 lemmas of the 3.76M tuning corpus
      # (≈532 ppm), invariant under corpus growth
      RARE_LEMMA_DF_RATIO = Rational(2_000, 3_760_000)

      # The absolute floor AND the unavailable-count fallback (tuning-era cutoff).
      # P96 audit re-stamp (mechanisms verified scale-safe at 106.9M).
      # census: 106877441, 2026-09-04, live fulltext passages (P57 full rebuild);
      # tuned at 3.76M where 2,000 lemmas ≈ 532 ppm, re-affirmed at 24.4M and
      # 68.4M as an ABSOLUTE df floor (D36-a) — see COMMON_GRAM_DF note
      RARE_LEMMA_DF = 2_000

      # One intertext hit, grouped to document grain. `score` is the summed
      # rarity weight; `shared_gram_count` the distinct anchor grams matched;
      # `loci` how many passages of this document matched (the representative is
      # the best-scoring one); `evidence` the shared phrase spans (folded, marks
      # stripped — they mark WHAT matched, like Search's snippet).
      Hit = Data.define(
        :urn, :language, :document_title, :license_class,
        :score, :shared_gram_count, :loci, :evidence
      )

      # One lemma-echo hit (second signal). `shared_lemmas` are the rare lemma
      # dictionary forms the anchor and this passage share.
      LemmaEcho = Data.define(
        :urn, :language, :document_title, :license_class, :score, :shared_lemmas
      )

      # anchor_urn/anchor_title identify the passage; gram_count is how many
      # grams it yielded; hits is the surface-gram parallels; lemma_echoes the
      # second signal (empty unless the anchor is gold-lemmatized).
      Result = Data.define(:anchor_urn, :anchor_title, :gram_count, :hits, :lemma_echoes)

      # +lects+ (P59-3) is the `lect:` resolution seam — the same
      # :auto/loaded/nil contract as Search's (LectFilter): feature-detected
      # lazily on the first lect: call, never touched otherwise.
      def initialize(catalog:, fulltext:, lects: :auto)
        @catalog = catalog
        @fulltext = fulltext
        @lects = lects
      end

      # Parallels for the passage at +urn+. Returns a Result, or nil when the urn
      # resolves to no live passage (the caller distinguishes "unknown urn" from
      # "no parallels found"). +lang+/+license+ filter candidates catalog-side
      # exactly as Search does; +lect+ (P59-3) filters them through the shared
      # LectFilter dispatch (materialized facet when present, else the
      # (language, source) pairs; loud error when the module is absent).
      # +limit+ caps each signal's hit list.
      # +echoes: false+ skips the lemma-echo second signal — the batch producer
      # (P16-1) persists only kind=parallel surface-gram edges, and the
      # per-lemma df probes are the engine's one per-anchor cost worth shedding
      # over a gold-lemmatized slice.
      #
      # The P122-2 tuning knobs (a reuse profile turns them; defaults keep the
      # interactive engine exactly as measured): +gram_size+ the shingle width;
      # +stop_tokens+ a function-token set — a gram made ENTIRELY of them is
      # neither probed nor counted (the most expensive probes, since the
      # commonest, and the weakest evidence); +candidate_pool+ the number of
      # top-scored candidate passages joined per anchor (nil = the engine's
      # page-fill overfetch, #candidate_cap).
      def run(urn, limit: 15, lang: nil, license: nil, echoes: true, lect: nil,
              gram_size: GRAM_SIZE, stop_tokens: nil, candidate_pool: nil)
        anchor = load_anchor(urn)
        return nil if anchor.nil?

        scope = lect_filter(lect)
        snapshot_cutoffs
        tokens = gram_tokens(anchor.fetch(:text_normalized))
        gram_index = index_grams(shingle(tokens, gram_size), stop_tokens)
        scores, matched = probe_grams(gram_index, anchor_passage_id: anchor.fetch(:passage_id))
        hits = assemble(scores, matched,
                        tokens: tokens, anchor_document_id: anchor.fetch(:document_id),
                        lang: lang, license: license, limit: limit, scope: scope,
                        gram_size: gram_size, pool: candidate_pool)
        echo_hits = echoes ? lemma_echoes(anchor, lang: lang, license: license, limit: limit, scope: scope) : []
        Result.new(anchor_urn: anchor.fetch(:urn), anchor_title: anchor.fetch(:title),
                   gram_count: gram_index.values.sum(&:size), hits: hits, lemma_echoes: echo_hits)
      end

      private

      # Snapshot the D36-a corpus-relative cutoffs for this run: read the live
      # passage count ONCE and derive both df caps from it, so every gram/lemma
      # probe in the run shares one consistent corpus view.
      def snapshot_cutoffs
        count = corpus_passage_count
        @common_gram_df = relative_cutoff(count, COMMON_GRAM_DF_RATIO, COMMON_GRAM_DF)
        @rare_lemma_df = relative_cutoff(count, RARE_LEMMA_DF_RATIO, RARE_LEMMA_DF)
      end

      # The corpus's live passage high-water mark. max(id) is an O(1) B-tree max
      # on the catalog passages table — instant even on the 24M-row live table,
      # where a count(*) is ~40 s — and the withdrawn rows it overcounts (~0.02%)
      # are immaterial to a ppm cutoff. nil (empty or unreadable table) trips the
      # absolute fallback in #relative_cutoff.
      def corpus_passage_count
        @catalog[:passages].max(:id)
      rescue Sequel::DatabaseError
        nil
      end

      # round(count × ratio), floored at the absolute tuning cutoff (which also
      # serves as the fallback when +count+ is unavailable). The floor binds
      # below the tuning corpus size so small corpora are never over-pruned; the
      # ratio binds above it so recall does not narrow as the corpus grows.
      def relative_cutoff(count, ratio, floor)
        return floor if count.nil? || count.zero?

        [(count * ratio).round, floor].max
      end

      # The anchor row from the CATALOG (urn is uniquely indexed there, so this
      # is one B-tree hit — no scan of the UNINDEXED urn column in the FTS table).
      def load_anchor(urn)
        @catalog[:passages]
          .join(:documents, id: Sequel[:passages][:document_id])
          .where(Sequel[:passages][:urn] => urn, Sequel[:passages][:withdrawn] => false)
          .select(
            Sequel[:passages][:id].as(:passage_id),
            Sequel[:passages][:urn].as(:urn),
            Sequel[:passages][:document_id].as(:document_id),
            Sequel[:passages][:text_search].as(:text_normalized),
            Sequel[:documents][:title].as(:title)
          ).first
      end

      # Probe each distinct gram once; accumulate rarity-weighted score and the
      # matched gram indices per candidate passage. Returns [scores, matched]
      # where scores[pid] is Σ 1/df and matched[pid] the anchor gram indices it
      # hit (for the evidence-span reconstruction).
      def probe_grams(gram_index, anchor_passage_id:)
        scores = Hash.new(0.0)
        matched = Hash.new { |hash, key| hash[key] = [] }

        gram_index.each do |gram, indices|
          rows = fts_probe(gram)
          df = rows.size
          next if df.zero? || df >= @common_gram_df

          weight = 1.0 / df
          rows.each do |row|
            pid = row.fetch(:passage_id)
            next if pid == anchor_passage_id

            scores[pid] += weight * indices.size
            matched[pid].concat(indices)
          end
        end
        [scores, matched]
      end

      # Distinct grams → the anchor positions each occupies (a gram can recur in
      # the anchor; every position counts toward the span reconstruction and the
      # weight, so a repeated shared phrase is stronger evidence). A gram made
      # entirely of +stop_tokens+ is left out (P122-2) — positions stay the
      # ORIGINAL shingle offsets, so evidence spans still rebuild exactly.
      def index_grams(grams, stop_tokens = nil)
        stop = stop_tokens.nil? || stop_tokens.empty? ? nil : stop_tokens.to_set
        positions = {}
        grams.each_with_index do |gram, position|
          next if stop && gram.all? { |token| stop.include?(token) }

          (positions[gram] ||= []) << position
        end
        positions
      end

      # One gram's hit rows. An all-Han gram (the char grain Grams mints for
      # unspaced CJK) ALSO probes the CJK bigram lane (P93-3) when the
      # fulltext carries it: unicode61 indexes an unbroken Han run as ONE
      # token, so the main-lane phrase "學 而 時 習" can only match text
      # whose every char is its own token — the lane answers the substring
      # question the gram actually asks. The lane holds only the
      # cjk_index-flagged sources, so the main lane still runs and the two
      # row sets union (deduped by passage id) — the df is the honest count
      # over both. Bound: the lane's bigrams never bridge two runs, so a
      # gram spanning punctuation matches only unpunctuated witnesses
      # (stated, not hidden — the lane's mint grammar).
      def fts_probe(gram)
        rows = @fulltext[Store::Indexer::TABLE]
               .where(Sequel.lit("passages_fts MATCH ?", phrase(gram)))
               .select(Store::Indexer.fts_passage_id_expression(@fulltext))
               .limit(@common_gram_df)
               .all
        lane = cjk_lane_probe(gram)
        return rows if lane.empty?

        (lane + rows).uniq { |row| row.fetch(:passage_id) }
      end

      def cjk_lane_probe(gram)
        return [] unless cjk_lane? && gram.all? { |token| token.match?(Grams::HAN_CHAR) }

        expression = Store::CjkBigrams.query_expression(gram.join)
        return [] if expression.nil?

        @fulltext[Store::Indexer::CJK_TABLE]
          .where(Sequel.lit("passages_cjk MATCH ?", expression))
          .select(Sequel.lit("rowid").as(:passage_id))
          .limit(@common_gram_df)
          .all
      end

      # Feature-detected once per engine (a fulltext predating the lane, or
      # one built with no cjk-flagged source, degrades to the main lane).
      def cjk_lane?
        return @cjk_lane if defined?(@cjk_lane)

        @cjk_lane = @fulltext.table_exists?(Store::Indexer::CJK_TABLE)
      end

      # An FTS5 phrase: the folded gram tokens space-joined and double-quoted,
      # embedded quotes doubled (the Proximity#phrase discipline).
      def phrase(tokens)
        %("#{tokens.join(' ').gsub('"', '""')}")
      end

      # Group scored candidates to document grain, exclude the anchor's own
      # document, rank by score, and reconstruct evidence spans for the page.
      def assemble(scores, matched, tokens:, anchor_document_id:, lang:, license:, limit:, scope: {},
                   gram_size: GRAM_SIZE, pool: nil)
        return [] if scores.empty?

        top_ids = scores.keys.sort_by { |id| -scores[id] }.first(pool || self.class.candidate_cap(limit))
        rows = candidate_rows(top_ids, lang: lang, license: license, scope: scope)
               .reject { |row| row.fetch(:document_id) == anchor_document_id }

        rows.group_by { |row| row.fetch(:document_id) }
            .map { |_doc, doc_rows| document_hit(doc_rows, scores, matched, tokens, gram_size) }
            .sort_by { |hit| [-hit.score, hit.urn] }
            .first(limit)
      end

      def document_hit(doc_rows, scores, matched, tokens, gram_size)
        best = doc_rows.max_by { |row| scores[row.fetch(:passage_id)] }
        indices = matched[best.fetch(:passage_id)].uniq.sort
        Hit.new(
          urn: best.fetch(:urn), language: best.fetch(:language),
          document_title: best.fetch(:document_title), license_class: best.fetch(:license_class),
          score: scores[best.fetch(:passage_id)].round(4),
          shared_gram_count: indices.size, loci: doc_rows.size,
          evidence: evidence_spans(indices, tokens, gram_size)
        )
      end

      # Merge consecutive matched gram indices back into contiguous anchor token
      # spans — so the evidence reads as the shared PHRASE ("ανδρα μοι εννεπε
      # μουσα πολυτροπον"), not a bag of overlapping 4-grams. Grain-aware join
      # (Grams.join): an all-Han span reads as the run itself.
      def evidence_spans(indices, tokens, gram_size = GRAM_SIZE)
        indices.slice_when { |a, b| b != a + 1 }.map do |run|
          Grams.join(tokens[run.first..(run.last + gram_size - 1)])
        end
      end

      # Candidate passages with the document id/title/license needed for grouping
      # and display, through the shared visibility+filter join (CatalogJoin).
      def candidate_rows(passage_ids, lang:, license:, scope: {})
        visible_passages(lang: lang, license: license, **scope)
          .where(Sequel[:passages][:id] => passage_ids)
          .select(
            Sequel[:passages][:id].as(:passage_id),
            Sequel[:passages][:urn],
            Sequel[:passages][:language],
            Sequel[:documents][:id].as(:document_id),
            Sequel[:documents][:title].as(:document_title),
            license_expr.as(:license_class)
          ).all
      end

      # -- second signal: rare-lemma co-occurrence -----------------------------

      # Passages sharing ≥2 of the anchor's RARE lemmas, rarity-weighted.
      # Empty (one cheap query) unless the anchor carries lemmas.
      #
      # BOTH TIERS, deliberately (P26-4, the P26-0 journaled decision): the
      # echo is a HEURISTIC DISCOVERY signal — candidate parallels the
      # reader judges from the rendered text, never attestation counts — and
      # the silver layer is what gives Greek literature lemma echoes at all
      # (the Perseus editions carry no annotations; their Diorisis second
      # editions do). Silver rows also IMPROVE the rarity estimate: a lemma
      # gold-rare but corpus-common is genuinely undiagnostic, and the df
      # now sees it (test-pinned).
      def lemma_echoes(anchor, lang:, license:, limit:, scope: {})
        rare = rare_anchor_lemmas(anchor)
        return [] if rare.size < 2

        weights = rare.transform_values { |df| 1.0 / df }
        # Under a licence, a lemma layer's rows of another class never echo
        # (LemmaLayers — a row carries its asserting source's licence).
        rows = LemmaLayers.new(catalog: @catalog, fulltext: @fulltext)
                          .screen(@fulltext[Store::Indexer::LEMMA_TABLE], license: license)
                          .where(lemma_folded: rare.keys)
                          .exclude(passage_id: anchor.fetch(:passage_id))
                          .select(:passage_id, :lemma_folded, :lemma_raw)
                          .all
        assemble_echoes(rows, weights, anchor: anchor, lang: lang, license: license, limit: limit,
                                       scope: scope)
      end

      # The anchor's folded lemmas mapped to their global df, keeping only the
      # rare ones (2 ≤ df ≤ RARE_LEMMA_DF): df==1 co-occurs with nothing, common
      # lemmas do not diagnose an echo and would balloon the IN-list probe.
      # The anchor's rows come through the passage_id B-tree
      # (Store::Indexer.lemma_rows_of_passages).
      def rare_anchor_lemmas(anchor)
        folded = Store::Indexer.lemma_rows_of_passages(@fulltext, ids: [anchor.fetch(:passage_id)])
                               .distinct.select_map(:lemma_folded)
        folded.each_with_object({}) do |lemma, acc|
          df = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: lemma).count
          acc[lemma] = df if df.between?(2, @rare_lemma_df)
        end
      end

      def assemble_echoes(rows, weights, anchor:, lang:, license:, limit:, scope: {})
        shared = Hash.new { |hash, key| hash[key] = {} }
        rows.each do |row|
          shared[row.fetch(:passage_id)][row.fetch(:lemma_folded)] = row.fetch(:lemma_raw)
        end
        candidates = shared.select { |_pid, lemmas| lemmas.size >= 2 }
        return [] if candidates.empty?

        rank_echoes(candidates, weights, anchor: anchor, lang: lang, license: license, limit: limit, scope: scope)
      end

      def rank_echoes(candidates, weights, anchor:, lang:, license:, limit:, scope: {})
        rows = candidate_rows(candidates.keys, lang: lang, license: license, scope: scope)
               .reject { |row| row.fetch(:document_id) == anchor.fetch(:document_id) }
        rows.group_by { |row| row.fetch(:document_id) }
            .map { |_doc, doc_rows| echo_hit(doc_rows, candidates, weights) }
            .sort_by { |echo| [-echo.score, echo.urn] }
            .first(limit)
      end

      def echo_hit(doc_rows, candidates, weights)
        best = doc_rows.max_by { |row| candidates[row.fetch(:passage_id)].sum { |folded, _| weights[folded] } }
        lemmas = candidates[best.fetch(:passage_id)]
        LemmaEcho.new(
          urn: best.fetch(:urn), language: best.fetch(:language),
          document_title: best.fetch(:document_title), license_class: best.fetch(:license_class),
          score: lemmas.sum { |folded, _| weights[folded] }.round(4),
          shared_lemmas: lemmas.values.sort
        )
      end
    end
  end
end
