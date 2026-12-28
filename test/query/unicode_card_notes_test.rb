# frozen_string_literal: true

require "test_helper"

module Query
  # The generic sign card carries the library's own notes on a sign (one
  # code path for `nabu char`, the assistant tool and the sign screen): the
  # Translingual Wiktionary entry (name, value, descent, the shelf named)
  # and the held texts about the script. Built on the trimmed real UCD
  # fixture and the real wiktionary-mul fixture.
  class UnicodeCardNotesTest < Minitest::Test
    include StoreTestDB

    UCD = File.expand_path("../fixtures/ucd/UnicodeData.txt", __dir__)

    def setup
      @ucd = Nabu::Ucd.load(UCD)
      @catalog = class_template_db do |db|
        source = Nabu::Store::Source.create(slug: "wiktionary-mul", name: "wiktionary-mul",
                                            adapter_class: Nabu::Adapters::WiktionaryMul.name,
                                            license_class: "attribution")
        Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                     .load_from(Nabu::Adapters::WiktionaryMul.new,
                                                workdir: Nabu::TestSupport.fixtures("wiktionary-mul"))
        aspr = Nabu::Store::Source.create(slug: "aspr", name: "aspr", adapter_class: "Nabu::Adapters::Aspr",
                                          license_class: "attribution")
        poem = db[:documents].insert(source_id: aspr.id, urn: "urn:nabu:aspr:A12", title: "The Rune Poem",
                                     language: "ang", content_sha256: "x")
        db[:passages].insert(document_id: poem, urn: "urn:nabu:aspr:A12:1", sequence: 1,
                             text: "F byþ frofur fira gehwylcum.", text_normalized: "f byþ frofur fira gehwylcum.",
                             content_sha_raw: "x")
      end
    end

    def card(input, catalog: @catalog)
      Nabu::Query::UnicodeCard.new(ucd: @ucd, catalog: catalog).run(input).card
    end

    def test_the_rune_card_carries_its_translingual_entry_and_the_rune_poem
      fehu = card("ᚠ")
      assert_equal ["*fehu (“cattle”)"], fehu.translingual.first.names
      assert_equal "urn:nabu:aspr:A12:1", fehu.texts.first.passage
    end

    def test_without_a_catalog_the_card_carries_no_notes
      fehu = card("ᚠ", catalog: nil)
      assert_empty fehu.translingual
      assert_empty fehu.texts
    end

    def test_the_machine_record_carries_the_notes_under_the_unicode_card
      result = Nabu::Query::UnicodeCard.new(ucd: @ucd, catalog: @catalog).run("ᚠ")
      payload = Nabu::Query::UnicodeCard.json_payload(result)
      entry = payload.dig("unicode", "translingual", 0)
      assert_equal "wiktionary-mul", entry.fetch("source")
      assert_equal ["/ɸ/ or /f/"], entry.fetch("values")
      assert_equal "urn:nabu:aspr:A12", payload.dig("unicode", "texts", 0, "urn")
    end

    def test_the_command_line_lines_of_the_lens_carry_the_notes
      sources = Nabu::Query::SignLookup::Sources.new(catalog: @catalog, ucd: @ucd)
      answer = Nabu::Query::SignLookup.new(sources).run("ᚠ")
      group = answer.groups.find { |g| g.lens == "unicode" }
      lines = Nabu::Query::UnicodeLens.text_lines(group).join("\n")
      assert_match(/name: \*fehu/, lines)
      assert_match(/The Rune Poem/, lines)
    end
  end
end
