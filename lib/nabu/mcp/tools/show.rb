# frozen_string_literal: true

require_relative "../../query/root_link"

# Nabu::MCP::Tools — the nabu_show tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      # The other holdings listed per work on nabu_show (the CLI work
      # line's WORK_HOLDINGS_SHOWN), the works listed per document, and
      # the upstream pins listed, each before an honest cut.
      # const: a render cap, not a corpus census
      SHOW_WORK_HOLDINGS_CAP = 8
      # const: a render cap, not a corpus census
      SHOW_WORKS_CAP = 8
      # const: a render cap, not a corpus census
      SHOW_UPSTREAM_PINS_CAP = 10
      # The lines before and after a passage a `context` call may ask for
      # (the window then holds at most twice this plus one, inside the
      # listing cap).
      # const: a render cap, not a corpus census
      SHOW_CONTEXT_CAP = 99

      SHOW_ROOTS_UNBUILT_NOTE = "the root keys are not built in this catalogue yet — they come with the next " \
                                "refresh of the derived tables once a dictionary shelf with a keyed root rule " \
                                "(Lane's Lexicon) is held"

      SHOW_DESCRIPTION =
        "Read the nabu corpus by urn: one passage, a whole document, an inclusive range, or " \
        "a parallel-aligned translation. urn shapes — passage: " \
        "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1 · document: " \
        "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2 · range: <document-urn>:1.1-1.10 " \
        "(inclusive slice) · papyrus: urn:nabu:ddbdp:aegyptus:89:240:b2:5 · treebank " \
        "sentence: urn:nabu:proiel:afnik:280440. A shortened CITATION PREFIX between document " \
        "and passage grain (…:avest020:Y.19.1 over passages Y.19.1.a/b) lists everything below " \
        "it, boundary-exact — term-less browsing needs no search hit first. `parallel: true` " \
        "aligns the same work's " \
        "`parallel_lang` edition line by line (unset: the other side of the passage's own pairing, " \
        "never its own language; among several counterparts English first unless the passage is " \
        "English, else the original; the rest named in other_languages / other_counterparts). The " \
        "parallel record says how the sides meet (`alignment`: citation, folio — the translation's " \
        "marks of the original's pages — or whole_work with `alignment_note`, the other side then " \
        "opened at a proportional position, rows flagged `approximate`; or stated — a PARALLEL a " \
        "source states, not a translation: role parallel, `stated_by` names the source, the other " \
        "side shown at the place the statement gives, else whole); a row's `label` names its " \
        "grain (\"folio 72b\"). A passage carries `translation_offer` (what the parallel view shows " \
        "unasked: language, language_name, role, label, others) when it has a counterpart. Passage " \
        "lists are bounded by " \
        "max_passages (default #{SHOW_DEFAULT_MAX_PASSAGES}, cap #{SHOW_MAX_PASSAGES_CAP}) " \
        "with an honest truncation note. Every passage carries urn, language, and " \
        "license_class — preserve them when quoting. Withdrawn/retired items appear, flagged. " \
        "The owner's own notes on the urn ride along in `notes` (documents also count " \
        "passage-note children) — useful curatorial context. A metrically scanned passage " \
        "carries `meter` (code, foot pattern, producer); an epigraphic document whose " \
        "parse-captured Pleiades findspot id resolves through the local gazetteer dump " \
        "carries `findspot` (both keys absent otherwise — absence of the dump or of the " \
        "enrichment, not a claimed absence of fact). `segmented: true` adds a word-segmented " \
        "rendering of Tibetan (xct/bod/otb) passages as a present-only `segmented` key per " \
        "passage record; a not-applicable call carries `segmentation_note` instead. " \
        "`senses: true` adds each shown passage's token senses (DCS WordSem ids — the CLI's " \
        "show --senses): a present-only `senses` list per passage record plus a `sense_entries` " \
        "map resolving the ids against the sense shelf; a source with no ruled token senses " \
        "answers `senses_note` instead. The `findspot` block carries the gazetteer's " \
        "`attribution` (source, license, the place's upstream URI) — preserve it when quoting " \
        "the place facts. Passage, document and range payloads carry the record beside the " \
        "text, each key present only when the fact is held: `author` (the document's author " \
        "names, \" · \"-joined), `translator` (a passage of a translation: who made it, as " \
        "its document states), `license` (the source's own licence wording — quote it with " \
        "license_class; absent when the document's class is overridden), `upstream` ({url, " \
        "pins: [{repo_url, sha, retrieved, basis}]} — where the text came from and which " \
        "upstream version), and `works` (each work the document holds: key, title, its role, " \
        "and the work's other holdings — editions, translations, excerpts, witnesses — capped " \
        "at #{SHOW_WORK_HOLDINGS_CAP} with others_total and a note when cut). Also present-only: " \
        "`document_url` (the document's own page upstream, only where the catalogue holds one — " \
        "never built from a pattern) and, on a passage or document, `citation` (exactly the text " \
        "`nabu cite` prints: author, title, urn, source, upstream pin, licence, content hash, Nabu " \
        "version and library state). `context: N` on a passage urn adds `window` — {anchor, " \
        "passages: the N lines before and after it in document order with the passage among them, " \
        "more_before, more_after} — the document around this line, not its first lines; page on by " \
        "asking again with the first or last listed urn. A holding under `works` names its " \
        "`translator` where its document states one; in the parallel record, another translator's " \
        "edition under other_counterparts carries `passage` — its line at the same citation, where " \
        "held.".freeze

      SHOW_SCHEMA = {
        type: "object",
        properties: {
          urn: { type: "string",
                 description: "Passage, document, or range urn (see the tool description " \
                              "for the shapes)." },
          parallel: { type: "boolean", default: false,
                      description: "Align with the same work's parallel_lang edition by " \
                                   "citation suffix." },
          parallel_lang: { type: "string",
                           description: "Language of the parallel edition (with parallel: true). " \
                                        "Unset: the other side of the passage's own pairing (English " \
                                        "first among several unless the passage is English, else the " \
                                        "original; the record's other_languages names the rest)." },
          max_passages: { type: "integer", minimum: 1, maximum: SHOW_MAX_PASSAGES_CAP,
                          default: SHOW_DEFAULT_MAX_PASSAGES,
                          description: "Bound on listed passages/rows; truncation is noted " \
                                       "honestly." },
          segmented: { type: "boolean", default: false,
                       description: "Add a word-segmented rendering of Tibetan (xct/bod/otb) " \
                                    "passages: each passage record gains a present-only " \
                                    "`segmented` key (text with spaces at word boundaries, " \
                                    "tokens verbatim); when not applicable, a top-level " \
                                    "`segmentation_note` says why." },
          senses: { type: "boolean", default: false,
                    description: "Add the token senses (DCS WordSem ids) of each shown passage " \
                                 "(the CLI's show --senses): a passage record gains a " \
                                 "present-only `senses` list — one row per citing token (form, " \
                                 "lemma, ids) — and the payload a `sense_entries` map id → " \
                                 "{headword, gloss} resolved against the sense shelf (an id the " \
                                 "shelf lacks is absent from the map). A source with no ruled " \
                                 "token senses answers a top-level `senses_note` instead." },
          roots: { type: "boolean", default: false,
                   description: "Add each shown Quranic passage's token roots (the CLI's show --roots): a " \
                                "passage record gains a present-only `roots` list — one row per root-bearing " \
                                "token (form, root, its Arabic form, the dictionary heading(s) it reaches, how " \
                                "many entries, the first entry's urn). Other sources, or unbuilt root keys, " \
                                "answer a top-level `roots_note`." },
          context: { type: "integer", minimum: 1, maximum: SHOW_CONTEXT_CAP,
                     description: "On a passage urn: also list the N lines before and after it " \
                                  "(`window`: anchor, passages in document order, more_before, " \
                                  "more_after). Other urns answer a `window_note` instead." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        required: ["urn"],
        additionalProperties: false
      }.freeze

      private

      def show(args)
        urn = string_arg(args, "urn") or raise InvalidArguments, "nabu_show needs a urn"
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        bound = clamp(args["max_passages"], default: SHOW_DEFAULT_MAX_PASSAGES, max: SHOW_MAX_PASSAGES_CAP)
        include_restricted = args["include_restricted"] == true
        raise InvalidArguments, "roots reads the passage's own tokens — not beside parallel" if
          args["roots"] == true && args["parallel"] == true
        return show_parallel(catalog, urn, args, bound, include_restricted) if args["parallel"] == true

        query = Query::Show.new(catalog: catalog, pleiades: @pleiades, tibetan_words: @tibetan_words,
                                scan_anchors: @scan_anchors)
        result = query.run(urn)
        return urn_not_found(urn) if result.nil?
        return withheld(urn, result.license_class) if withhold?(result.license_class, include_restricted)

        result = Query::HeldTitles.card(catalog, result)

        payload = case result
                  when Query::Show::PassageResult then passage_payload(result)
                  when Query::Show::DocumentResult then document_payload(result, bound)
                  when Query::Show::RangeResult then range_payload(result, bound)
                  # A dictionary-entry urn (the ones nabu_define prints) resolves to the
                  # define payload shape (P22-2), license-withheld by the same rule.
                  when Query::Define::Result then define_payload(result, attest: entry_attestations(catalog, result))
                  end
        payload = payload.merge(record_payload(catalog, result))
        payload = label_payload(catalog, result, payload)
        payload = payload.merge(translation_offer_field(catalog, result))
        payload = payload.merge(citation_field(catalog, result))
        payload = window_payload(query, result, payload, args["context"]) unless args["context"].nil?
        payload = segmented_payload(query, result, payload) if args["segmented"] == true
        payload = senses_payload(catalog, result, payload) if args["senses"] == true
        payload = roots_payload(catalog, result, payload) if args["roots"] == true
        # Owner notes ride BY DEFAULT (P24-1: "your own library metadata is
        # useful context") — and only here, after the withhold gate, so a
        # note can never leak a withheld text's content frame.
        json(attach_notes(catalog, result, payload))
      rescue Query::Range::Error => e
        tool_error(e.message)
      end

      # -- show internals ------------------------------------------------------------

      # A dictionary entry opened by its address carries its attestations
      # sense by sense (the define tool's `attest`) when it cites anything.
      def entry_attestations(catalog, result)
        return nil if result.citations.empty?

        Query::SenseAttestations.new(catalog: catalog).report(result, shown: DEFINE_SENSE_CITATIONS)
      end

      def passage_payload(result)
        {
          type: "passage", urn: result.urn, language: result.language,
          license_class: result.license_class, source: result.source_slug, **quality_field(result.source_slug),
          document_urn: result.document_urn, document_title: result.document_title,
          text: result.text, sequence: result.sequence, revision: result.revision,
          withdrawn: result.withdrawn,
          provenance: result.provenance.map { |e| { event: e.event, tool: e.tool, at: e.date.to_s } }
        }.merge(credit_field(result)).merge(meter_field(result)).merge(findspot_field(result))
          .merge(lect_field(result)).merge(timeline_field(result))
      end

      # The label fields (tools/labels.rb): a passage's or a document's
      # language and lect by name and its family — a passage also its
      # document's kind rows, the document record's own `kind` shape; a
      # dictionary entry its shelf's lect, names and family. Present-only.
      def label_payload(catalog, result, payload)
        return with_entry_labels(catalog, [payload]).first if result.is_a?(Query::Define::Result)

        labels = record_labels(catalog)
        lect = payload[:lect] || document_lect(result)
        payload = payload.merge(lect: lect) if lect && !payload.key?(:lect)
        payload = with_names(labels, payload, result.language, lect: lect)
        return payload unless result.is_a?(Query::Show::PassageResult)

        kinds = labels.document_kinds(result.document_urn)
        kinds.empty? ? payload : payload.merge(kind: kinds)
      end

      # A document record's lect: its facet row (the passage record carries
      # its own through lect_field).
      def document_lect(result)
        return nil unless result.respond_to?(:facets)

        result.facets.find { |facet| facet.facet == "lect" }&.value
      end

      # The record beside the text — the facts the CLI's show card and
      # `nabu cite` print: author, the source's licence wording, the
      # upstream address with its pins, the work's other holdings. Every
      # key present-only (the empty-hash idiom), merged after the withhold
      # gate. A dictionary entry carries none of them.
      def record_payload(catalog, result)
        return {} unless [Query::Show::PassageResult, Query::Show::DocumentResult,
                          Query::Show::RangeResult].any? { |kind| result.is_a?(kind) }

        record = {}
        author = record_author(result)
        record[:author] = author if author
        translator = result.respond_to?(:translator) && result.translator
        record[:translator] = translator if translator
        record[:license] = result.license if result.license
        pins = Query::UpstreamPins.for_catalog_source(catalog, resolve(@ledger), result.source_slug)
        upstream = upstream_block(result, pins)
        record[:upstream] = upstream if upstream
        address = record_address(result, pins)
        record[:document_url] = address if address
        record.merge(works_block(catalog, result))
      end

      # The document's own address upstream: the page the source's registry
      # line names, else — for a git checkout — its file at the pinned
      # commit, or at the last commit that held it when the pin no longer
      # does (Nabu::DocumentAddresses.git_blob); nil when neither is held.
      def record_address(result, pins)
        result.document_url ||
          DocumentAddresses.git_blob(slug: result.source_slug, canonical_path: result.canonical_path, pins: pins,
                                     withdrawn_at: result.document_withdrawn_at)
      end

      # {citation:} — the text `nabu cite` prints for a passage or a
      # document (Query::Cite + CiteFormat.text, the one renderer), so a
      # page or an assistant quotes what the command line quotes. A range
      # is not a citable unit there and carries none; nor does a
      # dictionary entry.
      def citation_field(catalog, result)
        return {} unless result.is_a?(Query::Show::PassageResult) || result.is_a?(Query::Show::DocumentResult)

        citation = Query::Cite.new(catalog: catalog, ledger: resolve(@ledger)).run(result.urn)
        citation ? { citation: Query::CiteFormat.text(citation) } : {}
      end

      # nabu_show `context` (the CLI's show --context): the lines around a
      # passage (Query::Show#window), each with its labels, as a
      # present-only `window`; any other urn answers a `window_note`.
      def window_payload(query, result, payload, context)
        unless result.is_a?(Query::Show::PassageResult)
          return payload.merge(window_note: "context lists the lines around a passage — give a passage urn")
        end

        count = clamp(context, default: 1, max: SHOW_CONTEXT_CAP)
        window = query.window(result, before: count, after: count)
        payload.merge(window: { anchor: window.anchor_urn, passages: passage_lines(result, window.passages),
                                more_before: window.more_before, more_after: window.more_after })
      end

      def record_author(result)
        return result.author unless result.is_a?(Query::Show::DocumentResult)

        names = result.facets.select { |facet| facet.facet == "author" }.map(&:value).uniq
        names.empty? ? nil : names.join(" · ")
      end

      # {url, pins} — the source's upstream address and its pins with their
      # retrieval dates (Query::UpstreamPins, the CLI's upstream line);
      # nil when neither is recorded.
      def upstream_block(result, pins)
        return nil if result.upstream_url.nil? && pins.empty?

        block = { url: result.upstream_url,
                  pins: pins.first(SHOW_UPSTREAM_PINS_CAP).map do |pin|
                    { repo_url: pin.repo_url, sha: pin.sha, retrieved: pin.retrieved&.iso8601,
                      basis: pin.basis&.to_s }
                  end }
        block[:pins_total] = pins.size if pins.size > SHOW_UPSTREAM_PINS_CAP
        block
      end

      # {works: [...]} — each work the document holds (Query::Works, the
      # CLI's work line): key, title, this document's role, and the work's
      # other live holdings in role order, capped with an honest note.
      # {} for a document in no work or a catalog without the registry.
      def works_block(catalog, result)
        urn = result.is_a?(Query::Show::PassageResult) ? result.document_urn : result.urn
        memberships = Query::Works.new(catalog: catalog).memberships(urn)
        return {} if memberships.empty?

        labels = record_labels(catalog)
        entries = memberships.first(SHOW_WORKS_CAP).map { |membership| work_entry(membership, labels) }
        block = { works: with_holding_translators(catalog, entries) }
        if memberships.size > SHOW_WORKS_CAP
          block[:works_note] = "showing #{SHOW_WORKS_CAP} of #{memberships.size} works this document holds"
        end
        block
      end

      def work_entry(membership, labels)
        others = membership.others
        entry = { key: membership.key, title: membership.title, role: membership.role,
                  others: others.first(SHOW_WORK_HOLDINGS_CAP).map do |other|
                    with_names(labels, { urn: other.urn, title: other.title, language: other.language,
                                         source: other.source_slug, role: other.role,
                                         license_class: other.license_class }, other.language)
                  end,
                  others_total: others.size }
        if others.size > SHOW_WORK_HOLDINGS_CAP
          entry[:note] = "showing #{SHOW_WORK_HOLDINGS_CAP} of #{others.size} other holdings " \
                         "(editions first, then translations, excerpts, witnesses)"
        end
        entry
      end

      # The resolved lect (P59-3): merged only when the document carries a
      # materialized lect facet row — the one surface that sees per-document
      # journal rulings. "No row means identity" (P58-4), so a bare-code
      # document's payload stays byte-identical and the key never appears
      # carrying a mere echo of `language`. P81 U-5: the facet row's
      # provenance basis rides as lect_basis, and where the ruling behind it
      # states a tier the :lect_tier certainty object merges below certain
      # (the empty-hash idiom — certain and untiered bases add no key).
      def lect_field(result)
        return {} unless result.respond_to?(:lect) && result.lect

        field = { lect: result.lect }
        basis = result.respond_to?(:lect_basis) ? result.lect_basis : nil
        return field unless basis

        field[:lect_basis] = basis
        gloss = Nabu::LectGloss.payload(basis, code: result.language, rules: @lect_rules,
                                               override_tiers: @lect_override_tiers)
        field.merge(gloss)
      end

      # The meter enrichment (P44-3, mirroring the CLI's P44-7 meter line):
      # merged only when the passage carries a scansion — every unscanned
      # passage's payload stays byte-identical, and the key never appears
      # empty. producer is the enrichments row's model ("pedecerto",
      # "hypotactic") — provenance on the claim, per the enrichment doctrine.
      def meter_field(result)
        return {} unless result.respond_to?(:meter) && result.meter

        field = { meter: result.meter.meter, pattern: result.meter.pattern, producer: result.meter.producer }
        # P152: the scansion lane's machine rows carry their grade; gold
        # rows keep the frozen three-key shape byte-identical.
        field[:grade] = result.meter.grade if result.meter.grade
        { meter: field }
      end

      # The findspot facts (P44-3, mirroring the CLI's P44-2 findspot line):
      # merged only when the document's parse-captured Pleiades id resolved
      # through the local gazetteer dump — an absent dump, absent id, or
      # unknown id all leave the payload byte-identical (the CLI's exact
      # degradation; the LiLa precedent).
      def findspot_field(result)
        return {} unless result.respond_to?(:findspot) && result.findspot

        spot = result.findspot
        block = { pleiades_id: spot.id, title: spot.title, place_types: spot.place_types }
        # The reference envelope (contract bump 2026-10-22): the served
        # gazetteer facts carry the gazetteer's attribution — source,
        # license verbatim from its manifest, the place's upstream URI —
        # exactly as the nabu_place card does.
        attribution = Envelope.place_attribution("pleiades", spot.id)
        block[:attribution] = attribution if attribution
        { findspot: block }
      end

      # The timeline block (P76 U-2 — the uncertainty survey's biggest
      # measured gap): merged only when the document carries an axis row —
      # undated documents' payloads stay byte-identical (the empty-hash
      # idiom). Structured, never prose: signed years, the precision word
      # verbatim, place fields as stored. `certainty` (the precision
      # carrier) and `place_certainty` (the cataloguer's trailing "?")
      # merge only below certain (conventions §12).
      def timeline_field(result)
        return {} unless result.respond_to?(:timeline) && result.timeline

        line = result.timeline
        block = { not_before: line.not_before, not_after: line.not_after,
                  precision: line.precision, place: line.place_name,
                  place_ref: line.place_ref, date_raw: line.date_raw,
                  axis_source: line.axis_source, date_class: line.date_class,
                  date_class_label: line.date_class && Nabu::Query::DateBasis.label(line.date_class) }.compact
        if line.precision
          block.merge!(Nabu::Certainty.payload(Nabu::Certainty.date_carrier(line.precision), line.precision))
        end
        # A role place (Nabu::PlaceRoles) names its role beside the verbatim
        # place: it is not where the text was written or found.
        if (role = line.place_role)
          block[:place_role] = role
          block[:place_role_label] = Nabu::PlaceRoles.label(role)
        end
        if line.place_name.to_s.strip.end_with?("?")
          block[:place_certainty] = Nabu::Certainty.payload(:cataloguer_query, "?").fetch(:certainty)
        end
        { timeline: block }
      end

      # The source-level credit (P43-2): merged into a text-serving payload only
      # when the source carries one (the grant's "clearly indicated wherever
      # displayed" duty) — an empty hash for every ordinary source, so existing
      # payloads are byte-identical and the key never appears uncredited.
      # Split note: also read by nabu_search's lanes (tools/search.rb); kept with its primary user.
      def credit_field(result)
        return {} unless result.respond_to?(:credit)

        result.credit.to_s.strip.empty? ? {} : { credit: result.credit }
      end

      def document_payload(result, bound)
        total = result.passages.size
        header(result).merge(
          type: "document",
          passages: passage_lines(result, result.passages.first(bound)),
          note: if total > bound
                  "showing #{bound} of #{total} passages — use a range urn " \
                    "#{result.urn}:<start>-<end> to slice the rest"
                else
                  "#{total} passages"
                end
        )
      end

      def range_payload(result, bound)
        shown = result.passages.first(bound)
        header(result).merge(
          type: "range", start_urn: result.start_urn, end_urn: result.end_urn,
          total: result.total, passages: passage_lines(result, shown),
          note: "#{shown.size} of #{result.total} document passages" +
                (result.passages.size > bound ? " (range truncated at #{bound} — narrow the range)" : "")
        )
      end

      def header(result)
        {
          urn: result.urn, title: result.title, language: result.language,
          license_class: result.license_class, source: result.source_slug, **quality_field(result.source_slug),
          revision: result.revision, withdrawn: result.withdrawn,
          retired_upstream: result.retired_upstream
        }.merge(credit_field(result)).merge(findspot_field(result)).merge(timeline_field(result))
          .merge(kind_field(result)).merge(spelling_field(result))
      end

      # spelling: present only when the held text is not the document's
      # own spelling (the CLI card's "spelling:" line).
      def spelling_field(result)
        result.respond_to?(:spelling) && result.spelling ? { spelling: result.spelling } : {}
      end

      # The kind axis (P100-5, mirroring the CLI's P99 kind line): merged only
      # when the document carries facet="kind" rows — an unclassified
      # document's payload stays byte-identical and the key never appears
      # empty (the meter/findspot idiom). Each row is {value, raw}: value the
      # ruled class path (multi-label documents list several), raw the
      # upstream vocabulary verbatim, absent when the mapping had none.
      def kind_field(result)
        return {} unless result.respond_to?(:facets)

        rows = result.facets.select { |facet| facet.facet == "kind" }
        return {} if rows.empty?

        { kind: rows.map { |facet| { value: facet.value, raw: facet.raw }.compact } }
      end

      # Owner notes (P24-1), served BY DEFAULT on show/define payloads:
      # merged AFTER the withhold gate, so a note on a withheld document is
      # withheld with it — a note must never leak a withheld text's content
      # frame. Documents additionally carry their passage-note child count.
      # A catalog predating migration 015 has no lane, silently.
      # Split note: also read by nabu_define (tools/define.rb); kept with its primary user.
      def attach_notes(catalog, result, payload)
        reader = Query::Notes.new(catalog: catalog)
        return payload unless reader.available?

        notes = reader.for_urn(result.urn)
        payload = payload.merge(notes: notes.map { |note| note_payload(note) }) unless notes.empty?
        if result.is_a?(Query::Show::DocumentResult)
          children = reader.child_count(result.urn)
          payload = payload.merge(passage_note_count: children) if children.positive?
        end
        payload
      end

      def note_payload(note)
        base = { topic: note.topic, added: note.added, note: note.note }
        note.tags.empty? ? base : base.merge(tags: note.tags)
      end

      # nabu_show `segmented` (P54-2): the CLI's --segmented under the frozen
      # additive contract. Applicable (a Tibetan row, nabu-data synced): each
      # passage record gains a present-only "segmented" key — the SAME
      # space-joined rendering the CLI prints (Query::Show#segmented_text,
      # the one-serializer rule). Not applicable: a present-only top-level
      # "segmentation_note" mirrors the CLI's one honest note line. Existing
      # keys never change; flag off = byte-identical payloads.
      def segmented_payload(query, result, payload)
        language = result.respond_to?(:language) ? result.language : nil
        note = query.segmentation_note(language)
        return payload.merge(segmentation_note: note) if note

        case result
        when Query::Show::PassageResult
          payload.merge(segmented: query.segmented_text(result.text))
        when Query::Show::DocumentResult, Query::Show::RangeResult
          payload.merge(passages: payload.fetch(:passages).map do |line|
            line.merge(segmented: query.segmented_text(line.fetch(:text)))
          end)
        else
          payload
        end
      end

      # nabu_show `senses` (the CLI's show --senses, Query::Senses): each
      # shown passage's citing tokens, read off the annotations the show
      # already loaded (no index needed), as a present-only `senses` list
      # per passage record; every cited id the shelf holds resolves once in
      # the top-level `sense_entries` map. Not applicable (no facet map, a
      # dictionary entry, a source with no ruled token senses): one
      # top-level `senses_note`. Flag off = byte-identical payloads.
      def senses_payload(catalog, result, payload)
        return payload.merge(senses_note: NO_FACET_MAP_NOTE) unless @facet_map
        return payload.merge(senses_note: "token senses apply to corpus passages only") \
          unless result.respond_to?(:source_slug)

        senses = Query::Senses.new(catalog: catalog, facet_map: @facet_map)
        if senses.misc_keys(result.source_slug).empty?
          return payload.merge(senses_note: "no token senses are ruled for #{result.source_slug} " \
                                            "(config/facet_map.yml token_fields)")
        end

        payload, ids = case result
                       when Query::Show::PassageResult then passage_senses(senses, result, payload)
                       else listed_senses(senses, result, payload)
                       end
        return payload.merge(senses_note: "no token senses stored for the shown passage(s)") if ids.empty?

        entries = senses.entries_for(ids)
        payload.merge(sense_entries: entries.sort_by { |id, _| [id.to_i, id] }.to_h do |id, entry|
          [id, { headword: entry.headword, gloss: entry.gloss }]
        end)
      end

      # nabu_show `roots` (the CLI's show --roots, Query::RootLink): each
      # shown passage's root-bearing tokens (the Quranic sources), each
      # root stepped to the Arabic dictionary shelf — the heading it is
      # filed under, how many entries it reaches and the first one's urn.
      # A source with no declared root scheme, or root keys not built: one
      # top-level `roots_note`.
      def roots_payload(catalog, result, payload)
        unless result.respond_to?(:source_slug) && Query::RootLink.scheme_for(result.source_slug)
          return payload.merge(roots_note: "no token root scheme is declared for this source (the Quranic " \
                                           "sources carry one)")
        end
        roots = Query::RootLink.new(catalog: catalog)
        return payload.merge(roots_note: SHOW_ROOTS_UNBUILT_NOTE) unless roots.built?

        if result.is_a?(Query::Show::PassageResult)
          rows = roots.token_links(result.annotations, source: result.source_slug)
                      .map { |token, link| root_token_row(token, link, roots) }
          return payload.merge(rows.empty? ? { roots_note: "no token roots stored for this passage" } : { roots: rows })
        end

        found = false
        lines = payload.fetch(:passages).each_with_index.map do |line, index|
          pairs = roots.token_links(result.passages.fetch(index).annotations, source: result.source_slug)
          next line if pairs.empty?

          found = true
          line.merge(roots: pairs.map { |token, link| root_token_row(token, link, roots) })
        end
        found ? payload.merge(passages: lines) : payload.merge(roots_note: "no token roots stored for these passages")
      end

      def root_token_row(token, link, roots)
        row = { form: token["form"], root: link.root, arabic: link.arabic }
        return row.compact unless link.hit?

        row.merge(tier: link.tier.to_s, headings: link.headings, entries: link.total,
                  first_entry: roots.entries(link, limit: 1).first&.urn).compact
      end

      def passage_senses(senses, result, payload)
        cited = senses.token_senses(result.annotations, source: result.source_slug)
        return [payload, []] if cited.empty?

        [payload.merge(senses: cited.map { |token, ids| sense_token_row(token, ids) }), cited.flat_map(&:last)]
      end

      # The listed passages (document/range payloads) zip the result's
      # passage lines in order — passage_lines kept them aligned.
      def listed_senses(senses, result, payload)
        ids = []
        lines = payload.fetch(:passages).each_with_index.map do |line, index|
          cited = senses.token_senses(result.passages.fetch(index).annotations, source: result.source_slug)
          next line if cited.empty?

          ids.concat(cited.flat_map(&:last))
          line.merge(senses: cited.map { |token, ids_of| sense_token_row(token, ids_of) })
        end
        [payload.merge(passages: lines), ids.uniq]
      end

      # One citing token: {form, lemma, ids} — lemma dropped when it is the
      # form itself (the CLI's "form (lemma)" rule).
      # +token+ is a stored token hash (with its +ids+) or a Senses::Token.
      # Split note: also read by nabu_search's sense lane; kept with its primary user.
      def sense_token_row(token, ids = nil)
        form, lemma = token.is_a?(Hash) ? token.values_at("form", "lemma") : [token.form, token.lemma]
        ids ||= token.ids
        row = { form: form }
        row[:lemma] = lemma unless lemma.nil? || lemma == form
        row.merge(ids: ids)
      end

      # Every listed passage carries language + license_class: both are
      # document-effective values (a passage's effective license IS its
      # document's), so the contract holds mechanically.
      def passage_lines(document, lines)
        lines.map do |line|
          { urn: line.urn, language: document.language, license_class: document.license_class,
            text: line.text, withdrawn: line.withdrawn }
        end
      end

      def show_parallel(catalog, urn, args, bound, include_restricted)
        lang = string_arg(args, "parallel_lang")
        labels = record_labels(catalog)
        # The links journal rides along (P48-r2) so kind=translation edges
        # pair cross-source at folio grain — the CLI's show --parallel parity.
        result = parallel_query(catalog, labels).run(urn, lang: lang)
        return urn_not_found(urn) if result.nil?

        result = Query::HeldTitles.card(catalog, result)

        left_license = document_license(catalog, result.left.urn)
        return withheld(result.left.urn, left_license) if withhold?(left_license, include_restricted)
        return no_parallel_note(result, lang, labels) if result.right.nil?

        right_license = document_license(catalog, result.right.urn)
        return withheld(result.right.urn, right_license) if withhold?(right_license, include_restricted)

        json(with_translation_passages(catalog, parallel_payload(result, bound, left_license, right_license, labels)))
      rescue Query::Range::Error, Query::Parallel::TranslationMismatch => e
        tool_error(e.message)
      end

      def parallel_query(catalog, labels)
        Query::Parallel.new(catalog: catalog, journal: resolve(@links), names: labels)
      end

      # No edition in the language asked (or, unnamed, in any): the note
      # names, in words, the languages the work IS held in, when there are
      # any — read on the page as well as by an assistant.
      def no_parallel_note(result, lang, labels)
        held = result.other_languages.map { |code| language_words(labels, code) }
        asked = lang ? "in #{language_words(labels, lang)} " : ""
        hint = held.empty? ? "" : " It is held in #{held.join(', ')}."
        note("No counterpart of this text #{asked}is held in the library.#{hint}")
      end

      # "Classical Tibetan (xct)": a language by name with its code; the
      # code alone when no name is held.
      def language_words(labels, code)
        name = labels.language_name(code)
        name && name != code ? "#{name} (#{code})" : code
      end

      # translation_offer (the read page's "… beside it" button): what the
      # parallel view shows with no language named — the counterpart's
      # language, its name, its role (original / translation, absent when
      # the catalogue does not say) and the button's words — and the other
      # counterparts the page may offer, each with its own words. A
      # passage only; absent when the work has no counterpart.
      def translation_offer_field(catalog, result)
        return {} unless result.is_a?(Query::Show::PassageResult)

        labels = record_labels(catalog)
        first, *rest = parallel_query(catalog, labels).counterparts(result.urn)
        return {} if first.nil?

        others = rest.map { |counterpart| counterpart_entry(labels, counterpart) }
        { translation_offer: counterpart_entry(labels, first).merge(others: others) }
      end

      def counterpart_entry(labels, counterpart)
        name = labels.language_name(counterpart.language) || counterpart.language
        role = counterpart.role&.to_s
        entry = { language: counterpart.language, language_name: name,
                  label: [name, role, "beside it"].compact.join(" ") }
        role ? entry.merge(role: role) : entry
      end

      def parallel_payload(result, bound, left_license, right_license, labels)
        shown = result.groups.first(bound)
        payload = {
          type: "parallel",
          left: with_names(labels, side_payload(result.left, left_license), result.left.language),
          right: with_names(labels, side_payload(result.right, right_license), result.right.language),
          rows: shown.map { |group| parallel_row(group, result, left_license, right_license) },
          other_languages: result.other_languages,
          other_counterparts: result.other_languages.map do |code|
            counterpart_entry(labels, Query::Parallel::Counterpart.new(urn: nil, language: code, role: nil))
          end + result.other_editions.map { |counterpart| other_translation_entry(labels, counterpart) },
          note: "#{shown.size} of #{result.groups.size} aligned rows" +
                (result.groups.size > bound ? " (cut at #{bound}; a range of passages shows the rest)" : "")
        }
        payload[:alignment] = result.alignment.to_s if result.alignment
        payload[:alignment_note] = result.alignment_note if result.alignment_note
        payload[:role] = result.role.to_s if result.role
        payload[:stated_by] = result.stated_by if result.stated_by
        payload
      end

      def side_payload(side, license)
        payload = { urn: side.urn, title: side.title, language: side.language, license_class: license }
        side.translator ? payload.merge(translator: side.translator) : payload
      end

      # Another translation in the language shown (another translator's):
      # named with its translator and its document urn, which opens it.
      def other_translation_entry(labels, counterpart)
        name = labels.language_name(counterpart.language) || counterpart.language
        { language: counterpart.language, language_name: name, urn: counterpart.urn,
          translator: counterpart.translator, label: "#{name}, #{counterpart.translator}'s translation" }
      end

      # One aligned row per span-group (P8-1b). left is the anchor/original
      # line, right the translation; a coarse block also carries the coverage
      # fields (anchor + the covered original suffix span, and the clip note
      # when a slice shows only part of it) so a model knows one translation
      # block owns the whole Greek span, not just the one line quoted as left.
      def parallel_row(group, result, left_license, right_license)
        original = group.originals.first
        row = {
          suffix: original&.suffix || group.anchor,
          left: parallel_line(original, result.left.language, left_license),
          right: parallel_line(group.translation, result.right.language, right_license)
        }
        return row unless group.kind == :block

        row.merge!(anchor: group.anchor, covers_first: group.covers_first,
                   covers_last: group.covers_last, clipped: group.clipped)
        row[:label] = group.label if group.label
        row[:approximate] = true if group.approximate
        row.merge!(shown_first: group.shown_first, shown_last: group.shown_last) if group.clipped
        row
      end

      def parallel_line(line, language, license)
        return nil if line.nil?

        { urn: line.urn, language: language, license_class: license,
          text: line.text, withdrawn: line.withdrawn }
      end
    end
  end
end
