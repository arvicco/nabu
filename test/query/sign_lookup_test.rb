# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::SignLookup — the one dispatch behind `nabu char`, the
  # assistants' sign tool and the sign screen. A qualifier names which lens
  # the input is read in; with "any" (the default) every lens that has an
  # answer is returned, grouped and counted, never only the first. "qi" is
  # the witness: one of the cuneiform sign KIN's values (the kin-excerpt
  # osl fixture) and a Mandarin reading (棄 qì in the unihan fixture).
  class SignLookupTest < Minitest::Test
    include StoreTestDB

    OSL = Nabu::TestSupport.fixtures("osl")
    KIN_LIST = Nabu::SignList.load(File.join(OSL, "kin-excerpt.asl"))
    SIGN_LIST = Nabu::SignList.load(File.join(OSL, "osl.asl"))
    HIEROGLYPHS = Nabu::Hieroglyphs.load(File.join(Nabu::TestSupport.fixtures("unikemet"), "Unikemet.txt"))

    def setup
      @catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "unihan", name: "Unihan", adapter_class: "Nabu::Adapters::Unihan",
                                          license: "Unicode License V3", license_class: "open")
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: source)
                                   .load_from(Nabu::Adapters::Unihan.new, workdir: Nabu::TestSupport.fixtures("unihan"))
    end

    def lookup(sign_list: KIN_LIST, hieroglyphs: HIEROGLYPHS, catalog: @catalog)
      sources = Nabu::Query::SignLookup::Sources.new(sign_list: sign_list, hieroglyphs: hieroglyphs, catalog: catalog)
      Nabu::Query::SignLookup.new(sources)
    end

    # -- "any": every lens that answers --------------------------------------

    def test_any_returns_the_cuneiform_value_and_the_han_readings
      answer = lookup.run("qi")
      assert_equal "any", answer.qualifier
      assert_equal %w[cuneiform-value han-reading], answer.groups.map(&:as)
      value, reading = answer.groups
      assert_equal "cuneiform value", value.label
      assert_equal "KIN", value.summary
      assert_equal 1, value.count
      assert_equal "KIN", value.result.card.name
      assert_equal "Han reading", reading.label
      assert_equal 1, reading.count
      assert_equal(["棄"], reading.payload.fetch("matches").map { |m| m["glyph"] })
      assert_match(/1 Han character read qi/, reading.summary)
    end

    def test_one_answering_lens_gives_one_group
      answer = lookup(sign_list: SIGN_LIST).run("SZESZ")
      assert_equal ["sign-name"], answer.groups.map(&:as)
      assert_equal "ŠEŠ", answer.groups.first.summary
    end

    def test_an_ambiguous_value_counts_its_candidate_signs
      group = lookup(sign_list: SIGN_LIST).run("idx").groups.first
      assert_equal "cuneiform value", group.label
      assert_equal 2, group.count
      assert_match(/2 candidate signs/, group.summary)
    end

    def test_a_name_that_is_also_a_gardiner_code_answers_both
      answer = lookup(sign_list: SIGN_LIST).run("G5")
      assert_equal ["hieroglyph"], answer.groups.map(&:as), "G5 is no cuneiform sign in the fixture"
      assert_equal "U+13143", answer.groups.first.payload.dig("card", "codepoint")
    end

    def test_nothing_answers_an_unknown_input
      assert_empty lookup.run("zzzz").groups
    end

    def test_absent_data_is_an_absent_lens_never_an_error
      answer = lookup(sign_list: nil, hieroglyphs: nil, catalog: nil).run("qi")
      assert_empty answer.groups
    end

    # -- the qualifiers ---------------------------------------------------------

    def test_han_reading_narrows_to_the_readings
      answer = lookup.run("qi", as: "han-reading")
      assert_equal ["han-reading"], answer.groups.map(&:as)
    end

    def test_cuneiform_value_narrows_to_the_sign
      answer = lookup.run("qi", as: "cuneiform-value")
      assert_equal ["cuneiform-value"], answer.groups.map(&:as)
      assert_equal "KIN", answer.groups.first.summary
    end

    def test_sign_name_does_not_read_a_value
      assert_empty lookup.run("qi", as: "sign-name").groups
      assert_equal "KIN", lookup.run("KIN", as: "sign-name").groups.first.summary
      assert_equal "KIN", lookup.run("MZL815", as: "sign-name").groups.first.summary
    end

    def test_hieroglyph_and_han_qualifiers
      assert_equal ["hieroglyph"], lookup.run("G5", as: "hieroglyph").groups.map(&:as)
      assert_empty lookup.run("qi", as: "hieroglyph").groups
      han = lookup.run("棄", as: "han").groups
      assert_equal ["han"], han.map(&:as)
      assert_equal "han", han.first.payload.fetch("kind")
    end

    def test_identity_reads_the_code_point
      group = lookup.run("棄", as: "identity").groups.first
      assert_equal "identity", group.as
      assert_match(/U\+68C4/, group.summary)
      assert_empty lookup.run("qi", as: "identity").groups, "identity is one glyph"
      refute_includes lookup.run("棄").groups.map(&:as), "identity answers only when asked"
    end

    def test_the_vocabulary_is_closed_and_the_old_words_still_work
      assert_equal "han-reading", Nabu::Query::SignLookup.qualifier("reading")
      assert_equal "han-reading", Nabu::Query::SignLookup.qualifier("Han reading")
      assert_equal "any", Nabu::Query::SignLookup.qualifier(nil)
      assert_equal "sign", Nabu::Query::SignLookup.qualifier("sign")
      error = assert_raises(Nabu::Query::SignLookup::Error) { Nabu::Query::SignLookup.qualifier("pinyin-ish") }
      Nabu::Query::SignLookup::QUALIFIERS.each_key { |word| assert_includes error.message, word }
    end

    # -- the reading list: paging and the tone ----------------------------------

    def test_readings_page_with_limit_and_offset
      all = lookup.run("ya", as: "han-reading").groups.first
      assert_equal 3, all.count
      page = lookup.run("ya", as: "han-reading", limit: 2, offset: 1).groups.first
      assert_equal 3, page.payload.fetch("total")
      assert_equal 2, page.payload.fetch("matches").size
      assert_equal 1, page.payload.fetch("offset")
      assert_equal all.payload["matches"][1, 2], page.payload["matches"]
    end

    def test_the_tone_filters_pinyin_readings
      assert_equal({ "4" => 3 }, lookup.run("ya", as: "han-reading").groups.first.payload.fetch("tones"))
      assert_equal 3, lookup.run("ya4", as: "han-reading").groups.first.count
      assert_empty lookup.run("ya1", as: "han-reading").groups
      assert_equal 3, lookup.run("ya", as: "han-reading", tone: 4).groups.first.count
      assert_empty lookup.run("ya", as: "han-reading", tone: 2).groups
      tone = lookup.run("ya4", as: "han-reading").groups.first.payload.fetch("tone")
      assert_equal 4, tone
    end

    def test_a_long_list_reads_the_most_attested_characters_first
      plain = lookup.run("ya", as: "han-reading").groups.first.payload
      assert_equal %w[亚 亜 亞], plain.fetch("matches").map { |m| m["glyph"] }, "code-point order without postings"
      assert_equal "codepoint", plain.fetch("order")
      fulltext = Sequel.sqlite
      fulltext.create_table(:char_postings) do
        Integer :source_id
        String :char
        String :language
        Integer :docs
      end
      fulltext[:char_postings].multi_insert([{ source_id: 1, char: "亞", language: "lzh", docs: 9 },
                                             { source_id: 2, char: "亞", language: "jpn", docs: 1 },
                                             { source_id: 1, char: "亜", language: "jpn", docs: 4 }])
      sources = Nabu::Query::SignLookup::Sources.new(catalog: @catalog, fulltext: fulltext)
      ranked = Nabu::Query::SignLookup.new(sources).run("ya", as: "han-reading").groups.first.payload
      assert_equal(%w[亞 亜 亚], ranked.fetch("matches").map { |m| m["glyph"] })
      assert_equal "attestation", ranked.fetch("order")
    ensure
      fulltext&.disconnect
    end

    # -- the record: additive over the single-lens payload ----------------------

    def test_the_json_record_keeps_the_first_lens_and_adds_the_groups
      payload = Nabu::Query::SignLookup.json_payload(lookup.run("qi"))
      assert_equal "KIN", payload.dig("card", "name"), "the existing single-card keys keep their shape"
      groups = payload.fetch("groups")
      assert_equal(%w[cuneiform-value han-reading], groups.map { |g| g["as"] })
      assert_equal %w[lens as label count summary answer], groups.first.keys
      assert_equal(["棄"], groups.last.dig("answer", "matches").map { |m| m["glyph"] })
    end

    def test_a_single_lens_record_is_that_lens_payload_unchanged
      answer = lookup(sign_list: SIGN_LIST).run("SZESZ")
      payload = Nabu::Query::SignLookup.json_payload(answer)
      assert_equal Nabu::Query::SignCard.json_payload(answer.groups.first.result), payload
      narrowed = Nabu::Query::SignLookup.json_payload(lookup.run("qi", as: "cuneiform-value"))
      assert_equal "cuneiform-value", narrowed.fetch("as")
      refute narrowed.key?("groups")
    end
  end
end
