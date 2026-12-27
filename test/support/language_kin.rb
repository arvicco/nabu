# frozen_string_literal: true

require_relative "../../lib/nabu/query/language_kin"

module Nabu
  module TestSupport
    # The reader-side kin table (Query::LanguageKin) is read from the lect
    # registry; the suite pins it to the verbatim fixture copy, as it pins
    # the alias table, so a run reads the same edges on every box.
    def self.pin_language_kin!
      registry = File.expand_path("../fixtures/nabu-lects", __dir__)
      Nabu::Query::LanguageKin.table = Nabu::Query::LanguageKin.load(registry)
    end
  end
end

Nabu::TestSupport.pin_language_kin!
