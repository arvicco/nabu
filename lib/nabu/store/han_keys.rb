# frozen_string_literal: true

require_relative "builder_write"

module Nabu
  module Store
    # The Han dictionary keys (migration 075): the Unihan fields the
    # dictionary shelf (Adapters::Unihan) leaves unread, precompiled from the
    # held members under canonical/unihan into han_keys, so the Han card and
    # the sign lookup read one indexed lookup (the desk-commands law).
    #
    # == The fields (census over Unihan 17.0, the held members)
    #
    #   Unihan_DictionaryIndices.txt
    #     kKangXi           70,342  Kangxi zidian page.position ("0531.150")
    #     kHanYu            55,820  Hanyu Da Zidian volume+page.position
    #                               ("21237.070")
    #     kMorohashi        49,075  Dai Kan-Wa jiten entry ("14913",
    #                               "04711'", "H001", ":E0101" = the
    #                               variation-selector glyph tag)
    #     kSBGY             19,588  Song-edition Guangyun page.position
    #                               ("353.14")
    #     kGSR               7,405  Karlgren, Grammata Serica Recensa
    #                               ("0535a": series 0535, member a)
    #   Unihan_DictionaryLikeData.txt
    #     kPhonetic         22,456  Casey's phonetic series ("456",
    #                               "1471*": * = not in Casey under it)
    #     kCangjie          29,189  the Cangjie input code ("YITD")
    #     kFourCornerCode   16,916  the four-corner code ("0090.4")
    #   Unihan_Readings.txt
    #     kCantonese        29,936  Jyutping readings ("jat1")
    #
    # Counts are lines (one per character and field); a line may carry
    # several space-separated items, and each item is its own row.
    #
    # Derivable by construction: f(canonical/unihan) — drop-and-reproject;
    # wired into both rebuild flavours and the unihan post-sync refresh. A
    # tree without the members yields the honest empty table, never an
    # error.
    module HanKeys
      TABLE = :han_keys
      SOURCE_SLUG = "unihan"

      # field → the member file that carries it.
      FIELDS = {
        "kKangXi" => "Unihan_DictionaryIndices.txt",
        "kHanYu" => "Unihan_DictionaryIndices.txt",
        "kMorohashi" => "Unihan_DictionaryIndices.txt",
        "kSBGY" => "Unihan_DictionaryIndices.txt",
        "kGSR" => "Unihan_DictionaryIndices.txt",
        "kPhonetic" => "Unihan_DictionaryLikeData.txt",
        "kCangjie" => "Unihan_DictionaryLikeData.txt",
        "kFourCornerCode" => "Unihan_DictionaryLikeData.txt",
        "kCantonese" => "Unihan_Readings.txt"
      }.freeze

      CODEPOINT = /\AU\+(\h{4,6})\z/

      Summary = Data.define(:rows, :characters, :fields)

      module_function

      # The rows read first, then the old ones replaced in one transaction
      # (BuilderWrite): members gone where the last build held rows leave
      # them and fail; on a fresh catalogue an absent cone is the honest
      # empty table.
      def rebuild!(catalog:, canonical_dir:)
        root = canonical_dir && File.join(canonical_dir, SOURCE_SLUG)
        rows = []
        FIELDS.group_by { |_field, file| file }.each do |file, pairs|
          path = root && File.join(root, file)
          next unless path && File.file?(path)

          rows.concat(read(path, pairs.map(&:first)))
        end
        write!(catalog, rows)
        Summary.new(rows: rows.size, characters: rows.map { |row| row[:codepoint] }.uniq.size,
                    fields: rows.group_by { |row| row[:field] }.transform_values(&:size).sort.to_h)
      end

      def write!(catalog, rows)
        return unless catalog.table_exists?(TABLE)

        BuilderWrite.replace!(catalog, builder: "han keys", rows: -> { catalog[TABLE] }) do
          catalog[TABLE].delete
          rows.each_slice(5_000) { |slice| catalog[TABLE].multi_insert(slice) }
        end
      end

      # The rows one member file gives for the wanted fields.
      def read(path, fields)
        rows = []
        File.foreach(path, encoding: Encoding::UTF_8) do |line|
          next if line.start_with?("#")

          code, field, value = line.chomp.split("\t", 3)
          next unless value && fields.include?(field)

          hex = code[CODEPOINT, 1] or next
          codepoint = hex.to_i(16)
          seen = {}
          value.split.each do |item|
            key = fold(field, item) or next
            next if seen[key]

            seen[key] = true
            rows << { codepoint: codepoint, field: field, value: item, key: key }
          end
        end
        rows
      end

      # One item folded for lookup; the same fold reads what a reader
      # types (Query::HanKeys). nil when nothing is left to key.
      def fold(field, item)
        text = item.to_s.strip
        key = case field
              when "kMorohashi" then text.sub(/:.*\z/, "").sub(/\A0+(?=\d)/, "").upcase
              when "kGSR" then text.sub(/\A0+(?=\d)/, "").downcase
              when "kKangXi", "kSBGY" then page_position(text)
              when "kPhonetic" then text.delete("*").sub(/\A0+(?=\d)/, "").upcase
              when "kCangjie" then text.upcase
              when "kCantonese" then text.downcase
              else text # kHanYu, kFourCornerCode: as written
              end
        key.empty? ? nil : key
      end

      # "0531.150" → "531.150": the page loses its leading zeros, the
      # position stays as written.
      def page_position(text)
        page, position = text.split(".", 2)
        page = page.to_s.sub(/\A0+(?=\d)/, "")
        position ? "#{page}.#{position}" : page
      end
    end
  end
end
