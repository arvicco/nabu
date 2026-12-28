# frozen_string_literal: true

require_relative "test_helper"

# The robots check of the shared fetch layer (Nabu::RobotsGate): every
# request RedirectFollow sends while a fetch runs is checked against its
# host's robots file, read once per host per run. Wikimedia's real file is
# the fixture; WebMock answers every request.
class RobotsGateTest < Minitest::Test
  ROBOTS = File.read(File.expand_path("fixtures/robots/or-wikisource-robots.txt", __dir__), encoding: "UTF-8")
  HOST = "https://or.wikisource.org"
  AGENT = { "User-Agent" => "nabu/test" }.freeze

  def setup
    WebMock.reset!
    Nabu::RedirectFollow.sleeper = ->(_seconds) {}
    @robots = stub_request(:get, "#{HOST}/robots.txt").to_return(status: 200, body: ROBOTS)
  end

  def teardown
    Nabu::RedirectFollow.sleeper = nil
  end

  def http = Nabu::ZipFetch.default_http

  def get(url) = Nabu::RedirectFollow.get(url, http: http, error: Nabu::FetchError, headers: AGENT)

  def gated(ruling: nil, notes: [], &)
    Nabu::RobotsGate.during(slug: "or-wikisource", ruling: ruling, say: ->(line) { notes << line }, &)
  end

  def test_the_api_is_refused_before_any_request_to_it
    api = stub_request(:get, %r{\A#{HOST}/w/api\.php})
    error = assert_raises(Nabu::RobotsGate::Refused) do
      gated { get("#{HOST}/w/api.php?action=query&format=json&titles=X") }
    end
    assert_kind_of Nabu::FetchError, error
    assert_equal "the robots file of or.wikisource.org disallows /w/api.php for all agents " \
                 "(line 149: \"Disallow: /w/\"), so or-wikisource's fetch stops before requesting it; " \
                 "no robots_ruling is recorded for or-wikisource", error.message
    assert_not_requested api
  end

  def test_the_allowed_paths_go_out_and_the_file_is_read_once_per_host
    %w[/wiki/Title?action=raw /w/load.php? /api/rest_v1/?doc].each do |path|
      stub_request(:get, "#{HOST}#{path}").to_return(status: 200, body: "ok")
    end
    gated do
      %w[/wiki/Title?action=raw /w/load.php? /api/rest_v1/?doc].each do |path|
        response, = get("#{HOST}#{path}")
        assert_equal "ok", response.body
      end
    end
    assert_requested @robots, times: 1
    assert_requested :get, "#{HOST}/robots.txt", headers: AGENT
  end

  def test_each_run_reads_the_file_afresh
    stub_request(:get, "#{HOST}/wiki/A").to_return(status: 200, body: "ok")
    2.times { gated { get("#{HOST}/wiki/A") } }
    assert_requested @robots, times: 2
  end

  def test_no_gate_open_checks_nothing
    stub_request(:get, "#{HOST}/w/api.php?action=query").to_return(status: 200, body: "{}")
    get("#{HOST}/w/api.php?action=query")
    assert_not_requested @robots
  end

  def test_a_recorded_ruling_lets_the_path_through_with_one_note
    ruling = Nabu::RobotsGate::Ruling.new(reason: "the site's API policy", date: "2027-01-02")
    api = stub_request(:get, %r{\A#{HOST}/w/api\.php}).to_return(status: 200, body: "{}")
    notes = []
    gated(ruling: ruling, notes: notes) do
      get("#{HOST}/w/api.php?action=query&titles=A")
      get("#{HOST}/w/api.php?action=query&titles=B")
    end
    assert_requested api, times: 2
    assert_equal ["robots: or.wikisource.org disallows /w/api.php (line 149: \"Disallow: /w/\"); read under " \
                  "the ruling of 2027-01-02 recorded for or-wikisource: the site's API policy\n"], notes
  end

  def test_a_missing_file_disallows_nothing
    stub_request(:get, "https://example.org/robots.txt").to_return(status: 404)
    stub_request(:get, "https://example.org/w/api.php").to_return(status: 200, body: "{}")
    gated { get("https://example.org/w/api.php") }
    assert_requested :get, "https://example.org/w/api.php"
  end

  def test_an_unreadable_file_stops_the_fetch
    stub_request(:get, "https://example.org/robots.txt").to_return(status: 503)
    page = stub_request(:get, "https://example.org/texts/1")
    error = assert_raises(Nabu::RobotsGate::Refused) { gated { get("https://example.org/texts/1") } }
    assert_match(/\Athe robots file of example\.org could not be read \(HTTP 503 .*\), so or-wikisource's fetch stops/,
                 error.message)
    assert_not_requested page
  end

  def test_a_redirect_into_a_disallowed_path_is_refused_at_the_hop
    stub_request(:get, "https://example.org/robots.txt").to_return(status: 404)
    stub_request(:get, "https://example.org/go").to_return(status: 302,
                                                           headers: { "Location" => "#{HOST}/w/index.php?x=1" })
    target = stub_request(:get, %r{\A#{HOST}/w/index\.php})
    assert_raises(Nabu::RobotsGate::Refused) { gated { get("https://example.org/go") } }
    assert_not_requested target
  end

  def test_the_refusal_is_no_unserved_item_for_the_paced_engine
    error = Nabu::RobotsGate::Refused.new("the robots file of x disallows /w/api.php for all agents")
    assert_nil Nabu::PacedCrawl.unservable_status(error), "a refusal stops a paced read, never skips an item"
  end
end
