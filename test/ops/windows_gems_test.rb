# frozen_string_literal: true

require "test_helper"
require "digest"
require "tmpdir"
require "zlib"
require "nabu/ops/windows_gems"

# The offline bundle for Windows (`rake windows:gems`): every gem the
# lockfile resolves to on x64-mingw-ucrt, plus the lockfile's bundler, as
# one zip a reader unpacks into the code folder so `bundle install --local`
# needs no access to rubygems.org.
class WindowsGemsTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  LOCKFILE = File.read(File.join(ROOT, "Gemfile.lock"))

  def small_lockfile(gems)
    checksums = gems.map { |label, bytes| "  #{label} sha256=#{Digest::SHA256.hexdigest(bytes)}" }
    <<~LOCK
      GEM
        remote: https://rubygems.org/
        specs:

      CHECKSUMS
      #{checksums.join("\n")}

      BUNDLED WITH
        4.0.11
    LOCK
  end

  # A stored-entry zip's names and bodies, read back by walking the local
  # file headers (enough for what the builder writes: no compression).
  def zip_entries(path)
    data = File.binread(path)
    entries = {}
    offset = 0
    while data.byteslice(offset, 4) == "PK\x03\x04".b
      method, _time, _date, crc, size, _usize, name_len, extra_len = data.byteslice(offset + 8, 22).unpack("vvvVVVvv")
      name = data.byteslice(offset + 30, name_len)
      body = data.byteslice(offset + 30 + name_len + extra_len, size)
      assert_equal 0, method, "#{name} must be stored"
      assert_equal crc, Zlib.crc32(body), "#{name} crc"
      entries[name] = body
      offset += 30 + name_len + extra_len + size
    end
    assert_equal "PK\x01\x02".b, data.byteslice(offset, 4), "central directory follows the entries"
    entries
  end

  def test_plan_takes_the_windows_build_of_platform_gems
    plan = Nabu::Ops::WindowsGems.plan(LOCKFILE)
    files = plan.map(&:file_name)

    assert_includes files, "nokogiri-1.19.4-x64-mingw-ucrt.gem"
    assert_includes files, "sqlite3-2.10.2-x64-mingw-ucrt.gem"
    refute(files.any? { |f| f.match?(/darwin|linux/) }, "no other platform's build")
  end

  def test_plan_takes_pure_ruby_gems_and_the_lockfiles_bundler
    plan = Nabu::Ops::WindowsGems.plan(LOCKFILE)
    files = plan.map(&:file_name)

    assert_includes files, "thor-1.5.0.gem"
    assert_includes files, "racc-1.8.1.gem"
    assert_includes files, "bundler-4.0.11.gem"
  end

  # One gem per locked name — nothing missing, nothing twice.
  def test_plan_covers_every_locked_name_once
    plan = Nabu::Ops::WindowsGems.plan(LOCKFILE)
    locked = LOCKFILE[/^CHECKSUMS\n(.*?)\n\n/m, 1].lines.map { |l| l.split.first }.uniq

    assert_equal locked.sort, plan.map(&:name).sort
  end

  def test_bundler_sits_at_the_top_and_the_rest_in_vendor_cache
    plan = Nabu::Ops::WindowsGems.plan(LOCKFILE)

    assert_equal "bundler-4.0.11.gem", plan.find { |e| e.name == "bundler" }.zip_path
    assert_equal "vendor/cache/thor-1.5.0.gem", plan.find { |e| e.name == "thor" }.zip_path
  end

  def test_plan_refuses_a_platform_gem_without_a_windows_build
    lock = small_lockfile("onlymac (1.0-arm64-darwin)" => "x", "bundler (4.0.11)" => "b")

    error = assert_raises(Nabu::Ops::WindowsGems::Error) { Nabu::Ops::WindowsGems.plan(lock) }
    assert_includes error.message, "onlymac"
  end

  def test_plan_refuses_a_lockfile_without_checksums
    lock = LOCKFILE.sub(/^CHECKSUMS\n.*?\n\n/m, "")

    error = assert_raises(Nabu::Ops::WindowsGems::Error) { Nabu::Ops::WindowsGems.plan(lock) }
    assert_includes error.message, "CHECKSUMS"
  end

  def test_build_writes_one_zip_with_verified_gems
    gems = { "thor (1.5.0)" => "THOR", "native (2.0-x64-mingw-ucrt)" => "NATIVE",
             "native (2.0-arm64-darwin)" => "MAC", "bundler (4.0.11)" => "BUNDLER" }
    stub_request(:get, "https://rubygems.org/gems/thor-1.5.0.gem").to_return(body: "THOR")
    stub_request(:get, "https://rubygems.org/gems/native-2.0-x64-mingw-ucrt.gem").to_return(body: "NATIVE")
    stub_request(:get, "https://rubygems.org/gems/bundler-4.0.11.gem").to_return(body: "BUNDLER")

    Dir.mktmpdir do |dir|
      out = File.join(dir, "nabu-windows-gems.zip")
      report = Nabu::Ops::WindowsGems.build(lockfile: small_lockfile(gems), out: out)

      assert_equal({ "bundler-4.0.11.gem" => "BUNDLER", "vendor/cache/native-2.0-x64-mingw-ucrt.gem" => "NATIVE",
                     "vendor/cache/thor-1.5.0.gem" => "THOR" }, zip_entries(out))
      assert_equal Digest::SHA256.file(out).hexdigest, report.sha256
      assert_equal 3, report.entries.size
    end
  end

  def test_build_follows_a_redirect
    gems = { "thor (1.5.0)" => "THOR", "bundler (4.0.11)" => "BUNDLER" }
    stub_request(:get, "https://rubygems.org/gems/thor-1.5.0.gem")
      .to_return(status: 302, headers: { "Location" => "https://mirror.example/thor-1.5.0.gem" })
    stub_request(:get, "https://mirror.example/thor-1.5.0.gem").to_return(body: "THOR")
    stub_request(:get, "https://rubygems.org/gems/bundler-4.0.11.gem").to_return(body: "BUNDLER")

    Dir.mktmpdir do |dir|
      out = File.join(dir, "g.zip")
      Nabu::Ops::WindowsGems.build(lockfile: small_lockfile(gems), out: out)

      assert_equal "THOR", zip_entries(out)["vendor/cache/thor-1.5.0.gem"]
    end
  end

  def test_build_refuses_a_gem_whose_checksum_differs_and_writes_nothing
    gems = { "thor (1.5.0)" => "THOR", "bundler (4.0.11)" => "BUNDLER" }
    stub_request(:get, "https://rubygems.org/gems/thor-1.5.0.gem").to_return(body: "TAMPERED")
    stub_request(:get, "https://rubygems.org/gems/bundler-4.0.11.gem").to_return(body: "BUNDLER")

    Dir.mktmpdir do |dir|
      out = File.join(dir, "g.zip")
      error = assert_raises(Nabu::Ops::WindowsGems::Error) do
        Nabu::Ops::WindowsGems.build(lockfile: small_lockfile(gems), out: out)
      end

      assert_includes error.message, "thor-1.5.0.gem"
      refute_path_exists out
    end
  end

  # The same lockfile gives the same zip, byte for byte: the release asset's
  # sha256 can be re-derived by anyone.
  def test_build_is_reproducible
    gems = { "thor (1.5.0)" => "THOR", "bundler (4.0.11)" => "BUNDLER" }
    stub_request(:get, "https://rubygems.org/gems/thor-1.5.0.gem").to_return(body: "THOR")
    stub_request(:get, "https://rubygems.org/gems/bundler-4.0.11.gem").to_return(body: "BUNDLER")

    Dir.mktmpdir do |dir|
      first = Nabu::Ops::WindowsGems.build(lockfile: small_lockfile(gems), out: File.join(dir, "a.zip"))
      second = Nabu::Ops::WindowsGems.build(lockfile: small_lockfile(gems), out: File.join(dir, "b.zip"))

      assert_equal first.sha256, second.sha256
    end
  end

  # It runs in CI before any bundle exists, under plain `rake`.
  def test_the_builder_loads_with_the_standard_library_only
    source = File.read(File.join(ROOT, "lib/nabu/ops/windows_gems.rb"))
    requires = source.lines.grep(/^\s*require /).map { |l| l[/"([^"]+)"/, 1] }

    assert_empty requires - %w[digest fileutils net/http uri zlib]
  end

  # The Windows workflow proves the offline route before the zip is
  # attached to a release: rubygems.org cut off first, then the commands as
  # the Quickstart gives them; the online first install stays as it was.
  def test_the_workflow_proves_the_offline_route_before_publishing
    require "yaml"
    jobs = YAML.load_file(File.join(ROOT, ".github/workflows/windows-install.yml"))["jobs"]
    runs = jobs.fetch("offline-install")["steps"].map { |s| s["run"].to_s }
    cut = runs.index { |r| r.include?("drivers\\etc\\hosts") }
    probe = runs.index { |r| r.include?("still reachable") }
    install = runs.index { |r| r.strip == "bundle install --local" }

    refute_nil cut, "the job cuts rubygems.org off"
    assert_operator cut, :<, probe
    assert_operator(probe, :<, runs.index { |r| r.strip == "gem install --local bundler" })
    assert_operator probe, :<, install
    assert_includes runs, "ruby bin/nabu --help"
    assert_equal "offline-install", jobs.fetch("gems-release")["needs"]
    assert_equal "github.event_name == 'release'", jobs.fetch("gems-release")["if"]
    assert_includes jobs.fetch("first-install")["steps"].map { |s| s["run"].to_s.strip }, "bundle install"
  end
end
