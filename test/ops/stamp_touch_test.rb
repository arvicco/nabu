# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "open3"
require "nabu/ops/stamp_touch"

module Ops
  # Nabu::Ops::StampTouch — which files the derivation fingerprint digests,
  # and which of a branch's changed files fall inside it, read from git and
  # the fingerprint's own lists (never canonical/ or a database).
  class StampTouchTest < Minitest::Test
    F = Nabu::DerivationFingerprint
    T = Nabu::Ops::StampTouch

    def touch_for(rel, sources_for: ->(_rel) { [] })
      T.new(repo_dir: F::PROJECT_DIR, sources_for: sources_for).classify(rel)
    end

    def components(rel, **)
      touch_for(rel, **).map(&:component)
    end

    # A shared-core file picked from the formula's own reading, so the test
    # follows the lists instead of restating them.
    def a_core_file
      abs = Dir[File.join(F::LIB_DIR, "store", "*.rb")].find { |file| !F.allocate.send(:excluded?, file) }
      "lib/nabu/#{abs.delete_prefix("#{F::LIB_DIR}/")}"
    end

    def test_each_component_is_named_from_the_fingerprints_own_lists
      assert_equal [:shared_core], components(a_core_file)
      assert_equal [:index], components("lib/nabu/store/indexer.rb")
      assert_equal [:builders], components("lib/nabu/store/timeline_builder.rb")
      assert_equal [:builders], components("config/kind_map.yml")
      assert_equal [:fold_rules], components("lib/nabu/normalize.rb")
      assert_equal [:fold_module], components("lib/nabu/hani.rb")
      assert_equal [:migration], components("db/migrate/999_anything.rb")
      assert_equal [:config_data], components("config/mw_sigla.yml")
      assert_equal [:alignments], components("config/alignments.yml")
      assert_equal [:registry_entry], components("config/sources/perseus.yml")
      assert_equal [:fingerprint_formula], components("lib/nabu/derivation_fingerprint.rb")
    end

    def test_files_outside_the_digest_are_not_touches
      %w[lib/nabu/ops/stamp_touch.rb lib/nabu/cli.rb lib/nabu/mcp/server.rb Rakefile docs/ops.md
         test/ops/stamp_touch_test.rb lib/nabu/text_quality.rb].each do |rel|
        assert_empty touch_for(rel), rel
      end
    end

    def test_an_adapter_names_the_sources_whose_closure_reads_it
      touch = touch_for("lib/nabu/adapters/perseus.rb", sources_for: ->(_rel) { %w[first1k-greek perseus] }).first
      assert_equal :adapter, touch.component
      assert_match(/first1k-greek, perseus/, touch.detail)
      refute touch.whole_library
    end

    def test_the_whole_library_components_are_the_ones_that_fail_the_check
      whole = [a_core_file, "lib/nabu/store/indexer.rb", "lib/nabu/normalize.rb", "db/migrate/999_x.rb",
               "config/alignments.yml", "lib/nabu/derivation_fingerprint.rb"]
      whole.each { |rel| assert touch_for(rel).all?(&:whole_library), rel }
      %w[config/kind_map.yml lib/nabu/hani.rb config/mw_sigla.yml config/sources/perseus.yml].each do |rel|
        refute touch_for(rel).any?(&:whole_library), rel
      end
    end

    def test_digest_files_lists_every_component_from_disk
      files = T.new(repo_dir: F::PROJECT_DIR).digest_files
      assert_includes files.fetch(:index), "lib/nabu/store/indexer.rb"
      assert_includes files.fetch(:builders), "config/kind_map.yml"
      assert_includes files.fetch(:shared_core), a_core_file
      assert_includes files.fetch(:fold_rules), "lib/nabu/normalize.rb"
      refute(files.values.flatten.any? { |rel| rel.start_with?("lib/nabu/ops/") })
      assert(files.fetch(:migration).all? { |rel| rel.start_with?("db/migrate/") })
    end

    def git!(dir, *)
      out, err, status = Open3.capture3({ "TZ" => "UTC" }, "git", "-C", dir, "-c", "user.name=t",
                                        "-c", "user.email=t@example.org", "-c", "commit.gpgsign=false", *)
      assert status.success?, err
      out
    end

    def write(dir, rel, text)
      FileUtils.mkdir_p(File.dirname(File.join(dir, rel)))
      File.write(File.join(dir, rel), text)
    end

    # Committed, uncommitted, untracked and deleted changes since BASE all
    # count; files outside the digest are listed apart.
    def test_touched_reads_the_changes_since_base_from_git
      Dir.mktmpdir("stamp-touch") do |repo|
        git!(repo, "init", "-q", "-b", "main")
        write(repo, "lib/nabu/store/indexer.rb", "# a\n")
        write(repo, "lib/nabu/ops/tool.rb", "# a\n")
        write(repo, "lib/nabu/hani.rb", "# a\n")
        git!(repo, "add", ".")
        git!(repo, "commit", "-q", "-m", "Base")
        base = git!(repo, "rev-parse", "HEAD").strip
        write(repo, "lib/nabu/ops/tool.rb", "# b\n")
        git!(repo, "commit", "-q", "-am", "Ops")
        write(repo, "lib/nabu/hani.rb", "# b\n")
        write(repo, "config/kind_map.yml", "a: b\n")
        File.delete(File.join(repo, "lib/nabu/store/indexer.rb"))

        report = T.new(repo_dir: repo).touched(base)
        assert_equal %w[config/kind_map.yml lib/nabu/hani.rb lib/nabu/store/indexer.rb],
                     report.touches.map(&:path).sort
        assert_equal ["lib/nabu/ops/tool.rb"], report.outside
        assert report.whole_library?
        assert_match(/index/, T.render(report).join("\n"))
      end
    end

    def test_a_branch_touching_nothing_digested_is_clean
      Dir.mktmpdir("stamp-touch") do |repo|
        git!(repo, "init", "-q", "-b", "main")
        write(repo, "docs/a.md", "a\n")
        git!(repo, "add", ".")
        git!(repo, "commit", "-q", "-m", "Base")
        write(repo, "docs/a.md", "b\n")
        report = T.new(repo_dir: repo).touched("HEAD")
        refute report.whole_library?
        assert_empty report.touches
        assert_match(/nothing the derivation fingerprint digests/, T.render(report).join("\n"))
      end
    end

    def test_an_unknown_base_is_an_error_naming_it
      error = assert_raises(Nabu::Error) { T.new(repo_dir: F::PROJECT_DIR).touched("no-such-ref-xyz") }
      assert_match(/no-such-ref-xyz/, error.message)
    end
  end
end
