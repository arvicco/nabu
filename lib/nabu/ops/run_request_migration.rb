# frozen_string_literal: true

require "fileutils"
require "time"
require "yaml"

require_relative "../errors"
require_relative "../eta"
require_relative "run_approvals"
require_relative "run_cards"

module Nabu
  module Ops
    # The ONE conversion of the older run records (architecture §20):
    # every file under local/config/run_approvals/ — format 1 (an
    # approval written before requests existed) or format 2 (numbered
    # requests and approvals) — becomes a format-3 card under
    # local/config/run_requests/, written through the gateway
    # (RunApprovals#import!), and the old folder is removed once every
    # record read was written and validates. No older shape survives:
    # the gateway reads format 3 only, the old number lives on as the
    # card's "earlier number".
    #
    # The outcome of each record comes from its own fields and its run
    # cards (a run's exit status and result line), never a guess:
    #
    #   refused_at / revoked_at          refused / cancelled
    #   closed (spent / released / …)    stopped / withdrawn / cancelled
    #   no answer                        asked (stays asked)
    #   answered, no run, a twin of the  withdrawn (a duplicate never used)
    #   same job approved within 60 s
    #   answered, runs                   the last run: stopped → stopped;
    #                                    exit not 0 → failed; a crawl
    #                                    succeeded only when its last
    #                                    result says every lane exhausted
    #                                    (stopped otherwise); else succeeded
    #
    # KNOWN holds the sixteen records this box carried when the format
    # changed, each with its outcome and the words saying how it ended; a
    # known record whose derived outcome disagrees stops the migration
    # (nothing written). One of them ran outside its request: its end is
    # read from the history ledger's run row (local time there, converted).
    # A record whose runs name a run card that is absent stops it too
    # (the clean-clone guard: the outcome is never guessed).
    #
    # +supplement+: { old number => { what, follows, queue_row, decision,
    # changes } } — fields the old records never carried, supplied at the
    # migration; each lands with a "reconstructed" line saying so.
    class RunRequestMigration
      OLD_DIRNAME = "run_approvals"
      # const: seconds within which a second approval of the same job makes the first an unused duplicate
      TWIN_SECONDS = 60
      # The records this box held when the format changed: old id → the
      # outcome the migration must reach, the words of how it ended, and
      # (one) the ledger run that did the job outside its request.
      KNOWN = {
        "20261208-load-wellcome" => { outcome: "succeeded", note: "5,939,759 passages indexed, exit 0" },
        "20261211-crawl-arak29-bible" => { outcome: "succeeded", note: "every lane exhausted, +896 held" },
        "20261211-crawl-nrich-geumseokmun" => { outcome: "succeeded", note: "every lane exhausted, +6,056 held" },
        "20261212-load-tlhdig" => { outcome: "withdrawn",
                                    note: "a duplicate: the same load was approved again 14 s later (tlhdig-2), " \
                                          "which ran; this one was never used" },
        "20261212-load-tlhdig-2" => { outcome: "succeeded", note: "exit 0, whole-index shadow included" },
        "20261213-load-tlhdig" => { outcome: "cancelled",
                                    note: "revoked by the owner 78 s after approval; never used" },
        "20261213-crawl-hawramani-lexicon" => {
          outcome: "stopped", note: "hours limit spent; run 1 fatal transport error (+46,093), run 2 stopped at the " \
                                    "limit (+8,072)"
        },
        "20261220-crawl-hawramani-lexicon" => { outcome: "succeeded",
                                                note: "every lane exhausted, +16,222 held (70,387 in all)" },
        "20261223-load-oracc" => { outcome: "succeeded", note: "the five tablets restored, exit 0" },
        "20261223-load-lnb-newspapers" => { outcome: "succeeded", note: "1,196,901 passages indexed, exit 0" },
        "20261223-load-mitra-parallel" => { outcome: "succeeded", note: "3,381,310 passages loaded, exit 0" },
        "20261223-load-skvr" => { outcome: nil },
        "20261223-load-erab" => { outcome: nil },
        "20261223-load-giellalt-corpus" => { outcome: nil },
        "20261223-load-ud" => { outcome: "withdrawn", ledger_run: 9912,
                                note: "moot: ran outside the request (`sync ud --parse-only`, ledger run 9912, " \
                                      "%<took>s, %<status>s)" },
        "20261223-load-vnsk" => { outcome: nil }
      }.freeze
      WHY_ASKED = "the loop judged it over the half-hour line (filed before the tool priced requests)"
      NOT_ASKED = "not asked: the owner approved it directly"
      UNRECORDED = "not recorded at filing"

      Result = Data.define(:ok, :lines)

      def self.old_dir(local_dir) = File.join(local_dir, "config", OLD_DIRNAME)

      # +ledger_row+: id → the history ledger's run row (a Hash with
      # :source_slug, :status, :started_at, :finished_at as Times in the
      # box's local zone), nil when absent.
      def initialize(local_dir:, gateway:, supplement: {}, ledger_row: ->(_id) {}, runs_dir: nil)
        @old_dir = self.class.old_dir(local_dir)
        @gateway = gateway
        @supplement = (supplement || {}).to_h { |key, value| [key.to_i, (value || {}).transform_keys(&:to_s)] }
        @ledger_row = ledger_row
        @cards = RunCards.new(dir: runs_dir || RunCards.dir(local_dir), alive: ->(_pid) { false })
      end

      # The migration (+dry_run+: the table of what would be written,
      # nothing written). Never raises on a record: a failure is a Result
      # with ok false and nothing written or removed.
      def run(dry_run: false)
        return nothing_to_migrate unless Dir.exist?(@old_dir)

        records = read_records
        datas = convert(records)
        return Result.new(ok: true, lines: table(records, datas)) if dry_run

        write_and_remove(records, datas)
      rescue Error, RunApprovals::Error, RunApprovals::Refused => e
        Result.new(ok: false, lines: ["requests migrate: #{e.message} — nothing written, nothing removed"])
      end

      private

      def nothing_to_migrate
        cards = @gateway.all
        Result.new(ok: true, lines: ["requests migrate: nothing to migrate (#{cards.size} cards in format " \
                                     "#{RunApprovals::FORMAT})"])
      rescue RunApprovals::Error => e
        Result.new(ok: false, lines: ["requests migrate: #{e.message}"])
      end

      def write_and_remove(records, datas)
        names, register = @gateway.import!(datas)
        valid = @gateway.all.count { |card| names.include?(card.name) }
        left = old_shape_left(names)
        head = "requests migrate: #{records.size} read · #{names.size} written · #{valid} valid · " \
               "#{left} left in the old shape"
        unless records.size == names.size && names.size == valid && left.zero?
          return Result.new(ok: false, lines: [head, "the counts differ — the old folder is kept"])
        end

        Result.new(ok: true, lines: [head, remove_old!(records.size), register])
      end

      # Files under the new folder not in format 3 (the old folder is
      # removed next, so only these could be left).
      def old_shape_left(names)
        Dir.glob(File.join(@gateway.dir, "*.yml")).count do |path|
          next false if File.basename(path) == RunApprovals::GATE_FILE

          data = YAML.safe_load_file(path)
          !(data.is_a?(Hash) && data["format"] == RunApprovals::FORMAT && names.include?(data["name"]))
        rescue Psych::Exception
          true
        end
      end

      def remove_old!(count)
        extras = %w[read.mark .lock].select { |name| File.exist?(File.join(@old_dir, name)) }
        FileUtils.rm_rf(@old_dir)
        "removed #{@old_dir}/ (#{count} records#{extras.map { |name| ", #{name}" }.join})"
      end

      # [[path, data]] in old-number order (format-1 files, unnumbered,
      # after the highest number in approval-date order).
      def read_records
        records = Dir.glob(File.join(@old_dir, "*.yml")).map do |path|
          data = YAML.safe_load_file(path)
          raise Error, "#{File.basename(path)} is not a run record" unless data.is_a?(Hash) && data["id"]

          [path, data]
        rescue Psych::Exception, SystemCallError, IOError => e
          raise Error, "#{File.basename(path)} does not read (#{e.class}: #{e.message.lines.first&.strip})"
        end
        number_unnumbered!(records.map(&:last))
        records.sort_by { |_, data| data["number"] }
      end

      def number_unnumbered!(datas)
        top = datas.filter_map { |data| data["number"]&.to_i }.max || 0
        unnumbered = datas.reject { |data| data["number"] }
        unnumbered.sort_by { |data| [data["approved_at"].to_s, data["id"].to_s] }
                  .each { |data| data["number"] = top += 1 }
      end

      def convert(records)
        taken = []
        datas = records.map(&:last)
        records.map do |_path, data|
          name = fresh_name(base_name(data), taken)
          taken << name
          card(data, name, datas)
        end
      end

      def base_name(data)
        scope = data["scope"].to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
        data["kind"] == "load" ? scope : "#{data['kind']}-#{scope}"
      end

      def fresh_name(base, taken)
        name = base
        serial = 1
        name = "#{base}-#{serial += 1}" while taken.include?(name)
        name
      end

      # -- one record ---------------------------------------------------------------

      def card(data, name, datas)
        extra = @supplement.fetch(data["number"].to_i, {})
        notes = []
        runs = runs_of(data)
        outcome, ended_at, note = ending(data, runs, datas)
        limit = limit_seconds(data)
        { "id" => data["id"], "name" => name, "number" => data["number"].to_i, "kind" => data["kind"],
          "scope" => data["scope"].to_s, "basket" => nil, "what" => what(data, extra, notes),
          "why_asked" => requested?(data) ? WHY_ASKED : NOT_ASKED, "changes" => changes(extra, runs, notes),
          "estimate_seconds" => data["price_seconds"]&.to_f, "basis" => basis(data, extra),
          "limit_seconds" => limit, "limit_reason" => requested?(data) ? "asked by the loop" : "given by the owner",
          "limits" => RunApprovals::Limits.from_h(data["limits"]).extra,
          "on_yes" => RunApprovals.on_yes(data["kind"], data["scope"]),
          "on_no" => RunApprovals.on_no(data["kind"], extra["queue_row"]),
          "follows" => supplied(extra, "follows", notes) || unrecorded("follows", notes),
          "queue_row" => supplied(extra, "queue_row", notes), "decision" => supplied(extra, "decision", notes),
          "asked" => asked(data, notes), "answer" => answer(data, limit),
          "priced" => { "at" => (data["requested_at"] || data["approved_at"]).to_s, "rule_version" => 0,
                        "under_line" => nil },
          "whole" => data["whole"], "runs" => runs.map(&:first), "ended_at" => ended_at&.utc&.iso8601,
          "outcome" => outcome, "outcome_note" => note,
          "used" => outcome && { "seconds" => spent(runs).round(3), "of" => limit },
          "result" => runs.last&.last&.result,
          "reconstructed" => reconstructed(data, notes) }
      end

      def requested?(data) = !data["requested_at"].nil?

      def limit_seconds(data)
        hours = (data["asked"] || data["limits"] || {})["hours"] || data.dig("limits", "hours")
        hours && (hours.to_f * 3600)
      end

      def what(data, extra, notes)
        if extra["what"]
          notes << "what: supplied at migration from the queue row"
          notes << "the loop's line at filing: #{data['why']}" if data["why"]
          return extra["what"].to_s
        end
        return data["why"].to_s if data["why"]

        notes << "what: #{UNRECORDED} — written from the kind and scope; the owner's words are kept in the answer"
        "#{data['kind'] == 'load' ? 'The load' : "The #{data['kind']}"} of #{data['scope']}, approved by the owner"
      end

      def basis(data, extra)
        line = "at filing: #{data['price_note'] || UNRECORDED}"
        extra["what"] && data["why"] ? "#{line}. The loop's line at filing: #{data['why']}" : line
      end

      def supplied(extra, field, notes)
        value = extra[field]
        return nil if value.nil? || value.to_s.strip.empty?

        source = field == "decision" ? "the decision register" : "the queue row"
        notes << "#{field}: supplied at migration from #{source}"
        value
      end

      def unrecorded(field, notes)
        notes << "#{field}: #{UNRECORDED}"
        UNRECORDED
      end

      def changes(extra, runs, notes)
        if extra["changes"]
          notes << "changes: supplied at migration from the queue row"
          notes << "changes.disk_bytes: not recorded at filing (priced at the first re-price)"
          return extra["changes"].transform_keys(&:to_s)
        end
        found = changes_from(runs.filter_map { |_, card| card&.result })
        if found.empty?
          notes << "changes: #{UNRECORDED}"
          return { "note" => UNRECORDED }
        end
        notes << "changes: read from the run cards' result lines"
        found
      end

      def changes_from(results)
        found = {}
        indexed = results.filter_map { |line| line[/indexed (\d+) passages/, 1]&.to_i }
        found["passages"] = indexed.sum unless indexed.empty?
        held = results.filter_map { |line| line[/([+-]\d+) held/, 1]&.to_i }
        found["held"] = held.sum unless held.empty?
        found
      end

      def asked(data, notes)
        if requested?(data)
          origin = data["origin"] || {}
          return { "by" => origin["by"] || "loop", "terminal" => origin["terminal"], "at" => data["requested_at"].to_s }
        end

        notes << "asked: not asked — approved directly by the owner with `runs approve`; whether at a terminal was " \
                 "not recorded"
        { "by" => "owner", "terminal" => nil, "at" => data["approved_at"].to_s }
      end

      def answer(data, limit)
        old = data["answer"] || {}
        if data["approved_at"]
          verb = requested?(data) ? "yes" : "approve"
          given = data.dig("limits", "hours")&.then { |hours| (hours.to_f * 3600).round }
          given = nil if given == limit&.round
          result = { "verb" => verb, "by" => old["by"] || "owner", "terminal" => old["terminal"],
                     "at" => data["approved_at"].to_s, "words" => data["words"], "limit_given" => given }
          if data["revoked_at"]
            result["cancelled"] = { "verb" => "no", "by" => "owner", "terminal" => nil,
                                    "at" => data["revoked_at"].to_s, "words" => "runs revoke" }
          end
          return result
        end
        return nil unless data["refused_at"]

        { "verb" => "no", "by" => old["by"] || "owner", "terminal" => old["terminal"],
          "at" => data["refused_at"].to_s, "words" => data["words"], "limit_given" => nil }
      end

      def reconstructed(data, notes)
        notes << "standing: the approval stood beyond its job; requests no longer stand" if data["standing"]
        notes << "priced: at filing, before the tool priced requests (rule version 0)"
        notes << "migrated from format #{data['format'] || 1} (#{data['id']}.yml)"
        notes
      end

      # [[entry Hash, RunCards::Card or nil]] — the clean-clone guard
      # refuses a run whose card is absent.
      def runs_of(data)
        Array(data["runs"]).map do |raw|
          card = @cards.find(raw["id"])
          unless card&.id == raw["id"]
            raise Error, "#{data['id']}: its run #{raw['id']} has no run card under #{@cards.dir} — the migration " \
                         "refuses rather than guess its outcome"
          end

          [raw.slice(*%w[id pid started_at allotted start_size spent_seconds spent_bytes passages ended_at ending])
              .merge("card" => card.id, "log" => card.log), card]
        end
      end

      def spent(runs) = runs.sum(0.0) { |raw, _| raw["spent_seconds"].to_f }

      # [outcome or nil, ended_at Time or nil, note or nil]: the rule,
      # then the known table's check.
      def ending(data, runs, datas)
        outcome, at, note = rule(data, runs, datas)
        known = KNOWN[data["id"]]
        return [outcome, at, note] if known.nil?
        return moot(data, known) if known[:ledger_run]

        if known[:outcome] != outcome
          raise Error, "#{data['id']}: its records read #{outcome || 'asked'}, the table says " \
                       "#{known[:outcome] || 'asked'} — refusing to guess"
        end
        [outcome, at, known[:note] || note]
      end

      def rule(data, runs, datas)
        return ["refused", time(data["refused_at"]), "refused by the owner"] if data["refused_at"]
        return ["cancelled", time(data["revoked_at"]), "revoked by the owner; never used"] if
          data["revoked_at"] && runs.empty?
        return ["cancelled", time(data["revoked_at"]), "revoked by the owner"] if data["revoked_at"]
        return closed(data, runs) if data["closed_at"]
        return [nil, nil, nil] unless data["approved_at"]
        return idle(data, datas) if runs.empty?

        from_runs(data, runs)
      end

      def closed(data, runs)
        at = time(data["closed_at"])
        case data["closed_reason"]
        when "cancelled" then ["cancelled", at, data["closed_note"]]
        when "released" then ["withdrawn", at, data["closed_note"]]
        when "spent" then ["stopped", at, data["closed_note"]]
        else
          outcome, = from_runs(data, runs)
          [outcome || "withdrawn", at, data["closed_note"]]
        end
      end

      # An answered record that never ran: an unused duplicate when the
      # same job was approved again within TWIN_SECONDS; else answered.
      def idle(data, datas)
        approved = time(data["approved_at"])
        twin = datas.find do |other|
          other["id"] != data["id"] && other["kind"] == data["kind"] && other["scope"] == data["scope"] &&
            other["approved_at"] && (time(other["approved_at"]) - approved).between?(0, TWIN_SECONDS)
        end
        return [nil, nil, nil] unless twin

        ["withdrawn", time(twin["approved_at"]),
         "a duplicate: the same job was approved again #{(time(twin['approved_at']) - approved).round} s later " \
         "(#{twin['id']}), which ran; this one was never used"]
      end

      def from_runs(data, runs)
        raw, card = runs.max_by { |entry, _| entry["started_at"].to_s }
        return [nil, nil, nil] if raw["ended_at"].nil?

        at = time(raw["ended_at"])
        tail = card.result.to_s.split(" — ").last.to_s
        return ["stopped", at, "stopped: #{tail}"] if raw["ending"] == "stopped"
        return ["failed", at, "failed: #{tail}"] unless card.exit_status.to_i.zero?
        if data["kind"] == "crawl" && !card.result.to_s.include?("every lane exhausted")
          return ["stopped", at, "ended short of every lane exhausted: #{tail}"]
        end

        ["succeeded", at, tail]
      end

      # The record the job outgrew: the ledger's run row did the job
      # outside it (local time there; converted here).
      def moot(data, known)
        row = @ledger_row.call(known[:ledger_run])
        unless row && row[:source_slug].to_s == data["scope"].to_s && row[:finished_at]
          raise Error, "#{data['id']}: ledger run #{known[:ledger_run]} for #{data['scope']} is not on record here — " \
                       "refusing to guess"
        end

        started = local_time(row[:started_at])
        finished = local_time(row[:finished_at])
        note = format(known[:note], took: Nabu::Eta.format_seconds(finished - started), status: row[:status])
        ["withdrawn", finished.utc, note]
      end

      def local_time(value)
        return value.getlocal if value.is_a?(Time)

        Time.parse(value.to_s)
      end

      def time(text) = text && Time.iso8601(text.to_s).utc

      # The dry run's table: one row per record as it would be written.
      def table(records, datas)
        lines = ["requests migrate --dry-run: #{records.size} record(s) under #{@old_dir} — nothing written", "",
                 "| old no. | old id | new name | kind · scope | state after | outcome | ended | used of limit |",
                 "|---|---|---|---|---|---|---|---|"]
        datas.each do |data|
          used = data["used"]
          used = used ? "#{span(used['seconds'])} of #{span(used['of'])}" : "— of #{span(data['limit_seconds'])}"
          state = data["outcome"] ? "ended" : state_of(data)
          lines << "| #{data['number']} | #{data['id']} | #{data['name']} | #{data['kind']} · #{data['scope']} | " \
                   "#{state} | #{data['outcome'] || '—'} | #{data['ended_at'] || '—'} | #{used} |"
        end
        lines
      end

      def state_of(data)
        return "asked" if data["answer"].nil?

        data["runs"].empty? ? "answered" : "running"
      end

      def span(seconds) = seconds.nil? ? "—" : Nabu::Eta.format_seconds(seconds)
    end
  end
end
