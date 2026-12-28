# frozen_string_literal: true

require_relative "../normalize"
require_relative "reflex_views"
require_relative "record_labels"
require_relative "mimation"

module Nabu
  module Query
    # A word's line of descent as a drawable tree, built from the etymology
    # walk's results (Query::Etym) — the record the Descent screen of
    # `nabu server` draws and the assistants read beside the entries. One
    # code path: the page computes positions, never facts.
    #
    # == What a node and an edge are
    #
    # A node is one word in one language: an entry the walk entered (its
    # headword, gloss, dictionary), or a word an entry lists (a descendant,
    # a cognate, a stated etymon). Nodes are keyed by language and folded
    # form, so one word named by two dictionaries is one node.
    #
    # An edge is drawn only where a source states it, with the relation the
    # source states:
    #
    # - a descendants list (a Wiktionary entry, a reconstruction shelf):
    #   entry → listed word, "borrowed" where the row carries the loan mark,
    #   "inherited" where it is listed without one, "descendant" where the
    #   row predates the flag (the kind is not known);
    # - a loan shelf naming DONORS (DONOR_EDGE_SOURCES — WOLD, JMdict): the
    #   listed word is the donor, so the edge runs listed word → entry,
    #   "borrowed"; a row there without the mark states nothing and is not
    #   drawn;
    # - a cognate class or a comparanda list (a Swadesh class, Lewis &
    #   Short's cognate chain, a row typed "cognate"): "cognate", which
    #   states kinship and no direction;
    # - an entry's own stated etymology (EtymonAscent): etymon → the word
    #   it is the etymon of, with the template's relation (inherited,
    #   derived, borrowed, learned-borrowing).
    #
    # An ancestor the walk reached over a donor shelf is no ancestor: the
    # shelf lists the walked word as ITS donor, so it is drawn as a loan
    # out of the walked word and the walk does not climb past it (the
    # wander into a Japanese loan from Latin pater).
    #
    # == The tree
    #
    # Each node takes one parent: a descent edge before a cognate edge, the
    # deepest candidate first, so a word listed both under Proto-Germanic
    # and under Proto-West Germanic hangs under the nearer one. The walked
    # line runs from the queried word up its parents to the root. Each node
    # on the line shows its other children (the sisters) up to SISTERS, the
    # most attested first, and the rest as a count; the word asked shows
    # its own descendants up to DESCENDANTS (counted first, then by
    # language name); +expand+ (a node id)
    # opens one node's list to EXPANDED. Every other node is counted, never
    # drawn. A walk that cannot reach the line (an entry joining none of its
    # nodes) is listed under other_entries, to draw from instead (+entry+).
    #
    # A counted node names the spelling its passages were counted under
    # (+search_lemma+: the word, or its romanization), the lemma a search
    # for them has to ask.
    #
    # Dates are the lect registry's bands for the LANGUAGE (Lects): the
    # stage's own band, else the language's, else the span of its stages;
    # a reconstructed stage carries none. They date the language, never the
    # word.
    class EtymDescent
      # const: the shelves whose reflex rows name the entry's DONOR (the
      # WOLD donor-edge shape, JMdict's loan sources) — a rule of their
      # parsers, not a census.
      DONOR_EDGE_SOURCES = %w[wold edrdg].freeze
      # const: sisters drawn under one node before the count (the drawing's
      # cap; a row of five fits a laptop's width).
      SISTERS = 5
      # const: the sisters an opened node draws — still never hundreds.
      EXPANDED = 60
      # const: the queried word's own entries read for its descendants.
      OWN_ENTRIES = 2
      # const: the asked word's OWN descendants drawn before the count — a
      # reader asking for Latin pater sees French père and Spanish padre
      # without opening anything; the sisters of its ancestors stay at
      # SISTERS.
      DESCENDANTS = 24
      # const: the climb's guard against a cycle in stated edges.
      MAX_DEPTH = 40

      # const: the closed relation vocabulary the dictionaries state.
      DESCENT_RELATIONS = %w[inherited borrowed derived learned-borrowing descendant].freeze
      # const: the closed relation vocabulary the dictionaries state.
      LOAN_RELATIONS = %w[borrowed learned-borrowing].freeze

      Node = Struct.new(:id, :form, :roman, :language, :lang_code, :gloss, :reconstructed, :entry,
                        :dictionary, :attested_count, :silver_count, :counted_form, :order, keyword_init: true)
      Edge = Struct.new(:from, :to, :relation, :uncertain, :dictionary, keyword_init: true)

      # +lects+: a loaded Nabu::Lects or nil. +excluded+: licence classes
      # held out (the tool layer's), applied to every entry the tree uses.
      def initialize(catalog:, fulltext: nil, lects: nil, excluded: [])
        @catalog = catalog
        @views = ReflexViews.new(catalog: catalog, fulltext: fulltext)
        @lects = lects
        @labels = RecordLabels.new(catalog: catalog, lects: lects)
        @excluded = excluded
      end

      # The tree as indented text lines (the command line's
      # `etym --descent`): each drawn node under its parent, the walked
      # line marked, the relation its source states, what was not drawn
      # counted, then the other entries it can be drawn from. +record+ is
      # #build's payload (symbol keys).
      def self.text_lines(record)
        nodes = record.fetch(:nodes)
        by_parent = nodes.group_by { |node| node[:parent] }
        relations = record.fetch(:edges).select { |edge| edge[:tree] }.to_h { |edge| [edge[:to], edge[:relation]] }
        lines = ["  line of descent:"]
        walk = lambda do |node, depth|
          lines << text_line(node, depth, relations[node[:id]])
          by_parent.fetch(node[:id], []).each { |child| walk.call(child, depth + 1) }
        end
        roots = nodes.select { |node| node[:parent].nil? || nodes.none? { |other| other[:id] == node[:parent] } }
        roots.each { |root| walk.call(root, 0) }
        not_drawn = record.fetch(:not_drawn)
        lines << "    (#{not_drawn[:nodes]} more words not drawn)" if not_drawn[:nodes].positive?
        record.fetch(:other_entries).each do |other|
          lines << "    also drawable from: #{other[:headword]} [#{other[:language]}] #{other[:urn]}"
        end
        lines
      end

      def self.text_line(node, depth, relation)
        form = node[:reconstructed] && !node[:form].to_s.start_with?("*") ? "*#{node[:form]}" : node[:form]
        roman = " (#{node[:roman]})" if node[:roman] && node[:roman] != node[:form]
        mark = if node[:query] then "  ← the word asked"
               elsif node[:walked] then "  ← its line"
               end
        hidden = node[:children_hidden].to_i
        more = " (+#{hidden} more)" if hidden.positive?
        "    #{'  ' * depth}#{form}#{roman} [#{node[:language]}]#{" #{relation}" if relation} " \
          "id #{node[:id]}#{more}#{mark}"
      end
      private_class_method :text_line

      # The tree for +results+ (Etym::Result values, already licence-
      # filtered at the top, the asked word as each one's matched reflex);
      # nil when there is nothing to draw.
      def build(results, expand: nil, entry: nil)
        return nil if results.empty?

        @nodes = {}
        @aliases = {}
        @edges = []
        @parents = @depths = @tree_edges = @children = nil
        @entered = Set.new
        primary = (entry && results.find { |result| result.urn == entry }) || rank(results).first
        # A reconstruction typed directly is the word asked: the walk's own
        # order (the form as typed first) stands.
        primary = results.first if entry.nil? && results.first.matched_reflex.nil?
        query = query_node(primary)
        add_entry(primary)
        others = []
        (results - [primary]).each do |result|
          joins?(result, query) ? add_entry(result) : others << result
        end
        own_descendants(query)
        payload(query, others, expand: expand)
      end

      private

      # -- ranking (which entry the line is drawn from) --------------------------

      # A descent shelf before a cognate class before a donor shelf, an
      # entry reached without a loan before one reached over a loan, the
      # longer stated climb first, stored order last.
      def rank(results)
        results.each_with_index.sort_by do |result, index|
          [kind_rank(result), result.matched_reflex&.borrowed ? 1 : 0, -climb(result), index]
        end.map(&:first)
      end

      def kind_rank(result) = { descent: 0, class: 1, donor: 2 }.fetch(shelf_kind(result))

      def climb(result, depth = 0)
        return 0 if depth > MAX_DEPTH

        steps = result.ancestors.select { |ancestor| shelf_kind(ancestor) == :descent }
                                .map { |ancestor| 1 + climb(ancestor, depth + 1) }
        [steps.max || 0, result.etymons.size].max
      end

      def shelf_kind(result)
        return :donor if DONOR_EDGE_SOURCES.include?(result.source_slug)
        return :descent if result.headword.to_s.start_with?("*") || result.source_slug.to_s.start_with?("wiktionary")

        :class
      end

      # -- assembling the graph ------------------------------------------------------

      def query_node(primary)
        matched = primary.matched_reflex
        return entry_node(primary) unless matched

        reflex_node(matched.language, matched.word, matched.roman, lang_code: matched.language)
      end

      def joins?(result, query)
        return true if known_id(result.language, result.headword, nil)

        matched = result.matched_reflex
        return false unless matched

        (known_id(matched.language, matched.word, matched.roman) || key(matched.language, matched.word)) == query.id
      end

      def add_entry(result, depth = 0)
        return if depth > MAX_DEPTH || @excluded.include?(result.license_class)

        @entered << result.urn
        node = entry_node(result)
        if result.matched_reflex
          matched = result.matched_reflex
          listed_edge(result, node, reflex_node(matched.language, matched.word, matched.roman),
                      borrowed: matched.borrowed, relation: nil, uncertain: matched.uncertain)
        end
        result.cognates.each do |view|
          other = reflex_node(view.language, view.word, view.roman, lang_code: view.lang_code, view: view)
          listed_edge(result, node, other, borrowed: view.borrowed, relation: view.relation, uncertain: view.uncertain)
        end
        stated_etymons(result, node)
        result.ancestors.each { |ancestor| add_ancestor(ancestor, node, depth) }
      end

      def add_ancestor(ancestor, node, depth)
        return if @excluded.include?(ancestor.license_class)

        upper = entry_node(ancestor)
        case shelf_kind(ancestor)
        when :donor
          # The shelf names the walked word as its donor: a loan out.
          add_edge(node, upper, "borrowed", ancestor, uncertain: nil)
        when :class
          add_edge(upper, node, "cognate", ancestor, uncertain: nil)
        else
          relation = { true => "borrowed", false => "inherited" }.fetch(ancestor.edge_borrowed, "descendant")
          add_edge(upper, node, relation, ancestor, uncertain: nil)
          add_entry(ancestor, depth + 1)
        end
      end

      # A row an entry lists, as the entry's shelf states it (class note).
      def listed_edge(result, node, other, borrowed:, relation:, uncertain:)
        return if other.id == node.id

        case shelf_kind(result)
        when :donor
          add_edge(other, node, "borrowed", result, uncertain: uncertain) if borrowed
        when :class
          add_edge(node, other, "cognate", result, uncertain: uncertain)
        else
          return add_edge(node, other, "cognate", result, uncertain: uncertain) if relation == "cognate"

          kind = { true => "borrowed", false => "inherited" }.fetch(borrowed, "descendant")
          add_edge(node, other, kind, result, uncertain: uncertain)
        end
      end

      # The entry's own stated chain: each etymon → the word it is the
      # etymon of (EtymonAscent's receiver; the entry itself when unnamed).
      def stated_etymons(result, node)
        result.etymons.each do |step|
          donor = reflex_node(step.language, step.word, step.roman, lang_code: step.lang_code)
          donor.entry ||= step.urn
          receiver = step.receiver_word ? reflex_node(step.receiver_language, step.receiver_word, nil) : node
          receiver = node if receiver.id == key(result.language, result.headword)
          next if donor.id == receiver.id

          add_edge(donor, receiver, step.relation, result, uncertain: nil, dictionary: stating_dictionary(step, result))
        end
      end

      # The dictionary of the entry whose row states +step+ (the climb's
      # upper rows are stated by the etymon's own entry, not the start's).
      def stating_dictionary(step, result)
        return dictionary_of(result) if step.stated_by.nil? || step.stated_by == result.urn

        @stating ||= {}
        @stating[step.stated_by] ||= begin
          row = @catalog[:dictionary_entries]
                .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
                .join(:sources, id: Sequel[:dictionaries][:source_id])
                .where(Sequel[:dictionary_entries][:urn] => step.stated_by)
                .select(Sequel[:dictionaries][:slug], Sequel[:dictionaries][:title], Sequel[:sources][:license_class])
                .first
          row ? { slug: row[:slug], title: row[:title], license_class: row[:license_class] } : dictionary_of(result)
        end
      end

      def add_edge(from, to, relation, result, uncertain:, dictionary: nil)
        return if from.id == to.id
        return if @edges.any? { |edge| edge.from == from.id && edge.to == to.id }

        @edges << Edge.new(from: from.id, to: to.id, relation: relation, uncertain: uncertain == true,
                           dictionary: dictionary || dictionary_of(result))
      end

      def dictionary_of(result)
        { slug: result.dictionary_slug, title: result.dictionary_title, license_class: result.license_class }
      end

      def entry_key(result) = key(result.language, result.headword)

      def entry_node(result)
        node = fetch_node(result.language, result.headword, nil, lang_code: result.language)
        node.form = result.headword
        node.gloss ||= result.gloss
        node.entry ||= result.urn
        node.dictionary ||= dictionary_of(result)
        node.reconstructed = true if result.headword.to_s.start_with?("*")
        node
      end

      def reflex_node(language, word, roman, lang_code: nil, view: nil)
        node = fetch_node(language, word, roman, lang_code: lang_code || language)
        if view
          node.attested_count ||= view.attested_count
          node.silver_count ||= view.silver_count
          node.counted_form ||= view.counted_form
        end
        node
      end

      def fetch_node(language, word, roman, lang_code:)
        code = language || lang_code
        id = known_id(code, word, roman) || key(code, word)
        @nodes[id] ||= Node.new(id: id, form: word, roman: roman, language: language, lang_code: lang_code,
                                reconstructed: word.to_s.start_with?("*") || reconstructed_code?(language),
                                order: @nodes.size)
        @nodes[id].roman ||= roman
        citation_keys(code, word, roman).each { |alias_key| @aliases[alias_key] ||= id }
        @nodes[id]
      end

      # The id of the node already holding this word, or nil: its own key,
      # else (Akkadian) a node holding the same citation form with or
      # without mimation, in transliteration or as the romanization of a
      # cuneiform spelling (kalbu, 𒌨 kalbum).
      def known_id(language, word, roman)
        id = key(language, word)
        return id if @nodes.key?(id)

        citation_keys(language, word, roman).lazy.filter_map { |alias_key| @aliases[alias_key] }.first
      end

      # "language|citation form" for an Akkadian word and its romanization
      # (Query::Mimation); none for any other language.
      def citation_keys(language, word, roman)
        return [] unless Mimation.akkadian?(language)

        [word, roman].compact.map do |form|
          code, folded = key(language, form).split("|", 2)
          "#{code}|#{Mimation.citation(folded, language: code)}"
        end.uniq
      end

      # "language|folded form" — the asterisk and a trailing hyphen are
      # spelling, not identity (*pater‑ and pater- are one root).
      def key(language, word)
        bare = word.to_s.delete_prefix("*").sub(/[-‑‐]\z/, "")
        folded = language && Nabu::Normalize.search_form(bare, language: language)
        "#{language}|#{folded.to_s.empty? ? bare : folded}"
      end

      def reconstructed_code?(language)
        return false if language.nil?
        return language.to_s.end_with?("-pro") unless @lects

        @lects.reconstructed?(@lects.resolve(language))
      end

      # The queried word's own held entries on a descent shelf list ITS
      # descendants (Latin vinum's loans into Germanic, read from the
      # Latin entry) — the line continues below the word asked.
      def own_descendants(query)
        return if query.language.nil?

        own_entries(query).each do |row|
          next if @entered.include?(row[:urn])

          query.entry ||= row[:urn]
          query.gloss ||= row[:gloss]
          query.dictionary ||= { slug: row[:slug], title: row[:title], license_class: row[:license_class] }
          stand_in = Struct.new(:source_slug, :headword, :dictionary_slug, :dictionary_title, :license_class)
                           .new(row[:source], query.form, row[:slug], row[:title], row[:license_class])
          @views.for_entry(row[:id]).each do |view|
            other = reflex_node(view.language, view.word, view.roman, lang_code: view.lang_code, view: view)
            listed_edge(stand_in, query, other, borrowed: view.borrowed, relation: view.relation,
                                                uncertain: view.uncertain)
          end
        end
      end

      def own_entries(query)
        forms = Nabu::Normalize.query_forms(query.form.to_s.delete_prefix("*"))
        @catalog[:dictionary_entries]
          .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
          .join(:sources, id: Sequel[:dictionaries][:source_id])
          .where(Sequel[:dictionaries][:language] => query.language,
                 Sequel[:dictionary_entries][:headword_folded] => forms,
                 Sequel[:dictionary_entries][:withdrawn] => false)
          .exclude(Sequel[:sources][:slug] => DONOR_EDGE_SOURCES)
          .exclude(Sequel[:sources][:license_class] => @excluded)
          .where(Sequel.like(Sequel[:sources][:slug], "wiktionary%"))
          .order(Sequel[:dictionaries][:slug], Sequel[:dictionary_entries][:entry_id])
          .select(Sequel[:dictionary_entries][:id], Sequel[:dictionary_entries][:urn],
                  Sequel[:dictionary_entries][:gloss], Sequel[:dictionaries][:slug], Sequel[:dictionaries][:title],
                  Sequel[:sources][:slug].as(:source), Sequel[:sources][:license_class])
          .limit(OWN_ENTRIES).all
      end

      # -- the tree ------------------------------------------------------------------

      def parents
        @parents ||= @edges.each_with_object(Hash.new { |hash, id| hash[id] = [] }) do |edge, out|
          out[edge.to] << edge
        end
      end

      def depth(id, seen = Set.new)
        @depths ||= {}
        return @depths[id] if @depths.key?(id)
        return 0 unless seen.add?(id)

        candidates = descent_parents(id)
        candidates = parents[id] if candidates.empty?
        value = candidates.empty? ? 0 : 1 + candidates.map { |edge| depth(edge.from, seen) }.max
        @depths[id] = value
      end

      def descent_parents(id) = parents[id].select { |edge| DESCENT_RELATIONS.include?(edge.relation) }

      # The one edge that hangs +id+ in the tree (class note).
      def tree_edge(id)
        @tree_edges ||= {}
        return @tree_edges[id] if @tree_edges.key?(id)

        candidates = descent_parents(id)
        candidates = parents[id] if candidates.empty?
        @tree_edges[id] = candidates.max_by { |edge| [depth(edge.from), -@edges.index(edge)] }
      end

      def walked_line(query)
        line = [query.id]
        MAX_DEPTH.times do
          edge = tree_edge(line.last) or break
          break if line.include?(edge.from)

          line << edge.from
        end
        line.reverse
      end

      def children
        @children ||= @nodes.keys.each_with_object(Hash.new { |hash, id| hash[id] = [] }) do |id, out|
          edge = tree_edge(id)
          out[edge.from] << id if edge
        end
      end

      # The asked word's descendants: the best-attested languages in the
      # library first (passage counts), then by language name and form.
      def descendant_order(id)
        node = @nodes.fetch(id)
        [-(node.attested_count || 0), -(node.silver_count || 0),
         (display_name(node.language) || node.language || node.lang_code).to_s.downcase, node.form.to_s]
      end

      # The language's name as a node shows it (a stage code by its stage).
      def display_name(language)
        @display_names ||= {}
        return @display_names[language] if @display_names.key?(language)

        @display_names[language] = lect_fields(language)[:language_name]
      end

      def sister_order(id)
        node = @nodes.fetch(id)
        [-(node.attested_count || 0), -(node.silver_count || 0), node.entry ? 0 : 1, node.order]
      end

      # The first +cap+ sisters by sister_order — and, when every loan
      # would be cut, the best-attested loan takes the last place, so a
      # borrowing the source states is not hidden behind the count.
      def drawn_sisters(sisters, cap)
        drawn = sisters.first(cap)
        loans = sisters.select { |id| LOAN_RELATIONS.include?(tree_edge(id)&.relation) }
        return drawn if loans.empty? || drawn.intersect?(loans) || cap < 2

        drawn[0...-1] + [loans.first]
      end

      def payload(query, others, expand:)
        line = walked_line(query)
        on_line = line.to_set
        shown = line.dup
        hidden = {}
        line.each do |id|
          own = children[id]
          own_line = id == query.id
          cap = if id == expand then EXPANDED
                elsif own_line then DESCENDANTS
                else SISTERS
                end
          order = own_line ? method(:descendant_order) : method(:sister_order)
          sisters = (own - line).sort_by { |child| order.call(child) }
          shown.concat(drawn_sisters(sisters, cap))
          hidden[id] = [sisters.size - cap, 0].max
        end
        shown.uniq!
        held = held_entries(shown.map { |id| @nodes.fetch(id) }.reject(&:entry))
        nodes = shown.map do |id|
          node_payload(@nodes.fetch(id), walked: on_line.include?(id), query: id == query.id,
                                         children: children[id].size, hidden: hidden[id] || children[id].size,
                                         held: held[id])
        end
        shown_set = shown.to_set
        edges = @edges.select { |edge| shown_set.include?(edge.from) && shown_set.include?(edge.to) }
                      .map { |edge| edge_payload(edge) }
        record = { query: query.id, root: line.first, walked: line, nodes: nodes, edges: edges,
                   not_drawn: { nodes: @nodes.size - shown.size, entries: others.size },
                   other_entries: others.map { |result| other_payload(result) } }
        record[:expanded] = expand if expand && on_line.include?(expand)
        record
      end

      def node_payload(node, walked:, query:, children:, hidden:, held:)
        out = { id: node.id, form: node.form, roman: node.roman, language: node.language,
                lang_code: node.lang_code, gloss: node.gloss, reconstructed: node.reconstructed == true,
                walked: walked, query: query, parent: tree_edge(node.id)&.from,
                entry: node.entry, held_entry: node.entry || held,
                attested_count: node.attested_count, silver_count: node.silver_count,
                search_lemma: node.counted_form,
                children_total: children, children_hidden: hidden }
        out[:dictionary] = node.dictionary || tree_edge(node.id)&.dictionary ||
                           @edges.find { |edge| edge.from == node.id }&.dictionary
        out.merge!(lect_fields(node.language))
        out.compact
      end

      def edge_payload(edge)
        out = { from: edge.from, to: edge.to, relation: edge.relation, tree: tree_edge(edge.to) == edge,
                stated_by: edge.dictionary }
        out[:uncertain] = true if edge.uncertain
        out
      end

      def other_payload(result)
        out = { urn: result.urn, headword: result.headword, language: result.language,
                dictionary: result.dictionary_slug, dictionary_title: result.dictionary_title,
                license_class: result.license_class }
        out[:matched_word] = result.matched_reflex.word if result.matched_reflex
        out.merge(@labels.names(result.language))
      end

      # Names, lect and the registry's date band for +language+.
      def lect_fields(language)
        return {} if language.nil?

        fields = @labels.names(language)
        return fields unless @lects

        resolved = @lects.resolve(language)
        record = @lects.lect(resolved) or return fields
        fields[:lect] = resolved
        fields[:lect_name] = @labels.lect_name(record)
        if record.stage
          fields[:stage] = record.name
          # A code naming a stage (gem-pro, fa-cls) is that stage's name.
          fields[:language_name] = fields[:lect_name]
        end
        band = band_of(record)
        fields[:band] = band if band
        fields
      end

      def band_of(record)
        return nil if record.mode == :reconstructed

        if record.band
          return { from: record.band[0], to: record.band[1], basis: record.stage ? "stage" : "language",
                   note: record.band_note }.compact
        end
        bands = @lects.stages_of(record.anchor).map(&:band).compact
        return nil if bands.empty?

        ends = bands.map { |band| band[1] }
        { from: bands.map(&:first).compact.min, to: ends.include?(nil) ? nil : ends.max,
          basis: "stages of the language" }.compact
      end

      # {node id => urn} for nodes some shelf in their own language holds
      # as exactly one live entry (the Dictionary link).
      def held_entries(nodes)
        wanted = nodes.select(&:language)
        return {} if wanted.empty?

        forms = wanted.to_h { |node| [node.id, Nabu::Normalize.search_form(node.form.to_s.delete_prefix("*"), language: node.language)] }
        rows = @catalog[:dictionary_entries]
               .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
               .join(:sources, id: Sequel[:dictionaries][:source_id])
               .where(Sequel[:dictionaries][:language] => wanted.map(&:language).uniq,
                      Sequel[:dictionary_entries][:headword_folded] => forms.values.compact.uniq,
                      Sequel[:dictionary_entries][:withdrawn] => false)
               .exclude(Sequel[:sources][:license_class] => @excluded)
               .select(Sequel[:dictionaries][:language], Sequel[:dictionary_entries][:headword_folded],
                       Sequel[:dictionary_entries][:urn]).all
        by_key = rows.group_by { |row| [row[:language], row[:headword_folded]] }
        wanted.each_with_object({}) do |node, out|
          hits = by_key[[node.language, forms[node.id]]]
          out[node.id] = hits.first[:urn] if hits&.size == 1
        end
      end
    end
  end
end
