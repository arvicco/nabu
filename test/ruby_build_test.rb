# frozen_string_literal: true

require "test_helper"
require "stringio"
require "nabu/ruby_build"

# The Windows Ruby check the Gemfile runs before anything is resolved or
# compiled: on Windows only RubyInstaller's build (x64-mingw-ucrt) gets the
# ready-built nokogiri and sqlite3 the lockfile carries; any other Windows
# build would go on to a compile that fails with a wall of compiler output.
class RubyBuildTest < Minitest::Test
  def test_rubyinstaller_build_passes
    assert_nil Nabu::RubyBuild.problem(ruby_platform: "x64-mingw-ucrt")
  end

  def test_non_windows_platforms_pass
    %w[arm64-darwin25 x86_64-darwin23 x86_64-linux aarch64-linux-musl].each do |platform|
      assert_nil Nabu::RubyBuild.problem(ruby_platform: platform), platform
    end
  end

  # The reader's report: Ruby built with Microsoft's compiler.
  def test_microsoft_compiler_build_is_named_in_plain_words
    message = Nabu::RubyBuild.problem(ruby_platform: "x64-mswin64_140")

    assert_includes message, "x64-mswin64_140"
    assert_includes message, "Microsoft"
    assert_includes message, "x64-mingw-ucrt"
    assert_includes message, "rubyinstaller.org"
    assert_includes message, "ruby -v"
  end

  def test_other_windows_builds_are_refused
    %w[i386-mingw32 x86-mingw-ucrt aarch64-mingw-ucrt x64-mingw32 x86_64-cygwin].each do |platform|
      message = Nabu::RubyBuild.problem(ruby_platform: platform)

      refute_nil message, platform
      assert_includes message, platform
      assert_includes message, "x64-mingw-ucrt"
    end
  end

  def test_check_prints_and_exits_nonzero_on_a_wrong_build
    err = StringIO.new
    exit_error = assert_raises(SystemExit) { Nabu::RubyBuild.check!(ruby_platform: "x64-mswin64_140", err: err) }

    refute exit_error.success?
    assert_includes err.string, "x64-mswin64_140"
  end

  def test_check_is_silent_on_a_right_build
    err = StringIO.new
    Nabu::RubyBuild.check!(ruby_platform: "x64-mingw-ucrt", err: err)

    assert_empty err.string
  end

  # The Gemfile is where the check runs: `bundle install` evaluates it before
  # resolving or compiling anything.
  def test_the_gemfile_runs_the_check
    gemfile = File.read(File.expand_path("../Gemfile", __dir__))

    assert_includes gemfile, "lib/nabu/ruby_build.rb"
    assert_includes gemfile, "Nabu::RubyBuild.check!"
  end

  # The check file must load with nothing but Ruby itself: it runs before
  # any gem is installed.
  def test_the_check_file_requires_nothing
    source = File.read(File.expand_path("../lib/nabu/ruby_build.rb", __dir__))

    assert_empty source.lines.grep(/^\s*require/)
  end
end
