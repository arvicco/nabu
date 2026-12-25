# frozen_string_literal: true

require_relative "../normalize"
require_relative "../adapters/pali_lemma_layer"
require_relative "dpd_form_layer"
require_relative "gretil_lemma_projection"

module Nabu
  module Store
    # Lemma LAYERS — one source's lemmas laid on another source's passages
    # (architecture §5, the lemma index). The first: the lemmatized Pāli
    # canon (pali-canon-lemmas, a module minting no documents) on the held
    # SuttaCentral root text, joined by SuttaCentral's own segment ids.
    #
    # Every passage_lemmas row records the source that asserted it in
    # layer_source_id: NULL for the passage's own annotations (every row the
    # annotation pass writes — byte for byte what it wrote before the
    # column), the layer source's catalog id for a row written here. The
    # licence of a row is therefore its own: a reader that filters or
    # publishes by licence decides by the row's source (Query::LemmaLayers),
    # so a non-commercial layer never rides out as the open passage's.
    #
    # Derived: a pure function of the catalog (the held passages) and the
    # layer's canonical tree — written by the full index rebuild after the
    # annotation pass, and re-laid on a target source's slice whenever a
    # sync refreshes it (the slice delete strips every row of its
    # passages, the layer's included). Nothing is stored outside db/.
    #
    # The layers this index carries are recorded in LAYERS_TABLE (one row
    # per layer source holding rows), so a reader knows in one read whether
    # any row needs screening — the column alone would need a scan.
    module LemmaLayers
      LAYERS_TABLE = :passage_lemma_layers
      COLUMN = :layer_source_id

      # The registered layers: layer slug → the source whose passages it
      # lies on, their urn prefix and language. Explicit, the LemmaKeys
      # pattern — a second layer is a deliberate registration.
      REGISTRY = {
        "pali-canon-lemmas" => { target: "suttacentral", language: "pli" },
        "dpd" => { target: "tipitaka-lk", language: "pli", projection: "DpdFormLayer" }
        "gretil-lemmas" => { target: "gretil", language: "san-Latn", projection: GretilLemmaProjection }
      }.freeze

      Layer = Data.define(:slug, :target, :language, :dir)

      # What one layer's apply did: passages that gained rows, rows written,
      # the segments joined / mismatched (token parity failed — no rows),
      # and the located gold judgments that landed.
      Result = Data.define(:passages, :rows, :mismatched, :gold_items)

      BATCH = 2_000

      module_function

      # The registered layers among +dirs+ ({slug => canonical dir}) whose
      # tree is present.
      def layers_in(dirs)
        dirs.filter_map do |slug, dir|
          spec = REGISTRY[slug] or next
          next unless dir && Dir.exist?(dir) && !Dir.empty?(dir)

          Layer.new(slug: slug, target: spec.fetch(:target), language: spec.fetch(:language), dir: dir.to_s)
        end
      end

      # Every registered layer present under +canonical_dir+.
      def load(canonical_dir)
        layers_in(REGISTRY.keys.to_h { |slug| [slug, File.join(canonical_dir.to_s, slug)] })
      end

      # Whether the live lemma table carries the column (a file built before
      # it lacks it until the next full rebuild).
      def column?(fulltext)
        fulltext.table_exists?(Indexer::LEMMA_TABLE) && fulltext[Indexer::LEMMA_TABLE].columns.include?(COLUMN)
      end

      # The layer source ids holding rows in this index ([] when none, or
      # on a file predating layers).
      def layer_ids(fulltext)
        return [] unless fulltext.table_exists?(LAYERS_TABLE)

        fulltext[LAYERS_TABLE].order(:source_id).select_map(:source_id)
      end

      def create_table(fulltext)
        fulltext.create_table?(LAYERS_TABLE) { Integer :source_id, primary_key: true }
      end

      # Lay every layer of +layers+ on its target's live passages — all of
      # them, or only those of +target_slug+ among +ids+ (a slice refresh:
      # the passage ids whose rows the refresh deleted). Returns
      # { layer slug => Result }. A layer whose source or target has no
      # catalog row is skipped, honestly (nothing to name the rows by).
      def apply!(catalog:, fulltext:, layers:, target_slug: nil, ids: nil, progress: nil)
        # A file built before the column, or a slice refresh that deleted
        # no rows (nothing to lay again — the layer's tree is never read).
        return {} if !column?(fulltext) || (ids && ids.empty?)

        Array(layers).each_with_object({}) do |layer, results|
          next if target_slug && layer.target != target_slug

          source_id = catalog[:sources].where(slug: layer.slug).get(:id)
          target_id = catalog[:sources].where(slug: layer.target).get(:id)
          next if source_id.nil? || target_id.nil?

          progress&.stage("lemma layer: #{layer.slug} on #{layer.target}")
          # A layer registered with its own projection (a module of Store,
          # one file each) answers apply!(catalog:, fulltext:, layer:, …).
          projection = REGISTRY.fetch(layer.slug)[:projection]
          results[layer.slug] =
            if projection
              Store.const_get(projection).apply!(catalog: catalog, fulltext: fulltext, layer: layer,
                                                 source_id: source_id, target_id: target_id, ids: ids,
                                                 progress: progress)
            else
              apply_layer!(catalog, fulltext, layer, source_id, target_id, ids)
            end
          # A registry row's own projection (its own file), else the Pāli one.
          projection = REGISTRY.dig(layer.slug, :projection)
          results[layer.slug] = if projection
                                  projection.apply_layer!(catalog, fulltext, layer, source_id, target_id, ids)
                                else
                                  apply_layer!(catalog, fulltext, layer, source_id, target_id, ids)
                                end
        end
      end

      # Insert layer rows (each carrying its COLUMN) and record their layer
      # sources. Tables built before the tokens column take them without it.
      def insert_rows!(fulltext, rows)
        return 0 if rows.empty?

        create_table(fulltext)
        rows.each { |row| row.delete(:tokens) } unless Indexer.lemma_tokens_column?(fulltext)
        rows.each_slice(BATCH) { |slice| fulltext[Indexer::LEMMA_TABLE].multi_insert(slice) }
        rows.map { |row| row.fetch(COLUMN) }.uniq.each do |id|
          fulltext[LAYERS_TABLE].insert_conflict(:ignore).insert(source_id: id)
        end
        rows.size
      end

      # -- the Pāli projection ---------------------------------------------

      def apply_layer!(catalog, fulltext, layer, source_id, target_id, ids)
        held = held_passages(catalog, layer, target_id, ids)
        reader = Adapters::PaliLemmaLayer.new(layer.dir)
        gold = reader.gold
        counts = Hash.new(0)
        pending = []
        # One fold per distinct headword (153,715 of them over 2.85M tokens).
        fold = Hash.new { |memo, lemma| memo[lemma] = LemmaKeys.fold(lemma, language: layer.language) }
        reader.each_segment do |segment|
          passage = held[segment.id] or next
          alignment = reader.align(segment, passage.fetch(:text), gold_items: {})
          next counts[:mismatched] += 1 unless alignment.status == :aligned

          rows = segment_rows(alignment.tokens, segment.tokens, gold.for(segment.id), passage,
                              language: layer.language, source_id: source_id, counts: counts, fold: fold)
          next if rows.empty?

          counts[:passages] += 1
          pending.concat(rows)
          counts[:rows] += insert_rows!(fulltext, pending.slice!(0..)) if pending.size >= BATCH
        end
        counts[:rows] += insert_rows!(fulltext, pending)
        Result.new(passages: counts[:passages], rows: counts[:rows], mismatched: counts[:mismatched],
                   gold_items: counts[:gold_items])
      end

      # { segment id => { id:, text: } } — the target's live passages in the
      # layer's language (only +ids+ when given).
      def held_passages(catalog, layer, target_id, ids)
        prefix = "urn:nabu:#{layer.target}:"
        wanted = ids&.to_set
        catalog[:passages]
          .join(:documents, id: Sequel[:passages][:document_id])
          .where(Sequel[:documents][:source_id] => target_id, Sequel[:passages][:language] => layer.language,
                 Sequel[:passages][:withdrawn] => false, Sequel[:documents][:withdrawn] => false)
          .select(Sequel[:passages][:id], Sequel[:passages][:urn], Sequel[:passages][:text])
          .each_with_object({}) do |row, held|
            next if wanted && !wanted.include?(row.fetch(:id))
            next unless row.fetch(:urn).start_with?(prefix)

            held[row.fetch(:urn).delete_prefix(prefix)] = { id: row.fetch(:id), text: row.fetch(:text) }
          end
      end

      # One passage's rows: one per folded lemma its tokens assert. Per
      # token: DPD's editor's headwords (the located gold judgments) are
      # gold and REPLACE the automatic lemma of what they judge — the whole
      # token, or the one sandhi component a judgment names (comp_idx);
      # every other automatic lemma — the token's own and each component's
      # — is silver. A lemma asserted gold anywhere in the passage is a gold
      # row (the row's grain is the passage). Surface forms are the HELD
      # words; +tokens+ counts each asserting token once.
      def segment_rows(aligned, raw_tokens, gold_items, passage, language:, source_id:, counts:, fold:)
        grouped = {}
        aligned.each_with_index do |token, index|
          judged = gold_items.fetch(index, [])
          counts[:gold_items] += judged.size
          token_assertions(raw_tokens.fetch(index), judged).uniq.each do |lemma, tier|
            folded = fold[lemma]
            next if folded.empty?

            entry = grouped[folded] ||= { raw: lemma, forms: [], tier: tier, tokens: Set.new }
            if tier == Indexer::GOLD_TIER && entry[:tier] != tier
              entry[:tier] = tier
              entry[:raw] = lemma
            end
            entry[:forms] << token["form"] unless entry[:forms].include?(token["form"])
            entry[:tokens] << index
          end
        end
        grouped.map do |folded, entry|
          { lemma_folded: folded, lemma_raw: entry[:raw], passage_id: passage.fetch(:id), language: language,
            surface_forms: entry[:forms].join(", "), tier: entry[:tier], tokens: entry[:tokens].size,
            COLUMN => source_id }
        end
      end

      # [[lemma, tier], …] for one upstream token and its gold judgments.
      def token_assertions(token, judged)
        whole = judged.select { |item| item.component.nil? }.map(&:lemma)
        parts = judged.reject { |item| item.component.nil? }.group_by(&:component)
        out = whole.map { |lemma| [lemma, Indexer::GOLD_TIER] }
        out << [token["lemma"], SilverLemmaIndexer::TIER] if whole.empty? && token["lemma"]
        Array(token["components"]).each_with_index do |part, index|
          if parts.key?(index)
            parts[index].each { |item| out << [item.lemma, Indexer::GOLD_TIER] }
          elsif part["lemma"]
            out << [part["lemma"], SilverLemmaIndexer::TIER]
          end
        end
        out.reject { |lemma, _| lemma.to_s.strip.empty? }
      end

      private_class_method :apply_layer!, :held_passages, :segment_rows, :token_assertions
    end
  end
end
