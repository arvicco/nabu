# frozen_string_literal: true

require_relative "test_helper"

# The robots file read by code (Nabu::RobotsTxt): the groups, the binding
# group, the longest-match rule — against Wikimedia's real file.
class RobotsTxtTest < Minitest::Test
  WIKIMEDIA = File.expand_path("fixtures/robots/or-wikisource-robots.txt", __dir__)

  def wikimedia = Nabu::RobotsTxt.parse(File.read(WIKIMEDIA, encoding: "UTF-8"))

  def test_the_api_path_is_disallowed_for_all_agents
    verdict = wikimedia.verdict("/w/api.php?action=query&format=json&titles=X")
    refute_predicate verdict, :allowed?
    assert_equal "Disallow: /w/", verdict.rule.text
    assert_equal 149, verdict.rule.line_number
  end

  def test_the_raw_wikitext_route_is_allowed
    assert wikimedia.allowed?("/wiki/Title?action=raw")
  end

  def test_the_longer_allow_wins_over_the_shorter_disallow
    assert wikimedia.allowed?("/w/load.php?")
    assert wikimedia.allowed?("/api/rest_v1/?doc")
    refute wikimedia.allowed?("/api/rest_v1/page/html/X")
  end

  def test_special_pages_are_disallowed_in_both_spellings
    refute wikimedia.allowed?("/wiki/Special:Search")
    refute wikimedia.allowed?("/wiki/Special%3aSearch") # escapes compare case-blind
  end

  def test_a_single_crawler_group_does_not_bind_the_library
    # "User-agent: wget / Disallow: /" names another program.
    assert wikimedia.allowed?("/wiki/Main_Page")
  end

  def test_a_byte_order_mark_does_not_hide_the_first_line
    robots = Nabu::RobotsTxt.parse("﻿User-agent: *\nDisallow: /private/\n")
    refute robots.allowed?("/private/x")
  end

  def test_a_group_naming_only_ai_crawlers_does_not_bind
    robots = Nabu::RobotsTxt.parse(<<~ROBOTS)
      User-agent: ClaudeBot
      User-agent: anthropic-ai
      User-agent: GPTBot
      Disallow: /

      User-agent: *
      Disallow: /admin/
    ROBOTS
    assert robots.allowed?("/texts/1")
    refute robots.allowed?("/admin/x")
  end

  def test_a_star_group_binds_even_when_it_also_names_ai_crawlers
    robots = Nabu::RobotsTxt.parse("User-agent: ClaudeBot\nUser-agent: *\nDisallow: /\n")
    refute robots.allowed?("/texts/1")
  end

  def test_a_group_naming_the_library_replaces_the_star_group
    robots = Nabu::RobotsTxt.parse(<<~ROBOTS)
      User-agent: *
      Disallow: /

      User-agent: nabu
      Disallow: /search
    ROBOTS
    assert robots.allowed?("/texts/1")
    refute robots.allowed?("/search?q=x")
  end

  def test_wildcards_and_the_end_anchor
    robots = Nabu::RobotsTxt.parse("User-agent: *\nDisallow: /*.pdf$\nDisallow: /tmp*/x\n")
    refute robots.allowed?("/a/b.pdf")
    assert robots.allowed?("/a/b.pdf?page=2")
    refute robots.allowed?("/tmp123/x")
  end

  def test_an_empty_disallow_and_an_empty_file_allow_everything
    assert Nabu::RobotsTxt.parse("User-agent: *\nDisallow:\n").allowed?("/anything")
    assert Nabu::RobotsTxt.unrestricted.allowed?("/anything")
  end

  def test_a_crawl_delay_line_closes_the_agent_lines
    robots = Nabu::RobotsTxt.parse("User-agent: SemrushBot\nCrawl-delay: 5\n\nUser-agent: *\nDisallow: /w/\n")
    assert_equal [%w[semrushbot], %w[*]], robots.groups.map(&:agents)
  end
end
