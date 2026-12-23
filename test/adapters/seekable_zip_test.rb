# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

module Adapters
  # The in-place ZIP reader over the lnb-newspapers fixture archives: a
  # classic archive (rirt_1901_1914.zip) and a ZIP64 one
  # (riru_1895_1939.zip — written with zip -fz, so its end record and
  # every member's offset ride the ZIP64 fields, as the received
  # 517,781-member archive's do).
  class SeekableZipTest < Minitest::Test
    FIXTURES = File.expand_path("../fixtures/lnb-newspapers", __dir__)
    CLASSIC = File.join(FIXTURES, "rirt_1901_1914.zip")
    ZIP64 = File.join(FIXTURES, "riru_1895_1939.zip")
    Z = Nabu::Adapters::SeekableZip

    def names(path, **)
      Z.open(path, **) { |zip| zip.each_entry.map { |entry| entry.name.dup.force_encoding("UTF-8") } }
    end

    def test_classic_archive_lists_its_members_in_directory_order
      assert_equal %w[1906/rirt1906n007-008_003_plaintext_s02.txt 1906/rirt1906n007-008_003_plaintext_s03.txt],
                   names(CLASSIC)
    end

    def test_zip64_archive_reads_the_zip64_end_record_and_offsets
      Z.open(ZIP64) do |zip|
        assert_equal 5, zip.entry_count
        entries = zip.each_entry.to_a
        assert_equal "1906/riru1906n18_001_plaintext_s01.txt", entries.first.name
        text = zip.read(entries.last).force_encoding("UTF-8")
        assert text.start_with?("title: "), text[0, 40]
        assert_includes text, "fileName: riru1935s01n001_001_plaintext_s04.txt"
      end
    end

    def test_a_tiny_chunk_streams_the_directory_identically
      assert_equal names(ZIP64), names(ZIP64, chunk: 7)
      assert_equal names(CLASSIC), names(CLASSIC, chunk: 1)
    end

    def test_extract_reads_a_kept_entry_off_a_bare_handle
      entry, expected = Z.open(CLASSIC) do |zip|
        first = zip.each_entry.first
        [first, zip.read(first)]
      end
      bytes = File.open(CLASSIC, "rb") { |io| Z.extract(io, entry) }
      assert_equal expected, bytes
      assert_includes bytes.force_encoding("UTF-8"), "Sommer-Abend."
    end

    def test_a_wrong_crc_is_refused
      entry = Z.open(CLASSIC) { |zip| zip.each_entry.first }
      error = assert_raises(Z::Error) do
        File.open(CLASSIC, "rb") { |io| Z.extract(io, entry.with(crc32: entry.crc32 ^ 1)) }
      end
      assert_match(/crc mismatch/, error.message)
    end

    def test_a_file_that_is_no_zip_is_refused
      Dir.mktmpdir do |dir|
        path = File.join(dir, "not.zip")
        FileUtils.cp(File.join(FIXTURES, "README.md"), path)
        error = assert_raises(Z::Error) { Z.open(path) { flunk "opened a non-zip" } }
        assert_match(/end-of-central-directory record not found/, error.message)
      end
    end

    def test_a_truncated_archive_is_refused
      Dir.mktmpdir do |dir|
        path = File.join(dir, "cut.zip")
        bytes = File.binread(ZIP64)
        File.binwrite(path, bytes[0, 200] + bytes[-120..])
        assert_raises(Z::Error) { Z.open(path) { |zip| zip.each_entry.to_a } }
      end
    end
  end
end
