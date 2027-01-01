# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # One print page of a Digital Dictionaries of South Asia dictionary as
    # the site serves it (https://dsal.uchicago.edu/cgi-bin/app/
    # <dictionary>_query.py?page=<n>), read into its entries. Shared by
    # every DSAL dictionary adapter (DsalDictionary); what an entry's
    # headword, grammar and etymology look like is each dictionary's own.
    #
    # == The page (read 2027-01-01 across Platts, Steingass, Molesworth,
    #    Sheth and Gundert)
    #
    # The page's entries stand in one container, <div class='container
    # mb-5 rounded shadow px-4 py-3'>, one <div> per printed entry, in
    # print order, between a pager above and a pager below (Previous Page
    # · "Page <n>" with the page image link · Next Page). Each entry opens
    # with its headword block <hw>…</hw>: Perso-Arabic (<pa>), Devanagari
    # (<d>), a transliteration (<i>) or bold runs (<b>) — the script
    # pairs of a dictionary's own print. A page past the end of the digital
    # text, or a page of the print that carries no entry, answers a single
    # div "Please click next to see digital content for this page." — no
    # entry: such a page is EMPTY.
    module DsalPages
      CONTAINER_OPEN = "<div class='container mb-5 rounded shadow px-4 py-3'>"
      PAGER_OPEN = "<div class='container mb-3 roboto_slab_regular'>"
      # One entry div as the site's template writes it: the opening tag on
      # its own line, the entry, the closing tag on its own line. Read as
      # text, not through an HTML tree: the entries carry unbalanced spans
      # (a closing </span> with no opening one) and unknown elements that
      # an HTML parser re-nests across the divs.
      ENTRY_DIV = %r{^[ \t]*<div>[ \t]*\n(?<html>.*?)\n[ \t]*</div>[ \t]*$}m
      NO_CONTENT = "Please click next to see digital content for this page."

      # One entry: its position on the page (1-based) and its HTML (the
      # div's inner HTML, verbatim but for the template's indentation).
      Entry = Data.define(:index, :html)
      Page = Data.define(:number, :entries, :empty) do
        def empty? = empty
      end

      module_function

      # The Page of +html+ (the served page) numbered +number+.
      def page(html, number:)
        entries = divs(html).select { |div| div.include?("<hw>") }.each_with_index.map do |div, index|
          Entry.new(index: index + 1, html: div.strip)
        end
        Page.new(number: number, entries: entries, empty: entries.empty?)
      end

      # The divs of the page's entry container that carry no <hw> and are
      # not the "no digital content" notice: counted, never guessed.
      def headless(html)
        divs(html).reject { |div| div.include?("<hw>") || div.include?(NO_CONTENT) || div.strip.empty? }
                  .map { |div| text(div)[0, 80] }
      end

      # The inner HTML of every div in the entry container, in page order.
      def divs(html)
        start = html.index(CONTAINER_OPEN) or return []
        body = start + CONTAINER_OPEN.size
        stop = html.index(PAGER_OPEN, body) || html.size
        html[body...stop].scan(ENTRY_DIV).flatten
      end

      # The entry's text: tags taken off, a new line where the print opens a
      # new paragraph (<span class="new_p">) or a new definition
      # (<definition>), white space within a line folded to one space.
      # Nothing else is touched.
      def text(entry_html)
        fragment = Nokogiri::HTML::DocumentFragment.parse(entry_html)
        fragment.css("span.new_p, definition").each do |node|
          node.add_previous_sibling(Nokogiri::XML::Text.new("\n", fragment.document))
        end
        fragment.text.split("\n").map { |line| line.gsub(/\s+/, " ").strip }.reject(&:empty?).join("\n")
      end
    end
  end
end
