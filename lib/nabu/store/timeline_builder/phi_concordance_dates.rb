# frozen_string_literal: true

require "json"

require_relative "../../phi_concordance"
require_relative "metadata_dates"

module Nabu
  module Store
    module TimelineBuilder
      # The PHI concordance lane: the Latin twin of TlgConcordanceDates. The
      # Latin CTS editions (perseus-latin) date only their printed source
      # (the edition-class rows MetadataDates projects); their urns carry a
      # PHI or Stoa author number ("urn:cts:latinLit:phi0690.phi003…"),
      # and the held witness that dates Latin authors is Musisque Deoque,
      # whose file headers name each author by an MQDQ code ("VERG") with
      # the author's life dates ("70 - 19 a.") beside each work's era code.
      # The ruled table config/phi_concordance.yml (Nabu::PhiConcordance)
      # joins the two numbering systems, author by author.
      #
      # Each original-language (lat*) edition of a joined author gains one
      # derived row: axis_source "phi-concordance" — date_class "lifetime"
      # with the bounds of the author's life span when MQDQ states a clean
      # one (the work falls within the life, but the life is not the work's
      # date), else date_class "composition" with the envelope of MQDQ's own
      # era codes over that author's works (precision "era"; "saec. I p.",
      # "† 524" and "348 - post 405" are no clean span).
      # date_raw names the witness, the join and the claim: "dated by the
      # mqdq concordance (phi0690 → VERG): life 70 - 19 a.". Translations
      # date nothing; an author the table leaves unjoined mints nothing.
      # Catalog-only (metadata_json + urns + the ruled table): rebuild-safe.
      module PhiConcordanceDates
        AXIS_SOURCE = "phi-concordance"
        TARGET_URN = /\Aurn:cts:latinLit:((?:phi|stoa)\d{4})\./
        ORIGINAL_LANGUAGE = "lat"
        ERA_PRECISION = "era"
        # Query::DateBasis::LIFETIME and ::COMPOSITION (pinned by test).
        LIFETIME_CLASS = "lifetime"
        ERA_CLASS = "composition"
        BATCH = 2_000

        # MQDQ's life-span forms: "70 - 19 a.", "fere 85 - 55 a.",
        # "43 a. - 17/18 p.", "4 a.? - 65 p.", "fere 125 - 170",
        # "354 - 430". A trailing era mark governs both years unless the
        # first carries its own; no mark is CE. A doubled year ("17/18")
        # takes its later reading. Anything else ("† 66", "saec. IV",
        # "348 - post 405", "aetate Hadriani") is no clean span.
        LIFE = %r{\A(?:fere\s+)?(\d{1,4})(?:\s*(a|p)\.)?\??\s*-\s*(\d{1,4})(?:/(\d{1,4}))?(?:\s*(a|p)\.)?\??\z}

        module_function

        # {target slug => rows minted}.
        def build(catalog:, concordance: Nabu::PhiConcordance.default)
          return {} if concordance.nil?

          table = witness_table(catalog, concordance.witness)
          concordance.targets.to_h { |slug| [slug, build_target(catalog, slug, concordance, table)] }
        end

        # The per-source seam: a sync of a target or of the witness
        # re-derives the whole (small) lane; any other slug is a no-op.
        def refresh_source!(catalog:, slug:, concordance: Nabu::PhiConcordance.default)
          return 0 if concordance.nil?
          return 0 unless concordance.targets.include?(slug) || concordance.witness == slug

          catalog[:document_axes].where(axis_source: AXIS_SOURCE).delete
          build(catalog: catalog, concordance: concordance).values.sum
        end

        # Signed [not_before, not_after] for an MQDQ life-span string, or nil.
        def life_span(text)
          match = LIFE.match(text.to_s.strip) or return nil

          late_mark = match[5]
          first = signed(Integer(match[1], 10), match[2] || late_mark)
          second = signed(Integer(match[4] || match[3], 10), late_mark)
          first <= second ? [first, second] : nil
        end

        def signed(year, mark) = mark == "a" ? -year : year

        # {author code => {life:, life_raw:, era:, era_raw:}} over the live
        # witness documents: the first clean life span an author's headers
        # state, and the envelope of the works' own era envelopes.
        def witness_table(catalog, witness)
          source_id = catalog[:sources].where(slug: witness).get(:id)
          return {} if source_id.nil?

          table = Hash.new { |hash, key| hash[key] = {} }
          catalog[:documents].where(source_id: source_id, withdrawn: false)
                             .select_map(:metadata_json).each do |json|
            meta = JSON.parse(json.to_s.empty? ? "{}" : json)
            author = meta["author_id"].to_s
            next if author.empty?

            absorb(table[author], meta)
          end
          table
        end

        def absorb(entry, meta)
          if entry[:life].nil? && (life = life_span(meta["author_dates"]))
            entry[:life] = life
            entry[:life_raw] = meta["author_dates"].to_s.strip
          end
          date = meta["date"]
          return unless date.is_a?(Hash) && (date["not_before"] || date["not_after"])

          entry[:era] = envelope(entry[:era], [date["not_before"], date["not_after"]])
          (entry[:era_raw] ||= []) << date["raw"].to_s unless date["raw"].to_s.empty?
        end

        def envelope(current, bounds)
          return bounds if current.nil?

          [[current[0], bounds[0]].compact.min, [current[1], bounds[1]].compact.max]
        end

        def build_target(catalog, slug, concordance, table)
          source_id = catalog[:sources].where(slug: slug).get(:id)
          return 0 if source_id.nil?

          rows = catalog[:documents]
                 .where(source_id: source_id, withdrawn: false)
                 .where(Sequel.like(:language, "#{ORIGINAL_LANGUAGE}%"))
                 .select_map(%i[id urn]).filter_map do |id, urn|
                   textgroup = TARGET_URN.match(urn)&.[](1) or next
                   author = concordance.author_for(textgroup) or next
                   hit = table[author] or next

                   row(id, concordance.witness, textgroup, author, hit)
                 end
          rows.each_slice(BATCH) { |slice| catalog[:document_axes].multi_insert(slice) }
          rows.size
        end

        def row(document_id, witness, textgroup, author, hit)
          join = "dated by the #{witness} concordance (#{textgroup} → #{author})"
          if hit[:life]
            bounds = hit[:life]
            precision = nil
            raw = "#{join}: life #{hit[:life_raw]}"
            date_class = LIFETIME_CLASS
          elsif hit[:era]
            bounds = hit[:era]
            precision = ERA_PRECISION
            raw = "#{join}: era #{hit[:era_raw].uniq.join('; ')}"
            date_class = ERA_CLASS
          else
            return nil
          end
          not_before, not_after = Timeline.normalize_interval(*bounds, raw: raw)
          { document_id: document_id, not_before: not_before, not_after: not_after, precision: precision,
            date_class: date_class, axis_source: AXIS_SOURCE, date_raw: raw }
        end
      end
    end
  end
end
