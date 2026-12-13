# frozen_string_literal: true

require_relative "sefaria_lexicon"

module Nabu
  module Adapters
    # Baruch Krupnik and A. M. Silbermann, *A Dictionary of the Talmud*
    # (London, 1927) as Sefaria serves it (lexicon "Krupnik Dictionary", index "A
    # Dictionary of the Talmud"): the vocabulary of the Mishnah, both
    # Talmuds, the Midrashim and the Targums — Hebrew and Aramaic — defined
    # in Hebrew, each sense with its English and German equivalents
    # ("meadow | Wiese") and a quotation from the sources.
    #
    # == Language
    #
    # The shelf is heb, Sefaria's own lexicon tag ("heb.talmudic", the tag
    # Jastrow carries). Krupnik prints no per-entry language label: his
    # pos_list is grammar only (ז׳, נ׳, פ״י, שם איש, שם מקום …), so the
    # Aramaic words of the Talmud and Targum stand unmarked beside the
    # Hebrew — declared coarseness; config/lect_overrides.yml holds the
    # shelf at heb:rab with tier approximation. heb is not NFC-exempt: the
    # text is NFC (3,328 documents carry pointing NFC reorders).
    #
    # == Entry shapes (census of the 2026-12-12 dump)
    #
    # 17,889 entries carry a sense tree; 1,135 verbs a list of stems
    # (content.binyans: form, stem name, senses), rendered one label line
    # per stem; about 1,150 a bare HTML string as their whole content. The
    # entry-level grammar labels (pos_list), alternative headwords, the
    # emended reading and the phrase of use ride the head line; "equals"
    # (16 entries) names an equivalent headword — an equals crossref inside
    # the shelf. The "biblical" flag (890 entries true, the rest absent —
    # the words the Bible also uses) rides the "flags" annotation by name,
    # projected under the period facet (config/facet_map.yml); it is not
    # rendered in the body, nor is Sefaria's prev/next headword chain.
    #
    # == Links
    #
    # References into the Talmud, Mishnah, Midrash and Targum are kept as
    # citation rows without a work key — those texts are held per version
    # on the sefaria shelves (the family rule); Tanakh refs cite oshb.
    #
    # == Counts (dry parse of the 2026-12-12 dump)
    #
    # 20,177 entries (Sefaria's lexicon collection holds 20,177 "Krupnik
    # Dictionary" documents — no residue; rid unique), 0 errored; 20,013
    # citation rows (209 Tanakh refs onto oshb; the rest Talmud, Mishnah,
    # Midrash and Targum refs without a work key); 3,548 crossrefs inside
    # the shelf (3,531 links, 17 equals). Upstream advertises no count of
    # its own beyond the collection.
    #
    # == Licence (Sefaria version record, read 2026-12-13)
    #
    # /api/texts/versions/A_Dictionary_of_the_Talmud: versionTitle "A
    # dictionary of the Talmud, London, 1927", license "Public Domain",
    # digitizedBySefaria true, versionSource the National Library of
    # Israel's copy → class open; credit Sefaria.
    class Krupnik < SefariaLexicon
      MANIFEST = Nabu::SourceManifest.new(
        id: "krupnik",
        name: "Krupnik & Silbermann, A Dictionary of the Talmud (London, 1927) — Sefaria",
        license: "Public Domain (Sefaria version record: \"A dictionary of the Talmud, London, 1927\", license " \
                 "\"Public Domain\", digitized by Sefaria; credit Sefaria, sefaria.org)",
        license_class: "open",
        upstream_url: SefariaLexiconFetch::DUMP_URL,
        parser_family: "sefaria-lexicon"
      )

      LEXICON = "Krupnik Dictionary"
      DICTIONARY_SLUG = "krupnik"
      TITLE = "A Dictionary of the Talmud (Krupnik & Silbermann, 1927) — " \
              "Rabbinic Hebrew and Jewish Aramaic explained in Hebrew, with English and German"
      LANGUAGE = "heb"
      PARSER_OPTIONS = { flags: %w[biblical] }.freeze
    end
  end
end
