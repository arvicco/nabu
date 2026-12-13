# frozen_string_literal: true

require "test_helper"

# Named-entity resolution for Perseus TEI without reachable entity
# definitions (the Middle Liddell, Smith's Antiquities and Geography).
class NamedEntitiesTest < Minitest::Test
  E = Nabu::Adapters::NamedEntities

  def test_xml_builtins_stay_escaped
    assert_equal "a &amp; b &lt;c&gt;", E.resolve("a &amp; b &lt;c&gt;")
  end

  def test_html_names_resolve_to_their_characters
    assert_equal "AEDI´LES — § Wöl", E.resolve("AEDI&acute;LES &mdash; &sect; W&ouml;l")
  end

  def test_the_html5_names_these_files_use_resolve
    assert_equal "ὡς ἔχει λόγον, = ὡς", E.resolve("ὡς ἔχει λόγον, &equals; ὡς")
    assert_equal "˘ ˘", E.resolve("&breve; &breve;")
  end

  def test_letter_plus_diacritic_names_compose
    assert_equal "āĕńȩ", E.resolve("&amacr;&ebreve;&nacute;&ecedil;")
  end

  def test_a_declared_name_takes_the_files_own_value_and_unknowns_keep_its_placeholder_form
    assert_equal "[drachm] [brevemacr]", E.resolve("&drachm; &brevemacr;", declared: { "drachm" => "[drachm]" })
  end

  def test_stray_declarations_are_stripped_and_returned
    head = %(<?xml version="1.0"?> <!ENTITY drachm "[drachm]" > <!ENTITY CC "[CC]" >\n)
    text, declared = E.strip_declarations("#{head}<TEI/>")
    assert_equal({ "drachm" => "[drachm]", "CC" => "[CC]" }, declared)
    refute_includes text, "ENTITY"
    assert_includes text, "<TEI/>"
  end
end
