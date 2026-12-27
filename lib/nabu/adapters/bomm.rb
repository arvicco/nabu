# frozen_string_literal: true

require_relative "bomm_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # BOMM — the Base de l'occitan médiéval et moderne (github.com/lemma-oc/BOMM,
    # J.-B. Camps and G. G. Couffignal, École des chartes / Sorbonne): the
    # lemmatised Old Occitan of R. Anthony Lodge's edition of the accounts of
    # the consuls of Montferrand in Auvergne, 1273–1319 (Éditions en ligne de
    # l'École des chartes 16, 2016), every word segmented and lemmatised by
    # hand against the DOM's lemmas — the library's first hand-lemmatised Old
    # Occitan text. Parser family bomm-tei.
    #
    # == Licence (the repository README, read first-hand 2026-12-27)
    #
    # "Les textes médiévaux sont du domaine public. … Medieval texts are free
    # of known copyright restrictions." (Public Domain Mark 1.0) and "Le reste
    # est mis à disposition selon une licence Creative Commons Attribution -
    # Partage dans les Mêmes Conditions 4.0 International (CC BY-SA 4.0)." The
    # lemmatisation and markup are the "rest" → attribution (share-alike kept on what is passed on).
    #
    # == Delivery grains (the repository at fba56eaf, 2019-03-26, censused
    # 2026-12-27)
    #
    # A sparse clone of xml/ and README.md. xml/Montferrand_pos.xml is the
    # ACCEPTED grain: the whole edition (front matter, the eight registers,
    # the glossary of 1,589 entries, the index of names, the notes), 40,851
    # words with their lemma. Document = register: CC 155, CC 174, CC 156,
    # CC 157, CC 158, CC 159, CC 160, CC 539 → 8 documents, urn
    # urn:nabu:bomm:<register id downcased> (cc155). Passage = account entry
    # (the edition's own <item xml:id>, …:cc155:CC1.1), and each Occitan
    # heading of a register (…:cc156:h1): 2,389 entries + the headings. The
    # register's own words match the edition count: 40,740 <w> in the
    # registers' bodies, the other 111 in the glossary's examples.
    # REJECTED, by rule: xml/Montferrand.xml (the earlier, partly lemmatised
    # state of the same edition — 14,387 words carry a glossary link only);
    # xml/Flamenca.xml (15,030 lemmatised tokens of the opening of Flamenca,
    # no document: the lemma layer laid on the held manuscript, see
    # Store::BommFlamencaProjection). Not fetched (outside the sparse paths):
    # tsv/ (the same tokens as training tables), models_pie/ (a 24 MB
    # lemmatiser model), referentiels/ (lemma and tag lists), xsl/ (the
    # project's own transforms), the article PDF. The glossary (Lodge's,
    # each entry linked to the DOM) is not built as a dictionary here.
    #
    # == The mined axes
    #
    # Dating: each register's span from the editor's dates on its entries
    # (<date when|notBefore|notAfter>, 6 to 120 a register), year grain,
    # class artifact — the accounts were written in the year they record.
    # Place: Montferrand (Puy-de-Dôme, now part of Clermont-Ferrand), every
    # register — the consulate whose accounts they are. Lemmas ride the
    # tokens annotation (form, lemma, gloss_ref); DOM homograph numbers are
    # stripped at the lemma index (LemmaKeys), never in the stored token.
    class Bomm < Nabu::Adapter
      SLUG = "bomm"
      LANGUAGE = "pro"
      REPO_URL = "https://github.com/lemma-oc/BOMM.git"
      SPARSE_PATHS = %w[xml README.md].freeze
      TEXT_FILE = "xml/Montferrand_pos.xml"
      LAYER_FILE = "xml/Flamenca.xml"
      SKIPPED = {
        "xml/Montferrand.xml" => "the earlier state of the same edition, partly lemmatised (superseded by " \
                                 "Montferrand_pos.xml)",
        LAYER_FILE => "the lemmatised opening of Flamenca — no document: the lemma layer laid on the held " \
                      "Carcassonne manuscript (cometa)"
      }.freeze
      PLACE = "Montferrand"
      YEAR = /\A(\d{4})/
      private_constant :YEAR

      CREDIT = "R. Anthony Lodge, éd., Les comptes des consuls de Montferrand (1273–1319), Paris, École " \
               "des chartes, 2016; segmentation and lemmatisation J.-B. Camps and G. G. Couffignal (BOMM)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "BOMM — the accounts of the consuls of Montferrand (1273–1319), lemmatised Old Occitan",
        license: "README, verbatim: \"Medieval texts are free of known copyright restrictions.\" (Public " \
                 "Domain Mark 1.0); \"Le reste est mis à disposition selon une licence Creative Commons " \
                 "Attribution - Partage dans les Mêmes Conditions 4.0 International (CC BY-SA 4.0).\"",
        license_class: "attribution",
        upstream_url: "https://github.com/lemma-oc/BOMM",
        parser_family: "bomm-tei",
        credit: CREDIT
      )

      def self.manifest = MANIFEST

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, TEXT_FILE)
        return unless File.file?(path)

        registers(path).each do |register|
          block.call(Nabu::DocumentRef.new(
                       source_id: SLUG, id: "urn:nabu:#{SLUG}:#{register.id.downcase}",
                       path: File.expand_path(path), metadata: { "register" => register.id }
                     ))
        end
      end

      def discovery_skips(workdir)
        dir = File.join(workdir, "xml")
        files = Dir.exist?(dir) ? Dir.children(dir).sort.map { |name| "xml/#{name}" } : []
        others = files - [TEXT_FILE]
        known, unknown = others.partition { |name| SKIPPED.key?(name) }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: known.size, unrecognized: unknown.size,
          notes: known.map { |name| "#{name}: skipped by rule — #{SKIPPED.fetch(name)}" } +
                 unknown.map { |name| "#{name}: unrecognized — review" }
        )
      end

      def parse(document_ref)
        register = registers(document_ref.path).find { |r| r.id == document_ref.metadata.fetch("register") }
        raise ParseError, "#{document_ref.id}: register gone from #{TEXT_FILE}" unless register

        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: title(register), metadata: metadata(register))
        register.units.each_with_index do |unit, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{unit.id}", language: LANGUAGE,
                                        text: Normalize.nfc(unit.text), sequence: sequence,
                                        annotations: annotations(unit))
        end
        raise ParseError, "#{document_ref.id}: no entries" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      # One parse of the edition per adapter instance (the loader reuses one
      # adapter across the eight registers of the one file).
      def registers(path)
        @registers ||= {}
        @registers[path] ||= BommTeiParser.new.registers(SourceRead.utf8_file(path, label: path),
                                                         name: path)
      end

      # "1. REGISTRE CC 155" → "Montferrand, consuls' accounts — register CC 155 (1274–1275)".
      def title(register)
        shelf = register.title.to_s.sub(/\A[\w ]*?\.\s*REGISTRE\s*/i, "").strip
        shelf = register.id if shelf.empty?
        span = years(register)
        "Montferrand, accounts of the consuls — register #{shelf}#{" (#{span.uniq.join('–')})" if span}"
      end

      def metadata(register)
        span = years(register)
        {
          "register" => register.id, "place" => PLACE, "editor" => "R. Anthony Lodge",
          "date" => span && { "not_before" => span.first, "not_after" => span.last, "class" => "artifact",
                              "raw" => "the editor's dates on the register's entries, #{span.uniq.join('–')}" },
          "sections" => (register.heads.uniq unless register.heads.empty?)
        }.compact
      end

      # [first year, last year] of the editor's dates on the register's
      # entries, or nil.
      def years(register)
        found = register.dates.flat_map { |date| date.values_at("when", "not_before", "not_after") }
                              .filter_map { |value| value.to_s[YEAR, 1]&.to_i }
        found.empty? ? nil : found.minmax
      end

      def annotations(unit)
        dates = unit.dates.map { |date| date["raw"] }.compact
        { "kind" => unit.kind, "tokens" => unit.tokens, "dates" => (dates unless dates.empty?) }.compact
      end
    end
  end
end
