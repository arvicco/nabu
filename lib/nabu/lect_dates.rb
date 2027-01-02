# frozen_string_literal: true

module Nabu
  # Date × band inference (P58-3): the DOCUMENT grain of lect assignment for
  # dated-but-unstaged holdings (Latin epigraphy above all). A document is
  # inferable iff:
  #
  #   1. its code resolves to a BARE anchor at source grain (a source-level
  #      override or codemap stage is already the finer statement) — a
  #      bare anchor with a script surface (yi~latn) qualifies, and the
  #      surface carries onto the inferred stage (yi:mid~latn); so does a
  #      source-level variety whose override row says stage_by_date: true
  #      (de/balt → de:new/balt) — without the flag a variety is final;
  #   2. its date interval is CLOSED (both bounds; min not_before /
  #      max not_after over its document_axes rows);
  #   3. the interval is CONTAINED IN EXACTLY ONE of the anchor's attested,
  #      banded stages — containment, never overlap: a date spanning two
  #      bands stays honestly bare. Open-ended bands are real bands
  #      (P84-3): [a, null] contains [x, y] iff a <= x, and
  #      symmetrically [null, b] iff y <= b — the registry's live open
  #      bands are lat:new and isl:mod, both [1550, null].
  #
  # apply! compiles candidates into the lect journal (basis rule:date-band,
  # note = the dating evidence) under the same discipline as LectRules: a
  # re-run supersedes its own basis; an existing (urn, code) row always wins.
  #
  # check() is the reverse audit: journal assignments whose assigned stage
  # carries a band but whose document dates fall entirely OUTSIDE it —
  # the consistency alarm for hand rulings and rule batches alike.
  class LectDates
    BASIS = "rule:date-band"

    Candidate = Data.define(:urn, :source, :code, :lect_id, :not_before, :not_after)
    CensusReport = Data.define(:candidates, :assignable, :skipped)
    ApplyOutcome = Data.define(:assigned, :skipped)
    Finding = Data.define(:urn, :code, :lect_id, :basis, :not_before, :not_after, :band)

    # const: SQLite bound-parameter comfort for the journal bulk insert
    INSERT_BATCH = 1_000

    def initialize(registry:)
      @registry = registry
    end

    # The dry-run view. +assignable+ groups candidate counts by
    # [source, code, lect_id]; +skipped+ tallies every reason a dated
    # document did NOT qualify (open_interval, spans_bands, no_banded_stages,
    # already_refined). Undated documents never enter the census.
    def census(catalog:, source: nil, lang: nil)
      candidates = []
      skipped = Hash.new(0)
      each_dated_document(catalog, source: source, lang: lang) do |row|
        verdict = classify(row)
        if verdict.is_a?(Candidate)
          candidates << verdict
        else
          skipped[verdict] += 1
        end
      end
      assignable = candidates.group_by { |c| [c.source, c.code, c.lect_id] }
                             .transform_values(&:size)
      CensusReport.new(candidates: candidates, assignable: assignable, skipped: skipped)
    end

    # The dated-document scope every date-reading lect grain shares (this
    # inference and LectRules' dates kind): one row per live document of
    # +source+ (a slug or a list) and +lang+ (a code or a list; nil = all)
    # — urn, slug, language, MIN not_before, MAX not_after over its axes
    # rows. Upstream dates only (P122-1): a silver estimate never feeds a
    # lect ruling.
    def self.dated_documents(catalog, source: nil, lang: nil)
      scope = catalog[:documents]
              .join(:sources, id: :source_id)
              .join(:document_axes, document_id: Sequel[:documents][:id])
              .exclude(Sequel[:document_axes][:axis_source] => Store::SilverDates::AXIS_SOURCE)
              # An edition-class date dates the PRINT, never the text: the
              # P164 formulae-open find (181 charters' print-year fallback
              # would band-infer medieval charters onto lat:new). Same law
              # as the silver exclusion above (P122-1). NULL class (the
              # unclassed majority) is the document's own date and stays.
              .where(Sequel.|({ Sequel[:document_axes][:date_class] => nil },
                              Sequel.~(Sequel[:document_axes][:date_class] => "edition")))
              .where(Sequel[:documents][:withdrawn] => false)
              .exclude(Sequel[:documents][:language] => nil)
      scope = scope.where(Sequel[:sources][:slug] => source) if source
      scope = scope.where(Sequel[:documents][:language] => lang) if lang
      scope.group(Sequel[:documents][:id])
           .select do
             [documents[:urn].as(:urn), sources[:slug].as(:slug), documents[:language].as(:language),
              min(document_axes[:not_before]).as(:not_before), max(document_axes[:not_after]).as(:not_after)]
           end
    end

    # Compile the census into the journal — LectRules discipline: supersede
    # this basis, then insert every candidate whose (urn, code) is not
    # already ruled (hand rulings and facet rules always win).
    def apply!(catalog:, journal:, source: nil, lang: nil, at: Time.now)
      # Supersede ONLY this run's scope. The unscoped form wiped the whole
      # inference basis, so the second per-source run deleted the first
      # source's rows (caught live: two sequential --source runs, the
      # second erased 45,869 fresh assignments).
      supersede_scope!(catalog: catalog, journal: journal, source: source, lang: lang)
      report = census(catalog: catalog, source: source, lang: lang)
      taken = journal[:lect_assignments].select_map(%i[urn code]).to_set
      fresh, held = report.candidates.partition { |c| !taken.include?([c.urn, c.code]) }
      rows = fresh.map do |c|
        { urn: c.urn, code: c.code, lect_id: c.lect_id, basis: BASIS,
          note: "dated #{c.not_before}..#{c.not_after}", created_at: at }
      end
      rows.each_slice(INSERT_BATCH) { |slice| journal[:lect_assignments].multi_insert(slice) }
      ApplyOutcome.new(assigned: fresh.size, skipped: held.size)
    end

    # The forward audit: every document the inference would stage that
    # carries NO journal row for its code — date-band inference never ran
    # over it (a sync runs it for its own source, as infer-dates and the
    # rebuild do; a sync whose staging failed warned and left it pending).
    # A row of any basis means the document was ruled, so it is not
    # pending. +journal+ nil (no journal yet) leaves every candidate pending.
    def uncompiled(catalog:, journal:, source: nil)
      taken = journal ? journal[:lect_assignments].select_map(%i[urn code]).to_set : Set.new
      census(catalog: catalog, source: source).candidates.reject { |c| taken.include?([c.urn, c.code]) }
    end

    # The reverse audit: every journal assignment whose stage carries a band
    # and whose document interval falls entirely outside it. Bandless lects,
    # undated documents, and half-open intervals that still touch the band
    # are never findings. Open-ended bands (P84-3) are audited on their
    # bounded side — a null bound excludes nothing.
    def check(catalog:, journal:)
      findings = []
      journal[:lect_assignments].each do |assignment|
        lect = @registry.lect(assignment[:lect_id])
        band = lect&.band
        next unless band && (band[0] || band[1])

        bounds = document_bounds(catalog, assignment[:urn])
        next unless bounds

        not_before, not_after = bounds
        outside = (not_before && band[1] && not_before > band[1]) ||
                  (not_after && band[0] && not_after < band[0])
        next unless outside

        findings << Finding.new(urn: assignment[:urn], code: assignment[:code],
                                lect_id: assignment[:lect_id], basis: assignment[:basis],
                                not_before: not_before, not_after: not_after, band: band)
      end
      findings
    end

    private

    # Supersede the inference basis WITHIN the run's scope only: scoped to
    # a source, the deletes cover that source's documents (fetched from the
    # catalog in slices — the journal is a separate db, so no cross-db
    # join); scoped to a lang, the code narrows them; unscoped, the whole
    # basis supersedes as before. Stale rows for documents no longer
    # assignable still go, because the scope covers ALL the source's
    # documents, not only the current candidates.
    def supersede_scope!(catalog:, journal:, source:, lang:)
      scope = journal[:lect_assignments].where(basis: BASIS)
      scope = scope.where(code: lang) if lang
      return scope.delete unless source

      docs = catalog[:documents].join(:sources, id: :source_id)
                                .where(Sequel[:sources][:slug] => source)
                                .select_map(Sequel[:documents][:urn])
      docs.each_slice(INSERT_BATCH) do |urns|
        scope.where(urn: urns).delete
      end
    end

    # Yields one row per dated document: urn, source slug, language, and the
    # closed-hull bounds (MIN not_before, MAX not_after over its axes rows).
    def each_dated_document(catalog, source:, lang:, &)
      self.class.dated_documents(catalog, source: source, lang: lang).each(&)
    end

    # The document census keeps its historical tally: a date no band
    # contains counts under spans_bands there (the finer :outside_bands is
    # the shelf grain's reason — Nabu::LectShelfDates).
    def classify(row)
      verdict = infer(code: row[:language], source: row[:slug],
                      not_before: row[:not_before], not_after: row[:not_after])
      return verdict == :outside_bands ? :spans_bands : verdict if verdict.is_a?(Symbol)

      Candidate.new(urn: row[:urn], source: row[:slug], code: row[:language], lect_id: verdict,
                    not_before: row[:not_before], not_after: row[:not_after])
    end

    public

    # The classification core every grain shares (documents here, dictionary
    # shelves in Nabu::LectShelfDates): one interval for one (code, source)
    # answers the stage id it is inferable into, or the Symbol reason it is
    # not — :unresolvable, :already_refined, :open_interval,
    # :reversed_interval, :no_banded_stages, :spans_bands (no single band
    # contains it but it touches some — it straddles stages, or a shared
    # edge year sits in both closed bands), :outside_bands (it touches no
    # band at all).
    def infer(code:, source:, not_before:, not_after:)
      match = Nabu::Lects.parse_id(@registry.resolve(code, source: source))
      return :unresolvable unless match
      return :already_refined if match[:stage] || match[:ortho]
      # A variety is a finer source-grain statement unless its override row
      # opts the stage into the date (stage_by_date: true — the Baltic
      # German press, de/balt over 1802–1939 issues). Stageless register
      # rulings without the flag (cantus lat/ecc) exist precisely to stop
      # date-band staging, so they stay refined.
      return :already_refined if match[:variety] && !@registry.stage_by_date?(source, code)
      return :open_interval unless not_before && not_after
      # A backwards interval (the 2026-08-04 iip find) satisfies containment
      # vacuously — it is a dating defect upstream, never evidence.
      return :reversed_interval if not_before > not_after

      bands = banded_stages(match[:anchor])
      return :no_banded_stages if bands.empty?

      containing = bands.select do |stage|
        band_contains?(stage.band, not_before: not_before, not_after: not_after)
      end
      unless containing.size == 1
        touched = bands.any? { |stage| band_overlaps?(stage.band, not_before: not_before, not_after: not_after) }
        return touched ? :spans_bands : :outside_bands
      end

      # The resolution may carry a script SURFACE the stage leaves open (a
      # surface-only override: ppchy yi~latn, papyri egy~latn) — it rides
      # onto the inferred stage (yi:mid~latn), the id the override would
      # state had it named the stage; dropping it would strip the surface
      # claim from exactly the dated documents. An opted-in variety rides
      # the same way (de/balt → de:new/balt), ahead of the surface as the
      # id grammar orders them.
      variety = match[:variety] ? "/#{match[:variety]}" : ""
      surface = match[:script] ? "~#{match[:script]}" : ""
      "#{containing.first.id}#{variety}#{surface}"
    end

    private

    # A closed document interval against a possibly open-ended band: a null
    # bound constrains nothing on its side (P84-3). A band with BOTH bounds
    # null never reaches here — banded_stages requires at least one.
    def band_contains?(band, not_before:, not_after:)
      (band[0].nil? || band[0] <= not_before) && (band[1].nil? || not_after <= band[1])
    end

    # Does the interval touch the band at all? Separates an interval that
    # straddles stages (spans) from one no stage reaches (outside).
    def band_overlaps?(band, not_before:, not_after:)
      (band[0].nil? || not_after >= band[0]) && (band[1].nil? || not_before <= band[1])
    end

    # The anchor's attested stages with at least one band bound —
    # reconstructed stages are never date-inference targets (a date puts an
    # attested document in an attested slice, never in a reconstruction),
    # and a bound-less band would contain everything vacuously.
    def banded_stages(anchor)
      @banded ||= {}
      @banded[anchor] ||= @registry.stages_of(anchor).select do |stage|
        stage.mode == :attested && stage.band && (stage.band[0] || stage.band[1])
      end
    end

    def document_bounds(catalog, urn)
      document = catalog[:documents].first(urn: urn)
      return nil unless document

      upstream = Store::SilverDates.upstream(catalog[:document_axes]) # P122-1: no estimates
      row = upstream
            .where(document_id: document[:id])
            .select { [min(:not_before).as(:not_before), max(:not_after).as(:not_after)] }
            .first
      return nil unless row && (row[:not_before] || row[:not_after])

      [row[:not_before], row[:not_after]]
    end
  end
end
