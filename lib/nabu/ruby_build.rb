# frozen_string_literal: true

module Nabu
  # The Windows Ruby check. The Gemfile runs it, so `bundle install` stops
  # here, before it resolves or compiles anything, when the Ruby is a Windows
  # build other than RubyInstaller's: the lockfile carries ready-built
  # nokogiri and sqlite3 for x64-mingw-ucrt only, and on any other Windows
  # build the install would go on to compile them and fail with pages of
  # compiler output (a Ruby built with Microsoft's compiler, x64-mswin64,
  # was the case met in practice). Loads with nothing but Ruby itself.
  module RubyBuild
    WINDOWS_PLATFORM = "x64-mingw-ucrt"
    WINDOWS = /mswin|mingw|cygwin|bccwin|wince|emx/i

    # nil when this Ruby can install Nabu's libraries; otherwise the
    # plain-words message for the reader.
    def self.problem(ruby_platform: RUBY_PLATFORM)
      return nil unless ruby_platform.match?(WINDOWS)
      return nil if ruby_platform == WINDOWS_PLATFORM

      built_by = if ruby_platform.include?("mswin")
                   "built with Microsoft's compiler (#{ruby_platform})"
                 else
                   "the Windows build #{ruby_platform}"
                 end
      <<~MSG
        This Ruby is #{built_by}, not RubyInstaller's Ruby+Devkit.
        Nabu's libraries come ready-built for Windows only for RubyInstaller's
        build (#{WINDOWS_PLATFORM}); on this Ruby the install would try to
        compile them and fail.
        Install Ruby+Devkit (x64) from https://rubyinstaller.org/downloads/ ,
        open a new PowerShell window, and check with `ruby -v`: the line must
        end in [#{WINDOWS_PLATFORM}]. Then run `bundle install` again.
      MSG
    end

    def self.check!(ruby_platform: RUBY_PLATFORM, err: $stderr)
      message = problem(ruby_platform: ruby_platform)
      return unless message

      err.puts(message)
      exit 1
    end
  end
end
