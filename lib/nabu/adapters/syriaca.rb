# frozen_string_literal: true

require_relative "../syriaca_tei"
require_relative "../syriaca_places"
require_relative "../persons/syriaca_persons"

module Nabu
  module Adapters
    # Syriaca.org — the Syriac Reference Portal's authority data (Vanderbilt
    # et al.; srophe/syriaca-data): the Syriac Gazetteer, the persons
    # (authors and saints) and the works (the hagiography catalogue and the
    # New Handbook of Syriac Literature), registered as an AUTHORITY MODULE
    # (the cigs/dprr shape): discover mints NO documents. Each sync derives
    # what a held seam reads — the "syriaca" place-index slice and its
    # Pleiades/GeoNames crosswalk (Nabu::SyriacaPlaces), and the "syriaca"
    # person-index slice whose texts lane lists each author's works,
    # resolved to the held documents (Nabu::SyriacaPersons). The work
    # registry reads the held corpus's own work numbers directly
    # (Store::WorkRegistry, family "syriaca").
    #
    # == fetch: the sparse GitFetch cone
    #
    # The repository is the eXist application's data package (792 MB with
    # its history; 29,223 bibliography records, the SPEAR factoids, the
    # app's stylesheets). The authority records are three directories:
    # data/places/tei (3,485), data/persons/tei (3,030) and data/works/tei
    # (1,840 hagiography records + 984 under nhsl/tei — 2,824) ≈ 140 MB
    # of TEI. Nothing is materialized beside upstream's tree.
    #
    # == Delivery grains (censused 2026-12-20, HEAD 05d74c29)
    #
    # One TEI file per record, named "<n>.xml" by its syriaca.org id. Not
    # taken: the bibliography (data/bibl) and SPEAR (data/spear) — outside
    # the cone, no held seam reads them; the stray non-numbered
    # data/persons/tei/test (a copy of record 10) and the editor's *.xpr
    # project files — skipped by Nabu::SyriacaTei::RECORD_FILE. Upstream's
    # own totals and the derived counts agree: 3,485 places, 3,030
    # persons, 2,824 works.
    #
    # == License (per record, read over the whole tree 2026-12-20)
    #
    # No repository licence. Every record's publicationStmt/availability
    # carries `<licence target="http://creativecommons.org/licenses/by/3.0/">`
    # "Distributed under a Creative Commons Attribution 3.0 Unported
    # License" (places 3,339, persons 2,818, works 2,824) or the 4.0
    # equivalent (places 173, persons 225; a few records carry both) →
    # class attribution, credit Syriaca.org: The Syriac Reference Portal.
    class Syriaca < Nabu::Adapter
      REPO_URL = "https://github.com/srophe/syriaca-data.git"

      SPARSE_PATHS = [Nabu::SyriacaTei::PLACES_DIR, Nabu::SyriacaTei::PERSONS_DIR,
                      Nabu::SyriacaTei::WORKS_DIRS.first, "README.md"].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "syriaca",
        name: "Syriaca.org — the Syriac Gazetteer, persons and works (authority module)",
        license: "CC BY 3.0 / CC BY 4.0 per record (each record's <licence>: \"Distributed under a " \
                 "Creative Commons Attribution 3.0 Unported License\", some 4.0; credit Syriaca.org: " \
                 "The Syriac Reference Portal, https://syriaca.org/ — no repository-wide licence)",
        license_class: "attribution",
        upstream_url: "https://syriaca.org/",
        parser_family: "syriaca-tei"
      )

      def self.manifest = MANIFEST

      def self.place_index_producer? = true

      def self.place_index_producer(catalog:)
        Nabu::SyriacaPlaces::Producer.new(catalog: catalog)
      end

      def self.person_index_producer? = true

      def self.person_index_producer(catalog:)
        Nabu::SyriacaPersons::Producer.new(catalog: catalog)
      end

      # An authority module mints no documents (the cigs/dprr shape).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        nil
      end

      def parse(document_ref)
        raise ParseError, "#{document_ref.id}: syriaca is an authority module, not a text source — " \
                          "its records derive into the place and person indexes; parse is unreachable"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end
    end
  end
end
