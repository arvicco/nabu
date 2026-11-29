# frozen_string_literal: true

require_relative "york_parsed_corpus"

module Nabu
  module Adapters
    # YCOEP — the York-Helsinki Parsed Corpus of Old English Poetry (Susan
    # Pintzuk and Leendert Plug; University of York, 2001): 71,490 words of
    # Old English verse, the poetic texts of the Helsinki Corpus's Old
    # English section — Beowulf (sample), Andreas, Genesis and Exodus, the
    # Cynewulf poems (Fates of the Apostles, Elene, Juliana), Christ I–III,
    # the Dream of the Rood, the Phoenix, the Exeter Book poems (The
    # Wanderer, The Seafarer, Widsith …) and Riddles, the Meters of Boethius,
    # the Kentish Hymn, the Battle of Brunanburh and the Northumbrian
    # pieces (Cædmon's Hymn, Bede's Death Song, the Ruthwell Cross, the
    # Leiden Riddle). Parsed in the scheme of its prose sibling YCOE; the
    # shared York layer (YorkParsedCorpus) holds the decoding, the tree
    # pass and the fetch.
    #
    # == Upstream's delivery grains (the zip, census 2026-11-29)
    #
    # 2425.zip is flat: 14 .psd files and nothing else (no manual, no
    # per-text information; lines end in a bare CR). Each file → one
    # document, urn:nabu:ycoep:<file name> (cobeowul.psd →
    # urn:nabu:ycoep:cobeowul); passage tails are the ID after its comma,
    # page.line.token (cobrunan,16.1.4 → …:cobrunan:16.1.4). Anything else
    # a later zip might carry is counted unrecognized, never dropped.
    # Reconciliation: 14 accepted = the 14 files the LLDS record lists.
    #
    # == Dry parse of the pinned zip (2026-11-29)
    #
    # 14 documents, 0 errors, 6,333 passages (one per tree) from 10,212
    # top-level blocks (the rest are page, verse-line and poem-title
    # markers); 85,914 tokens with a form, 71,432 of them words
    # (punctuation tags aside — the record advertises 71,490 words); 1,308
    # emended tokens, 104 (. FULL-STOP) leaves; 1 tree set aside by rule
    # (coexodus), 35 unnumbered trees, 2 unwrapped blocks; no undefined
    # codes; 0 skipped; ~2 s. No urn repeats.
    #
    # == Mined axes
    #
    # The zip carries one axis-shaped thing: the poem titles, upstream's
    # all-capitals (CODE <COM:THE_WANDERER>) marker blocks — underscores
    # read as spaces, capitals kept. They make the document title (joined
    # with " · " where a file holds several poems), metadata "poems", and
    # each passage's "poem" annotation. No dates, dialects or genres are in
    # the zip (the poems are the Helsinki Corpus's, whose own parameter
    # codes are not shipped): undatable, unplaced; kind verse by the
    # corpus's own scope ("a selection of poetic texts"). Lect bare ang.
    #
    # == License (research_private)
    #
    # The LLDS record: "This item is Academic Use and licensed under: Oxford
    # Text Archive" (the OTA User Agreement); the corpus's own page
    # (https://www-users.york.ac.uk/~lang18/pcorpus.html) adds that it is
    # "available without fee for educational and research purposes, but it
    # is not in the public domain", the texts to users who "agree formally
    # to the conditions of use". Statements verbatim in TERMS.
    class Ycoep < YorkParsedCorpus
      SLUG = "ycoep"
      URN_PREFIX = "urn:nabu:ycoep:"
      RECORD_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/2425"
      ZIP_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/2425/" \
                "2425.zip?sequence=4&isAllowed=y"
      # sha256 of the 539,616-byte zip (Last-Modified 2022-08-31),
      # downloaded 2026-11-29.
      ZIP_SHA256 = "302f463d739862df389eca804fd99faf2b568c8ece61ff8539464072928eac1d"

      # An all-capitals COM code in a marker block is a poem title.
      POEM_TITLE = /\(CODE\s+<COM:([A-Z0-9_'-]*[A-Z][A-Z0-9_'-]*)>\)/

      TERMS = [
        "The LLDS record (#{RECORD_URL}): \"This item is Academic Use and licensed under: Oxford Text " \
        "Archive\". The University of Oxford Text Archive User Agreement " \
        "(https://llds.ling-phil.ox.ac.uk/llds/xmlui/page/licence-ota): \"duplication or sale of all or " \
        "part of any of the data collections is not permitted, except that material may be duplicated by " \
        "you for your research use or educational purposes in electronic or print form\"; \"To use and to " \
        "make personal copies of any part of the data collections only for the purposes of non-commercial " \
        "research or teaching.\"",
        "The corpus page (https://www-users.york.ac.uk/~lang18/pcorpus.html): \"The York Poetry Corpus is " \
        "available without fee for educational and research purposes, but it is not in the public " \
        "domain.\""
      ].join(" ").freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "YCOEP — York-Helsinki Parsed Corpus of Old English Poetry",
        license: "#{TERMS} Read 2026-11-29 → local research ingest only, never redistributed",
        license_class: "research_private",
        upstream_url: RECORD_URL,
        parser_family: "penn-psd",
        credit: "Susan Pintzuk and Leendert Plug, The York-Helsinki Parsed Corpus of Old English Poetry " \
                "(University of York, 2001); Oxford Text Archive"
      )

      def self.manifest = MANIFEST

      private

      def poem_title(block)
        title = block[POEM_TITLE, 1] or return nil

        self.class.decode(title.tr("_", " "))
      end

      def document_title(document_ref, extras)
        poems = extras["poems"]
        poems&.any? ? poems.join(" · ") : super
      end
    end
  end
end
