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

    # The read screen draws the show tool's record keys as the tool emits
    # them (author, license, upstream {url, pins}, works[].others) and no
    # key name that no tool emits.
    def test_the_read_screen_reads_the_show_tools_real_record_keys
      js = read("app.js")
      %w[data.author data.license data.upstream .pins works_note others_total withheld_classes].each do |key|
        assert_includes js, key
      end
      %w[other_copies license_name upstream_version upstream_pin source_name].each do |guess|
        refute_includes js, guess, "no tool emits #{guess}"
      end
      refute_match(/pick\(data, "copies"/, js)
      refute_match(/pick\(data, "upstream_url"/, js)
    end

    # A holding of a held-out class is listed as text, never as a link into
    # the read screen (which would only answer that it is withheld).
    def test_a_held_out_holding_is_not_a_link
      js = read("app.js")
      assert_match(/withheld\.has\(other\.license_class\)/, js)
    end

    # The sign screen: a Han character's card is drawn from the keys the
    # sign tool's Han lane serves (the command line's card); a miss is a
    # plain note with the nearest names as links; the failure colour is kept
    # for a request that failed.
    def test_the_sign_screen_draws_the_han_card_and_shows_a_miss_plainly
      js = read("app.js")
      assert_includes js, "function hanCard("
      assert_includes js, 'data.kind === "han"'
      %w[readings_sinoxenic readings_ja held_shelves radical total_strokes corpus definition].each do |key|
        assert_includes js, key, "the Han card reads #{key}"
      end
      assert_includes js, "data.nearest"
      assert_includes js, "data.takes"
      screen = js[/async function signScreen\(params\) \{.*?\n  \}\n/m]
      assert_match(/body\.ok \? noteBlock\(body\.note/, screen, "a corpus state is a plain note, not a failure")
    end

    # The sign screen's qualifier: a visible control beside the box with
    # the tool's own words (every one but the older "sign"), kept in the
    # address; several answering lenses drawn as sections that open; a
    # Han reading as a paged list with its tones as links.
    def test_the_sign_screen_offers_the_qualifiers_and_draws_the_groups
      js = read("app.js")
      offered = js[/const SIGN_QUALIFIERS = \[(.*?)\];/m, 1]
      refute_nil offered
      (Nabu::Query::SignLookup::QUALIFIERS.keys - ["sign"]).each do |word|
        assert_includes offered, "\"#{word}\"", "the control offers #{word}"
      end
      screen = js[/async function signScreen\(params\) \{.*?\n  \}\n/m]
      assert_match(/route\("sign", \{ q: q\.value\.trim\(\), as:/, screen, "the qualifier rides the address")
      assert_match(/args\.as = params\.get\("as"\)/, screen)
      %w[data.groups group.label group.summary group.answer group.as data.tones data.total data.offset].each do |key|
        assert_includes js, key
      end
      assert_includes js, 'data.kind === "han-reading"'
      assert_includes read("app.css"), "details.sign-group"
    end

    # The sign screen draws the Unicode card every other encoded character
    # gets from the keys the sign tool serves under "unicode" (the command
    # line's lens), alone or as a group; a name list to choose from,
    # related signs as links, and the languages of the attestation by name
    # beside their codes.
    def test_the_sign_screen_draws_the_unicode_card_from_the_tools_keys
      js = read("app.js")
      assert_includes js, "function unicodeCard("
      assert_includes js, 'data.kind === "unicode"'
      %w[data.unicode identity script_extensions u.bidi u.related see_also attestation data.matches
         data.total chart_notes decomposition].each do |key|
        assert_includes js, key, "the Unicode card reads #{key}"
      end
      card = js[/function unicodeCard\(data\) \{.*?\n  \}\n/m]
      assert_match(/row\.name \? row\.name \+ " \(" \+ row\.code/, card, "a language is named beside its code")
      assert_match(/route\("sign", \{ q: row\.glyph/, card, "a related sign opens its own card")
    end

    # The concordance screen: a nav entry, its route, the keyword column
    # aligned with each context in its own direction, and the shown lines
    # saved as a file the page builds itself (no request writes anything).
    def test_the_concordance_screen_is_wired_and_saves_its_lines_in_the_page
      assert_includes read("index.html"), '<a href="#concord" data-screen="concord">Concordance</a>'
      js = read("app.js")
      assert_includes js, "case \"concord\": return concordScreen(params);"
      assert_includes js, "api(\"concord\""
      assert_includes js, "text/tab-separated-values"
      assert_includes js, "URL.createObjectURL"
      assert_match(/class: "kwic-meta", role: "cell" \}, labelStrip\(row, narrow\)/, js,
                   "each line carries the label strip, its labels narrowing the lines")
      css = read("app.css")
      assert_includes css, ".kwic"
      assert_match(/\.kwic \.left[^}]*text-align: right/, css)
    end

    # The descent screen: a nav entry, its route, the tree drawn in the
    # page's own SVG (no library), loans drawn apart from inheritance, a
    # link to open a node, the plain list beneath, and the Dictionary
    # screen's link to it.
    def test_the_descent_screen_is_wired_and_draws_its_own_svg
      assert_includes read("index.html"), '<a href="#descent" data-screen="descent">Descent</a>'
      js = read("app.js")
      assert_includes js, "case \"descent\": return descentScreen(params);"
      assert_includes js, "api(\"etym\""
      assert_includes js, "document.createElementNS(DSC_NS"
      assert_includes js, "\"marker-end\": dscIsLoan(edge)"
      assert_includes js, "dscRoute(params, { expand: parent.id })"
      assert_includes js, "The same line, as a list"
      define = js[/async function defineScreen\(params\) \{.*?\n  \}\n/m]
      assert_includes define, "route(\"descent\"", "a word looked up in the Dictionary links its descent"
      css = read("app.css")
      assert_match(/svg\.dsc \.e\.e-loan[^}]*stroke-dasharray/, css, "a borrowed edge is dashed")
      assert_match(/\.dsc-fig \{[^}]*overflow-x: auto/, css, "a narrow window scrolls the drawing sideways")
    end

    # A line whose word could not be located is never drawn: it is listed
    # apart and counted; the matches the page holds out are counted with
    # the reason; under a stage the language line names it.
    def test_the_concordance_screen_draws_only_located_lines_and_names_what_it_leaves_out
      js = read("app.js")
      assert_includes js, "concordLines(rows.filter((row) => row.located !== false), params)"
      assert_match(/function concordUnlocated\(rows\).{0,400}could not be shown in context/m, js)
      assert_includes js, "if (data.withheld_note) holder.appendChild(noteBlock("
      assert_includes js, "stage ? [{ language: stage.name, passages: counts.over }]"
      assert_equal 2, js.scan('stageField(field("lang", "Language", "grc, lat, or lat:med")').size,
                   "both Language boxes take a stage"
    end

    # The lemma screen: a nav entry, its route, the chart by century drawn
    # in the page's own SVG with a table that carries the same numbers for
    # a screen reader, the earliest passages linked into Read, the
    # dictionaries into the Dictionary screen, and a typed form resolved
    # to its lemma. The Dictionary screen links a word to it.
    def test_the_lemma_screen_is_wired_and_draws_its_chart_with_a_table_beside_it
      assert_includes read("index.html"), '<a href="#lemma" data-screen="lemma">Lemma</a>'
      js = read("app.js")
      assert_includes js, "case \"lemma\": return lemmaScreen(params);"
      assert_includes js, "api(\"lemma\""
      screen = js[%r{\n  // -- Lemma -+\n.*?\n  // -- }m] or flunk("app.js has a Lemma block")
      assert_includes screen, "svgEl(\"svg\""
      assert_includes screen, "\"aria-hidden\": \"true\"", "the drawing is hidden from a screen reader"
      assert_includes screen, "el(\"caption\"", "the table equivalent of the chart is captioned"
      assert_includes screen, "per_million"
      assert_includes screen, "earliest: LEMMA_EARLIEST", "the earliest passages are asked of the tool"
      assert_includes screen, "readLink(", "each earliest passage opens in Read"
      assert_includes screen, "route(\"define\"", "each dictionary opens in the Dictionary screen"
      assert_includes screen, "data.form_of", "a typed form is resolved to its lemma"
      define = js[/async function defineScreen\(params\) \{.*?\n  \}\n/m]
      assert_includes define, "route(\"lemma\"", "a word looked up in the Dictionary links its lemma page"
      css = read("app.css")
      assert_match(/svg\.lem-chart \.bar[^}]*fill:/, css)
      assert_match(/\.lem-fig \{[^}]*overflow-x: auto/, css, "a narrow window scrolls the chart sideways")
    end

    def test_no_font_is_bundled
      refute(files.any? { |name| name.match?(/\.(woff2?|ttf|otf)\z/i) })
      refute_match(/@font-face/, read("app.css"))
    end
  end
end
