# frozen_string_literal: true

require "yaml"
require_relative "../languages"
require_relative "../lects"

module Nabu
  module Query
    # One language, one code on the reader's side: the alias table every
    # --lang filter expands through, DERIVED from the lect registry's code
    # map (canonical/nabu-lects/codemap.yml, the file the Nabu::Lects seam
    # loads).
    #
    # A codemap row is an ALIAS when its target names the bare anchor
    # (deu → de, dan → da, is → isl) or the anchor with only a script
    # claim (san-Latn → san~latn, ron-Cyrl → ro~cyrl). Rows whose target
    # carries a stage, a variety or an orthography (gkm → grc:byz,
    # lzh → zho/lit, ydd → yi/east) are lect CLAIMS, not spellings, and
    # stay out: `--lect` is the reader's tool for those.
    #
    # Expansion (#variants), typed code always included:
    # - a code naming the bare language (da, dan, deu, ger, en, eng) widens
    #   to every code of that language — its spellings and its
    #   script-qualified forms (--lang san reaches san-Latn and san-Deva);
    # - a script-qualified code (san-Latn, tam-Latn) widens only to the
    #   codes making the same script claim (ta-Latn, tam-Latn) — the
    #   narrower filter stays narrow;
    # - a code the registry does not alias passes through alone.
    #
    # The BRIDGE: the ISO pairs Nabu::Languages listed by hand before this
    # table existed (639-2 B/T twins, 639-1 spellings) still answer where
    # the code map is silent on them (bo/tib → bod, chi → zho, …), joined
    # onto the registry's group — #bridged names each one, so the registry
    # rows they await stay visible, and the set shrinks to nothing as the
    # registry gains them. Where the code map speaks, it wins.
    #
    # Query-side only: STORED codes stay whatever the adapter minted (no
    # re-parse, no stamp change). This file lives under query/ on purpose —
    # lib/nabu/languages.rb and lects.rb are in the shared derivation core,
    # so an edit there would dirty every stamp.
    class LanguageAliases
      # The hand-listed pairs of Nabu::Languages, each as [code, code] —
      # ordered so the second element is the anchor when the registry
      # knows neither (the 639-2/T or 639-3 code).
      LEGACY_PAIRS = (Nabu::Languages::ISO_639_2_BT_PAIRS + Nabu::Languages::ISO_639_1.to_a).freeze

      # One bridged code: +code+ joined onto +anchor+ by a legacy pair the
      # code map does not carry.
      Bridge = Data.define(:code, :anchor)

      attr_reader :bridged

      # +codemap+ is codemap.yml's `map:` hash (code => lect id).
      def initialize(codemap:, legacy_pairs: LEGACY_PAIRS)
        @lect_of = {}
        @by_anchor = Hash.new { |hash, key| hash[key] = [] }
        @by_lect = Hash.new { |hash, key| hash[key] = [] }
        @bridged = []
        codemap.each { |code, target| admit(code.to_s, target.to_s) }
        legacy_pairs.each { |left, right| bridge(left, right) }
        @bridged.freeze
        [@by_anchor, @by_lect].each { |index| index.each_value(&:uniq!) }
      end

      # Every code meaning what +code+ means (class doc). [] for nil.
      def variants(code)
        return [] if code.nil?

        typed = code.to_s
        key = typed.downcase
        lect = @lect_of.fetch(key, key)
        match = Nabu::Lects.parse_id(lect)
        return [typed] | [key] if match.nil?

        members = if match[:script]
                    @by_lect[lect]
                  else
                    [match[:anchor]] + @by_anchor.fetch(match[:anchor], [])
                  end
        [typed] | [key] | members
      end

      # The registry's code for the language +code+ names: the anchor of a
      # bare or script-qualified alias, else the code itself. The language
      # census folds under it.
      def canonical(code)
        key = code.to_s
        lect = @lect_of[key.downcase] or return key
        Nabu::Lects.parse_id(lect)[:anchor]
      end

      # Whether +left+ and +right+ name one language for the reader.
      def same_language?(left, right)
        canonical(left) == canonical(right)
      end

      # -- the process table ----------------------------------------------------

      class << self
        # The table the read surfaces use: injected (the suite pins the
        # fixture registry), else loaded once from the canonical registry,
        # else the bridge alone (a clone that never synced nabu-lects).
        attr_writer :table

        def table
          @table ||= load_default || new(codemap: {})
        end

        def reset!
          @table = nil
        end

        # nil when +dir+ holds no code map.
        def load(dir)
          path = File.join(dir, Nabu::Lects::CODEMAP_FILE)
          return nil unless File.file?(path)

          new(codemap: (YAML.safe_load_file(path) || {}).fetch("map", nil) || {})
        end

        # Config is required HERE, not at the top of the file: the batch
        # miners reach this table through query/catalog_join.rb and
        # query/search.rb, so a top-level require would pull config.rb — and
        # through it the whole library — into the mined-links stamp closure
        # (LinkStamps.code_files follows require_relative lines), and any
        # edit there would re-mine every persisted scope. Config only locates
        # the canonical registry; the table itself is this file plus the
        # languages/lects seams.
        def load_default(config: nil)
          config ||= begin
            require File.expand_path("../config", __dir__)
            Nabu::Config.load
          end
          load(File.join(config.canonical_dir, Nabu::Lects::SLUG))
        end

        # The --lang expansion every filter uses.
        def variants(code) = table.variants(code)

        # The dictionary-side expansion — the same symmetric table.
        def codes(code) = table.variants(code)

        def canonical(code) = table.canonical(code)
      end

      private

      # One codemap row: kept when its target is the bare anchor or the
      # anchor with a script claim only.
      def admit(code, target)
        match = Nabu::Lects.parse_id(target) or return
        return if match[:stage] || match[:variety] || match[:ortho]

        @lect_of[code.downcase] = target
        @by_anchor[match[:anchor]] << code
        @by_lect[target] << code
        @by_lect[target] << match[:anchor] unless match[:script]
      end

      # The anchor the table already gives +code+: its alias target's, or
      # the code itself when the code map names it as an anchor; nil when
      # the table has never heard of it.
      def known_anchor(code)
        lect = @lect_of[code]
        return Nabu::Lects.parse_id(lect)[:anchor] if lect

        @by_anchor.key?(code) ? code : nil
      end

      def bridge(left, right)
        left_anchor = known_anchor(left)
        right_anchor = known_anchor(right)
        return if left_anchor && right_anchor # the code map speaks for both (it wins on a conflict)

        anchor = left_anchor || right_anchor || right
        [left, right].each do |code|
          next if code == anchor || known_anchor(code)

          @lect_of[code] = anchor
          @by_anchor[anchor] << code
          @by_lect[anchor] |= [anchor, code]
          @bridged << Bridge.new(code: code, anchor: anchor)
        end
      end
    end
  end
end
