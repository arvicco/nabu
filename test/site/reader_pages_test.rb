# frozen_string_literal: true

require "test_helper"
require "yaml"

module Site
  # Three pages a newcomer reaches for once the home page has done its work
  # (the December 2026 site review): the Quickstart opens on a step that
  # needs no install and keeps the Windows path at its end; a page says
  # plainly how Nabu sits beside the tools a reader already knows; a
  # glossary defines the house terms, linked where the main pages first
  # use them.
  class ReaderPagesTest < Minitest::Test
    ROOT = Nabu::Config::PROJECT_ROOT
    SITE = File.join(ROOT, "site")

    def config = YAML.safe_load_file(File.join(SITE, "_config.yml"))
    def read(name) = File.read(File.join(SITE, name))
    def front_matter(name) = YAML.safe_load(read(name)[/\A---\n(.*?)\n---\n/m, 1])
    def body(name) = read(name).sub(/\A---\n.*?\n---\n/m, "")
    def headings(name, level = "##") = body(name).scan(/^#{level} (.+)$/).flatten
    def nav_urls = config.fetch("nav").map { |item| item.fetch("url") }

    # -- the Quickstart: step 0 first, Windows last --------------------------

    def test_the_quickstart_opens_on_a_step_that_needs_no_install
      first = headings("quickstart.md").first
      assert_match(/\A0\. /, first, "the first section is step 0")
      section = body("quickstart.md")[/^## 0\. .*?$(.*?)^## /m, 1]
      assert_includes section, "'/mcp/' | relative_url", "step 0 points at the demo on the Assistant page"
      assert_includes section, "docker run", "step 0 shows the one command the demo needs"
      assert_includes section, "'/examples/' | relative_url", "and the rendered results for a reader without Docker"
    end

    def test_the_windows_path_is_written_at_the_end
      sections = headings("quickstart.md")
      assert_equal "On Windows", sections.last, "the Windows path is the last section"
      numbered = sections.grep(/\A\d\. /)
      assert_equal(%w[0 1 2 3 4 5], numbered.map { |h| h[/\A\d/] })
      assert_operator sections.index("Your desk"), :<, sections.index("On Windows")
      before = body("quickstart.md")[/\A(.*?)^## 1\. /m, 1]
      refute_includes before, "Ruby+Devkit", "no Windows install steps before step 1"
      assert_includes before, "(#on-windows)", "the prerequisites still point Windows readers to their section"
    end

    def test_the_windows_section_names_its_machine_check
      section = body("quickstart.md")[/^## On Windows$(.*)\z/m, 1]
      assert_includes section, "actions/workflows/windows-install.yml"
      assert_includes section, "### Without rubygems.org"
      assert_includes section, "### Hosts a first install reaches"
      refute_includes section, "the steps below apply", "the steps it refers to now stand above it"
    end

    # -- How Nabu compares ------------------------------------------------------

    TOOLS = ["Perseus and the Scaife Viewer", "Oracc", "The TLG", "Sketch Engine", "CLTK", "Logeion"].freeze

    def test_the_compare_page_is_in_the_navigation
      assert_equal "How Nabu compares", front_matter("compare.md").fetch("title")
      assert_equal "/compare/", front_matter("compare.md").fetch("permalink")
      assert_includes nav_urls, "/compare/"
    end

    def test_each_tool_has_both_directions
      page = body("compare.md")
      TOOLS.each do |tool|
        section = page[/^## #{Regexp.escape(tool)}$(.*?)(?=^## |\z)/m, 1]
        refute_nil section, "a section for #{tool}"
        assert_includes section, "**What it does that Nabu does not.**", "#{tool}: its side"
        assert_includes section, "**What Nabu does that it does not.**", "#{tool}: the reverse"
        assert_match(%r{\]\(https?://}, section, "#{tool}: the tool's own page is linked")
      end
    end

    def test_the_compare_page_is_dated_and_plain
      page = body("compare.md")
      assert_match(/27 December 2026/, page, "the reading of the other tools is dated")
      %w[best ultimate unprecedented unrivalled unique superior leading].each do |word|
        refute_match(/\b#{word}\b/i, page, "no superlative: #{word}")
      end
      assert_match(%r{`bin/nabu [a-z]+}, page, "what Nabu does is shown by its command")
    end

    def test_the_faq_perseus_answer_points_to_the_compare_page
      answer = body("faq.md")[/^### How does Nabu relate to Perseus and Scaife\?$(.*?)^##/m, 1]
      assert_includes answer, "'/compare/' | relative_url"
    end

    # -- the glossary ------------------------------------------------------------

    TERMS = {
      "lemma" => "Lemma", "gold-and-silver" => "Gold and silver", "lect" => "Lect",
      "urn" => "URN", "witness" => "Witness", "desk" => "Desk", "licence-class" => "Licence class"
    }.freeze

    def test_the_glossary_defines_the_house_terms_and_nothing_unsettled
      assert_equal "Glossary", front_matter("glossary.md").fetch("title")
      assert_includes nav_urls, "/glossary/"
      terms = headings("glossary.md")
      assert_equal TERMS.values, terms, "the seven terms, in this order"
      TERMS.each do |id, term|
        assert_equal id, term.downcase.tr(" ", "-"), "the #{term} entry's anchor is the one the pages link"
      end
      refute_match(/^## .*\btier\b/i, body("glossary.md"), "tier is not yet a term")
    end

    # Each main page links the glossary entry of every term at its first use.
    FIRST_USE = {
      "index.md" => %w[desk lemma gold-and-silver lect witness licence-class],
      "quickstart.md" => %w[urn desk licence-class lemma witness],
      "tools.md" => %w[lemma gold-and-silver lect urn witness desk licence-class],
      "faq.md" => %w[witness lemma gold-and-silver licence-class],
      "mcp.md" => %w[urn licence-class lemma gold-and-silver],
      "library.md" => %w[desk lemma gold-and-silver licence-class]
    }.freeze

    def test_the_main_pages_link_the_glossary_at_first_use
      FIRST_USE.each do |page, ids|
        text = body(page)
        ids.each do |id|
          assert_includes text, "'/glossary/' | relative_url }}##{id}", "#{page} links the #{id} entry"
        end
      end
    end
  end
end
