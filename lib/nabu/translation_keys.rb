# frozen_string_literal: true

require "json"

module Nabu
  # The per-source registry of ANNOTATION-HELD translations — the
  # translations index's extraction contract (Store::TranslationIndex,
  # architecture §5). Translation SIBLING documents (papyri, riig, etcsl,
  # lotsawa … — kind=translation) are ordinary passages and index with the
  # main fulltext machinery; this registry covers the other shape, where a
  # source carries its translation INSIDE the original passage's
  # annotations_json, under its own upstream key, verbatim (adapters never
  # rename upstream fields — the LemmaKeys precedent).
  #
  # Census of the live catalog, 2026-10-22 (passages carrying a registered
  # layer, of the source's live passages):
  #
  #   coptic-scriptorium  74,009 / 74,169   translation (+ _ar 1,052, _de 20,
  #                                          _horner 384)
  #   hittite-glossed     72,507 / 72,507   trans_de — German word glosses,
  #                                          " | "-joined in token order
  #   cdli                96,590 / 2.19M    tr.<code> — ATF #tr.en/de/it/fr/…
  #   ebl                 23,706 / 325,728  tr.<code> — the same ATF lines
  #   corph               17,818 / 17,942   translation
  #   ud                  11,857 / 329,980  translations.<comment key>
  #   tamilex              8,949 / 14,972   translation
  #   corpus-oudnederlands 5,274 / 5,745    translation
  #   stgall-priscian      3,527 / 13,395   translation (gloss renderings)
  #   aclt                 2,448 / 2,682    gloss — English word glosses,
  #                                          " | "-joined (the trans_de shape)
  #   diccas                 190 / 879      gloss_en (embedded English)
  #   old-nubian-ud          120 / 124      translations.translation (Russian)
  #   ainu-ud              4,046 / 4,324    translations.text_ja (the Japanese of the
  #                                          Kanazawa headwords, Chiri's own translation,
  #                                          the Gorin original; adapter dry parse
  #                                          2026-12-28, pre-sync)
  #   guaman-poma             43 / 5,911    translation (Spanish of Quechua)
  #   ko-wikisource-mk        29 / 159      modern (modern-Korean rendering)
  #   wurzburg-glosses     3,367 / 3,648    translation (Thesaurus Palaeohibernicus
  #                                          English; adapter dry parse 2026-12-13,
  #                                          pre-sync — "No translation available."
  #                                          mints nothing)
  #   gloss-vibe             219 / 942      translation (Bauer's English of the
  #                                          glosses and parallel glosses; adapter
  #                                          dry parse 2026-12-31, pre-sync — the
  #                                          Bede lines carry none; "???" mints
  #                                          nothing)
  #   tr-wikisource          212 / 214      translation (modern Turkish of the
  #                                          Orkhon lines; adapter dry parse
  #                                          2026-11-27, pre-sync — the 2
  #                                          lacuna rows' "[...]" mint nothing)
  #   pathyris-topography    373 / 374      translation (the database's English
  #                                          of each Greek or Demotic excerpt;
  #                                          adapter dry parse 2026-12-13,
  #                                          pre-sync — one blank cell)
  #   ocp                 12,548 / 15,175   translation (the project's English,
  #                                          paired by ref from its translation
  #                                          versions) + translation_fr 12,221
  #                                          (adapter dry parse 2026-12-20,
  #                                          pre-sync)
  #   openampd            pre-crawl         translation (the edition's German,
  #                                          English or French, line for line;
  #                                          translation_language names it —
  #                                          35 of the four fixture documents'
  #                                          49 lines; a rendering spanning
  #                                          lines rides the first)
  #   dfhg                 8,274 / 10,185   translation (Müller's Latin of the
  #                                          Greek fragments; a French rendering
  #                                          of the Rosetta Stone — adapter
  #                                          dry parse 2026-12-13, pre-sync)
  #   kytexts              2,849 / 2,849    translation_ru + translation_en +
  #                                          translation_ja (the Kolyma Yukaghir
  #                                          sentences' three renderings; adapter
  #                                          dry parse 2026-12-23, pre-sync)
  #   gutorglyn           pre-crawl         translation (the edition's English,
  #                                          line for line; 102 / 102 in the two
  #                                          fixture poems, 2026-12-24)
  #   langas              pre-crawl         translation (the editors' modern Spanish,
  #                                          per segment) + original_version (the
  #                                          period Spanish, Portuguese or French
  #                                          version or gloss: the letters' own
  #                                          translation, the dictionaries' glosses)
  #   nivkh-corpus         1,940 / 1,941    russian_text (each Nivkh sentence's
  #                                          Russian translation; adapter dry
  #                                          parse 2026-12-23, pre-sync)
  #   nytud-uralic         2,443 / 2,443    translation_en on every sentence, with
  #                                          _hu, _de or _ru as the collection
  #                                          carries them (the Budapest old-text
  #                                          databases; adapter dry parse
  #                                          2026-12-23, pre-sync)
  #   inel-kamas          pre-sync          fe / fr / fg — INEL's free English,
  #                                          Russian and German translation tiers
  #                                          of every sentence; ltg the literal
  #                                          German of Donner's texts (fixture:
  #                                          14 of 15 sentences carry all three;
  #                                          the 15th is a ((BRK)) tape break)
  #   inel-enets          pre-sync          fe / fr, ltr (the original Russian of the source
  #                                          or the session), fg / fh on a few
  #   inel-nenets         pre-sync          fe / fr / fg (+ fh Hungarian on some
  #                                          texts) and ltr — the published Russian
  #                                          of the source collection
  #   inel-nganasan       pre-sync          fe / fr, and ltr — the source's own or the
  #                                          transcription session's Russian
  #   inel-selkup         pre-sync          fe / fr / fg, and ltr — the Russian of
  #                                          Kuzmina's notebooks
  #   mordvin-folk-poetry  pre-sync         text_deu (the printed German of each
  #                                          proofread verse group of vols. I and
  #                                          V — adapter dry parse 2026-12-23)
  #
  # Deliberately NOT registered: itkc "translation_ref" (an id pointing at
  # the translation, not its text); corph "translation_notes" (editorial
  # notes); hittite-glossed "gloss" (grammatical tags, not a rendering);
  # the kytexts / nivkh-corpus morpheme glosses ("gloss", "glossed_text":
  # Leipzig-style tags beside stem meanings, not a rendering);
  # the ATF "tr.ts" lane (a NORMALIZED TRANSCRIPTION of the original,
  # 9,172 cdli lines — not a translation); per-TOKEN gloss layers (aes,
  # bhsa, tlhdig … — the token-gloss lane's business, not passage-grain
  # translation text). rsti/ogham declare translation keys in their
  # adapters but carry none live (0 passages each, 2026-10-22).
  module TranslationKeys
    # One annotation key. +nested+: the value is a {sub-key => text} hash
    # (the ATF "tr" lane keyed by language code; the CoNLL-U sentence-
    # comment "translations" whitelist) — every sub-key is a layer except
    # +exclude+d ones. +reject+: a placeholder pattern whose matches mint
    # nothing (upstream's "still to translate" markers). +list+: the value
    # is an array of translation strings (one per sentence beginning on the
    # passage), read as one layer, space-joined.
    Spec = Data.define(:key, :nested, :exclude, :reject, :list) do
      def initialize(key:, nested: false, exclude: [].freeze, reject: nil, list: false) = super
    end

    # "[nog vertalen]" (331 live), "[nog te vertalen]", "[nog toevoegen]",
    # "[nog inkorten en vertalen]" … — the oudnederlands editors' to-do
    # markers; tamilex's "[translation to be added ]" likewise.
    OUDNEDERLANDS_TODO = /\A\[nog\b/i
    TAMILEX_TODO = /\A\[translation to be added/i

    ATF_TR = Spec.new(key: "tr", nested: true, exclude: %w[ts].freeze)
    CONLLU_TRANSLATIONS = Spec.new(key: "translations", nested: true)

    REGISTRY = {
      "aclt" => [Spec.new(key: "gloss")],
      "ainu-ud" => [CONLLU_TRANSLATIONS],
      "bialek-annals" => [Spec.new(key: "translation", list: true)],
      "cdli" => [ATF_TR],
      "coptic-scriptorium" => %w[translation translation_ar translation_de translation_horner]
                              .map { |key| Spec.new(key: key) },
      "corph" => [Spec.new(key: "translation")],
      "corpus-oudnederlands" => [Spec.new(key: "translation", reject: OUDNEDERLANDS_TODO)],
      "dfhg" => [Spec.new(key: "translation")],
      "diccas" => [Spec.new(key: "gloss_en")],
      "ebl" => [ATF_TR],
      "guaman-poma" => [Spec.new(key: "translation")],
      "gutorglyn" => [Spec.new(key: "translation")],
      "langas" => [Spec.new(key: "translation"), Spec.new(key: "original_version")],
      "ocp" => [Spec.new(key: "translation"), Spec.new(key: "translation_fr")],
      "openampd" => [Spec.new(key: "translation")],
      "nytud-uralic" => %w[translation_en translation_hu translation_de translation_ru]
                        .map { |key| Spec.new(key: key) },
      "hittite-glossed" => [Spec.new(key: "trans_de")],
      "inel-kamas" => %w[fe fr fg ltg].map { |key| Spec.new(key: key) },
      "inel-enets" => %w[fe fr fg fh ltr].map { |key| Spec.new(key: key) },
      "inel-nenets" => %w[fe fr fg fh ltr].map { |key| Spec.new(key: key) },
      "inel-nganasan" => %w[fe fr ltr].map { |key| Spec.new(key: key) },
      "inel-selkup" => %w[fe fr fg ltr].map { |key| Spec.new(key: key) },
      "ko-wikisource-mk" => [Spec.new(key: "modern")],
      "kytexts" => %w[translation_ru translation_en translation_ja].map { |key| Spec.new(key: key) },
      "nivkh-corpus" => [Spec.new(key: "russian_text")],
      "liv4ever" => [CONLLU_TRANSLATIONS],
      "mordvin-folk-poetry" => [Spec.new(key: "text_deu")],
      "old-nubian-ud" => [CONLLU_TRANSLATIONS],
      "pathyris-topography" => [Spec.new(key: "translation")],
      "stgall-priscian" => [Spec.new(key: "translation")],
      "tamilex" => [Spec.new(key: "translation", reject: TAMILEX_TODO)],
      "tr-wikisource" => [Spec.new(key: "translation")],
      "ud" => [CONLLU_TRANSLATIONS],
      "wurzburg-glosses" => [Spec.new(key: "translation")],
      "gloss-vibe" => [Spec.new(key: "translation")],
      "corpus-masoreticum" => [Spec.new(key: "translation_de")]
    }.freeze

    # A layer must carry at least one letter: "...", "…", ". . .", and the
    # aclt/hittite " |  | " gap rows say "untranslated here", not text.
    LETTER = /\p{L}/

    module_function

    def slugs = REGISTRY.keys

    def registered?(slug) = REGISTRY.key?(slug)

    def specs_for(slug) = REGISTRY.fetch(slug, [])

    # The cheap substring probe run before a JSON parse — the vast
    # majority of a big source's passages (cdli: 96k of 2.19M) carry no
    # registered key at all.
    def probe?(json, specs) = specs.any? { |spec| json.include?("\"#{spec.key}\"") }

    # The passage's translation layers under +specs+: [[label, text], …]
    # in registry order (nested sub-keys in upstream order). The label is
    # the annotation key path ("translation", "tr.en",
    # "translations.text_en") — what the reader looks up in `nabu show`.
    # +annotations+ is the parsed hash or the stored JSON string.
    def layers(annotations, specs)
      return [] if specs.empty?

      if annotations.is_a?(String)
        return [] unless probe?(annotations, specs)

        annotations = JSON.parse(annotations)
      end
      return [] unless annotations.is_a?(Hash)

      specs.flat_map { |spec| spec_layers(annotations[spec.key], spec) }
    end

    def spec_layers(value, spec)
      if spec.nested
        return [] unless value.is_a?(Hash)

        value.filter_map do |sub, text|
          next if spec.exclude.include?(sub)

          layer("#{spec.key}.#{sub}", text, spec)
        end
      else
        value = value.grep(String).join(" ") if spec.list && value.is_a?(Array)
        [layer(spec.key, value, spec)].compact
      end
    end

    def layer(label, text, spec)
      return nil unless text.is_a?(String)

      text = text.strip
      return nil unless text.match?(LETTER)
      return nil if spec.reject&.match?(text)

      [label, text]
    end
  end
end
