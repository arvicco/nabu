# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/nabu/query/language_alias_audit"

# Query::LanguageAliasAudit over the fixture registry and the fixture
# Glottolog slice (cldf-spine): the checks the live guard runs.
class LanguageAliasAuditTest < Minitest::Test
  def audit
    @audit ||= Nabu::Query::LanguageAliasAudit.load(
      lects_dir: Nabu::TestSupport.fixtures("nabu-lects"),
      spine_dir: Nabu::TestSupport.fixtures("cldf-spine")
    )
  end

  def audit_without_swh
    dir = Nabu::TestSupport.fixtures("nabu-lects")
    codemap = YAML.safe_load_file(File.join(dir, "codemap.yml")).fetch("map").except("swh")
    Nabu::Query::LanguageAliasAudit.new(
      aliases: Nabu::Query::LanguageAliases.new(codemap: codemap),
      anchors: YAML.safe_load_file(File.join(dir, "lects.yml")).fetch("anchors"),
      languoids: Nabu::CldfSpine.read_glottolog(
        File.join(Nabu::TestSupport.fixtures("cldf-spine"), Nabu::CldfSpine::GLOTTOLOG_FILE)
      )
    )
  end

  def test_connected_codes_raise_nothing
    assert_empty audit.findings(%w[da dan en eng de deu ger lat sv swe])
  end

  # The registry anchors Swahili as sw (glottocode swah1253); Glottolog
  # gives that languoid the ISO 639-3 code swh. Without a code-map row
  # joining them, a shelf stored as swh is unreachable from sw — the
  # registry carried only the macrolanguage swa until the 2026-12-18
  # alias wave added swh → sw, so the check runs on the code map with
  # that row taken out.
  def test_a_stored_iso_twin_the_code_map_does_not_join_is_named
    findings = audit_without_swh.findings(%w[sw swh])
    assert_equal([%i[twin swh sw]], findings.map { |f| [f.check, f.code.to_sym, f.anchor.to_sym] })
    assert_match(/swh: stored, the ISO 639-3 code of the registry's sw \(swah1253\)/, findings.first.to_s)
  end

  def test_a_twin_is_named_even_when_the_anchor_itself_is_not_stored
    assert_equal %w[swh], audit_without_swh.findings(%w[swh]).map(&:code)
  end

  def test_the_code_map_row_connects_the_twin
    assert_empty audit.findings(%w[sw swh]), "the code map's swh → sw row joins them"
  end

  # The registry's en carries no glottocode: its name finds the one
  # Glottolog language called "English" (stan1293, ISO eng). Without the
  # code map's eng → en row, a stored eng is an open gap.
  def test_an_anchor_without_a_glottocode_is_matched_by_its_unique_name
    lects = File.join(Nabu::TestSupport.fixtures("nabu-lects"), "lects.yml")
    bare = Nabu::Query::LanguageAliasAudit.new(
      aliases: Nabu::Query::LanguageAliases.new(codemap: {}, legacy_pairs: []),
      anchors: YAML.safe_load_file(lects).fetch("anchors"),
      languoids: Nabu::CldfSpine.read_glottolog(
        File.join(Nabu::TestSupport.fixtures("cldf-spine"), Nabu::CldfSpine::GLOTTOLOG_FILE)
      )
    )
    findings = bare.findings(%w[en eng])
    assert_equal([%w[eng en stan1293]], findings.map { |f| [f.code, f.anchor, f.basis] })
    assert_empty audit.findings(%w[en eng]), "the code map's eng → en row connects them"
  end

  def test_an_unmapped_two_letter_code_is_named
    findings = audit.findings(%w[qq da])
    assert_equal([[:two_letter, "qq"]], findings.map { |f| [f.check, f.code] })
  end

  def test_two_letter_anchors_and_aliased_two_letter_codes_pass
    assert_empty audit.findings(%w[sl la ar is])
  end

  def test_stored_codes_read_the_language_census_and_the_shelves
    db = Sequel.sqlite
    db.create_table(:source_stats_languages) do
      Integer :source_id
      String :language
    end
    db.create_table(:dictionaries) { String :language }
    db[:source_stats_languages].import(%i[source_id language], [[1, "da"], [2, "da"], [2, "eng"]])
    db[:dictionaries].import([:language], [["swh"], ["da"]])
    assert_equal %w[da eng swh], Nabu::Query::LanguageAliasAudit.stored_codes(db)
  end
end
