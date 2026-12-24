# frozen_string_literal: true

require "test_helper"

# The engishiki-tei family over trimmed real r02 files (whole article divs,
# header to the licence; test/fixtures/engishiki/README.md).
class EngishikiTeiParserTest < Minitest::Test
  TREE = File.join(Nabu::TestSupport.fixtures("engishiki"), "tree")
  PARSER = Nabu::Adapters::EngishikiTeiParser

  def book(subdir, mode: :cjk)
    path = Dir.glob(File.join(TREE, subdir, "*.xml")).first
    PARSER.new(mode: mode).parse(path)
  end

  def unit(book, id) = book.units.find { |u| u.id == id } || flunk("#{id} missing")

  def test_the_book_div_gives_number_offices_and_its_units_in_order
    v39 = book("v39")
    assert_equal "39", v39.number
    assert_equal "正親・内膳", v39.offices
    assert_equal %w[shudai39 shikidai391 article391001 article391002 article391005 shikidai392
                    article392001 article392002 bidai39 okugaki39], v39.units.map(&:id)
    assert_equal %w[首題 式題 条 条 条 式題 条 条 尾題 本奥書], v39.units.map(&:type)
    assert_equal "", unit(v39, "okugaki39").text, "the empty colophon paragraph is an empty unit"
  end

  # Layout whitespace inside the markup drops where it touches a CJK
  # character; the names inside <orgName> stay in the text.
  def test_an_article_reads_as_continuous_text
    article = unit(book("v39"), "article391001")
    assert_equal "凡諸王年満十二、毎年十二月、京職移宮内省、省以京職移、即付司令勘会名簿、訖更送省、明年正月待官符到、" \
                 "始預賜時服之例、", article.text
    assert_equal "39-1.1", article.annotations["n"]
    assert_equal "諸王年満", article.annotations["caption"]
    assert_equal({ "value" => "京職", "form" => "京職" }, article.annotations["offices"].first)
    assert_equal({ "value" => "宮内省", "form" => "省" }, article.annotations["offices"][2])
  end

  # <lb/> is a line; the interlinear notes 〈…〉 are the edition's text.
  def test_line_breaks_and_interlinear_notes_stay
    lines = unit(book("v39"), "article392001").text.split("\n")
    assert_equal "春日春祭", lines.first
    assert lines[1].start_with?("絁一疋、綿二屯、〈官人一人当色料、〉")
    assert lines[2].start_with?("右、雑物預前申省、自大蔵省請受、〈但供神物見神祇式、〉")
  end

  # The apparatus: lem and every rdg with their witnesses, the editor's note.
  def test_the_apparatus_rides_with_witnesses
    apparatus = unit(book("v39"), "article391005").annotations["apparatus"]
    assert_equal 3, apparatus.size
    assert_equal({ "lem" => "其", "lem_wit" => ["土本"], "readings" => [{ "text" => "某", "wit" => ["島原本"] }],
                   "note" => "其　訳注本は島原本により「某」に改める。" }, apparatus.first)
    assert_equal({ "text" => "", "wit" => ["九本"] }, apparatus[1]["readings"].first, "an omission is an empty reading")
  end

  # Book 24's commodity markup: the 〈…〉 notes inside <measure> are text;
  # the place names ride as mentions keyed by the place register's id.
  def test_measure_notes_are_text_and_place_names_are_mentions
    article = unit(book("v24"), "article241018")
    assert article.text.start_with?("遠江国〈行程、上十五日、下八日、〉\n調、一窠綾十三疋")
    assert_includes article.text, "〈但山香郡調・庸輸布、〉"
    assert_equal({ "value" => "遠江国", "form" => "遠江国" }, article.annotations["places"].first)
    assert_equal "24.18", article.annotations["n"]
  end

  # A layout table (the colophon of presentation) reads row by row, its
  # cells apart by an ideographic space.
  def test_a_layout_table_reads_row_by_row
    colophon = unit(book("v24"), "okugaki24").text.split("\n")
    assert_equal 5, colophon.size
    assert_equal "延長五年十二月廿六日\u3000外従五位下行左大史臣阿刀宿禰忠行", colophon.first
  end

  # The translations: the same unit ids; ruby readings leave the text.
  def test_the_japanese_translation_shares_the_ids_and_keeps_ruby_aside
    ja = book("v39_ja")
    assert_equal book("v39").units.map(&:id), ja.units.map(&:id)
    article = unit(ja, "article391001")
    assert article.text.start_with?("皇族の年齢が数えで十二歳に達したら、十二月に京職が宮内省に通知し")
    refute_includes article.text, "きょうしき"
    assert_equal({ "base" => "京職", "reading" => "きょうしき" }, article.annotations["ruby"].first)
    assert_equal "衣替え手当ての受給年齢に達する皇族への支給開始手続きに関する規定", article.annotations["summary"]
  end

  def test_the_english_translation_reads_as_prose_with_its_notes
    article = unit(book("v39_en", mode: :english), "article391001")
    assert article.text.start_with?("Every year if a prince or princess reaches twelve years old, the Capital " \
                                    "Office should report that information via a parallel memorandum (i) to")
    assert_equal "Age of Royal Recipients for Seasonal Clothing", article.annotations["summary"]
    assert_equal "footnote3910010101", article.annotations["notes"].first["target"]
    assert article.annotations["notes"].first["text"].start_with?("In the Law on Personnel of the Yōrō Code")
    assert_includes unit(book("v39_en", mode: :english), "article392001").text,
                    "2 jō 1 shaku for outer robes〉, 1 kin of safflower"
  end

  def test_a_file_without_a_book_div_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.xml")
      File.write(path, %(<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><div type="x"/></body></text></TEI>))
      assert_raises(Nabu::ParseError) { PARSER.new(mode: :cjk).parse(path) }
    end
  end
end
