# frozen_string_literal: true

require_relative "lexlep_words"
require_relative "tir"

module Nabu
  module Adapters
    # The TIR dictionary adapter: the Word and Morpheme pages of the
    # Thesaurus Inscriptionum Raeticarum (tir.univie.ac.at, ed. Schumacher/
    # Salomon/Kluge/Bajc/Braun) as the Raetic (xrr) dictionary shelf — the
    # editors' lexicon of every word form attested in the Raetic
    # inscriptions, with its grammar, lemma, morphemic analysis, meaning
    # and the etymological Commentary (Etruscan comparanda, the Latin and
    # Celtic onomastic parallels, the attestation lists).
    #
    # A SIBLING source of `tir` (the inscriptions, :passages), as
    # lexlep-words is of lexlep: the same wiki-template family, WikiFetch
    # path and entry shape — this class is LexlepWords with the TIR wiki's
    # values (api, language map, slug, cover language, manifest). One
    # licensing posture with `tir` (Adapters::Tir quotes every layer
    # verbatim; class nc, confirmed by the maintainer's reply by email,
    # C. Salomon, 2026-07-20).
    #
    # Census via api.php categoryinfo 2026-12-26: Word 155 · Morpheme 11.
    # Word 155 = 154 entries + the wiki's "unknown" hub page (no {{word}}
    # block — skipped by rule and counted in discovery_skips); Morpheme 11
    # = 11 entries. No title is shared between the two categories.
    #
    # Entry language: the page's language param through Tir::LANGUAGE_MAP
    # (Raetic → xrr); a list ("Raetic, Etruscan" on the morphemes that
    # Raetic shares with Etruscan) takes its first named language, the
    # whole list stays verbatim in the body. The editors' internal
    # "problem" notes and check levels are workflow, not content: omitted.
    class TirWords < LexlepWords
      WIKI = Tir

      DICTIONARY_SLUG = "tir-words"
      LANGUAGE = "xrr" # Raetic
      TITLE = "Thesaurus Inscriptionum Raeticarum — Words and Morphemes"

      MANIFEST = Nabu::SourceManifest.new(
        id: "tir-words",
        name: "Thesaurus Inscriptionum Raeticarum — Raetic words and morphemes (Univ. Vienna)",
        license: Tir::MANIFEST.license,
        license_class: "nc",
        upstream_url: "https://tir.univie.ac.at",
        parser_family: "wiki-template"
      )

      def self.manifest
        MANIFEST
      end
    end
  end
end
