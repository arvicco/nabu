# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Ryukyuan: English Wiktionary's Proto-Ryukyuan entries
    # from kaikki.org's wiktextract extraction (the lang_code "jpx-ryu-pro"
    # split), on the shared WiktionaryKaikki base — a Proto-Ryukyuan
    # reconstruction shelf: reconstructed headwords with Proto-Japonic etymons
    # and descendant trees into the Ryukyuan languages.
    #
    # Stored language jpx-ryu-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Proto-Ryukyuan/ — "437 distinct words"; 483
    # records in the 2026-10-30 extraction (the jpx-ryu-pro split of the held
    # raw dump). Dry parse through the house parser: 483 entries / 7,541 reflex
    # rows (436 etymon + 7,105 descendant), 1 glossless, 0 headwordless skips.
    # Of the records, 1 are form-of only (every sense an inflected-form
    # pointer); the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryJpxRyuPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-jpx-ryu-pro",
        name: "Wiktionary Proto-Ryukyuan — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Ryukyuan/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoRyukyuan.jsonl"
      LANG_CODE = "jpx-ryu-pro"
      DICTIONARY_SLUG = "wiktionary-jpx-ryu-pro"
      LANGUAGE = "jpx-ryu-pro"
      TITLE = "Wiktionary — Proto-Ryukyuan (kaikki.org extract)"
    end
  end
end
