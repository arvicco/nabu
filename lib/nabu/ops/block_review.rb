# frozen_string_literal: true

require "json"

require_relative "../errors"
require_relative "../paced_crawl"
require_relative "trickle"

module Nabu
  module Ops
    # The BLOCK REVIEW (`nabu runs blocks`, architecture §19 "The block
    # rule"): the past crawl slices this box's own evidence proves were
    # whole-site blocks — written before the engine handed a block's
    # refusals back — and the refusals they left in the ledger, which a
    # crawl never asks again.
    #
    # A slice is a finding when it is labelled upstream-refusing AND its
    # held-id re-probe was refused (the engine's own wholesale-block test)
    # AND its report does not say the refusals were handed back. The
    # evidence is read from two places: the trickle log
    # (local/trickle/<slug>.log — every SLICE block the runner wrote, the
    # report indented under it) and each lane's persisted last slice (the
    # crawl ledger's last_slice — the only record a sync or rail step
    # keeps). A sync's earlier slice reports went to its terminal only and
    # cannot be read back. The two name the same slice by its frontier span
    # and are listed once.
    #
    # What the slice left ledgered is measured, not assumed: the ledgered
    # ids in the span its frontier crossed (Engine#ledgered_span — the
    # census and the ledger, no held?, no request). A zero-yield slice
    # asked exactly the selectable ids of that span, so the span's ledgered
    # count equals the refusals the report states; when it holds more (ids
    # ledgered there before the slice) the finding is listed UNPROVEN.
    #
    # It only reads: nothing is written and nothing is asked upstream.
    # Handing a proven block's refusals back is a separate, deliberate
    # release (PacedCrawl::Release on the lane), never this review's.
    class BlockReview
      class Unknown < Nabu::Error; end

      # One past slice. +ledgered+: {class => ids in cone order} still
      # ledgered in the span (nil when the span cannot be resolved — a
      # frontier id no longer in the census). +refused+: the refusals the
      # report states. +reprobe+: {id:, status:, http_status:}.
      Finding = Data.define(:slug, :lane, :at, :evidence, :attempted, :ok, :refused, :reprobe, :frontier,
                            :ledgered) do
        def ledgered_count = ledgered ? ledgered.values.sum(&:size) : 0

        # The span's ledgered ids are exactly the slice's refusals.
        def proven? = !ledgered.nil? && ledgered_count == refused && refused.positive?

        def to_json_h
          { "slug" => slug, "lane" => lane, "at" => at, "evidence" => evidence, "attempted" => attempted,
            "ok" => ok, "refused" => refused, "reprobe" => reprobe.transform_keys(&:to_s),
            "frontier" => frontier.transform_keys(&:to_s), "ledgered" => ledgered, "proven" => proven? }
        end
      end

      SLICE_RE = %r{\A(\S+) SLICE (\S+)/(\S+) #\d+ \[upstream-refusing\]}
      TALLY_RE = %r{slice \+(\d+) ok of (\d+)/\d+ asked \(([^)]*)\)}
      FRONTIER_RE = /: frontier (\S+) → (.+?) \(advanced/
      REPROBE_RE = /: re-probe of held (\S+): (\w+)(?: HTTP (\d+))? — /
      HANDED_BACK_RE = /refusal\(s\) handed back/
      END_OF_CONE = "end of cone"

      def initialize(registry:, canonical_dir:, local_dir:)
        @registry = registry
        @canonical_dir = canonical_dir
        @local_dir = local_dir
      end

      # Every finding (one source's with +slug+), by source then time.
      def findings(slug = nil)
        entries = paced_entries
        if slug
          entries = entries.select { |entry| entry.slug == slug }
          raise Unknown, "#{slug} is no paced-crawl source" if entries.empty?
        end
        entries.flat_map { |entry| source_findings(entry) }
      end

      # The text form: a head line, then each finding in two lines.
      def self.render(findings)
        return "no past slice on this box is proven a whole-site block — nothing to hand back" if findings.empty?

        proven = findings.count(&:proven?)
        lines = ["#{proven} past slice(s) proven a whole-site block, #{findings.size - proven} unproven — read " \
                 "only; handing refusals back is a separate, deliberate release"]
        findings.each { |finding| lines.concat(finding_lines(finding)) }
        lines.join("\n")
      end

      def self.finding_lines(finding)
        probe = finding.reprobe
        evidence = [probe[:status], probe[:http_status] && "HTTP #{probe[:http_status]}"].compact.join(" ")
        source = finding.evidence == "log" ? "trickle log" : "crawl ledger's last slice"
        head = "#{finding.slug}/#{finding.lane} #{finding.at} (#{source}): #{finding.attempted} asked, " \
               "+#{finding.ok} ok, #{finding.refused} refused; re-probe of held #{probe[:id]} refused (#{evidence})"
        [head, "  #{span_text(finding)}"]
      end

      def self.span_text(finding)
        span = "#{finding.frontier[:before]} → #{finding.frontier[:after] || END_OF_CONE}"
        return "UNPROVEN: the span #{span} is not in the census any more" if finding.ledgered.nil?

        classes = finding.ledgered.map { |klass, ids| "#{klass} #{ids.size} (#{ids.first}…#{ids.last})" }.join(", ")
        text = "still ledgered in #{span}: #{finding.ledgered_count}#{" — #{classes}" unless classes.empty?}"
        return text if finding.proven?

        "#{text} — UNPROVEN: the span holds #{finding.ledgered_count} ledgered id(s) but the slice refused " \
          "#{finding.refused}"
      end
      private_class_method :finding_lines, :span_text

      private

      def paced_entries
        @registry.each_source.select do |entry|
          entry.adapter_class.method_defined?(:paced_crawls)
        rescue Nabu::ValidationError
          false
        end
      end

      def source_findings(entry)
        engines = entry.build_adapter.paced_crawls(File.join(@canonical_dir, entry.slug))
        found = log_slices(entry.slug) + ledger_slices(entry.slug, engines)
        found = found.uniq { |slice| [slice[:lane], slice[:frontier]] }
        found.filter_map do |slice|
          engine = engines[slice[:lane]] or next
          Finding.new(slug: entry.slug, ledgered: engine.ledgered_span(slice[:frontier][:before],
                                                                       slice[:frontier][:after]),
                      **slice)
        end
      end

      # Every upstream-refusing SLICE block in the source's trickle log
      # whose re-probe was refused and whose refusals were not handed back.
      def log_slices(slug)
        path = Trickle::Paths.for(local_dir: @local_dir, slug: slug).log
        return [] unless File.file?(path)

        blocks(File.read(path, encoding: Encoding::UTF_8).scrub("").lines(chomp: true)).filter_map do |head, body|
          log_slice(head, body)
        end
      end

      # [SLICE line match, its indented report lines] per upstream-refusing slice.
      def blocks(lines)
        lines.each_with_index.filter_map do |line, index|
          head = line.match(SLICE_RE) or next
          body = lines.drop(index + 1).take_while { |text| text.start_with?(" ") }
          [head, body]
        end
      end

      def log_slice(head, body)
        text = body.join("\n")
        return nil if text.match?(HANDED_BACK_RE)

        tally = text.match(TALLY_RE)
        frontier = text.match(FRONTIER_RE)
        probe = text.match(REPROBE_RE)
        return nil unless tally && frontier && probe && probe[2] != "ok"

        { lane: head[3], at: head[1], evidence: "log", attempted: tally[2].to_i, ok: tally[1].to_i,
          refused: tally[3].scan(/\+(\d+)/).flatten.sum(&:to_i),
          reprobe: { id: probe[1], status: probe[2], http_status: probe[3]&.to_i },
          frontier: { before: frontier[1], after: frontier[2] == END_OF_CONE ? nil : frontier[2] } }
      end

      # Each lane's persisted last slice, when it is such a block.
      def ledger_slices(_slug, engines)
        engines.filter_map do |lane, engine|
          slice = engine.last_slice
          next unless slice.is_a?(Hash) && slice["classification"] == "upstream_refusing"
          next if slice["handed_back"].to_i.positive?

          probe = slice["reprobe"]
          next unless probe.is_a?(Hash) && probe["status"].to_s != "ok"

          { lane: lane.to_s, at: slice["at"], evidence: "ledger", attempted: slice["attempted"].to_i,
            ok: slice["ok"].to_i, refused: slice["refused"].to_h.values.sum(&:to_i),
            reprobe: { id: probe["id"], status: probe["status"].to_s, http_status: probe["http_status"] },
            frontier: { before: slice.dig("frontier", "before"), after: slice.dig("frontier", "after") } }
        end
      end
    end
  end
end
