# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "zlib"

# The stardict parser family against the re-packed real Bailly 2020 slice
# (test/fixtures/bailly): 44 consecutive-run index entries with their
# article bytes, the .dict.dz re-gzipped, the .ifo counts rewritten — and
# the abbreviation key's 5-entry slice as an uncompressed .dict.
class StardictReaderTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("bailly")
  MAIN = File.join(FIXTURES, "Bailly2020-grc-fra.ifo")
  REFERENCE = File.join(FIXTURES, "Bailly2020-reference.ifo")

  def reader(path = MAIN) = Nabu::Adapters::StardictReader.new(path)

  def test_the_ifo_metadata_reads
    info = reader.info
    assert_equal "3.0.0", info["version"]
    assert_equal "Dictionnaire grec-français, Bailly (2020)", info["bookname"]
    assert_equal "h", info["sametypesequence"]
    assert_equal 44, reader.wordcount
  end

  def test_articles_come_in_index_order_from_the_gzipped_dict
    articles = reader.each_article.to_a
    assert_equal 44, articles.size
    assert_equal (0...44).to_a, articles.map(&:position)
    assert_equal %w[αἰακίς αἰακτός αἰακός αἰανής], articles.first(4).map(&:word)
    assert_equal "αἰανής ²", articles[4].word
    logos = articles.find { |a| a.word == "λόγος" }
    assert logos.data.start_with?("<b>ου (ὁ) :<br>A</b> parole\u00A0:"), logos.data[0, 40]
    assert_equal Encoding::UTF_8, logos.data.encoding
    assert_equal reader.words, articles.map(&:word)
  end

  def test_an_uncompressed_dict_reads_too
    articles = reader(REFERENCE).each_article.to_a
    assert_equal ["A.Aphr", "A.Byz", "A.Car", "A.Gell", "A.Lib"], articles.map(&:word)
    assert articles.first.data.start_with?("<b>Alexandre d’Aphrodisias</b>")
  end

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp(Dir[File.join(FIXTURES, "Bailly2020-grc-fra.*")], dir)
      yield File.join(dir, "Bailly2020-grc-fra.ifo"), dir
    end
  end

  def test_an_idx_whose_size_disagrees_with_the_ifo_is_a_parse_error
    with_copy do |ifo, dir|
      File.binwrite(File.join(dir, "Bailly2020-grc-fra.idx"),
                    File.binread(File.join(FIXTURES, "Bailly2020-grc-fra.idx"))[0...-9])
      error = assert_raises(Nabu::ParseError) { reader(ifo).each_article.to_a }
      assert_match(/the \.ifo says 966/, error.message)
    end
  end

  def test_a_short_dict_is_a_parse_error_never_a_truncated_article
    with_copy do |ifo, dir|
      data = Zlib.gunzip(File.binread(File.join(FIXTURES, "Bailly2020-grc-fra.dict.dz")))
      File.binwrite(File.join(dir, "Bailly2020-grc-fra.dict.dz"), Zlib.gzip(data[0, 1000]))
      error = assert_raises(Nabu::ParseError) { reader(ifo).each_article.to_a }
      assert_match(/reaches past the end/, error.message)
    end
  end

  def test_a_missing_dict_and_a_foreign_type_are_parse_errors
    with_copy do |ifo, dir|
      File.delete(File.join(dir, "Bailly2020-grc-fra.dict.dz"))
      assert_raises(Nabu::ParseError) { reader(ifo).each_article.to_a }

      File.write(ifo, File.read(ifo).sub("sametypesequence=h", "sametypesequence=hW"))
      error = assert_raises(Nabu::ParseError) { reader(ifo) }
      assert_match(/sametypesequence/, error.message)
    end
  end
end
