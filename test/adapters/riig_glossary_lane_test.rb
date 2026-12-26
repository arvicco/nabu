# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # The RIIG editors' commentary glosses read as a dictionary shelf over the
  # records riig already holds: the whole-record fixtures of
  # test/fixtures/riig/documents/ (VAU-13-01, the Segomaros dedication, glosses
  # ieuru « a offert, a dédié ») beside two trimmed records under
  # test/fixtures/riig/glossary/documents/ (PAR-01-01 — ieuru « a consacré »;
  # GAR-10-12 — ειωρου « consecrauit »).
  class RiigGlossaryLaneTest < Minitest::Test
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("riig")
    GLOSSARY_FIXTURES = File.join(FIXTURES, "glossary")

    def lane = Nabu::Adapters::Riig.dictionary_lane

    # One workdir holding the text fixtures and the two trimmed records, the
    # shape of canonical/riig (documents/<ID>.xml).
    def with_workdir
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "documents"))
        [FIXTURES, GLOSSARY_FIXTURES].each do |root|
          Dir.glob(File.join(root, "documents", "*.xml")).each do |path|
            FileUtils.cp(path, File.join(dir, "documents"))
          end
        end
        yield dir
      end
    end

    def shelf
      @shelf ||= with_workdir do |dir|
        refs = lane.discover(dir).to_a
        assert_equal ["riig-glossary:riig-glossary"], refs.map(&:id)
        lane.parse(refs.first)
      end
    end

    def entry(headword, language: "xtg")
      shelf.entries.find { |candidate| candidate.headword == headword && candidate.language == language } ||
        flunk("no #{language} entry #{headword}")
    end

    def test_the_lane_is_one_gaulish_shelf_of_the_same_source_and_licence
      assert_kind_of Nabu::Adapters::RiigGlossaryLane, lane
      assert_equal :dictionary, lane.class.content_kind
      assert_equal "riig-glossary", shelf.slug
      assert_equal "xtg", shelf.language
      assert_equal "attribution", lane.class.manifest.license_class
      assert_match(/Creative Commons Attribution 4\.0/, lane.class.manifest.license)
      assert_match(/commentary/, shelf.title)
      assert_match(/not a dictionary/, shelf.title)
    end

    def test_ieuru_merges_the_glosses_of_two_inscriptions
      ieuru = entry("ieuru")
      assert_equal "xtg", ieuru.language
      assert_equal ["verb"], ieuru.annotations["pos"]
      assert_equal [
        { "gloss" => "a consacré", "inscription" => "PAR-01-01", "urn" => "urn:nabu:riig:par-01-01" },
        { "gloss" => "a offert, a dédié", "inscription" => "VAU-13-01", "urn" => "urn:nabu:riig:vau-13-01" }
      ], ieuru.annotations["glosses"]
      assert_equal "a consacré · a offert, a dédié", ieuru.gloss
      assert_equal %w[urn:nabu:riig:gar-10-12 urn:nabu:riig:par-01-01 urn:nabu:riig:vau-13-01],
                   ieuru.annotations["inscriptions"]
      assert_match(/^ieuru — Transalpine Gaulish, verb$/, ieuru.body)
      assert_match(/^« a offert, a dédié » — VAU-13-01 \(urn:nabu:riig:vau-13-01\)$/, ieuru.body)
      assert_match(/^« a consacré » — PAR-01-01 \(urn:nabu:riig:par-01-01\)$/, ieuru.body)
      assert_match(/not a dictionary's entry/, ieuru.body)
      assert_equal Nabu::Normalize.search_form("ieuru", language: "xtg"), ieuru.headword_folded
    end

    def test_the_greek_script_form_keeps_its_own_headword_and_gloss
      eioru = entry("ειωρου")
      assert_equal [{ "gloss" => "consecrauit", "inscription" => "GAR-10-12", "urn" => "urn:nabu:riig:gar-10-12" }],
                   eioru.annotations["glosses"]
      assert_equal ["Grek"], eioru.annotations["scripts"]
      assert_equal ["verb"], eioru.annotations["pos"]
    end

    def test_a_mention_with_a_part_of_speech_and_no_gloss_still_makes_an_entry
      segomaros = entry("Segomāros")
      assert_equal ["idionym"], segomaros.annotations["pos"]
      assert_nil segomaros.gloss
      assert_nil segomaros.annotations["glosses"]
      assert_match(/^no gloss in the commentary$/, segomaros.body)
    end

    def test_a_gloss_is_taken_only_from_an_adjacent_guillemet_pair
      # "ieuru n'est pas « fēcit » mais « dōnāuit »" and "(qui est « dēdicāuit »)"
      # are discussion, not glosses attached to the form.
      refute(shelf.entries.any? { |found| found.gloss.to_s.match?(/fēcit|dōnāuit|dēdicāuit/) })
      assert_equal(["victoire, force"], entry("sego-").annotations["glosses"].map { |gloss| gloss["gloss"] })
    end

    def test_only_gaulish_mentions_enter
      languages = shelf.entries.map(&:language).uniq
      assert_equal ["xtg"], languages
      refute(shelf.entries.any? { |found| found.headword == "dēdicāuit" }, "Latin mentions stay out")
    end

    def test_a_bare_mention_without_pos_or_gloss_makes_no_entry
      # "... ieuru... sosin celicnon..." is quoted with neither.
      refute(shelf.entries.any? do |found|
        found.headword.include?("...") && found.annotations["glosses"].nil? &&
                                   found.annotations["pos"].nil?
      end)
    end

    def test_the_shelf_counts
      # 118 entries: 108 with a part of speech and no gloss, 8 with both,
      # 2 glossed with no part of speech (epo-, eurises); 11 glosses in all
      # (ieuru carries two). Counted by hand over the fixtures with
      # grep -E '<mentioned[^>]*xml:lang="(xtg|xcg)[^"]*"[^>]*>[^<]*</mentioned>[ ,:(]*«' → 11.
      assert_equal 118, shelf.entries.size
      assert_equal(10, shelf.entries.count { |found| found.annotations["glosses"] })
      assert_equal(2, shelf.entries.count { |found| found.annotations["glosses"] && !found.annotations["pos"] })
      assert_equal(11, shelf.entries.sum { |found| found.annotations.fetch("glosses", []).size })
    end

    def test_the_text_lane_is_untouched
      with_workdir do |dir|
        text_refs = Nabu::Adapters::Riig.new(translations: true).discover(dir).map(&:id)
        refute(text_refs.any? { |id| id.start_with?("riig-glossary") })
        assert_equal(8, text_refs.count { |id| !id.end_with?("-fr") })
      end
    end

    def test_the_shelf_loads_idempotently_and_mints_no_passages
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "riig", name: "RIIG", adapter_class: "Nabu::Adapters::Riig",
                                          license_class: "attribution")
      with_workdir do |dir|
        2.times do
          result = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(lane, workdir: dir)
          assert_equal 0, result.errored
          assert_equal shelf.entries.size, db[:dictionary_entries].count
        end
      end
      assert_equal 0, db[:passages].count, "the shelf mints no passages"
      assert_equal 0, db[:documents].count, "the shelf mints no documents"
    ensure
      db&.disconnect
    end

    def test_no_held_records_no_shelf
      Dir.mktmpdir { |dir| assert_empty lane.discover(dir).to_a }
    end
  end
end
