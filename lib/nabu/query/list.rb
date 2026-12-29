# frozen_string_literal: true

require "json"

require_relative "../lemma_keys"
require_relative "../normalize"
require_relative "../timeline"
require_relative "../store/loan_index"
require_relative "../store/source_stats"
require_relative "catalog_join"
require_relative "dictionary_language"
require_relative "gloss_mend"
require_relative "language_aliases"
require_relative "language_kin"
require_relative "shelf_names"

module Nabu
  module Query
    # `nabu list` (P22-1): the WHAT-IS-HELD read surface — the shelf census
    # (one row per source), one source's info/stats card, and the bounded
    # document/entry/collection enumerations. The sync-state sibling is
    # `nabu status` (StatusReport); this class never touches the registry or
    # the ledger — it reads only the catalog it is given (the query-object
    # contract: datasets injected, READ-only, no connections of its own).
    #
    # == Counting semantics (the status precedent)
    #
    # "Live" counts exclude withdrawn rows (a withdrawn document's passages
    # are not held content), exactly as StatusReport counts them; withdrawn
    # and retired-upstream counts are carried SEPARATELY so the stewardship
    # story stays visible (`--withdrawn` is the lens onto them). License mix
    # is the effective class per live document (override coalesced over the
    # source class — CatalogJoin's rule); a source with no live documents
    # reads as its declared class.
    #
    # == Collections (the urn-segment census)
    #
    # A manifest-collection shelf mints urns of the shape
    # urn:nabu:<slug>:<collection>:<rest> (local-library, architecture §16).
    # #collections censuses exactly that shape mechanically — a live document
    # urn under urn:nabu:<slug>: whose remainder still carries ≥ 2 segments
    # contributes its first segment — so any nabu-urn source with nested
    # segments reads honestly (ddbdp's series would census as collections),
    # and CTS shelves miss honestly (nil).
    class List
      # A caller-fixable problem (unknown source slug): the CLI turns the
      # message into a clean stderr line + exit 1 (the Random::Error pattern).
      class Error < Nabu::Error; end

      include CatalogJoin # license_expr + timeline_exists (the shared join rules)

      # One census row (`nabu list`). +languages+ is the sorted union of live
      # passage languages and dictionary languages; +license_classes+ the
      # sorted effective-class mix.
      # P105-5a: +notes+ (urn_notes rows, the owner-notes shelf) and
      # +lemma_rows+ (tier-silver passage_lemmas, the lemma shelf) keep the
      # two non-document local shelves from censusing as "empty".
      # +dictionaries+ (the dicts/entries pair, docs/pass's twin) counts the
      # source's dictionaries; +pin+ is the catalog's last_sync_sha — the
      # honest generic descriptor for a kind: module row, which holds no
      # catalog content by invariant (Nabu::ModuleCensus.summary).
      CensusRow = Data.define(:slug, :docs, :passages, :entries, :languages,
                              :license_classes, :withdrawn, :retired, :dossiers,
                              :notes, :lemma_rows, :dictionaries, :pin) do
        def initialize(dossiers: 0, notes: 0, lemma_rows: 0, dictionaries: 0, pin: nil, **rest) = super
      end

      # One source's card (`nabu list SOURCE`). +languages+ maps language →
      # live passage count; +dictionaries+ lists DictionaryRow values;
      # +dated+ is a Dated (or nil when no timeline rows); +facets+ FacetRow
      # values ([] when none); +collections+ {collection => doc count} or nil.
      Card = Data.define(:slug, :name, :adapter_class, :enabled, :license_text, :license_classes,
                         :docs, :passages, :entries, :withdrawn, :retired,
                         :languages, :dictionaries, :dated, :facets, :collections,
                         :dossiers, :record_kinds, :description, :pin) do
        def initialize(dossiers: 0, record_kinds: {}, description: nil, pin: nil, **rest) = super
      end
      Dated = Data.define(:docs, :min, :max)
      FacetRow = Data.define(:facet, :values, :docs)
      DictionaryRow = Data.define(:slug, :title, :language, :entries)
      # The loans facet's two grains (P34-2): one census row per loan-origin
      # code, and one enumeration row per loan-bearing document.
      LoanRow = Data.define(:code, :docs, :passages, :tokens)
      LoanDocRow = Data.define(:urn, :title, :language, :tokens, :passages)
      # The loan rows a census reads, with their column expressions — the
      # posting's or the in-place join's (#loan_rows).
      LoanRows = Data.define(:dataset, :code, :key, :document, :passage, :tokens)

      # One enumeration page: the rows shown plus the HONEST total, so the
      # renderer can say "… N more — raise --limit".
      Page = Data.define(:rows, :total)
      DocRow = Data.define(:urn, :title, :language, :license_class, :withdrawn, :retired)
      # The dossier shelf's enumeration grain (language records, not documents).
      DossierRow = Data.define(:code, :name, :family)
      # +kin+ is nil for an entry of the language asked for (or when none
      # was named), else the label of the kin shelf it stands on
      # (LanguageKin::Kin#note).
      EntryRow = Data.define(:headword, :gloss, :dictionary_slug, :language, :kin) do
        def initialize(kin: nil, **) = super
      end

      # One century of the chronological census (`list --by-date`, P81-1):
      # signed index (the sort key), human label, document count, and the
      # per-source breakdown [[slug, docs]…] count-descending. +live+ is
      # true when the census was tallied from the axis rows because the
      # precompiled date_census rollup is not built (the slow path).
      DateBucket = Data.define(:index, :label, :documents, :sources)
      DateCensus = Data.define(:buckets, :dated_documents, :total_documents, :multi_century, :live)

      # One line of the grouped source map (`nabu list --sources`, P28-4).
      # +enabled+ is the CATALOG's flag — the CLI overrides it with the
      # registry's for registered slugs (P23-3b, registry authoritative).
      SourceLine = Data.define(:slug, :enabled, :description)

      REFERENCE_GROUP = "Reference & dictionaries"
      LOCAL_GROUP = "Your shelves"
      OTHER_GROUP = "Other"
      # The FIXED curated header order of the map (P28-4, journaled in the
      # backlog): unknown derived family labels append before Other; groups
      # with no sources are simply absent.
      GROUP_ORDER = ["Greek & Latin", "Biblical & Near Eastern", "Slavic", "Celtic",
                     "Indic & Iranian", "Egyptian & Coptic", "Germanic & Old English",
                     REFERENCE_GROUP, LOCAL_GROUP, OTHER_GROUP].freeze
      # Family-lane prose → curated header, FIRST match wins. The lanes are
      # free prose ("South Slavic", "Italic < Indo-European"), so this is a
      # keyword net, ordered so the specific fires before the general
      # (Egyptian before the Semitic net: "Egyptian < Afro-Asiatic" is not
      # Near Eastern by the Semitic keyword).
      FAMILY_GROUPS = [
        [/slavic/i, "Slavic"],
        [/hellenic|greek|italic|latin/i, "Greek & Latin"],
        [/celtic|goidelic|brittonic|brythonic|gaulish/i, "Celtic"],
        # indo-iran covers both spellings in the wild: the dossiers'
        # "Indo-Iranian" and IE-CoR's clade "Indo-Iranic".
        [/indo-iran|indo-aryan|\bindic\b|iranian/i, "Indic & Iranian"],
        [/egyptian|coptic/i, "Egyptian & Coptic"],
        [/germanic|anglic/i, "Germanic & Old English"],
        [/semitic|canaanite|aramaic|akkadian|sumerian|hebrew|ugaritic/i, "Biblical & Near Eastern"]
      ].freeze
      # Family lanes that name no family (the dossiers' own words): never
      # a heading. An isolate or an unclassified language goes under its
      # region's heading when its name places it (ANCIENT_NEAR_EAST), else
      # under a worded heading; "n/a" (a code for several languages) is no
      # family evidence.
      NO_FAMILY = { "language isolate" => "Language isolates", "isolate" => "Language isolates",
                    "unclassified" => "Unclassified languages", "n/a" => nil }.freeze
      # The ancient Near East's isolates and small families, by name.
      ANCIENT_NEAR_EAST = /sumerian|elamite|hattic|hurrian|urartian|kassite|gutian/i
      # The local shelves (architecture §16 content grains :language /
      # :source / :notes + the library) — always "Your shelves".
      # const: the sanctioned local-shelf gateways — a new shelf is a code
      # change (architecture §16), not corpus growth
      LOCAL_SHELF_ADAPTERS = %w[Nabu::Adapters::LocalLanguage Nabu::Adapters::LocalSource
                                Nabu::Adapters::LocalNotes Nabu::Adapters::LocalLibrary].freeze

      DEFAULT_LIMIT = 50
      # The language-dossier shelf holds language_records, not documents —
      # detected from the catalog itself (adapter_class), never the registry
      # (the query-object contract). Live gap 2026-07-15: 199 dossiers
      # rendered as "empty".
      LANGUAGE_ADAPTER = "Nabu::Adapters::LocalLanguage"
      # Its P24-0 twin: the source-dossier shelf holds source_records.
      SOURCE_ADAPTER = "Nabu::Adapters::LocalSource"
      # The two shelves whose holdings live outside documents/entries/
      # dossiers (P105-5a): owner notes (urn_notes) and the silver lemma
      # lane (fulltext passage_lemmas, tier "silver").
      NOTES_ADAPTER = "Nabu::Adapters::LocalNotes"
      LEMMAS_ADAPTER = "Nabu::Adapters::LocalLemmas"

      # +fulltext+ is optional (the lemma shelf's holdings live there);
      # without it the lemma-row count degrades to 0, honestly.
      def initialize(catalog:, fulltext: nil)
        @catalog = catalog
        @fulltext = fulltext
      end

      # The content census: one CensusRow per catalog source, slug order.
      def census
        docs = doc_counts
        passages = passage_counts
        entries = entry_counts
        dicts = dictionary_counts
        langs = census_languages
        licenses = license_mix
        @catalog[:sources].order(:slug).select(:id, :slug, :license_class, :adapter_class, :last_sync_sha)
                          .all.map do |source|
          id = source.fetch(:id)
          doc = docs.fetch(id, { docs: 0, withdrawn: 0, retired: 0 })
          CensusRow.new(
            slug: source.fetch(:slug), docs: doc.fetch(:docs), passages: passages.fetch(id, 0),
            entries: entries.fetch(id, 0), dictionaries: dicts.fetch(id, 0), pin: source.fetch(:last_sync_sha),
            dossiers: shelf_dossier_count(source),
            notes: notes_shelf_count(source),
            lemma_rows: lemma_shelf_count(source),
            languages: ((langs[id] || []) + dictionary_languages(id)).uniq.sort,
            license_classes: licenses.fetch(id, [source.fetch(:license_class)]).sort,
            withdrawn: doc.fetch(:withdrawn), retired: doc.fetch(:retired)
          )
        end
      end

      # One source's card; unknown +slug+ raises Error naming the valid slugs.
      def card(slug)
        source = source_row!(slug)
        id = source.fetch(:id)
        doc = doc_counts.fetch(id, { docs: 0, withdrawn: 0, retired: 0 })
        Card.new(
          slug: slug, name: source.fetch(:name), adapter_class: source.fetch(:adapter_class),
          enabled: source.fetch(:enabled), license_text: source.fetch(:license),
          license_classes: license_mix.fetch(id, [source.fetch(:license_class)]).sort,
          docs: doc.fetch(:docs), passages: passage_counts.fetch(id, 0),
          entries: entry_counts.fetch(id, 0),
          withdrawn: doc.fetch(:withdrawn), retired: doc.fetch(:retired),
          languages: card_languages(id), dictionaries: dictionary_rows(id),
          dated: dated_coverage(id), facets: facet_summary(id), collections: collections(slug),
          dossiers: shelf_dossier_count(source),
          record_kinds: shelf_record_kinds(source),
          description: description_for(slug),
          pin: source.fetch(:last_sync_sha)
        )
      end

      # Enumerate the source's documents in urn order — withdrawn/retired rows
      # INCLUDED and flagged (this is the inspection lens; +withdrawn_only+
      # narrows to exactly them). +limit+ 0 = unlimited; +offset+ skips that
      # many rows first; Page#total is always the filtered whole. +exclude+
      # keeps out documents whose effective licence class it names (the
      # assistant surface's held-out classes).
      def documents(slug, lang: nil, license: nil, withdrawn_only: false,
                    from: nil, to: nil, limit: DEFAULT_LIMIT, prefix: nil, offset: 0, exclude: nil)
        source = source_row!(slug)
        if language_grain?(source)
          return dossiers(lang: lang, license: license, withdrawn_only: withdrawn_only,
                          from: from, to: to, limit: limit, prefix: prefix, offset: offset)
        end
        if source_grain?(source)
          raise Error, "the source-dossier shelf's records render on each source's card — " \
                       "bare `nabu list` (census) and `nabu list SLUG` serve them"
        end
        # The P22-1 verdict stands for document grain: urns are never folded,
        # so a prefix here is a named inapplicability, not a silent no-match.
        raise Error, "a prefix filters headwords and dossier codes — this shelf enumerates documents" if prefix

        dataset = @catalog[:documents]
                  .join(:sources, id: Sequel[:documents][:source_id])
                  .where(Sequel[:sources][:slug] => slug)
        dataset = dataset.where(Sequel[:documents][:language] => Nabu::Query::LanguageAliases.variants(lang)) if lang
        dataset = dataset.where(license_expr => license) if license
        dataset = dataset.exclude(license_expr => exclude) if exclude&.any?
        if withdrawn_only
          dataset = dataset.where(
            Sequel.expr(Sequel[:documents][:withdrawn] => true) |
            Sequel.expr(Sequel[:documents][:retired_upstream] => true)
          )
        end
        dataset = dataset.where(timeline_exists(from: from, to: to, place: nil)) if from || to
        page(dataset.order(Sequel[:documents][:urn]), limit, offset) { |row| build_doc_row(row) }
      end

      # The natural listing mode for +slug+ by content kind (P44-r1): a
      # dictionary source (one that owns dictionary rows — the same catalog
      # fact #entries gates on) enumerates :entries; every other shelf
      # :documents. Drives `nabu list SOURCE --lang`, which IMPLIES the mode
      # instead of refusing. Unknown slug raises Error naming the valid
      # slugs, like the enumerations themselves.
      def natural_mode(slug)
        source = source_row!(slug)
        dictionary_source?(source.fetch(:id)) ? :entries : :documents
      end

      # Enumerate a dictionary source's live entries (headword + gloss) in
      # each dictionary's own order: the row id, which is the order the
      # loader read the entries from upstream (a revision updates its row
      # in place). The entry ids are no order — as strings LSJ's and Lewis
      # & Short's n0, n1, n10, n100 run askew, and Bailly's ids are its
      # headwords in code-point order. nil when the source owns no dictionaries
      # (the CLI words the honest miss). +prefix+ filters headwords by FOLDED
      # prefix — the define contract: every Normalize.query_forms variant is
      # tried, so ASCII `bh` (and a quoted `*bʰ`) reach *bʰer-.
      #
      # +dictionary+ (a dictionary slug of this source) keeps one of its
      # dictionaries — `list lsj --entries` reaches lexica's LSJ alone.
      # A prefix browse reads in headword order (the folded headword, the
      # (dictionary, headword_folded) index): browsing μην- is an
      # alphabetical walk, not upstream's entry-id order.
      def entries(slug, prefix: nil, lang: nil, limit: DEFAULT_LIMIT, dictionary: nil)
        source = source_row!(slug)
        return nil unless dictionary_source?(source.fetch(:id))

        dataset = @catalog[:dictionary_entries]
                  .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
                  .where(Sequel[:dictionaries][:source_id] => source.fetch(:id),
                         Sequel[:dictionary_entries][:withdrawn] => false)
        dataset = dataset.where(Sequel[:dictionaries][:slug] => dictionary) if dictionary
        kin = lang ? kin_notes(lang) : {}
        dataset = dataset.where(entry_language_expr(lang, kin)) if lang
        dataset = dataset.where(prefix_expr(prefix)) if prefix
        order = kin.empty? ? [] : [Sequel.case({ { Sequel[:dictionaries][:language] => kin.keys } => 1 }, 0)]
        order << Sequel[:dictionaries][:slug]
        order << Sequel[:dictionary_entries][:headword_folded] if prefix
        dataset = dataset.order(*order, Sequel[:dictionary_entries][:id])
        page(dataset, limit) { |row| build_entry_row(row).with(kin: kin[row.fetch(:language)]) }
      end

      # {stored code => label} of +lang+'s kin shelves (LanguageKin), the
      # nearest ancestor's label winning a code both name.
      def kin_notes(lang)
        LanguageKin.kin(lang).each_with_object({}) do |kin, out|
          kin.codes.each { |code| out[code] ||= kin.note }
        end
      end
      private :kin_notes

      # The entries of +lang+ (DictionaryLanguage) or on a shelf of its kin.
      def entry_language_expr(lang, kin)
        own = DictionaryLanguage.filter(@catalog, lang)
        kin.empty? ? own : Sequel.|(own, { Sequel[:dictionaries][:language] => kin.keys })
      end
      private :entry_language_expr

      # {collection => live document count} for urn:nabu:<slug>:<collection>:…
      # urns; nil when no urn carries a collection segment (CTS shelves, flat
      # local shelves) — the honest miss.
      def collections(slug)
        source_row!(slug)
        prefix = "urn:nabu:#{slug}:"
        urns = @catalog[:documents]
               .join(:sources, id: Sequel[:documents][:source_id])
               .where(Sequel[:sources][:slug] => slug, Sequel[:documents][:withdrawn] => false)
               .where(byte_prefix(Sequel[:documents][:urn], prefix))
               .select_map(Sequel[:documents][:urn])
        counts = urns.each_with_object(Hash.new(0)) do |urn, out|
          segments = urn.delete_prefix(prefix).split(":")
          out[segments.first] += 1 if segments.size >= 2
        end
        counts.empty? ? nil : counts
      end

      # The loans census (P34-2, the P17-1 promise): one row per loan-origin
      # code over the source's LIVE passages — distinct documents, passages,
      # and the summed token counts — read straight off the stored
      # annotations_json ("loans" is the {code => token count} object the
      # Coptic Scriptorium parser tallies per passage; verbatim upstream
      # names census as stored). Token-count order, code as the tiebreak;
      # empty for a shelf whose parses carry no language-of-origin layer
      # (the CLI words the honest miss). Read off the loans posting
      # (Store::LoanIndex, loan_rows) once it holds the source's rows; read
      # in place from the annotations before that — the same census.
      def loans_census(slug)
        source = source_row!(slug)
        loans = loan_rows(source.fetch(:id))
        loans.dataset
             .group(loans.code)
             .select(
               loans.code.as(:code),
               Sequel.function(:count, loans.document).distinct.as(:docs),
               Sequel.function(:count, loans.passage).distinct.as(:passages),
               Sequel.function(:sum, loans.tokens).as(:tokens)
             )
             .order(Sequel.desc(:tokens), loans.code)
             .all
             .map { |row| LoanRow.new(**row.slice(:code, :docs, :passages, :tokens)) }
      end

      # `--loans CODE`: the saturation enumeration — live documents carrying
      # ≥1 loan token of that origin, with their summed token and passage
      # counts, most-saturated first (urn as the tiebreak). Case-insensitive
      # on the code (the facet house rule); an unattested code is an honest
      # empty page, never an error.
      def loan_documents(slug, code:, limit: DEFAULT_LIMIT)
        source = source_row!(slug)
        loans = loan_rows(source.fetch(:id))
        dataset = loans.dataset
                       .where(loans.key => code.to_s.downcase)
                       .group(Sequel[:documents][:id])
                       .select(
                         Sequel[:documents][:urn], Sequel[:documents][:title],
                         Sequel[:documents][:language],
                         Sequel.function(:sum, loans.tokens).as(:tokens),
                         Sequel.function(:count, loans.passage).distinct.as(:passages)
                       )
                       .order(Sequel.desc(:tokens), Sequel[:documents][:urn])
        page(dataset, limit) { |row| LoanDocRow.new(**row.slice(:urn, :title, :language, :tokens, :passages)) }
      end

      # The chronological census (`nabu list --by-date`, P81-1/C-6): dated
      # documents bucketed by century with a per-source breakdown — the
      # Query::Century doctrine at census grain (Store::DateCensus states
      # it: earliest bound, document grain, upstream rows only), spans
      # counted in +multi_century+ so the render announces the
      # earlier-shift. Read from the precompiled date_census rollup when it
      # is built; otherwise tallied live from the axis rows (+live+ true).
      def by_date_census
        live = !Store::DateCensus.built?(@catalog)
        cells = live ? live_date_cells : rollup_date_cells
        buckets = Hash.new { |hash, key| hash[key] = Hash.new(0) }
        cells.each { |slug, century, documents, _multi| buckets[century][slug] += documents }
        DateCensus.new(buckets: date_buckets(buckets), dated_documents: cells.sum { |cell| cell[2] },
                       total_documents: live_document_total,
                       multi_century: cells.sum { |cell| cell[3] }, live: live)
      end

      # The live documents of the library: the per-source totals the
      # loader keeps in the write transaction (Store::SourceStats), the
      # live count on a catalog without them.
      def live_document_total
        held = @catalog[:source_stats].sum(:live_documents) if Store::SourceStats.available?(@catalog)
        held || @catalog[:documents].where(withdrawn: false).count
      end

      # The dossier shelf's --documents: one row per language code (name and
      # family lanes joined in), code order. Document-shaped filters are
      # honestly inapplicable here — a named error, never a silent empty.
      def dossiers(lang:, license:, withdrawn_only:, from:, to:, limit:, prefix:, offset: 0)
        if lang || license || withdrawn_only || from || to
          raise Error, "the dossier shelf holds language records — only a prefix and a limit apply"
        end

        codes = @catalog[:language_records].distinct.order(:lang_code).select_map(:lang_code)
        codes = codes.select { |code| code.start_with?(prefix) } if prefix
        names = record_lane("name")
        families = record_lane("family")
        shown = codes.drop(offset.to_i)
        rows = (limit.positive? ? shown.first(limit) : shown).map do |code|
          DossierRow.new(code: code, name: names[code], family: families[code])
        end
        Page.new(rows: rows, total: codes.size)
      end

      # { slug => dossier description } from the derived source_records —
      # the P24-0 census/MCP lane. {} on a catalog predating migration 015.
      def descriptions
        return {} unless @catalog.table_exists?(:source_records)

        @catalog[:source_records].where(kind: "description").select_hash(:slug, :body)
      end

      # The grouped source map (`nabu list --sources`, P28-4):
      # [[group, [SourceLine, …]], …] in GROUP_ORDER (unknown derived labels
      # before Other), slug order within each group. Grouping is DERIVED —
      # a dossier's owner-curated `group:` lane (source_records kind=group)
      # wins; else local shelves read "Your shelves"; else the source's
      # census+dictionary languages join the language dossiers' family
      # lanes (hyphenated codes fall back to their prefix lane): one family
      # → that family's header; several + dictionaries → Reference; several
      # on a passage shelf → the dominant (most-attested) language's
      # family; nothing derivable → the honest Other.
      def source_groups
        descs = descriptions
        grouped = Hash.new { |hash, key| hash[key] = [] }
        @catalog[:sources].order(:slug).select(:id, :slug, :adapter_class, :enabled).all.each do |source|
          grouped[group_for(source)] << SourceLine.new(slug: source.fetch(:slug),
                                                       enabled: source.fetch(:enabled),
                                                       description: descs[source.fetch(:slug)])
        end
        group_order(grouped.keys).map { |group| [group, grouped.fetch(group)] }
      end

      private

      # Curated order first, unknown labels (sorted) before Other.
      def group_order(present)
        ordered = (GROUP_ORDER - [OTHER_GROUP]).select { |group| present.include?(group) }
        ordered += (present - GROUP_ORDER).sort
        ordered << OTHER_GROUP if present.include?(OTHER_GROUP)
        ordered
      end

      def group_for(source)
        override = group_overrides[source.fetch(:slug)]
        return override if override
        return LOCAL_GROUP if LOCAL_SHELF_ADAPTERS.include?(source.fetch(:adapter_class))

        id = source.fetch(:id)
        labels = family_labels(id)
        return OTHER_GROUP if labels.empty?
        return labels.first if labels.size == 1
        return REFERENCE_GROUP if dictionary_source_ids.include?(id)

        dominant_family_label(id) || labels.first
      end

      # The distinct family labels of every language the source holds
      # (live passages + dictionary languages), language order.
      def family_labels(source_id)
        langs = ((census_languages[source_id] || []) + dictionary_languages(source_id)).uniq.sort
        langs.filter_map { |code| family_label(code) }.uniq
      end

      # One code's label: the family lane (hyphenated codes fall back to
      # their prefix lane — the Languages#family_fallback rule) through the
      # keyword net; an unmatched lane derives its own label (first
      # `<`-segment, trailing parenthetical stripped); no lane → nil.
      def family_label(code)
        body = family_lanes[code] || family_lanes[code.split("-", 2).first]
        return nil unless body

        derived = body.split("<").first.to_s.sub(/\s*\([^)]*\)\s*\z/, "").strip
        return no_family_label(code, derived.downcase) if NO_FAMILY.key?(derived.downcase)

        FAMILY_GROUPS.each { |pattern, group| return group if body.match?(pattern) }
        derived.empty? ? nil : derived
      end

      # The heading of a language whose lane names no family (NO_FAMILY).
      def no_family_label(code, marker)
        label = NO_FAMILY.fetch(marker) or return nil
        name = language_names.name(code).to_s
        return "Biblical & Near Eastern" if name.match?(ANCIENT_NEAR_EAST) || name.match?(FAMILY_GROUPS.last.first)

        label
      end

      def language_names
        @language_names ||= Nabu::Languages.new(catalog: @catalog)
      end

      # Family evidence per code: the owner-curated family lane wins; codes
      # without one fall back to their iecor accretion's "clade X" phrase
      # (2026-07-18: only 45 of 199 dossiers carry family lanes, but the
      # IE-CoR clade names the family for most of the rest — derived
      # evidence, honestly weaker, used only in the lane's absence).
      def family_lanes
        @family_lanes ||= build_family_lanes
      end

      def build_family_lanes
        return {} unless @catalog.table_exists?(:language_records)

        lanes = record_lane("family")
        @catalog[:language_records].where(kind: "iecor").select_map(%i[lang_code body]).each do |code, body|
          next if lanes.key?(code)

          clade = body[/clade ([A-Za-z-]+)/, 1]
          lanes[code] = clade if clade
        end
        lanes
      end

      # {slug => group} from the dossiers' owner-curated group: lane.
      def group_overrides
        @group_overrides ||= if @catalog.table_exists?(:source_records)
                               @catalog[:source_records].where(kind: "group").select_hash(:slug, :body)
                             else
                               {}
                             end
      end

      def dictionary_source_ids
        @dictionary_source_ids ||= dictionary_shelf? ? @catalog[:dictionaries].distinct.select_map(:source_id) : []
      end

      # The most-attested live language that HAS a family label; ties break
      # by code. nil when none carries one. English is a translation layer
      # on every multilingual shelf (aligned -en siblings can outnumber the
      # source text — damaskini holds 6,036 eng vs 5,123 bul), so eng only
      # votes when no other labeled language exists.
      def dominant_family_label(source_id)
        counts = language_passage_counts.fetch(source_id, {})
        labeled = counts.keys.select { |c| family_label(c) }
        candidates = labeled.reject { |c| c.split("-", 2).first == "eng" }
        candidates = labeled if candidates.empty?
        code = candidates.min_by { |c| [-counts.fetch(c), c] }
        code && family_label(code)
      end

      def language_passage_counts
        @language_passage_counts ||= if stats?
                                       @catalog[:source_stats_languages]
                                         .where { passages >= 1 }
                                         .select_map(%i[source_id language passages])
                                         .group_by(&:first)
                                         .transform_values { |rows| rows.to_h { |_, lang, n| [lang, n] } }
                                     else
                                       live_language_passage_counts
                                     end
      end

      def live_language_passage_counts
        live_passages
          .exclude(Sequel[:passages][:language] => nil)
          .group(Sequel[:documents][:source_id], Sequel[:passages][:language])
          .select(Sequel[:documents][:source_id].as(:source_id),
                  Sequel[:passages][:language].as(:language),
                  Sequel.function(:count).*.as(:count))
          .all
          .group_by { |row| row.fetch(:source_id) }
          .transform_values do |rows|
            rows.to_h { |row| [row.fetch(:language), row.fetch(:count)] }
          end
      end

      def language_grain?(source)
        source.fetch(:adapter_class) == LANGUAGE_ADAPTER && @catalog.table_exists?(:language_records)
      end

      def source_grain?(source)
        source.fetch(:adapter_class) == SOURCE_ADAPTER && @catalog.table_exists?(:source_records)
      end

      # The dossier count for a shelf whose content grain is dossiers
      # (language or source shelf); 0 for ordinary sources.
      def shelf_dossier_count(source)
        return dossier_count if language_grain?(source)
        return source_dossier_count if source_grain?(source)

        0
      end

      def shelf_record_kinds(source)
        return record_kinds if language_grain?(source)
        return source_record_kinds if source_grain?(source)

        {}
      end

      # The owner-notes shelf's holdings — urn_notes rows (all provenance:
      # the shelf is the ONE write gateway); 0 for every other source and
      # on a catalog predating migration 015.
      def notes_shelf_count(source)
        return 0 unless source.fetch(:adapter_class) == NOTES_ADAPTER
        return 0 unless @catalog.table_exists?(:urn_notes)

        @catalog[:urn_notes].count
      end

      # The lemma shelf's holdings — the tier-silver rows its projection
      # minted in fulltext (P84-1: silver IS the shelf lane); 0 without a
      # fulltext handle or its table.
      def lemma_shelf_count(source)
        return 0 unless source.fetch(:adapter_class) == LEMMAS_ADAPTER
        return 0 if @fulltext.nil? || !@fulltext.table_exists?(:passage_lemmas)

        # The write-time rollup's silver total (== the tier's row count,
        # exactly); a fulltext predating it counts the rows live.
        @lemma_shelf_count ||= if Store::LemmaFrequencies.available?(@fulltext)
                                 Store::LemmaFrequencies.tier_total(@fulltext, "silver")
                               else
                                 @fulltext[:passage_lemmas].where(tier: "silver").count
                               end
      end

      def source_dossier_count
        @source_dossier_count ||= @catalog[:source_records].select(:slug).distinct.count
      end

      def source_record_kinds
        @source_record_kinds ||= @catalog[:source_records]
                                 .group_and_count(:kind).all
                                 .sort_by { |row| [-row.fetch(:count), row.fetch(:kind)] }
                                 .to_h { |row| [row.fetch(:kind), row.fetch(:count)] }
      end

      # One source's dossier description (P24-0), nil when the shelf has
      # nothing on it (or the catalog predates migration 015).
      def description_for(slug)
        return nil unless @catalog.table_exists?(:source_records)

        @catalog[:source_records].where(slug: slug, kind: "description").get(:body)
      end

      def dossier_count
        @dossier_count ||= @catalog[:language_records].select(:lang_code).distinct.count
      end

      # {kind => record count}, largest lanes first (the card's records line).
      def record_kinds
        @record_kinds ||= @catalog[:language_records]
                          .group_and_count(:kind).all
                          .sort_by { |row| [-row.fetch(:count), row.fetch(:kind)] }
                          .to_h { |row| [row.fetch(:kind), row.fetch(:count)] }
      end

      def record_lane(kind)
        @catalog[:language_records].where(kind: kind).select_hash(:lang_code, :body)
      end

      def source_row!(slug)
        row = @catalog[:sources]
              .where(slug: slug)
              .select(:id, :slug, :name, :adapter_class, :enabled, :license, :license_class, :last_sync_sha)
              .first
        return row if row

        # The three nearest real names, never the whole library (the
        # catalog holds hundreds of sources — a page of names helps no one).
        raise Error, ShelfNames.new(catalog: @catalog).unknown_message(slug)
      end

      # -- grouped counters (one query per table, assembled per source) -----
      #
      # P42-0: every corpus-mass counter below reads the source_stats derived
      # table when it exists (maintained at write time by the loader,
      # re-derived wholesale by rebuild) — the pre-019 fallback keeps the
      # original aggregates with identical semantics. Dictionary entry
      # counts stay LIVE either way: ~1.3M rows, indexed, milliseconds
      # (measured 2026-07-23) — stats cover the passages-join grain only.

      # The source_stats feature gate (migration 019).
      def stats?
        return @stats if defined?(@stats)

        @stats = @catalog.table_exists?(:source_stats)
      end

      def doc_counts
        @doc_counts ||= if stats?
                          @catalog[:source_stats].all.to_h do |row|
                            [row.fetch(:source_id),
                             { docs: row.fetch(:live_documents), withdrawn: row.fetch(:withdrawn_documents),
                               retired: row.fetch(:retired_documents) }]
                          end
                        else
                          live_doc_counts
                        end
      end

      def live_doc_counts
        @catalog[:documents]
          .group(:source_id)
          .select(
            :source_id,
            Sequel.function(:sum, Sequel.case({ { withdrawn: false } => 1 }, 0)).as(:docs),
            Sequel.function(:sum, Sequel.case({ { withdrawn: true } => 1 }, 0)).as(:withdrawn),
            Sequel.function(:sum, Sequel.case({ { retired_upstream: true, withdrawn: false } => 1 }, 0))
                  .as(:retired)
          ).all
          .to_h { |row| [row.fetch(:source_id), row.slice(:docs, :withdrawn, :retired)] }
      end

      def passage_counts
        @passage_counts ||= if stats?
                              @catalog[:source_stats].select_hash(:source_id, :live_passages)
                            else
                              live_passages
                                .group(Sequel[:documents][:source_id])
                                .select(Sequel[:documents][:source_id].as(:source_id),
                                        Sequel.function(:count).*.as(:count))
                                .all.to_h { |row| [row.fetch(:source_id), row.fetch(:count)] }
                            end
      end

      def census_languages
        @census_languages ||= if stats?
                                @catalog[:source_stats_languages]
                                  .where { passages >= 1 }
                                  .select_map(%i[source_id language])
                                  .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
                              else
                                live_passages
                                  .exclude(Sequel[:passages][:language] => nil)
                                  .distinct
                                  .select_map([Sequel[:documents][:source_id], Sequel[:passages][:language]])
                                  .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
                              end
      end

      def live_passages
        @catalog[:passages]
          .join(:documents, id: Sequel[:passages][:document_id])
          .where(Sequel[:passages][:withdrawn] => false, Sequel[:documents][:withdrawn] => false)
      end

      # Effective-class mix per source with live documents. Stats carry the
      # OVERRIDE counts (never effective classes — sources.license_class can
      # be relabeled without touching documents), so the effective mix is
      # composed here: override classes + the source class when any live doc
      # carries no override. Sources with zero live docs stay absent (the
      # callers' fetch fallback reads the declared class), as before.
      def license_mix
        @license_mix ||= if stats?
                           classes = @catalog[:sources].select_hash(:id, :license_class)
                           @catalog[:source_stats].where { live_documents >= 1 }.all.to_h do |row|
                             overrides = JSON.parse(row.fetch(:license_overrides_json))
                             mix = overrides.keys
                             mix += [classes.fetch(row.fetch(:source_id))] if
                               row.fetch(:live_documents) > overrides.values.sum
                             [row.fetch(:source_id), mix.uniq]
                           end
                         else
                           @catalog[:documents]
                             .join(:sources, id: Sequel[:documents][:source_id])
                             .where(Sequel[:documents][:withdrawn] => false)
                             .distinct
                             .select_map([Sequel[:documents][:source_id], license_expr.as(:effective)])
                             .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
                         end
      end

      def entry_counts
        return @entry_counts ||= {} unless dictionary_shelf?

        @entry_counts ||= begin
          # The precompiled dictionary_stats sums (refreshed by every
          # dictionary-bearing sync and both rebuilds); only a source whose
          # dictionaries carry no rows yet is counted live.
          precompiled = Store::DictionaryStats.entries_by_source(@catalog)
          underived = @catalog[:dictionaries].distinct.select_map(:source_id) - precompiled.keys
          underived.empty? ? precompiled : precompiled.merge(live_entry_counts(underived))
        end
      end

      def live_entry_counts(source_ids)
        @catalog[:dictionary_entries]
          .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
          .where(Sequel[:dictionary_entries][:withdrawn] => false, Sequel[:dictionaries][:source_id] => source_ids)
          .group(Sequel[:dictionaries][:source_id])
          .select(Sequel[:dictionaries][:source_id].as(:source_id), Sequel.function(:count).*.as(:count))
          .all.to_h { |row| [row.fetch(:source_id), row.fetch(:count)] }
      end

      # {source_id => dictionary count} — the dicts half of the dicts/entries pair.
      def dictionary_counts
        return {} unless dictionary_shelf?

        @catalog[:dictionaries].group_and_count(:source_id).all
                               .to_h { |row| [row.fetch(:source_id), row.fetch(:count)] }
      end

      def dictionary_languages(source_id)
        return [] unless dictionary_shelf?

        (@dictionary_languages ||= @catalog[:dictionaries]
                                   .distinct
                                   .select_map(%i[source_id language])
                                   .group_by(&:first).transform_values { |pairs| pairs.map(&:last) })
          .fetch(source_id, [])
      end

      # Probed once per census (it was asked once per source row).
      def dictionary_shelf?
        @dictionary_shelf = @catalog.table_exists?(:dictionary_entries) if @dictionary_shelf.nil?
        @dictionary_shelf
      end

      def dictionary_source?(source_id)
        dictionary_shelf? && @catalog[:dictionaries].where(source_id: source_id).any?
      end

      # -- card details ------------------------------------------------------

      def card_languages(source_id)
        if stats?
          @catalog[:source_stats_languages]
            .where(source_id: source_id).where { passages >= 1 }
                                        .order(:language)
            .select_hash(:language, :passages)
        else
          live_passages
            .where(Sequel[:documents][:source_id] => source_id)
            .exclude(Sequel[:passages][:language] => nil)
            .group_and_count(Sequel[:passages][:language])
            .all.to_h { |row| [row.fetch(:language), row.fetch(:count)] }
        end
      end

      def dictionary_rows(source_id)
        return [] unless dictionary_shelf?

        @catalog[:dictionaries].where(source_id: source_id).order(:slug).all.map do |dict|
          DictionaryRow.new(
            slug: dict.fetch(:slug), title: dict.fetch(:title), language: dict.fetch(:language),
            entries: @catalog[:dictionary_entries]
                     .where(dictionary_id: dict.fetch(:id), withdrawn: false).count
          )
        end
      end

      # One row per dated live document: source slug, the earliest bound
      # (the bucket year — Query::Century's ruled bias), and the document's
      # envelope bounds for the multi-century count. GROUP BY document
      # collapses multi-row documents (HGV alternatives, metadata+entry
      # lanes) into one envelope. Runs at census scale (~750k dated docs
      # live): one grouped scan of document_axes, streamed.
      # Upstream dates only (P122-1): silver estimates never enter the census.
      # [[slug, century, documents, multi_century]] — the live tally.
      def live_date_cells
        slugs = @catalog[:sources].select_hash(:id, :slug)
        Store::DateCensus.tally(@catalog).map do |(source_id, century), (documents, multi)|
          [slugs.fetch(source_id), century, documents, multi]
        end
      end

      # The same cells from the precompiled rollup.
      def rollup_date_cells
        Store::DateCensus.rows(@catalog).map do |row|
          row.values_at(:slug, :century, :documents, :multi_century)
        end
      end

      def date_buckets(tallies)
        tallies.sort_by { |index, _| index }.map do |index, slugs|
          DateBucket.new(index: index, label: Nabu::Timeline.century_label(index),
                         documents: slugs.values.sum,
                         sources: slugs.sort_by { |slug, count| [-count, slug] })
        end
      end

      def dated_coverage(source_id)
        return nil unless @catalog.table_exists?(:document_axes)

        upstream = Store::SilverDates.upstream(@catalog[:document_axes]) # P122-1: no estimates
        row = upstream
              .join(:documents, id: Sequel[:document_axes][:document_id])
              .where(Sequel[:documents][:source_id] => source_id, Sequel[:documents][:withdrawn] => false)
              .select(
                Sequel.function(:count, Sequel[:document_axes][:document_id]).distinct.as(:docs),
                Sequel.function(:min, Sequel[:document_axes][:not_before]).as(:min),
                Sequel.function(:max, Sequel[:document_axes][:not_after]).as(:max)
              ).first
        row[:docs].to_i.positive? ? Dated.new(docs: row[:docs], min: row[:min], max: row[:max]) : nil
      end

      def facet_summary(source_id)
        return [] unless @catalog.table_exists?(:document_facets)

        @catalog[:document_facets]
          .join(:documents, id: Sequel[:document_facets][:document_id])
          .where(Sequel[:documents][:source_id] => source_id, Sequel[:documents][:withdrawn] => false)
          .group(Sequel[:document_facets][:facet])
          .select(
            Sequel[:document_facets][:facet],
            Sequel.function(:count, Sequel[:document_facets][:value]).distinct.as(:values),
            Sequel.function(:count, Sequel[:document_facets][:document_id]).distinct.as(:docs)
          )
          .order(Sequel[:document_facets][:facet])
          .all.map { |row| FacetRow.new(facet: row.fetch(:facet), values: row.fetch(:values), docs: row.fetch(:docs)) }
      end

      # -- enumeration plumbing ----------------------------------------------

      def page(dataset, limit, offset = 0, &)
        total = dataset.count
        rows = limit.to_i.positive? ? dataset.limit(limit.to_i, offset.to_i) : dataset.offset(offset.to_i)
        rows = rows.all
        Page.new(rows: rows.map(&), total: total)
      end

      # The source's loan rows with the column expressions each read uses
      # (LoanRows): the loans posting (Store::LoanIndex — one row per code
      # and passage, joined to its document) once it holds the source's
      # rows, else the in-place annotation join below. Both yield the same
      # census.
      def loan_rows(source_id)
        unless Store::LoanIndex.covers_source?(@catalog, source_id)
          loan = Sequel[:loan]
          return LoanRows.new(dataset: loan_join(source_id), code: loan[:key],
                              key: Sequel.function(:lower, loan[:key]),
                              document: Sequel[:passages][:document_id], passage: Sequel[:passages][:id],
                              tokens: loan[:value])
        end

        posting = Sequel[Store::LoanIndex::TABLE]
        LoanRows.new(dataset: @catalog[Store::LoanIndex::TABLE]
                              .join(:documents, id: posting[:document_id])
                              .where(posting[:source_id] => source_id, Sequel[:documents][:withdrawn] => false),
                     code: posting[:code], key: posting[:code_key], document: posting[:document_id],
                     passage: posting[:passage_id], tokens: posting[:tokens])
      end

      # The loans base join (P34-2): the source's live passages cross-applied
      # to json_each over their stored "loans" object — one row per (passage,
      # code) with `loan.key`/`loan.value` alongside the passage columns. The
      # LIKE probe skips the JSON walk for the loan-free majority; json_each
      # on a missing path yields zero rows, so loan-less passages simply
      # contribute nothing.
      def loan_join(source_id)
        @catalog
          .from(:passages,
                Sequel.function(:json_each, Sequel[:passages][:annotations_json], "$.loans").as(:loan))
          .join(:documents, id: Sequel[:passages][:document_id])
          .where(Sequel[:documents][:source_id] => source_id,
                 Sequel[:passages][:withdrawn] => false,
                 Sequel[:documents][:withdrawn] => false)
          .where(Sequel.like(Sequel[:passages][:annotations_json], '%"loans"%'))
      end

      def build_doc_row(row)
        DocRow.new(
          urn: row.fetch(:urn), title: row.fetch(:title), language: row.fetch(:language),
          license_class: effective_license(row),
          withdrawn: row.fetch(:withdrawn), retired: row.fetch(:retired_upstream)
        )
      end

      def effective_license(row)
        row.fetch(:license_override, nil) || row.fetch(:license_class)
      end

      # The entries page reads every column, the body among them, so a gloss
      # cut inside its leading note (GlossMend) is mended in place.
      def build_entry_row(row)
        EntryRow.new(
          headword: row.fetch(:headword), gloss: GlossMend.mend(row.fetch(:gloss), row[:body]),
          dictionary_slug: row.fetch(:slug), language: row.fetch(:language)
        )
      end

      # Folded-prefix match, the define contract: strip the comparativist's
      # leading asterisk, take every query_forms variant, and OR a byte-range
      # prefix per variant (rides the headword_folded index, nothing to
      # escape — the Scope#prefix_match precedent).
      def prefix_expr(prefix)
        variants = Nabu::LemmaKeys.query_variants(prefix.to_s.strip.delete_prefix("*"))
        variants.reject { |variant| variant.strip.empty? }
                .map { |variant| byte_prefix(Sequel[:dictionary_entries][:headword_folded], variant) }
                .reduce { |a, b| Sequel.|(a, b) } || Sequel.lit("1 = 0")
      end

      def byte_prefix(column, prefix)
        Sequel.expr(column >= prefix) & (column < "#{prefix}\u{10FFFF}")
      end
    end
  end
end
