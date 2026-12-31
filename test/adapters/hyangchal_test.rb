# frozen_string_literal: true

require "test_helper"

# The hyangchal posture (Nabu::Adapters::Hyangchal): the songs written in
# hyangchal inside a Literary Chinese book are restaged as Old Korean (oko).
# The fixture is a trimmed real CBETA file of the Samguk yusa (T49n2039,
# two sections: the Ch'ŏyong story and King Mu's), so the restaging is
# pinned on upstream's own print-line grain.
class HyangchalTest < Minitest::Test
  FIXTURE = File.join(Nabu::TestSupport.fixtures("hyangchal"), "T49n2039-xu.xml")
  URN = "urn:nabu:cbeta:T49n2039"

  def parse_fixture
    Nabu::Adapters::CbetaTeiParser.new.parse(FIXTURE, urn: URN, canon: "T")
  end

  def fixture_songs
    Nabu::Adapters::Hyangchal.songs_for(URN).select { |song| %w[處容歌 薯童謠].include?(song.name) }
  end

  def restaged
    Nabu::Adapters::Hyangchal.restage(parse_fixture, songs: fixture_songs)
  end

  def passage(document, citation)
    document.find { |candidate| candidate.urn == "#{URN}:#{citation}" }
  end

  def test_the_table_names_the_fourteen_samguk_yusa_songs_and_the_eleven_kyunyo_jon_songs
    assert_equal 14, Nabu::Adapters::Hyangchal.songs_for(URN).size
    assert_equal 11, Nabu::Adapters::Hyangchal.songs_for("urn:nabu:kabc-bj:H0060").size
    assert_empty Nabu::Adapters::Hyangchal.songs_for("urn:nabu:cbeta:T01n0001")
  end

  def test_the_song_lines_are_old_korean_and_the_prose_stays_literary_chinese
    document = restaged
    %w[0976c09 0976c10 0976c11 0976c12 0979b23 0979b24].each do |citation|
      line = passage(document, citation)
      assert_equal "oko", line.language, citation
    end
    %w[0976c08 0976c13 0979b22 0979b25].each do |citation|
      assert_equal "lzh", passage(document, citation).language, citation
    end
    assert_equal "lzh", document.language
    assert_equal(4 + 2, document.count { |line| line.language == "oko" })
  end

  # The Ch'ŏyong-ga's opening as the standard editions print it — Yang
  # Chu-dong, Koga yŏn'gu (1942) and Kim Wan-jin, Hyangga haedokpŏp
  # yŏn'gu (1980): 東京明期月良 夜入伊遊行如可.
  def test_the_cheoyong_song_opens_as_the_editions_print_it
    first = passage(restaged, "0976c09")
    assert first.text.start_with?("東京明期月良夜入伊遊行如可"), first.text
    assert_equal "處容歌", first.annotations["hyangchal"]
  end

  def test_the_seodong_song_shares_its_first_line_with_the_narrative_and_says_so
    document = restaged
    shared = passage(document, "0979b23")
    assert_includes shared.text, "善化公主主隱"
    assert_equal true, shared.annotations["hyangchal_shared_line"]
    refute passage(document, "0979b24").annotations.key?("hyangchal_shared_line")
    assert_equal({ "oko" => { "kind" => "song", "names" => %w[處容歌 薯童謠] } }, document.metadata["inner_parts"])
  end

  # oko has no fold of its own; every restaged line must keep the search
  # form it had as lzh, or a query that finds it today would stop.
  def test_a_restaged_line_keeps_its_literary_chinese_search_form
    before = parse_fixture.to_h { |line| [line.urn, line.text_normalized] }
    restaged.select { |line| line.language == "oko" }.each do |line|
      assert_equal before.fetch(line.urn), line.text_normalized, line.urn
    end
  end

  def test_a_table_that_no_longer_matches_upstream_fails_loudly
    # The whole table against a file holding two of the fourteen songs.
    error = assert_raises(Nabu::ParseError) { Nabu::Adapters::Hyangchal.restage(parse_fixture) }
    assert_match(/慕竹旨郎歌/, error.message)
  end

  def test_a_document_without_songs_is_returned_unchanged
    document = Nabu::Adapters::CbetaTeiParser.new.parse(FIXTURE, urn: "urn:nabu:cbeta:T49n2039-xu", canon: "T")
    assert_same document, Nabu::Adapters::Hyangchal.restage(document)
  end

  # The CBETA reader applies the posture: parsing the trimmed file under
  # the real document's urn reaches the table (and, holding only two of the
  # fourteen songs, fails loudly — proof the reader consults it).
  def test_the_cbeta_reader_applies_the_posture
    ref = Nabu::DocumentRef.new(source_id: "cbeta", id: URN, path: FIXTURE,
                                metadata: { "canon" => "T", "vol" => "49", "work" => "2039" })
    assert_raises(Nabu::ParseError) { Nabu::Adapters::Cbeta.new.parse(ref) }
  end
end
