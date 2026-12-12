# frozen_string_literal: true

require "zlib"
require_relative "source_read"

module Nabu
  module Adapters
    # The stardict parser family: a pure-Ruby reader of one StarDict
    # dictionary — the three files sharing a stem:
    #
    #   <stem>.ifo       the metadata, "StarDict's dict ifo file" then
    #                    key=value lines (version, bookname, wordcount,
    #                    idxfilesize, sametypesequence, idxoffsetbits …)
    #   <stem>.idx       the index: per entry the headword (UTF-8, NUL-
    #                    terminated), then its data offset and size as
    #                    big-endian unsigned 32-bit integers (64-bit
    #                    offsets when idxoffsetbits=64)
    #   <stem>.dict.dz   the article data — a gzip file carrying dictzip's
    #                    random-access extra field, which a plain gunzip
    #                    reads straight through; or an uncompressed
    #                    <stem>.dict
    #
    # Only the sametypesequence layout with ONE type letter is read (the
    # whole data block is that one field, no per-field type bytes or
    # terminators); the text types (h html, m plain, x xdxf, g pango, t
    # phonetic …) decode as UTF-8. A file set that states anything else is
    # a ParseError, never a guess. The .syn synonym file is not read (none
    # of the held StarDict sources ships one).
    #
    # Strict on shape: the .idx size must equal the .ifo's idxfilesize and
    # its entry count the wordcount; every entry's offset+size must lie
    # inside the data — a damaged set is a loud ParseError.
    #
    # Memory: the data block is gunzipped whole (a dictionary's articles,
    # 30.8 MB for Bailly 2020) and each article sliced out by its index
    # range; the index is read whole.
    class StardictReader
      MAGIC = "StarDict's dict ifo file"
      VERSIONS = %w[2.4.2 3.0.0].freeze
      TEXT_TYPES = %w[m l g t x y k w h r].freeze

      # One index entry with its article: +word+ the headword as indexed
      # (UTF-8, verbatim), +data+ the article text, +position+ its 0-based
      # place in the index.
      Article = Data.define(:word, :data, :position)

      attr_reader :info

      # +ifo_path+ names the .ifo; the .idx and .dict(.dz) are its siblings.
      def initialize(ifo_path)
        @ifo_path = ifo_path
        @stem = ifo_path.delete_suffix(".ifo")
        @info = read_info
      end

      def wordcount = Integer(@info.fetch("wordcount"))

      # The headwords in index order (the .idx alone; no article data).
      def words = index_entries.map(&:first)

      # Yields an Article per index entry, in index order.
      def each_article
        return enum_for(:each_article) unless block_given?

        data = dict_bytes
        index_entries.each_with_index do |(word, offset, size), position|
          bytes = SourceRead.slice(data, offset: offset, length: size, what: "stardict: #{@stem}.dict article")
          yield Article.new(word: word, data: SourceRead.utf8(bytes, label: "stardict: #{@stem}.dict #{word}"),
                            position: position)
        end
      end

      private

      def read_info
        lines = SourceRead.utf8_file(@ifo_path, label: "stardict ifo").delete_prefix("﻿").lines(chomp: true)
        raise Nabu::ParseError, "stardict: #{@ifo_path}: not a StarDict .ifo" unless lines.first == MAGIC

        info = lines.drop(1).reject { |line| line.strip.empty? }.to_h do |line|
          key, value = line.split("=", 2)
          raise Nabu::ParseError, "stardict: #{@ifo_path}: malformed line #{line.inspect}" if value.nil?

          [key.strip, value.strip]
        end
        check_info!(info)
        info
      end

      def check_info!(info)
        version = info["version"]
        unless VERSIONS.include?(version)
          raise Nabu::ParseError,
                "stardict: #{@ifo_path}: unsupported version #{version.inspect}"
        end

        %w[wordcount idxfilesize].each do |key|
          next if info[key].to_s.match?(/\A\d+\z/)

          raise Nabu::ParseError, "stardict: #{@ifo_path}: #{key} missing or not a number"
        end
        type = info["sametypesequence"]
        unless TEXT_TYPES.include?(type)
          raise Nabu::ParseError,
                "stardict: #{@ifo_path}: sametypesequence #{type.inspect} unsupported (one text type letter only)"
        end
        return if [nil, "32", "64"].include?(info["idxoffsetbits"])

        raise Nabu::ParseError, "stardict: #{@ifo_path}: idxoffsetbits #{info['idxoffsetbits']} unsupported"
      end

      def index_entries
        idx = SourceRead.binary_file("#{@stem}.idx", &:read).to_s
        expected = Integer(@info.fetch("idxfilesize"))
        unless idx.bytesize == expected
          raise Nabu::ParseError, "stardict: #{@stem}.idx is #{idx.bytesize} bytes, the .ifo says #{expected}"
        end

        entries = split_index(idx)
        return entries if entries.size == wordcount

        raise Nabu::ParseError, "stardict: #{@stem}.idx holds #{entries.size} entries, the .ifo says #{wordcount}"
      rescue Errno::ENOENT
        raise Nabu::ParseError, "stardict: #{@stem}.idx is missing"
      end

      def split_index(idx)
        wide = @info["idxoffsetbits"] == "64"
        pointer = wide ? 12 : 8
        layout = wide ? "Q>N" : "NN"
        entries = []
        pos = 0
        while pos < idx.bytesize
          nul = idx.index("\0".b, pos) or raise Nabu::ParseError, "stardict: #{@stem}.idx: unterminated headword"
          raw = SourceRead.slice(idx, offset: pos, length: nul - pos, what: "stardict: #{@stem}.idx headword")
          word = SourceRead.utf8(raw, label: "stardict: #{@stem}.idx headword at #{pos}")
          pointers = SourceRead.slice(idx, offset: nul + 1, length: pointer, what: "stardict: #{@stem}.idx pointers")
          entries << [word, *pointers.unpack(layout)]
          pos = nul + 1 + pointer
        end
        entries
      end

      def dict_bytes
        if File.file?("#{@stem}.dict.dz")
          SourceRead.binary_file("#{@stem}.dict.dz") { |io| Zlib::GzipReader.new(io).read.b }
        elsif File.file?("#{@stem}.dict")
          SourceRead.binary_file("#{@stem}.dict", &:read).to_s.b
        else
          raise Nabu::ParseError, "stardict: neither #{@stem}.dict.dz nor #{@stem}.dict exists"
        end
      rescue Zlib::Error => e
        raise Nabu::ParseError, "stardict: #{@stem}.dict.dz: #{e.message}"
      end
    end
  end
end
