# frozen_string_literal: true

require_relative "sefaria_lexicon"

module Nabu
  module Adapters
    # Ernest Klein, *A Comprehensive Etymological Dictionary of the Hebrew
    # Language for Readers of English* (Carta, Jerusalem, 1987) as Sefaria
    # serves it (lexicon "Klein Dictionary"): Hebrew words of every period —
    # Biblical, post-Biblical, medieval and modern — with their etymologies
    # (the entry "Notes") and derivatives.
    #
    # Language: the shelf is heb (Hebrew, all periods — Klein's own scope);
    # the period labels Klein prints per entry and per sense (NH new
    # Hebrew, PBH post-Biblical, MH medieval, BH Biblical, FW foreign word)
    # ride the entry annotation "labels" verbatim. heb is not on the NFC
    # exemption list, so the text is NFC (the house rule; every Klein body
    # in the dump already is).
    #
    # == Counts (dry parse of the 2026-12-12 dump)
    #
    # 31,111 entries (Sefaria's lexicon collection holds 31,111 — no
    # residue), 0 errored; 2,656 citation rows (2,654 onto the held oshb
    # text); 68,435 crossrefs, nearly all Klein → Klein (the derivation
    # chains of the Notes; 5 of them from refs lists alone).
    #
    # == Licence (Sefaria version record, read 2026-12-13)
    #
    # /api/texts/versions/Klein_Dictionary: versionTitle "Carta Jerusalem;
    # 1st edition, 1987", license "CC-BY-NC", digitizedBySefaria true →
    # class nc; credit Sefaria and Carta Jerusalem.
    class Klein < SefariaLexicon
      MANIFEST = Nabu::SourceManifest.new(
        id: "klein",
        name: "Klein, A Comprehensive Etymological Dictionary of the Hebrew Language (1987) — Sefaria",
        license: "CC BY-NC (Sefaria version record: \"Carta Jerusalem; 1st edition, 1987\", license \"CC-BY-NC\", " \
                 "digitized by Sefaria; credit Sefaria, sefaria.org, and Carta Jerusalem)",
        license_class: "nc",
        upstream_url: SefariaLexiconFetch::DUMP_URL,
        parser_family: "sefaria-lexicon"
      )

      LEXICON = "Klein Dictionary"
      DICTIONARY_SLUG = "klein"
      TITLE = "A Comprehensive Etymological Dictionary of the Hebrew Language (Klein, 1987) — Hebrew–English"
      LANGUAGE = "heb"
      # listed_refs: 5 entries' refs lists name a Klein entry their text
      # never links (dry parse of the 2026-12-12 dump).
      PARSER_OPTIONS = { listed_refs: true }.freeze
    end
  end
end
