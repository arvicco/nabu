# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "json"
require "nabu/ops/block_review"

# The block review (Nabu::Ops::BlockReview, `nabu runs blocks`): the past
# slices the evidence on this box proves were whole-site blocks — a slice
# labelled upstream-refusing whose held-id re-probe was refused, written
# before the engine handed such refusals back — and the refusals they left
# in the ledger. It only reads: the trickle logs, the crawl ledgers' last
# slices, each lane's census; nothing is written and nothing is asked.
class BlockReviewTest < Minitest::Test
  PC = Nabu::PacedCrawl
  B = Nabu::Ops::BlockReview

  IDS = (1..12).map { |n| format("p%02d", n) }.freeze

  # One lane "pages" over IDS; its engine never asks upstream or held?.
  class PagedAdapter
    LANE = PC::Spec.new(name: "pages", ledger_file: ".pages.json", classes: { denied: "denied", empty: "empty" },
                        delay: 1, slice: 3,
                        schedule: PC::Schedule.new(cadence: :per_phase, slices_per_phase: 3, stop_after_zero_slices: 3))

    def paced_crawls(workdir, progress: nil)
      { "pages" => PC::Engine.new(spec: LANE, dir: workdir, progress: progress, universe: -> { IDS },
                                  held: ->(_) { raise "the review never asks held?" },
                                  fetch_one: ->(_) { raise "the review never asks upstream" }) }
    end
  end

  # Not a paced source.
  class PlainAdapter
    NAME = "plain"
  end

  def setup
    @root = Dir.mktmpdir("block-review")
    @canonical = File.join(@root, "canonical")
    @local = File.join(@root, "local")
  end

  def teardown = FileUtils.rm_rf(@root)

  def registry
    entries = [%w[alpha PagedAdapter], %w[beta PagedAdapter], %w[plain PlainAdapter]].map do |slug, klass|
      Nabu::SourceRegistry::Entry.new(slug: slug, adapter_class_name: "BlockReviewTest::#{klass}", wired: true,
                                      sync_policy: "manual")
    end
    Nabu::SourceRegistry.new(entries)
  end

  def review = B.new(registry: registry, canonical_dir: @canonical, local_dir: @local)

  def ledger(slug, doc)
    dir = File.join(@canonical, slug)
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, ".pages.json"), JSON.generate(doc))
  end

  def log(slug, text)
    dir = File.join(@local, "trickle")
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "#{slug}.log"), text)
  end

  # A trickle-log slice block in the engine's own words (the runner's SLICE
  # line, the report indented under it).
  def blocked_slice(at:, from:, to:, asked:, reprobe: "denied HTTP 403", verdict: nil)
    verdict ||= "ZERO-YIELD SLICE [upstream-refusing]: #{asked}/#{asked} asked refused (HTTP 403 ×#{asked}, " \
                "uniform) AND the held-id re-probe was refused — upstream is refusing wholesale, not per id; stop " \
                "the chain"
    word = if reprobe.start_with?("ok")
             "upstream alive (the refusals are per id, not a block)"
           else
             "upstream refuses a known-good id (a wholesale block)"
           end
    <<~LOG
      #{at} SLICE alpha/pages #4 [upstream-refusing]: +0 held, held 2, remaining 7 (#{asked} asked, 4 request(s) in 4.0s)
        pages: #{verdict}
        pages: slice +0 ok of #{asked}/3 asked (denied +#{asked}, empty +0); 0 stuck on timeout
        pages: census 12 = held 2 + ledgered 3 (+#{asked}) [denied 3, empty 0] + remaining 7 — reconciles
        pages: frontier #{from} → #{to} (advanced 3 of 12 position(s))
        pages: refusal samples: #{from} denied HTTP 403 "blocked"
        pages: re-probe of held p02: #{reprobe} — #{word}
        pages: 4 request(s) in 4.0s (1.00 s/request); ~3 slice(s) of 3 to the end of the cone
    LOG
  end

  def test_a_log_proven_block_lists_the_refusals_it_left_ledgered
    ledger("alpha", "denied" => %w[p03 p04 p05], "empty" => [])
    log("alpha", "2026-12-07T21:00:00Z START alpha/pages (pid 1): held 2, remaining 10\n" \
                 "#{blocked_slice(at: '2026-12-07T21:05:00Z', from: 'p03', to: 'p06', asked: 3)}" \
                 "2026-12-07T21:05:01Z STOP alpha: 1 consecutive zero-yield slice(s)\n")

    findings = review.findings
    assert_equal 1, findings.size
    found = findings.first
    assert_equal %w[alpha pages 2026-12-07T21:05:00Z log], found.to_h.values_at(:slug, :lane, :at, :evidence)
    assert_equal({ "denied" => %w[p03 p04 p05] }, found.ledgered)
    assert_equal 3, found.refused
    assert_equal ["p02", "denied", 403], found.reprobe.values_at(:id, :status, :http_status)
    assert_predicate found, :proven?
    text = B.render(findings)
    assert_match(/\A1 past slice\(s\) proven a whole-site block/, text)
    assert_match(%r{alpha/pages 2026-12-07T21:05:00Z \(trickle log\): 3 asked, \+0 ok, 3 refused; }, text)
    assert_match(/; re-probe of held p02 refused \(denied HTTP 403\)$/, text)
    assert_match(/still ledgered in p03 → p06: 3 — denied 3 \(p03…p05\)/, text)
  end

  def test_a_block_found_by_the_last_slice_alone_is_listed_once
    slice = { "at" => "2026-12-07T21:05:00Z", "classification" => "upstream_refusing", "ok" => 0, "attempted" => 3,
              "refused" => { "denied" => 3, "empty" => 0 },
              "frontier" => { "before" => "p03", "after" => "p06" },
              "reprobe" => { "id" => "p02", "status" => "denied", "http_status" => 403 } }
    ledger("alpha", "denied" => %w[p03 p04 p05], "empty" => [], "last_slice" => slice)
    found = review.findings
    assert_equal([%w[alpha ledger]], found.map { |each| [each.slug, each.evidence] })

    log("alpha", blocked_slice(at: "2026-12-07T21:05:01Z", from: "p03", to: "p06", asked: 3))
    assert_equal([%w[alpha log]], review.findings.map { |each| [each.slug, each.evidence] },
                 "the log and the last slice name the same span: one finding")
  end

  def test_a_slice_whose_re_probe_answered_or_whose_refusals_went_back_is_not_listed
    ledger("alpha", "denied" => %w[p03 p04 p05], "empty" => [])
    log("alpha", blocked_slice(at: "2026-12-07T21:05:00Z", from: "p03", to: "p06", asked: 3, reprobe: "ok HTTP 200"))
    assert_empty review.findings, "the re-probe answered: per-page refusals, not a block"

    handed = "ZERO-YIELD SLICE [upstream-refusing]: 3/3 asked refused (HTTP 403 ×3, uniform) AND the held-id " \
             "re-probe was refused — upstream is refusing wholesale, not per id; 3 refusal(s) handed back " \
             "(unledgered — the next slice asks those pages again); stop the chain"
    log("alpha", blocked_slice(at: "2026-12-07T21:05:00Z", from: "p03", to: "p06", asked: 3, verdict: handed))
    assert_empty review.findings, "the engine already handed this block's refusals back"
    assert_match(/\Ano past slice on this box is proven a whole-site block — nothing to hand back/,
                 B.render([]))
  end

  def test_a_span_holding_more_than_the_slice_refused_is_listed_unproven
    ledger("alpha", "denied" => %w[p03 p04 p05 p06], "empty" => [])
    log("alpha", blocked_slice(at: "2026-12-07T21:05:00Z", from: "p03", to: "p07", asked: 3))
    found = review.findings.first
    refute_predicate found, :proven?
    assert_match(/UNPROVEN: the span holds 4 ledgered id\(s\) but the slice refused 3/, B.render([found]))
  end

  def test_one_slug_and_the_json_shape
    ledger("alpha", "denied" => %w[p03 p04 p05], "empty" => [])
    log("alpha", blocked_slice(at: "2026-12-07T21:05:00Z", from: "p03", to: "p06", asked: 3))
    assert_empty review.findings("beta")
    json = review.findings("alpha").map(&:to_json_h)
    keys = %w[slug lane at evidence attempted ok refused reprobe frontier ledgered proven]
    assert_equal keys.sort, json.first.keys.sort
    assert_raises(B::Unknown) { review.findings("plain") }
  end

  def test_the_review_writes_nothing
    ledger("alpha", "denied" => %w[p03 p04 p05], "empty" => [])
    log("alpha", blocked_slice(at: "2026-12-07T21:05:00Z", from: "p03", to: "p06", asked: 3))
    before = Dir.glob("#{@root}/**/*", File::FNM_DOTMATCH).sort.to_h { |path| [path, File.file?(path) && File.read(path)] }
    review.findings
    after = Dir.glob("#{@root}/**/*", File::FNM_DOTMATCH).sort.to_h { |path| [path, File.file?(path) && File.read(path)] }
    assert_equal before, after
  end
end
