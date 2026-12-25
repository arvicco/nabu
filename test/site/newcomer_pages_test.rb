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
      ["'/axis/'", "'/mcp/'", "'/samples/'", "'/quickstart/'"].each do |target|
        assert_includes doors, target
      end
      assert_operator home.index('<div class="doors">'), :<, home.index("## "),
                      "the doors stand before the first section"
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

    # -- rendered sample results ----------------------------------------------

    SAMPLE_KINDS = ["A search", "A passage", "A dictionary entry", "A concordance"].freeze

    def test_the_samples_page_shows_four_rendered_results_each_with_its_command
      assert_equal "/samples/", front_matter("samples.md").fetch("permalink")
      page = body("samples.md")
      headings = page.scan(/^## (.+)$/).flatten
      SAMPLE_KINDS.each { |kind| assert(headings.any? { |h| h.start_with?(kind) }, "a #{kind} sample") }
      commands = page.scan(%r{<code class="command">bin/nabu ([a-z]+) }).flatten
      assert_equal %w[search show define concord], commands, "each sample shows its exact command"
      assert_equal 4, page.scan('<div class="result').size, "the results are rendered HTML, not terminal dumps"
    end

    def test_the_samples_carry_only_open_licence_text
      page = body("samples.md")
      %w[nc research_private restricted].each do |klass|
        refute_match(/licen[cs]e:?\s*#{klass}\b|\[#{klass}\]|class-#{klass}\b/, page)
      end
      refute_match(/[+-]\d{4}\b(?=.*loaded)/, page, "no time-zone offset from a provenance line")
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
