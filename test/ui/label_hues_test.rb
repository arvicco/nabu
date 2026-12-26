# frozen_string_literal: true

require "test_helper"

module UI
  # The family hues of the language label (app.css, the one table): about
  # thirty fills for the light theme and thirty for the dark, each legible
  # under the label's ink at WCAG AA (4.5:1) in its theme, and the neutral
  # outline of the other labels visible against the page (3:1, the
  # non-text minimum). app.js names the same count and gives the families
  # it fixes distinct hues inside the table.
  class LabelHuesTest < Minitest::Test
    DIR = File.expand_path("../../lib/nabu/ui/public", __dir__)
    CSS = File.read(File.join(DIR, "app.css"), encoding: Encoding::UTF_8)
    JS = File.read(File.join(DIR, "app.js"), encoding: Encoding::UTF_8)
    TOKEN = /--(fam-\d+|fam-ink|fam-none|lab-line|bg|card):\s*(#\h{6})/

    # The theme blocks in file order: the first :root carrying the hue
    # table is the light theme, the next (inside prefers-color-scheme:
    # dark) the dark one; the page colours come from the first two :root
    # blocks of the file.
    def themes
      blocks = CSS.scan(/:root\s*\{([^}]*)\}/m).map(&:first)
      page_light, page_dark = blocks.first(2).map { |block| block.scan(TOKEN).to_h }
      hue_light, hue_dark = blocks.select { |block| block.include?("--fam-0:") }.map { |block| block.scan(TOKEN).to_h }
      refute_nil hue_dark, "the hue table has a dark-theme block"
      { "light" => page_light.merge(hue_light), "dark" => page_dark.merge(hue_dark) }
    end

    def luminance(hex)
      channels = hex.delete("#").scan(/../).map { |pair| pair.to_i(16) / 255.0 }
      linear = channels.map { |c| c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4 }
      (0.2126 * linear[0]) + (0.7152 * linear[1]) + (0.0722 * linear[2])
    end

    def contrast(one, two)
      high, low = [luminance(one), luminance(two)].sort.reverse
      (high + 0.05) / (low + 0.05)
    end

    def test_every_fill_meets_aa_under_the_label_ink_in_both_themes
      themes.each do |theme, tokens|
        fills = tokens.select { |name, _| name.match?(/\Afam-(\d+|none)\z/) }
        assert_operator fills.size, :>=, 25, "#{theme}: about thirty hues"
        fills.each do |name, hex|
          ratio = contrast(hex, tokens.fetch("fam-ink"))
          assert_operator ratio, :>=, 4.5, "#{theme} --#{name} #{hex} under the ink: #{ratio.round(2)}:1"
        end
      end
    end

    def test_both_themes_carry_the_same_hues_each_distinct
      light, dark = themes.values_at("light", "dark")
      names = ->(tokens) { tokens.keys.grep(/\Afam-\d+\z/).sort }
      assert_equal names.call(light), names.call(dark)
      [light, dark].each do |tokens|
        assert_equal tokens.values_at(*names.call(tokens)).uniq.size, names.call(tokens).size
      end
    end

    def test_the_neutral_outline_shows_against_the_page_and_the_card
      themes.each do |theme, tokens|
        %w[bg card].each do |ground|
          ratio = contrast(tokens.fetch("lab-line"), tokens.fetch(ground))
          assert_operator ratio, :>=, 3.0, "#{theme}: the outline against --#{ground}: #{ratio.round(2)}:1"
        end
      end
    end

    def test_the_script_names_the_tables_size_and_fixes_families_inside_it
      count = Integer(JS[/const FAMILY_HUES = (\d+);/, 1], 10)
      assert_equal themes.fetch("light").keys.grep(/\Afam-\d+\z/).size, count
      fixed = JS[/const FAMILY_HUE = \{(.*?)\};/m, 1].scan(/:\s*(\d+)/).flatten.map(&:to_i)
      assert_equal fixed.uniq.size, fixed.size, "no two fixed families share a hue"
      assert(fixed.all? { |index| index < count })
    end
  end
end
