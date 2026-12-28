# frozen_string_literal: true

require_relative "test_helper"

# Every web request a fetcher sends passes the robots check
# (Nabu::RobotsGate). RedirectFollow.get checks each of its hops; a
# request a fetcher sends ITSELF — a Faraday verb on its own connection,
# Net::HTTP, open-uri, a curl or wget shell-out — must call
# RobotsGate.check! earlier in the same method. This static scan of
# lib/nabu/adapters/ and lib/nabu/fetch/ fails on a direct request that
# does neither; the allowlist names the few that are covered another
# way, each with its reason. Git fetches (Nabu::GitFetch) go through
# `git`, not a web request, and are not gated.
class RobotsGateCoverageTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  DIRS = %w[lib/nabu/adapters lib/nabu/fetch].freeze

  # A request sent directly: a verb on a connection-named receiver, or a
  # client the fetch layer does not wrap.
  DIRECT = /
    \b@?\w*(?:http|conn|connection|client|faraday)\w*\.(?:get|post|head|put|patch|delete|run_request)\b
    | \bFaraday\.(?:get|post|head|put|patch|delete)\b
    | \bNet::HTTP\b | \bURI\.open\b | \bOpen3\b | \bIO\.popen\b
    | ["'](?:curl|wget)["']
  /x

  CHECK = "RobotsGate.check!"

  # file => { the call's code fragment => why it needs no check of its own }
  ALLOWED = {
    "lib/nabu/fetch/license_agree_fetch.rb" => {
      "@http.get(url, nil, {})" => "the wrapper's GET of the URL RedirectFollow.get is fetching — " \
                                   "RedirectFollow checked that URL before calling the wrapper"
    }
  }.freeze

  def scan
    DIRS.flat_map { |dir| Dir[File.join(ROOT, dir, "**", "*.rb")] }.sort.flat_map do |path|
      rel = path.delete_prefix("#{ROOT}/")
      method_start = 0
      lines = File.readlines(path, encoding: "UTF-8")
      lines.each_with_index.filter_map do |line, index|
        code = line.sub(/#(?![{]).*/, "")
        method_start = index if code.match?(/^\s*def\s/)
        next unless code.match?(DIRECT)

        checked = lines[method_start...index].any? { |prior| prior.include?(CHECK) }
        [rel, index + 1, line.strip, checked]
      end
    end
  end

  def allowed?(rel, line) = ALLOWED.fetch(rel, {}).keys.any? { |fragment| line.include?(fragment) }

  def test_every_direct_request_passes_the_robots_check
    unchecked = scan.reject { |rel, _, line, checked| checked || allowed?(rel, line) }
    assert_empty unchecked.map { |rel, number, line, _| "#{rel}:#{number}: #{line}" },
                 "a direct web request skips the robots check: call Nabu::RobotsGate.check!(url, http:, " \
                 "headers:) before it in the same method, or send it through Nabu::RedirectFollow.get"
  end

  def test_every_allowlisted_call_still_exists
    hits = scan
    ALLOWED.each do |rel, fragments|
      fragments.each do |fragment, reason|
        refute_empty reason.strip
        assert(hits.any? { |file, _, line, _| file == rel && line.include?(fragment) },
               "#{rel}: the allowlisted call #{fragment.inspect} is gone — drop its entry")
      end
    end
  end

  def test_the_scan_sees_the_known_direct_requests
    files = scan.map(&:first).uniq
    %w[lib/nabu/adapters/runesdb_lido_fetch.rb lib/nabu/fetch/lfs_fetch.rb lib/nabu/fetch/data_go_kr_fetch.rb
       lib/nabu/fetch/elephantine_fetch.rb lib/nabu/adapters/damos.rb lib/nabu/adapters/wiktextract.rb].each do |rel|
      assert_includes files, rel, "the scan no longer sees #{rel}'s direct request"
    end
  end
end
