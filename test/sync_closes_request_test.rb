# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "nabu/ops/run_approvals"

# A plain `nabu sync` that does what an answered run request describes
# closes the card, so the register never reads "answered, not started"
# over a job already done (the owner's yes was carried out by a sync).
class SyncClosesRequestTest < Minitest::Test
  A = Nabu::Ops::RunApprovals

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  def with_box
    Dir.mktmpdir("nabu-sync-closes") do |root|
      dir = File.join(root, "canonical", "plain")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "plain-one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "plain:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: manual\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                local_dir: File.join(root, "local"), sources_path: sources,
                                config_path: File.join(root, "config", "nabu.yml"))
      Nabu::Profile.new(%w[plain]).save(config.profile_path)
      yield config, A.new(dir: A.dir(config.local_dir), register: nil)
    end
  end

  def test_a_sync_that_loads_the_source_closes_its_answered_load_request
    with_box do |config, gateway|
      name = RunRequestSeed.answered!(gateway, kind: "load", scope: "plain")
      out, err, status = with_config(config) { run_cli(%w[sync plain --parse-only]) }
      assert_nil status, err
      card = gateway.find(name)
      assert_equal %w[ended succeeded], [card.state, card.outcome]
      assert_match(%r{\Adone by bin/nabu sync plain --parse-only on \d{4}-\d\d-\d\d \(no run under the card\)\z},
                   card.outcome_note)
      assert_match(/run request #{name} closed: this sync did its job/, out)
    end
  end

  def test_a_sync_leaves_an_asked_request_alone
    with_box do |config, gateway|
      card = RunRequestSeed.ask!(gateway, kind: "load", scope: "plain", hours: 2)
      with_config(config) { run_cli(%w[sync plain --parse-only]) }
      assert_equal "asked", gateway.find(card.name).state, "an unanswered request waits for its answer"
    end
  end
end
