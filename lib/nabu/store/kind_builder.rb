# frozen_string_literal: true

require "json"

require_relative "timeline_builder/tlg_concordance_dates"

module Nabu
  module Store
    # The kind-axis projection (P99-2, owner-ruled 2026-09-13): a derived pass beside
    # FacetBuilder that reads each ruled source's mapped facet rows (or
    # applies its whole-source source_kind declaration), normalizes them
    # through Nabu::Kinds (§4b: strip, split, exact → prefix → range),
    # and writes facet="kind" rows into document_facets — value = the
    # class path, raw = the upstream value verbatim (the honesty
    # invariant: the upstream claim is never altered; the source facet
    # rows stay untouched beside these).
    #
    # Derivable by construction: kind rows are f(document_facets +
    # config), themselves f(canonical) — drop-and-reproject lifecycle,
    # rebuilt after FacetBuilder (which re-mints the input rows) and
    # refreshed per source after every sync (the P47-r3 lesson: no lane
    # may lag a sync). +kinds+ nil = the lane-off posture (a clone
    # without the config files) — zero rows, never an error.
    module KindBuilder
      FACET = "kind"
      INSERT_SLICE = 2_000
      # The open-vocabulary census rows (vocabulary: open) ride kind_stats
      # beside the class heads under this prefix — `uncovered:<raw>` per
      # uncovered value (distinct docs carrying it) and the bare
      # `uncovered:` per-source total (distinct docs carrying any). No
      # class name carries a colon, so the prefix can never shadow a head;
      # Query::KindCensus, the table's one reader, keeps them apart.
      UNCOVERED_PREFIX = "uncovered:"

      Summary = Data.define(:documents, :rows)

      module_function

      # The kind rows and the census replaced in one transaction
      # (BuilderWrite): a projection that comes out empty where the last
      # build held kind rows leaves them and fails. +kinds+ nil is the
      # lane-off posture (no config files): no kind rows is then the
      # declared answer, so an empty result is legitimate there.
      def rebuild!(catalog:, kinds:, progress: nil, canonical_dir: nil)
        documents = 0
        rows = 0
        BuilderWrite.replace!(catalog, builder: "kind axis", rows: -> { catalog[:document_facets].where(facet: FACET) },
                                       allow_empty: kinds.nil?) do
          catalog[:document_facets].where(facet: FACET).delete
          catalog[:kind_stats].delete if catalog.table_exists?(:kind_stats)
          kinds&.sources&.each do |slug|
            slug_docs, slug_rows = project_source(catalog, kinds, slug, canonical_dir)
            documents += slug_docs
            rows += slug_rows
            progress&.load_tick(documents, 0)
          end
        end
        Summary.new(documents: documents, rows: rows)
      end

      # Drop and re-project ONE source's kind rows (SyncRunner's
      # post-load seam). Returns the row count; an unruled slug just
      # clears any stale rows and reports zero.
      def refresh_source!(catalog:, kinds:, slug:, canonical_dir: nil)
        count = refresh_one(catalog, kinds, slug, canonical_dir)
        # A witness of the tlg-concordance walk re-derives its targets too:
        # their kind IS the witness's genre (no lane lags a sync); so does
        # every source whose kind is the genre of its linked CDLI record.
        (concordance_targets(kinds, slug) + related_targets(kinds, slug)).each do |target|
          refresh_one(catalog, kinds, target, canonical_dir)
        end
        count
      end

      def concordance_targets(kinds, slug)
        return [] if kinds.nil? || !TLG_WITNESSES.include?(slug)

        kinds.sources.select { |target| kinds.walk_for(target) == "tlg-concordance" }
      end

      def related_targets(kinds, slug)
        return [] if kinds.nil? || slug != CDLI_SLUG

        kinds.sources.select { |target| kinds.walk_for(target) == "cdli-related" }
      end

      def refresh_one(catalog, kinds, slug, canonical_dir)
        source_id = catalog[:sources].where(slug: slug).get(:id)
        doc_ids = catalog[:documents].where(source_id: source_id).select(:id)
        catalog[:document_facets].where(facet: FACET, document_id: doc_ids).delete
        catalog[:kind_stats].where(source_id: source_id).delete if source_id && catalog.table_exists?(:kind_stats)
        return 0 if kinds.nil? || !kinds.sources.include?(slug)

        project_source(catalog, kinds, slug, canonical_dir).last
      end

      def project_source(catalog, kinds, slug, canonical_dir = nil)
        source_id = catalog[:sources].where(slug: slug).get(:id)
        return [0, 0] if source_id.nil?

        uncovered = Hash.new { |hash, key| hash[key] = {} }
        rows = if kinds.source_kind(slug)
                 declaration_rows(catalog, kinds, slug, source_id)
               elsif kinds.metadata_for(slug)
                 metadata_rows(catalog, kinds, slug, source_id, uncovered)
               elsif kinds.walk_for(slug)
                 walk_rows(catalog, kinds, slug, canonical_dir, uncovered)
               else
                 mapped_rows(catalog, kinds, slug, source_id, uncovered)
               end
        rows.each_slice(INSERT_SLICE) { |slice| catalog[:document_facets].multi_insert(slice) }
        write_stats(catalog, source_id, rows, uncovered)
        [rows.map { |row| row[:document_id] }.uniq.size, rows.size]
      end

      # The precompiled census (migration 032): per (source, head)
      # distinct docs + one NULL-head total row per source, aggregated
      # from the rows just projected — so `nabu kind census` never
      # groups the millions (the desk-commands law). An open vocabulary's
      # uncovered values (+uncovered+: raw => {document_id => true}) land
      # beside them as UNCOVERED_PREFIX rows.
      def write_stats(catalog, source_id, rows, uncovered = {})
        return unless catalog.table_exists?(:kind_stats)

        heads = Hash.new { |hash, key| hash[key] = {} }
        total = {}
        rows.each do |row|
          heads[row[:value].split("/", 2).first][row[:document_id]] = true
          total[row[:document_id]] = true
        end
        stats = heads.map { |head, docs| { source_id: source_id, head: head, documents: docs.size } }
        stats << { source_id: source_id, head: nil, documents: total.size } unless total.empty?
        stats.concat(uncovered_stats(source_id, uncovered))
        stats.each_slice(INSERT_SLICE) { |slice| catalog[:kind_stats].multi_insert(slice) }
      end

      def uncovered_stats(source_id, uncovered)
        return [] if uncovered.empty?

        carrying = {}
        stats = uncovered.map do |raw, docs|
          carrying.merge!(docs)
          { source_id: source_id, head: "#{UNCOVERED_PREFIX}#{raw}", documents: docs.size }
        end
        stats << { source_id: source_id, head: UNCOVERED_PREFIX, documents: carrying.size }
      end

      # One value through Kinds#fold: the class paths to mint, with any
      # open-vocabulary uncovered fragments tallied per document.
      def fold_paths(kinds, slug, value, document_id, uncovered)
        fold = kinds.fold(slug, value)
        fold.uncovered.each { |raw| uncovered[raw][document_id] = true }
        fold.paths
      end

      # source_kind: one row per live document — the whole-source claim
      # (okhc's dynastic histories). raw stays nil: a declaration, not
      # an upstream value.
      def declaration_rows(catalog, kinds, slug, source_id)
        path = kinds.source_kind(slug)
        catalog[:documents]
          .where(source_id: source_id, withdrawn: false)
          .select_map(:id)
          .map { |id| { document_id: id, facet: FACET, value: path, raw: nil } }
      end

      # Metadata-mapped (P100-1): the declared metadata_json fields read
      # per live document — an ARRAY value takes its FIRST element (a
      # category path is a hierarchy, not a multi-label), each declared
      # field maps independently, a document without the field
      # contributes nothing (absence, never "unmapped"). metadata_json
      # is our own canonical_json output, so a parse failure is real
      # corruption and honestly raises (the FacetBuilder stance).
      def metadata_rows(catalog, kinds, slug, source_id, uncovered)
        fields = kinds.metadata_for(slug)
        rows = []
        seen = Hash.new { |hash, key| hash[key] = {} }
        catalog[:documents]
          .where(source_id: source_id, withdrawn: false)
          .exclude(metadata_json: nil)
          .select_map(%i[id metadata_json]).each do |document_id, json|
            parsed = JSON.parse(json)
            fields.each do |field|
              value = parsed[field]
              value = value.first if value.is_a?(Array)
              next if value.nil? || value.to_s.empty?

              fold_paths(kinds, slug, value.to_s, document_id, uncovered).each do |path|
                next if seen[document_id].key?(path)

                seen[document_id][path] = true
                rows << { document_id: document_id, facet: FACET, value: path, raw: value.to_s }
              end
            end
          end
        rows
      end

      # Canonical-tree walkers (P100-3): sidecar files no facet or
      # metadata field carries. Without canonical_dir the walk skips to
      # zero rows honestly (a caller that cannot name the corpus root).
      def walk_rows(catalog, kinds, slug, canonical_dir, uncovered)
        return [] if canonical_dir.nil? && CANONICAL_WALKERS.include?(kinds.walk_for(slug))

        case kinds.walk_for(slug)
        when "hgv-keywords" then hgv_keyword_rows(catalog, kinds, slug, canonical_dir, uncovered)
        when "kr-subclass" then kr_subclass_rows(catalog, kinds, slug, canonical_dir, uncovered)
        when "tlg-concordance" then tlg_concordance_rows(catalog, kinds, slug)
        when "document-title" then title_rows(catalog, kinds, slug, uncovered)
        when "cdli-related" then cdli_related_rows(catalog, kinds, slug)
        else []
        end
      end

      # The cdli-related walk (catalog-only): each live document's metadata
      # "related" CDLI urns (urn:nabu:cdli:p…) → the genre each live CDLI
      # record carries (the facet, or the metadata field, CDLI's own rule
      # reads), folded through CDLI's rule. For a source whose tablets carry
      # no genre but link their CDLI record (mtaac). An unmapped value or no
      # held record mints nothing (a derived claim never mints unmapped
      # noise). raw = "cdli <p-number>: <value>".
      CDLI_SLUG = "cdli"
      CDLI_URN_PREFIX = "urn:nabu:cdli:"

      def cdli_related_rows(catalog, kinds, slug)
        links = related_cdli_links(catalog, slug)
        return [] if links.empty?

        genres = cdli_genres(catalog, kinds, links.values.flatten.uniq)
        seen = Hash.new { |hash, key| hash[key] = {} }
        links.flat_map do |document_id, urns|
          urns.flat_map do |urn|
            (genres[urn] || []).flat_map do |value|
              raw = "cdli #{urn.delete_prefix(CDLI_URN_PREFIX)}: #{value}"
              (kinds.normalize(CDLI_SLUG, value) - [Nabu::Kinds::UNMAPPED]).filter_map do |path|
                next if seen[document_id].key?(path)

                seen[document_id][path] = true
                { document_id: document_id, facet: FACET, value: path, raw: raw }
              end
            end
          end
        end
      end

      # {document id => [linked CDLI urns]} over +slug+'s live documents.
      def related_cdli_links(catalog, slug)
        live_documents(catalog, slug).exclude(metadata_json: nil).select_map(%i[id metadata_json])
                                     .each_with_object({}) do |(document_id, json), links|
          urns = Array(JSON.parse(json)["related"]).grep(String).select { |urn| urn.start_with?(CDLI_URN_PREFIX) }
          links[document_id] = urns unless urns.empty?
        end
      end

      # {CDLI urn => [genre values]} for the live CDLI records among +urns+,
      # read where CDLI's own kind rule reads them; {} without a CDLI rule.
      def cdli_genres(catalog, kinds, urns)
        rule = kinds.rule_for(CDLI_SLUG)
        return {} if rule.nil?

        records = catalog[:documents].where(urn: urns, withdrawn: false)
        if rule.facet
          ids = records.select_hash(:id, :urn)
          catalog[:document_facets].where(facet: rule.facet, document_id: ids.keys)
                                   .select_map(%i[document_id value])
                                   .each_with_object({}) { |(id, value), genres| (genres[ids[id]] ||= []) << value }
        elsif rule.metadata
          records.select_map(%i[urn metadata_json]).each_with_object({}) do |(urn, json), genres|
            value = JSON.parse(json.to_s.empty? ? "{}" : json)[rule.metadata.first]
            genres[urn] = [value.to_s] unless value.to_s.empty?
          end
        else
          {}
        end
      end

      CANONICAL_WALKERS = %w[hgv-keywords kr-subclass].freeze

      # The tlg-concordance walk (catalog-only): the TLG concordance
      # timeline lane's witnesses, in its precedence order, each with the
      # urn pattern that yields its tlgNNNN.tlgNNN key.
      TLG = TimelineBuilder::TlgConcordanceDates
      TLG_WITNESSES = TLG::WITNESSES
      TLG_WITNESS_URNS = { "glaux" => TLG::GLAUX_URN, "diorisis" => TLG::DIORISIS_URN,
                           "cllg-freed" => TLG::CLLG_URN }.freeze

      # Every live document of +slug+ whose CTS urn carries a TLG
      # author.work id takes the genre a witness corpus records for that
      # work, folded through the WITNESS's own kind rule: glaux first, then
      # diorisis, then cllg-freed (the timeline lane's order), the first
      # witness whose value folds to a class answering. An unmapped witness
      # value falls through, and no witness means no row (a derived claim
      # never mints unmapped noise). Translations take the work's kind like
      # the original. raw = "<witness> <key>: <value>".
      def tlg_concordance_rows(catalog, kinds, slug)
        genres = TLG_WITNESSES.to_h { |witness| [witness, witness_genres(catalog, kinds, witness)] }
        live_documents(catalog, slug).select_map(%i[id urn]).flat_map do |document_id, urn|
          match = TLG::TARGET_URN.match(urn) or next []

          concordance_kind_rows(kinds, genres, "#{match[1]}.#{match[2]}", document_id)
        end
      end

      def live_documents(catalog, slug)
        catalog[:documents].where(source_id: catalog[:sources].where(slug: slug).select(:id), withdrawn: false)
      end

      def concordance_kind_rows(kinds, genres, key, document_id)
        TLG_WITNESSES.each do |witness|
          (genres[witness][key] || []).each do |value|
            paths = kinds.normalize(witness, value) - [Nabu::Kinds::UNMAPPED]
            next if paths.empty?

            raw = "#{witness} #{key}: #{value}"
            return paths.map { |path| { document_id: document_id, facet: FACET, value: path, raw: raw } }
          end
        end
        []
      end

      # {tlgNNNN.tlgNNN => [genre values]} for one witness: the field its
      # own kind rule reads (its metadata field or facet name) off each
      # live document's metadata_json. A witness without a rule answers {}.
      def witness_genres(catalog, kinds, witness)
        rule = kinds.rule_for(witness)
        field = rule && (rule.metadata&.first || rule.facet)
        return {} if field.nil?

        pattern = TLG_WITNESS_URNS.fetch(witness)
        genres = {}
        live_documents(catalog, witness).select_map(%i[urn metadata_json]).each do |urn, json|
          match = pattern.match(urn) or next
          value = JSON.parse(json.to_s.empty? ? "{}" : json)[field].to_s
          next if value.empty?

          values = (genres["tlg#{match[1]}.tlg#{match[2]}"] ||= [])
          values << value unless values.include?(value)
        end
        genres
      end

      # The document-title walk (catalog-only): for a source whose title IS
      # its genre label (Corpus Corporum's "Epistola ad ...", "Vita S. ..."),
      # each live document's title folds through the rule; raw = the title.
      def title_rows(catalog, kinds, slug, uncovered)
        live_documents(catalog, slug).exclude(title: nil).select_map(%i[id title]).flat_map do |document_id, title|
          fold_paths(kinds, slug, title, document_id, uncovered).uniq.map do |path|
            { document_id: document_id, facet: FACET, value: path, raw: title }
          end
        end
      end

      # The papyri HGV text types (the TimelineBuilder walk precedent):
      # each HGV_meta_EpiDoc record's LEADING `<keywords scheme="hgv">`
      # term is the text type (later terms are subjects, never read for
      # kind — the papyri adapter mines their "X an Y" sender/addressee
      # parties into document metadata at parse),
      # joined ddb-hybrid → urn → document like the timeline lane.
      def hgv_keyword_rows(catalog, kinds, slug, canonical_dir, uncovered)
        hgv_dir = File.join(canonical_dir, TimelineBuilder::HGV_SLUG, TimelineBuilder::HGV_SUBDIR)
        return [] unless Dir.exist?(hgv_dir)

        ddbdp = catalog[:documents]
                .where(Sequel.like(:urn, "#{TimelineBuilder::DDBDP_PREFIX}%"))
                .where(withdrawn: false)
                .select_hash(:urn, :id)
        rows = []
        seen = Hash.new { |hash, key| hash[key] = {} }
        Dir.glob(File.join(hgv_dir, "**", "*.xml")).each do |path|
          hybrid, term = hgv_leading_term(File.read(path))
          next if hybrid.nil? || term.nil?

          document_id = ddbdp["#{TimelineBuilder::DDBDP_PREFIX}#{hybrid.tr(';', ':')}"] or next
          fold_paths(kinds, slug, term, document_id, uncovered).each do |kind_path|
            next if seen[document_id].key?(kind_path)

            seen[document_id][kind_path] = true
            rows << { document_id: document_id, facet: FACET, value: kind_path, raw: term }
          end
        end
        rows
      end

      def hgv_leading_term(xml)
        doc = Nokogiri::XML(xml)
        doc.remove_namespaces!
        hybrid = doc.at_xpath("//idno[@type='ddb-hybrid']")&.text&.strip
        term = doc.at_xpath("//keywords[@scheme='hgv']/term")&.text&.strip
        [hybrid, (term unless term.to_s.empty?)]
      end

      # The kanripo KR-Catalog subclass walk (P104-1): the KR id's 4-char
      # prefix IS the catalog's 部類 subclass (KR1a0002 → KR1a 易類), so
      # each held document's urn already names its fine genre — the walk
      # reads only the subclass LABELS from canonical (the KR-Catalog/KR
      # per-subclass header lines) and feeds "KR1a 易類" through the
      # prefix map, raw keeping code + upstream label together. A label
      # the frozen catalog lacks feeds the bare code (the class-prefix
      # fallback rules still fold it); no KR-Catalog on disk = zero rows,
      # honestly.
      KR_URN_PREFIX = "urn:nabu:kanripo:"
      KR_CATALOG_DIR = File.join("kanripo", "KR-Catalog", "KR").freeze
      KR_SUBCLASS_HEADER = /^\*\*\s+(KR\d[a-z])\s+\S+\s+(\S+)/

      def kr_subclass_rows(catalog, kinds, slug, canonical_dir, uncovered)
        labels = kr_subclass_labels(File.join(canonical_dir, KR_CATALOG_DIR))
        return [] if labels.nil?

        rows = []
        seen = Hash.new { |hash, key| hash[key] = {} }
        catalog[:documents]
          .where(Sequel.like(:urn, "#{KR_URN_PREFIX}%"))
          .where(withdrawn: false)
          .select_map(%i[id urn]).each do |document_id, urn|
            subclass = urn.delete_prefix(KR_URN_PREFIX)[0, 4]
            value = labels[subclass] ? "#{subclass} #{labels[subclass]}" : subclass
            fold_paths(kinds, slug, value, document_id, uncovered).each do |path|
              next if seen[document_id].key?(path)

              seen[document_id][path] = true
              rows << { document_id: document_id, facet: FACET, value: path, raw: value }
            end
          end
        rows
      end

      # {subclass code => 部類 label} from the per-subclass catalog files'
      # own header lines ("** KR1a ZB1a 易類"), or nil when the catalog
      # tree is absent.
      def kr_subclass_labels(dir)
        return nil unless Dir.exist?(dir)

        Dir.glob(File.join(dir, "KR?[a-z].txt")).each_with_object({}) do |path, labels|
          File.foreach(path) do |line|
            match = KR_SUBCLASS_HEADER.match(line) or next

            labels[match[1]] = match[2]
            break
          end
        end
      end

      # Facet-mapped: each (document, value) of the source's declared
      # facet normalizes to 0..n class paths, deduped per document.
      def mapped_rows(catalog, kinds, slug, source_id, uncovered)
        facet = kinds.facet_for(slug)
        seen = Hash.new { |hash, key| hash[key] = {} }
        rows = []
        catalog[:document_facets]
          .where(facet: facet)
          .where(document_id: catalog[:documents].where(source_id: source_id).select(:id))
          .select_map(%i[document_id value]).each do |document_id, value|
            fold_paths(kinds, slug, value, document_id, uncovered).each do |path|
              next if seen[document_id].key?(path)

              seen[document_id][path] = true
              rows << { document_id: document_id, facet: FACET, value: path, raw: value }
            end
          end
        rows
      end
    end
  end
end
