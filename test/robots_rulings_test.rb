# frozen_string_literal: true

require_relative "test_helper"
require "yaml"

# The host declarations of config/robots_rulings.yml, read through the
# robots gate against each host's real robots file (test/fixtures/robots/).
# A deposited file or a documented API on a host that exists to serve it is
# in bounds, each host declared once with its reason and date; every path
# a declaration does not name stays under the host's robots file, and a
# Wikimedia wiki or a site that disallows everything is never declared.
class RobotsRulingsTest < Minitest::Test
  FIXTURES = File.expand_path("fixtures/robots", __dir__)
  AGENT = { "User-Agent" => "nabu/test" }.freeze

  # host → its robots file as read on the date in the fixtures' README.
  ROBOTS = {
    "github.com" => "github-robots.txt",
    "www.clarin.si" => "clarin-si-robots.txt",
    "clarino.uib.no" => "clarino-robots.txt",
    "zenodo.org" => "zenodo-robots.txt",
    "www.fdr.uni-hamburg.de" => "fdr-hamburg-robots.txt",
    "gitlab.rlp.net" => "gitlab-rlp-robots.txt",
    "downloads.sourceforge.net" => "sourceforge-downloads-robots.txt",
    "or.wikisource.org" => "or-wikisource-robots.txt",
    "www.runesdb.de" => "runesdb-robots.txt"
  }.freeze

  def setup
    WebMock.reset!
    Nabu::RedirectFollow.sleeper = ->(_seconds) {}
    ROBOTS.each do |host, file|
      stub_request(:get, "https://#{host}/robots.txt")
        .to_return(status: 200, body: File.read(File.join(FIXTURES, file), encoding: "UTF-8"))
    end
  end

  def teardown
    Nabu::RedirectFollow.sleeper = nil
  end

  def shipped = Nabu::RobotsGate::HostRuling.load

  # GETs +url+ under the shipped declarations; the notes the run printed.
  def fetch(url)
    stub_request(:get, url).to_return(status: 200, body: "ok")
    notes = []
    Nabu::RobotsGate.during(slug: "a-source", say: ->(line) { notes << line }, sleeper: ->(_) {}) do
      response, = Nabu::RedirectFollow.get(url, http: Nabu::ZipFetch.default_http, error: Nabu::FetchError,
                                                headers: AGENT)
      assert_equal "ok", response.body
    end
    notes
  end

  def assert_declared(url, host:, line:)
    notes = fetch(url)
    assert_equal 1, notes.size, notes.inspect
    assert_match(/\Arobots: #{Regexp.escape(host)} disallows .* \(line #{line}: /, notes.first)
    assert_match(/read under the ruling of 2026-12-30 recorded for #{Regexp.escape(host)}: /, notes.first)
  end

  def assert_refused(url)
    stub = stub_request(:get, url)
    assert_raises(Nabu::RobotsGate::Refused) do
      Nabu::RobotsGate.during(slug: "a-source", sleeper: ->(_) {}) do
        Nabu::RedirectFollow.get(url, http: Nabu::ZipFetch.default_http, error: Nabu::FetchError, headers: AGENT)
      end
    end
    assert_not_requested stub
  end

  # --- the suite guard ----------------------------------------------------

  def test_every_declaration_carries_host_paths_reason_and_date
    entries = YAML.safe_load_file(Nabu::RobotsGate::HostRuling::PATH, permitted_classes: [Date])
    refute_empty entries
    entries.each do |entry|
      assert_equal %w[date host paths reason], entry.keys.sort, entry.inspect
      assert_kind_of String, entry["date"], "#{entry['host']}: the date is quoted, \"YYYY-MM-DD\""
    end
    rulings = shipped
    assert_equal entries.size, rulings.size
    rulings.each do |ruling|
      refute_empty ruling.paths, ruling.host
      ruling.paths.each { |path| assert path.start_with?("/"), "#{ruling.host}: #{path}" }
      assert_operator ruling.reason.length, :>=, 40, "#{ruling.host}: the reason says why the host is in bounds"
      assert_match(/\A\d{4}-\d{2}-\d{2}\z/, ruling.date)
    end
  end

  def test_each_host_is_declared_once
    hosts = shipped.map(&:host)
    assert_equal hosts.uniq, hosts
  end

  def test_every_declared_host_has_its_robots_file_in_the_fixtures
    assert_empty shipped.map(&:host) - ROBOTS.keys, "each declaration is worded from the host's own robots file"
  end

  def test_no_wikimedia_host_is_declared
    wikimedia = /(\A|\.)(wikipedia|wikisource|wiktionary|wikimedia|wikidata|wikibooks|wikiquote|wikinews|
                 wikiversity|wikivoyage|mediawiki)\.org\z/x
    assert_empty shipped.map(&:host).grep(wikimedia), "Wikimedia's robots file is kept to the letter"
  end

  # --- one test per declaration kind --------------------------------------

  def test_a_release_download_on_github_is_in_bounds
    assert_declared("https://github.com/latin-dict/Bailly2020/releases/download/v1.0/Bailly2020-stardict.zip",
                    host: "github.com", line: 841)
  end

  def test_a_raw_download_on_github_is_in_bounds
    assert_declared("https://github.com/antonkarl/icecorpus/raw/master/release/icepahc-v2024.03.zip",
                    host: "github.com", line: 649)
  end

  def test_a_github_path_no_declaration_names_stays_refused
    assert_refused("https://github.com/someone/else/releases/download/v1/x.zip")
    assert_refused("https://github.com/latin-dict/Bailly2020/archive/main.zip")
  end

  def test_a_deposited_file_in_a_clarin_repository_is_in_bounds
    assert_declared("https://www.clarin.si/repository/xmlui/bitstream/handle/11356/1501/x.zip",
                    host: "www.clarin.si", line: 9)
    assert_refused("https://www.clarin.si/repository/xmlui/discover?query=x")
  end

  def test_a_documented_api_on_a_disallow_everything_repository_host_is_in_bounds
    assert_declared("https://clarino.uib.no/korpuskel-api/rest?command=get-session", host: "clarino.uib.no", line: 8)
    assert_declared("https://clarino.uib.no/iness/rest?command=get-session", host: "clarino.uib.no", line: 8)
    assert_refused("https://clarino.uib.no/menota/catalogue/menota")
  end

  def test_a_records_api_is_in_bounds
    assert_declared("https://zenodo.org/api/records/3634973", host: "zenodo.org", line: 3)
    assert_refused("https://zenodo.org/search?q=x")
  end

  def test_a_file_api_of_an_invenio_repository_is_in_bounds
    assert_declared("https://www.fdr.uni-hamburg.de/api/files/86fcdc86-4b70-4226-8401-1c9e0a570b1d/nganasan-1.0-lite.zip",
                    host: "www.fdr.uni-hamburg.de", line: 224)
    assert_refused("https://www.fdr.uni-hamburg.de/api/records?q=x")
  end

  def test_a_project_archive_on_gitlab_is_in_bounds
    assert_declared("https://gitlab.rlp.net/adwmainz/digicademy/sbw/csv-data-dump/-/archive/main/" \
                    "csv-data-dump-main.zip?path=data/xml/letters", host: "gitlab.rlp.net", line: 65)
    assert_refused("https://gitlab.rlp.net/other/project/-/archive/main/x.zip")
  end

  def test_a_download_on_sourceforges_download_host_is_in_bounds
    assert_declared("https://downloads.sourceforge.net/project/marcion/1.8/marcion-1.8.3-2-src%2Bdata.tar.bz2",
                    host: "downloads.sourceforge.net", line: 26)
  end

  def test_wikimedia_and_a_disallow_everything_site_stay_refused
    assert_refused("https://or.wikisource.org/w/api.php?action=query&titles=X")
    assert_refused("https://www.runesdb.de/runes/fundorte")
  end
end
