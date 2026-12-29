# frozen_string_literal: true

require_relative "language_aliases"
require_relative "language_kin"

module Nabu
  module Query
    # A search by a language the library holds no text in reads the
    # language it descends from, and says so. The codemap folds the
    # reader's spelling onto the registry's anchor (bo and tib onto bod,
    # modern Tibetan), and the library files its Tibetan text under the
    # older anchors of the same ladder — Classical Tibetan (xct), the parent
    # edge of bod in the registry — so `search --lang bo` found nothing
    # though 16,000 Classical Tibetan documents are held. The bridge is the
    # registry's own parent edge (Query::LanguageKin, the rule the
    # dictionary lookup already follows), taken only when the language
    # asked holds no passage under any of its codes and its nearest
    # ancestor is a language (never a family) that does; a language with
    # text of its own is never widened.
    #
    # Query-side only: stored codes stay as the adapters minted them.
    module HeldLanguage
      # +asked+ the code as typed, +code+ the code searched instead, with
      # both languages' names.
      Fallback = Data.define(:asked, :asked_name, :code, :name) do
        def note
          "no text is filed under #{asked_name} (#{asked}); searched #{name} (#{code}), " \
            "the language #{asked_name} descends from"
        end
      end

      module_function

      # The Fallback for +lang+ on +catalog+, or nil when the language
      # holds text itself, names a stage, or has no ancestor holding any.
      def fallback(catalog, lang, kin: LanguageKin.table)
        return nil if lang.nil? || lang.to_s.include?(":") || catalog.nil?
        return nil if held?(catalog, LanguageAliases.variants(lang.to_s))

        parent = kin.kin(lang.to_s).find { |each| each.relation == :parent }
        return nil if parent.nil? || parent.family || parent.node.include?(":")
        return nil unless held?(catalog, parent.codes)

        Fallback.new(asked: lang.to_s, asked_name: parent.of, code: parent.node, name: parent.name)
      end

      # Whether any live passage is filed under one of +codes+ (one probe
      # on the passages' language index).
      def held?(catalog, codes)
        return false if codes.empty?

        !catalog[:passages].where(language: codes, withdrawn: false).select(1).first.nil?
      end
    end
  end
end
