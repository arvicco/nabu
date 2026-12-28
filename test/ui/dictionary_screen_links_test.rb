# frozen_string_literal: true

require "test_helper"

module UI
  # The Dictionary screen's default view — no language given — is the
  # grouped overview (the define tool's `groups`); it returned before the
  # word's Descent and Lemma links were drawn, so only a language-scoped
  # look-up offered them. Both views now head the answer with them.
  class DictionaryScreenLinksTest < Minitest::Test
    APP_JS = File.join(Nabu::UI::App::PUBLIC_DIR, "app.js")

    def screen
      File.read(APP_JS, encoding: Encoding::UTF_8)[/  async function defineScreen\(params\) \{.*?\n  \}\n/m]
    end

    def test_the_grouped_view_offers_the_lemma_and_descent_links
      grouped = screen[/if \(Array\.isArray\(body\.data\.groups\).*?return;\n    \}/m]
      refute_nil grouped, "the grouped branch of the Dictionary screen"
      assert_match(/wordLinks\(\).*defineGroups/m, grouped, "the links head the grouped overview")
      assert_match(/route\("lemma", \{ w: w, lang: params\.get\("lang"\) \}\)/, screen)
      assert_match(/route\("descent", \{ w: w, lang: params\.get\("lang"\) \}\)/, screen)
    end

    def test_the_language_scoped_view_keeps_them
      flat = screen.split(/return;\n    \}/m).last
      assert_includes flat, "wordLinks()"
    end
  end
end
