# frozen_string_literal: true

require_relative "sefaria_lexicon"

module Nabu
  module Adapters
    # Elias Levita (Eliyahu Bachur, 1469–1549), his animadversions on David
    # Kimhi's Sefer HaShorashim — the glosses the grammarian added to Radak's
    # root dictionary for its Venice editions (1546/47), printed with it in
    # the Berlin 1847 edition (Biesenthal & Lebrecht) as Sefaria serves them
    # (lexicon "Animadversions by Elias Levita on Sefer HaShorashim", under
    # the Sefer HaShorashim index). One entry per glossed root: the lemma
    # Levita comments on in brackets, then his comment in Hebrew prose.
    #
    # Language: the shelf is hbo, as for Radak's own shelf — the headwords
    # are the roots of Biblical Hebrew; the prose is Levita's 16th-century
    # Hebrew, the meta-language. hbo is NFC-exempt, so the pointed
    # quotations stay byte-verbatim (217 of the 501 documents carry pointing
    # NFC would reorder).
    #
    # == Links
    #
    # Each document's refs list names the Radak root it glosses ("Sefer
    # HaShorashim, אבב") — a crossref onto the sefer-hashorashim shelf
    # (listed_refs); 494 of the 501 carry one (A42 אתק, A43 ארגב, A44 אשפר,
    # N33 נפת, R27 צרבת, U13 שׁוט², U28 שׁעי list none), and of those 473
    # fold to exactly one Radak root, 21 to homograph roots (the loader's
    # unique-match rule leaves those unresolved). The Tanakh refs cite the
    # held oshb text; the one Talmud ref stays a row without a work key
    # (the family rule).
    #
    # == Counts (dry parse of the 2026-12-12 dump)
    #
    # 501 entries (Sefaria's lexicon collection holds 501 documents of this
    # lexicon — no residue; rid unique), 0 errored; 333 citation rows (332
    # onto oshb); 494 crossrefs onto sefer-hashorashim. Upstream advertises
    # no count of its own beyond the collection.
    #
    # == Licence (Sefaria version record, read 2026-12-13)
    #
    # The lexicon record names the version "Sefer HaShorashim, Berlin 1847";
    # /api/texts/versions/Sefer_HaShorashim: license "Public Domain" →
    # class open; credit Sefaria. A 16th-century work in an 1847 print.
    class LevitaAnimadversions < SefariaLexicon
      MANIFEST = Nabu::SourceManifest.new(
        id: "levita-animadversions",
        name: "Elias Levita, Animadversions on Radak's Sefer HaShorashim (Berlin, 1847) — Sefaria",
        license: "Public Domain (Sefaria version record: \"Sefer HaShorashim, Berlin 1847\", license " \
                 "\"Public Domain\"; digitized text served by Sefaria, sefaria.org)",
        license_class: "open",
        upstream_url: SefariaLexiconFetch::DUMP_URL,
        parser_family: "sefaria-lexicon"
      )

      LEXICON = "Animadversions by Elias Levita on Sefer HaShorashim"
      DICTIONARY_SLUG = "levita-animadversions"
      TITLE = "Animadversions by Elias Levita on Sefer HaShorashim (Berlin, 1847) — glosses on Radak's " \
              "Biblical Hebrew roots, in Hebrew"
      LANGUAGE = "hbo"
      PARSER_OPTIONS = { listed_refs: true }.freeze
    end
  end
end
