# frozen_string_literal: true

module Nabu
  # The uncertainty doctrine core (P76 U-1 — survey §4): three house
  # tiers **certain · probable · uncertain** (the Pleiades/LPF lineage),
  # mapped from each carrier's own vocabulary at RENDER TIME only — never a
  # storage substitution. The axioms every consumer composes:
  #
  # - **Absence is not a tier**: undated/unplaced/unstaged stay honest
  #   absences; an unknown upstream word maps to nil, never guessed.
  # - **Precision is not certainty**: width words (exact/range/year/period)
  #   carry NO tier — only genuine doubt words do.
  # - **Certain is silent; deviation is labeled; the upstream word rides
  #   verbatim** beside the house word in every gloss and payload.
  #
  # Surfaces: cards call #gloss (one parenthetical after the affected
  # value, nil = no ink); MCP payloads call #payload (a `certainty` object
  # merged only below certain — the credit_field empty-hash idiom, so
  # existing payloads stay byte-identical); specialized renders ("ca." on
  # a band span, "(script uncertain)" on the artifact line) read #tier and
  # keep their own surface idiom.
  module Certainty
    TIERS = %w[certain probable uncertain].freeze

    # Width vocabulary of the timeline precision column — the not_before/
    # not_after interval already expresses width; these words carry no
    # doubt (live census 2026-08-12: period/range/regnal-year/exact/
    # regnal-reign/year/reign/century all width).
    PRECISION_WIDTH_WORDS = %w[exact range year period regnal-year regnal-reign reign century].freeze

    # The genuinely graded precision words (same census): HGV's high/low,
    # the medium between them, and circa (the approximation family — the
    # band_note "ca." lineage). Anything else — width words above, era
    # markers like "am" (anno mundi), tomorrow's unknowns — maps to nil,
    # honestly ungraded, never guessed.
    PRECISION_GRADES = {
      "high" => "certain", "medium" => "probable", "circa" => "probable", "low" => "uncertain"
    }.freeze

    # The survey §4.2 mapping, one lambda per carrier: upstream word →
    # house tier, nil = no tier (width, or an unmapped word — honest).
    # CIGS accuracy joins in U-4 once the grade semantics are confirmed
    # against CDLJ 2021-1 (the survey's flagged [claimed]).
    CARRIERS = {
      places_certainty: ->(word) { { "high" => "certain", "low" => "probable" }[word] },
      cataloguer_query: ->(word) { "probable" if word == "?" },
      hgv_precision: ->(word) { PRECISION_GRADES[word] },
      date_approximation: ->(word) { PRECISION_GRADES[word] },
      band_note: ->(word) { "probable" if word.to_s.match?(/approximate|conventional/i) },
      lect_tier: ->(word) { { "certain" => "certain", "approximation" => "probable" }[word] },
      lect_fold: ->(_word) { "probable" },
      script_uncertain: ->(word) { "uncertain" if word == "uncertain" },
      kaikki_tag: ->(word) { "uncertain" if word == "uncertain" },
      pleiades_association: lambda { |word|
        { "certain" => "certain", "less-certain" => "probable", "uncertain" => "uncertain" }[word]
      }
    }.freeze

    # How each carrier names itself in a gloss — the upstream word verbatim,
    # in the carrier's own idiom.
    LABELS = {
      places_certainty: ->(word) { %(registry "#{word}") },
      cataloguer_query: ->(_word) { %(cataloguer's "?") },
      hgv_precision: ->(word) { %(hgv "#{word}") },
      date_approximation: ->(word) { String(word) },
      band_note: ->(word) { String(word) },
      lect_tier: ->(word) { String(word) },
      lect_fold: ->(word) { %(#{word} → und fold) },
      script_uncertain: ->(_word) { "script_uncertain" },
      kaikki_tag: ->(word) { %(kaikki "#{word}") },
      pleiades_association: ->(word) { %(pleiades "#{word}") }
    }.freeze

    # The approximation word any source's date may carry ("Around 1362",
    # "c. 1200" — the timeline's precision "circa"): a house word, not the
    # papyri's HGV grade, so it rides its own neutral carrier.
    CIRCA = "circa"

    module_function

    # The carrier of a timeline precision word: :date_approximation for
    # "circa", else :hgv_precision (the HGV/TEI @precision grades
    # high/medium/low and the width words).
    def date_carrier(precision)
      precision == CIRCA ? :date_approximation : :hgv_precision
    end

    # The house tier for (+carrier+, +upstream+): "certain"/"probable"/
    # "uncertain", or nil (no tier — width words, unmapped words). An
    # unknown carrier is a programming error, loudly.
    def tier(carrier, upstream)
      mapper = CARRIERS[carrier] or
        raise ArgumentError, "unknown certainty carrier #{carrier.inspect} " \
                             "(known: #{CARRIERS.keys.join(', ')})"
      mapper.call(upstream)
    end

    # The card parenthetical: "<tier> — <carrier's label>", nil when
    # certain or tier-less (no ink — the render axiom). +detail:+ prefixes
    # caller context ("rule akk-period") before the upstream word.
    def gloss(carrier, upstream, detail: nil)
      house = tier(carrier, upstream)
      return nil if house.nil? || house == "certain"

      label = LABELS.fetch(carrier).call(upstream)
      label = "#{detail}, #{label}" if detail
      "#{house} — #{label}"
    end

    # The MCP shape: {} at certain/tier-less (merged payloads stay
    # byte-identical — the empty-hash idiom), else one structured object,
    # upstream verbatim.
    def payload(carrier, upstream)
      house = tier(carrier, upstream)
      return {} if house.nil? || house == "certain"

      { certainty: { tier: house, upstream: upstream.to_s, carrier: carrier.to_s.tr("_", "-") } }
    end
  end
end
