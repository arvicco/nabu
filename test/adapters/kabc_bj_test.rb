# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The Korean Buddhist collected works reader (kabc-bj): the Dongguk
# archive's content page of one text, cut by the page's own headings. The
# fixture is the Kyunyŏ-jŏn's one page (ABC_BJ_H0060_T_001), trimmed to its
# title section, text and apparatus list. The eleven songs written in
# hyangchal are Old Korean passages; the biography around them is Literary
# Chinese. The site reserves all rights (research_private), so the fixture
# bytes live under the gitignored local/fixtures/kabc-bj/ (its README
# records retrieval and recipe) and every data-bearing case skips when
# they are absent; on the owner's box StrictSkips makes a skip fail.
class KabcBjTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.local_fixtures("kabc-bj")
  ADAPTER = Nabu::Adapters::KabcBj
  URN = "urn:nabu:kabc-bj:H0060"
  SONG_CITATIONS = %w[010T 011T 012T 013T 014T 015T 016T 017T 018T 019T 020T].freeze

  def conformance_adapter = ADAPTER.new
  def conformance_expected_source_id = "kabc-bj"

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def require_fixtures!
    skip "restricted fixtures absent (local/fixtures/kabc-bj)" unless Nabu::TestSupport.local_fixtures?("kabc-bj")
  end

  def document
    require_fixtures!
    @document ||= begin
      adapter = ADAPTER.new
      adapter.parse(adapter.discover(FIXTURES).first)
    end
  end

  def passage(citation)
    document.find { |candidate| candidate.urn == "#{URN}:#{citation}" } or flunk "no passage #{citation}"
  end

  def test_manifest_credits_the_collection_and_holds_the_text_for_private_research
    manifest = ADAPTER.manifest
    assert_equal "kabc-bj", manifest.id
    assert_equal "research_private", manifest.license_class
    assert_match(/Dongguk/, manifest.credit)
    assert_match(/All Rights Reserved/, manifest.license)
  end

  def test_discover_yields_the_text_as_one_document
    require_fixtures!
    refs = ADAPTER.new.discover(FIXTURES).to_a
    assert_equal [URN], refs.map(&:id)
    assert_equal %w[ABC_BJ_H0060_T_001], refs.first.metadata["data_ids"]
  end

  def test_the_document_is_literary_chinese_with_its_title_date_and_place_in_the_collection
    assert_equal "lzh", document.language
    assert_equal "大華嚴首座圓通兩重大師均如傳 幷序", document.title
    meta = document.metadata
    assert_equal({ "not_before" => 1075, "not_after" => 1075, "class" => "composition",
                   "raw" => meta.dig("date", "raw") }, meta["date"])
    assert_equal 4, meta["volume"]
    assert_equal "511–517", meta["pages"]
    assert_equal "life", meta["genre"]
  end

  # The page's own divisions: the front (title and byline), the preface,
  # the ten parts, the eleven songs and their eleven Chinese renderings,
  # the after-preface; the narration that follows the eleventh song is its
  # part's continuation (009T.2), and so is the narration after the last
  # rendering (021T.2). [本文] (002T) heads text it holds none of.
  def test_passages_follow_the_pages_own_headings
    citations = document.map { |line| line.urn.delete_prefix("#{URN}:") }
    assert_equal "head", citations.first
    assert_equal "035T", citations.last
    assert_equal 37, citations.size
    refute_includes citations, "002T"
    assert_equal citations.index("020T") + 1, citations.index("009T.2")
    assert_equal citations.index("032T") + 1, citations.index("021T.2")
  end

  def test_the_last_rendering_ends_where_part_eights_narration_resumes
    assert passage("032T").text.end_with?("大堪隨學普賢慈"), passage("032T").text
    assert passage("021T.2").text.start_with?("右歌詩成 彼人爭寫"), passage("021T.2").text
    assert_equal "[第八譯歌現德分者]", passage("021T.2").annotations["heading"]
  end

  def test_a_leaf_number_in_a_heading_leaves_the_heading
    assert_equal "懺悔業障頌", passage("025T").annotations["heading"]
    assert_equal "第七張", passage("025T").annotations["leaves"]
  end

  def test_the_eleven_songs_are_old_korean_and_nothing_else_is
    SONG_CITATIONS.each { |citation| assert_equal "oko", passage(citation).language, citation }
    others = document.reject { |line| SONG_CITATIONS.include?(line.urn.delete_prefix("#{URN}:")) }
    assert(others.all? { |line| line.language == "lzh" })
    assert_equal "禮敬諸佛歌", passage("010T").annotations["hyangchal"]
    assert_equal "[第七歌行化世分者]", passage("010T").annotations["within"]
  end

  # The Yegyŏng chebul-ga's opening as the standard editions print it —
  # Yang Chu-dong, Koga yŏn'gu (1942) and Kim Wan-jin, Hyangga haedokpŏp
  # yŏn'gu (1980): 心未筆留 慕呂白乎隱佛體前衣 拜內乎隱身萬隱. Its last
  # line runs over the column break (禮爲 | 白齊) and joins without a gap.
  def test_the_first_song_reads_as_the_editions_print_it
    song = passage("010T").text
    assert song.start_with?("心未筆留 慕呂白乎隱佛體前衣 拜內乎隱身萬隱"), song
    assert_includes song, "九世盡良禮爲白齊 歎曰身語意業無疲厭"
    assert song.end_with?("此良夫作沙毛叱等耶"), song
    assert_equal "004_0513_a_20L", passage("010T").annotations["first_line"]
    assert_equal "004_0513_b_02L", passage("010T").annotations["last_line"]
  end

  def test_the_eleventh_song_ends_where_the_narration_resumes
    song = passage("020T")
    assert song.text.end_with?("伊留叱餘音良他事捨齊"), song.text
    assert_includes song.text, "又都佛體叱事 伊置耶"
    assert_equal "第五張", song.annotations["leaves"]
    tail = passage("009T.2")
    assert_equal "lzh", tail.language
    assert tail.text.start_with?("石歌播在人口 往往書諸墻壁"), tail.text
    assert_equal "[第七歌行化世分者]", tail.annotations["heading"]
  end

  def test_the_chinese_renderings_of_the_songs_stay_literary_chinese
    rendering = passage("022T")
    assert_equal "lzh", rendering.language
    assert rendering.text.start_with?("以心爲筆畵空王 瞻拜唯應遍十方"), rendering.text
    assert_equal "禮敬諸佛頌", rendering.annotations["heading"]
  end

  def test_interlinear_notes_leave_the_text_for_the_annotations
    preface = passage("001T")
    assert preface.text.start_with?("巘拏㗮賀之十萬偈 復興於身篤 職龍樹之由"), preface.text
    assert_includes preface.annotations["notes"], "名庚切"
    assert_includes preface.annotations["notes"], "天竺亦云身篤也"
  end

  def test_the_apparatus_rides_the_passage_its_mark_stands_in
    preface = passage("001T")
    assert_includes preface.annotations["apparatus"], "「思」作「想」{甲}。"
    refute_match(/\d\)/, preface.text)
    after = passage("035T")
    refute_includes after.text, "{甲}"
    assert_includes after.annotations["apparatus"], "「楊」作「揚」{甲}。"
    assert after.text.end_with?("咸雍十一年正月 日 後序 大華嚴歸法寺主圓通首座均如傳"), after.text
  end

  def test_a_described_character_stays_in_the_text_as_the_page_writes_it
    assert_includes passage("003T").text, "父曰((火+蔑))性"
    assert passage("003T").text.start_with?("初降誕靈驗分者 首座俗姓邊氏"), passage("003T").text
  end

  def test_the_front_holds_the_byline
    front = passage("head")
    assert_equal "赫連挺撰", front.text
    assert_equal "大華嚴首坐圓通兩重大師均如傳", front.annotations["heading"]
  end

  def test_every_song_keeps_its_literary_chinese_search_form
    SONG_CITATIONS.each do |citation|
      song = passage(citation)
      assert_equal Nabu::Normalize.passage_form(song.text, language: "lzh", urn: song.urn), song.text_normalized
    end
  end

  def test_a_page_without_its_text_block_is_a_parse_error
    Dir.mktmpdir do |dir|
      page = File.join(dir, "ABC_BJ_H0060_T_001")
      FileUtils.mkdir_p(page)
      File.write(File.join(page, "page.html"), "<html><body><p>점검 중입니다</p></body></html>")
      adapter = ADAPTER.new
      assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
    end
  end

  def test_load_twice_is_idempotent
    require_fixtures!
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "kabc-bj", name: "KABC", adapter_class: ADAPTER.name,
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(ADAPTER.new, workdir: FIXTURES)
    assert_equal 1, first.added
    assert_equal 0, first.errored
    passages = db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(ADAPTER.new, workdir: FIXTURES)
    assert_equal 1, second.skipped
    assert_equal passages, db[:passages].count
  ensure
    db&.disconnect
  end

  def test_fetch_lands_each_page_of_each_text_in_its_own_directory
    require_fixtures!
    body = File.binread(File.join(FIXTURES, "ABC_BJ_H0060_T_001", "page.html"))
    stub_request(:get, ADAPTER.page_url("ABC_BJ_H0060_T_001")).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      report = ADAPTER.new.fetch(dir)
      assert_equal body, File.binread(File.join(dir, "ABC_BJ_H0060_T_001", "page.html"))
      refute_nil report.sha
      assert_equal [URN], ADAPTER.new.discover(dir).map(&:id)
    end
  end

  def test_the_page_url_is_the_content_view_the_robots_file_allows
    assert_equal "https://kabc.dongguk.edu/content/view?itemId=ABC_BJ&dataId=ABC_BJ_H0060_T_001",
                 ADAPTER.page_url("ABC_BJ_H0060_T_001")
  end
end
