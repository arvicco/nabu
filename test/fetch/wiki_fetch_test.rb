# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::WikiFetch (P29-3): the MediaWiki api.php category crawl — member
# map + revid-driven page batches, under the ZipFetch retention phases.
# All HTTP is WebMock-stubbed; response shapes are the ones api.php 1.38
# actually served in the 2026-07-18 probes.
class WikiFetchTest < Minitest::Test
  API = "https://wiki.test/api.php"

  def http
    Faraday.new
  end

  def build(dir, categories: ["Inscription"], delay: 0)
    Nabu::WikiFetch.new(
      api_url: API, categories: categories, dir: dir,
      attic_dir: File.join(dir, ".attic"), http: http, delay: delay
    )
  end

  def stub_members(pages, category: "Inscription", continued: nil)
    body = { "query" => { "pages" => pages } }
    body["continue"] = continued if continued
    stub_request(:get, API)
      .with(query: hash_including("generator" => "categorymembers", "gcmtitle" => "Category:#{category}"))
      .to_return(status: 200, body: JSON.generate(body), headers: { "Content-Type" => "application/json" })
  end

  def member(pageid, title, revid)
    [pageid.to_s, { "pageid" => pageid, "ns" => 0, "title" => title, "lastrevid" => revid }]
  end

  def stub_content(pages)
    stub_request(:get, API)
      .with(query: hash_including("prop" => "revisions"))
      .to_return(status: 200, body: JSON.generate({ "query" => { "pages" => pages } }),
                 headers: { "Content-Type" => "application/json" })
  end

  def content_page(pageid, title, revid, wikitext)
    [pageid.to_s, {
      "pageid" => pageid, "ns" => 0, "title" => title,
      "revisions" => [{ "revid" => revid, "timestamp" => "2026-07-18T12:00:00Z",
                        "slots" => { "main" => { "*" => wikitext } } }]
    }]
  end

  # --- fresh crawl ----------------------------------------------------------

  def test_fresh_crawl_writes_map_pages_and_state
    Dir.mktmpdir do |dir|
      stub_members([member(1, "AO·1.1", 11), member(2, "Bozen / Bolzano", 22)].to_h)
      stub_content([content_page(1, "AO·1.1", 11, "{{inscription\n|reading=ap\n}}"),
                    content_page(2, "Bozen / Bolzano", 22, "{{site\n|sigla=BZ\n}}")].to_h)

      result = Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"],
                                     dir: dir, attic_dir: File.join(dir, ".attic"),
                                     http: http, delay: 0)

      assert_equal 2, result.fetched
      assert_equal 0, result.cached
      assert_equal 2, result.member_count

      map = JSON.parse(File.read(File.join(dir, "map", "Inscription.json")))
      assert_equal "Inscription", map["category"]
      assert_equal(["AO·1.1", "Bozen / Bolzano"], map["members"].map { |m| m["title"] })

      page = JSON.parse(File.read(File.join(dir, "pages", "Inscription", "AO%C2%B71.1.json")))
      assert_equal "AO·1.1", page["title"]
      assert_equal 11, page["revid"]
      assert_equal "{{inscription\n|reading=ap\n}}", page["wikitext"]

      assert File.file?(File.join(dir, "pages", "Inscription", "Bozen%20%2F%20Bolzano.json")),
             "the slash-bearing title percent-encodes into a clean filename"
      state = JSON.parse(File.read(File.join(dir, Nabu::WikiFetch::STATE_FILE)))
      assert_equal result.sha, state["sha256"]
      assert_equal API, state["url"]
    end
  end

  def test_member_pagination_follows_gcmcontinue
    Dir.mktmpdir do |dir|
      first = { "query" => { "pages" => [member(1, "A", 11)].to_h },
                "continue" => { "gcmcontinue" => "tok", "continue" => "gcmcontinue||" } }
      second = { "query" => { "pages" => [member(2, "B", 22)].to_h } }
      stub_request(:get, API)
        .with(query: hash_including("generator" => "categorymembers"))
        .to_return({ status: 200, body: JSON.generate(first) },
                   { status: 200, body: JSON.generate(second) })
      stub_content([content_page(1, "A", 11, "a"), content_page(2, "B", 22, "b")].to_h)

      fetch = build(dir)
      fetch.prepare!
      assert_equal 2, fetch.member_count
      assert_requested :get, API, query: hash_including("gcmcontinue" => "tok"), times: 1
    end
  end

  # --- the API's continuation on a batch read -------------------------------

  CONTINUATION = File.expand_path("../fixtures/wiki-fetch/continuation", __dir__)

  def continuation_pair
    %w[batch-1 batch-2].map { |name| JSON.parse(File.read(File.join(CONTINUATION, "#{name}.json"))) }
  end

  # The real tr.wikisource pair: the first answer holds both revisions and
  # one page's category; the second, asked with the whole `continue`
  # object, holds the other page's category. The merged answer holds
  # everything once, and the second request carried the marker back.
  def test_continued_query_follows_the_apis_continuation_to_the_end
    first, second = continuation_pair
    asked = []
    payload = Nabu::WikiFetch.continued_query("action" => "query", "titles" => "x") do |params|
      asked << params
      asked.size == 1 ? first : second
    end
    pages = payload.dig("query", "pages")
    assert_equal %w[5093 5338], pages.keys.sort
    assert_equal({ "5093" => 176_222, "5338" => 102_344 },
                 pages.transform_values { |page| page.dig("revisions", 0, "revid") })
    assert_equal(["Kategori:Anlam ayrımı sayfaları"], pages["5338"]["categories"].map { |c| c["title"] })
    assert_equal(["Kategori:Orhun Abideleri"], pages["5093"]["categories"].map { |c| c["title"] })
    assert_equal 2, asked.size
    assert_equal({ "action" => "query", "titles" => "x", "clcontinue" => "5338|Anlam_ayrımı_sayfaları",
                   "continue" => "||revisions" }, asked.last)
  end

  def test_continued_query_keeps_the_normalization_rows_of_every_answer
    answers = [
      { "continue" => { "rvcontinue" => "2|22", "continue" => "||" },
        "query" => { "normalized" => [{ "from" => "a", "to" => "A" }],
                     "pages" => { "1" => { "pageid" => 1, "title" => "A" } } } },
      { "query" => { "normalized" => [{ "from" => "a", "to" => "A" }],
                     "pages" => { "1" => { "pageid" => 1, "title" => "A", "revisions" => [{ "revid" => 22 }] } } } }
    ]
    payload = Nabu::WikiFetch.continued_query({}) { |_params| answers.shift }
    assert_equal [{ "from" => "a", "to" => "A" }], payload.dig("query", "normalized")
    assert_equal 22, payload.dig("query", "pages", "1", "revisions", 0, "revid")
  end

  def test_a_continuation_the_api_repeats_raises_instead_of_looping
    looping = { "continue" => { "rvcontinue" => "1|1", "continue" => "||" }, "query" => { "pages" => {} } }
    error = assert_raises(Nabu::FetchError) { Nabu::WikiFetch.continued_query({}) { |_params| looping } }
    assert_match(/continuation/, error.message)
  end

  # A content batch past the API's result-size cap comes back with its
  # later pages revision-less and an rvcontinue token: every page is
  # still written.
  def test_a_content_batch_follows_rvcontinue
    Dir.mktmpdir do |dir|
      stub_members([member(1, "A", 11), member(2, "B", 22)].to_h)
      first = { "continue" => { "rvcontinue" => "2|22", "continue" => "||" },
                "query" => { "pages" => [content_page(1, "A", 11, "a"),
                                         ["2", { "pageid" => 2, "ns" => 0, "title" => "B" }]].to_h } }
      second = { "query" => { "pages" => [["1", { "pageid" => 1, "ns" => 0, "title" => "A" }],
                                          content_page(2, "B", 22, "b")].to_h } }
      stub_request(:get, API)
        .with(query: hash_including("prop" => "revisions"))
        .to_return({ status: 200, body: JSON.generate(first) }, { status: 200, body: JSON.generate(second) })

      result = Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                                     attic_dir: File.join(dir, ".attic"), http: http, delay: 0)
      assert_equal 2, result.fetched
      assert File.file?(File.join(dir, "pages", "Inscription", "B.json"))
      assert_requested :get, API, query: hash_including("rvcontinue" => "2|22"), times: 1
    end
  end

  # --- revid-driven change detection ---------------------------------------

  def test_unchanged_pages_are_not_refetched
    Dir.mktmpdir do |dir|
      stub_members([member(1, "A", 11)].to_h)
      stub_content([content_page(1, "A", 11, "body")].to_h)
      Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                            attic_dir: File.join(dir, ".attic"), http: http, delay: 0)

      result = Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                                     attic_dir: File.join(dir, ".attic"), http: http, delay: 0)
      assert_equal 0, result.fetched
      assert_equal 1, result.cached
      assert_requested :get, API, query: hash_including("prop" => "revisions"), times: 1
    end
  end

  def test_a_bumped_revid_refetches_the_page
    Dir.mktmpdir do |dir|
      stub_members([member(1, "A", 11)].to_h)
      stub_content([content_page(1, "A", 11, "old")].to_h)
      Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                            attic_dir: File.join(dir, ".attic"), http: http, delay: 0)

      stub_members([member(1, "A", 12)].to_h)
      stub_content([content_page(1, "A", 12, "new")].to_h)
      result = Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                                     attic_dir: File.join(dir, ".attic"), http: http, delay: 0)
      assert_equal 1, result.fetched
      assert_equal "new", JSON.parse(File.read(File.join(dir, "pages", "Inscription", "A.json")))["wikitext"]
    end
  end

  # --- retention ------------------------------------------------------------

  def test_vanished_members_are_atticked_before_deletion
    Dir.mktmpdir do |dir|
      stub_members([member(1, "A", 11), member(2, "B", 22)].to_h)
      stub_content([content_page(1, "A", 11, "a-body"), content_page(2, "B", 22, "b-body")].to_h)
      Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                            attic_dir: File.join(dir, ".attic"), http: http, delay: 0)

      stub_members([member(1, "A", 11)].to_h)
      result = Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                                     attic_dir: File.join(dir, ".attic"), http: http, delay: 0)

      assert_equal ["pages/Inscription/B.json"], result.atticked
      refute File.exist?(File.join(dir, "pages", "Inscription", "B.json"))
      atticked = File.join(dir, ".attic", "pages", "Inscription", "B.json")
      assert_equal "b-body", JSON.parse(File.read(atticked))["wikitext"]
      manifest = JSON.parse(File.read(File.join(dir, ".attic", Nabu::GitFetch::ATTIC_MANIFEST)))
      assert_equal result.sha, manifest["pages/Inscription/B.json"]
    end
  end

  def test_guard_abort_leaves_the_tree_untouched
    Dir.mktmpdir do |dir|
      stub_members([member(1, "A", 11), member(2, "B", 22)].to_h)
      stub_content([content_page(1, "A", 11, "a"), content_page(2, "B", 22, "b")].to_h)
      Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                            attic_dir: File.join(dir, ".attic"), http: http, delay: 0)

      stub_members([member(1, "A", 11)].to_h)
      assert_raises(Nabu::SyncAborted) do
        Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                              attic_dir: File.join(dir, ".attic"), http: http, delay: 0,
                              guard: lambda { |doomed|
                                raise Nabu::SyncAborted.new(existing_count: 2, would_withdraw_count: doomed.size,
                                                            threshold: 0.2)
                              })
      end
      assert File.file?(File.join(dir, "pages", "Inscription", "B.json")),
             "an aborted sync must leave the doomed page in place"
      refute Dir.exist?(File.join(dir, ".attic")), "no attic writes before the guard passes"
    end
  end

  # --- failure honesty ------------------------------------------------------

  # A title the platform cannot name a file after (Windows refuses PRN,
  # LPT2 …; here a directory stands where the file must go): no stray .tmp or
  # half-written page is left, and the failure is this class's Error,
  # naming the title, so the adapter reports a fetch failure. Pages written
  # before it stay — the crawl's resumable cache, each one whole.
  def test_a_page_the_platform_cannot_name_leaves_no_partial_file
    Dir.mktmpdir do |dir|
      stub_members([member(1, "AO·1.1", 11), member(2, "PRN", 22)].to_h)
      stub_content([content_page(1, "AO·1.1", 11, "{{inscription\n|reading=ap\n}}"),
                    content_page(2, "PRN", 22, "{{inscription\n|reading=x\n}}")].to_h)
      # A directory where the page file must go: the platform refuses the
      # write's final rename, as Windows refuses the name itself.
      FileUtils.mkdir_p(File.join(dir, "pages", "Inscription", "PRN.json", "held"))

      error = assert_raises(Nabu::WikiFetch::Error) do
        Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                              attic_dir: File.join(dir, ".attic"), http: http, delay: 0)
      end
      assert_includes error.message, "PRN"
      assert_empty Dir.glob("**/*.tmp", base: dir)
      held = Dir.glob("pages/**/*.json", base: dir).map { |rel| File.join(dir, rel) }
      held.select { |path| File.file?(path) }.each { |path| JSON.parse(File.read(path)) }
    end
  end

  # --- long titles (the 255-byte file-name limit) ----------------------------

  # 30 Manchu letters percent-escape to 9 bytes each: past the limit.
  MANCHU_LONG = ("ᠮᠠᠨᠵᡠ" * 6).freeze

  # A title whose escaped name would pass the limit gets a hashed name
  # (new files only: a name that fits keeps the held layout), found again
  # by the next crawl and read back to its title from the envelope.
  def test_a_title_too_long_to_escape_gets_a_hashed_name_and_reads_back
    Dir.mktmpdir do |dir|
      stub_members([member(1, "AO·1.1", 11), member(2, MANCHU_LONG, 22)].to_h)
      stub_content([content_page(1, "AO·1.1", 11, "a"), content_page(2, MANCHU_LONG, 22, "b")].to_h)
      result = Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                                     attic_dir: File.join(dir, ".attic"), http: http, delay: 0)
      assert_equal 2, result.fetched

      names = Dir.children(File.join(dir, "pages", "Inscription")).sort
      assert_includes names, "AO%C2%B71.1.json", "a title that fits keeps its escaped name"
      hashed = names.find { |name| name.start_with?(Nabu::WikiFetch::HASHED_MARK) }
      assert_equal "#{Nabu::WikiFetch.encode_title(MANCHU_LONG)}.json", hashed
      assert_operator hashed.bytesize, :<, 100
      path = File.join(dir, "pages", "Inscription", hashed)
      assert_equal MANCHU_LONG, Nabu::WikiFetch.title_of(path)
      assert_equal "AO·1.1", Nabu::WikiFetch.title_of(File.join(dir, "pages", "Inscription", "AO%C2%B71.1.json"))

      again = Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                                    attic_dir: File.join(dir, ".attic"), http: http, delay: 0)
      assert_equal [0, 2], [again.fetched, again.cached], "the hashed page is found again, never refetched"
    end
  end

  def test_titles_that_fit_keep_the_held_layout
    assert_equal "Bozen%20%2F%20Bolzano", Nabu::WikiFetch.encode_title("Bozen / Bolzano")
    fits = "x" * Nabu::WikiFetch::MAX_ENCODED_BYTES
    assert_equal fits, Nabu::WikiFetch.encode_title(fits)
    assert Nabu::WikiFetch.encode_title("#{fits}x").start_with?(Nabu::WikiFetch::HASHED_MARK)
  end

  def test_api_error_payloads_raise
    Dir.mktmpdir do |dir|
      stub_request(:get, API)
        .with(query: hash_including("generator" => "categorymembers"))
        .to_return(status: 200, body: JSON.generate({ "error" => { "code" => "readapidenied" } }))
      assert_raises(Nabu::WikiFetch::Error) { build(dir).prepare! }
    end
  end

  def test_http_failures_raise
    Dir.mktmpdir do |dir|
      stub_request(:get, API)
        .with(query: hash_including("generator" => "categorymembers"))
        .to_return(status: 503)
      assert_raises(Nabu::WikiFetch::Error) { build(dir).prepare! }
    end
  end

  def test_requests_carry_the_nabu_user_agent
    Dir.mktmpdir do |dir|
      stub_members([member(1, "A", 11)].to_h)
      stub_content([content_page(1, "A", 11, "a")].to_h)
      Nabu::WikiFetch.sync!(api_url: API, categories: ["Inscription"], dir: dir,
                            attic_dir: File.join(dir, ".attic"), http: http, delay: 0)
      assert_requested :get, API, query: hash_including("generator" => "categorymembers"),
                                  headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT }, times: 1
    end
  end
end
