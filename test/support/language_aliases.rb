# frozen_string_literal: true

require_relative "../../lib/nabu/query/language_aliases"

module Nabu
  module TestSupport
    # The reader-side alias table (Query::LanguageAliases) is derived from
    # the lect registry; the suite pins it to the verbatim fixture copy so a
    # run reads the same table on every box — with or without a synced
    # canonical/nabu-lects.
    def self.pin_language_aliases!
      registry = File.expand_path("../fixtures/nabu-lects", __dir__)
      Nabu::Query::LanguageAliases.table = Nabu::Query::LanguageAliases.load(registry)
    end
  end
end

Nabu::TestSupport.pin_language_aliases!
