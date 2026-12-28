# frozen_string_literal: true

require_relative "iospe_epidoc_parser"
require_relative "epidoc_inscription_adapter"

module Nabu
  module Adapters
    # IOSPE³ — Ancient Inscriptions of the Northern Black Sea, third edition
    # (King's College London with the Institute for the History of Material
    # Culture, Russian Academy of Sciences; github.com/kingsdigitallab/iospe;
    # site iospe.kcl.ac.uk): the Greek and Latin inscriptions of the Greek
    # cities of the northern Black Sea coast — Tyras and Olbia, the Berezan
    # graffiti, Chersonesos, and the Byzantine inscriptions of the Crimea —
    # with English and Russian translations (Ukrainian on a few Berezan
    # graffiti). A thin composition of the IospeEpidocParser dialect with a
    # SPARSE GitFetch: the repo is a whole Kiln web application (87 MB —
    # Solr, Cantaloupe, XSLT, site assets), and the cone takes only the
    # inscription folder and the two place authority lists the records
    # point into.
    #
    # == Census (2026-12-28, commit e0d1215ffe9c, sparse clone of the cone)
    #
    # Delivery grains upstream serves, and which the adapter takes:
    # - kiln/webapps/ROOT/content/xml/tei/inscriptions/<vol>.<n>.xml —
    #   1,605 inscription records, one EpiDoc TEI file each (volume 1
    #   Tyras and Olbia 69, volume 2.1 the Berezan graffiti 597 — parts
    #   2.1.1: 537 and 2.1.2: 60 —, volume 3 Chersonesos 592, volume 5
    #   the Byzantine inscriptions 347): TAKEN, one document per record.
    # - inscriptions/encoding-desc.xml — the shared encodingDesc every
    #   record XIncludes, the folder's 1,606th file: SKIPPED BY RULE
    #   (counted in discovery_skips) — not an inscription.
    # - content/xml/tei/alists/origPlace.xml and findspot.xml — the place
    #   authority lists: TAKEN INTO THE CONE as lookup tables (the records'
    #   Pleiades and GeoNames ids live there), never documents.
    # - content/xml/tei/alists/bibliography.xml (the bibliography the
    #   records' bib: pointers name), the other authority lists and indices
    #   (months, centuries, divine, persons…), content/xml/tables, the
    #   stylesheets, the site images (logos; the inscription photographs
    #   are not in the repository — each record's facsimile/graphic @url
    #   names an image the site's image server holds): REJECTED at the
    #   fetch (outside the cone).
    #
    # Every record carries one edition div: grc 1,602 · la 2 (1.24, 1.49)
    # · one untagged edition (its lines take the inner tags). 405 Berezan
    # graffiti and 3 Chersonesos records hold the template's empty edition
    # (a "Greek text here" comment): metadata-only documents (text_layer
    # none), dated and placed. Translations with prose: English 913
    # records, Russian 933, Ukrainian 11; the Berezan graffiti mostly carry
    # empty translation divs (no sibling).
    #
    # Dry parse of the pin (2026-12-28, 7.3 s): 3,462 documents (1,605
    # records — 408 metadata-only — + 1,857 translation siblings: eng 913 ·
    # rus 933 · ukr 11) / 7,600 passages (5,322 edition lines — grc 5,263,
    # lat 59 — + 2,278 translation paragraphs), 0 parse errors, 1 skip by
    # rule.
    #
    # Reconciliation: upstream's folder holds 1,606 files = 1,605
    # inscriptions + encoding-desc.xml (skipped by rule). The site
    # (iospe.kcl.ac.uk) did not answer on 2026-12-28, so its own lists
    # could not be read; the desk count of 1,606 is the file count.
    #
    # == License
    #
    # The repository root's LICENSE: "MIT License · Copyright (c) 2023
    # King's Digital Lab" — "Permission is hereby granted, free of charge,
    # to any person obtaining a copy of this software and associated
    # documentation files (the "Software"), to deal in the Software without
    # restriction, including without limitation the rights to use, copy,
    # modify, merge, publish, distribute, sublicense, and/or sell copies of
    # the Software … The above copyright notice and this permission notice
    # shall be included in all copies or substantial portions of the
    # Software." The records carry no availability statement of their own;
    # the root licence is taken at face value → attribution (the notice
    # travels with the credit to the editors).
    class Iospe < Nabu::Adapter
      include EpidocInscriptionAdapter

      SLUG = "iospe"
      REPO_URL = "https://github.com/kingsdigitallab/iospe"
      TEI_DIR = File.join("kiln", "webapps", "ROOT", "content", "xml", "tei")
      RECORDS_DIR = File.join(TEI_DIR, "inscriptions")
      AUTHORITY_FILES = %w[origPlace.xml findspot.xml].freeze
      SPARSE_PATHS = (["/#{RECORDS_DIR}/"] + AUTHORITY_FILES.map { |name| "/#{TEI_DIR}/alists/#{name}" }).freeze
      RECORD_FILENAME = /\A\d+(?:\.\d+)*[a-z]?\.xml\z/
      SHARED_INCLUDE = "encoding-desc.xml"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "IOSPE³ — Ancient Inscriptions of the Northern Black Sea, third edition (King's College London " \
              "and the Institute for the History of Material Culture, St Petersburg)",
        license: "MIT License at the repository root (\"MIT License · Copyright (c) 2023 King's Digital Lab · " \
                 "Permission is hereby granted, free of charge, to any person obtaining a copy of this software " \
                 "and associated documentation files (the \"Software\"), to deal in the Software without " \
                 "restriction … The above copyright notice and this permission notice shall be included in all " \
                 "copies or substantial portions of the Software.\"); the records carry no statement of their " \
                 "own, so the root licence is taken at face value",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "epidoc-inscription"
      )

      def self.manifest = MANIFEST

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      # The shared XInclude target, counted by name (class note); any other
      # file in the folder that is not a record name is unrecognized.
      def discovery_skips(workdir)
        files = Dir.glob(File.join(workdir, RECORDS_DIR, "*.xml")).map { |path| File.basename(path) }
        shared = files.count(SHARED_INCLUDE)
        strays = files.reject { |name| name == SHARED_INCLUDE || RECORD_FILENAME.match?(name) }.sort
        notes = []
        notes << "#{SHARED_INCLUDE}: the encodingDesc every record XIncludes skipped by rule" if shared.positive?
        notes += strays.map { |name| "#{name}: not an inscription file name" }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: shared, unrecognized: strays.size, notes: notes)
      end

      private

      def parser
        @parser ||= IospeEpidocParser.new(urn_prefix: "urn:nabu:#{SLUG}:")
      end

      def record_paths(workdir)
        Dir.glob(File.join(workdir, RECORDS_DIR, "*.xml")).select { |path| RECORD_FILENAME.match?(File.basename(path)) }
      end
    end
  end
end
