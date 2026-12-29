# frozen_string_literal: true

require "test_helper"
require "yaml"

module Site
  # The site as a newcomer meets it (the December 2026 review, read as three
  # visitors: a philologist, a developer deciding to install, a user of an AI
  # assistant). Four structural changes are pinned here: the assistant page
  # sits in the navigation; the home page opens on three doors and a table of
  # fields instead of a sentence of corpora; one page shows rendered results
  # for a reader without a terminal; one page says how to cite and reuse.
  class NewcomerPagesTest < Minitest::Test
    ROOT = Nabu::Config::PROJECT_ROOT
    SITE = File.join(ROOT, "site")

    def config = YAML.safe_load_file(File.join(SITE, "_config.yml"))
    def read(name) = File.read(File.join(SITE, name))

    def front_matter(name)
      YAML.safe_load(read(name)[/\A---\n(.*?)\n---\n/m, 1])
    end

    def body(name) = read(name).sub(/\A---\n.*?\n---\n/m, "")

    # -- the assistant page in the navigation ---------------------------------

    def test_the_navigation_carries_the_assistant_page
      nav = config.fetch("nav")
      entry = nav.find { |item| item.fetch("url") == "/mcp/" }
      refute_nil entry, "the assistant page (/mcp/) is in the navigation"
      assert_equal "Assistant", entry.fetch("title")
      urls = nav.map { |item| item.fetch("url") }
      assert_equal urls.index("/tools/") + 1, urls.index("/mcp/"), "Assistant follows Tools"
    end

    def test_the_assistant_page_leads_with_questions_then_demo_then_full_library_then_skill
      assert_equal "Assistant", front_matter("mcp.md").fetch("title")
      headings = body("mcp.md").scan(/^## (.+)$/).flatten
      order = ["What it answers", "Run the demo", "Connect your own library", "The skill"]
      order.each { |heading| assert_includes headings, heading }
      assert_equal(order, headings.select { |heading| order.include?(heading) })
      assert_equal order.first, headings.first, "the questions come first"
      questions = body("mcp.md")[/^## What it answers$(.*?)^## /m, 1].scan(/^\*\*“.+?”\*\*/)
      assert_equal 5, questions.size, "five question-and-answer pairs"
      assert_includes body("mcp.md"), "github.com/arvicco/nabu-skill"
    end

    # -- the home page: three doors and a table by field ----------------------

    def test_the_home_page_opens_on_three_doors
      home = body("index.md")
      doors = home[%r{<div class="doors">(.*?)</div>\s*$}m, 1]
      refute_nil doors, "the home page carries the three doors block"
      ["'/axis/'", "'/mcp/'", "'/examples/'", "'/quickstart/'"].each do |target|
        assert_includes doors, target
      end
      assert_operator home.index('<div class="doors">'), :<, home.index("## "),
                      "the doors stand before the first section"
    end

    # -- the project family strip ----------------------------------------------

    FAMILY = %w[nabu nabu-lects nabu-places nabu-data nabu-edubba nabu-skill].freeze

    def test_the_family_strip_names_every_repository_on_home_and_about
      family = YAML.safe_load_file(File.join(SITE, "_data", "family.yml"))
      repos = family.map { |member| member.fetch("url")[%r{(?:github\.com/arvicco/|arvicco\.github\.io/)([\w-]+)}, 1] }
      assert_equal FAMILY, repos, "the strip names all six repositories, the skill included"
      family.each { |member| refute_empty member.fetch("job").strip, "#{member['name']} says what it does" }
      %w[index.md about.md].each do |page|
        assert_includes body(page), "{% include family_strip.html %}", "#{page} carries the family strip"
      end
      family.each do |member|
        assert_includes body("about.md"), member.fetch("url"), "About tells #{member['name']} at length"
      end
    end

    def test_the_sentence_of_corpora_became_a_table_by_field
      home = body("index.md")
      refute_includes home, "the universal\nCDLI catalog of cuneiform"
      refute_includes home, "the colonial\nrecord of the indigenous Americas — into a single library"
      rows = home.lines.drop_while { |line| !line.start_with?("| Field |") }.drop(2)
                 .take_while { |line| line.start_with?("|") }
      assert_includes 6..8, rows.size, "six to eight rows by field"
      rows.each { |row| assert_includes row, "'/axis/", "every field row links its desks" }
    end

    # -- rendered results, opening the Examples page ---------------------------
    #
    # The owner's ruling (December 2026): the rendered results join the
    # Examples page, no separate page of them; walk-throughs that belong to
    # one desk live on that desk's page, and Examples keeps what is general.

    RESULT_KINDS = ["A search", "A passage", "A dictionary entry", "A concordance"].freeze

    def opening_results
      body("examples.md")[/^## One word, four answers$(.*?)^## /m, 1]
    end

    def test_the_examples_page_opens_with_four_rendered_results_each_with_its_command
      section = opening_results
      refute_nil section, "the Examples page opens with the four rendered results"
      first_section = body("examples.md").scan(/^## (.+)$/).flatten.first
      assert_equal "One word, four answers", first_section
      headings = section.scan(/^### (.+)$/).flatten
      RESULT_KINDS.each { |kind| assert(headings.any? { |h| h.start_with?(kind) }, "a #{kind} result") }
      commands = section.scan(%r{<code class="command">bin/nabu ([a-z]+) }).flatten
      assert_equal %w[search show define concord], commands, "each result shows its exact command"
      assert_equal 4, section.scan('<div class="result').size, "the results are rendered HTML, not terminal dumps"
    end

    def test_the_rendered_results_carry_only_open_licence_text
      section = opening_results
      %w[nc research_private restricted].each do |klass|
        refute_match(/licen[cs]e:?\s*#{klass}\b|\[#{klass}\]|class-#{klass}\b/, section)
      end
      refute_match(/[+-]\d{4}\b(?=.*loaded)/, section, "no time-zone offset from a provenance line")
    end

    def test_no_page_or_heading_is_named_samples
      Dir.glob(File.join(SITE, "*.md")).each do |path|
        name = File.basename(path)
        title = read(name)[/\A---\n.*?^title: (.*?)$/m, 1].to_s
        refute_match(/\bsamples?\b|sample results/i, title, "#{name}: no page titled samples")
        refute_match(/^#+ (?:samples|sample results)\s*$/i, body(name), "#{name}: no heading named samples")
      end
      refute(config.fetch("nav").any? { |item| item.fetch("url") == "/samples/" }, "no samples tab")
    end

    # The address published for the rendered results keeps working: a stub
    # that sends the reader on to Examples, out of the sitemap, with the
    # layout's redirect (a meta refresh, a canonical link, and a script that
    # keeps the #section of the old link — the four result headings keep
    # their ids on Examples).
    def test_the_old_results_address_redirects_to_examples
      matter = front_matter("samples.md")
      assert_equal "/samples/", matter.fetch("permalink")
      assert_equal "/examples/", matter.fetch("redirect_to")
      refute matter.fetch("sitemap"), "the stub stays out of the sitemap"
      refute_includes body("samples.md"), '<div class="result', "the stub carries no content of its own"
      assert_includes body("samples.md"), "'/examples/' | relative_url"
      layout = read("_layouts/default.html")
      assert_includes layout, "{%- if page.redirect_to %}"
      assert_includes layout, 'http-equiv="refresh"'
      assert_includes layout, 'rel="canonical"'
      assert_includes layout, "window.location.hash"
    end

    # -- walk-throughs by field: on the desk pages ---------------------------

    DESK_EXAMPLES = File.join(SITE, "_includes", "desk_examples")

    def by_field_entries
      section = body("examples.md")[/^## Walk-throughs by field$(.*?)^## /m, 1]
      refute_nil section, "the Examples page lists the walk-throughs by field"
      section.scan(/^### (.+?)\n(.*?)(?=^### |\z)/m)
    end

    # Outreach already sent links to /examples/#<walk-through>: each moved
    # walk-through keeps a short entry on Examples under its old heading
    # (so its id is unchanged) that links on to the desk page's anchor, and
    # that desk's include carries the walk-through under the same heading.
    def test_each_moved_walk_through_keeps_its_heading_on_examples_and_points_to_its_desk
      entries = by_field_entries
      assert_operator entries.size, :>=, 22
      entries.each do |heading, text|
        refute_includes text, "```", "#{heading}: the walk-through itself lives on its desk page"
        link = text[%r{\{\{ '/axis/([a-z]+)/' \| relative_url \}\}#([^)\s]+)\)}]
        refute_nil link, "#{heading}: the entry links its desk page's anchor"
        desk = Regexp.last_match(1)
        include_text = File.read(File.join(DESK_EXAMPLES, "#{desk}.md"))
        assert_includes include_text, "### #{heading}\n", "#{heading}: the #{desk} desk carries the walk-through"
        assert_includes include_text, "```", "#{desk}: the desk carries the walk-through itself"
      end
    end

    def test_the_examples_page_keeps_the_general_walk_throughs
      headings = body("examples.md").scan(/^## (.+)$/).flatten
      ["Typing a citation loosely", "Searching by meaning", "Composing the layers"].each do |general|
        assert_includes headings, general
      end
    end

    def test_the_home_page_and_navigation_point_at_examples_for_the_results
      assert(config.fetch("nav").any? { |item| item.fetch("url") == "/examples/" })
      refute_includes body("index.md"), "'/samples/'"
    end

    # -- cite and reuse --------------------------------------------------------

    def test_the_cite_page_covers_the_library_a_source_a_passage_and_the_classes
      assert_equal "Cite and reuse", front_matter("cite.md").fetch("title")
      page = body("cite.md")
      assert_includes page, "site.concept_doi", "the library's DOI comes from the site config"
      assert_includes page, "CITATION.cff"
      assert_includes page, "$ bin/nabu cite "
      assert_includes page, "--format bibtex"
      %w[open attribution odbl nc research_private restricted].each do |klass|
        assert_includes page, "`#{klass}`", "the page says what the #{klass} class lets a reader do"
      end
      assert_includes page, "'/sources/' | relative_url", "it points at the per-source licences"
      assert_includes page, "export", "it names the exports and their licence manifests"
    end

    def test_the_faq_citation_answer_points_to_the_cite_page
      faq = body("faq.md")
      answer = faq[/^### How do I cite Nabu\?$(.*?)^### /m, 1]
      refute_nil answer
      assert_includes answer, "'/cite/' | relative_url"
      refute_includes answer, "CSL-JSON", "the detail lives on the cite page now"
    end
  end
end
