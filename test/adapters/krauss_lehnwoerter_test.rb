# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# KraussLehnwoerter adapter tests: Krauss's Griechische und lateinische
# Lehnwörter im Talmud, Midrasch und Targum II (1899) in Itkin's digital
# edition (Zenodo 24724901, v1.3.0, CC BY 4.0) — the third shelf of the
# safran-json family, beside Levy's two. Fixture:
# test/fixtures/krauss-lehnwoerter/README.md (five real entries and one
# specimen per rejected grain, the Talmudische Archäologie's among them).
class KraussLehnwoerterTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("krauss-lehnwoerter")
  ADAPTER = Nabu::Adapters::KraussLehnwoerter

  def adapter = ADAPTER.new

  def dictionary
    refs = adapter.discover(FIXTURES).to_a
    assert_equal 1, refs.size
    adapter.parse(refs.first)
  end

  def entry(key_raw) = dictionary.find { |e| e.key_raw == key_raw } || flunk("no entry #{key_raw}")

  def test_manifest_quotes_the_licence
    manifest = ADAPTER.manifest
    assert_equal "krauss-lehnwoerter", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "Löw's notes are in the public domain"
    assert_includes manifest.license, "(CC BY 4.0)"
    assert_equal "safran-json", manifest.parser_family
    assert_includes manifest.credit, "doi:10.5281/zenodo.24724901"
    assert_equal :dictionary, ADAPTER.content_kind
  end

  def test_the_one_shelf_is_the_loanword_dictionary
    dict = dictionary
    assert_equal "krauss-lehnwoerter", dict.slug
    assert_equal "heb", dict.language
    assert_equal %w[00001 00002 00003 00004 00005], dict.map(&:entry_id)
  end

  def test_the_archaeologie_index_shares_the_shape_but_is_never_a_shelf
    assert_equal ["krauss-lehnwoerter:lehnwoerter/krauss-lehnwoerter-2.json"], adapter.discover(FIXTURES).map(&:id)
    skips = adapter.discovery_skips(FIXTURES)
    assert skips.clean?, skips.notes.join("; ")
    # DSL 1, abbreviations 1, the Archäologie 6 (text JSON and Markdown,
    # index JSON and DSL, bibliography, one figure), portrait 2, and the
    # documentation 5 (README.md, README.de.md, LICENSE.md, CITATION.cff,
    # the fixture's manifest.yml).
    assert_equal 15, skips.skipped_by_rule
    assert(skips.notes.any? { |note| note.start_with?("6 file(s) talmudische-archaeologie/**/*") })
  end

  def test_the_exedra_entry_carries_its_greek_senses_and_loci
    e = entry("אכסדרא, אכסדרה")
    assert_equal "אכסדרא", e.headword
    assert_equal "ἐξέδρα", e.annotations["etymon"]
    assert_equal %w[אכסדרא אכסדרה], e.annotations["heads"]
    assert_equal "Halle, ein bedeckter Gang vor dem Hause (in diesem Sinne bei den Griechen)", e.gloss
    assert_equal %w[1 2 3], e.senses.map(&:label)
    oholot = e.citations.first
    assert_equal ["Mishnah Oholot 6:2", nil, 0], [oholot.urn_raw, oholot.cts_work, oholot.sense]
  end

  def test_the_transliteration_is_not_the_etymon
    e = entry("אוורים")
    assert_equal "ὡραῖος", e.annotations["etymon"]
    assert_equal "ὡραῖος reif", e.gloss
    assert_equal %w[אברוסי אגורי], e.crossrefs.map(&:target)
  end

  def test_the_starred_form_and_the_pointer_links
    starred = entry("*אבטא")
    assert_equal "אבטא", starred.headword, "Krauss's star is kept in key_raw, not in the headword"
    assert_equal ["אמבטי"], starred.crossrefs.map(&:target_folded)
    pointer = entry("אוורדימם")
    assert_equal 1, pointer.crossrefs.size, "a dref link and the bare see-entry it is are one pointer"
  end

  def test_the_sanhedrin_entry
    e = entry("סנהדרין")
    assert_equal "συνέδριον", e.annotations["etymon"]
    assert_includes e.citations.map(&:urn_raw), "Mishnah Sanhedrin 1:6"
    assert e.body.unicode_normalized?(:nfc)
  end

  def test_parses_are_stable
    first = dictionary.map { |e| Nabu::Store::ContentHash.dictionary_entry(e) }
    assert_equal(first, dictionary.map { |e| Nabu::Store::ContentHash.dictionary_entry(e) })
  end

  def test_fetch_pins_the_v1_3_0_deposit
    assert_equal "b306e8b9cdcdb94849af3577a6bd307498561ab864a3cef7fd632f8b257bd9c2", ADAPTER::ZIP_SHA256
    assert_match %r{\Ahttps://zenodo\.org/api/records/24724901/files/}, ADAPTER::ZIP_URL
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end
end
