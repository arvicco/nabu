# frozen_string_literal: true

require "yaml"

module Nabu
  module Ops
    # The site's placeholder guard (owner ruling 2026-12-26: a half-made
    # page fails the work; it never reaches the gate). It reads the TRACKED
    # sources of the public site — every page, every include (generated or
    # hand-written) and every data file — so it runs without a Jekyll build,
    # in the suite (test/site/site_placeholders_test.rb) and in
    # `rake site:check`.
    #
    # Three findings:
    #   * a stock placeholder word anywhere ("pending", "TODO", "TBD",
    #     "coming soon", "not declared", "to be written", "placeholder",
    #     "lorem", "n/a", "nothing held", "no content held");
    #   * a table cell that states an absence where the reader needs a
    #     value — empty, a dash, "none", "n/a", "unknown", "?", a bare "0" —
    #     or that merely repeats its row's name;
    #   * a data-file field that carries prose (description, contents,
    #     upstream, license, function, holdings, summary, note) and is empty
    #     or punctuation only.
    #
    # ALLOWLIST is explicit and small: [path, line fragment, reason] — a
    # legitimate use of a flagged word (a technical term, a quoted value),
    # never an unfilled cell.
    class SitePlaceholders
      Finding = Data.define(:path, :line, :text, :reason)

      WORDS = [
        [/\bpending\b/i, "a pending placeholder"],
        [/\bTODO\b|\bTBD\b|\bFIXME\b/, "a to-do marker"],
        [/coming soon/i, "a coming-soon placeholder"],
        [/not declared/i, "a not-declared placeholder"],
        [/to be written/i, "a to-be-written placeholder"],
        [/\bplaceholder\b/i, "a placeholder"],
        [/\blorem\b/i, "filler text"],
        [%r{(?<![\w/])n/a(?![\w/])}i, "an n/a cell"],
        [/\b(?:nothing|no content) held\b/i, "an absence where a description belongs"]
      ].freeze
      ABSENT_CELL = %r{\A(?:|—|–|-|none|n/a|unknown|\?|0|tbd|todo)\z}i
      PROSE_KEYS = %w[description contents upstream license function holdings summary note].freeze
      PUNCTUATION_ONLY = /\A[\p{P}\p{S}\s]*\z/

      # The published sources: pages, includes, data, the agent files.
      GLOBS = ["**/*.md", "**/*.html", "_includes/**/*", "_data/*.yml", "axis/*.yml", "*.txt"].freeze
      # Not published (Jekyll's exclude list) or not site prose.
      EXCLUDED = %w[MAINTENANCE.md Gemfile Gemfile.lock].freeze
      EXCLUDED_DIRS = %r{\A(?:_site|vendor|\.bundle|\.jekyll-cache)/}

      ALLOWLIST = [
        ["news/_posts/2026-07-21-the-character-desk.md", "an honest placeholder with a counted footer",
         "a technical term: the rare-character display's last-resort box glyph"],
        ["news/_posts/2026-07-21-the-japanese-phase.md", "rare-character placeholder with",
         "a technical term: the rare-character display's last-resort box glyph"],
        ["news/_posts/2026-07-21-the-japanese-phase.md", "the placeholder box only as a true last resort",
         "a technical term: the rare-character display's last-resort box glyph"],
        ["news/_posts/2026-08-06-the-lect-layer-stabilizes.md", "`pending` (a named refinement",
         "quotes the lect posture value `pending`, a declared vocabulary term"],
        ["news/_posts/2026-08-07-the-dating-pendings-close.md", "The dating pendings close",
         "a dated news title about closing the dating gaps; published URL and feed entry"],
        ["news/_posts/2026-08-07-the-dating-pendings-close.md", "the real pending was",
         "news prose about the dating gaps that the post records as closed"],
        ["news/_posts/2026-09-02-the-indic-cosmopolis-eastern-edge.md", "one template placeholder reading",
         "quotes an upstream edition's own unfilled template value as a parsing fact"],
        ["news/_posts/2026-09-27-places-ruled-dictionaries-grouped-canon-titled.md", "whose placeholder records",
         "describes the upstream catalogue's own title-only records"],
        ["news/_posts/2026-10-12-pallava-stone-gupta-pillars-pampas-verse.md", "zero pending postures",
         "news prose: no posture was left in the pending state"],
        ["axis/_fragments.yml", "resolved to the real glyph or a placeholder",
         "a technical term: the gaiji display's stand-in glyph"],
        ["axis/sinitic.md", "resolved to the real glyph or a placeholder",
         "a technical term: the gaiji display's stand-in glyph (generated from axis/_fragments.yml)"]
      ].freeze

      def initialize(site_dir:)
        @site_dir = site_dir
      end

      def files
        GLOBS.flat_map { |glob| Dir.glob(glob, base: @site_dir) }.uniq.sort.select do |rel|
          File.file?(File.join(@site_dir, rel)) && !EXCLUDED.include?(rel) && !rel.match?(EXCLUDED_DIRS)
        end
      end

      def findings
        files.flat_map { |rel| scan_file(rel) }.reject { |finding| allowed?(finding) }
      end

      private

      def scan_file(rel)
        text = File.read(File.join(@site_dir, rel), encoding: "UTF-8")
        found = []
        text.each_line.with_index(1) do |line, number|
          WORDS.each do |pattern, reason|
            found << Finding.new(path: rel, line: number, text: line.strip, reason: reason) if line.match?(pattern)
          end
          found.concat(table_findings(rel, line, number)) if line.start_with?("|")
        end
        found.concat(data_findings(rel, text)) if rel.start_with?("_data/") && rel.end_with?(".yml")
        found
      end

      def table_findings(rel, line, number)
        return [] if line.match?(/\A\|[\s|:-]+\|?\s*\z/) # the header rule

        cells = line.strip.sub(/\A\|/, "").sub(/\|\z/, "").split(/(?<!\\)\|/).map(&:strip)
        name = plain(cells.first)
        cells.each_with_index.filter_map do |cell, index|
          reason = if cell.match?(ABSENT_CELL) then "an absent table cell (#{cell.empty? ? 'empty' : cell})"
                   elsif index.positive? && !name.empty? && !cell.include?("](") && plain(cell).casecmp?(name)
                     "a cell that only repeats the row's name"
                   end
          Finding.new(path: rel, line: number, text: line.strip[0, 160], reason: reason) if reason
        end
      end

      def plain(cell) = cell.to_s.gsub(%r{<span[^>]*></span>|[`*_]}, "").gsub(/\[([^\]]*)\]\([^)]*\)/, '\1').strip

      def data_findings(rel, text)
        data = YAML.safe_load(text, aliases: true)
        walk(data, []).map do |path, value|
          Finding.new(path: rel, line: 0, text: "#{path.join('.')}: #{value.inspect}",
                      reason: "a prose field left empty")
        end
      rescue Psych::Exception
        []
      end

      def walk(node, path)
        case node
        when Hash
          node.flat_map do |key, value|
            hit = PROSE_KEYS.include?(key.to_s) && (value.nil? || value.to_s.match?(PUNCTUATION_ONLY))
            hit ? [[path + [key], value]] : walk(value, path + [key])
          end
        when Array then node.each_with_index.flat_map { |value, index| walk(value, path + [index]) }
        else []
        end
      end

      def allowed?(finding)
        ALLOWLIST.any? { |path, fragment, _| finding.path == path && finding.text.include?(fragment) }
      end
    end
  end
end
