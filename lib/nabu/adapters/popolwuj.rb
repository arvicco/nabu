# frozen_string_literal: true

require_relative "multepal_tei_parser"

module Nabu
  module Adapters
    # The Popol Wuj in K'iche' — the TEI edition of the Multepal project
    # (University of Virginia; Allison Bigelow, Rafael Alvarado and the
    # project's encoders) of the one surviving witness: the copy made by the
    # Dominican Francisco Ximénez at Chichicastenango in 1701–1703, Newberry
    # Library, Ayer MS 1515, vol. 2, ff. 1r–56v. Ximénez wrote the K'iche' in
    # the left column and his Spanish translation in the right; the encoding
    # is diplomatic (his line breaks, hyphens, abbreviations, deletions and
    # marginalia kept), after the transcription of the Ohio State University
    # online edition. Parser family multepal-tei.
    #
    # == Upstream (read 2026-12-25, commit b97020ee7ae2, 2022-05-11)
    #
    # github.com/Multepal/popolwuj-original — the organisation's edition
    # repository (158 MB: a web site, facsimile PDFs, scripts). The text is
    # ONE file, xom-all-flat-mod-pnums.xml (810,889 bytes): the K'iche'
    # column (155 paragraphs — 95 numbered by the encoders p01 … p97, 60
    # unnumbered, most of them short ones in the closing lists of lords; 5,279 lines, 112
    # folio sides) and the Spanish column (paragraphs pointing at the K'iche'
    # ones by corresp). The fetch is a blobless sparse clone of that file
    # with LICENSE and README.
    #
    # == Grains
    #
    # Taken: the K'iche' column, document urn:nabu:popolwuj:ximenez (language
    # quc), passage = paragraph (…:ximenez:p02); and the Spanish column as its
    # sibling urn:nabu:popolwuj:ximenez-es (language spa), keyed by the same
    # paragraph keys. Not fetched (outside the cone): the -lbids twin of the
    # same text with line ids (xom-all-flat-mod-pnums-lbids.xml, and its SAVE
    # copy), the Escolios (escolios/, Ximénez's Spanish scholia, folios 1–6
    # only), the thematic annotation and topic files (multepal/), the HTML
    # renderings, trash/, facsimiles and site assets. A stray XML file in the
    # workdir is counted as a rule skip.
    #
    # Dry parse of the whole file (2026-12-25): 2 documents, 293 passages —
    # K'iche' 155 paragraphs (149,826 characters; the longest, p31, 8,420),
    # Spanish 138 (185,481 characters, 1,570 expanded abbreviations). 131
    # keys pair across the columns; 24 are K'iche'-only and 7 Spanish-only,
    # where the encoders numbered one column and not the other (the K'iche'
    # p34 and p58 carry no xml:id, so they read p33.1 and p57.1 against the
    # Spanish p34 and p58; the closing lists split differently). Upstream
    # advertises no paragraph total; the file is the whole of ff. 1r–56v
    # (112 folio sides per column). The later repository Multepal/popolwuj-ximenez-original carries a
    # revised encoding of the same file but no licence, and its paragraphs
    # nest inside one another (the Spanish column opens inside the K'iche'
    # one): not taken.
    #
    # == Licence
    #
    # LICENSE (MIT), verbatim: "Copyright (c) 2018 Multepal / Permission is
    # hereby granted, free of charge, to any person obtaining a copy of this
    # software and associated documentation files (the \"Software\"), to deal
    # in the Software without restriction, including without limitation the
    # rights to use, copy, modify, merge, publish, distribute, sublicense,
    # and/or sell copies …" subject to the notice being kept → attribution.
    # The text itself is a sixteenth-century work in an eighteenth-century
    # copy.
    class Popolwuj < Nabu::Adapter
      SLUG = "popolwuj"
      REPO_URL = "https://github.com/Multepal/popolwuj-original.git"
      TEXT_FILE = "xom-all-flat-mod-pnums.xml"
      SPARSE_PATHS = [TEXT_FILE, "LICENSE", "README.md"].freeze
      URN = "urn:nabu:popolwuj:ximenez"
      SPANISH_URN = "#{URN}-es".freeze
      MANUSCRIPT = "Newberry Library, Ayer MS 1515, vol. 2, ff. 1r–56v"
      COPY = "Francisco Ximénez, Santo Tomás Chichicastenango, 1701–1703"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Popol Wuj — the K'iche' text and Ximénez's Spanish (Multepal TEI of Newberry Ayer MS 1515)",
        license: "MIT (LICENSE verbatim: \"Copyright (c) 2018 Multepal\" … \"Permission is hereby granted, " \
                 "free of charge, to any person obtaining a copy … to deal in the Software without " \
                 "restriction\" with the notice kept); the work itself is sixteenth-century, the copy 1701–1703",
        license_class: "attribution",
        upstream_url: "https://github.com/Multepal/popolwuj-original",
        parser_family: "multepal-tei",
        credit: "Multepal project (University of Virginia), the Popol Wuj TEI after Newberry Library Ayer MS 1515"
      )

      COLUMNS = {
        URN => { language: "quc", title: "Popol Wuj — the K'iche' text (Ximénez's copy, 1701–1703)",
                 date: { "not_before" => 1554, "not_after" => 1558, "class" => "composition",
                         "raw" => "written down in Latin letters by K'iche' lords of Q'umarkaj c. 1554–1558, " \
                                  "from the last generation of rulers it names; the only witness is " \
                                  "Ximénez's copy of 1701–1703" } },
        SPANISH_URN => { language: "spa", title: "Popol Wuj — Ximénez's Spanish column (1701–1703)",
                         date: { "not_before" => 1701, "not_after" => 1703, "class" => "composition",
                                 "raw" => "Ximénez's translation, written beside his copy at " \
                                          "Chichicastenango, 1701–1703" } }
      }.freeze

      def self.manifest = MANIFEST

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, TEXT_FILE)
        return unless File.file?(path)

        COLUMNS.each_key do |urn|
          metadata = urn == SPANISH_URN ? { "kind" => "translation" } : {}
          yield Nabu::DocumentRef.new(source_id: SLUG, id: urn, path: File.expand_path(path), metadata: metadata)
        end
      end

      # Any other XML in the workdir (the -lbids twin, a stray) is a rule
      # skip, counted with its note.
      def discovery_skips(workdir)
        others = Dir.glob(File.join(workdir, "*.xml")).map { |path| File.basename(path) } - [TEXT_FILE]
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: others.size,
          notes: others.sort.map { |name| "#{name}: skipped by rule — not the edition file #{TEXT_FILE}" }
        )
      end

      def parse(document_ref)
        column = COLUMNS.fetch(document_ref.id)
        document = Nabu::Document.new(urn: document_ref.id, language: column[:language], title: column[:title],
                                      canonical_path: document_ref.path,
                                      metadata: metadata(document_ref, column))
        paragraphs = MultepalTeiParser.new.paragraphs(document_ref.path, language: column[:language])
        paragraphs.each_with_index do |para, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{para.key}", language: column[:language],
                                        text: para.text, sequence: sequence, annotations: annotations(para))
        end
        raise ParseError, "#{document_ref.path}: no #{column[:language]} paragraphs" if document.empty?

        document
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      def metadata(document_ref, column)
        {
          "kind" => document_ref.metadata["kind"],
          "manuscript" => MANUSCRIPT,
          "copy" => COPY,
          "date" => column[:date].dup
        }.compact
      end

      def annotations(para)
        {
          "folio" => para.folio,
          "line" => para.line,
          "folio_end" => para.folio_end == para.folio ? nil : para.folio_end,
          "topics" => para.topics.empty? ? nil : para.topics,
          "expansions" => para.expansions.empty? ? nil : para.expansions
        }.compact
      end
    end
  end
end
