# frozen_string_literal: true

require_relative "epidoc_inscription_parser"

module Nabu
  module Adapters
    # The shared adapter behaviour of the epidoc-inscription family (IRCyr,
    # IRT, USEP, AshLI): one base document per inscription record plus,
    # when the registry row opts in (`translations: true`), one -<lang>
    # translation sibling per served translation language — the isicily
    # lane (translation prose as its own document, cited p<ordinal>, the
    # first paragraph anchored at the edition's first line by "corresp").
    #
    # An including adapter defines #record_paths(workdir) (the record files
    # it takes, absolute, unsorted) and #parser (an EpidocInscriptionParser
    # instance); its .manifest supplies the source id.
    module EpidocInscriptionAdapter
      TRANSLATION_TITLES = { "eng" => "English", "ita" => "Italian", "deu" => "German", "fra" => "French",
                             "ara" => "Arabic", "kat" => "Georgian", "rus" => "Russian",
                             "ukr" => "Ukrainian" }.freeze

      def initialize(translations: false)
        super()
        @translations = translations
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        record_paths(workdir).flat_map { |path| record_refs(File.expand_path(path)) }.sort_by(&:id).each(&block)
      end

      def parse(document_ref)
        if document_ref.metadata["kind"] == "translation"
          parse_translation(document_ref, document_ref.metadata.fetch("language"))
        else
          parser.parse(document_ref.path, urn: document_ref.id)
        end
      end

      private

      def base_urn(path) = "#{parser.urn_prefix}#{parser.class.record_id(path)}"

      def record_refs(path)
        base = base_urn(path)
        refs = [Nabu::DocumentRef.new(source_id: manifest.id, id: base, path: path)]
        return refs unless @translations

        languages = begin
          parser.siblings(path).translations
        rescue ParseError
          [] # malformed: only the base ref, whose parse re-raises the quarantine
        end
        refs + languages.map do |language|
          suffix = EpidocInscriptionParser::TRANSLATION_SUFFIXES.fetch(language)
          Nabu::DocumentRef.new(source_id: manifest.id, id: "#{base}-#{suffix}", path: path,
                                metadata: { "kind" => "translation", "language" => language })
        end
      end

      def parse_translation(document_ref, language)
        base = base_urn(document_ref.path)
        original = parser.parse(document_ref.path, urn: base)
        anchor = original.first&.urn&.delete_prefix("#{base}:")
        label = "#{TRANSLATION_TITLES.fetch(language)} translation"
        document = Nabu::Document.new(
          urn: document_ref.id, language: language,
          title: original.title ? "#{original.title} — #{label}" : label,
          canonical_path: document_ref.path, metadata: { "kind" => "translation" },
          license_override: original.license_override
        )
        parser.translations(document_ref.path, anchor_suffix: anchor).fetch(language, [])
              .each_with_index do |(cite, text, corresp), sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{cite}", language: language, text: text,
                                        sequence: sequence, annotations: corresp ? { "corresp" => corresp } : {})
        end
        if document.empty?
          raise ParseError, "#{document_ref.path}: no #{language} translation prose for #{document_ref.id}"
        end

        document
      rescue ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end
    end
  end
end
