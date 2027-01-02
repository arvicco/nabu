# frozen_string_literal: true

require_relative "../test_helper"
require "tmpdir"

# The batch reads of the Wikisource readers outside the SlavicWikisourceHtml
# base (zh, ja, mnc, tr, viet, ko-mk, newar, and IndexedWikisource's Index
# read) follow the API's continuation through Nabu::WikiFetch.continued_query:
# a batch whose answer is split (rvcontinue past the result-size cap,
# clcontinue on a long category list) is read to the end, so no page of
# the batch drops silently. The answers are the real tr.wikisource pair in
# test/fixtures/wiki-fetch/continuation (two pages, the second answer asked
# with the first's `continue` object).
class WikisourceBatchContinuationTest < Minitest::Test
  PAIR = File.expand_path("../fixtures/wiki-fetch/continuation", __dir__)
  TITLES = ["Orhun Yazıtları", "Orhun Yazıtları (Kül Tigin)"].freeze

  def setup
    WebMock.reset!
    bodies = %w[batch-1 batch-2].map { |name| File.read(File.join(PAIR, "#{name}.json")) }
    @stub = stub_request(:get, /api\.php/).to_return({ body: bodies[0] }, { body: bodies[1] })
  end

  def assert_continued
    assert_requested(:get, /api\.php/, times: 2)
    assert_requested(:get, /api\.php/, times: 1,
                                       query: hash_including("clcontinue" => "5338|Anlam_ayrımı_sayfaları",
                                                             "continue" => "||revisions"))
  end

  def assert_whole(pages)
    by_title = pages.to_h { |page| [page["title"], page] }
    assert_equal TITLES.sort, by_title.keys.sort
    assert_equal([102_344, 176_222], TITLES.map { |title| by_title[title].dig("revisions", 0, "revid") })
    assert_equal(["Kategori:Anlam ayrımı sayfaları"], by_title[TITLES[0]]["categories"].map { |c| c["title"] })
  end

  def test_zh_pages_payload
    assert_whole(Nabu::Adapters::ZhWikisource.new(delay: 0).send(:pages_payload, TITLES))
    assert_continued
  end

  def test_ja_pages_payload
    assert_whole(Nabu::Adapters::JaWikisource.new(delay: 0).send(:pages_payload, TITLES))
    assert_continued
  end

  def test_mnc_pages_payload
    assert_whole(Nabu::Adapters::MncWikisource.new(delay: 0).send(:pages_payload, TITLES))
    assert_continued
  end

  def test_tr_pages_payload
    assert_whole(Nabu::Adapters::TrWikisource.new(delay: 0).send(:pages_payload, TITLES))
    assert_continued
  end

  def test_ko_mk_query_pages
    assert_whole(Nabu::Adapters::KoWikisourceMk.new(delay: 0).send(:query_pages, TITLES).values)
    assert_continued
  end

  def test_viet_fetch_batch
    klass = Nabu::Adapters::VietWikisource
    batch = TITLES.each_with_index.map do |title, index|
      klass::CuratedPage.new(id: "t#{index}", wiki: "vi", title: title, mode: :whole, work: "w", part: nil)
    end
    written = Dir.mktmpdir { |dir| klass.new(delay: 0).send(:fetch_batch!, dir, "vi", batch) }
    assert_equal 2, written
    assert_continued
  end

  def test_newar_wikitexts
    found = Nabu::Adapters::NewarWikisource.new(delay: 0).send(:wikitexts, Nabu::Adapters::NewarWikisource::API_URL,
                                                               TITLES)
    assert_equal([102_344, 176_222], TITLES.map { |title| found.fetch(title)["revid"] })
    assert_continued
  end

  def test_indexed_wikisource_index_read
    found = Nabu::Adapters::CaWikisource.new(delay: 0).send(:fetch_indexes, TITLES)
    assert_kind_of Hash, found
    assert_continued
  end
end
