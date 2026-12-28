# frozen_string_literal: true

require "json"

require_relative "define"
require_relative "range"
require_relative "language_aliases"
require_relative "date_basis"
require_relative "../document_addresses"
require_relative "../place_roles"

module Nabu
  module Query
    # `nabu show URN`: inspect a single passage or a whole document by urn.
    #
    # == Inspection tool, not a corpus view
    #
    # Unlike Search and Export (which honour the two-level visibility rule and
    # hide withdrawn rows), Show deliberately reveals withdrawn passages and
    # documents — flagged as such. A withdrawn row still EXISTS in the catalog
    # (nothing is ever hard-deleted, CLAUDE.md); `show` is the honest window
    # onto what the store actually holds, so an operator inspecting a specific
    # urn sees the truth, "withdrawn" label and all. Filtering belongs to the
    # corpus-facing commands, not the inspector.
    #
    # == Passage first, then document
    #
    # urns are globally unique across both tables, and a passage urn never
    # equals its document's urn, so we probe passages first (the common case:
    # a citation points at a line/section) and fall back to documents. Unknown
    # urn → nil (the CLI turns that into "urn not found", exit 1).
    #
    # Reads the catalog through raw datasets (like Search/Indexer) so it never
    # depends on whichever db the global Store models are bound to.
    class Show
      # One provenance journal entry (architecture §5), chronological.
      # #date is what readers print: the UTC date, never the machine's zone
      # or the hour (a pasted transcript must not carry either).
      ProvenanceEvent = Data.define(:event, :tool, :at) do
        def date = at&.getutc&.strftime("%Y-%m-%d")
      end

      # The document's timeline (P15-2), when it has one — shown by
      # `show` under the document/passage header. Signed historical years
      # (negative = BCE); either bound may be nil (open-ended). nil when the
      # document is undated (an absence, honestly blank).
      # +date_class+ (P122-1) is the row's stored class — "artifact" for the
      # source's own date (nil on a pre-058 catalog), "composition",
      # "edition", or "silver" for a projected estimate (which every
      # renderer must label).
      # +place_role+ names the role of a role place (Nabu::PlaceRoles — a
      # letter's destination, its sender's place), nil on a main row: a
      # renderer labels the place with it.
      Timeline = Data.define(:not_before, :not_after, :precision, :date_raw,
                             :place_name, :place_ref, :axis_source, :date_class) do
        def place_role = Nabu::PlaceRoles.role(axis_source)
      end

      # A passage in the context of its document + source, with the effective
      # license class (override coalesced over source class), its full
      # provenance trail, and the document's timeline (nil when undated).
      # +annotations+ (P27-1): the stored annotations_json parsed back — the
      # display layer's edition context (ketiv/qere word hashes ride there).
      # +credit+ (P43-2): the source's optional attribution line (nil on every
      # ordinary source), rendered on the card only when present.
      # +findspot+ (P44-2): the document's captured Pleiades id resolved
      # through the gazetteer dump, nil whenever anything is missing.
      # +author+: the document's author facet value(s), " · "-joined — nil
      # when the document names none (the card then prints no line).
      # +license+: the source's own licence wording (what `nabu cite`
      # prints), nil when the source records none or when the document's
      # class is overridden away from the source's (the wording names the
      # source's class, not the override). +upstream_url+: the source's
      # upstream address, nil when unrecorded. +document_url+: the
      # document's own address upstream, where the catalogue holds one
      # (Nabu::DocumentAddresses), else nil. +canonical_path+: the
      # document's stored file path (a git checkout's blob address reads it).
      # +translator+: who made the translation, as its document's metadata
      # states ("translator"), nil for an original or where none is stated.
      PassageResult = Data.define(
        :urn, :language, :sequence, :revision, :withdrawn, :text,
        :document_urn, :document_title, :source_slug, :license_class, :provenance, :timeline,
        :annotations, :credit, :meter, :findspot, :lect, :lect_basis, :author, :license, :upstream_url,
        :document_url, :canonical_path, :document_withdrawn_at, :translator
      ) do
        # document_withdrawn_at: when the passage's document was withdrawn
        # (nil while it is live) — the upstream address reads it.
        def initialize(timeline: nil, annotations: {}, credit: nil, meter: nil, findspot: nil,
                       lect: nil, lect_basis: nil, author: nil, license: nil, upstream_url: nil,
                       document_url: nil, canonical_path: nil, document_withdrawn_at: nil, translator: nil, **)
          super
        end
      end

      # The findspot line's facts (P44-2): the captured Pleiades id resolved
      # through the local gazetteer dump — title + place types, nothing more
      # (maps and coordinate math are out by design). Rendered ONLY when the
      # document's parse-captured metadata carries $.place.pleiades AND the
      # dump is on disk AND it holds the id; nil otherwise, so a corpus
      # without the dump renders byte-identically (the LiLa precedent).
      # P69-1 (survey P-g): +lat+/+lon+ carry a source-asserted WGS84 pair —
      # the COORDINATES findspot (rundata's SRDB columns): id nil, title the
      # verbatim find-location, no gazetteer involved at all.
      Findspot = Data.define(:id, :title, :place_types, :lat, :lon) do
        def initialize(lat: nil, lon: nil, **) = super
      end

      # A meter enrichment attached to a passage (P44-7): the metrical code
      # ("H" hexameter, "P" pentameter, …), the dactyl/spondee foot +pattern+,
      # and +producer+ (the enrichments row's model — "pedecerto"). nil when the
      # passage carries no scansion (every ordinary passage). +grade+ is
      # "silver" for the scansion lane's machine rows (P152, model
      # "nabu-scan") and nil for held gold — every render labels it.
      Meter = Data.define(:meter, :pattern, :producer, :grade) do
        def initialize(grade: nil, **rest)
          super
        end

        def silver? = grade == "silver"
      end

      # One line of a document listing: a passage's urn and text, in sequence
      # (+annotations+ for the display layer's edition context, P27-1).
      PassageLine = Data.define(:urn, :text, :withdrawn, :annotations) do
        def initialize(annotations: {}, **) = super
      end

      # One facet fact (P17-2): "genre" => "epitaph", raw "titsep?" — shown
      # by `show` in one compact line under the document header.
      Facet = Data.define(:facet, :value, :raw)

      # A document header plus its passages in sequence order.
      # retired_upstream (P5-2): upstream scrapped the canonical file, the
      # attic kept it — the document is live, labeled honestly. +facets+
      # (P17-2): the document's facet rows, [] when unfaceted.
      # +artifact+ (P61-3, D60-b): the ORIGINAL artifact's script where it
      # differs from the held surface (the Demotic papyrus held as Latin
      # transliteration) — the Store::ArtifactScripts lane, nil for the
      # common no-difference case. +uncertain+ (P76 U-7): the upstream
      # script_uncertain metadata flag (ebl's own doubt about the script
      # identification) — the value may exist with a nil script when only
      # the flag is present.
      Artifact = Data.define(:script, :note, :uncertain) do
        def initialize(uncertain: false, **) = super
      end

      # The card's "spelling:" line, by the parse-captured metadata
      # text_layer (LANGAS: a record served only in its editors' normalised
      # transliteration, or partly so); a document held in its own spelling
      # carries none.
      SPELLING_NOTES = {
        "transliteration" => "the editors' normalised transliteration — the document's own spelling is not held",
        "mixed" => "partly the editors' normalised transliteration, where the document's own spelling is not served"
      }.freeze

      DocumentResult = Data.define(
        :urn, :title, :language, :source_slug, :license_class,
        :revision, :withdrawn, :retired_upstream, :passages, :timeline, :facets, :credit, :findspot,
        :artifact, :withdrawn_reason, :withdrawn_at, :spelling, :license, :upstream_url, :document_url,
        :canonical_path
      ) do
        # withdrawn_reason/withdrawn_at (P93-2): WHY and WHEN a
        # withdrawn document left — nil on live rows, on pre-P93
        # withdrawals (honest absence), and on a catalog predating
        # migration 030.
        # spelling: which layer of the text is held when it is not the
        # document's own spelling (SPELLING_NOTES), else nil.
        # license/upstream_url/document_url/canonical_path: as on PassageResult.
        def initialize(timeline: nil, facets: [], credit: nil, findspot: nil, artifact: nil,
                       withdrawn_reason: nil, withdrawn_at: nil, spelling: nil, license: nil,
                       upstream_url: nil, document_url: nil, canonical_path: nil, **)
          super
        end

        def document_withdrawn_at = withdrawn_at
      end

      # A range (P7-6): the document header, the inclusive slice of passages,
      # the two endpoint urns, and total (M) so the CLI can print the honest
      # "[N of M passages]" note. Shaped like DocumentResult so the CLI's
      # passage_label reuse (it reads +urn+ + +passages+) works unchanged.
      RangeResult = Data.define(
        :urn, :title, :language, :source_slug, :license_class, :revision,
        :withdrawn, :retired_upstream, :passages, :total, :start_urn, :end_urn, :timeline, :credit,
        :author, :license, :upstream_url, :document_url, :canonical_path, :document_withdrawn_at
      ) do
        # author/license/upstream_url/document_url/canonical_path/
        # document_withdrawn_at: as on PassageResult.
        def initialize(timeline: nil, credit: nil, author: nil, license: nil, upstream_url: nil,
                       document_url: nil, canonical_path: nil, document_withdrawn_at: nil, **)
          super
        end
      end

      # The lines around one passage (#window): +passages+ the PassageLines
      # in document order with the asked passage (+anchor_urn+) among them,
      # +more_before+/+more_after+ the document's lines left outside.
      Window = Data.define(:anchor_urn, :passages, :more_before, :more_after)

      # +pleiades+ (P44-2): nil (default — note_shelf callers stay
      # byte-identical), a loaded resolver (tests), or :auto — the CLI/MCP
      # setting, which feature-detects LAZILY: nothing resolves until a
      # shown document actually carries a captured $.place.pleiades id, and
      # then once per Show instance. Since P45-6 :auto prefers the derived
      # catalog place index (instant reads), paying the in-memory dump load
      # (~3 s / ~3.9 GB peak RSS on the real dump) only while the index is
      # not yet derived.
      # +tibetan_words+ (P54-2): the Nabu::TibetanWords segmentation seam
      # behind `show --segmented` — nil (lane off), a loaded seam (tests),
      # or :auto (default), which feature-detects canonical/nabu-data
      # LAZILY and memoizes (define.rb's form_lemma/verb_lemma contract).
      # Nothing loads unless a renderer actually asks for segmented output.
      # +scan_anchors+ (the define → reference-scan bridge): the loaded
      # ScanAnchors table a dictionary-entry urn's citations resolve
      # through — nil leaves them unanchored, byte-identical to before.
      def initialize(catalog:, pleiades: nil, tibetan_words: :auto, scan_anchors: nil)
        @catalog = catalog
        @pleiades = pleiades
        @tibetan_words = tibetan_words
        @scan_anchors = scan_anchors
      end

      # The author line for many passages at once (a search page): passage
      # urn => the document's author facet value(s), " · "-joined in
      # facet-row order (#author_for's rendering). A passage whose document
      # names no author is absent. One read over the page's urns.
      def self.authors_by_passage_urn(catalog, urns)
        return {} if urns.empty? || !catalog.table_exists?(:document_facets)

        rows = catalog[:passages].join(:document_facets, document_id: Sequel[:passages][:document_id])
                                 .where(Sequel[:passages][:urn] => urns.uniq,
                                        Sequel[:document_facets][:facet] => "author")
                                 .order(Sequel[:document_facets][:id])
                                 .select_map([Sequel[:passages][:urn], Sequel[:document_facets][:value]])
        rows.group_by(&:first).transform_values { |pairs| pairs.map(&:last).uniq.join(" · ") }
      end

      # Resolve +urn+ to a PassageResult, a DocumentResult, a RangeResult, or
      # nil. Literal-first: a real passage/document wins before a range is even
      # attempted (a passage urn holding a hyphen is never misparsed as one).
      # A range with a bad endpoint raises Range::Error (CLI → exit 1).
      # Last, a CITATION PREFIX (P44, owner test-drive friction: a shortened
      # urn between document and passage grain — …:avest020:Y.19.1 over
      # passages Y.19.1.a/b — used to be "urn not found") lists everything
      # below it, boundary-exact, through the RangeResult shape.
      def run(urn)
        return dictionary_entry(urn) if urn.start_with?(DICT_URN_PREFIX)

        passage(urn) || document(urn) || range(urn) || citation_prefix(urn)
      end

      # `define` prints minted dictionary-entry urns on every headline; show
      # resolves them to the same Define::Result the define renderers already
      # speak (P22-2). +fulltext+ was never Show's dependency, so reflex
      # attested-counts read nil here — an honest absence, not a zero.
      DICT_URN_PREFIX = "urn:nabu:dict:"

      # Marker key set in +annotations+ when the stored annotations_json
      # failed to parse (see #parse_annotations) — a reserved name, never
      # minted by any adapter.
      ANNOTATIONS_UNREADABLE = "annotations_unreadable"

      def dictionary_entry(urn)
        return nil unless @catalog.table_exists?(:dictionary_entries)

        Define.new(catalog: @catalog, scan_anchors: @scan_anchors).by_urn(urn)
      end

      # -- segmented rendering (P54-2) ------------------------------------
      # `show --segmented` / nabu_show `segmented: true` both render through
      # these two methods — the ONE serializer rule. The CLI swaps passage
      # texts on a copy of the result; MCP adds a present-only key.

      # The row languages segmentation serves: Classical (xct), modern (bod)
      # and Old (otb) Tibetan — the set define's verb lane gates on
      # (VERB_LEMMA_LANGUAGES), but gated here on the ROW's language.
      # const: the Tibetan fold family (xct/bod/otb), mirroring define's
      # VERB_LEMMA_LANGUAGES and Normalize's fold registration — a registry
      # mirror, not a census.
      SEGMENTED_LANGUAGES = %w[xct bod otb].freeze

      # Why segmented rendering is off for a row in +language+ — the one
      # honest note line both surfaces print (CLI verbatim, MCP as
      # "segmentation_note") — or nil when it is on (a Tibetan-language row
      # with the nabu-data dataset synced). Language gate first: a Latin
      # row's honest answer is its language, never a sync hint.
      def segmentation_note(language)
        unless segmented_language?(language)
          label = language.to_s.strip
          label = "unlabeled" if label.empty?
          return "segmentation: only for Tibetan-language texts (this row: #{label})"
        end
        return nil if tibetan_words

        "segmentation: nabu-data module not synced — run: nabu sync nabu-data"
      end

      # +text+ with a space inserted at each word boundary: the seam's
      # tokens are exact substrings of the input (trailing tsheg kept on the
      # token), space-joined. Without a seam the text passes through
      # untouched — renderers gate on #segmentation_note first; this is
      # defense in depth, never a silent half-feature.
      def segmented_text(text)
        words = tibetan_words
        return text if words.nil?

        words.segment(text).map(&:form).join(" ")
      end

      # The lines around +passage+ (a PassageResult): up to +before+ lines
      # before it and +after+ lines after it in its document's stored
      # order, the passage itself among them — the "document around this
      # line" a reader opens, centred on the line rather than on the
      # document's first lines. Withdrawn lines are listed (Show is the
      # honest inspector). Reads off the (document_id, sequence) index: two
      # bounded slices and two counts.
      def window(passage, before:, after:)
        document_id = @catalog[:documents].where(urn: passage.document_urn).get(:id)
        lines = @catalog[:passages].where(document_id: document_id)
        columns = %i[urn text withdrawn annotations_json sequence]
        at = passage.sequence
        earlier = lines.where(Sequel[:sequence] < at).order(Sequel.desc(:sequence)).limit(before).select(*columns)
                       .all.reverse
        later = lines.where(Sequel[:sequence] > at).order(:sequence).limit(after).select(*columns).all
        anchor = PassageLine.new(urn: passage.urn, text: passage.text, withdrawn: passage.withdrawn,
                                 annotations: passage.annotations)
        first = earlier.first ? earlier.first[:sequence] : at
        last = later.last ? later.last[:sequence] : at
        Window.new(anchor_urn: passage.urn,
                   passages: [*earlier.map { |row| passage_line(row) }, anchor, *later.map { |row| passage_line(row) }],
                   more_before: lines.where(Sequel[:sequence] < first).count,
                   more_after: lines.where(Sequel[:sequence] > last).count)
      end

      private

      def segmented_language?(language)
        !language.nil? && Nabu::Query::LanguageAliases.variants(language.to_s).intersect?(SEGMENTED_LANGUAGES)
      end

      # Feature-detect + memoize the seam (:auto → canonical/nabu-data;
      # absent tree is nil — the lila/form_lemma posture: lane off politely,
      # byte-identical default behavior).
      def tibetan_words
        return @tibetan_words unless @tibetan_words == :auto

        @tibetan_words = Nabu::TibetanWords.load_default
      end

      # The citation-prefix listing (P44). The prefix's document is found by
      # probing ever-shorter ":"-bounded heads of +urn+ against the documents
      # table (document urns may themselves contain ":" — urn:cts:… — so the
      # probe walks colon positions right-to-left; each probe is one indexed
      # lookup). The children are the document's passages whose urns extend
      # the full prefix across a CITATION BOUNDARY — ".", ":" or the P43-i2
      # occurrence "#" — so Y.19.1 opens into Y.19.1.a/b and never swallows
      # Y.19.10. Zero children stays nil: "urn not found", honestly.
      def citation_prefix(urn)
        document_row, = resolve_prefix_document(urn)
        return nil if document_row.nil?

        escaped = urn.gsub(/[\\%_]/) { |ch| "\\#{ch}" }
        # No withdrawn filter: Show is the honest inspector (class doctrine) —
        # withdrawn children list flagged, exactly like a document listing.
        matches = @catalog[:passages]
                  .where(document_id: document_row.fetch(:id))
                  .where(
                    Sequel.|(*%w[. : #].map { |b| Sequel.like(:urn, "#{escaped}#{b}%", { escape: "\\" }) })
                  )
                  .order(:sequence)
                  .select(:urn, :text, :withdrawn, :annotations_json)
                  .all
        return nil if matches.empty?

        build_prefix_result(document_row, matches)
      end

      # The longest document whose urn is a ":"-bounded proper prefix of
      # +urn+, or nil. Walks the colon positions right-to-left — a handful of
      # indexed point lookups, never a scan.
      def resolve_prefix_document(urn)
        head = urn.dup
        while (cut = head.rindex(":"))
          head = head[0...cut]
          row = @catalog[:documents]
                .join(:sources, id: Sequel[:documents][:source_id])
                .where(Sequel[:documents][:urn] => head)
                .select(*document_columns, Sequel[:documents][:id])
                .first
          return [row, head] if row
        end
        nil
      end

      def build_prefix_result(header, rows)
        total = @catalog[:passages].where(document_id: header.fetch(:id)).count
        RangeResult.new(
          urn: header.fetch(:urn), title: header.fetch(:title), language: header.fetch(:language),
          source_slug: header.fetch(:source_slug), license_class: header.fetch(:license_class),
          revision: header.fetch(:revision), withdrawn: truthy?(header.fetch(:withdrawn)),
          retired_upstream: truthy?(header.fetch(:retired_upstream)),
          passages: rows.map { |row| passage_line(row) }, total: total,
          start_urn: rows.first.fetch(:urn), end_urn: rows.last.fetch(:urn),
          timeline: timeline_for(header.fetch(:id)), credit: header.fetch(:credit),
          **record_fields(header, header.fetch(:id))
        )
      end

      # nil when +urn+ is not a range; otherwise the document header plus the
      # inclusive slice. Delegates the parse/precedence to Query::Range.
      def range(urn)
        slice = Range.new(catalog: @catalog).resolve(urn)
        return nil if slice.nil?

        header = @catalog[:documents]
                 .join(:sources, id: Sequel[:documents][:source_id])
                 .where(Sequel[:documents][:id] => slice.document_id)
                 .select(*document_columns)
                 .first
        build_range(header, slice)
      end

      def build_range(header, slice)
        RangeResult.new(
          urn: header.fetch(:urn), title: header.fetch(:title), language: header.fetch(:language),
          source_slug: header.fetch(:source_slug), license_class: header.fetch(:license_class),
          revision: header.fetch(:revision), withdrawn: truthy?(header.fetch(:withdrawn)),
          retired_upstream: truthy?(header.fetch(:retired_upstream)),
          passages: slice_passages(slice), total: slice.total,
          start_urn: slice.start_urn, end_urn: slice.end_urn,
          timeline: timeline_for(slice.document_id), credit: header.fetch(:credit),
          **record_fields(header, slice.document_id)
        )
      end

      # The inclusive [start_seq, end_seq] slice, in sequence order.
      def slice_passages(slice)
        @catalog[:passages]
          .where(document_id: slice.document_id)
          .where(sequence: slice.start_seq..slice.end_seq)
          .order(:sequence)
          .select(:urn, :text, :withdrawn, :annotations_json)
          .map { |r| passage_line(r) }
      end

      def passage(urn)
        row = @catalog[:passages]
              .join(:documents, id: Sequel[:passages][:document_id])
              .join(:sources, id: Sequel[:documents][:source_id])
              .where(Sequel[:passages][:urn] => urn)
              .select(*passage_columns)
              .first
        return nil if row.nil?

        build_passage(row)
      end

      def document(urn)
        row = @catalog[:documents]
              .join(:sources, id: Sequel[:documents][:source_id])
              .where(Sequel[:documents][:urn] => urn)
              .select(*document_columns)
              .first
        return nil if row.nil?

        build_document(row)
      end

      def build_passage(row)
        PassageResult.new(
          urn: row.fetch(:urn), language: row.fetch(:language),
          sequence: row.fetch(:sequence), revision: row.fetch(:revision),
          withdrawn: truthy?(row.fetch(:withdrawn)), text: row.fetch(:text),
          document_urn: row.fetch(:document_urn), document_title: row.fetch(:document_title),
          source_slug: row.fetch(:source_slug), license_class: row.fetch(:license_class),
          provenance: provenance_events(row.fetch(:passage_id), document_id: row.fetch(:document_id)),
          timeline: timeline_for(row.fetch(:document_id)),
          annotations: parse_annotations(row),
          credit: row.fetch(:credit),
          meter: meter_for(row.fetch(:passage_id)),
          findspot: findspot_for(row),
          author: author_for(row.fetch(:document_id)), translator: translator_for(row.fetch(:document_id)),
          license: license_wording(row), upstream_url: row[:upstream_url],
          document_url: document_url(row), canonical_path: row[:canonical_path],
          document_withdrawn_at: row[:document_withdrawn_at],
          **lect_fields(row.fetch(:document_id))
        )
      end

      # The passage's meter enrichment (P44-7), or nil when it carries none —
      # the seam proving a consumer reads the enrichments layer. One row per
      # passage per producer; GOLD outranks silver (P152 — a machine
      # scansion never displaces a held one), then the first by id is
      # rendered. Degrades to nil on
      # a catalog predating the enrichments table or on unreadable payload JSON,
      # never crashes (the facets_for/timeline_for stance).
      def meter_for(passage_id)
        return nil unless @catalog.table_exists?(:enrichments)

        row = @catalog[:enrichments]
              .where(passage_id: passage_id, kind: "meter")
              .order(Sequel.case([[{ model: Store::SilverMeter::MODEL }, 1]], 0), :id)
              .select(:model, :payload_json)
              .first
        return nil if row.nil?

        payload = JSON.parse(row[:payload_json].to_s)
        Meter.new(meter: payload["meter"], pattern: payload["pattern"], producer: row[:model],
                  grade: payload["grade"])
      rescue JSON::ParserError
        nil
      end

      def build_document(row)
        DocumentResult.new(
          urn: row.fetch(:urn), title: row.fetch(:title), language: row.fetch(:language),
          source_slug: row.fetch(:source_slug), license_class: row.fetch(:license_class),
          revision: row.fetch(:revision), withdrawn: truthy?(row.fetch(:withdrawn)),
          withdrawn_reason: row[:withdrawn_reason], withdrawn_at: row[:withdrawn_at],
          retired_upstream: truthy?(row.fetch(:retired_upstream)),
          passages: document_passages(row.fetch(:document_id)),
          timeline: timeline_for(row.fetch(:document_id)),
          facets: facets_for(row.fetch(:document_id)), credit: row.fetch(:credit),
          findspot: findspot_for(row),
          artifact: artifact_for(row.fetch(:document_id), row[:document_metadata_json]),
          spelling: spelling_for(row[:document_metadata_json]),
          license: license_wording(row), upstream_url: row[:upstream_url],
          document_url: document_url(row), canonical_path: row[:canonical_path]
        )
      end

      # The record facts a range card shares with the document card: the
      # author, the licence wording, the upstream address.
      def record_fields(header, document_id)
        { author: author_for(document_id), license: license_wording(header), upstream_url: header[:upstream_url],
          document_url: document_url(header), canonical_path: header[:canonical_path],
          document_withdrawn_at: header[:withdrawn_at] }
      end

      # The document's own upstream address, as the catalogue holds it
      # (Nabu::DocumentAddresses — the source's named metadata field).
      def document_url(row)
        DocumentAddresses.default.url(row[:source_slug], row[:document_metadata_json])
      end

      # The source's licence wording, stripped — nil when blank, or when
      # the document's effective class is not the source's own (a
      # per-document override is not under the source's wording).
      def license_wording(row)
        wording = row[:source_license].to_s.strip
        return nil if wording.empty? || row[:license_class] != row[:source_license_class]

        wording
      end

      # The held text's layer, named on the card when it is not the
      # document's own spelling (SPELLING_NOTES).
      def spelling_for(metadata_json)
        return nil if metadata_json.to_s.strip.empty?

        SPELLING_NOTES[JSON.parse(metadata_json)["text_layer"]]
      rescue JSON::ParserError
        nil
      end

      # The artifact-script lane row (P61-3), or nil — absent lane, or a
      # catalog predating migration 024 (the facets_for/timeline_for
      # degrade-never-crash stance). P76 U-7: the metadata script_uncertain
      # flag (ebl) rides the same value — flag-only documents get a
      # script-less Artifact so the card can gloss the doubt.
      def artifact_for(document_id, metadata_json = nil)
        uncertain = script_uncertain?(metadata_json)
        row = Store::ArtifactScripts.for_document(@catalog, document_id)
        return Artifact.new(script: nil, note: nil, uncertain: true) if row.nil? && uncertain

        row && Artifact.new(script: row[:artifact_script], note: row[:artifact_script_note],
                            uncertain: uncertain)
      rescue Sequel::DatabaseError
        nil
      end

      def script_uncertain?(metadata_json)
        return false if metadata_json.to_s.strip.empty?

        JSON.parse(metadata_json)["script_uncertain"] == true
      rescue JSON::ParserError
        false
      end

      # The findspot facts (P44-2), or nil — no captured id, no resolver
      # (dump absent), or an id the dump lacks all degrade silently (the
      # facets_for/timeline_for stance; class Findspot note).
      def findspot_for(row)
        id = captured_place_id(row[:document_metadata_json])
        if id
          place = pleiades&.place(id)
          return place && Findspot.new(id: place.id, title: place.title,
                                       place_types: place.place_types)
        end
        coordinates_findspot(row[:document_metadata_json])
      end

      # P69-1: the coordinates findspot — a metadata-asserted WGS84 pair
      # (rundata's "coordinates" hash) with the verbatim find-location name.
      # No gazetteer, so no dump-presence condition: the source's own claim.
      def coordinates_findspot(json)
        return nil if json.nil? || json.empty?

        meta = JSON.parse(json)
        return nil unless meta.is_a?(Hash)

        pair = meta["coordinates"]
        return nil unless pair.is_a?(Hash) && pair["latitude"].is_a?(Numeric) &&
                          pair["longitude"].is_a?(Numeric)

        title = [meta["found_location"], meta["parish"]].find { |v| !v.to_s.strip.empty? }
        Findspot.new(id: nil, title: title, place_types: [],
                     lat: pair["latitude"], lon: pair["longitude"])
      rescue JSON::ParserError
        nil
      end

      # The parse-captured $.place.pleiades id out of documents.metadata_json
      # (the P44-2 cross-source key), nil on absence or unreadable JSON. The
      # place key is not shape-owned by the epigraphy sources — croala mints
      # "place":"Split" (a plain teiHeader string) — so anything but the
      # {"pleiades" => id} hash is simply not a captured id (P44-i4).
      def captured_place_id(json)
        return nil if json.nil? || json.empty?

        parsed = JSON.parse(json)
        place = parsed.is_a?(Hash) ? parsed["place"] : nil
        id = place.is_a?(Hash) ? place["pleiades"] : nil
        id.is_a?(String) && !id.empty? ? id : nil
      rescue JSON::ParserError
        nil
      end

      # Feature-detect + memoize the resolver (initialize note). :auto
      # prefers the catalog's derived place index (P45-6), else loads the
      # canonical dump; neither present is nil, and resolution only ever
      # happens when a captured id needs it.
      def pleiades
        return @pleiades unless @pleiades == :auto

        @pleiades = Nabu::Pleiades.load_default(catalog: @catalog)
      end

      # The document's facet rows (P17-2), [] when unfaceted or when the
      # catalog predates migration 009 — degrade, never crash (timeline_for's
      # stance). Ordered by facet name for a stable render.
      def facets_for(document_id)
        return [] unless @catalog.table_exists?(:document_facets)

        @catalog[:document_facets]
          .where(document_id: document_id)
          .order(:facet, :id)
          .select(:facet, :value, :raw)
          .map { |r| Facet.new(facet: r.fetch(:facet), value: r.fetch(:value), raw: r[:raw]) }
      end

      # The "translator" the document's metadata states, or nil — one
      # primary-key read.
      def translator_for(document_id)
        metadata = @catalog[:documents].where(id: document_id).get(:metadata_json)
        metadata && JSON.parse(metadata)["translator"]
      rescue JSON::ParserError
        nil
      end

      # The document's author facet value(s), " · "-joined in facet-row
      # order, or nil when it names none (or the catalog predates the
      # facets table) — one indexed read on document_facets.
      def author_for(document_id)
        return nil unless @catalog.table_exists?(:document_facets)

        names = @catalog[:document_facets].where(document_id: document_id, facet: "author")
                                          .order(:id).select_map(:value).uniq
        names.empty? ? nil : names.join(" · ")
      end

      # The document's materialized lect (P59-3): the facet='lect' row's
      # value, nil when none — "no row means identity" (P58-4), and the
      # consumer keeps its payload byte-identical for bare-code documents.
      # P81 U-5: the row's raw column carries the resolution's provenance
      # basis ("owner"/"rule:<id>"/"override:<slug>"/"codemap" — nil on rows
      # materialized before the basis lane), surfaced as +lect_basis+ so
      # renderers can gloss the ruling's tier (Nabu::LectGloss).
      def lect_fields(document_id)
        return { lect: nil, lect_basis: nil } unless @catalog.table_exists?(:document_facets)

        row = @catalog[:document_facets].where(document_id: document_id, facet: "lect")
                                        .select(:value, :raw).first
        { lect: row && row[:value], lect_basis: row && row[:raw] }
      end

      # The document's timeline (P15-2), or nil when undated. A document
      # may carry several timeline rows (Part 2's chronicle annals); `show` renders
      # the primary (earliest not_before) one — document-grain rows are a single
      # row today. The class ranks first (DateBasis::RANK): a composition
      # date outranks the source's artifact date, which outranks a print
      # edition's year; P122-1: upstream rows outrank silver estimates (an
      # estimate renders only where no upstream row exists, labeled).
      # P123-4: dated rows lead, in that primary-date order; a NULL-bound
      # row (place-only, artifact-script) renders only when the document
      # has no dated row — SQLite sorts NULLs first, so without the
      # undated flag such a row hid the date.
      # `document_axes` may be absent from a catalog that predates
      # migration 008 (never rebuilt): degrade to nil, never crash.
      def timeline_for(document_id)
        return nil unless @catalog.table_exists?(:document_axes)

        date_key = Sequel.function(:coalesce, :not_before, :not_after)
        undated = Sequel.case([[{ date_key => nil }, 1]], 0)
        # A role place (Nabu::PlaceRoles) renders only where the document
        # has no main row: it is never where the text was written or found.
        role = Sequel.case([[{ axis_source: Nabu::PlaceRoles.axis_sources }, 1]], 0)
        row = @catalog[:document_axes].where(document_id: document_id)
                                      .order(undated, role, DateBasis.rank_expr, date_key, :id).first
        return nil if row.nil?

        Timeline.new(
          not_before: row[:not_before], not_after: row[:not_after], precision: row[:precision],
          date_raw: row[:date_raw], place_name: row[:place_name], place_ref: row[:place_ref],
          axis_source: row[:axis_source], date_class: row[:date_class]
        )
      end

      # Chronological provenance for a passage: order by time, id as tiebreak
      # so events written in the same tick keep their insertion order.
      # P112-2: the per-passage "loaded" breadcrumb is retired (it was
      # 95% of the provenance table), so a passage without one renders it
      # IMPLICITLY — every passage was loaded; the document-grain event
      # (kept) lends its timestamp. Rows from older catalogs still carry
      # their own "loaded" and render unchanged.
      def provenance_events(passage_id, document_id: nil)
        events = @catalog[:provenance]
                 .where(passage_id: passage_id)
                 .order(:at, :id)
                 .select(:event, :tool, :at)
                 .map { |r| ProvenanceEvent.new(event: r.fetch(:event), tool: r.fetch(:tool), at: r.fetch(:at)) }
        return events if events.any? { |e| e.event == "loaded" }

        [implicit_loaded_event(document_id), *events]
      end

      def implicit_loaded_event(document_id)
        at = nil
        if document_id
          at = @catalog[:provenance].where(document_id: document_id, event: "loaded")
                                    .order(:at, :id).get(:at)
        end
        ProvenanceEvent.new(event: "loaded", tool: Store::Loader::TOOL, at: at)
      end

      def document_passages(document_id)
        @catalog[:passages]
          .where(document_id: document_id)
          .order(:sequence)
          .select(:urn, :text, :withdrawn, :annotations_json)
          .map { |r| passage_line(r) }
      end

      def passage_line(row)
        PassageLine.new(urn: row.fetch(:urn), text: row.fetch(:text),
                        withdrawn: truthy?(row.fetch(:withdrawn)),
                        annotations: parse_annotations(row))
      end

      # The stored annotations hash (P27-1/P27-2 union): row JSON back to a
      # Hash; {} on absent — an honest nothing. Unparseable JSON is NOT
      # nothing (H9, P35-6): the annotation lane exists but cannot be read,
      # so the hash carries the ANNOTATIONS_UNREADABLE marker instead of
      # masquerading as an unannotated passage — renderers say so (the
      # skip-with-note rule, the P34-r0/r1 precedent) while inspectors that
      # dig real keys (token coloring, qere) still degrade, never crash.
      def parse_annotations(row)
        json = row[:annotations_json]
        return {} if json.nil? || json.empty?

        parsed = JSON.parse(json)
        parsed.is_a?(Hash) ? parsed : {}
      rescue JSON::ParserError
        { ANNOTATIONS_UNREADABLE => true }
      end

      # Effective license class: document override wins over source class (P1-3).
      def license_expr
        Sequel.function(:coalesce,
                        Sequel[:documents][:license_override],
                        Sequel[:sources][:license_class])
      end

      def passage_columns
        [
          Sequel[:passages][:id].as(:passage_id),
          Sequel[:documents][:id].as(:document_id),
          Sequel[:passages][:urn],
          Sequel[:passages][:language],
          Sequel[:passages][:sequence],
          Sequel[:passages][:revision],
          Sequel[:passages][:withdrawn],
          Sequel[:passages][:text],
          Sequel[:passages][:annotations_json],
          Sequel[:documents][:urn].as(:document_urn),
          Sequel[:documents][:title].as(:document_title),
          Sequel[:documents][:metadata_json].as(:document_metadata_json),
          Sequel[:documents][:canonical_path],
          Sequel[:documents][:withdrawn_at].as(:document_withdrawn_at),
          Sequel[:sources][:slug].as(:source_slug),
          license_expr.as(:license_class),
          Sequel[:sources][:credit].as(:credit),
          *source_record_columns
        ]
      end

      # The source's licence wording and class (the class only to tell an
      # override apart) and its upstream address.
      def source_record_columns
        [Sequel[:sources][:license].as(:source_license),
         Sequel[:sources][:license_class].as(:source_license_class),
         Sequel[:sources][:upstream_url].as(:upstream_url)]
      end

      def document_columns
        [
          Sequel[:documents][:id].as(:document_id),
          Sequel[:documents][:urn],
          Sequel[:documents][:title],
          Sequel[:documents][:language],
          Sequel[:documents][:revision],
          Sequel[:documents][:withdrawn],
          Sequel[:documents][:withdrawn_reason],
          Sequel[:documents][:withdrawn_at],
          Sequel[:documents][:retired_upstream],
          Sequel[:documents][:metadata_json].as(:document_metadata_json),
          Sequel[:documents][:canonical_path],
          Sequel[:sources][:slug].as(:source_slug),
          license_expr.as(:license_class),
          Sequel[:sources][:credit].as(:credit),
          *source_record_columns
        ]
      end

      # SQLite stores booleans as 0/1; normalize back to true/false so the
      # value objects carry real booleans regardless of the driver's typecast.
      def truthy?(value)
        [true, 1].include?(value)
      end
    end
  end
end
