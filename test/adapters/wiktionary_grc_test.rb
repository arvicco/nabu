# frozen_string_literal: true

require "test_helper"

# Wiktionary-Ancient Greek: the lang_code "grc" split of kaikki's wiktextract
# extraction on the shared WiktionaryKaikki base. Trimmed-real fixture: 3
# raw-dump records (τρία, a form-of-only record · πάθος · μήν), selected by
# rule (README). Stored code grc.
class WiktionaryGrcTest < Minitest::Test
  include KaikkiShelfChecks

  def kaikki_adapter_class = Nabu::Adapters::WiktionaryGrc
  def kaikki_slug = "wiktionary-grc"
  def kaikki_filename = "kaikki.org-dictionary-AncientGreek.jsonl"
  def kaikki_url = "https://kaikki.org/dictionary/Ancient%20Greek/"
  def kaikki_language = "grc"
  def kaikki_entry_count = 3

  # The family's form-of opt-in is off by default: a held shelf keeps
  # minting its form-of-only records as entries and skips nothing.
  def test_without_the_opt_in_a_form_of_only_record_is_still_an_entry
    refute Nabu::Adapters::WiktionaryGrc.skip_form_of_only?
    trio = kaikki_document.entries.find { |e| e.entry_id == "τρία:num" }
    assert_equal "neuter nominative/accusative plural of τρεῖς (treîs)", trio.gloss
    assert_equal 0, kaikki_adapter_class.new.discovery_skips(kaikki_fixtures).skipped_by_rule
  end

  def test_a_known_entry_reads_with_its_gloss_and_etymon
    entry = kaikki_document.entries.find { |e| e.entry_id == "μήν:particle:2" }
    assert_equal "used to strengthen statements: verily, surely, truly, definitely", entry.gloss
    assert(entry.reflexes.any? { |r| r.etymon? && r.lang_code == "ine-pro" && r.relation == "inherited" })
  end

  def test_a_descendant_tree_mints_its_reflex
    entry = kaikki_document.entries.find { |e| e.entry_id == "πάθος:noun" }
    assert(entry.reflexes.any? { |r| !r.etymon? && r.lang_code == "en" && r.word == "pathos" })
  end
end
