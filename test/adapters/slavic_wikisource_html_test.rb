# frozen_string_literal: true

require_relative "../test_helper"

# The shared batched revisions read of the Wikisource family
# (SlavicWikisourceHtml#revisions_payload): a batch whose content passes
# the API's result-size cap comes back with some pages revision-less and
# an `rvcontinue` token (MediaWiki's documented continuation); the read
# asks again with the token until no token comes back, so no page drops.
# The response shape is the API's own (query.pages keyed by pageid,
# continue.rvcontinue + continue.continue).
class SlavicWikisourceHtmlTest < Minitest::Test
  API = Nabu::Adapters::RuWikisource::API_URL

  def setup
    WebMock.reset!
  end

  def revision(revid, text) = [{ "revid" => revid, "timestamp" => "t", "slots" => { "main" => { "*" => text } } }]

  def test_a_revisions_batch_follows_the_apis_continuation
    first = { "pageid" => 1, "ns" => 0, "title" => "A", "revisions" => revision(11, "a") }
    second = { "pageid" => 2, "ns" => 0, "title" => "B" }
    third = { "pageid" => 3, "ns" => 0, "title" => "C" }
    stub_request(:get, /#{Regexp.escape(API)}.*prop=revisions/).to_return(
      { body: JSON.generate("continue" => { "rvcontinue" => "2|22", "continue" => "||" },
                            "query" => { "pages" => { "1" => first, "2" => second, "3" => third } }) },
      { body: JSON.generate("continue" => { "rvcontinue" => "3|33", "continue" => "||" },
                            "query" => { "pages" => { "1" => first.except("revisions"),
                                                      "2" => second.merge("revisions" => revision(22, "b")),
                                                      "3" => third } }) },
      { body: JSON.generate("query" => { "pages" => { "1" => first.except("revisions"), "2" => second,
                                                      "3" => third.merge("revisions" => revision(33, "c")) } }) }
    )
    pages = Nabu::Adapters::RuWikisource.new(delay: 0).send(:revisions_payload, %w[A B C])
    assert_equal({ "A" => 11, "B" => 22, "C" => 33 },
                 pages.to_h { |page| [page["title"], page.dig("revisions", 0, "revid")] })
    assert_requested(:get, /rvcontinue=2%7C22/, times: 1)
    assert_requested(:get, /rvcontinue=3%7C33/, times: 1)
  end

  def test_a_batch_without_a_token_is_one_request_and_drops_missing_pages
    stub_request(:get, /#{Regexp.escape(API)}.*prop=revisions/).to_return(
      body: JSON.generate("query" => { "pages" => {
                            "1" => { "pageid" => 1, "ns" => 0, "title" => "A", "revisions" => revision(11, "a") },
                            "-1" => { "ns" => 0, "title" => "Gone", "missing" => "" }
                          } })
    )
    pages = Nabu::Adapters::RuWikisource.new(delay: 0).send(:revisions_payload, %w[A Gone])
    assert_equal(%w[A], pages.map { |page| page["title"] })
    assert_requested(:get, /prop=revisions/, times: 1)
  end

  def test_every_family_member_reads_its_batches_through_the_continued_read
    members = ObjectSpace.each_object(Class).select { |klass| klass < Nabu::Adapters::SlavicWikisourceHtml }
    refute_empty members
    members.each do |klass|
      assert_equal Nabu::Adapters::SlavicWikisourceHtml, klass.instance_method(:revisions_payload).owner,
                   "#{klass} reads its revisions batches by a read of its own"
    end
  end
end
