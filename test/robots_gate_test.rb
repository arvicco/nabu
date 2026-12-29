# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"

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
    assert_equal "robots: or-wikisource's fetch stops before requesting https://or.wikisource.org/w/api.php: " \
                 "the robots file of or.wikisource.org disallows the path /w/api.php for all agents " \
                 "(line 149: \"Disallow: /w/\"); declare `robots_ruling:` in " \
                 "config/sources/or-wikisource.yml with a reason and a date to record a ruling " \
                 "(or one for the host in config/robots_rulings.yml)", error.message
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

  # --- Crawl-delay --------------------------------------------------------

  ZENODO = "https://zenodo.org"

  def fixture(name) = File.read(File.expand_path("fixtures/robots/#{name}", __dir__), encoding: "UTF-8")

  # A gate on a hand clock: +sleeps+ collects every hold, and a hold moves
  # the clock on by its length.
  def paced(sleeps:, notes: [], clock: [0.0], &)
    Nabu::RobotsGate.during(slug: "zen", say: ->(line) { notes << line },
                            sleeper: lambda { |seconds|
                              sleeps << seconds
                              clock[0] += seconds
                            },
                            clock: -> { clock[0] }, &)
  end

  def test_the_hosts_crawl_delay_is_held_between_two_requests
    stub_request(:get, "#{ZENODO}/robots.txt").to_return(status: 200, body: fixture("zenodo-robots.txt"))
    files = stub_request(:get, %r{\A#{ZENODO}/api/records/1/files/}).to_return(status: 200, body: "zip")
    sleeps = []
    paced(sleeps: sleeps) do
      get("#{ZENODO}/api/records/1/files/a.zip/content")
      get("#{ZENODO}/api/records/1/files/b.zip/content")
      get("#{ZENODO}/api/records/1/files/c.zip/content")
    end
    assert_requested files, times: 3
    assert_equal [10.0, 10.0], sleeps, "the first request goes at once, each later one 10 s after the last"
  end

  def test_an_adapters_own_longer_pace_needs_no_further_hold
    stub_request(:get, "#{ZENODO}/robots.txt").to_return(status: 200, body: fixture("zenodo-robots.txt"))
    stub_request(:get, %r{\A#{ZENODO}/api/records/1/files/}).to_return(status: 200, body: "zip")
    sleeps = []
    clock = [0.0]
    paced(sleeps: sleeps, clock: clock) do
      get("#{ZENODO}/api/records/1/files/a.zip/content")
      clock[0] += 4.0 # the adapter's own pause, shorter than the host's
      get("#{ZENODO}/api/records/1/files/b.zip/content")
      clock[0] += 12.0 # longer than the host's
      get("#{ZENODO}/api/records/1/files/c.zip/content")
    end
    assert_equal [6.0], sleeps
  end

  def test_the_delay_is_kept_per_host
    stub_request(:get, "#{ZENODO}/robots.txt").to_return(status: 200, body: fixture("zenodo-robots.txt"))
    stub_request(:get, "https://www.clarin.si/robots.txt").to_return(status: 200,
                                                                     body: fixture("clarin-si-robots.txt"))
    stub_request(:get, %r{\A#{ZENODO}/api/records/}).to_return(status: 200, body: "zip")
    stub_request(:get, %r{\Ahttps://www\.clarin\.si/repository/xmlui/handle/}).to_return(status: 200, body: "page")
    sleeps = []
    paced(sleeps: sleeps) do
      get("#{ZENODO}/api/records/1/files/a.zip/content")
      get("https://www.clarin.si/repository/xmlui/handle/11356/1441")
      get("https://www.clarin.si/repository/xmlui/handle/11356/1442")
    end
    assert_equal [5.0], sleeps, "clarin.si's 5 s, and nothing between two hosts"
  end

  def test_a_crawl_delay_over_the_cap_is_held_at_the_cap_and_said_once
    stub_request(:get, "https://example.org/robots.txt")
      .to_return(status: 200, body: "User-agent: *\nCrawl-delay: 300\nDisallow: /private/\n")
    stub_request(:get, %r{\Ahttps://example\.org/texts/}).to_return(status: 200, body: "ok")
    sleeps = []
    notes = []
    paced(sleeps: sleeps, notes: notes) { 3.times { |n| get("https://example.org/texts/#{n}") } }
    assert_equal [60.0, 60.0], sleeps
    assert_equal ["robots: example.org asks a Crawl-delay of 300 s; zen's fetch holds 60 s between its " \
                  "requests there (the most the fetch layer honours)\n"], notes
  end

  def test_no_crawl_delay_means_no_hold
    sleeps = []
    stub_request(:get, "#{HOST}/wiki/A").to_return(status: 200, body: "ok")
    Nabu::RobotsGate.during(slug: "w", sleeper: ->(seconds) { sleeps << seconds }) do
      3.times { get("#{HOST}/wiki/A") }
    end
    assert_empty sleeps
  end

  # --- rulings recorded once per host (config/robots_rulings.yml) ---------

  def host_ruling(paths)
    Nabu::RobotsGate::HostRuling.new(host: "or.wikisource.org", paths: paths, reason: "the host's API terms",
                                     date: "2027-01-02")
  end

  def test_a_host_ruling_lets_its_paths_through_with_one_note
    api = stub_request(:get, %r{\A#{HOST}/w/api\.php}).to_return(status: 200, body: "{}")
    notes = []
    Nabu::RobotsGate.during(slug: "or-wikisource", say: ->(line) { notes << line },
                            host_rulings: [host_ruling(["/w/api.php"])]) do
      get("#{HOST}/w/api.php?action=query&titles=A")
      get("#{HOST}/w/api.php?action=query&titles=B")
    end
    assert_requested api, times: 2
    assert_equal ["robots: or.wikisource.org disallows /w/api.php (line 149: \"Disallow: /w/\"); read under " \
                  "the ruling of 2027-01-02 recorded for or.wikisource.org: the host's API terms\n"], notes
  end

  def test_a_host_ruling_covers_only_its_paths
    index = stub_request(:get, %r{\A#{HOST}/w/index\.php})
    assert_raises(Nabu::RobotsGate::Refused) do
      Nabu::RobotsGate.during(slug: "or-wikisource", host_rulings: [host_ruling(["/w/api.php"])]) do
        get("#{HOST}/w/index.php?title=A")
      end
    end
    assert_not_requested index
  end

  def test_the_host_rulings_file_loads_and_validates
    Dir.mktmpdir do |dir|
      path = File.join(dir, "robots_rulings.yml")
      File.write(path, <<~YAML)
        - host: or.wikisource.org
          paths: [/w/api.php]
          reason: the host's API terms
          date: "2027-01-02"
      YAML
      assert_equal [host_ruling(["/w/api.php"])], Nabu::RobotsGate::HostRuling.load(path)
      File.write(path, "- host: or.wikisource.org\n  paths: [/w/]\n  reason: because\n")
      error = assert_raises(Nabu::ValidationError) { Nabu::RobotsGate::HostRuling.load(path) }
      assert_match(/robots_rulings\.yml: each ruling needs a host, its paths, a reason and a "YYYY-MM-DD" date/,
                   error.message)
    end
  end

  def test_the_shipped_host_rulings_file_is_empty
    path = Nabu::RobotsGate::HostRuling::PATH
    assert_equal File.expand_path("../config/robots_rulings.yml", __dir__), path
    assert_path_exists path
    assert_empty Nabu::RobotsGate::HostRuling.load(path), "a host ruling records an owner's ruling; none is given"
  end

  # --- a direct request checked by hand ----------------------------------

  def test_a_direct_request_is_refused_by_the_public_check
    stub_request(:get, "https://www.runesdb.de/robots.txt").to_return(status: 200,
                                                                      body: fixture("runesdb-robots.txt"))
    error = assert_raises(Nabu::RobotsGate::Refused) do
      gated { Nabu::RobotsGate.check!("https://www.runesdb.de/lido/find/1", http: http, headers: AGENT) }
    end
    assert_match(%r{www\.runesdb\.de disallows the path /lido/find/1 for all agents \(line 8: "Disallow: /"\)},
                 error.message)
  end

  # A connection wrapper (a licence-agree dance) hands the gate a plain
  # connection for the robots file itself.
  class Wrapper
    def initialize(inner) = @inner = inner
    def robots_http = @inner
    def get(*) = raise("the wrapper's own dance must not read the robots file")
  end

  def test_a_wrapper_connection_reads_the_robots_file_through_its_plain_connection
    stub_request(:get, "https://example.org/robots.txt").to_return(status: 404)
    gated { Nabu::RobotsGate.check!("https://example.org/a", http: Wrapper.new(http)) }
    assert_requested :get, "https://example.org/robots.txt"
  end
end
