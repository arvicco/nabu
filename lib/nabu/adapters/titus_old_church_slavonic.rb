# frozen_string_literal: true

require_relative "titus_levels_adapter"

module Nabu
  module Adapters
    # TITUS Old Church Slavonic texts — the two Glagolitic fragments TITUS
    # serves as open text pages under /texte/etcs/slav/aksl/ (J. W. Goethe-
    # Universität Frankfurt, Prof. Jost Gippert), data entry by Jos Schaeken:
    # the Kiev Folia (the Kiev Missal, seven leaves of a Roman-rite
    # sacramentary) and the Prague Fragments (two leaves of Byzantine-rite
    # hymns), each in a diplomatic line-by-line edition after the facsimiles.
    # Language `chu` throughout.
    #
    # == Terms and the credit duty
    #
    # Every page states: "Copyright TITUS Project, Frankfurt a/M … No parts
    # of this document may be republished in any form without prior
    # permission by the copyright holder." Held on the TITUS family terms
    # (the titus-avestan mechanisms verbatim): `grant_required: true` guards
    # the fetch right; license_class `nc` + the manifest +credit+ line carry
    # the display duty.
    #
    # == Delivery grains (census 2026-12-24) and the reconciliation
    #
    # The TITUS text index (texte2.htm, "Old Church Slavonic") lists nine
    # items. Accepted: the Kiev Folia (kievfol/kievf.htm) and the Prague
    # Fragments (praglist/pragl.htm) — one page per leaf, linked by the
    # "Next part" arrow (the index frames carry a single Codex button, no
    # option list): kievf001–007 (kievf008 answers 404) and pragl001–002
    # (pragl002 carries no Next part) — 9 pages. Accepted grain: a page
    # carrying a run of the Cyrillic lane is one document; a page with none
    # skips by rule (discovery_skips). EXPECTED FIRST SYNC: 9 pages → 9
    # documents.
    #
    # Rejected, never walked:
    # - Codex Assemanianus (asseman/) and Savvina kniga (savvina/): TWINS of
    #   the held ccmh documents — the same data entry ("prepared by Jouku
    #   Lindstedt, Helsinki 2006", after Kurz and Ščepkin), rendered here in
    #   Unicode Cyrillic + Glagolitic from the CCMH 7-bit transliteration
    #   (ccmh's `*k$nIg&I !rodstva` = TITUS's `Кьнігъі р҃одства`, Mt 1.1);
    # - Codex Suprasliensis, Marianus, Zographensis: the same Helsinki data
    #   entry, held in ccmh;
    # - Vita Constantini / Vita Methodii: served only under /texte/etcc/,
    #   which robots bars for all agents — held in ccmh besides;
    # - the framesets and index frames: navigation.
    # The Kiev Folia are ALSO held as torot's `kiev-mis` (the treebank's
    # sentence-grain normalized edition): an alternative edition — this one
    # is Schaeken's diplomatic line-by-line text with the Glagolitic — kept
    # beside it by the never-dedupe-editions rule.
    #
    # == Lanes and units (see Nabu::Adapters::TitusLevelsParser)
    #
    # The text lane is TITUS's Cyrillic transliteration `cyab*` (`cyabx*` a
    # hyphen-broken word fragment); the Glagolitic rendering of the same
    # line (`rgabx*`) rides the `glagolitic` annotation. Unit: the
    # manuscript LINE (Level 4), anchored "Fol.Kiev._1_b_3" (folio, side,
    # line); the Folio header rides the `folio` location.
    #
    # == Dating and place: deliberately none
    #
    # The headers state only the facsimile editions' years (Grunskij 1905,
    # Vondrák 1904, Lysaght 1982) and the data-entry dates — never a
    # manuscript date; the leaves' 10th/11th-century datings are
    # scholarship, not a header. No claim.
    class TitusOldChurchSlavonic < TitusLevelsAdapter
      SLUG = "titus-old-church-slavonic"
      LANGUAGE = "chu" # Old Church Slavonic
      NAME = "TITUS Old Church Slavonic Texts"
      TITLE = "Old Church Slavonic"

      BASE_URL = "https://titus.uni-frankfurt.de/texte/etcs/slav/aksl/"

      LANES = TitusLevelsParser::Lanes.new(prefixes: %w[cyab], text_flavors: "x",
                                           others: { /\Argabx?\d+\z/ => "glagolitic" })

      # census: the open Old Church Slavonic editions on texte2.htm that no
      # held source carries as the same data entry, 2026-12-24 (names and
      # data entry verbatim from the index)
      EDITIONS = {
        "kievfol" => Edition.new(path: "kievfol/kievf.htm", prefix: "kievf", name: "The Kiev Folia",
                                 editors: "J. Schaeken (Leiden)", credit_name: "Schaeken"),
        "praglist" => Edition.new(path: "praglist/pragl.htm", prefix: "pragl", name: "The Prague Fragments",
                                  editors: "J. Schaeken (Leiden)", credit_name: "Schaeken")
      }.freeze

      LICENSE = "gated — contact TITUS for a license grant; held on the TITUS family terms: one " \
                "retrieval, local research use only, no redistribution; TITUS and the editors " \
                "clearly indicated wherever displayed"

      CREDIT = "TITUS (J. Gippert, Frankfurt) — Old Church Slavonic text editions, data entry " \
               "J. Schaeken (each document names its edition's editors)."
    end
  end
end
