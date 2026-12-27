# frozen_string_literal: true

require "test_helper"
require "yaml"

# The shipped declaration of the index tiers (architecture §5, "Index
# tiers"): every corpus source in config/sources/ declares `tier:` with a
# `tier_reason:` — a missing or unreasoned key is red here, never a silent
# default. Dictionaries, shelves and modules hold no corpus text and read
# as core by default (SourceRegistry::DEFAULT_TIER).
class SourceTiersTest < Minitest::Test
  SOURCES_DIR = File.expand_path("../config/sources", __dir__)

  # The print tier as ruled 2026-12-20: every early-modern print source by
  # the rule (at least 90% of dated passages from 1500 on, held as the
  # printed book itself, no exemption), the Japanese rare-books crawl among
  # them. A source joins or leaves this list only on a ruling; the pin
  # makes the move visible in review.
  PRINT_TIER = %w[
    blbooks croala cy-wikisource delpher-newspapers e-rara ecco-tcp eebo-tcp evans-tcp hab-edoc korba
    korpus16 mazarinades mdz-protestant nb-no ndl-kotenseki noscemus nysvenska pl-wikisource
    pleias-french-books theatre-classique wellcome
  ].freeze

  def registry
    @registry ||= Nabu::SourceRegistry.load(SOURCES_DIR, provenance_path: false)
  end

  def corpus_entries
    registry.each_source.select do |entry|
      entry.source? && entry.adapter_class.content_kind == :passages
    end
  end

  def raw_row(slug)
    YAML.safe_load_file(File.join(SOURCES_DIR, "#{slug}.yml"), aliases: true).fetch(slug)
  end

  # The guard's one predicate: the row itself carries both keys (the
  # registry's default core must not pass for a declaration).
  def self.declared?(row)
    row.key?("tier") && row["tier_reason"].is_a?(String) && !row["tier_reason"].strip.empty?
  end

  def test_every_corpus_source_declares_a_reasoned_tier
    missing = corpus_entries.reject { |entry| self.class.declared?(raw_row(entry.slug)) }
    assert_empty missing.map(&:slug),
                 "corpus sources without a `tier:` and a `tier_reason:` in config/sources/<slug>.yml " \
                 "(the rule: architecture §5, Index tiers)"
  end

  def test_the_print_tier_is_the_ruled_list
    assert_equal PRINT_TIER, registry.tier_slugs("print").sort
  end

  def test_print_reasons_say_early_modern_print
    registry.tier_slugs("print").each do |slug|
      assert_equal "early-modern print", registry[slug].tier_ground, slug
    end
  end

  def test_the_guard_is_red_on_a_row_without_the_key_or_the_reason
    row = raw_row(corpus_entries.first.slug)
    assert self.class.declared?(row)
    refute self.class.declared?(row.except("tier", "tier_reason")), "no key"
    refute self.class.declared?(row.except("tier_reason")), "a tier without its reason"
    refute self.class.declared?(row.merge("tier_reason" => "  ")), "a blank reason"
  end
end
