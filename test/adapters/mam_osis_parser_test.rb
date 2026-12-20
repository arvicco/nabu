# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # Nabu::Adapters::MamOsisParser — the streaming reader of MAM-morphhb's
  # whole-Bible MAPM.xml, against the trimmed real fixture.
  class MamOsisParserTest < Minitest::Test
    MAPM = File.join(Nabu::TestSupport.fixtures("mam"), "MAM-morphhb", "MAPM.xml")

    def test_running_text_is_upstream_bytes_with_only_layout_whitespace_touched
      # Gen 1:2 sits on its own line after the verse milestone; its text is
      # that line's character data, byte for byte, minus the leading space.
      assert_equal raw_verse("Gen.1.2").strip.bytes, verse("Gen", "1.2").text.bytes
    end

    def test_masoretic_mark_order_is_not_nfc_normalized
      text = verse("Exod", "20.2").text
      refute text.unicode_normalized?(:nfc), "dual cantillation + CGJ: NFC would reorder these marks"
      assert_includes text, "͏", "the combining grapheme joiner rides through"
      assert_equal "hbo", verse("Exod", "20.2").language
    end

    def test_setumah_opener_is_stripped_and_recorded_as_the_break
      passage = verse("Exod", "20.2")
      refute passage.text.start_with?("　"), "the IDEOGRAPHIC SPACE opener is layout"
      assert_equal "setumah", passage.annotations["break_before"]
      assert_equal "petuhah", verse("Gen", "1.6").annotations["break_before"]
      assert_nil verse("Gen", "1.2").annotations["break_before"], "a verse continuing the line has no break"
    end

    def test_notes_are_apparatus_never_running_text
      passage = verse("Exod", "20.2")
      refute_includes passage.text, "MAM's own numbering"
      assert_equal [{ "type" => "variant",
                      "text" => "Exodus 20:2–3 in this text are together 20:2 in MAM's own numbering; " \
                                "verses 20:4–12 are each one lower there." }],
                   passage.annotations["notes"]
      big_bet = verse("Gen", "1.1")
      # Expected from the fixture's own bytes (a typed literal would pass
      # through an editor's normalization): the line minus the note and tags.
      expected = raw_verse("Gen.1.1").gsub(%r{<note.*?</note>}, "").gsub(/<[^>]+>/, "")
      assert_equal expected.bytes, big_bet.text.bytes, "the big bet seg is running text, the note is not"
      assert_equal "x-slh-word", big_bet.annotations["notes"].first["type"]
    end

    def test_ketiv_and_qere_both_run_in_the_text_and_ride_the_annotation_in_order
      passage = verse("Ruth", "1.8")
      assert_includes passage.text, "יעשה יַ֣עַשׂ"
      assert_equal [{ "type" => "x-ketiv", "text" => "יעשה" }, { "type" => "x-qere", "text" => "יַ֣עַשׂ" }],
                   passage.annotations["ketiv_qere"]
      assert_equal [{ "type" => "x-qere-velo-ketiv", "text" => "[אֵלַ֖י]" }],
                   verse("Ruth", "3.5").annotations["ketiv_qere"]
      assert_equal [{ "type" => "x-ketiv-velo-qere", "text" => "(אם)" }],
                   verse("Ruth", "3.12").annotations["ketiv_qere"]
    end

    def test_good_ending_leaves_the_verse_for_its_annotation
      passage = verse("Isa", "66.24")
      expected = raw_verse("Isa.66.24").sub(/<seg type="x-good-ending">.*/, "").strip
      assert_equal expected.bytes, passage.text.bytes, "the repeated verse is not part of 66:24"
      assert_equal "והיה מדי חדש בחדשו ומדי שבת בשבתו יבוא כל בשר להשתחות לפני אמר יהוה",
                   passage.annotations["good_ending"]
    end

    def test_poetic_lines_join_with_one_space
      span = File.read(MAPM)[%r{<verse osisID="Ps\.23\.1" sID="Ps\.23\.1" n="[^"]+"/>(.*?)<verse eID}m, 1]
      lines = span.split(%r{</l>}).map { |line| line.gsub(/<[^>]+>/, "").strip }
      assert_equal 2, lines.size, "Ps 23:1 crosses two poetic lines upstream"
      assert_equal lines.join(" ").bytes, verse("Ps", "23.1").text.bytes
    end

    def test_a_section_rides_the_verse_its_scope_opens_with_only
      assert_equal({ "title" => "בראשית", "scope" => "Gen.1.1-Gen.6.8" }, verse("Gen", "1.1").annotations["section"])
      assert_nil verse("Gen", "1.2").annotations["section"]
      # Exod 20 lies inside parashat Yitro (Exod.18.1-…): the section opens
      # outside the trim, so no verse here claims it.
      assert(parse("Exod").passages.none? { |p| p.annotations.key?("section") })
    end

    def test_aramaic_is_coded_by_verse_range
      assert_equal "hbo", verse("Dan", "2.3").language
      assert_equal "arc", verse("Dan", "2.4").language
      assert_equal "arc", verse("Jer", "10.11").language
      assert_equal "hbo", verse("Jer", "10.10").language
      assert_equal "arc", parse("Dan").language
    end

    def test_book_groups_skip_the_editions_root_title
      assert_equal ["נביאים"], parse("Jer").metadata["book_groups"]
      assert_equal "ירמיהו", parse("Jer").metadata["hebrew_title"]
    end

    def test_a_missing_book_is_a_parse_error
      error = assert_raises(Nabu::ParseError) { parse("Obad") }
      assert_includes error.message, "Obad"
    end

    def test_malformed_xml_is_a_parse_error
      Dir.mktmpdir do |dir|
        path = File.join(dir, "MAPM.xml")
        File.write(path, File.read(MAPM).sub("<verse eID=\"Gen.1.1\"/>", "<verse eID=\"Gen.1.1\">"))
        assert_raises(Nabu::ParseError) do
          Nabu::Adapters::MamOsisParser.new.parse(path, book: "Gen", urn: "urn:nabu:mam:gen")
        end
      end
    end

    private

    # A one-line prose verse's character data between its milestones, as
    # the fixture file carries it.
    def raw_verse(osis_id)
      File.read(MAPM)[%r{<verse osisID="#{Regexp.escape(osis_id)}" sID="[^"]+" n="[^"]+"/>(.*?)<verse eID}, 1]
    end

    def parse(book)
      Nabu::Adapters::MamOsisParser.new.parse(MAPM, book: book, urn: "urn:nabu:mam:#{book.downcase}")
    end

    def verse(book, tail)
      parse(book).passages.find { |p| p.urn == "urn:nabu:mam:#{book.downcase}:#{tail}" }
    end
  end
end
