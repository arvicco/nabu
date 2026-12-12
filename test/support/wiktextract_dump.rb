# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "tmpdir"
require "zlib"

# A canonical/ tree holding a wiktextract dump, for the wiktionary shelves'
# fetch tests: the module's tree (canonical/wiktextract/) as its own fetch
# leaves it — the gzipped dump and its pin — built from +lines+ (real
# JSONL lines, e.g. a shelf's trimmed fixture). Yields the canonical root;
# a shelf's workdir is <root>/<slug>. No network.
module WiktextractDump
  LAST_MODIFIED = "Fri, 30 Oct 2026 20:48:24 GMT"

  def with_wiktextract_dump(lines)
    Dir.mktmpdir do |canonical|
      dir = File.join(canonical, Nabu::Adapters::Wiktextract::SLUG)
      FileUtils.mkdir_p(dir)
      path = File.join(dir, Nabu::Adapters::Wiktextract::DUMP_FILE)
      Zlib::GzipWriter.open(path) { |gz| gz.write(Array(lines).join) }
      pin = { "last_modified" => LAST_MODIFIED, "size" => File.size(path),
              "sha256" => Digest::SHA256.file(path).hexdigest, "url" => Nabu::Adapters::Wiktextract::DUMP_URL }
      File.write(File.join(dir, Nabu::Adapters::Wiktextract::STATE_FILE), JSON.generate(pin))
      yield canonical
    end
  end
end
