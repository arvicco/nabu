# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "zlib"

# Nabu::Adapters::Wiktextract — the wiktionary family's one shared download
# (kaikki's raw wiktextract extraction) and its lang_code split, plus the
# shelf side (WiktextractShelf). Fixture: real raw-dump lines byte-verbatim
# in dump order (README), and the same-dump per-language Aramaic lines of
# the retired route for the URN-stability check.
class WiktextractTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("wiktextract")
  DUMP_FIXTURE = File.join(FIXTURES, "raw-wiktextract-data.jsonl.gz")
  POSTPROCESSED = File.join(FIXTURES, "postprocessed")
  URL = Nabu::Adapters::Wiktextract::DUMP_URL
  LAST_MODIFIED = "Fri, 30 Oct 2026 20:48:24 GMT"
  ETAG = "\"6ae50298-b7baddb2\""

  def dump_bytes = File.binread(DUMP_FIXTURE)

  def raw_lines
    Zlib::GzipReader.open(DUMP_FIXTURE) { |gz| gz.read.b }.lines
  end

  def stub_dump(body: dump_bytes, last_modified: LAST_MODIFIED, etag: ETAG)
    headers = { "Content-Length" => body.bytesize.to_s, "Last-Modified" => last_modified, "ETag" => etag }
    stub_request(:head, URL).to_return(status: 200, headers: headers)
    stub_request(:get, URL).to_return(status: 200, body: body, headers: headers)
  end

  # canonical/wiktextract with the fixture dump fetched into it.
  def with_canonical
    Dir.mktmpdir do |canonical|
      yield canonical, File.join(canonical, "wiktextract")
    end
  end

  def fetch_dump(dump_dir, progress: nil)
    stub_dump
    Nabu::Adapters::Wiktextract.new.fetch(dump_dir, progress: progress)
  end

  # --- the module row -------------------------------------------------------------

  def test_manifest_and_module_shape
    manifest = Nabu::Adapters::Wiktextract.manifest
    assert_equal "wiktextract", manifest.id
    assert_equal URL, manifest.upstream_url
    assert_equal "attribution", manifest.license_class
    assert_match(/CC-BY-SA and GFDL/, manifest.license)
    adapter = Nabu::Adapters::Wiktextract.new
    assert_empty adapter.discover(FIXTURES).to_a, "a feature module mints no documents"
    targets = Nabu::Adapters::Wiktextract.http_probe_targets
    assert_equal 1, targets.size
    target = targets.first
    assert_equal URL, target.zip_url
    assert_equal Nabu::Adapters::Wiktextract::STATE_FILE, target.state_file
  end

  def test_registry_carries_the_module_row
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wiktextract"]
    refute_nil entry
    assert_equal "module", entry.kind
    assert_equal "manual", entry.sync_policy
  end

  # Every family row reads through the module (requires:), and every code a
  # family adapter reads is in the one-pass split list.
  def test_every_family_row_requires_the_module_and_its_codes_are_split
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    family = registry.each_source.select { |entry| entry.adapter_class.respond_to?(:wiktextract_codes) }
    assert_operator family.size, :>=, 40
    family.each do |entry|
      assert_includes entry.requires, "wiktextract", "#{entry.slug} reads the wiktextract split"
      missing = entry.adapter_class.wiktextract_codes - Nabu::Adapters::Wiktextract::FAMILY_CODES
      assert_empty missing, "#{entry.slug}: codes missing from Wiktextract::FAMILY_CODES"
    end
    kaikki = registry.each_source.select { |entry| entry.slug.start_with?("wiktionary-") }
    assert_equal kaikki.map(&:slug).sort, family.map(&:slug).sort, "no wiktionary row left on another route"
  end

  # --- the split ------------------------------------------------------------------

  def split(dump_path, codes)
    Dir.mktmpdir do |out|
      facts = Nabu::Adapters::Wiktextract::Split.new(dump_path: dump_path, out_dir: out, codes: codes).run!
      files = codes.to_h { |code| [code, File.binread(File.join(out, "#{code}.jsonl"))] }
      return [facts, files, Dir.children(out)]
    end
  end

  def test_split_routes_by_the_top_level_code_byte_verbatim_in_dump_order
    facts, files, children = split(DUMP_FIXTURE, %w[arc crh])
    arc = raw_lines.select { |line| arc_record?(line) }
    assert_equal arc.join, files["arc"], "the arc lines, verbatim, in order"
    assert_equal 5, facts["arc"]["records"]
    assert_equal 4, facts["crh"]["records"]
    assert_equal Digest::SHA256.hexdigest(files["arc"]), facts["arc"]["sha256"]
    assert_equal %w[arc.jsonl crh.jsonl], children.sort, "staging cleaned away"
  end

  def arc_record?(line) = JSON.parse(line)["lang_code"] == "arc"

  # The sem-pro record nests "lang_code": "arc" in its descendants: the
  # prefilter admits it, the top-level read routes it nowhere.
  def test_a_nested_code_never_routes_a_line
    sem = raw_lines.find { |line| JSON.parse(line)["lang_code"] == "sem-pro" }
    assert_includes sem, '"lang_code": "arc"'
    _, files, = split(DUMP_FIXTURE, %w[arc])
    refute_includes files["arc"], sem
  end

  def test_split_reads_a_multi_member_gzip_and_plain_jsonl
    lines = raw_lines
    Dir.mktmpdir do |dir|
      multi = File.join(dir, "multi.jsonl.gz")
      File.open(multi, "wb") do |file|
        [lines.first(4), lines.drop(4)].each do |part|
          gz = Zlib::GzipWriter.new(file)
          gz.write(part.join)
          gz.finish
        end
      end
      plain = File.join(dir, "plain.jsonl")
      File.binwrite(plain, lines.join)
      [multi, plain].each do |path|
        facts, = split(path, %w[arc sem-pro])
        assert_equal 5, facts["arc"]["records"], path
        assert_equal 1, facts["sem-pro"]["records"], path
      end
    end
  end

  def test_split_shows_byte_progress_through_the_callable
    lines = []
    Nabu::Adapters::Wiktextract::Split.new(dump_path: DUMP_FIXTURE, out_dir: Dir.mktmpdir, codes: %w[arc],
                                           progress: ->(line) { lines << line }).run!
    assert(lines.any? { |line| line.include?("wiktextract split") }, lines.inspect)
  end

  # --- the download ---------------------------------------------------------------

  def test_download_lands_the_dump_with_its_pin_then_holds_still
    with_canonical do |_canonical, dir|
      FileUtils.mkdir_p(dir)
      stub_dump
      download = Nabu::Adapters::Wiktextract::Download.new(url: URL, dir: dir, filename: "dump.gz",
                                                           state_file: ".pin.json")
      assert_equal :downloaded, download.sync!
      assert_equal dump_bytes, File.binread(File.join(dir, "dump.gz"))
      pin = JSON.parse(File.read(File.join(dir, ".pin.json")))
      assert_equal LAST_MODIFIED, pin["last_modified"]
      assert_equal Digest::SHA256.hexdigest(dump_bytes), pin["sha256"]
      assert_equal URL, pin["url"]
      assert_equal :unchanged, download.sync!, "an unchanged Last-Modified + size is a no-op"
      assert_requested :get, URL, times: 1
    end
  end

  def test_download_resumes_a_part_file_with_a_range_request
    body = dump_bytes
    half = body.bytesize / 2
    with_canonical do |_canonical, dir|
      FileUtils.mkdir_p(dir)
      File.binwrite(File.join(dir, "dump.gz.part"), body.byteslice(0, half))
      File.write(File.join(dir, "dump.gz.part.json"),
                 JSON.generate("size" => body.bytesize, "last_modified" => LAST_MODIFIED, "etag" => ETAG))
      stub_request(:head, URL).to_return(
        status: 200, headers: { "Content-Length" => body.bytesize.to_s, "Last-Modified" => LAST_MODIFIED,
                                "ETag" => ETAG }
      )
      stub_request(:get, URL).with(headers: { "Range" => "bytes=#{half}-", "If-Range" => ETAG })
                             .to_return(status: 206, body: body.byteslice(half..))
      Nabu::Adapters::Wiktextract::Download.new(url: URL, dir: dir, filename: "dump.gz", state_file: ".pin.json")
                                           .sync!
      assert_equal body, File.binread(File.join(dir, "dump.gz"))
      refute File.exist?(File.join(dir, "dump.gz.part"))
      # Both requests name the client the house way (the host serves the
      # HTTP library's default client name at a fraction of the speed).
      assert_requested(:head, URL, headers: { "User-Agent" => %r{\Anabu/} })
      assert_requested(:get, URL, headers: { "User-Agent" => %r{\Anabu/} })
    end
  end

  def test_download_restarts_when_the_server_ignores_the_range
    body = dump_bytes
    with_canonical do |_canonical, dir|
      FileUtils.mkdir_p(dir)
      File.binwrite(File.join(dir, "dump.gz.part"), "stale bytes")
      File.write(File.join(dir, "dump.gz.part.json"),
                 JSON.generate("size" => body.bytesize, "last_modified" => LAST_MODIFIED, "etag" => ETAG))
      stub_dump(body: body)
      Nabu::Adapters::Wiktextract::Download.new(url: URL, dir: dir, filename: "dump.gz", state_file: ".pin.json")
                                           .sync!
      assert_equal body, File.binread(File.join(dir, "dump.gz"))
    end
  end

  def test_download_refuses_a_short_body_and_keeps_the_part
    with_canonical do |_canonical, dir|
      FileUtils.mkdir_p(dir)
      stub_request(:head, URL).to_return(status: 200, headers: { "Content-Length" => "9999",
                                                                 "Last-Modified" => LAST_MODIFIED })
      stub_request(:get, URL).to_return(status: 200, body: "short")
      error = assert_raises(Nabu::FetchError) do
        Nabu::Adapters::Wiktextract::Download.new(url: URL, dir: dir, filename: "dump.gz", state_file: ".pin.json")
                                             .sync!
      end
      assert_match(/resume/, error.message)
      assert File.file?(File.join(dir, "dump.gz.part"))
      refute File.exist?(File.join(dir, "dump.gz"))
    end
  end

  def test_download_wraps_http_failure
    with_canonical do |_canonical, dir|
      FileUtils.mkdir_p(dir)
      stub_request(:head, URL).to_return(status: 404)
      assert_raises(Nabu::FetchError) do
        Nabu::Adapters::Wiktextract::Download.new(url: URL, dir: dir, filename: "dump.gz", state_file: ".pin.json")
                                             .sync!
      end
    end
  end

  # --- the module fetch ----------------------------------------------------------

  def test_module_fetch_splits_the_family_codes_and_is_idempotent
    with_canonical do |_canonical, dir|
      report = fetch_dump(dir)
      assert_equal Digest::SHA256.hexdigest(dump_bytes), report.sha
      assert_match(/no records for/, report.notes, "family codes absent from the fixture are named")
      manifest = JSON.parse(File.read(File.join(dir, "split", "manifest.json")))
      assert_equal 5, manifest.dig("codes", "arc", "records")
      assert_equal Nabu::Adapters::Wiktextract::FAMILY_CODES.sort, manifest["codes"].keys.sort
      mtime = File.mtime(File.join(dir, "split", "arc.jsonl"))
      fetch_dump(dir)
      assert_equal mtime, File.mtime(File.join(dir, "split", "arc.jsonl")), "an unchanged dump re-splits nothing"
    end
  end

  def test_ensure_split_cuts_a_new_code_on_demand_and_recuts_after_a_new_dump
    with_canonical do |_canonical, dir|
      fetch_dump(dir)
      splits = Nabu::Adapters::Wiktextract.ensure_split!(dir, codes: %w[crh])
      assert_equal 4, splits.fetch("crh").records
      manifest = JSON.parse(File.read(File.join(dir, "split", "manifest.json")))
      assert_includes manifest["codes"].keys, "crh", "an on-demand code joins the subscribed set"

      state_path = File.join(dir, Nabu::Adapters::Wiktextract::STATE_FILE)
      state = JSON.parse(File.read(state_path)).merge("sha256" => "a-newer-dump")
      File.write(state_path, JSON.generate(state))
      Nabu::Adapters::Wiktextract.ensure_split!(dir, codes: %w[arc])
      manifest = JSON.parse(File.read(File.join(dir, "split", "manifest.json")))
      assert_equal "a-newer-dump", manifest["dump_sha256"]
      assert_includes manifest["codes"].keys, "crh", "a new dump re-cuts every subscribed code in one pass"
    end
  end

  # New family codes (a code added to FAMILY_CODES after the last pass)
  # ride the first on-demand pass a shelf asks for, so a wave of new
  # shelves costs one pass over the dump, not one per shelf.
  def test_an_on_demand_pass_also_cuts_the_family_codes_not_yet_held
    with_canonical do |_canonical, dir|
      fetch_dump(dir)
      manifest_path = File.join(dir, "split", "manifest.json")
      manifest = JSON.parse(File.read(manifest_path))
      manifest["codes"].delete("akk")
      manifest["codes"].delete("arc")
      File.write(manifest_path, JSON.generate(manifest))
      File.delete(File.join(dir, "split", "arc.jsonl"))
      Nabu::Adapters::Wiktextract.ensure_split!(dir, codes: %w[akk])
      codes = JSON.parse(File.read(manifest_path))["codes"]
      assert_includes codes.keys, "arc", "a family code not held is cut in the same pass"
      assert_equal 5, codes.dig("arc", "records")
      assert File.file?(File.join(dir, "split", "arc.jsonl"))
    end
  end

  def test_a_shelf_without_the_dump_names_the_module_to_sync
    Dir.mktmpdir do |canonical|
      error = assert_raises(Nabu::FetchError) do
        Nabu::Adapters::WiktionaryArc.new.fetch(File.join(canonical, "wiktionary-arc"))
      end
      assert_match(/sync wiktextract/, error.message)
      assert_match(/\Awiktionary-arc: /, error.message)
    end
  end

  # --- the shelf side: placement and URN stability --------------------------------

  def test_shelf_fetch_places_its_split_under_the_old_file_name_with_a_pin
    with_canonical do |canonical, dir|
      fetch_dump(dir)
      workdir = File.join(canonical, "wiktionary-arc")
      FileUtils.mkdir_p(workdir)
      File.write(File.join(workdir, Nabu::FileFetch::STATE_FILE), "{}")
      report = Nabu::Adapters::WiktionaryArc.new.fetch(workdir)
      placed = File.join(workdir, "kaikki.org-dictionary-Aramaic.jsonl")
      assert_equal File.binread(File.join(dir, "split", "arc.jsonl")), File.binread(placed)
      pin = JSON.parse(File.read(File.join(workdir, Nabu::Adapters::WiktextractShelf::PIN_FILE)))
      assert_equal URL, pin["url"]
      assert_equal LAST_MODIFIED, pin["last_modified"]
      assert_equal 5, pin["records"]
      assert_equal report.sha, pin["sha256"]
      refute File.exist?(File.join(workdir, Nabu::FileFetch::STATE_FILE)), "the retired route's pin is gone"
      assert_equal %w[.wiktextract.json kaikki.org-dictionary-Aramaic.jsonl], Dir.children(workdir).sort

      mtime = File.mtime(placed)
      assert_match(/unchanged/, Nabu::Adapters::WiktionaryArc.new.fetch(workdir).notes)
      assert_equal mtime, File.mtime(placed)
      assert_requested :get, URL, times: 1
    end
  end

  def test_shelf_refuses_a_code_the_dump_does_not_carry
    with_canonical do |canonical, dir|
      fetch_dump(dir)
      workdir = File.join(canonical, "wiktionary-got")
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::WiktionaryGot.new.fetch(workdir) }
      assert_match(/lang_code "got"/, error.message)
    end
  end

  # THE identity check: the same-dump records parsed off the retired
  # per-language file and off the new split mint the same entry ids, URNs
  # and glosses — the collision group's positional suffixes included
  # (קריתא:noun, :2, :3, :4).
  def test_urns_are_stable_from_the_retired_route_to_the_split
    adapter = Nabu::Adapters::WiktionaryArc.new
    old = adapter.parse(adapter.discover(POSTPROCESSED).first).entries
    with_canonical do |canonical, dir|
      fetch_dump(dir)
      workdir = File.join(canonical, "wiktionary-arc")
      adapter.fetch(workdir)
      new = adapter.parse(adapter.discover(workdir).first).entries
      assert_equal %w[אתרא:noun קריתא:noun קריתא:noun:2 קריתא:noun:3 קריתא:noun:4], old.map(&:entry_id)
      assert_equal old.map(&:entry_id), new.map(&:entry_id)
      assert_equal old.map(&:gloss), new.map(&:gloss)
      assert_equal old.map(&:headword), new.map(&:headword)
      urn = ->(entry) { "urn:nabu:dict:wiktionary-arc:#{entry.entry_id}" }
      assert_equal old.map(&urn), new.map(&urn)
    end
  end
end
