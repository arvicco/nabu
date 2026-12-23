# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Samoyedic: English Wiktionary's Proto-Samoyedic entries
    # from kaikki.org's wiktextract extraction (the lang_code "syd-pro" split),
    # on the shared WiktionaryKaikki base — a Proto-Samoyedic reconstruction
    # shelf: reconstructed headwords with Proto-Uralic etymons and descendant
    # trees into Nenets, Enets, Nganasan, Selkup and Kamas.
    #
    # Stored language syd-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Proto-Samoyedic/ — "637 distinct words"; 673
    # records in the 2026-10-30 extraction (the syd-pro split of the held raw
    # dump). Dry parse through the house parser: 673 entries / 5,818 reflex rows
    # (299 etymon + 5,519 descendant), 0 glossless, 0 headwordless skips. Route
    # and license: the WiktionaryKaikki class note.
    class WiktionarySydPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-syd-pro",
        name: "Wiktionary Proto-Samoyedic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Samoyedic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoSamoyedic.jsonl"
      LANG_CODE = "syd-pro"
      DICTIONARY_SLUG = "wiktionary-syd-pro"
      LANGUAGE = "syd-pro"
      TITLE = "Wiktionary — Proto-Samoyedic (kaikki.org extract)"
    end
  end
end
