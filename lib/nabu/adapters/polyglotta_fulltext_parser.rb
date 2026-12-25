# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"

module Nabu
  module Adapters
    # Parser family polyglotta-fulltext-html: one full-text page of the
    # Bibliotheca Polyglotta (index.php?page=fulltext&vid=<n>&view=fulltext)
    # read into its versions and their aligned sentences.
    #
    # The page's text sits in div.infofulltekstfelt as a run of
    # div.BolkContainer blocks. When the first block holds page=source links
    # it is the HEADER: one cell per version, the link's text the version
    # label ("Chi: Xuanzang 玄奘 (649CE) T.251 848c4 - 848c23") and its tvid
    # the version id. Every later block is one section; its div.textvar
    # columns follow the header's order, each holding one span.paragraph per
    # sentence record, and a block's columns carry the same number of spans
    # — so sentence n of the text is the n-th span across the blocks in
    # every version, the number the versions share. A column's language is
    # the class of its inner div (Sanskrit, Tibetan, Chinese, Uighur …),
    # the most frequent one over its cells.
    #
    # A page WITHOUT a header block (some single-version Vinaya texts) is
    # one version whose sentences are laid out over a varying number of
    # columns per block: every span, block by block and column by column,
    # is the next sentence.
    #
    # Inside a span, footnote markers (a.fotnote, a superscript number)
    # point at notes the column keeps after its spans (a.internt named by
    # the marker's href); the marker leaves the text and the note's text
    # rides the sentence.
    class PolyglottaFulltextParser
      Version = Data.define(:column, :label, :version_id, :language_class, :sentences)
      # +number+ the sentence number the versions share; +cell+ the site's
      # id of this version's cell.
      Sentence = Data.define(:number, :text, :cell, :notes)
      Text = Data.define(:title, :headed, :versions)

      LETTER = /[\p{L}\p{N}]/
      CELL_ID = /\A(\d+)bi\z/
      TVID = /[?&;]tvid=(\d+)/

      def self.parse(html) = new.parse(html)

      def parse(html)
        doc = Nokogiri::HTML(html)
        blocks = doc.css("div.infofulltekstfelt div.BolkContainer").to_a
        title = clean(doc.at_css("div.venstrefulltekstfelt div.bverknavn a")&.text)
        if blocks.first&.at_css("a[href*='page=source']")
          Text.new(title: title, headed: true, versions: headed_versions(blocks))
        else
          Text.new(title: title, headed: false, versions: [headerless_version(blocks)].compact)
        end
      end

      private

      def headed_versions(blocks)
        headers = blocks.first.css("> div.textvar").map do |cell|
          link = cell.at_css("a[href*='page=source']")
          [clean(link&.text).sub(/\s+-\z/, ""), link && link["href"][TVID, 1]]
        end
        columns = Array.new(headers.size) { { sentences: [], classes: Hash.new(0) } }
        number = 0
        blocks.drop(1).each do |block|
          cells = block.css("> div.textvar").first(headers.size)
          spans = cells.map { |cell| cell.css("span.paragraph").to_a }
          cells.each_with_index do |cell, index|
            tally_class(cell, columns[index][:classes])
            notes = notes_of(cell)
            spans[index].each_with_index do |span, offset|
              sentence = sentence(span, number + offset + 1, notes)
              columns[index][:sentences] << sentence if sentence
            end
          end
          number += spans.map(&:size).max.to_i
        end
        headers.each_with_index.map do |(label, tvid), index|
          Version.new(column: index + 1, label: label.empty? ? nil : label, version_id: tvid,
                      language_class: majority(columns[index][:classes]), sentences: columns[index][:sentences])
        end
      end

      def headerless_version(blocks)
        classes = Hash.new(0)
        sentences = []
        number = 0
        blocks.each do |block|
          block.css("> div.textvar").each do |cell|
            tally_class(cell, classes)
            notes = notes_of(cell)
            cell.css("span.paragraph").each do |span|
              number += 1
              sentence = sentence(span, number, notes)
              sentences << sentence if sentence
            end
          end
        end
        return nil if number.zero?

        Version.new(column: 1, label: nil, version_id: nil, language_class: majority(classes), sentences: sentences)
      end

      def tally_class(cell, classes)
        cell.css("> div").each do |div|
          name = div["class"].to_s.strip
          classes[name] += 1 unless name.empty?
        end
      end

      def majority(classes) = classes.max_by { |name, count| [count, name] }&.first

      # The column's notes, by the anchor name a marker's href points at.
      def notes_of(cell)
        cell.css("a.internt[name]").to_h { |anchor| [anchor["name"], clean(anchor.text)] }
      end

      def sentence(span, number, notes)
        markers = span.css("a.fotnote")
        found = markers.filter_map { |marker| notes[marker["href"].to_s.delete_prefix("#")] }
        markers.each(&:remove)
        text = clean(span.text)
        return nil unless text.match?(LETTER)

        Sentence.new(number: number, text: text, cell: span["id"].to_s[CELL_ID, 1],
                     notes: found.reject(&:empty?))
      end

      def clean(text) = Nabu::Normalize.nfc(text.to_s.tr(" ", " ").gsub(/[[:space:]]+/, " ").strip)
    end
  end
end
