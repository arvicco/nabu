# frozen_string_literal: true

require_relative "gutenberg_dictionary"
require_relative "mayhew_skeat_parser"

module Nabu
  module Adapters
    # Mayhew & Skeat: A. L. Mayhew and Walter W. Skeat, A Concise
    # Dictionary of Middle English from A.D. 1150 to 1580 (Oxford:
    # Clarendon Press, 1888), in the Project Gutenberg edition (ebook
    # 10625, released 2004-01-01, last updated 2024-10-28; produced by
    # Greg Lindahl and PG Distributed Proofreaders, Anzia Kraus of the CWRU
    # Library, and Louise Hope). Middle English headwords with the attested
    # spellings and the cited texts' sigla, English glosses and an
    # etymology note — beside the med-headwords shelf, deliberately
    # unmerged.
    #
    # == Upstream (read 2026-12-13)
    #
    # 10625-h/10625-h.htm, 2,603,357 bytes (Last-Modified 2024-10-28),
    # sha256 at the census fetch
    # b21f8a6537dcb6956516d3b13dabc8c6a688fb517208ce24cb9e970dc8229c86.
    # The HTML is taken over the plain text because it marks every
    # headword (<b class = "entry">), carries the transcribers' anchors
    # (homographs told apart: word_a_prefix_9) and 4,233 resolved links,
    # and tells the authors' notes (<p class = "notation">) from the
    # transcriber's (<p class = "mynote">) — the plain text prints all of
    # them as bare paragraphs.
    #
    # The book prints u for consonantal v where its sources do (the
    # transcribers: "The letters U and V are shown with the form used in
    # their source documents, but are alphabetized by phonetic value"):
    # sweven is the article Sweuen. Stored as printed — canonical means
    # canonical; a u/v fold is search policy, not this adapter's call.
    #
    # == Reconciliation (dry parse of the full file, 2026-12-13)
    #
    # 11,249 entries: 11,167 articles + 82 addenda articles printed in
    # place (class "addition"). Upstream's own count: the file holds
    # 11,355 <b class = "entry"> elements — 11,255 in the dictionary (the
    # 11,249 headwords, six of them printing an optional ending as a second
    # bold: "Maydenhod(e)") and 100 in the ADDITIONS AND CORRECTIONS
    # chapter (applied in the text, outside the region). Not assigned, every one named: 13 authors'
    # notes continue their article (2 "notation", 11 "addition
    # notation"); 18 transcriber's notes skipped by rule; 30 letter
    # headings; 5 authors' letter notes. 10,954 entries carry the
    # edition's anchor as entry_id; 295 fall back to the headword.
    class MayhewSkeat < GutenbergDictionary
      EBOOK = 10_625
      MANIFEST = Nabu::SourceManifest.new(
        id: "mayhew-skeat",
        name: "Mayhew & Skeat — A Concise Dictionary of Middle English (1888), Project Gutenberg",
        license: "Public domain (Project Gutenberg ebook 10625, catalogue: \"Copyright Status: Public " \
                 "domain in the USA.\"; the Project Gutenberg License §1.C permits copying and derivative " \
                 "works of a US public-domain work \"as long as all references to Project Gutenberg are " \
                 "removed\" — only the dictionary text is kept)",
        license_class: "open",
        upstream_url: GutenbergDictionary.mirror_url(EBOOK),
        parser_family: "gutenberg-html"
      )
      PARSER = MayhewSkeatParser
      DICTIONARY_SLUG = "mayhew-skeat"
      LANGUAGE = "enm"
      TITLE = "A Concise Dictionary of Middle English (Mayhew & Skeat, 1888)"
    end
  end
end
