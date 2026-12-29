# frozen_string_literal: true

require "test_helper"

# Nabu::Languages (P18-4, rehomed by P19-1; ledger fallback RETIRED P73-10):
# the merged read over the derived dossier records (catalog, migration 014)
# and the derived name census (catalog, migration 011). The transitional
# ledger-notes fallback is gone — parity was verified live 2026-08-11 (329
# of 330 note lanes identical in records; the one divergence a stale
# pre-correction keying), and the fallback read was exactly what made a
# restored box answer differently from a live one (the L-7 class). Every
# handle is optional and every table guarded.
class LanguagesTest < Minitest::Test
  include StoreTestDB

  def setup
    @catalog = store_test_db
  end

  def languages
    Nabu::Languages.new(catalog: @catalog)
  end

  def dictionary(slug: "d1")
    source = Nabu::Store::Source.first(slug: "src") ||
             Nabu::Store::Source.create(slug: "src", name: "S", adapter_class: "X", license_class: "open")
    Nabu::Store::Dictionary.create(source_id: source.id, slug: slug, title: slug, language: "sla-pro")
  end

  def census!(dictionary_id, rows)
    rows.each do |(code, name, occurrences)|
      @catalog[:language_names].insert(dictionary_id: dictionary_id, lang_code: code,
                                       name: name, occurrences: occurrences)
    end
  end

  def record!(code, kind, body, source: "dossier")
    @catalog[:language_records].insert(lang_code: code, kind: kind, body: body, source: source)
  end

  # -- the census read: filter, then mode over summed counts ------------------------

  # -- ISO 639-2 B/T code equivalence (owner report 2026-07-18: aes minted
  # German as "ger", tla-hf as "deu" — both legit 639-2, one language;
  # queries must accept either spelling, fold-both-sides style) ------------

  def test_code_variants_expands_the_bibliographic_terminological_pair
    assert_equal %w[deu ger], Nabu::Languages.code_variants("ger").sort
    assert_equal %w[deu ger], Nabu::Languages.code_variants("deu").sort
    assert_equal %w[fra fre], Nabu::Languages.code_variants("fre").sort
    assert_equal %w[cym wel], Nabu::Languages.code_variants("cym").sort
  end

  def test_code_variants_accepts_the_common_two_letter_spellings
    assert_equal %w[de deu ger], Nabu::Languages.code_variants("de").sort
    assert_equal %w[fr fra fre], Nabu::Languages.code_variants("fr").sort
    assert_equal %w[en eng], Nabu::Languages.code_variants("en").sort
  end

  # P48-4: the Tibetan shelves store 639-3 "bod" (the san/chu convention);
  # kaikki and everyday typing spell it "bo", ISO 639-2 kept the
  # bibliographic "tib" — all three must reach the same rows.
  def test_code_variants_accepts_tibetan_in_all_three_spellings
    assert_equal %w[bo bod tib], Nabu::Languages.code_variants("bo").sort
    assert_equal %w[bod tib], Nabu::Languages.code_variants("bod").sort
    assert_equal %w[bod tib], Nabu::Languages.code_variants("tib").sort
  end

  # P40-r2 (live gate-runbook catch, 2026-07-22): the catalog STORES
  # Icelandic as the modern two-letter tag "is" (IcePaHC, rule 3 of
  # languages.md), but the 639-1 convenience hop swallowed the typed code
  # before variant expansion — --lang is filtered on ('ice','isl') and
  # matched NOTHING on every read surface. The typed code is always a
  # member of its own equivalence set ("itself included", as this
  # function's contract always said).
  def test_code_variants_always_includes_the_typed_code_itself
    assert_equal %w[ice is isl], Nabu::Languages.code_variants("is").sort,
                 "the catalog's own stored tag must survive the 639-1 hop"
    assert_includes Nabu::Languages.code_variants("en"), "en",
                    "legacy 'en' strays stay reachable while standardizing on eng"
  end

  def test_code_variants_passes_unknown_codes_through_untouched
    assert_equal ["egy"], Nabu::Languages.code_variants("egy")
    assert_equal ["xlp"], Nabu::Languages.code_variants("xlp")
    assert_equal [], Nabu::Languages.code_variants(nil)
  end

  def test_census_name_takes_the_mode_across_dictionaries
    one = dictionary(slug: "d1")
    two = dictionary(slug: "d2")
    census!(one.id, [["gkm", "Byzantine Greek", 3], ["gkm", "Medieval Greek", 2]])
    census!(two.id, [["gkm", "Medieval Greek", 4]])
    assert_equal "Medieval Greek", languages.name("gkm"), "3 vs 6 — summed across shelves"
  end

  def test_census_name_filters_script_wrappers_unknown_and_fragments
    d = dictionary
    census!(d.id, [["cu", "Old Cyrillic script", 1532], ["cu", "Glagolitic script", 1070],
                   ["cu", "Old Church Slavonic", 919], ["cu", "unknown", 8],
                   ["cu", "→ Baltic German", 20], ["cu", "(in compounds", 6]])
    assert_equal "Old Church Slavonic", languages.name("cu"),
                 "wrapper/placeholder/fragment names never win the mode"
  end

  def test_census_name_is_nil_when_only_implausible_names_exist
    d = dictionary
    census!(d.id, [["kdr", "Cyrillic script", 1], ["unk", "unknown", 12]])
    assert_nil languages.name("kdr")
    assert_nil languages.name("unk")
  end

  # ISO's special codes name no language, so a Wiktionary census under them
  # is a pile of whatever the editors could not code (seen live: und-Latn
  # read "Northern Ryukyuan" on a Cypriot inscription).
  def test_census_name_is_never_taken_for_the_special_codes
    d = dictionary
    census!(d.id, [["und", "Northern Ryukyuan", 122], ["und-Latn", "Northern Ryukyuan", 5],
                   ["mis", "Hindustani", 3], ["mul", "Translingual", 2], ["zxx", "Mora", 1]])
    %w[und und-Latn mis mul zxx].each { |code| assert_nil languages.name(code), code }
  end

  def test_plausible_name_rules
    refute Nabu::Languages.plausible_name?("unknown")
    refute Nabu::Languages.plausible_name?("Latin script")
    refute Nabu::Languages.plausible_name?("(Scots")
    refute Nabu::Languages.plausible_name?("")
    assert Nabu::Languages.plausible_name?("Old Ruthenian")
    assert Nabu::Languages.plausible_name?("Föhr-Amrum North Frisian")
  end

  # -- records (P19-1): the dossier index is the first read layer --------------------

  def test_dossier_record_beats_census
    d = dictionary
    census!(d.id, [["rue", "Carpathian Rusyn", 100]])
    record!("rue", "name", "Rusyn")
    assert_equal "Rusyn", languages.name("rue"), "the dossier record wins"
  end

  def test_context_family_and_curated_read_the_records_layer
    record!("gkm", "context", "Byzantine Greek, ca. 600–1453.")
    record!("gkm", "family", "Hellenic < Indo-European")
    assert_equal "Byzantine Greek, ca. 600–1453.", languages.context("gkm")
    assert_equal "Hellenic < Indo-European", languages.family("gkm")
    assert languages.curated?("gkm")
    refute languages.curated?("zzz")
  end

  # P73-10 (L-7): the transitional ledger-notes fallback is RETIRED — the
  # constructor no longer even accepts a ledger handle, so no future reader
  # can quietly resurrect the restored-box divergence.
  def test_the_ledger_fallback_is_retired
    assert_raises(ArgumentError) { Nabu::Languages.new(catalog: @catalog, ledger: Sequel.sqlite) }
  end

  def test_family_fallback_reads_the_prefix_code_lanes
    record!("zle", "name", "East Slavic")
    record!("zle", "context", "The Rus' branch and its historical stages.")
    fallback = languages.family_fallback("zle-xyz")
    assert_equal "zle", fallback.code
    assert_equal "East Slavic", fallback.name
    assert_equal "The Rus' branch and its historical stages.", fallback.context
    assert_nil languages.family_fallback("zle"), "an unhyphenated code has no prefix"
    assert_nil languages.family_fallback("qq-x"), "an unknown prefix yields no hint — no guessing"
  end

  # P18-5: kinds beyond name/family/context (programmatic accretions and
  # dossier front-matter extras) surface as extra notes, records winning per
  # kind, shipped kinds excluded (they have their own readers).
  def test_extra_notes_read_records_per_kind
    record!("chu", "iecor", "IE-CoR variety: OCS (dossier)", source: "iecor")
    record!("chu", "period", "9th–11th c.")
    record!("chu", "context", "Curated context stays out of the extras.")
    assert_equal({ "iecor" => "IE-CoR variety: OCS (dossier)", "period" => "9th–11th c." },
                 languages.extra_notes("chu"))
    assert_equal({}, languages.extra_notes("zzz"))
    assert_equal({}, Nabu::Languages.new.extra_notes("chu"), "degrades without handles")
  end

  def test_witnesses_merge_per_source_lane_and_never_shadow_context
    record!("itc-pro", "context", "Curated Proto-Italic prose.")
    record!("itc-pro", "witness:edl", "Leiden-school PIt stage (dossier).", source: "edl")
    record!("itc-pro", "witness:iecor", "Another source's lane (dossier).", source: "iecor")
    view = languages
    assert_equal "Curated Proto-Italic prose.", view.context("itc-pro")
    assert_equal({ "edl" => "Leiden-school PIt stage (dossier).",
                   "iecor" => "Another source's lane (dossier)." },
                 view.witnesses("itc-pro"))
    assert_empty view.witnesses("lat")
  end

  # -- degradation: missing handles/tables read as no data --------------------------

  def test_degrades_honestly_without_handles_or_tables
    bare = Nabu::Languages.new
    assert_nil bare.name("chu")
    assert_nil bare.context("chu")
    assert_nil bare.family_fallback("zle-ort")
    refute bare.curated?("chu")
    # a catalog predating migration 014 (language_records absent)
    assert_nil Nabu::Languages.new(catalog: old_catalog).context("chu")
  end

  # A page naming fifty languages reads their curated names in one
  # statement, not two per language (define --long on a Slavic etymon).
  def test_many_names_are_read_in_one_statement
    50.times { |i| record!("x#{i}", "name", "Language #{i}") }
    names = languages
    statements = 0
    logger = Object.new
    logger.define_singleton_method(:info) { |*| statements += 1 }
    %i[debug warn error].each { |level| logger.define_singleton_method(level) { |*| nil } }
    @catalog.loggers << logger
    assert_equal((0...50).map { |i| "Language #{i}" }, (0...50).map { |i| names.name("x#{i}") })
    assert_operator statements, :<=, 3, "statements: #{statements}"
  ensure
    @catalog.loggers.delete(logger)
  end

  private

  # A catalog with neither the census nor the records table.
  def old_catalog
    Sequel.sqlite
  end
end
