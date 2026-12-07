# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "nabu/ops/reconstruction/pins"

# Pinned downloads: an adapter declaring a sha256 pin, and the digests its
# fetch arm records in the canonical tree's state files — the record the
# reference manifest carries and the receiving verify compares exactly.
class ReconstructionPinsTest < Minitest::Test
  Pins = Nabu::Ops::Reconstruction::Pins
  SHA = "a" * 64

  class PinnedAdapter
    ZIP_SHA256 = "fb32b7ff4bcfc433f1234aff8134096f524c9a32accbfdf0a072df4a5f019b65"
  end

  class ListPinnedAdapter
    SHARD_SHA256 = { "one" => "b" * 64 }.freeze
  end

  class UnpinnedAdapter
    LABEL_SHA256 = "not a digest"
    URL = "https://example.org"
  end

  def setup
    @tmp = Dir.mktmpdir("nabu-pins")
  end

  def teardown
    FileUtils.remove_entry(@tmp)
  end

  def state(rel, data)
    path = File.join(@tmp, rel)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, JSON.generate(data))
  end

  def test_an_adapter_is_pinned_by_a_sha256_constant_holding_a_digest
    assert Pins.pinned?(PinnedAdapter)
    assert Pins.pinned?(ListPinnedAdapter)
    refute Pins.pinned?(UnpinnedAdapter), "a SHA256-named constant that holds no digest pins nothing"
  end

  def test_the_real_arms_state_files_match_the_glob
    assert File.fnmatch?(".*-fetch.json", Nabu::ZipFetch::STATE_FILE, File::FNM_DOTMATCH)
    assert File.fnmatch?(".*-fetch.json", Nabu::FileFetch::STATE_FILE, File::FNM_DOTMATCH)
  end

  def test_read_collects_recorded_digests_at_the_top_and_one_level_down
    state(".zip-fetch.json", "sha256" => SHA, "url" => "u")
    state("lane/.file-fetch.json", "sha256" => "c" * 64)
    state(".attic/old/.zip-fetch.json", "sha256" => "d" * 64)
    state(".git-fetch.json", "head" => "abc")

    assert_equal({ ".zip-fetch.json" => SHA, "lane/.file-fetch.json" => "c" * 64 }, Pins.read(@tmp))
    assert_empty Pins.read(File.join(@tmp, "absent"))
  end
end
