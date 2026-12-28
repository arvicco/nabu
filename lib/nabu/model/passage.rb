# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  # The citable unit (architecture §3): a CTS line/section, a treebank
  # sentence, an ad-hoc page. Immutable, valid by construction, and free of
  # storage concerns — document linkage happens at persistence time, which is
  # why there is no document_id here.
  #
  #   Nabu::Passage.new(
  #     urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1",
  #     language: "grc",
  #     text: "μῆνιν ἄειδε θεὰ",          # NFC UTF-8 — non-NFC is rejected
  #     annotations: { "lemma" => "μῆνις" }, # JSON-serializable, default {}
  #     sequence: 0                          # non-negative order within document
  #   )
  #
  # text_normalized — the search form ("μηνιν αειδε θεα" above) — is minted
  # HERE by default, via Normalize.passage_form (the search form, a word
  # split by a line stroke or an editor's bracket joined) with the passage's
  # own language: construction is the one folding boundary (P6-4), so the
  # per-language rule table lives in exactly one place instead of being
  # duplicated across adapters. An adapter may pass an explicit value ONLY
  # as Normalize.search_form over a documented, deterministic derivation of
  # the pristine text that is recomputable from the stored passage alone
  # (conventions §9 — ccmh-txt's diplomatic line-break rejoining is the one
  # case); the conformance suite pins every adapter's output to the minted
  # form of its declared derivation (default: the pristine text). Tests and
  # store plumbing may supply an explicit value, validated as usual.
  Passage = Data.define(:urn, :language, :text, :text_normalized, :annotations, :sequence) do
    def initialize(urn:, language:, text:, sequence:, text_normalized: nil, annotations: {})
      language = Model::Validation.language!(language)
      # The P26-3 per-language NFC exemption (owner ruling 2026-07-18): hbo/arc
      # text is stored byte-verbatim — NFC would reorder the Masoretic
      # combining-mark order the WLC ships (Normalize::NFC_EXEMPT_LANGUAGES,
      # the one named exception). The per-SOURCE exemption (owner ruling
      # 2026-11-28, Normalize::NFC_EXEMPT_SOURCES) does the same for a source
      # whose licence forbids any change, named by the passage's urn:nabu:
      # namespace. Everything else keeps the NFC invariant; text_normalized is
      # minted through the NFC fold either way.
      text = if Normalize.nfc_exempt_passage?(language: language, urn: urn)
               Model::Validation.verbatim_text!(text, field: "text")
             else
               Model::Validation.nfc_text!(text, field: "text")
             end
      # The index form joins a word an inscription's line stroke or an
      # editor's bracket splits (ὑπογραμ/ματεύς, δατ[α]ϲ —
      # Normalize.join_split_words), over the default and an adapter's
      # documented derivation alike.
      text_normalized = Normalize.join_split_words(text_normalized || Normalize.search_form(text, language: language),
                                                   language: language, urn: urn)
      super(
        urn: Model::Validation.urn!(urn),
        language: language,
        text: text,
        text_normalized: Model::Validation.nfc_text!(text_normalized, field: "text_normalized"),
        annotations: Model::Validation.json_hash!(annotations, field: "annotations"),
        sequence: Model::Validation.sequence!(sequence)
      )
    end
  end
end
