# frozen_string_literal: true

require "digest"
require "fileutils"
require "net/http"
require "uri"
require "zlib"

require_relative "../errors"

module Nabu
  module Ops
    # `rake windows:gems` — the offline bundle for Windows: every gem the
    # lockfile resolves to on RubyInstaller's build (x64-mingw-ucrt), plus
    # the lockfile's own bundler, as ONE zip. A reader whose connection
    # cannot reach rubygems.org unpacks it into the code folder and runs
    #
    #   gem install --local bundler      (bundler-<v>.gem sits at the top)
    #   bundle install --local           (the rest sits in vendor/cache/)
    #
    # with no access to rubygems.org at all. The zip is built in CI and
    # attached to each release beside the release's own source zip, so the
    # gems and the code's Gemfile.lock always match
    # (.github/workflows/windows-install.yml, the offline jobs).
    #
    # Every gem is checked against the lockfile's CHECKSUMS before it goes
    # in; one mismatch and nothing is written. Entries are stored (a .gem
    # is already compressed), sorted, with a fixed timestamp, so the same
    # lockfile always gives the same zip, byte for byte. Standard library
    # only: CI runs it under plain `rake`, before any bundle exists.
    module WindowsGems
      class Error < Nabu::Error; end

      PLATFORM = "x64-mingw-ucrt"
      SOURCE = "https://rubygems.org/gems/"
      DEFAULT_OUT = "tmp/windows-gems/nabu-windows-gems.zip"
      MAX_REDIRECTS = 5

      Entry = Data.define(:name, :version, :platform, :sha256) do
        def file_name = platform ? "#{name}-#{version}-#{platform}.gem" : "#{name}-#{version}.gem"

        # bundler goes at the top, where `gem install --local bundler` finds
        # it (RubyGems' local source reads *.gem in the current folder);
        # everything else where `bundle install --local` reads its cache.
        def zip_path = name == "bundler" ? file_name : "vendor/cache/#{file_name}"
      end

      Report = Data.define(:path, :entries, :bytes, :sha256)

      # The lockfile's CHECKSUMS section names every locked gem (bundler
      # too) with its platform and sha256: for each name, the x64-mingw-ucrt
      # build when there is one, else the plain (pure-Ruby) gem.
      def self.plan(lockfile)
        section = lockfile[/^CHECKSUMS\n(.*?)(?:\n\n|\z)/m, 1]
        raise Error, "the lockfile has no CHECKSUMS section (bundle lock --add-checksums)" unless section

        by_name = section.lines.map(&:strip).reject(&:empty?).map { |line| entry(line) }.group_by(&:name)
        by_name.keys.sort.map do |name|
          candidates = by_name[name]
          candidates.find { |e| e.platform == PLATFORM } || candidates.find { |e| e.platform.nil? } ||
            raise(Error, "#{name}: the lockfile has no #{PLATFORM} build and no plain gem " \
                         "(#{candidates.map(&:platform).join(', ')}) — add the platform with " \
                         "`bundle lock --add-platform #{PLATFORM}`")
        end
      end

      def self.entry(line)
        match = /\A(\S+) \(([^)\s]+)\) sha256=(\h{64})\z/.match(line)
        raise Error, "unreadable CHECKSUMS line: #{line}" unless match

        version, platform = match[2].split("-", 2)
        Entry.new(name: match[1], version: version, platform: platform, sha256: match[3])
      end

      def self.build(lockfile:, out: DEFAULT_OUT, fetch: method(:http_get))
        entries = plan(lockfile)
        files = entries.map do |e|
          body = fetch.call("#{SOURCE}#{e.file_name}")
          actual = Digest::SHA256.hexdigest(body)
          raise Error, "#{e.file_name}: sha256 #{actual} differs from the lockfile's #{e.sha256}" if actual != e.sha256

          [e.zip_path, body]
        end
        FileUtils.mkdir_p(File.dirname(out))
        File.binwrite(out, StoredZip.bytes(files))
        Report.new(path: out, entries: entries, bytes: File.size(out), sha256: Digest::SHA256.file(out).hexdigest)
      end

      def self.http_get(url, redirects: MAX_REDIRECTS)
        uri = URI(url)
        response = Net::HTTP.get_response(uri)
        case response
        when Net::HTTPSuccess then response.body.b
        when Net::HTTPRedirection
          raise Error, "#{url}: too many redirects" if redirects.zero?

          http_get(URI.join(url, response["location"]).to_s, redirects: redirects - 1)
        else raise Error, "#{url}: HTTP #{response.code}"
        end
      end

      # A zip of stored (uncompressed) entries in name order with one fixed
      # timestamp (1980-01-01 00:00, the format's epoch): what PowerShell's
      # Expand-Archive and every unzip read, written reproducibly.
      module StoredZip
        DOS_TIME = 0
        DOS_DATE = (0 << 9) | (1 << 5) | 1
        VERSION = 20
        UTF8_NAMES = 1 << 11

        def self.bytes(files)
          body = +"".b
          central = +"".b
          files.sort_by(&:first).each do |name, data|
            name = name.b
            data = data.b
            crc = Zlib.crc32(data)
            offset = body.bytesize
            fields = [VERSION, UTF8_NAMES, 0, DOS_TIME, DOS_DATE, crc, data.bytesize, data.bytesize, name.bytesize, 0]
            body << [0x04034b50, *fields].pack("VvvvvvVVVvv") << name << data
            central << [0x02014b50, VERSION, *fields, 0, 0, 0, 0, offset].pack("VvvvvvvVVVvvvvvVV") << name
          end
          count = files.size
          body + central + [0x06054b50, 0, 0, count, count, central.bytesize, body.bytesize, 0].pack("VvvvvVVv")
        end
      end
    end
  end
end
