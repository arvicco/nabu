# frozen_string_literal: true

require_relative "paasonen_mw_parser"
require_relative "../fetch/git_fetch"

module Nabu
  module Adapters
    # Heikki Paasonen's *Mordwinisches Wörterbuch* — the dialect dictionary
    # of Erzya and Moksha from his fieldwork of 1889–1912 (Paasonen,
    # 1865–1919), compiled by Kaino Heikkilä and edited by Martti Kahla,
    # published by the Finno-Ugrian Society in four volumes (1990–1996,
    # Lexica Societatis Fenno-Ugricae XXIII), as the raw XML of the EMERALD
    # project (Erzya-Moksha Electronic Resources and Linguistic Diversity,
    # Jack Rueter; github.com/rueter/emerald,
    # emerald/dictionaries/mordwinisches_woerterbuch_all.xml, 30 MB).
    #
    # == Licence (read first-hand 2026-12-23)
    #
    # No licence text: the repository has no LICENSE and the dictionaries
    # README none. The Finno-Ugrian Society's own page for the work
    # (sgr.fi/fi/items/show/413) states, verbatim: "For the time being,
    # the Finno-Ugrian Society provides open access to the raw version and
    # interlinked sub-articles of the electronic dictionary, located at the
    # home site of its compiler Jack Rueter." Recorded as stated →
    # attribution, credited to Paasonen, Heikkilä, Kahla, the Society and
    # the EMERALD project.
    #
    # == Delivery grains (the emerald/dictionaries/ cone)
    #
    # - mordwinisches_woerterbuch_all.xml — the dictionary. TAKEN, as two
    #   shelves from the one file: paasonen-mw-myv (the Erzya side of each
    #   sub-article) and paasonen-mw-mdf (the Moksha side). The work prints
    #   both languages in one article; a shelf has one language, and the
    #   registry's two nodes (myv, mdf under urj-mdv) are where the entries
    #   belong. Each entry's body carries the whole sub-article — both
    #   languages' forms, the senses, the examples.
    # - erme_geo.csv — the table of Paasonen's 221 locales (code, names,
    #   dialect group, district, coordinates). Not a document: read as a
    #   sidecar, its dialect column becoming each entry's dialect facet.
    # - README.md — prose.
    #
    # Reconciliation: upstream advertises "nearly 7,000 macro articles";
    # the file holds 6,911 <ez> macro articles, 21,562 <e> entries and
    # 36,431 sub-articles with a language group, which give 24,235 Erzya
    # and 19,866 Moksha entries (28,402 language blocks record no form and
    # mint nothing — PaasonenMwParser). Nothing is skipped.
    #
    # == fetch
    #
    # A sparse git clone of the emerald/dictionaries/ cone only: the
    # repository is 550 MB, almost all of it the scans of a Shoksha
    # newspaper this source does not read. The repository has not moved
    # since 2022; sync_policy manual.
    class PaasonenMw < Nabu::Adapter
      REPO_URL = "https://github.com/rueter/emerald"
      DIR = "emerald/dictionaries"
      SPARSE_PATHS = [DIR].freeze
      FILENAME = "mordwinisches_woerterbuch_all.xml"
      LOCALES = "erme_geo.csv"

      # Shelf slug → [language, title].
      SHELVES = {
        "paasonen-mw-myv" => ["myv", "H. Paasonens Mordwinisches Wörterbuch — Erzya"],
        "paasonen-mw-mdf" => ["mdf", "H. Paasonens Mordwinisches Wörterbuch — Moksha"]
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "paasonen-mw",
        name: "H. Paasonens Mordwinisches Wörterbuch (EMERALD XML)",
        license: "No licence text; the Finno-Ugrian Society's page for the work (sgr.fi/fi/items/show/413), " \
                 "verbatim: \"For the time being, the Finno-Ugrian Society provides open access to the raw " \
                 "version and interlinked sub-articles of the electronic dictionary, located at the home site " \
                 "of its compiler Jack Rueter.\" Credit: Heikki Paasonen (fieldwork 1889–1912); Kaino " \
                 "Heikkilä (compiler), Martti Kahla (editor), Suomalais-Ugrilainen Seura 1990–1996; " \
                 "the EMERALD XML by Jack Rueter",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "paasonen-mw-xml"
      )

      def self.manifest
        MANIFEST
      end

      def self.content_kind = :dictionary

      # One ref per shelf over the one file.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, DIR, FILENAME)
        return unless File.file?(path)

        SHELVES.each_key do |slug|
          yield Nabu::DocumentRef.new(
            source_id: manifest.id, id: "#{slug}:#{FILENAME}",
            path: File.expand_path(path), metadata: { "dictionary" => slug }
          )
        end
      end

      def parse(document_ref)
        slug = document_ref.metadata.fetch("dictionary")
        language, title = SHELVES.fetch(slug)
        document = Nabu::DictionaryDocument.new(slug: slug, language: language, title: title,
                                                canonical_path: document_ref.path)
        locales = PaasonenMwParser.locales(File.join(File.dirname(document_ref.path), LOCALES))
        PaasonenMwParser.new(locales: locales).each_entry(document_ref.path, language: language) do |entry|
          document << entry
        end
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "paasonen-mw: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url
        REPO_URL
      end
    end
  end
end
