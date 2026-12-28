# frozen_string_literal: true

require "json"

require_relative "../normalize"

module Nabu
  module Query
    # A letter's descent across scripts: the chain up to the earliest
    # ancestor the held entries name, and the tree down, by script, each
    # step with the entry it was read from — the record `nabu char
    # --descent` prints, the sign tool serves under `descent` and the
    # Descent screen of `nabu server` draws (one code path; the page places
    # it, never computes it).
    #
    # Read from the letter-descent part of the sign search index
    # (Store::SignSearchDescent): one indexed read per step, never a scan.
    # An edge is what its cited entry says — an English Wiktionary
    # character entry (Translingual, or a held language section's: the
    # Phoenician 𐤀, the Ancient Greek Ω), its Descendants list or its
    # etymology's wording — never a ruling of the library; where several
    # entries state the same step, every one is cited, and every shelf
    # cited is named under +attribution+.
    #
    # == The chain up
    #
    # From the letter asked, each step takes one parent: a step stated
    # without a hedge before a hedged one; a direct step ("from", "derived
    # from", a descendants list …) before "ultimately from"; then the step
    # most entries state. The other parents a letter is given are kept
    # beside the chain (+other_parents+), never dropped.
    #
    # == The tree down
    #
    # Breadth first from the letter asked: each child hangs from the first
    # letter that reaches it; a step that reaches a letter already placed
    # is kept as an edge off the tree.
    #
    # == The drawing (+descent+)
    #
    # The record the Descent screen's tree drawing reads (the shape
    # Query::EtymDescent gives a word's descent): the chain is the walked
    # line, each ancestor's other children its sisters (SISTERS drawn, the
    # rest counted), the letter's own children drawn up to DESCENDANTS.
    # A node is a letter: its glyph, code point, script (the character
    # database's), the name and romanization the entries give it.
    class LetterDescent
      SHELF = "wiktionary-mul"
      # The data's name: English Wiktionary's character entries, the
      # Translingual ones and every held language section's.
      SOURCE_LABEL = "English Wiktionary's character entries"
      # The shelf's licence class where the catalogue does not name it.
      LICENSE_CLASS = "attribution"

      UP = "descent-up"
      DOWN = "descent-down"

      # const: the walk's guard against a cycle in stated edges.
      MAX_DEPTH = 40
      # const: letters the tree down holds before it stops (the widest held
      # tree, Brahmi's, is about sixty).
      DOWN_CAP = 400
      # const: sisters drawn under one ancestor before the count (the
      # drawing's cap, one row and a half; the count opens that ancestor's
      # own descent).
      SISTERS = 8
      # const: the asked letter's own children drawn before the count (the
      # widest held letter, Brahmi 𑀅, has a dozen direct children).
      DESCENDANTS = 60

      # Relations a step states directly (before "ultimately from").
      INDIRECT = ["ultimately from"].freeze

      LIMITS = "Each step is what the cited Wiktionary entry says — read from its descendants list or from " \
               "the wording of its etymology — not a ruling of the library; a step no held entry states is not " \
               "drawn."

      Edge = Struct.new(:child, :parent, :relation, :uncertain, :sources, :info, keyword_init: true)

      # +catalog+: the catalogue handle; +ucd+: the character database seam
      # (Nabu::Ucd) or nil — scripts and names then go unnamed.
      def initialize(catalog:, ucd: nil)
        @catalog = catalog
        @ucd = ucd
      end

      # Is the letter-descent index built?
      def available?
        return false unless @catalog&.table_exists?(:sign_search)

        !@catalog[:sign_search].where(kind: %w[descent-up descent-down], script: "letter").empty?
      end

      # The record for +glyph+ (string keys).
      def run(glyph)
        glyph = self.class.glyph_of(glyph)
        @cache = {}
        unless available?
          return base(glyph).merge("note" => "The letter-descent index is not built on this library yet; it is " \
                                             "built with the sign search index.")
        end

        line, others = climb(glyph)
        down = descend(glyph)
        record = base(glyph).merge(
          "up" => line.map { |edge| edge_record(edge) },
          "other_parents" => others.map { |edge| edge_record(edge) },
          "down" => down[:tree].map { |edge, depth| edge_record(edge).merge("depth" => depth) },
          "down_also" => down[:off].map { |edge| edge_record(edge) }
        )
        if line.empty? && down[:tree].empty?
          record["note"] = "The held entries name no parent or child letter for #{glyph}."
        else
          record["earliest"] = letter(line.empty? ? glyph : line.last.parent)
          record["descent"] = drawing(glyph, line, down)
        end
        record.merge(attribution(line + others + down[:tree].map(&:first) + down[:off]))
      end

      CODEPOINT = /\A(?:U\+)?(\h{4,6})\z/i

      # The letter an input names: the glyph itself, or a code point
      # (U+10900).
      def self.glyph_of(input)
        text = Nabu::Normalize.nfc(input.to_s.strip)
        code = text.start_with?("U+", "u+") && text[CODEPOINT, 1]
        code ? Integer(code, 16).chr(Encoding::UTF_8) : text
      rescue RangeError
        text
      end

      # The command line's lines: the chain up, the tree down by script,
      # each step with its source; the limits last.
      def self.text_lines(record)
        lines = ["#{record['glyph']}  #{record['codepoint']}#{"  ·  #{record['script']}" if record['script']}" \
                 "#{"  ·  #{record['name']}" if record['name']}", ""]
        if record["note"]
          lines << record["note"]
        else
          lines.concat(up_lines(record))
          lines.concat(down_lines(record))
        end
        lines << "" << record["limits"]
        shelves = Array(record["attribution"]).map { |row| row["source"] }
        shelves = [record["source"]] if shelves.empty?
        lines << "— #{record['source_label']}: #{shelves.join(', ')} (#{record['license_class']})"
        lines
      end

      def self.up_lines(record)
        up = record["up"]
        lines = []
        if up.empty?
          lines << "up: the held entries name no parent letter for #{record['glyph']}."
        else
          lines << "up — to the earliest letter the entries name:"
          up.each { |edge| lines << "  #{step_line(edge, upward: true)}" }
        end
        record["other_parents"].each { |edge| lines << "  also stated: #{step_line(edge, upward: true)}" }
        lines
      end

      # The tree down, depth first under each letter; the scripts counted.
      def self.down_lines(record)
        down = record["down"]
        return ["", "down: the held entries name no child letter for #{record['glyph']}."] if down.empty?

        scripts = down.map { |edge| edge["child_script"] || "script not named" }.tally
                      .map { |script, count| "#{script} #{count}" }.join(" · ")
        lines = ["", "down — #{down.size} letter#{'s' unless down.size == 1} (#{scripts}):"]
        under = down.group_by { |edge| edge["parent"] }
        walk = lambda do |glyph, depth|
          under.fetch(glyph, []).each do |edge|
            lines << "#{'  ' * depth}#{step_line(edge, upward: false)}"
            walk.call(edge["child"], depth + 1)
          end
        end
        walk.call(record["glyph"], 1)
        record["down_also"].each { |edge| lines << "  also stated: #{step_line(edge, upward: false)}" }
        lines
      end

      # "child ← relation parent", the letter the line is about with its
      # romanization, name and script; then the entries that state it.
      def self.step_line(edge, upward:)
        hedge = " (hedged)" if edge["uncertain"]
        if upward
          parent = letter_text(edge["parent"], [edge["parent_roman"], quoted(edge["parent_name"])],
                               edge["parent_script"])
          "#{edge['child']} ← #{edge['relation']}#{hedge} #{parent} — #{sources_text(edge)}"
        else
          child = letter_text(edge["child"], [edge["child_roman"], quoted(edge["child_name"])], edge["child_script"])
          "#{child} ← #{edge['relation']}#{hedge} #{edge['parent']} — #{sources_text(edge)}"
        end
      end

      def self.letter_text(glyph, bits, script)
        bits = bits.compact
        "#{glyph}#{" (#{bits.join(', ')})" unless bits.empty?}#{" [#{script}]" if script}"
      end

      def self.quoted(name) = name && "“#{name}”"

      def self.sources_text(edge)
        edge["sources"].map do |source|
          how = source["read_from"] == "descendants" ? "descendants list" : "etymology"
          shelf = " (#{source['shelf']})" if source["shelf"] && source["shelf"] != SHELF
          "#{source['entry']} entry#{shelf}, #{how}"
        end.join("; ")
      end
      private_class_method :up_lines, :down_lines, :step_line, :letter_text, :quoted, :sources_text

      private

      def base(glyph)
        letter(glyph).merge("kind" => "letter-descent", "limits" => LIMITS, "source" => SHELF,
                            "source_label" => SOURCE_LABEL, **licence(SHELF))
      end

      # A shelf's licence as its source row states it.
      def licence(slug)
        row = @catalog&.table_exists?(:sources) && @catalog[:sources].where(slug: slug).first
        { "license_class" => (row && row[:license_class]) || LICENSE_CLASS, "license" => row && row[:license] }
          .compact
      end

      # The shelves the steps cite: the spine (`source`, the Translingual
      # shelf when it states any step) and every one under `attribution`.
      def attribution(edges)
        shelves = edges.flat_map { |edge| edge.sources.map { |source| source["shelf"] } }.compact.uniq
        return {} if shelves.empty?

        shelves = ([SHELF] & shelves) + (shelves - [SHELF]).sort
        { "source" => shelves.first, **licence(shelves.first),
          "attribution" => shelves.map { |slug| { "source" => slug, **licence(slug) } } }
      end

      # -- the walk ------------------------------------------------------------------

      def climb(glyph)
        line = []
        others = []
        seen = Set[glyph]
        current = glyph
        MAX_DEPTH.times do
          parents = edges(UP, current)
          break if parents.empty?

          chosen = parents.min_by { |edge| line_rank(edge) }
          others.concat(parents - [chosen])
          break unless seen.add?(chosen.parent)

          line << chosen
          current = chosen.parent
        end
        [line, others]
      end

      def line_rank(edge)
        [edge.uncertain ? 1 : 0, INDIRECT.include?(edge.relation) ? 1 : 0, -edge.sources.size, edge.parent]
      end

      def descend(glyph)
        tree = []
        off = []
        placed = Set[glyph]
        queue = [[glyph, 0]]
        until queue.empty? || placed.size > DOWN_CAP
          current, depth = queue.shift
          next if depth >= MAX_DEPTH

          edges(DOWN, current).each do |edge|
            if placed.add?(edge.child)
              tree << [edge, depth + 1]
              queue << [edge.child, depth + 1]
            else
              off << edge
            end
          end
        end
        { tree: tree, off: off }
      end

      # The steps filed under +key+ in +kind+, one per (child, parent), each
      # with every entry that states it.
      def edges(kind, key)
        @cache[[kind, key]] ||= begin
          rows = @catalog[:sign_search].where(script: "letter", kind: kind, key: key)
                                       .order(:sign, :field).select_map(%i[sign field text])
          grouped = rows.group_by(&:first)
          grouped.map do |other, group|
            infos = group.map { |_sign, field, text| [field, parse(text)] }
            child, parent = kind == UP ? [key, other] : [other, key]
            merged = merge_info(infos)
            Edge.new(child: child, parent: parent, relation: merged["relation"],
                     uncertain: infos.all? { |_field, info| info["uncertain"] },
                     sources: infos.map { |field, info| source(field, info) }.uniq, info: merged)
          end
        end
      end

      # One edge's fields from the entries that state it: the relation an
      # etymology words directly ("derived from") first, then a descendants
      # list's, then "ultimately from"; names and romanizations from the
      # first that gives them.
      def merge_info(infos)
        ranked = infos.each_with_index.sort_by { |(field, info), index| [relation_rank(field, info), index] }
        ordered = ranked.map { |(_field, info), _index| info }
        merged = {}
        %w[relation child_label parent_label child_roman parent_roman parent_name].each do |key|
          value = ordered.map { |info| info[key] }.compact.first
          merged[key] = value if value
        end
        merged
      end

      def relation_rank(field, info)
        return 2 if INDIRECT.include?(info["relation"])

        field == "descendants" ? 1 : 0
      end

      def source(field, info)
        { "shelf" => info["shelf"], "language" => info["language"], "entry" => info["entry"], "urn" => info["urn"],
          "read_from" => field,
          "relation" => info["relation"], "said" => info["said"], "through" => info["through"] }.compact
      end

      def parse(text)
        JSON.parse(text.to_s)
      rescue JSON::ParserError
        {}
      end

      # -- records ---------------------------------------------------------------------

      def edge_record(edge)
        {
          "child" => edge.child, "parent" => edge.parent, "relation" => edge.relation,
          "uncertain" => edge.uncertain, "child_script" => script_of(edge.child),
          "parent_script" => script_of(edge.parent), "child_label" => edge.info["child_label"],
          "parent_label" => edge.info["parent_label"], "child_roman" => edge.info["child_roman"],
          "parent_roman" => edge.info["parent_roman"],
          "parent_name" => edge.info["parent_name"] || as_parent(edge.parent, "parent_name"),
          "child_name" => as_parent(edge.child, "parent_name"), "sources" => edge.sources
        }.compact
      end

      def letter(glyph)
        { "glyph" => glyph, "codepoint" => codepoint(glyph), "name" => unicode_name(glyph),
          "script" => script_of(glyph) }.compact
      end

      def codepoint(glyph) = glyph.each_char.map { |char| format("U+%04X", char.ord) }.join(" ")

      def base_char(glyph) = glyph.each_char.find { |char| !char.match?(/\p{M}|ـ/) } || glyph[0]

      def script_of(glyph)
        return nil unless @ucd && glyph && !glyph.empty?

        @ucd.script(base_char(glyph).ord)&.name
      end

      def unicode_name(glyph)
        return nil unless @ucd && glyph.size == 1

        @ucd.lookup(glyph.ord)&.display_name
      end

      # -- the drawing -------------------------------------------------------------------

      def drawing(glyph, line, down)
        walked = ([glyph] + line.map(&:parent)).reverse
        tree_edges = line.to_h { |edge| [edge.child, edge] }
        down[:tree].map(&:first).each { |edge| tree_edges[edge.child] ||= edge }
        shown = walked.dup
        hidden = {}
        walked.each do |id|
          own = id == glyph
          sisters = edges(DOWN, id).map(&:child) - walked
          cap = own ? DESCENDANTS : SISTERS
          sisters.first(cap).each do |child|
            shown << child
            tree_edges[child] ||= edges(DOWN, id).find { |edge| edge.child == child }
          end
          hidden[id] = [sisters.size - cap, 0].max
        end
        shown.uniq!
        held = held_entries(shown)
        nodes = shown.map { |id| node(id, glyph, walked, tree_edges[id], hidden, held) }
        edges = shown.filter_map { |id| tree_edges[id] }.select { |edge| shown.include?(edge.parent) }
                                                        .map { |edge| drawing_edge(edge) }
        total = 1 + line.size + down[:tree].size
        { "kind" => "letter", "query" => node_id(glyph), "root" => node_id(walked.first),
          "walked" => walked.map { |id| node_id(id) }, "nodes" => nodes, "edges" => edges,
          "not_drawn" => { "nodes" => [total - shown.size, 0].max, "entries" => 0 }, "other_entries" => [] }
      end

      def node(id, glyph, walked, edge, hidden, held)
        info = edge&.info || {}
        as_child = edge && edge.child == id
        roman = (as_child ? info["child_roman"] : nil) || as_parent(id, "parent_roman")
        label = (as_child ? info["child_label"] : nil) || as_parent(id, "parent_label")
        name = parent_name_of(id)
        out = { "id" => node_id(id), "form" => id, "sign" => id, "codepoint" => codepoint(id),
                "language_name" => script_of(id) || label || "script not named",
                "label" => label, "roman" => roman, "letter_name" => name, "unicode_name" => unicode_name(id),
                "gloss" => name || roman, "walked" => walked.include?(id), "query" => id == glyph,
                "parent" => as_child ? node_id(edge.parent) : nil,
                "children_hidden" => hidden.fetch(id, 0), "reconstructed" => false,
                "held_entry" => held.include?(id) }
        out.compact
      end

      # The name an entry gives a letter where it names it as a parent.
      def parent_name_of(id) = as_parent(id, "parent_name")

      # A field the entries give a letter where they name it as a parent
      # (the steps already read).
      def as_parent(id, key)
        @cache.each_value do |list|
          list.each { |edge| return edge.info[key] if edge.parent == id && edge.info[key] }
        end
        nil
      end

      def drawing_edge(edge)
        sources = edge.sources.map { |source| "the entry #{source['entry']} (#{source['shelf']})" }.uniq.join(", ")
        shelf = edge.sources.first&.fetch("shelf", nil) || SHELF
        out = { "from" => node_id(edge.parent), "to" => node_id(edge.child), "relation" => edge.relation,
                "tree" => true,
                "stated_by" => { "slug" => shelf, "title" => "#{SOURCE_LABEL} — #{sources}",
                                 "license_class" => licence(shelf)["license_class"] } }
        out["uncertain"] = true if edge.uncertain
        out
      end

      def node_id(glyph) = codepoint(glyph).tr(" ", "-")

      def held_entries(glyphs)
        return Set.new unless @catalog.table_exists?(:dictionaries)

        id = @catalog[:dictionaries].where(slug: SHELF).get(:id) or return Set.new
        folded = glyphs.map { |glyph| Nabu::Normalize.search_form(glyph, language: "mul") }
                       .map { |form| form.empty? ? nil : form }.compact | glyphs
        @catalog[:dictionary_entries].where(dictionary_id: id, headword_folded: folded, headword: glyphs,
                                            withdrawn: false)
                                     .select_map(:headword).to_set
      end
    end
  end
end
