# frozen_string_literal: true

require_relative "gutenberg_dictionary"
require_relative "luebben_walther_parser"

module Nabu
  module Adapters
    # Lübben–Walther: August Lübben, Mittelniederdeutsches Handwörterbuch,
    # completed after the author's death by Christoph Walther (Norden and
    # Leipzig: Diedr. Soltau, 1888; Wörterbücher des Vereins für
    # niederdeutsche Sprachforschung II), in the Project Gutenberg edition
    # (ebook 61948, released 2020-04-26, last updated 2024-10-17; produced
    # by Heiko Evermann, Heike Leichsenring and the Online Distributed
    # Proofreading Team from Google Books scans). Middle Low German
    # headwords, German glosses — the library's first Middle Low German
    # dictionary, for the Middle Low German texts it holds.
    #
    # == Upstream (read 2026-12-13)
    #
    # 61948-h/61948-h.htm, 2,942,661 bytes (Last-Modified 2024-10-17),
    # sha256 at the census fetch
    # 2acf96534f9f073367bdfeba40e0c56caf465c1d310cac9e9f513bc5f9e91c3c.
    # The HTML is taken over the plain text for the family's shared walk
    # and because its <b>/<i>/<span class="nm"> carry what the plain text
    # spells as =…=, _…_ and *…* markers — an "=" that is also the book's
    # own pointer sign ("=wûste= = wôste"). The edition has no anchors or
    # links.
    #
    # == Reconciliation (dry parse of the full file, 2026-12-13)
    #
    # 31,398 entries. Upstream's own measure: the plain-text twin prints
    # 31,388 paragraphs opening with a bold head (=…=, "about 31.4k entry
    # lines"), and so does the HTML (31,388 <p><b>…); the other 10 entries
    # are the paragraphs whose head starts outside the bold — 8 compounds
    # with a bracketed first element ("(ambachts)-, amptsbêr"), one head
    # whose first letter fell outside the bold ("b<b>alch-penninge</b>")
    # and one unbolded head ("grôtmodigen,"). Not assigned, every one
    # named: 24 letter headings and 2 authors' letter notes ("(v steht
    # gegen Ausgang des Mittelalters auch bisweilen für w.)"). The
    # transcribers' list of corrected misprints follows the region and is
    # already applied in the text. 2,124 pointer articles ("wûste =
    # wôste") mint an equals crossref.
    class LuebbenWalther < GutenbergDictionary
      EBOOK = 61_948
      MANIFEST = Nabu::SourceManifest.new(
        id: "luebben-walther",
        name: "Lübben & Walther — Mittelniederdeutsches Handwörterbuch (1888), Project Gutenberg",
        license: "Public domain (Project Gutenberg ebook 61948, catalogue: \"Copyright Status: Public " \
                 "domain in the USA.\"; the Project Gutenberg License §1.C permits copying and derivative " \
                 "works of a US public-domain work \"as long as all references to Project Gutenberg are " \
                 "removed\" — only the dictionary text is kept)",
        license_class: "open",
        upstream_url: GutenbergDictionary.mirror_url(EBOOK),
        parser_family: "gutenberg-html"
      )
      PARSER = LuebbenWaltherParser
      DICTIONARY_SLUG = "luebben-walther"
      LANGUAGE = "gml"
      TITLE = "Mittelniederdeutsches Handwörterbuch (Lübben & Walther, 1888) — Middle Low German–German"
    end
  end
end
