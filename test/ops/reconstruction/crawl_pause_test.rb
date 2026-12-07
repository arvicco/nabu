# frozen_string_literal: true

require "test_helper"
require "stringio"
require "nabu/ops/reconstruction/crawl_pause"

# A live crawl is paused for the length of its own source's copy, then
# resumed — under the approval its run had. Fake live/stop/start seams; the
# events list is the order of record.
class ReconstructionCrawlPauseTest < Minitest::Test
  CrawlPause = Nabu::Ops::Reconstruction::CrawlPause

  def setup
    @events = []
    @running = { "e-rara" => { approval: "20261129-crawl-e-rara" } }
    @out = StringIO.new
  end

  # The fake crawl ends at once when stopped, unless told to linger.
  def pause(linger: false)
    CrawlPause.new(
      live: ->(slug) { @running[slug] },
      stop: lambda do |slug|
        @events << [:stop, slug]
        @running.delete(slug) unless linger
        :stopped
      end,
      start: lambda do |slug, approval|
        @events << [:start, slug, approval]
        @running[slug] = { approval: approval }
      end,
      out: @out, wait: 3, sleeper: ->(_) { @events << [:wait] }
    )
  end

  def test_a_live_crawl_is_stopped_before_its_copy_and_resumed_after_under_its_approval
    value = pause.around("e-rara") do
      @events << [:copy, @running.key?("e-rara")]
      :copied
    end

    assert_equal :copied, value
    assert_equal [[:stop, "e-rara"], [:copy, false], [:start, "e-rara", "20261129-crawl-e-rara"]], @events
    assert_match(/pausing the live crawl of e-rara.*resumed the crawl of e-rara under approval/m, @out.string)
  end

  def test_a_failed_copy_still_resumes_the_crawl
    error = assert_raises(Nabu::Error) do
      pause.around("e-rara") do
        @events << [:copy]
        raise Nabu::Error, "rsync failed"
      end
    end

    assert_equal "rsync failed", error.message
    assert_equal [[:stop, "e-rara"], [:copy], [:start, "e-rara", "20261129-crawl-e-rara"]], @events
  end

  def test_a_source_with_no_live_crawl_is_copied_untouched
    pause.around("wellcome") { @events << [:copy] }
    pause.around(nil) { @events << [:copy] }

    assert_equal [[:copy], [:copy]], @events
  end

  def test_a_crawl_that_does_not_end_within_the_wait_is_not_copied
    error = assert_raises(CrawlPause::Error) { pause(linger: true).around("e-rara") { @events << [:copy] } }

    assert_match(/e-rara: its live crawl did not end within 3s of the stop request — not copied/, error.message)
    assert_match(%r{restart its crawl with bin/nabu runs start crawl e-rara}, error.message)
    refute_includes @events, [:copy]
    assert_equal 3, @events.count([:wait])
  end

  def test_a_resume_the_crawl_refuses_is_reported_with_the_restart_command
    refusing = CrawlPause.new(live: ->(slug) { @running.delete(slug) }, stop: ->(_) {},
                              start: ->(_, _) { raise Nabu::Error, "approval spent" }, out: @out, wait: 1,
                              sleeper: ->(_) {})
    refusing.around("e-rara") { :copied }

    assert_match(/could NOT resume the crawl of e-rara: approval spent — restart it with: /, @out.string)
    assert_match(%r{restart it with: bin/nabu runs start crawl e-rara}, @out.string)
  end
end
