# frozen_string_literal: true

require_relative "getbible_json"

module Nabu
  module Adapters
    # elizabeth-bible — the Elizabeth Bible (Елизаветинская Библия) in
    # Church Slavonic, the Synodal standard's own text, from getBible's
    # public-domain edition `csielizabeth` (P152).
    #
    # == The asset, and what it is
    #
    # https://api.getbible.net/v2/csielizabeth.json — ONE whole-translation
    # JSON file (23.7 MB, pretty-printed, ASCII-escaped): a distribution
    # envelope (translation "1757 Church Slavonic Elizabeth Bible", lang
    # "cu", distribution_license "Public Domain", distribution_source
    # "rusbible.ru", distribution_sourcetype "OSIS", distribution_
    # versification "Synodal", version 1.5.2 — the CrossWire SWORD module
    # cslelizabeth's history) around books[] → chapters[] → verses[]
    # {chapter, verse, name, text}. Census 2026-11-02: 76 books / 36,000
    # verses, every verse non-empty and NFC, numbering gapless.
    #
    # It is a RENDERING, declared, never a claim on the 1757 print's
    # orthography: distribution_about says "This electronic edition comes
    # from rusbible.ru and features modernized spelling", and the file
    # bears it out — civil-script Cyrillic with no ѣ, і, ѵ, ѳ, ѡ, ѧ, no
    # titla and no accents anywhere ("В начале сотвори Бог небо и
    # землю."). The words, forms and syntax are the Elizabethan text's; the
    # spelling is modern. Metadata "rendering" names that on every
    # document (the bg-wikisource Paisiy shape), "base_edition" carries
    # distribution_about verbatim, "script" Cyrl, "orthography" modernized.
    #
    # Delivery grains (test/fixtures/elizabeth-bible/README.md): getBible
    # serves the translation, the book (/v2/csielizabeth/<nr>.json), the
    # chapter (/<nr>/<chapter>.json) and the verse inside each. The
    # translation file is the fetch unit; the BOOK is the document; the
    # VERSE is the passage. The per-book and per-chapter endpoint shapes are
    # rejected (the same text without the distribution fields): any such
    # file in the workdir is counted skipped by rule, never parsed.
    #
    # Reconciliation: getBible's own book list for csielizabeth is the
    # file's books[] — 76 entries, all minted (66 protocanonical + 10
    # deuterocanonical: Prayer of Manasses, 1 Esdras, Tobit, Judith, Wisdom,
    # Sirach, Epistle of Jeremiah, Baruch, 1–2 Maccabees). The Synodal
    # canon's 3 Esdras and 3 Maccabees are absent UPSTREAM (not served),
    # not skipped here.
    #
    # == Identity (FROZEN minting)
    #
    # Document = one book: urn:nabu:elizabeth-bible:<OSIS id downcased>
    # (the source is OSIS; the oshb book-urn shape — gen, prman, 1esd,
    # jonah, 2john), keyed by getBible's stable book number `nr` through
    # BOOKS. Passages <doc-urn>:<chapter>.<verse> — the house verse shape
    # the alignment hub's cts-verse extractor reads. Titles are getBible's
    # English book names (the file carries no Slavonic titles); declared,
    # not translated. A book number outside BOOKS is never minted — it is
    # censused unrecognized by discovery_skips (a new upstream book needs a
    # deliberate code).
    #
    # Text: whitespace collapsed (1,339 verses carry trailing or doubled
    # spaces — the usfx family's rule), NFC; nothing else touched. 1 Kings
    # 2.35 keeps the Greek-tradition insertions with their inline numerals
    # (1 … 10) and Judith 15.9 its "|" separators, verbatim.
    #
    # == Axes
    #
    # Lect: chu → chu:ncs, a whole-source override in
    # config/lect_overrides.yml (tier certain) — the registry's New Church
    # Slavonic node names this Bible as the text that fixed the standard;
    # the spelling is the rendering's and rides metadata, not the lect.
    # Kind: scripture (kind_map source_kind). Date: the edition year the
    # translation title states (1757) as date_class EDITION
    # (MetadataDates :structured) — the year of the print the electronic
    # text renders, never a composition or artifact date of the respelled
    # text (which upstream does not date; distribution_version_date
    # 2011-08-17 is the SWORD module's). Place: none — the asset names no
    # imprint. Versification: Synodal, per the file; verified Greek-scheme
    # at the MT split points (Jonah 2.1 the fish verse, Joel 3 and Malachi 4
    # chapters, Deuteronomy 13.1, Hosea 2.1, Zechariah 2.1, Greek psalm
    # numbering) — the alignment registry's entries carry the census.
    #
    # == License
    #
    # The file's own distribution_license: "Public Domain" (verbatim); the
    # Elizabeth Bible itself is an 18th-century print → open.
    #
    # == fetch
    #
    # Nabu::FileFetch (the aspr single-file rail): conditional GET on the
    # stored Last-Modified, sha256 pin, attic + mass-deletion guard. The
    # remote probe HEADs the same URL. Upstream is a stable module release
    # → sync_policy manual.
    #
    # The reading itself (discover, parse, fetch, the probe) is the
    # getbible-json family's (getbible_json.rb); this class holds the
    # translation's own claims.
    class ElizabethBible < GetbibleJson
      FILENAME = "csielizabeth.json"
      URN_PREFIX = "urn:nabu:elizabeth-bible:"
      LANGUAGE = "chu"
      RENDERING = "modernized civil-script spelling"

      MANIFEST = Nabu::SourceManifest.new(
        id: "elizabeth-bible",
        name: "The Elizabeth Bible (1757) in Church Slavonic — modernized-spelling rendering, via getBible",
        license: "Public Domain — the file's own distribution_license: \"Public Domain\" (getBible " \
                 "csielizabeth, the rusbible.ru electronic edition distributed as CrossWire SWORD " \
                 "cslelizabeth 1.5.2); the 1757 print is public domain by age",
        license_class: "open",
        upstream_url: "https://api.getbible.net/v2/csielizabeth.json",
        parser_family: "getbible-json",
        credit: "getBible (api.getbible.net), electronic edition from rusbible.ru"
      )

      private

      def metadata_for(data, document_ref)
        {
          "book" => document_ref.metadata.fetch("book"),
          "book_nr" => document_ref.metadata.fetch("book_nr"),
          "testament" => testament(document_ref),
          "rendering" => RENDERING,
          "script" => "Cyrl",
          "orthography" => "modernized",
          "versification" => data["distribution_versification"],
          "base_edition" => data["distribution_about"] && Normalize.nfc(data["distribution_about"]),
          "date" => edition_date(data["translation"])
        }.compact
      end

      # The edition year the translation title states ("1757 Church
      # Slavonic Elizabeth Bible") — date_class edition. No year, no date.
      def edition_date(title)
        year = title_year(title) or return nil

        { "not_before" => year, "not_after" => year, "class" => "edition",
          "raw" => "#{year} — the edition the electronic text renders (upstream title " \
                   "\"#{Normalize.nfc(title)}\"); the modernized-spelling rendering itself is undated" }
      end
    end
  end
end
