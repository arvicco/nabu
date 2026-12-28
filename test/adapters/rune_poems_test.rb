# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "tmpdir"

module Adapters
  # rune-poems: the Norwegian and Icelandic Rune Poems from English
  # Wikisource's "Rune poems" page (Dickins 1915). Fixture: the raw page,
  # whole (test/fixtures/rune-poems/README.md) — the two poems taken, the
  # Anglo-Saxon poem and the Abecedarium Nordmannicum the skipped grains.
  class RunePoemsTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("rune-poems")

    def conformance_adapter = Nabu::Adapters::RunePoems.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "rune-poems"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).to_h do |ref|
        doc = conformance_adapter.parse(ref)
        [doc.urn.delete_prefix("urn:nabu:rune-poems:"), doc]
      end
    end

    def test_two_poems_are_taken_and_the_other_two_are_skipped_by_rule
      assert_equal %w[norwegian icelandic], documents.keys
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 2, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
      assert(skips.notes.any? { |note| note.include?("aspr") }, "the Anglo-Saxon poem is held from ASPR")
      assert(skips.notes.any? { |note| note.start_with?("The Abecedarium Nordmannicum") })
    end

    def test_each_poem_is_sixteen_stanzas_one_per_rune_of_the_younger_futhark
      futhark = %w[ᚠ ᚢ ᚦ ᚬ ᚱ ᚴ ᚼ ᚾ ᛁ ᛅ ᛋ ᛏ ᛒ ᛘ ᛚ ᛦ]
      documents.each_value do |doc|
        assert_equal(futhark, doc.passages.map { |passage| passage.annotations.fetch("rune") })
        assert_equal (1..16).map { |n| "#{doc.urn}:#{n}" }, doc.passages.map(&:urn)
      end
    end

    def test_a_norwegian_stanza_keeps_its_rune_and_verse_lines_and_carries_dickins_translation
      fe = documents.fetch("norwegian").passages.first
      assert_equal "ᚠ Fé vældr frænda róge; / føðesk ulfr í skóge.", fe.text
      assert_equal "nor", fe.language
      assert_equal "Fé", fe.annotations.fetch("name")
      assert_equal "Wealth is a source of discord among kinsmen; the wolf lives in the forest.",
                   fe.annotations.fetch("translation")
      assert_match(/Dickins/, fe.annotations.fetch("translation_by"))
    end

    def test_an_icelandic_stanza_keeps_its_latin_gloss_and_the_rune_names_meaning
      fe = documents.fetch("icelandic").passages.first
      assert_equal "ᚠ Fé er frænda róg / ok flæðar viti / ok grafseiðs gata / aurum fylkir.", fe.text
      assert_equal "isl", fe.language
      assert_equal "Wealth", fe.annotations.fetch("name_meaning")
      assert_equal "Source of discord among kinsmen and fire of the sea and path of the serpent.",
                   fe.annotations.fetch("translation")
      tyr = documents.fetch("icelandic").passages[11]
      refute tyr.annotations.key?("name_meaning"), "\"Tyr\" stands alone in the translation's heading"
      assert_equal "God with one hand and leavings of the wolf and prince of temples.",
                   tyr.annotations.fetch("translation")
    end

    def test_the_documents_name_the_edition
      doc = documents.fetch("norwegian")
      assert_equal "The Norwegian Rune Poem", doc.title
      assert_match(/Dickins, Runic and Heroic Poems/, doc.metadata.fetch("edition"))
    end

    def test_an_empty_workdir_discovers_nothing
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    def test_fetch_takes_the_raw_page_under_wiki_only
      stub_request(:get, Nabu::Adapters::RunePoems::PAGE_URL)
        .to_return(status: 200, body: File.binread(File.join(FIXTURES, "Rune_poems.wiki")))
      Dir.mktmpdir do |dir|
        conformance_adapter.fetch(dir)
        assert File.file?(File.join(dir, "Rune_poems.wiki"))
        assert_requested :get, Nabu::Adapters::RunePoems::PAGE_URL, times: 1
        refute_match(%r{/w/}, Nabu::Adapters::RunePoems::PAGE_URL, "robots disallows /w/ and the API")
      end
    end

    def test_manifest_records_the_licence_layers
      manifest = Nabu::Adapters::RunePoems.manifest
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "{{PD-US}}"
      assert_includes manifest.license, "Creative Commons Attribution-ShareAlike License"
    end
  end
end
