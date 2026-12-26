# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # Classical Syriac Verbal Paradigms (Paralex): a dictionary shelf, one
  # entry per lexeme. Trimmed-real fixture: the KTB_peal and BNA_peal
  # rows of the v1.0 deposit (README).
  class SyriacVerbsTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("syriac-verbs")

    def adapter = Nabu::Adapters::SyriacVerbs.new
    def document = @document ||= adapter.parse(adapter.discover(FIXTURES).first)
    def entry(id) = document.entries.find { |e| e.entry_id == id } || flunk("no #{id}")

    def test_manifest_and_routing
      manifest = Nabu::Adapters::SyriacVerbs.manifest
      assert_equal "syriac-verbs", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_match(/CC BY-SA 4\.0/, manifest.license)
      assert_equal :dictionary, Nabu::Adapters::SyriacVerbs.content_kind
    end

    def test_discover_yields_one_ref_and_nothing_before_a_fetch
      assert_equal ["syriac-verbs:forms.csv"], adapter.discover(FIXTURES).map(&:id)
      Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
    end

    def test_generator_inputs_skip_by_rule
      skips = adapter.discovery_skips(FIXTURES)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_match(/nominal_affixes\.csv/, skips.notes.first)
    end

    def test_one_entry_per_lexeme_headed_by_the_perfect_3ms
      assert_equal %w[KTB_peal BNA_peal], document.entries.map(&:entry_id)
      ktb = entry("KTB_peal")
      assert_equal "kṯaḇ", ktb.headword
      assert_equal "write", ktb.gloss
      assert_equal "syc", ktb.language
      assert_equal "bnā", entry("BNA_peal").headword
    end

    def test_the_body_is_the_surface_paradigm_cell_by_cell
      lines = entry("KTB_peal").body.lines.map(&:chomp)
      assert_equal "peal of KTB (sound; vowels a/o)", lines.first
      assert_equal 62, lines.size, "a head line and the 61 cells"
      assert_includes lines, "ptcp.act.masc.pl: kāṯḇin = kāṯḇ-in [k a: θ β i: n]"
      plural = lines.find { |line| line.start_with?("pst.pfv.ind.1.masc.pl ") }
      assert_equal "pst.pfv.ind.1.masc.pl (perfect.1.c.pl): kṯaḇn = kṯaḇ-n [k θ a β n] ~ " \
                   "kṯaḇnan = kṯaḇ-nan [k θ a β n a n]", plural, "the overabundant cell keeps both forms"
      refute(lines.any? { |line| line.include?("ketab") }, "only the surface level, never the abstract form")
    end

    def test_root_and_binyan_ride_annotations
      assert_equal({ "root" => "BNY", "binyan" => "peal", "inflection_class" => "III-weak",
                     "perfect_vowel" => "a",
                     "transcription" => "Thackston (1999), spirantisation marked throughout" },
                   entry("BNA_peal").annotations)
    end

    def test_entry_ids_are_stable_and_output_is_nfc
      assert_equal document.entries.map(&:entry_id),
                   adapter.parse(adapter.discover(FIXTURES).first).entries.map(&:entry_id)
      document.entries.each do |e|
        assert e.headword.unicode_normalized?(:nfc)
        assert e.body.unicode_normalized?(:nfc)
      end
    end

    def test_the_registry_row_waits_unwired
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["syriac-verbs"]
      assert_equal Nabu::Adapters::SyriacVerbs, entry.adapter_class
      assert entry.wired, "wired after the verified first sync of 2026-12-26"
    end
  end
end
