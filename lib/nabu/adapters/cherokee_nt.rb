# frozen_string_literal: true

require_relative "getbible_json"

module Nabu
  module Adapters
    # cherokee-nt — the Cherokee New Testament of 1860 in Sequoyah's
    # syllabary: the translation begun by Samuel A. Worcester and Elias
    # Boudinot at New Echota (Matthew printed 1829) and carried on with
    # Stephen Foreman, issued whole by the American Bible Society in 1860.
    # The library's first Cherokee text and its first syllabary.
    #
    # == The asset, and what it is
    #
    # https://api.getbible.net/v2/che1860.json — ONE whole-translation JSON
    # file (4.8 MB, pretty-printed, ASCII-escaped) of the getbible-json
    # family: translation "Cherokee New Testament (1860) with Sequoyah
    # transliterated forms", lang "chr", distribution_license "Public
    # Domain", distribution_sourcetype "OSIS", distribution_versification
    # "KJV", distribution_version 2.0 (2021-04-12) — the CrossWire SWORD
    # module rebuilt from the CherokeeNewTestament.org electronic edition of
    # 2020-08-31, "with minor changes to punctuation" (distribution_about,
    # kept verbatim as metadata base_edition). The module's Sequoyah
    # transliteration rides its OSIS markup only: the getBible text is the
    # syllabary alone (census below).
    #
    # Census 2026-12-30 (Last-Modified 2026-12-11, sha1 264a6ed5… = the
    # translations index's own sha): 27 books / 7,957 verses — the whole New
    # Testament in KJV versification, every verse non-empty and NFC; every
    # letter in U+13A0–U+13F4, none from the Cherokee Supplement (the print
    # has no case; Unicode 8 made these code points the capitals). Square
    # brackets (214 pairs) are the print's supplied words; ten "¯" marks
    # (Mark 9.49–50, Luke 14.34, Romans 8.23, James 3.12) stand before ᎠᎹ;
    # all kept as typeset. Every verse carries edge spaces → collapsed (the
    # family rule).
    #
    # Reconciliation: getBible's books[] = 27 entries (nr 40–66), all
    # minted; 7,957 verses = the KJV New Testament's count. The per-book
    # and per-chapter endpoints are rejected grains (specimens pinned,
    # counted skipped by rule).
    #
    # == Axes
    #
    # Lect: chr by identity (the registry's Cherokee anchor; its one rung).
    # Kind: scripture (kind_map source_kind). Date: 1860, the edition year
    # the translation title states, date_class EDITION (MetadataDates
    # :structured) — the print the electronic text transcribes; the books'
    # earlier separate printings (from 1829) are not dated per book because
    # the asset does not carry them. Place: none — the asset names the
    # publisher but no imprint place. Script: Cher (the syllabary, as
    # printed, uncased), on every document's metadata.
    #
    # == License
    #
    # The file's own distribution_license: "Public Domain" (verbatim); the
    # 1860 print is public domain by age; the CherokeeNewTestament.org
    # repository behind it is CC0-1.0 → open.
    class CherokeeNt < GetbibleJson
      FILENAME = "che1860.json"
      URN_PREFIX = "urn:nabu:cherokee-nt:"
      LANGUAGE = "chr"

      MANIFEST = Nabu::SourceManifest.new(
        id: "cherokee-nt",
        name: "The Cherokee New Testament (1860) in Sequoyah's syllabary, via getBible",
        license: "Public Domain — the file's own distribution_license: \"Public Domain\" (getBible " \
                 "che1860, CrossWire SWORD module 2.0 from the CherokeeNewTestament.org electronic " \
                 "edition, CC0-1.0); the American Bible Society's 1860 print is public domain by age",
        license_class: "open",
        upstream_url: "https://api.getbible.net/v2/che1860.json",
        parser_family: "getbible-json",
        credit: "getBible (api.getbible.net); electronic text by CherokeeNewTestament.org"
      )

      private

      def metadata_for(data, document_ref)
        {
          "book" => document_ref.metadata.fetch("book"),
          "book_nr" => document_ref.metadata.fetch("book_nr"),
          "testament" => testament(document_ref),
          "script" => "Cher",
          "versification" => data["distribution_versification"],
          "base_edition" => data["distribution_about"] && Normalize.nfc(data["distribution_about"]),
          "date" => edition_date(data["translation"])
        }.compact
      end

      # The edition year the translation title states ("Cherokee New
      # Testament (1860) …") — date_class edition. No year, no date.
      def edition_date(title)
        year = title_year(title) or return nil

        { "not_before" => year, "not_after" => year, "class" => "edition",
          "raw" => "#{year} — the American Bible Society edition the electronic text transcribes " \
                   "(upstream title \"#{Normalize.nfc(title)}\")" }
      end
    end
  end
end
