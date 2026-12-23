# frozen_string_literal: true

module Nabu
  module Ops
    # The `function:` phrase a kind: module registry row declares — what the
    # module DOES, in a few words ("place-decisions registry — which
    # gazetteer place a source's name denotes"). The site's holdings cells
    # print it where a corpus prints its counts: a module mints no documents
    # by design, so "nothing held yet" would misdescribe it as an empty
    # corpus.
    #
    # Read straight from the registry tree (config/sources/<slug>.yml)
    # rather than carried on SourceRegistry::Entry: the phrase is site prose,
    # never a derivation input, and the registry class sits inside the
    # derivation fingerprint's code closure (an edit there dirties every
    # source stamp).
    #
    # Load-time rules: the key belongs on kind: module rows only; the phrase
    # is one non-blank line of at most MAX_LENGTH characters and carries NO
    # DIGITS — a hand-typed figure drifts (the site SSOT guards' rule); live
    # counts ride the holdings cell from the catalog instead. A module with
    # no phrase is listed by #missing (the shipped-registry guard fails on
    # it).
    class ModuleFunctions
      KEY = "function"
      MAX_LENGTH = 80

      def self.load(sources_path)
        data = RegistryTree.load(sources_path)
        functions = {}
        missing = []
        data.each do |slug, config|
          next unless config.is_a?(Hash)

          phrase = config[KEY]
          if config["kind"] == "module"
            phrase.nil? ? missing << slug : functions[slug] = validate!(slug, phrase)
          elsif !phrase.nil?
            raise ValidationError, "source #{slug.inspect}: #{KEY}: is the one-line role of a kind: module row"
          end
        end
        new(functions, missing: missing)
      end

      def self.validate!(slug, phrase)
        unless phrase.is_a?(String) && !phrase.strip.empty? && !phrase.include?("\n") &&
               phrase.length <= MAX_LENGTH
          raise ValidationError, "source #{slug.inspect}: #{KEY} must be one non-blank line of at most " \
                                 "#{MAX_LENGTH} characters, got #{phrase.inspect}"
        end
        if phrase.match?(/\d/)
          raise ValidationError, "source #{slug.inspect}: #{KEY} carries no numbers (live counts come " \
                                 "from the catalog), got #{phrase.inspect}"
        end

        phrase.strip
      end
      private_class_method :validate!

      attr_reader :missing

      def initialize(functions = {}, missing: [])
        @functions = functions.freeze
        @missing = missing.freeze
      end

      def [](slug) = @functions[slug]

      def to_h = @functions
    end
  end
end
