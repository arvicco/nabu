# frozen_string_literal: true

require_relative "gutenberg_dictionary"
require_relative "clark_hall_parser"

module Nabu
  module Adapters
    # Clark Hall: John R. Clark Hall, A Concise Anglo-Saxon Dictionary for
    # the Use of Students, second edition revised and enlarged (Cambridge
    # University Press; New York: Macmillan, 1916), in the Project
    # Gutenberg edition (ebook 31543, released 2010-03-07, last updated
    # 2021-04-11; produced by Louise Hope, Zoran Stefanovic, the Germanic
    # Lexicon Project and the Online Distributed Proofreading Team). Old
    # English headwords, English glosses, the student's companion to
    # Bosworth-Toller — it stands BESIDE the bosworth-toller shelf,
    # deliberately unmerged (two witnesses, one fold).
    #
    # == Upstream (read 2026-12-13)
    #
    # 31543-h/31543-h.htm, 5,548,299 bytes (Last-Modified 2021-04-11),
    # sha256 at the census fetch
    # 34324665835507e19f644d23f3578c2bb4d1d4f5a6a0fb428e103830aab28077.
    # The HTML is taken over the plain
    # text because it marks every headword (<b class="entry">), carries
    # the transcribers' anchors and 11,459 resolved cross-reference links,
    # and tells the transcriber's notes (<p class="notation">) from the
    # book's own paragraphs; the plain text flattens all of it into
    # [[…]] / #…# / =…= markers.
    #
    # == Reconciliation (dry parse of the full file, 2026-12-13)
    #
    # 36,700 entries: 36,680 articles + 20 addenda articles printed in
    # place (class "addition"). Upstream's own count: the file holds
    # 36,788 <b class="entry"> headwords — 36,700 in the dictionary, 87
    # in the ADDITIONS AND CORRECTIONS list (corrections already applied in
    # the text, outside the region) and 1 inside a transcriber's note
    # restoring a pre-correction article. Not assigned, every one named:
    # 1,495 sense paragraphs continue their entry; 67 transcriber's notes
    # skipped by rule; 23 letter headings; 3 author's letter notes
    # ("Words beginning with k will be found under c."); 1 blank spacer;
    # 1 printer's colophon. 29,342 entries carry the edition's anchor
    # as entry_id; 7,358 (pointer articles) fall back to the headword.
    class ClarkHall < GutenbergDictionary
      EBOOK = 31_543
      MANIFEST = Nabu::SourceManifest.new(
        id: "clark-hall",
        name: "Clark Hall — A Concise Anglo-Saxon Dictionary (2nd ed., 1916), Project Gutenberg",
        license: "Public domain (Project Gutenberg ebook 31543, catalogue: \"Copyright Status: Public " \
                 "domain in the USA.\"; the Project Gutenberg License §1.C permits copying and derivative " \
                 "works of a US public-domain work \"as long as all references to Project Gutenberg are " \
                 "removed\" — only the dictionary text is kept)",
        license_class: "open",
        upstream_url: GutenbergDictionary.mirror_url(EBOOK),
        parser_family: "gutenberg-html"
      )
      PARSER = ClarkHallParser
      DICTIONARY_SLUG = "clark-hall"
      LANGUAGE = "ang"
      TITLE = "A Concise Anglo-Saxon Dictionary (Clark Hall, 2nd ed. 1916)"
    end
  end
end
