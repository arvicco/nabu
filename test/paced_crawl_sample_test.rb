# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The wider sample before a long read is asked (PacedCrawl::Sample): every
# twentieth listed item not yet held — at most CAP, spread over the whole
# list — asked through the lane's real fetch_one at its own delay, the
# bodies it stores parsed by the adapter, and every stop reported: an item
# not served, a refusal, a body the parser cannot read.
class PacedCrawlSampleTest < Minitest::Test
  PC = Nabu::PacedCrawl
  S = Nabu::PacedCrawl::Sample

  LANE = PC::Spec.new(
    name: "texts", ledger_file: ".texts.json", classes: { denied: "denied", empty: "empty" }, delay: 5, slice: 500,
    schedule: PC::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 3)
  )

  # A paced source over +dir+: ids "001".."NNN"; fetch_one stores
  # texts/<id>.txt holding "text <id>" unless +answers+ says otherwise
  # (:unserved raises an HTTP 500, :denied answers a refusal, :forbidden
  # raises a 403, :bad stores a body the parser refuses).
  class Source
    attr_reader :asked, :slept

    def initialize(count, answers: {})
      @ids = (1..count).map { |n| format("%03d", n) }
      @answers = answers
      @asked = []
      @slept = []
    end

    def path(dir, id) = File.join(dir, "texts", "#{id}.txt")

    def paced_crawls(dir, progress: nil)
      { "texts" => PC::Engine.new(spec: LANE, dir: dir, progress: progress, universe: -> { @ids },
                                  held: ->(id) { File.file?(path(dir, id)) },
                                  sleeper: ->(seconds) { @slept << seconds },
                                  fetch_one: ->(id) { fetch!(dir, id) }) }
    end

    def fetch!(dir, id)
      @asked << id
      case @answers[id]
      when :unserved then raise Nabu::FetchError, "HTTP 500 for https://up.example/#{id}"
      when :forbidden then raise Nabu::FetchError, "HTTP 403 for https://up.example/#{id}"
      when :denied then PC::Outcome.from_body(:denied, http_status: 404, body: "Not Found")
      else
        FileUtils.mkdir_p(File.dirname(path(dir, id)))
        File.write(path(dir, id), @answers[id] == :bad ? "&yogh; unknown" : "text #{id}")
        PC::Outcome.from_body(:ok, http_status: 200, body: "")
      end
    end

    def discover(dir)
      Dir.glob(File.join(dir, "texts", "*.txt")).map do |file|
        Nabu::DocumentRef.new(source_id: "texts", id: "urn:nabu:texts:#{File.basename(file, '.txt')}", path: file,
                              metadata: {})
      end
    end

    def parse(ref)
      body = File.read(ref.path)
      raise Nabu::ParseError, "#{ref.id}: unknown character name &yogh;" if body.include?("&yogh;")

      body
    end
  end

  def test_every_twentieth_listed_item_is_picked_spread_and_capped
    ids = (1..484).map(&:to_s)
    picked = S.pick(ids)
    assert_equal 24, picked.size, "every twentieth of 484"
    assert_equal %w[20 40 60], picked.first(3)
    big = S.pick((1..10_000).map(&:to_s))
    assert_equal S::CAP, big.size, "a long list is capped, the stride widened"
    assert_equal "250", big.first, "…spread over the whole list"
    assert_equal ["4"], S.pick((1..7).map(&:to_s)), "a list shorter than the stride gives its middle item"
    assert_empty S.pick([])
  end

  def test_a_sample_asks_through_the_lane_parses_the_bodies_and_reports_the_stops
    source = Source.new(100, answers: { "040" => :unserved, "060" => :bad, "080" => :denied })
    Dir.mktmpdir do |dir|
      result = S.new(adapter: source, workdir: dir).run!
      assert_equal %w[020 040 040 060 080 100], source.asked, "every twentieth; the unservable one asked once more"
      assert_equal [100, 5, 3, 2], [result.listed, result.asked, result.served, result.parsed]
      assert_equal ["040", "080", "urn:nabu:texts:060"], result.stops.map(&:id), "what was asked, then what was read"
      line = result.line
      assert_match(/\Aevery 20th of 100 listed not yet held: 5 asked, 3 served, 2 parsed; 3 stop\(s\): /, line)
      assert_includes line, "040 not served (HTTP 500)"
      assert_includes line, "urn:nabu:texts:060 unknown character name &yogh;"
      assert_includes line, "080 denied (HTTP 404)"
      assert_equal [5.0] * 5, source.slept, "paced at the lane's own delay"
      refute File.exist?(File.join(dir, LANE.ledger_file)), "a sample ledgers nothing"
      assert File.file?(source.path(dir, "020")), "a served body is kept: the read will not ask it again"
    end
  end

  def test_a_clean_sample_says_so
    Dir.mktmpdir do |dir|
      result = S.new(adapter: Source.new(60), workdir: dir).run!
      assert_empty result.stops
      assert_equal "every 20th of 60 listed not yet held: 3 asked, 3 served, 3 parsed; nothing stopped", result.line
    end
  end

  # A source whose list is not held (and that has no crawl-list hook to
  # seed it) lists nothing: the sample says the list is not held, never
  # "nothing stopped" — a pass that read nothing is no clean sample.
  def test_a_sample_over_a_list_not_held_says_so
    Dir.mktmpdir do |dir|
      result = S.new(adapter: Source.new(0), workdir: dir).run!
      assert_equal 0, result.asked
      assert_equal "the list is not held (1 lane(s) list nothing): nothing asked, nothing sampled", result.line
    end
  end

  # Every listed item already held is a finished list, not a missing one.
  def test_a_sample_over_a_list_all_held_says_nothing_is_left
    source = Source.new(3)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "texts"))
      %w[001 002 003].each { |id| File.write(source.path(dir, id), "held") }
      result = S.new(adapter: source, workdir: dir).run!
      assert_equal "every 20th of 0 listed not yet held: 0 asked, 0 served, 0 parsed; nothing left to sample",
                   result.line
    end
  end

  # A source whose list only its fetch reads (the crawl-list hook): the
  # sample seeds the list first, as a crawl start would, and the seeding
  # request's body is parsed with the rest.
  class SeededSource < Source
    attr_reader :seeded

    def initialize(count, **)
      super
      @all = @ids
      @ids = []
    end

    def ensure_crawl_census!(dir, progress: nil)
      return nil unless @ids.empty?

      @seeded = true
      @ids = @all
      fetch!(dir, @all.first)
      progress&.call("list: #{@ids.size} item(s)\n")
      "list: #{@ids.size} item(s)"
    end
  end

  def test_a_sample_seeds_a_list_not_yet_held_before_it_picks
    source = SeededSource.new(40)
    Dir.mktmpdir do |dir|
      result = S.new(adapter: source, workdir: dir).run!
      assert source.seeded, "the list is fetched first, as a crawl start fetches it"
      assert_equal %w[001 021], source.asked, "the seeding request, then the twentieth of those not yet held"
      assert_equal [39, 1, 1, 2], [result.listed, result.asked, result.served, result.parsed],
                   "the seeding request's body is read with the sample's"
    end
  end

  # A source whose document is many listed items (a manuscript of pages):
  # discover yields only complete documents, so a sample's items would
  # never be built. Its sample_refs hook names the documents the fresh
  # files belong to, and the sample builds them through the full parse —
  # passages, not only lines — reporting what stops there.
  class BookSource < Source
    attr_reader :built

    def discover(_dir) = []

    def sample_refs(dir, fresh)
      @built = fresh.map { |path| File.basename(path, ".txt") }.sort
      [Nabu::DocumentRef.new(source_id: "texts", id: "urn:nabu:texts:book", path: File.join(dir, "texts"),
                             metadata: {})]
    end

    def parse(ref)
      Dir.glob(File.join(ref.path, "*.txt")).each do |file|
        raise Nabu::ParseError, "#{ref.id}: #{File.basename(file)}: 256 out of char range" if
          File.read(file).include?("&yogh;")
      end
      :book
    end
  end

  def test_a_sample_builds_the_documents_its_items_belong_to
    source = BookSource.new(60, answers: { "040" => :bad })
    Dir.mktmpdir do |dir|
      result = S.new(adapter: source, workdir: dir).run!
      assert_equal %w[020 040 060], source.built, "every fresh file reaches the hook"
      assert_equal 0, result.parsed
      assert_equal ["urn:nabu:texts:book"], result.stops.map(&:id)
      assert_includes result.line, "urn:nabu:texts:book 040.txt: 256 out of char range"
    end
  end

  def test_held_items_are_not_sampled
    source = Source.new(40)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "texts"))
      (1..20).each { |n| File.write(source.path(dir, format("%03d", n)), "held") }
      S.new(adapter: source, workdir: dir).run!
      assert_equal ["040"], source.asked, "the twentieth of the twenty not yet held"
    end
  end

  def test_a_refusal_ends_the_sample_and_is_its_last_stop
    source = Source.new(100, answers: { "040" => :forbidden })
    Dir.mktmpdir do |dir|
      result = S.new(adapter: source, workdir: dir).run!
      assert_equal %w[020 040], source.asked, "nothing is asked after a refusal"
      assert_match(/sample ended: HTTP 403 for/, result.line)
      assert_equal 1, result.parsed
    end
  end
end
