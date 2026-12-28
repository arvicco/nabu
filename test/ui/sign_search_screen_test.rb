# frozen_string_literal: true

require "test_helper"

module UI
  # The sign screen's searches (component, sense, the Han readings by
  # language): offered in the screen's own control with the tool's words,
  # drawn from the keys the sign tool serves under kind "sign-search" —
  # one counted list per script, each sign a link to its own card, paged.
  class SignSearchScreenTest < Minitest::Test
    DIR = File.expand_path("../../lib/nabu/ui/public", __dir__)

    def read(name) = File.read(File.join(DIR, name), encoding: Encoding::UTF_8)

    def test_the_control_offers_every_search
      offered = read("app.js")[/const SIGN_QUALIFIERS = \[(.*?)\];/m, 1]
      Nabu::Query::SignSearchLens::QUALIFIERS.each_key do |word|
        assert_includes offered, "\"#{word}\"", "the control offers #{word}"
      end
    end

    def test_the_list_is_drawn_from_the_tools_keys
      js = read("app.js")
      assert_includes js, 'data.kind === "sign-search"'
      list = js[/function signSearchList\(query, data, params\) \{.*?\n  \}\n/m]
      refute_nil list
      %w[data.scripts script.label script.count script.hits hit.sign hit.glyph hit.codepoint hit.field hit.text
         data.total data.offset data.note data.attribution].each do |key|
        assert_includes list, key, "the list reads #{key}"
      end
      assert_match(/route\("sign", \{ q: target, as: script\.as \}\)/, list, "each sign opens its own card")
      assert_match(/offset: to/, list, "a long list pages")
      assert_includes read("app.css"), "ul.sign-search-list"
    end
  end
end
