# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # The Vocabularium Cornicum read as a dictionary shelf over the page
  # kw-wikisource already holds (the trimmed real capture of the Campanile
  # word list, test/fixtures/kw-wikisource/pages/8133.json).
  class KwWikisourceVocabulariumLaneTest < Minitest::Test
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("kw-wikisource")

    def lane = Nabu::Adapters::KwWikisource.dictionary_lane

    def shelf
      @shelf ||= begin
        refs = lane.discover(FIXTURES).to_a
        assert_equal ["kw-wikisource-glossary:vocabularium-cornicum"], refs.map(&:id)
        lane.parse(refs.first)
      end
    end

    def entry(id) = shelf.entries.find { |candidate| candidate.entry_id == id } || flunk("no entry #{id}")

    def by_headword(headword) = shelf.entries.select { |candidate| candidate.headword == headword }

    def text_document
      adapter = Nabu::Adapters::KwWikisource.new
      ref = adapter.discover(FIXTURES).find { |candidate| candidate.id.end_with?(":8133") }
      adapter.parse(ref)
    end

    def test_the_lane_is_one_old_cornish_shelf_of_the_same_source
      assert_kind_of Nabu::Adapters::KwWikisourceVocabulariumLane, lane
      assert_equal :dictionary, lane.class.content_kind
      assert_equal "vocabularium-cornicum", shelf.slug
      assert_equal "oco", shelf.language
      assert_equal "attribution", lane.class.manifest.license_class
      assert_match(/Attribution-ShareAlike/, lane.class.manifest.license)
    end

    def test_one_entry_per_passage_of_the_word_list_and_no_more
      passages = text_document.passages
      assert_equal passages.size, shelf.entries.size, "entry n is passage n — the text is read, never re-minted"
      shelf.entries.zip(passages).each do |shelf_entry, passage|
        assert_equal passage.urn, shelf_entry.annotations["passage"]
        assert_equal passage.text, shelf_entry.key_raw
      end
    end

    def test_headword_phrase_latin_and_number
      first = entry("1")
      assert_equal "a", first.headword
      assert_equal "energuminus", first.gloss
      assert_equal({ "latin" => "energuminus", "phrase" => "in guan a scient", "entry" => "391",
                     "citation" => "VC 391", "passage" => "urn:nabu:kw-wikisource:8133:1" }, first.annotations)
      assert_match(/^a — Latin energuminus$/, first.body)
      assert_match(/^in the phrase: in guan a scient$/, first.body)
      assert_match(/^Vocabularium Cornicum 391 \(Campanile's numbering\)$/, first.body)
      assert_equal(%w[150 151 152 153 105], (2..6).map { |id| entry(id.to_s).annotations["entry"] })
    end

    def test_a_multi_word_form_and_vel_alternatives_stay_whole
      assert_equal ["pirata"], by_headword("ancredwur mor").map(&:gloss)
      assert_equal ["idromellum l. mulsum"], by_headword("bregaud").map(&:gloss)
      assert_equal(["196"], by_headword("caites").map { |found| found.annotations["entry"] })
    end

    def test_edition_notes_are_kept_apart_from_the_headword
      ulair = by_headword("ulair").first || flunk("ulair")
      assert_equal ["[corrupt?]"], ulair.annotations["notes"]
      assert_match(/^edition's note: \[corrupt\?\]$/, ulair.body)
      eskidieu = by_headword("eskidieu").first || flunk("eskidieu")
      assert_equal [["[Welsh]"], "sotulares", nil], [eskidieu.annotations["notes"], eskidieu.gloss,
                                                     eskidieu.annotations["entry"]]
      assert_match(/^no entry number printed$/, eskidieu.body)
      yn = by_headword("yn").first || flunk("yn")
      assert_equal [["[or bleuyn?]"], "bleu yn pen"], yn.annotations.values_at("notes", "phrase")
    end

    def test_a_bracket_fused_to_a_word_is_a_restoration_not_a_note
      cennen = by_headword("cennen").first || flunk("cennen")
      assert_equal ["membra[na]", ["[Tobia]"]], [cennen.gloss, cennen.annotations["notes"]]
    end

    def test_a_number_with_no_latin_is_a_glossless_entry
      pis = by_headword("pi")
      assert_equal([[nil, "137"], [nil, "830"]], pis.map { |found| [found.gloss, found.annotations["entry"]] })
      assert_match(/^pi — Latin \(none printed\)$/, pis.first.body)
    end

    def test_headwords_fold_for_lookup
      assert_equal Nabu::Normalize.search_form("abarth", language: "oco"), by_headword("abarth").first.headword_folded
    end

    def test_a_page_that_is_not_the_word_list_is_refused
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "pages"))
        File.write(File.join(dir, "pages", "8133.json"), JSON.generate("title" => "Something else", "html" => ""))
        ref = lane.discover(dir).first
        assert_raises(Nabu::ParseError) { lane.parse(ref) }
      end
    end

    def test_no_held_page_no_shelf
      Dir.mktmpdir { |dir| assert_empty lane.discover(dir).to_a }
    end

    def test_the_shelf_loads_idempotently
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "kw-wikisource", name: "Cornish Wikisource",
                                          adapter_class: "Nabu::Adapters::KwWikisource",
                                          license_class: "attribution")
      2.times do
        result = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(lane, workdir: FIXTURES)
        assert_equal 0, result.errored
        assert_equal shelf.entries.size, db[:dictionary_entries].count
      end
      assert_includes db[:dictionary_entries].select_map(:urn), "urn:nabu:dict:vocabularium-cornicum:1"
      assert_equal 0, db[:passages].count, "the shelf mints no passages"
    ensure
      db&.disconnect
    end
  end
end
