# frozen_string_literal: true

require_relative "../errors"

module Nabu
  module Adapters
    # One Pramāṇa page read as its Markdown view (indike.org/pramana/<path>
    # ?format=md). Parser family pramana-md. Every page has the same shape:
    #
    #   <!-- Pramāṇa, a library of Indian primary sources · <url> -->
    #   [Pramāṇa](…) › … › <this node>            the breadcrumb
    #   # Title (IAST title)
    #   - **Field:** value                        Language, Date, Author,
    #                                             Extent, Text, Source
    #   ## Main works / ## Contents (n)           list sections
    #   ### Heading                               a section heading of the text
    #   ### [label](<url>)                        one passage, its lines below;
    #   > …                                       a translation (never the text)
    #   _First K of N passages. [Read on](…)_     the page shows a prefix only
    #   ## Translations / Commentaries / …        trailing sections
    #
    # A list line is "- [label](<url>) — <description>". In a Contents list
    # the description says what the child is: "N parts" (a node of the
    # work's own structure), "N passages" (a range node the site mints for a
    # long flat run, its last segment "a-b"), or nothing (one passage).
    class PramanaPageParser
      BASE = "https://indike.org/pramana/"
      HEAD = /\A<!-- Pramāṇa, a library of Indian primary sources · #{Regexp.escape(BASE)}(\S+) -->/
      FIELD = /\A- \*\*([^*:]+):\*\* (.*)\z/
      LINK_LINE = /\A- \[(.*)\]\(#{Regexp.escape(BASE)}([^)\s]+)\)(?: — (.*))?\z/
      PASSAGE_HEAD = /\A### \[([^\]]+)\]\(#{Regexp.escape(BASE)}([^)\s]+)\)\s*\z/
      TRUNCATED = /\A_First ([\d,]+) of ([\d,]+) passages\./
      # Markdown's backslash escapes of ASCII punctuation (\[ \] \* \_ …).
      ESCAPE = %r|\\([!-/:-@\[-`{-~])|

      Child = Data.define(:label, :path, :kind, :count)
      Listing = Data.define(:section, :label, :path, :description)
      PagePassage = Data.define(:label, :path, :lines, :headings)
      Page = Data.define(:path, :title, :prose, :breadcrumb, :fields, :listings, :children, :passages,
                         :truncation) do
        def truncated? = !truncation.nil?

        # Shows no text of its own while it lists children: a work page
        # whose text sits below (the Viyāhapannatti) is read through them.
        def textless? = passages.empty? && !children.empty?

        def field(name) = fields[name]
      end

      def self.unescape(text) = text.gsub(ESCAPE, '\1')

      def parse(markdown, expected_path: nil)
        lines = markdown.to_s.delete_prefix("﻿").lines.map(&:chomp)
        path = lines.first.to_s[HEAD, 1] or raise ParseError, "#{expected_path}: not a Pramāṇa page (no head line)"
        if expected_path && path != expected_path
          raise ParseError, "#{expected_path}: the page is #{path}, not the page asked for"
        end

        read(path, lines)
      end

      private

      def read(path, lines)
        state = { section: nil, fields: {}, listings: [], children: [], passages: [], headings: [], title: nil,
                  breadcrumb: nil, truncation: nil, passage: nil, prose: [] }
        lines.drop(1).each { |line| step(state, line) }
        close_passage(state)
        Page.new(path: path, title: state[:title], prose: state[:prose], breadcrumb: state[:breadcrumb] || [],
                 fields: state[:fields],
                 listings: state[:listings], children: state[:children], passages: state[:passages],
                 truncation: state[:truncation])
      end

      def step(state, line)
        return heading_line(state, line) if line.start_with?("### ")
        return section_line(state, line) if line.start_with?("## ")
        return state[:title] ||= line.delete_prefix("# ").strip if line.start_with?("# ")
        return state[:breadcrumb] ||= breadcrumb(line) if line.start_with?("[Pramāṇa](")
        return truncation_line(state, line) if line.match?(TRUNCATED)
        return close_passage(state) if line.strip == "---"
        return passage_line(state, line) if state[:passage]

        list_line(state, line)
      end

      def heading_line(state, line)
        close_passage(state)
        if (match = line.match(PASSAGE_HEAD))
          state[:passage] = { label: match[1], path: match[2], lines: [], headings: state[:headings] }
          state[:headings] = []
        else
          state[:headings] += [self.class.unescape(line.delete_prefix("### ").strip)]
        end
      end

      def section_line(state, line)
        close_passage(state)
        state[:section] = line.delete_prefix("## ").sub(/\s*\([\d,]+\)\z/, "").strip
      end

      def truncation_line(state, line)
        close_passage(state)
        match = line.match(TRUNCATED)
        state[:truncation] = { shown: Integer(match[1].delete(","), 10), total: Integer(match[2].delete(","), 10) }
      end

      def passage_line(state, line)
        return if line.strip.empty? || line.start_with?(">")

        state[:passage][:lines] << self.class.unescape(line.rstrip)
      end

      def list_line(state, line)
        if state[:section].nil? && (match = line.match(FIELD))
          state[:fields][match[1]] = match[2].strip
        elsif state[:section].nil? && state[:title] && state[:fields].empty? && !line.strip.empty?
          state[:prose] << self.class.unescape(line.strip) # the names line, then the description
        elsif (match = line.match(LINK_LINE)) && state[:section]
          listing = Listing.new(section: state[:section], label: match[1], path: match[2],
                                description: match[3].to_s.strip)
          state[:listings] << listing
          state[:children] << child(listing) if state[:section] == "Contents"
        end
      end

      def child(listing)
        case listing.description
        when /\A([\d,]+) parts?\z/
          Child.new(listing.label, listing.path, :parts, Integer(Regexp.last_match(1).delete(","), 10))
        when /\A([\d,]+) passages?\z/
          Child.new(listing.label, listing.path, :range, Integer(Regexp.last_match(1).delete(","), 10))
        when "" then Child.new(listing.label, listing.path, :passage, 1)
        else Child.new(listing.label, listing.path, :other, nil)
        end
      end

      def close_passage(state)
        passage = state[:passage] or return
        state[:passage] = nil
        state[:passages] << PagePassage.new(label: passage[:label], path: passage[:path], lines: passage[:lines],
                                            headings: passage[:headings])
      end

      def breadcrumb(line)
        line.split(" › ").map do |crumb|
          match = crumb.match(/\A\[(.*)\]\(#{Regexp.escape(BASE)}?([^)]*)\)\z/)
          match ? [match[1], match[2]] : [crumb.strip, nil]
        end
      end
    end
  end
end
