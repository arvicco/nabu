# frozen_string_literal: true

require "yaml"
require_relative "lect_dates"

module Nabu
  # The facet→lect rules compiler (P58-2): owner-ratified declarative rules
  # (config/lect_facet_rules.yml) mapping one source-set's facet values onto
  # lects — the DOCUMENT-GROUP grain of lect assignment (a period label, a
  # corpus slice). Rules are COMPILED into per-document journal rows
  # (Store::LectJournal, basis "rule:<id>", note = the verbatim facet value
  # as evidence), never resolved live: resolve() stays pure, every
  # assignment is inspectable in one place, and a re-run supersedes exactly
  # its own basis while an existing (urn, code) row — a hand ruling, another
  # rule — is never overwritten.
  #
  # Matching: #normalize_value strips parentheticals ("Old Babylonian
  # (ca. 1900-1600 BC)" → "Old Babylonian") and a trailing cataloguer's "?"
  # then requires an EXACT map-key match. Compound datings normalize to
  # something no key matches — deliberately unmatched, reported, bare.
  # Two rule kinds (P59-2):
  # - "map" (the default): facet value → lect id, one journal row per doc.
  # - "compose": a VARIETY refined onto existing stage rows in place, the
  #   label matched by prefix (match_prefix) or exactly (match_values) — the
  #   eBL akk/lit shape ("CANONICAL"-prefixed genre + an akk:na row →
  #   akk:na/lit). The refined row keeps its base rule's basis, so its
  #   supersede lifecycle stays the base rule's: re-running the base rule
  #   un-composes, re-running the compose rule re-refines — compose rules
  #   therefore run LAST (file order IS run order). Owner rows are never
  #   rewritten; stages outside +onto+ and stage-less docs are skipped.
  # - "dates": the document's OWN date places it — every document of the
  #   rule's code and sources whose closed date interval (the hull
  #   date-band inference reads, LectDates.dated_documents: upstream dates
  #   only, never a print year) sits inside +years+ goes to +target+, the
  #   note transcribing the date. For a node the code's own anchor cannot
  #   reach by inference (a child anchor: Classical Armenian's xcl →
  #   Middle Armenian axm). +years+ must sit inside the target's registry
  #   band (#validate!) — the rule narrows the registry, never widens it.
  #   No facet; runs with the map rules, before date-band inference.
  #
  # A map rule may name the rules it YIELDS TO (+yields_to+): a document
  # one of them matches is never this rule's, whether or not that rule has
  # compiled yet — so the outcome does not hang on run order (the rea
  # dialect rule yields to the rea stage rule: compiled first, it used to
  # leave a dialect-only row on a late text the stage rule then skipped).
  class LectRules
    Rule = Data.define(:id, :sources, :code, :facet, :map, :tier, :note,
                       :kind, :match_prefix, :match_values, :variety, :onto, :target, :years, :yields_to) do
      def initialize(id:, sources:, code:, facet:, map: nil, tier: nil, note: nil,
                     kind: "map", match_prefix: nil, match_values: nil, variety: nil, onto: nil,
                     target: nil, years: nil, yields_to: [])
        super
      end

      def dates?
        kind == "dates"
      end

      # The census label of a dates rule's window ("dated 1100–1700").
      def window_label
        "dated #{years[0]}–#{years[1]}"
      end

      # A compose rule's label test over the normalized facet value: the
      # exact list when +match_values+ is given (a source whose compound
      # labels begin with a plain one), else the prefix.
      def composes?(normalized)
        return match_values.include?(normalized) if match_values

        normalized.start_with?(match_prefix)
      end

      def compose?
        kind == "compose"
      end
    end
    CensusReport = Data.define(:matched, :unmatched, :assignable)
    ApplyOutcome = Data.define(:assigned, :skipped)

    # const: SQLite bound-parameter comfort for the journal bulk insert
    INSERT_BATCH = 1_000

    # nil when the rules file is absent (the feature-module posture: no
    # file, no rules, no behavior change).
    # +path+ may be one file or an overlay pair (P71-0, owner-ruled
    # 2026-08-11): rules concat in path order with SAME-ID replacement,
    # so a local/config/ rule overrides its project namesake in place
    # and local-only rules append. nil when no file exists.
    def self.load(path)
      paths = Array(path).select { |p| File.file?(p) }
      return nil if paths.empty?

      merged = paths.each_with_object({}) do |file, by_id|
        raw = YAML.safe_load_file(file) || {}
        (raw["rules"] || []).each { |entry| by_id[entry.fetch("id")] = entry }
      end
      rules = merged.values.map do |entry|
        kind = entry.fetch("kind", "map")
        Rule.new(id: entry.fetch("id"), sources: Array(entry["sources"]).map(&:to_s),
                 code: entry.fetch("code"), facet: kind == "dates" ? entry["facet"] : entry.fetch("facet"),
                 map: entry["map"], tier: entry["tier"], note: entry["note"],
                 kind: kind, match_prefix: entry["match_prefix"],
                 match_values: entry["match_values"] && Array(entry["match_values"]).map(&:to_s),
                 variety: entry["variety"], onto: entry["onto"] && Array(entry["onto"]).map(&:to_s),
                 target: entry["target"], years: entry["years"] && Array(entry["years"]),
                 yields_to: Array(entry["yields_to"]).map(&:to_s))
      end
      new(rules: rules)
    end

    def self.normalize_value(raw)
      raw.to_s.gsub(/\([^)]*\)/, " ").gsub(/\s+/, " ").strip.sub(/\s*\?\z/, "")
    end

    def initialize(rules:)
      @rules = rules
    end

    attr_reader :rules

    def find(id)
      rules.find { |rule| rule.id == id }
    end

    # Every target must be a lect the registry defines — the same
    # never-silently-coerced rule the journal CLI enforces, applied to the
    # whole file before any census or write. A compose rule validates its
    # variety on the anchor AND every composed stage/variety compound.
    def validate!(registry)
      rules.each do |rule|
        validate_window!(rule, registry) if rule.dates?
        targets =
          if rule.dates?
            [rule.target].compact
          elsif rule.compose?
            ["#{rule.code}/#{rule.variety}"] +
              Array(rule.onto).flat_map { |stage| [stage, "#{stage}/#{rule.variety}"] }
          else
            (rule.map || {}).values
          end
        raise Nabu::Error, "lect rule #{rule.id}: no targets at all" if targets.empty?

        rule.yields_to.each do |id|
          next if find(id)

          raise Nabu::Error, "lect rule #{rule.id}: yields to #{id.inspect}, which the file does not define"
        end

        targets.each do |target|
          next if registry.lect(target)

          raise Nabu::Error, "lect rule #{rule.id}: target #{target.inspect} " \
                             "is not defined in the nabu-lects registry"
        end
      end
    end

    # The dry-run view: {[normalized value, lect] => docs} for map hits,
    # {normalized value => docs} for misses, and the assignable total —
    # counted over DISTINCT documents (a document with a duplicated facet
    # row censuses once). A compose rule needs the +journal+ to bucket its
    # candidates by their CURRENT stage row (composable / owner-ruled /
    # off-stage / rowless).
    def census(rule, catalog:, journal: nil)
      return compose_census(rule, catalog: catalog, journal: journal) if rule.compose?
      return dates_census(rule, catalog: catalog) if rule.dates?

      matched = Hash.new(0)
      unmatched = Hash.new(0)
      each_candidate(rule, catalog) do |_urn, normalized, lect_id|
        if lect_id
          matched[[normalized, lect_id]] += 1
        else
          unmatched[normalized] += 1
        end
      end
      CensusReport.new(matched: matched, unmatched: unmatched, assignable: matched.values.sum)
    end

    # Compile the rule into the journal: supersede the rule's own prior rows,
    # then insert one row per matched document — EXCEPT documents that
    # already carry a (urn, code) assignment from any other basis (hand
    # rulings and sibling rules always win; counted as skipped). Compose
    # rules refine in place instead (class note).
    def apply!(rule, catalog:, journal:, at: Time.now)
      return compose_apply(rule, catalog: catalog, journal: journal) if rule.compose?

      Store::LectJournal.supersede_basis!(journal, basis: basis_for(rule))
      rows = []
      each_assignment(rule, catalog) do |urn, note, lect_id|
        rows << { urn: urn, code: rule.code, lect_id: lect_id, basis: basis_for(rule),
                  note: note, created_at: at }
      end
      taken = journal[:lect_assignments].where(code: rule.code).select_map(:urn).to_set
      fresh = rows.reject { |row| taken.include?(row[:urn]) }
      fresh.each_slice(INSERT_BATCH) { |slice| journal[:lect_assignments].multi_insert(slice) }
      ApplyOutcome.new(assigned: fresh.size, skipped: rows.size - fresh.size)
    end

    def basis_for(rule)
      "rule:#{rule.id}"
    end

    private

    # One yield per document the (map or dates) rule assigns: urn, the
    # journal note (the verbatim facet value, or the document's own date),
    # the target lect.
    def each_assignment(rule, catalog)
      if rule.dates?
        each_dated_candidate(rule, catalog) do |row, verdict|
          yield row[:urn], "dated #{row[:not_before]}..#{row[:not_after]}", rule.target if verdict == :inside
        end
      else
        each_candidate(rule, catalog) do |urn, normalized, lect_id|
          yield urn, normalized, lect_id if lect_id
        end
      end
    end

    # A dates rule's window must be closed and sit inside its target's
    # registry band — the rule transcribes the registry, never widens it.
    def validate_window!(rule, registry)
      years = rule.years
      unless years.is_a?(Array) && years.size == 2 && years.all?(Integer) && years[0] <= years[1]
        raise Nabu::Error, "lect rule #{rule.id}: years must be [first, last] (got #{years.inspect})"
      end

      band = registry.lect(rule.target.to_s)&.band
      return if band && (band[0].nil? || band[0] <= years[0]) && (band[1].nil? || years[1] <= band[1])

      raise Nabu::Error, "lect rule #{rule.id}: years #{years.inspect} sit outside the band " \
                         "#{band.inspect} of #{rule.target.inspect} in the nabu-lects registry"
    end

    # Every dated document of the rule's code and sources with its verdict:
    # :inside (the closed interval sits inside +years+), :outside, :open.
    def each_dated_candidate(rule, catalog)
      first, last = rule.years
      LectDates.dated_documents(catalog, source: rule.sources, lang: rule.code).each do |row|
        not_before = row[:not_before]
        not_after = row[:not_after]
        verdict =
          if not_before.nil? || not_after.nil? || not_before > not_after then :open
          elsif first <= not_before && not_after <= last then :inside
          else :outside
          end
        yield row, verdict
      end
    end

    def dates_census(rule, catalog:)
      matched = Hash.new(0)
      unmatched = Hash.new(0)
      each_dated_candidate(rule, catalog) do |_row, verdict|
        case verdict
        when :inside then matched[[rule.window_label, rule.target]] += 1
        when :outside then unmatched["dated outside #{rule.window_label.delete_prefix('dated ')}"] += 1
        else unmatched["open interval"] += 1
        end
      end
      CensusReport.new(matched: matched, unmatched: unmatched, assignable: matched.values.sum)
    end

    # The compose walk: one yield per candidate doc whose normalized facet
    # value carries the rule's prefix (or is one of its exact labels), with its CURRENT (urn, code) journal
    # row (or nil). Shared by census and apply.
    def each_compose_candidate(rule, catalog, journal)
      each_candidate(rule, catalog) do |urn, normalized, _|
        next unless rule.composes?(normalized)

        row = journal && journal[:lect_assignments].first(urn: urn, code: rule.code)
        yield urn, normalized, row
      end
    end

    # +journal+ nil (a dry run before any journal exists) reports every
    # candidate as rowless — honest, never a guess.
    def compose_census(rule, catalog:, journal:)
      matched = Hash.new(0)
      unmatched = Hash.new(0)
      each_compose_candidate(rule, catalog, journal) do |_urn, normalized, row|
        case compose_verdict(rule, row)
        in :compose then matched[[normalized, composed_id(row[:lect_id], rule.variety)]] += 1
        in :done then matched[[normalized, row[:lect_id]]] += 1
        in Symbol => reason then unmatched[reason.to_s.tr("_", " ")] += 1
        end
      end
      CensusReport.new(matched: matched, unmatched: unmatched, assignable: matched.values.sum)
    end

    # Refine in place: lect_id gains "/<variety>" (before any ~script
    # surface — #composed_id), the note gains the evidence, basis stays the
    # base rule's (class note). Idempotent — an already-composed row is
    # :done, never re-written.
    def compose_apply(rule, catalog:, journal:)
      assigned = 0
      skipped = 0
      each_compose_candidate(rule, catalog, journal) do |_urn, normalized, row|
        if compose_verdict(rule, row) == :compose
          journal[:lect_assignments].where(id: row[:id]).update(
            lect_id: composed_id(row[:lect_id], rule.variety),
            note: "#{row[:note]} · +#{rule.variety} (#{basis_for(rule)}): #{normalized}"
          )
          assigned += 1
        else
          skipped += 1
        end
      end
      ApplyOutcome.new(assigned: assigned, skipped: skipped)
    end

    # The stage and variety verdicts read the id WITHOUT its script/ortho
    # surface (a date-band row keeps the override's ~latn: yi:mid~latn is
    # the yi:mid stage).
    def compose_verdict(rule, row)
      return :no_stage_row if row.nil?

      stage_id, = split_surface(row[:lect_id])
      return :done if stage_id.end_with?("/#{rule.variety}") &&
                      rule.onto.include?(stage_id.delete_suffix("/#{rule.variety}"))
      return :owner_ruled unless row[:basis].start_with?("rule:")
      return :stage_outside_onto unless rule.onto.include?(stage_id)

      :compose
    end

    # The variety lands in its grammar slot (Lects::ID_PATTERN:
    # anchor:stage/variety~script@ortho), BEFORE any surface tail —
    # yi:mid~latn composes to yi:mid/west~latn, never yi:mid~latn/west.
    def composed_id(lect_id, variety)
      stage_id, surface = split_surface(lect_id)
      "#{stage_id}/#{variety}#{surface}"
    end

    # [stage part, surface tail] — the tail is the ~script/@ortho suffix
    # ("" when the id carries none).
    def split_surface(lect_id)
      at = lect_id.index(/[~@]/) or return [lect_id, ""]
      [lect_id[0...at], lect_id[at..]]
    end

    # One yield per DISTINCT (document, facet-value) candidate: documents of
    # the rule's code, in the rule's sources, carrying the rule's facet.
    # NOTE the verbatim value is normalized before both map lookup and note.
    def each_candidate(rule, catalog)
      seen = yielded_urns(rule, catalog)
      catalog[:documents]
        .join(:sources, id: :source_id)
        .join(:document_facets, document_id: Sequel[:documents][:id])
        .where(Sequel[:sources][:slug] => rule.sources,
               Sequel[:documents][:language] => rule.code,
               Sequel[:documents][:withdrawn] => false,
               Sequel[:document_facets][:facet] => rule.facet)
        .select(Sequel[:documents][:urn], Sequel[:document_facets][:value])
        .each do |row|
          next unless seen.add?(row[:urn])

          normalized = self.class.normalize_value(row[:value])
          yield row[:urn], normalized, (rule.map || {})[normalized]
        end
    end

    # The documents the rules +rule+ yields to would assign (class note).
    def yielded_urns(rule, catalog)
      rule.yields_to.each_with_object(Set.new) do |id, urns|
        other = find(id) or next
        each_candidate(other, catalog) { |urn, _normalized, lect_id| urns << urn if lect_id }
      end
    end
  end
end
