# frozen_string_literal: true

require_relative "place_filter"
require_relative "../timeline"
require_relative "../store/century_words"
require_relative "../place_roles"
require_relative "../store/findspot_texts"

module Nabu
  module Query
    # `nabu place NAME|ID` (P44-2): the place desk — a Pleiades resolver card
    # plus the library's holdings at that place, per source.
    #
    # == Only upstream-asserted ids, only exact names
    #
    # Holdings join documents.metadata_json's $.place.pleiades — the id the
    # parsers captured from canonical bytes (isicily/edh/iip/itant), so the
    # counts are rebuild-honest and never guessed. Input is a Pleiades
    # numeric id (or a pleiades.stoa.org place URL) or an EXACT
    # case-insensitive title match against the local gazetteer dump. No
    # fuzzy matching, out by design.
    #
    # == The unlinked tail — labelled, never merged
    #
    # Documents whose captured findspot TEXT mentions the place name but
    # carry NO Pleiades id surface as a separate labelled count (exact
    # substring, case-insensitive over $.place.ancient/$.place.modern/
    # $.place.settlement/$.findspot — the fields the parsers already
    # capture). ASCII case folding only (SQLite lower()); a name that
    # differs only in non-ASCII case is missed rather than fuzzed.
    #
    # == The resolver (v2: the derived index, P45-6)
    #
    # +pleiades+ is a place resolver — the Store::PlaceIndex::Resolver over
    # the derived catalog place index (instant; what Pleiades.load_default
    # hands back once a sync/rebuild has derived it), the in-memory
    # Nabu::Pleiades dump load (~3 s / ~3.9 GB peak RSS on the real
    # 42,242-place dump — the honest fallback while the index is underived),
    # or nil (dump not synced). Both resolvers share the exact matching
    # semantics (Pleiades.title_keys). Without one, an id query still counts
    # holdings (the catalog side needs no gazetteer); a name query is
    # refused with the sync hint.
    class Place
      class Error < Nabu::Error; end

      # One resolver card: +place+ is the Nabu::Pleiades::Place (nil when
      # the dump is absent or lacks the id — the CLI renders the honest
      # degradation), +holdings+ [[source_slug, count], …] descending.
      # P66-2: +ref+ is the namespaced identity ("pleiades:570685",
      # "tm:2810"); +axis_holdings+ the SEPARATE labeled lane over
      # document_axes.place_ref (adapter-asserted + registry-projected refs
      # in both spellings — Nabu::PlaceRefs is the one reader), doc-deduped.
      # P75 C-3: +equivalences+ [[namespace, id], …] — the derived
      # place_crosswalk's asserted identities for this card's own ref, one
      # hop, both directions (the "= cigs:GIR = tm:2810" line).
      # +axis_roles+ [[source_slug, role, count], …]: of the axis lane's
      # documents, those cited here by a ROLE place row (Nabu::PlaceRoles —
      # a letter's destination, its sender's place), per source and role,
      # so a renderer says in what role the place holds them.
      Card = Data.define(:pleiades_id, :place, :holdings, :dossiers, :ref, :axis_holdings,
                         :equivalences, :axis_roles) do
        def initialize(pleiades_id:, place:, holdings:, dossiers: [], ref: nil, axis_holdings: [],
                       equivalences: [], axis_roles: [])
          super
        end
      end

      # The query's answer: every card (homonym titles yield several),
      # whether a dump was loaded at all, and the labelled unlinked tail —
      # +unlinked_term+ is the exact substring counted, +unlinked+
      # [[source_slug, count], …] over id-less documents only.
      Result = Data.define(:cards, :dump_loaded, :unlinked_term, :unlinked)

      # The documents a card counts (both lanes, each document once) by
      # the century of their earliest upstream date: +buckets+
      # [[century index, label, documents]] in time order, +undated+ the
      # documents with no upstream date (#centuries).
      Centuries = Data.define(:buckets, :undated)

      # The JSON path the parsers write the captured id under (P44-2's one
      # agreed key) and the captured findspot-text paths the unlinked tail
      # scans.
      ID_PATH = "$.place.pleiades"

      # The gazetteer slices an exact-name lookup searches beside Pleiades,
      # each only where derived, its cards after the Pleiades ones: the
      # Syriac Gazetteer, whose Syriac and Arabic toponyms Pleiades lacks.
      # The other slices (tm, cigs, chgis, thurayya, …) answer by ref only.
      # const: the roster of name-searched slices, not a corpus claim
      NAME_GAZETTEERS = %w[syriaca].freeze
      # The findspot texts the unlinked tail matches: one list with the
      # table of their distinct values (Store::FindspotTexts).
      TEXT_PATHS = Store::FindspotTexts::TEXT_PATHS
      # Document ids per IN lookup (#centuries).
      # const: SQLite bound-parameter comfort, not a corpus claim
      SLICE = 500

      def initialize(catalog:, pleiades: nil, place_shelf_dir: nil)
        @catalog = catalog
        @pleiades = pleiades
        @place_shelf_dir = place_shelf_dir
      end

      # Resolve +query+ (id, place URL, namespaced ref, or exact title) to
      # a Result, or raise Error with an actionable message.
      def run(query)
        term = query.to_s.strip
        if term.empty?
          raise Error, "place: give a Pleiades numeric id, a namespaced ref (tm:2810), or an " \
                       "exact place title"
        end

        if (mint = term.match(Nabu::PlaceRefs::MINT_PATTERN)) &&
           Nabu::PlaceRefs::MINT_NAMESPACES.include?(mint[1])
          return mint[1] == "pleiades" ? by_id(mint[2]) : by_ref(mint[1], mint[2])
        end

        id = Nabu::Pleiades.ref_id(term)
        return by_id(id) if id

        # Another gazetteer's place URI (http://syriaca.org/place/78) is
        # that gazetteer's ref, read through the one place-ref reader.
        url_refs = term.match?(%r{\Ahttps?://}) ? Nabu::PlaceRefs.ids(term) : []
        return by_ref(*url_refs.first) if url_refs.size == 1

        by_title(term)
      end

      # The card's documents — the captured-id lane and the place_ref lane,
      # one count per document — by the century of their earliest upstream
      # date, the rule of the dated census (`nabu vocab --by-century`): a
      # ranged document counts in its earliest century, never twice; a date
      # of year 0 or none at all counts as undated. nil for a card with no
      # ref.
      def centuries(card)
        namespace, id = card.ref.to_s.split(":", 2)
        return nil if id.nil?

        ids = (namespace == "pleiades" ? holding_document_ids(id) : []) | axis_document_ids(namespace, id)
        earliest = {}
        ids.each_slice(SLICE) do |slice|
          dated_rows(slice).each do |document_id, not_before, not_after|
            year = not_before || not_after
            next if year.nil? || year.zero?

            earliest[document_id] = [earliest[document_id], year].compact.min
          end
        end
        tally = earliest.values.map { |year| Nabu::Timeline.century_index(year) }.tally
        Centuries.new(buckets: tally.sort.map { |index, n| [index, Nabu::Timeline.century_label(index), n] },
                      undated: ids.size - earliest.size)
      end

      private

      def by_id(id)
        place = @pleiades&.place(id)
        tail_term = place&.title
        Result.new(
          cards: [Card.new(pleiades_id: id, place: place, holdings: holdings(id),
                           dossiers: dossiers_for("pleiades", id), ref: "pleiades:#{id}",
                           axis_holdings: axis_holdings("pleiades", id),
                           equivalences: equivalences_for("pleiades", id),
                           axis_roles: axis_roles("pleiades", id))],
          dump_loaded: !@pleiades.nil?,
          unlinked_term: tail_term, unlinked: tail_term ? unlinked(tail_term) : []
        )
      end

      # A non-pleiades namespaced ref (P66-2): the card resolves its title
      # through that gazetteer's OWN place-index slice where one is derived
      # (tm/cigs; np has no gazetteer — place nil, honestly), and its
      # holdings are the axis lane only — the metadata lane is
      # pleiades-keyed by design. P75 C-5: with a resolved title the
      # unlinked findspot-text tail rides exactly as on the pleiades card;
      # without one there is no text to count — the honest empty.
      def by_ref(namespace, id)
        place = gazetteer_resolver(namespace)&.place(id)
        tail_term = place&.title
        Result.new(
          cards: [ref_card(namespace, id, place)],
          dump_loaded: !place.nil?,
          unlinked_term: tail_term, unlinked: tail_term ? unlinked(tail_term) : []
        )
      end

      def gazetteer_resolver(namespace)
        return nil unless @catalog.table_exists?(Nabu::Store::PlaceIndex::TABLE)

        Nabu::Store::PlaceIndex::Resolver.new(@catalog, gazetteer: namespace)
      end

      # The axis lane: live documents whose place_ref cites (namespace, id)
      # in ANY spelling. SQL LIKE prefilters; Nabu::PlaceRefs verifies
      # (bounded — an id never substring-matches); one doc counts once.
      def axis_holdings(namespace, id)
        cited = axis_document_ids(namespace, id)
        return [] if cited.empty?

        live = @catalog[:documents].where(id: cited, withdrawn: false).select_map(:source_id)
        counts_by_slug(live)
      end

      # The documents whose place_ref cites (namespace, id), each once —
      # read once per card and kept for #centuries.
      def axis_document_ids(namespace, id)
        axis_citations(namespace, id).map(&:first).uniq
      end

      # [[slug, role, count], …] over the live documents cited here by a
      # role row (Nabu::PlaceRoles), one count per document and role,
      # ordered as the holdings are.
      def axis_roles(namespace, id)
        cited = axis_citations(namespace, id).filter_map do |doc_id, lane|
          role = Nabu::PlaceRoles.role(lane)
          [doc_id, role] if role
        end.uniq
        return [] if cited.empty?

        live = @catalog[:documents].where(id: cited.map(&:first), withdrawn: false).select_hash(:id, :source_id)
        slugs = @catalog[:sources].where(id: live.values.uniq).select_hash(:id, :slug)
        tally = cited.filter_map { |doc_id, role| [slugs.fetch(live[doc_id]), role] if live.key?(doc_id) }.tally
        tally.map { |(slug, role), count| [slug, role, count] }.sort_by { |slug, role, count| [-count, slug, role] }
      end

      # [[document_id, axis_source], …]: every axis row whose place_ref
      # cites (namespace, id) — read once per card and kept for
      # #axis_document_ids (and so #centuries) and #axis_roles.
      def axis_citations(namespace, id)
        return [] unless @catalog.table_exists?(:document_axes)

        (@axis_ids ||= {})[[namespace, id.to_s]] ||= begin
          escaped = id.to_s.gsub(/[\\%_]/) { |ch| "\\#{ch}" }
          # URL-less namespaces (cigs, np) only ever spell as mints — their
          # prefilter carries the namespace, so a short id (GIR) never drags
          # half the table into the Ruby verify (measured 4 s → sub-second).
          prefilter = Nabu::PlaceRefs::URL_PATTERNS.key?(namespace) ? "%#{escaped}%" : "%#{namespace}:#{escaped}%"
          axis_rows(prefilter).select_map(%i[place_ref document_id axis_source]).filter_map do |ref, doc_id, lane|
            [doc_id, lane] if Nabu::PlaceRefs.ids_in(ref, namespace).include?(id.to_s)
          end
        end
      end

      # The live documents carrying +id+ as their captured Pleiades id.
      def holding_document_ids(id)
        live_documents.where(id_field => id).select_map(Sequel[:documents][:id])
      end

      # [[document id, not_before, not_after]] of the upstream-dated,
      # document-grain rows of +ids+ (Store::CenturyWords' dated rows).
      def dated_rows(ids)
        axes = Sequel[:document_axes]
        Store::CenturyWords.dated_dataset(@catalog).where(axes[:document_id] => ids)
                           .select_map([axes[:document_id], axes[:not_before], axes[:not_after]])
      end

      # The axis rows whose place_ref the prefilter matches, read from
      # document_axes alone (its place_ref index, migration 060); the
      # documents follow by id. A join here let the planner walk every
      # document source by source (11 s on the live catalog).
      def axis_rows(prefilter)
        @catalog[:document_axes]
          .exclude(place_ref: nil)
          .where(Sequel.like(:place_ref, prefilter, { escape: "\\" }))
          .select(:place_ref, :document_id, :axis_source)
      end

      def by_title(name)
        named = NAME_GAZETTEERS.flat_map do |namespace|
          populated_resolver(namespace)&.titled(name).to_a.map { |place| [namespace, place] }
        end
        if @pleiades.nil? && named.empty?
          raise Error, "place: name lookup needs the gazetteer dump on disk — " \
                       "run `nabu sync pleiades` (a numeric Pleiades id still counts holdings)"
        end
        matches = @pleiades ? @pleiades.titled(name) : []
        if matches.empty? && named.empty?
          raise Error, "no place titled #{name.inspect} in the gazetteer (exact title match)"
        end

        Result.new(
          cards: matches.map do |place|
            Card.new(pleiades_id: place.id, place: place, holdings: holdings(place.id),
                     dossiers: dossiers_for("pleiades", place.id), ref: "pleiades:#{place.id}",
                     axis_holdings: axis_holdings("pleiades", place.id),
                     equivalences: equivalences_for("pleiades", place.id),
                     axis_roles: axis_roles("pleiades", place.id))
          end + named.map { |namespace, place| ref_card(namespace, place.id, place) },
          dump_loaded: !@pleiades.nil?, unlinked_term: name, unlinked: unlinked(name)
        )
      end

      # A card for a non-pleiades place: its axis lane, dossiers and
      # crosswalk equivalences (the metadata lane is pleiades-keyed).
      def ref_card(namespace, id, place)
        Card.new(pleiades_id: nil, place: place, holdings: [],
                 dossiers: dossiers_for(namespace, id), ref: "#{namespace}:#{id}",
                 axis_holdings: axis_holdings(namespace, id),
                 equivalences: equivalences_for(namespace, id),
                 axis_roles: axis_roles(namespace, id))
      end

      def populated_resolver(namespace)
        Nabu::Store::PlaceIndex.resolver(@catalog, gazetteer: namespace)
      end

      # The crosswalk's asserted equivalences for (+namespace+, +id+) —
      # PlaceFilter.expand's one-hop walk minus the identity itself (P75
      # C-3; the search filter and the card read the same derivation).
      def equivalences_for(namespace, id)
        identity = [namespace, id.to_s]
        PlaceFilter.expand([identity], @catalog) - [identity]
      end

      # The owner's authored place dossiers whose refs cover this id
      # (P64-4; empty without a canonical dir or matching files).
      def dossiers_for(namespace, id)
        return [] if @place_shelf_dir.nil?

        Nabu::PlaceDossiers.for_ids(@place_shelf_dir, [[namespace, id.to_s]])
      end

      # Per-source counts of live documents whose captured id equals +id+,
      # descending, slug as tiebreak.
      def holdings(id)
        counts_by_slug(holding_rows(id).select_map(:source_id))
      end

      # The live documents carrying +id+ as their captured Pleiades id —
      # one search of documents_place_pleiades_index (migration 060).
      def holding_rows(id)
        live_documents.where(id_field => id).select(:source_id)
      end

      # Per-source counts of live, ID-LESS documents whose captured findspot
      # text contains +term+ (exact substring, ASCII-case-insensitive).
      # Never merged into holdings — the caller renders it labelled.
      #
      # Read from the distinct findspot texts (Store::FindspotTexts,
      # migration 082) for every source whose rows are current, and walked
      # from the index for the others only; with no usable table (not
      # built, other code) — or a term carrying the table's separator — the
      # whole walk answers, as before the table.
      def unlinked(term)
        stamped = Store::FindspotTexts.stamped(@catalog)
        if stamped.nil? || term.include?(Store::FindspotTexts::SEPARATOR)
          return counts_by_slug(unlinked_rows(term).select_map(:source_id))
        end

        counted = Store::FindspotTexts.counts(@catalog, term, source_ids: stamped)
        unstamped = @catalog[:sources].exclude(id: stamped).select_map(:id)
        unless unstamped.empty?
          unlinked_rows(term).where(Sequel[:documents][:source_id] => unstamped).select_map(:source_id)
                             .tally.each { |id, n| counted[id] = counted.fetch(id, 0) + n }
        end
        ranked_counts(counted)
      end

      # [[slug, count], …] from {source_id => count}, as #counts_by_slug
      # orders them (a source gone from the registry is not counted).
      def ranked_counts(counted)
        return [] if counted.empty?

        slugs = @catalog[:sources].where(id: counted.keys).select_hash(:id, :slug)
        counted.filter_map { |id, n| [slugs[id], n.to_i] if slugs.key?(id) && n.to_i.positive? }
               .sort_by { |slug, count| [-count, slug] }
      end

      # The id-less documents whose findspot text contains +term+, read from
      # documents_findspot_text_index (migration 060): the index holds only
      # id-less documents carrying some findspot text, and the query repeats
      # both of its WHERE terms so the planner may take it (a lower(NULL)
      # never matches a LIKE, so the not-null term changes no answer).
      def unlinked_rows(term)
        escaped = term.downcase.gsub(/[\\%_]/) { |ch| "\\#{ch}" }
        text_match = Sequel.|(*TEXT_PATHS.map do |path|
          Sequel.like(Sequel.function(:lower, json_field(path)), "%#{escaped}%", { escape: "\\" })
        end)
        some_text = Sequel.|(*TEXT_PATHS.map { |path| Sequel.~(json_field(path) => nil) })
        live_documents.where(id_field => nil).where(some_text).where(text_match).select(:source_id)
      end

      # Live documents, read alone: the lanes select source ids and resolve
      # slugs after (#counts_by_slug) — joined to sources, the planner walked
      # every document by source to serve the GROUP BY slug.
      def live_documents
        @catalog[:documents].where(Sequel[:documents][:withdrawn] => false)
      end

      # [[slug, count], …] over one source id per counted document,
      # descending by count, slug as tiebreak.
      def counts_by_slug(source_ids)
        return [] if source_ids.empty?

        slugs = @catalog[:sources].where(id: source_ids.uniq).select_hash(:id, :slug)
        counts = source_ids.tally.map { |source_id, count| [slugs.fetch(source_id), count] }
        counts.sort_by { |slug, count| [-count, slug] }
      end

      def id_field
        json_field(ID_PATH)
      end

      def json_field(path)
        Sequel.function(:json_extract, Sequel[:documents][:metadata_json], path)
      end
    end
  end
end
