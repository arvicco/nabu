# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"
require "yaml"
require "nabu/ops/reconstruction/manifest"
require "nabu/ops/reconstruction/backup_set"
require "nabu/ops/reconstruction/scope"

# `nabu reconstruct manifest` / `reconstruct check`: the portable reference
# manifest — census, per-source counts + transport + canary, and content
# digests of the carried trees — and the arrival check that re-digests the
# trees on the receiving box. In-memory catalog (the verify fixture
# pattern); planted temp trees for the digests.
class ReconstructionManifestTest < Minitest::Test
  include StoreTestDB

  Manifest = Nabu::Ops::Reconstruction::Manifest
  Verify = Nabu::Ops::Reconstruction::Verify

  def entry(slug, wired: true)
    Nabu::SourceRegistry::Entry.new(slug: slug, adapter_class_name: "TestAdapter", wired: wired,
                                    sync_policy: "manual")
  end

  def setup
    @catalog = store_test_db
    @tmp = Dir.mktmpdir("nabu-reconstruct-manifest")
    @canonical = File.join(@tmp, "canonical")
    @registry = Nabu::SourceRegistry.new([entry("greek"), entry("chinese"), entry("dict"),
                                          entry("offline", wired: false)])
    load_source("greek", [["urn:g:1", "grc", ["short", "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος οὐλομένην, ἣ μυρί᾽"]],
                          ["urn:g:2", "grc", ["ἄνδρα μοι ἔννεπε"]]])
    load_source("chinese", [["urn:c:1", "lzh", ["天地玄黃宇宙洪荒日月盈昃辰宿列張寒來暑往秋收冬藏閏餘成歲律呂調陽"]]])
    dict = Nabu::Store::Source.create(slug: "dict", name: "Dict", adapter_class: "TestAdapter",
                                      license_class: "open")
    @catalog[:dictionaries].insert(source_id: dict.id, slug: "dict-lex", title: "Lex", language: "grc")
  end

  def teardown
    FileUtils.remove_entry(@tmp)
  end

  def load_source(slug, documents)
    source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    docs = documents.map do |urn, language, texts|
      doc = Nabu::Document.new(urn: urn, title: urn, language: language, canonical_path: "#{urn}.xml")
      texts.each_with_index do |text, i|
        doc << Nabu::Passage.new(urn: "#{urn}:#{i}", sequence: i, language: language, text: text,
                                 text_normalized: Nabu::Normalize.search_form(text, language: language))
      end
      doc
    end
    Nabu::Store::Loader.new(db: @catalog, source: source).load(docs)
  end

  def plant(relpath, content)
    path = File.join(@tmp, relpath)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
    path
  end

  def build(entry_paths: [], trees: true, absent_layers: [], **extra)
    Manifest.new(registry: @registry, catalog: @catalog, entry_paths: entry_paths, root: @tmp,
                 canonical_dir: @canonical, commit: "abc123", as_of: "2026-11-17", trees: trees,
                 absent_layers: absent_layers, **extra).build
  end

  # --- the whole holding ----------------------------------------------------

  def test_non_public_sources_and_modules_are_recorded_and_flagged
    @registry = Nabu::SourceRegistry.new(
      @registry.each_source.to_a +
        [Nabu::SourceRegistry::Entry.new(slug: "gated", adapter_class_name: "TestAdapter", wired: true,
                                         sync_policy: "manual", availability: "blocked"),
         Nabu::SourceRegistry::Entry.new(slug: "lects", adapter_class_name: "TestAdapter", wired: true,
                                         sync_policy: "manual", kind: "module")]
    )
    manifest = build

    assert_equal %w[chinese dict gated greek lects], manifest["sources"].keys
    assert_equal "module", manifest["sources"]["lects"]["kind"]
    refute manifest["sources"]["gated"].key?("kind")
    assert_equal 3, manifest["census"]["live_sources"], "the census keeps the published public-only count"
    assert_equal manifest, YAML.safe_load(Manifest.render(manifest))
    assert_equal false, manifest["sources"]["lects"]["tree"], "no canonical/lects on the reference: said so"
    refute manifest["sources"]["gated"].key?("tree"), "only a module row carries the tree flag"

    FileUtils.mkdir_p(File.join(@canonical, "lects"))
    File.write(File.join(@canonical, "lects", "lects.yml"), "x")
    refute build["sources"]["lects"].key?("tree"), "a module tree held on the reference needs no flag"
  end

  # A crawl's loaded count is not what its tree holds: the manifest records
  # the held count beside it, for the receiver to compare after its rebuild.
  def test_a_crawl_source_records_held_beside_loaded
    manifest = build(held_count: ->(slug) { slug == "greek" ? 7 : nil })

    assert_equal 7, manifest["sources"]["greek"]["held"]
    assert_equal 2, manifest["sources"]["greek"]["documents"]
    refute manifest["sources"]["chinese"].key?("held")
    text = Manifest.render(manifest)
    assert_match(/^    held: 7$/, text)
    assert_equal manifest, YAML.safe_load(text)
  end

  # A pinned download's recorded digests ride its row: the receiver
  # compares them with no tolerance.
  def test_a_pinned_source_records_its_fetch_state_digests
    pins = { ".zip-fetch.json" => "a" * 64 }
    manifest = build(pins: ->(slug) { slug == "greek" ? pins : nil })

    assert_equal pins, manifest["sources"]["greek"]["pins"]
    refute manifest["sources"]["chinese"].key?("pins")
    text = Manifest.render(manifest)
    assert_match(/^    pins: \{"\.zip-fetch\.json": "a{64}"\}$/, text)
    assert_equal manifest, YAML.safe_load(text)
  end

  def test_the_default_pin_reader_reads_a_pinned_adapters_tree
    plant("canonical/greek/.zip-fetch.json", JSON.generate("sha256" => "b" * 64))
    pinned = Class.new { const_set(:ZIP_SHA256, "c" * 64) }
    Object.const_set(:ManifestPinnedTestAdapter, pinned) unless Object.const_defined?(:ManifestPinnedTestAdapter)
    @registry = Nabu::SourceRegistry.new([Nabu::SourceRegistry::Entry.new(
      slug: "greek", adapter_class_name: "ManifestPinnedTestAdapter", wired: true, sync_policy: "manual"
    ), entry("chinese")])
    manifest = build

    assert_equal({ ".zip-fetch.json" => "b" * 64 }, manifest["sources"]["greek"]["pins"])
    refute manifest["sources"]["chinese"].key?("pins"), "an unpinned adapter records no pins"
  end

  # The export digests the COPY it wrote, not the live tree: whatever
  # changed under a live writer after its rsync, the manifest describes
  # the bytes that travel.
  def test_trees_digest_under_the_digest_root_at_their_repo_relative_paths
    plant("local/ledger.txt", "live")
    plant("drive/local/ledger.txt", "copy")
    trees = build(entry_paths: [File.join(@tmp, "local")], digest_root: File.join(@tmp, "drive"))["trees"]

    assert_equal "local", trees.first["path"]
    assert_equal Manifest.digest(File.join(@tmp, "drive", "local"))["sha256"], trees.first["sha256"]
  end

  # --- digests --------------------------------------------------------------

  def test_a_file_digests_as_the_sha256_of_its_contents
    path = plant("vectors.sqlite3", "vec")

    assert_equal({ "bytes" => 3, "files" => 1, "sha256" => Digest::SHA256.hexdigest("vec") },
                 Manifest.digest(path))
  end

  def test_a_directory_digests_over_sorted_relpath_lines
    plant("local/b.txt", "bee")
    plant("local/a/z.txt", "zed")
    lines = ["a/z.txt\t#{Digest::SHA256.hexdigest('zed')}\n", "b.txt\t#{Digest::SHA256.hexdigest('bee')}\n"]

    assert_equal({ "bytes" => 6, "files" => 2, "sha256" => Digest::SHA256.hexdigest(lines.join) },
                 Manifest.digest(File.join(@tmp, "local")))
  end

  def test_the_directory_digest_is_independent_of_creation_order
    plant("one/b.txt", "bee")
    plant("one/a.txt", "ay")
    plant("two/a.txt", "ay")
    plant("two/b.txt", "bee")

    assert_equal Manifest.digest(File.join(@tmp, "one")), Manifest.digest(File.join(@tmp, "two"))
  end

  def test_symlinks_hash_their_target_string_never_the_target
    plant("tree/real.txt", "real")
    File.symlink("real.txt", File.join(@tmp, "tree", "link"))
    File.symlink("/nowhere/dangling", File.join(@tmp, "tree", "dangling"))
    digest = Manifest.digest(File.join(@tmp, "tree"))
    lines = ["dangling\t#{Digest::SHA256.hexdigest('/nowhere/dangling')}\n",
             "link\t#{Digest::SHA256.hexdigest('real.txt')}\n",
             "real.txt\t#{Digest::SHA256.hexdigest('real')}\n"]

    assert_equal 3, digest["files"]
    assert_equal Digest::SHA256.hexdigest(lines.join), digest["sha256"]
  end

  def test_an_absent_path_digests_as_nil
    assert_nil Manifest.digest(File.join(@tmp, "nope"))
  end

  # --- build ----------------------------------------------------------------

  def test_the_manifest_carries_reference_census_and_per_source_rows
    manifest = build

    assert_equal 1, manifest["schema"]
    assert_equal({ "commit" => "abc123", "as_of" => "2026-11-17" }, manifest["reference"])
    assert_equal({ "documents" => 3, "passages" => 4, "language_codes" => 2, "live_sources" => 3 },
                 manifest["census"])
    assert_equal %w[chinese dict greek], manifest["sources"].keys
    assert_equal 2, manifest["sources"]["greek"]["documents"]
    assert_equal 3, manifest["sources"]["greek"]["passages"]
    assert_equal 0, manifest["sources"]["dict"]["documents"]
    assert_nil manifest["sources"]["dict"]["canary"], "a dictionary shelf has no passage to sample"
  end

  # The reference's own absent capability layers ride the manifest so the
  # receiving box's verify can tell a shared gap (parity) from a fresh one.
  def test_the_manifest_records_the_references_absent_capability_layers
    assert_equal({ "absent" => [] }, build["capability_homes"])
    manifest = build(absent_layers: %w[meter_shelf dates_shelf])

    assert_equal({ "absent" => %w[dates_shelf meter_shelf] }, manifest["capability_homes"])
    text = Manifest.render(manifest)
    assert_match(/^capability_homes: \{absent: \["dates_shelf", "meter_shelf"\]\}$/, text)
    assert_equal manifest, YAML.safe_load(text)
  end

  def test_canaries_are_verifys_own_sample_and_phrase
    manifest = build

    %w[greek chinese].each do |slug|
      source_id = @catalog[:sources].where(slug: slug).get(:id)
      sample = Verify.sample_passage(@catalog, source_id)
      assert_equal({ "urn" => sample[:urn], "phrase" => Verify.phrase(sample[:text_search]) },
                   manifest["sources"][slug]["canary"])
    end
    assert_equal "urn:g:1:1", manifest["sources"]["greek"]["canary"]["urn"],
                 "the first passage over MIN_SAMPLE chars, not the first passage"
  end

  def test_transport_is_carried_only_for_a_whole_canonical_tree_in_the_set
    entries = [File.join(@canonical, "greek"), File.join(@canonical, "chinese", ".attic")]
    sources = build(entry_paths: entries, trees: false)["sources"]

    assert_equal "carried", sources["greek"]["transport"]
    assert_equal "resynced", sources["chinese"]["transport"], "an attic subtree is not the tree"
    assert_equal "resynced", sources["dict"]["transport"]
  end

  def test_trees_are_repo_relative_digests_and_skippable
    plant("local/ledger.txt", "rows")
    plant("canonical/greek/a.xml", "<a/>")
    entries = [File.join(@tmp, "local"), File.join(@canonical, "greek")]

    trees = build(entry_paths: entries)["trees"]
    assert_equal(%w[local canonical/greek], trees.map { |tree| tree["path"] })
    assert_equal Manifest.digest(File.join(@tmp, "local")).merge("path" => "local"), trees.first
    assert_equal [], build(entry_paths: entries, trees: false)["trees"]
  end

  def test_render_round_trips_through_yaml_in_the_frozen_shape
    plant("local/ledger.txt", "rows")
    manifest = build(entry_paths: [File.join(@tmp, "local")])
    text = Manifest.render(manifest)

    assert_equal manifest, YAML.safe_load(text)
    assert_match(/^schema: 1$/, text)
    assert_match(/^reference: \{commit: "abc123", as_of: "2026-11-17"\}$/, text)
    assert_match(/^  - \{path: "local", bytes: 4, files: 1, sha256: "\h{64}"\}$/, text)
    assert_match(/^    canary: \{urn: "urn:g:1:1", phrase: "\\"/, text)
  end

  # An export's record says what it is (whole), the reference box's
  # database size (the receiver's rebuild disk figure) and the licence
  # grants of the sources it carries — terms with newlines and quotes
  # round-trip intact.
  def test_an_export_record_carries_whole_the_database_size_and_the_grants
    grants = { "greek" => { "grant" => { "source" => "greek", "how" => "typed", "at" => "2026-07-23",
                                         "terms" => "fetch for research;\nno \"redistribution\"" },
                            "provenance" => { "grantor" => "a library", "date" => "2026-07-20" } } }
    manifest = build(whole: true, db_bytes: 123_456, grants: grants)
    text = Manifest.render(manifest)

    assert_equal manifest, YAML.safe_load(text)
    assert_match(/^whole: true$/, text)
    assert_match(/^db: \{bytes: 123456\}$/, text)
    assert_equal grants, YAML.safe_load(text)["grants"]

    plain = Manifest.render(build)
    refute_match(/^(whole|db|grants):/, plain, "a stand-alone manifest carries none of them")
    combined = Manifest.render(build(whole: false))
    assert_match(/^whole: false$/, combined, "an export of the combined set says so")
    assert_equal false, YAML.safe_load(combined)["whole"]
  end

  # A scoped export's record names its scope: a receiving box finds the
  # export of the scope it asks for on its mounted drives by it.
  def test_a_scoped_export_record_names_its_scope
    scoped = build(whole: false, scope: "greek,instance")
    text = Manifest.render(scoped)

    assert_match(/^scope: "greek,instance"$/, text)
    assert_equal scoped, YAML.safe_load(text)
    refute_match(/^scope:/, Manifest.render(build(whole: true)))
  end

  def test_yaml_ambiguous_slugs_render_quoted
    @registry = Nabu::SourceRegistry.new([entry("yes"), entry("plain-slug")])
    text = Manifest.render(build)

    assert_equal %w[plain-slug yes], YAML.safe_load(text)["sources"].keys
  end

  def test_write_and_load_round_trip
    manifest = build
    path = File.join(@tmp, "out", "manifest.yml")
    Manifest.write(manifest, path)

    assert_equal manifest, Manifest.load(path)
  end

  # --- check ----------------------------------------------------------------

  def test_check_reports_ok_mismatch_and_absent
    plant("local/ledger.txt", "rows")
    plant("canonical/greek/a.xml", "<a/>")
    plant("canonical/chinese/b.xml", "<b/>")
    entries = %w[local canonical/greek canonical/chinese].map { |rel| File.join(@tmp, rel) }
    manifest = build(entry_paths: entries)
    File.write(File.join(@tmp, "canonical", "greek", "a.xml"), "<A/>")
    FileUtils.remove_entry(File.join(@canonical, "chinese"))

    rows = Manifest.check(manifest, root: @tmp)
    assert_equal({ "local" => :ok, "canonical/greek" => :mismatch, "canonical/chinese" => :absent },
                 rows.to_h { |row| [row.path, row.status] })
    text = Manifest.render_check(rows)
    assert_match(/ok\s+local/, text)
    assert_match(%r{MISMATCH\s+canonical/greek}, text)
    assert_match(%r{ABSENT\s+canonical/chinese}, text)
  end

  # A record written before the vectors moved into local/ carries them as
  # their own tree at db/vectors.sqlite3, local/ recorded without them. A
  # drive still holds them there; a receiving checkout holds them at
  # local/vectors.sqlite3 — both check clean against the same record.
  def test_an_old_records_vectors_tree_checks_at_either_place
    plant("drive/local/ledger.txt", "rows")
    plant("drive/db/vectors.sqlite3", "vec")
    manifest = { "trees" => [
      { "path" => "local", "kind" => "instance" }.merge(Manifest.digest(File.join(@tmp, "drive", "local"))),
      { "path" => "db/vectors.sqlite3", "kind" => "vectors" }
        .merge(Manifest.digest(File.join(@tmp, "drive", "db", "vectors.sqlite3")))
    ] }
    assert_equal %i[ok ok], Manifest.check(manifest, root: File.join(@tmp, "drive")).map(&:status)

    plant("box/local/ledger.txt", "rows")
    plant("box/local/vectors.sqlite3", "vec")
    plant("box/local/vectors.sqlite3-shm", "index")
    assert_equal %i[ok ok], Manifest.check(manifest, root: File.join(@tmp, "box")).map(&:status)

    assert_equal "local/vectors.sqlite3", Manifest.landing("db/vectors.sqlite3")
    assert_equal "canonical/x", Manifest.landing("canonical/x")
  end

  # Only beside such a tree is local/ compared without the vectors.
  def test_a_current_records_local_tree_holds_the_vectors
    plant("local/ledger.txt", "rows")
    plant("local/vectors.sqlite3", "vec")
    manifest = { "trees" => [{ "path" => "local" }.merge(Manifest.digest(File.join(@tmp, "local")))] }
    plant("box/local/ledger.txt", "rows")

    assert_equal [:mismatch], Manifest.check(manifest, root: File.join(@tmp, "box")).map(&:status)
  end

  def test_check_on_another_root_passes_when_the_bytes_arrived_intact
    plant("local/ledger.txt", "rows")
    manifest = build(entry_paths: [File.join(@tmp, "local")])
    other = File.join(@tmp, "other-box")
    FileUtils.mkdir_p(other)
    FileUtils.cp_r(File.join(@tmp, "local"), other)

    assert_equal [:ok], Manifest.check(manifest, root: other).map(&:status)
  end

  # --- a scope: one full record, part of it checked ----------------------------

  Entry = Nabu::Ops::Reconstruction::BackupSet::Entry
  Scope = Nabu::Ops::Reconstruction::Scope

  def set_entries
    [Entry.new(path: File.join(@tmp, "local"), reason: "", bytes: nil, kind: "instance"),
     Entry.new(path: File.join(@canonical, "greek"), reason: "", bytes: nil, kind: "crawls", slug: "greek"),
     Entry.new(path: File.join(@canonical, "chinese"), reason: "", bytes: nil, kind: "manual", slug: "chinese")]
  end

  def plant_set
    plant("local/ledger.txt", "rows")
    plant("canonical/greek/a.xml", "<a/>")
    plant("canonical/greek/b.xml", "<b/>")
    plant("canonical/chinese/c.xml", "<c/>")
  end

  def scope(text) = Scope.parse(text, registry: @registry)

  # A partial copy: only greek travelled to the other box.
  def partial_copy
    other = File.join(@tmp, "other-box")
    FileUtils.mkdir_p(File.join(other, "canonical"))
    FileUtils.cp_r(File.join(@canonical, "greek"), File.join(other, "canonical"))
    other
  end

  def test_tree_rows_name_their_path_class_and_source
    plant_set
    trees = build(entries: set_entries, entry_paths: nil)["trees"]

    assert_equal([%w[local instance], %w[canonical/greek crawls], %w[canonical/chinese manual]],
                 trees.map { |tree| [tree["path"], tree["kind"]] })
    assert_equal "greek", trees[1]["source"]
    manifest = build(entries: set_entries, entry_paths: nil)
    assert_equal manifest, YAML.safe_load(Manifest.render(manifest))
  end

  def test_a_scoped_check_of_a_correct_partial_copy_reads_correct
    plant_set
    manifest = build(entries: set_entries, entry_paths: nil)
    other = partial_copy

    assert_equal %i[absent ok absent], Manifest.check(manifest, root: other).map(&:status),
                 "unscoped, the partial copy reads broken"
    rows = Manifest.check(manifest, root: other, scope: scope("greek"))
    assert_equal({ "canonical/greek" => :ok }, rows.to_h { |row| [row.path, row.status] })
    text = Manifest.render_check(rows, scope: scope("greek"), total: manifest["trees"].size)
    assert_match(/scope greek: 1 of 3 tree\(s\)/, text)
    assert_match(/summary: 1 ok, 0 mismatched or absent; 2 outside the scope not compared/, text)
  end

  def test_a_scoped_check_catches_a_missing_short_or_changed_file_inside_the_scope
    plant_set
    manifest = build(entries: set_entries, entry_paths: nil)

    missing = partial_copy
    FileUtils.rm(File.join(missing, "canonical", "greek", "b.xml"))
    rows = Manifest.check(manifest, root: missing, scope: scope("crawls"))
    assert_equal [:mismatch], rows.map(&:status)
    assert_match(%r{MISMATCH\s+canonical/greek.*1 file fewer, 4 B fewer}, Manifest.render_check(rows))
    FileUtils.remove_entry(missing)

    short = partial_copy
    File.write(File.join(short, "canonical", "greek", "a.xml"), "<a")
    assert_equal [:mismatch], Manifest.check(manifest, root: short, scope: scope("greek")).map(&:status)
    FileUtils.remove_entry(short)

    changed = partial_copy
    File.write(File.join(changed, "canonical", "greek", "a.xml"), "<A/>")
    rows = Manifest.check(manifest, root: changed, scope: scope("greek"))
    assert_equal [:mismatch], rows.map(&:status)
    assert_match(/same size, different content/, Manifest.render_check(rows))
  end

  def test_an_old_record_without_tags_is_scoped_by_its_paths
    plant_set
    manifest = build(entry_paths: set_entries.map(&:path))
    rows = Manifest.check(manifest, root: partial_copy, scope: scope("greek"))

    assert_equal({ "canonical/greek" => :ok }, rows.to_h { |row| [row.path, row.status] })
    assert_equal ["local"], Manifest.check(manifest, root: @tmp, scope: scope("instance")).map(&:path)
  end

  # A scoped export digests only its part; the record keeps the earlier
  # digests of everything else (or marks it undigested), so the record
  # stays the one full truth.
  def test_a_scoped_record_merges_the_earlier_digests_and_marks_the_rest_undigested
    plant_set
    first = build(entries: set_entries, entry_paths: nil, digest_scope: scope("instance"))
    by_path = first["trees"].to_h { |tree| [tree["path"], tree] }
    assert by_path["local"]["sha256"]
    assert_nil by_path["canonical/greek"]["sha256"], "not digested by this export, no earlier digest"
    assert_equal [:undigested], Manifest.check(first, root: @tmp, scope: scope("greek")).map(&:status)

    second = build(entries: set_entries, entry_paths: nil, digest_scope: scope("greek"),
                   previous_trees: first["trees"])
    assert_equal by_path["local"]["sha256"], second["trees"].first["sha256"], "the earlier digest is kept"
    assert_equal [:ok], Manifest.check(second, root: @tmp, scope: scope("instance,greek")).map(&:status).uniq
    assert_equal second, YAML.safe_load(Manifest.render(second))
  end

  def test_the_check_command_takes_a_scope
    plant_set
    path = File.join(@tmp, "manifest.yml")
    Manifest.write(build(entries: set_entries, entry_paths: nil), path)
    other = File.join(@tmp, "other-box")
    FileUtils.mkdir_p(other)
    FileUtils.cp_r(File.join(@tmp, "local"), other)

    out, = capture_io { Nabu::CLI.start(["reconstruct", "check", path, "--root", other, "--scope", "instance"]) }
    assert_match(/scope instance: 1 of 3 tree\(s\)/, out)
    assert_match(/summary: 1 ok, 0 mismatched or absent; 2 outside the scope not compared/, out)
  end

  def test_verify_refuses_a_scope_without_a_reference
    _out, err = capture_io do
      assert_raises(SystemExit) { Nabu::CLI.start(%w[reconstruct verify --scope instance]) }
    end
    assert_match(/--scope compares part of a reference — give --against MANIFEST/, err)
  end

  def test_the_check_command_exits_nonzero_on_a_mismatch
    plant("local/ledger.txt", "rows")
    path = File.join(@tmp, "manifest.yml")
    Manifest.write(build(entry_paths: [File.join(@tmp, "local")]), path)

    out, = capture_io { Nabu::CLI.start(["reconstruct", "check", path, "--root", @tmp]) }
    assert_match(/ok\s+local/, out)

    File.write(File.join(@tmp, "local", "ledger.txt"), "ROWS")
    error = assert_raises(SystemExit) do
      capture_io { Nabu::CLI.start(["reconstruct", "check", path, "--root", @tmp]) }
    end
    refute_equal 0, error.status
  end
end
