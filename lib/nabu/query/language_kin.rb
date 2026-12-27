# frozen_string_literal: true

require "yaml"
require_relative "../lects"
require_relative "language_aliases"

module Nabu
  module Query
    # A lookup by language also answers from its kin's shelves: the
    # nearest ancestor (the lect registry's parent edge, one step up) and
    # the descendants (every registry node whose parent edge names the
    # language, one step down). `define … --lang xtg` reaches the shelf
    # filed on Gaulish (cel-gau), the language Transalpine Gaulish
    # descends from; `--lang cel-gau` reaches the Transalpine and the
    # Cisalpine shelves. Each such answer carries its #note, naming the
    # language whose shelf it is — the one label every surface prints
    # (the define filter, the gloss batch, the lemma profile, list).
    #
    # Read from the registry's two files (lects.yml's parent edges and
    # names, codemap.yml's codes), never through the Nabu::Lects resolver:
    # the reader's side only, like Query::LanguageAliases, whose spellings
    # of the language asked for are the language itself and never its kin.
    # A code the registry does not hold has no kin (nothing is guessed).
    class LanguageKin
      # One kin node: +node+ the registry id (an anchor, or "anchor:stage"
      # for a stage the edge names), +relation+ :parent or :daughter,
      # +codes+ every stored code meaning that node, +of+ the name of the
      # language asked for, +family+ true when the node is a family.
      Kin = Data.define(:node, :relation, :name, :codes, :of, :family) do
        # The label: whose shelf it is and how it stands to the language
        # asked for.
        def note
          tie = if relation == :daughter then "a language descended from #{of}"
                elsif family then "the family #{of} belongs to"
                else "the language #{of} descends from"
                end
          "from the #{name} dictionaries — #{tie}"
        end
      end

      # +anchors+ is lects.yml's `anchors:` hash, +codemap+ codemap.yml's
      # `map:` hash, +aliases+ the spelling table (Query::LanguageAliases).
      def initialize(anchors:, codemap:, aliases: LanguageAliases.new(codemap: codemap))
        @anchors = anchors.select { |_, row| row.is_a?(Hash) }
        @codemap = codemap.to_h { |code, target| [code.to_s.downcase, target.to_s] }
        @aliases = aliases
        @codes_of = Hash.new { |hash, key| hash[key] = [] }
        @codemap.each { |code, target| (node = core(target)) && (@codes_of[node] << code) }
        @daughters = Hash.new { |hash, key| hash[key] = [] }
        @anchors.each do |anchor, row|
          @daughters[row["parent"].to_s] << anchor if row["parent"]
          (row["stages"] || {}).each do |stage, srow|
            @daughters[srow["parent"].to_s] << "#{anchor}:#{stage}" if srow.is_a?(Hash) && srow["parent"]
          end
        end
      end

      # The kin of +code+: its parent first, then its daughters in
      # registry order. [] for nil or a code the registry does not hold.
      def kin(code)
        node = node_of(code) or return []
        own = @aliases.variants(code.to_s)
        asked = name(node)
        [[parent_of(node), :parent], *@daughters.fetch(node, []).map { |d| [d, :daughter] }]
          .filter_map do |id, relation|
            next unless id && known?(id)

            codes = codes(id) - own
            next if codes.empty?

            Kin.new(node: id, relation: relation, name: name(id), codes: codes, of: asked, family: family?(id))
          end
      end

      # -- the process table ----------------------------------------------------

      class << self
        # Injected (the suite pins the fixture registry), else loaded once
        # from the canonical registry, else empty (a clone that never
        # synced nabu-lects).
        attr_writer :table

        def table
          @table ||= load_default || new(anchors: {}, codemap: {})
        end

        def reset!
          @table = nil
        end

        # nil when +dir+ holds no registry.
        def load(dir)
          lects = File.join(dir, Nabu::Lects::LECTS_FILE)
          codemap = File.join(dir, Nabu::Lects::CODEMAP_FILE)
          return nil unless File.file?(lects) && File.file?(codemap)

          map = (YAML.safe_load_file(codemap) || {}).fetch("map", nil) || {}
          new(anchors: (YAML.safe_load_file(lects) || {}).fetch("anchors", nil) || {}, codemap: map)
        end

        # Config is required here, not at the top of the file (the
        # Query::LanguageAliases reasoning: it only locates the registry).
        def load_default(config: nil)
          config ||= begin
            require File.expand_path("../config", __dir__)
            Nabu::Config.load
          end
          load(File.join(config.canonical_dir, Nabu::Lects::SLUG))
        end

        def kin(code) = table.kin(code)
      end

      private

      # The registry node +code+ names: its code-map target, else the code
      # itself, cut to anchor or anchor:stage; nil when not held.
      def node_of(code)
        return nil if code.nil?

        node = core(@codemap.fetch(code.to_s.downcase, code.to_s.downcase))
        node && known?(node) ? node : nil
      end

      # "anchor" or "anchor:stage" of a lect id (variety, script and
      # orthography set aside); nil for a string outside the grammar.
      def core(id)
        match = Nabu::Lects.parse_id(id) or return nil
        match[:stage] ? "#{match[:anchor]}:#{match[:stage]}" : match[:anchor]
      end

      def known?(node)
        anchor, stage = node.split(":", 2)
        row = @anchors[anchor] or return false
        stage.nil? || (row["stages"] || {}).key?(stage)
      end

      def parent_of(node)
        anchor, stage = node.split(":", 2)
        row = @anchors.fetch(anchor)
        stage_parent = stage && row.dig("stages", stage, "parent")
        (stage_parent || row["parent"])&.to_s
      end

      def name(node)
        anchor, stage = node.split(":", 2)
        row = @anchors.fetch(anchor)
        (stage && row.dig("stages", stage, "name")) || row["name"] || node
      end

      def family?(node) = !node.include?(":") && @anchors.dig(node, "kind") == "family"

      # Every stored code meaning +node+: the code-map rows naming it, and
      # for an anchor the anchor itself with its spellings.
      def codes(node)
        out = @codes_of.fetch(node, []).dup
        out.concat([node], @aliases.variants(node)) unless node.include?(":")
        out.uniq
      end
    end
  end
end
