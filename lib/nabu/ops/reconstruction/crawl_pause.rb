# frozen_string_literal: true

require_relative "../../errors"

module Nabu
  module Ops
    module Reconstruction
      # A LIVE crawl during a box-transfer copy is PAUSED for the length of
      # its own source's copy, then resumed: stopped through the crawl's own
      # stop (its flag, its clean end between requests), the tree copied and
      # checked exactly against the paused tree (Transfer), then started
      # again — under the approval its run had, if any. The other sources'
      # copies never wait on it, and a crawl of a source not being copied
      # is never touched.
      #
      # The copy is attempted only once the crawl has ended (its runner's
      # pid file gone — a crawl that ends by loading what it fetched keeps
      # its process for the load, which only reads the tree). A crawl that
      # does not end within the wait is not copied: a moving tree cannot be
      # checked exactly. A failed copy still resumes the crawl, and then
      # the failure is raised.
      class CrawlPause
        class Error < Nabu::Error; end

        # const: seconds to wait for a paused crawl to end (one request at
        # the slowest declared pace, with room)
        WAIT = 900
        POLL = 1.0

        # live: slug → nil when no crawl of it runs here, else its run as
        # { approval: id or nil }. stop: slug → the crawl's own stop
        # (LongRuns::Control#stop_crawl). start: (slug, approval id or nil)
        # → the crawl's own start (LongRuns::Control#start_crawl); a
        # Nabu::Error from it is reported, never raised. sleeper: seconds →
        # the wait between polls.
        def initialize(live:, stop:, start:, out: $stdout, wait: WAIT, sleeper: ->(seconds) { sleep(seconds) })
          @live = live
          @stop = stop
          @start = start
          @out = out
          @wait = wait
          @sleeper = sleeper
        end

        # Yield (the copy) with +slug+'s live crawl paused; returns the
        # block's value. No live crawl: just yields.
        def around(slug)
          run = slug && @live.call(slug)
          return yield if run.nil?

          @out.puts("  pausing the live crawl of #{slug} for the length of its copy")
          @stop.call(slug)
          unless ended?(slug)
            raise Error, "#{slug}: its live crawl did not end within #{@wait.round}s of the stop request — not " \
                         "copied (a moving tree cannot be checked exactly); it ends after its current request: " \
                         "copy #{slug} again then, and restart its crawl with bin/nabu runs start crawl #{slug}"
          end

          begin
            yield
          ensure
            resume(slug, run[:approval])
          end
        end

        private

        def ended?(slug)
          polls = (@wait / POLL).ceil
          polls.times do
            return true if @live.call(slug).nil?

            @sleeper.call(POLL)
          end
          @live.call(slug).nil?
        end

        def resume(slug, approval)
          @start.call(slug, approval)
          @out.puts("  resumed the crawl of #{slug}#{" under approval #{approval}" if approval}")
        rescue Nabu::Error => e
          @out.puts("  could NOT resume the crawl of #{slug}: #{e.message} — restart it with: " \
                    "bin/nabu runs start crawl #{slug}")
        end
      end
    end
  end
end
