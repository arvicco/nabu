# frozen_string_literal: true

require "test_helper"

module UI
  # The pages of `nabu server` (lib/nabu/ui/public/): plain files, no build
  # step, nothing fetched from the network, right-to-left and vertical
  # scripts handled, every sign printed with its code beside the glyph.
  class AssetsTest < Minitest::Test
    DIR = File.expand_path("../../lib/nabu/ui/public", __dir__)

    def read(name)
      File.read(File.join(DIR, name), encoding: Encoding::UTF_8)
    end

    def files
      Dir.children(DIR).sort
    end

    def test_the_folder_holds_only_the_page_its_stylesheet_and_its_script
      assert_equal %w[app.css app.js index.html], files
    end

    def test_no_asset_refers_to_another_site
      files.each do |name|
        text = read(name)
        # Links a reader may follow by hand (a font's own page) are anchors,
        # never a src/href the browser loads by itself.
        loaded = text.scan(/(?:src|@import|url\()\s*=?\s*["']?(https?:)?/i).flatten.compact
        assert_empty loaded, "#{name} loads something from the network"
        refute_match(/<link[^>]+href=["']https?:/i, text, "#{name} links a stylesheet from elsewhere")
        refute_match(/fetch\(\s*["'`]https?:/i, text, "#{name} fetches from elsewhere")
      end
    end

    def test_the_page_is_titled_nabu_server_and_names_its_language
      html = read("index.html")
      assert_includes html, "<title>Nabu Server</title>"
      assert_match(/<html lang="en">/, html)
      assert_match(/<meta charset="utf-8">/, html)
    end

    def test_no_inline_script_or_style_the_security_policy_would_block
      html = read("index.html")
      refute_match(/<script>(?!<)/, html, "scripts come from app.js only")
      refute_match(/<style/, html)
      refute_match(/\sstyle=/, html)
      refute_match(/\son[a-z]+=/, html, "no inline event handlers")
    end

    def test_text_from_the_library_is_set_as_text_never_as_markup
      refute_match(/innerHTML|outerHTML|insertAdjacentHTML|document\.write/, read("app.js"))
    end

    def test_scripts_run_their_own_direction_and_can_turn_vertical
      js = read("app.js")
      assert_includes js, "dir = \"auto\"", "passages carry dir=auto for right-to-left scripts"
      assert_match(/\.lang = /, js, "passages carry their language")
      assert_includes read("app.css"), "writing-mode: vertical-rl"
      assert_includes js, "vertical", "the read screen has a vertical switch"
    end

    def test_the_sign_card_prints_the_code_point_beside_the_glyph
      js = read("app.js")
      assert_includes js, "codepoint"
      assert_includes js, "U+"
    end

    def test_no_font_is_bundled
      refute(files.any? { |name| name.match?(/\.(woff2?|ttf|otf)\z/i) })
      refute_match(/@font-face/, read("app.css"))
    end
  end
end
