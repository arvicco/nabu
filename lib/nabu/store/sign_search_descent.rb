# frozen_string_literal: true

require "json"

require_relative "../normalize"
require_relative "../letter_descent"

module Nabu
  module Store
    # The letter-descent part of the sign search index (Store::SignSearch,
    # no table of its own): every edge child letter ← parent letter that a
    # character entry of English Wiktionary states — the Translingual
    # entries (wiktionary-mul) and the character entries of every held
    # language section (wiktionary-phn's 𐤀 with its Descendants tree,
    # wiktionary-grc's Ω "a variant of omicron (Ο)" …) — read by
    # Nabu::LetterDescent from the entry's Descendants list or its
    # etymology's wording, filed twice under script "letter":
    #
    #   kind descent-up    key = the child,  sign/glyph = the parent
    #   kind descent-down  key = the parent, sign/glyph = the child
    #
    # field is how the edge was read ("descendants" | "prose"); text is the
    # edge as JSON — relation, uncertain, the entry it was read from (its
    # shelf, headword and urn), how the entry names each letter, the
    # parent's romanization and name, the clause verbatim (prose), the
    # grouping nodes passed through (descendants). One indexed read per
    # step of the walk (Query::LetterDescent), never a scan of the shelves
    # at question time.
    #
    # Read from each shelf's own held file (canonical/<slug>/…/kaikki.org-
    # dictionary-*.jsonl, the lines naming the character part of speech):
    # the shelves store descendants flattened, and the tree's shape is what
    # says which letter a descendant hangs from (the Unihan Cantonese
    # precedent: the builder reads the held file where the shelf does not
    # carry the field). Each edge cites the shelf entry of the record it
    # was read from — the record's k-th character entry of its headword is
    # the shelf's k-th character entry of that headword (a shelf keeps its
    # records in file order). A record whose headword is a Han character or
    # no single letter is not read; a shelf the catalogue does not hold is
    # not read: an edge cites an entry the library holds, or it is not
    # filed.
    module SignSearchDescent
      # The shelves read: every held English Wiktionary shelf.
      SHELF_PREFIX = "wiktionary-"
      # A shelf's held file (WiktionaryKaikki's FILENAME convention; a store
      # file names it rather than loading the adapters).
      FILE_GLOB = "kaikki.org-dictionary-*.jsonl"
      CHARACTER_LINE = /"pos":\s*"character"/
      CHARACTER_URN = /:character(?::\d+)?\z/
      HAN = /\p{Han}/

      SCRIPT = "letter"
      UP = "descent-up"
      DOWN = "descent-down"

      module_function

      # Every row, as [script, kind, key, sign, glyph, field, text, depth].
      def each_row(catalog, canonical_dir, &)
        return unless catalog.table_exists?(:dictionaries) && catalog.table_exists?(:dictionary_entries)

        catalog[:dictionaries].where(Sequel.like(:slug, "#{SHELF_PREFIX}%")).order(:slug)
                              .select_map(%i[id slug language]).each do |id, slug, language|
          path = Dir.glob(File.join(canonical_dir.to_s, slug, "**", FILE_GLOB)).min or next
          shelf_rows(catalog, path, shelf: { id: id, slug: slug, language: language }, &)
        end
      end

      def shelf_rows(catalog, path, shelf:)
        seen = Hash.new(0)
        File.foreach(path, encoding: Encoding::UTF_8) do |line|
          next unless line.match?(CHARACTER_LINE)

          record = parse(line) or next
          next unless record["pos"] == "character"

          headword = Normalize.nfc(record["word"].to_s.strip)
          next if headword.match?(HAN) || !LetterDescent.letter?(headword)

          urn = character_urns(catalog, shelf, headword)[seen[headword]]
          seen[headword] += 1
          next if urn.nil?

          edges(headword, record).each do |edge|
            text = JSON.generate(edge_record(edge, headword, urn, shelf))
            yield [SCRIPT, UP, edge.child, edge.parent, edge.parent, edge.basis, text, 1]
            yield [SCRIPT, DOWN, edge.parent, edge.child, edge.child, edge.basis, text, 1]
          end
        end
      end

      def edges(headword, record)
        LetterDescent.tree_edges(headword: headword, descendants: record["descendants"]) +
          LetterDescent.prose_edges(headword: headword, text: record["etymology_text"].to_s)
      end

      def edge_record(edge, headword, urn, shelf)
        {
          "relation" => edge.relation, "uncertain" => edge.uncertain, "shelf" => shelf[:slug],
          "language" => shelf[:language], "entry" => headword, "urn" => urn,
          "child_label" => edge.child_label, "parent_label" => edge.parent_label,
          "child_roman" => edge.child_roman, "parent_roman" => edge.parent_roman,
          "parent_name" => edge.parent_name, "said" => edge.said,
          "through" => edge.through.empty? ? nil : edge.through
        }.compact
      end

      # The urns of +headword+'s live character entries in the shelf, in
      # entry order (read through the shelf's folded-headword index).
      def character_urns(catalog, shelf, headword)
        folded = Normalize.search_form(headword, language: shelf[:language])
        folded = headword if folded.empty?
        catalog[:dictionary_entries].where(dictionary_id: shelf[:id], headword_folded: folded, headword: headword,
                                           withdrawn: false)
                                    .order(:id).select_map(:urn).grep(CHARACTER_URN)
      end

      def parse(line)
        JSON.parse(line)
      rescue JSON::ParserError
        nil
      end
    end
  end
end
