# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "stringio"

# A no-op fetcher over a pre-placed canonical tree: the plain (non
# --parse-only) sync path runs for real without touching the network.
class GrantFollowFetchAdapter < TestAdapter
  def fetch(_workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
    Nabu::FetchReport.new(sha: "deadbeefcafe", fetched_at: Time.now)
  end
end

# The printed instruction of a grant-gated source's refusal must WORK: these
# tests read the commands the tool prints (every `nabu …` in backticks, in
# order), run them as written on a terminal, and assert the source ends up
# granted and loaded. A message that names a command which cannot get there
# (a `sync` before the `enable` that asks the grant) fails here.
class GrantInstructionTest < Minitest::Test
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

  def with_stdin(text, tty:)
    original = $stdin
    fake = StringIO.new(text)
    fake.define_singleton_method(:tty?) { tty }
    $stdin = fake
    yield
  ensure
    $stdin = original
  end

  # A box with one plain enabled source and one grant-gated source that is
  # NOT enabled; +blocked+ picks the private (enable-asks) or public
  # (sync-asks) grant flavour.
  def with_gated_box(blocked:)
    Dir.mktmpdir("nabu-grant-follow") do |root|
      %w[plain secret].each do |slug|
        dir = File.join(root, "canonical", slug)
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "#{slug}-one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      end
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        plain:
          adapter: GrantFollowFetchAdapter
          wired: true
          sync_policy: manual
        secret:
          adapter: GrantFollowFetchAdapter
          wired: true
          sync_policy: manual
        #{'  availability: blocked' if blocked}
          grant_required: true
          grant:
            terms: any use, per-base attribution required
            request_hint: contact the source (example.org) for a license grant
      YAML
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(root, "config", "nabu.yml"))
      Nabu::Profile.new(%w[plain]).save(config.profile_path)
      yield config
    end
  end

  # The commands an instruction names, in order (`nabu …` in backticks).
  def printed_commands(text)
    text.scan(/`nabu ([^`]+)`/).flatten.uniq
  end

  # Follow +text+ as an owner at a terminal would: run each printed command
  # with `granted` ready on stdin for whichever one asks.
  def follow(config, text)
    commands = printed_commands(text)
    refute_empty commands, "the refusal names no command to run:\n#{text}"
    commands.map do |command|
      out, err, status = with_config(config) do
        with_stdin("granted\n", tty: true) { run_cli(command.split) }
      end
      assert_nil status, "`nabu #{command}` as printed failed:\n#{out}#{err}"
      out
    end
  end

  def acknowledged?(config)
    Nabu::GrantGate.new(ledger: Nabu::Store::Ledger.connect(config.history_path)).acknowledged?("secret")
  end

  def assert_followed_to_a_load(config, outputs)
    assert acknowledged?(config), "following the instruction records the grant"
    assert_match(/type `granted`/, outputs.join, "the terms were shown on the way")
    assert_match(/\+1 added/, outputs.last, "the last printed command loads the source")
  end

  [true, false].each do |blocked|
    flavour = blocked ? "private" : "public"

    # The owner's own path: `enable` refused without a terminal; its
    # instruction is followed as printed.
    define_method(:"test_enable_refusal_instruction_works_for_a_#{flavour}_grant_source") do
      with_gated_box(blocked: blocked) do |config|
        _o, err, status = with_config(config) do
          with_stdin("", tty: false) { run_cli(%w[enable secret]) }
        end
        if blocked
          assert_equal 1, status, "a private grant source is asked at enable — no terminal refuses"
          text = err
        else
          assert_nil status
          # The public source enables silently; its grant is asked by sync.
          _o, text, status = with_config(config) do
            with_stdin("", tty: false) { run_cli(%w[sync secret]) }
          end
          assert_equal 1, status, "no terminal: the sync-time grant refuses"
        end
        assert_followed_to_a_load(config, follow(config, text))
      end
    end

    # A `sync` of the un-enabled source: its "not enabled" line says the
    # grant comes with enabling, and its commands work as printed.
    define_method(:"test_sync_not_enabled_instruction_works_for_a_#{flavour}_grant_source") do
      with_gated_box(blocked: blocked) do |config|
        _o, err, status = with_config(config) do
          with_stdin("", tty: false) { run_cli(%w[sync secret]) }
        end
        assert_equal 1, status
        assert_match(/secret is not enabled on this box/, err)
        assert_match(/grant terms/, err, "the not-enabled line names the grant step")
        assert_followed_to_a_load(config, follow(config, err))
      end
    end
  end

  def test_abort_message_never_sends_a_private_source_to_sync_first
    entry = Nabu::SourceRegistry::Entry.new(
      slug: "secret", adapter_class_name: "TestAdapter", wired: true, sync_policy: "manual",
      availability: "blocked", grant_required: true,
      grant: Nabu::SourceRegistry::Grant.new(terms: "t", request_hint: "ask")
    )
    assert_equal ["enable secret", "sync secret"], printed_commands(Nabu::GrantGate.abort_message(entry))
  end
end
