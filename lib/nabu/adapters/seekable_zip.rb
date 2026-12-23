# frozen_string_literal: true

require "zlib"

require_relative "source_read"

module Nabu
  module Adapters
    # A ZIP archive read IN PLACE through an open file handle: the central
    # directory streamed from disk in bounded chunks, one member inflated at
    # a time by seeking to its local header. Nothing is unpacked and the
    # archive is never read whole — the reader for archives too big to hold
    # in memory (Nabu::ZipReader takes the whole archive as one String, the
    # right shape for the small per-work zips it was built for).
    #
    # Read order as ZipReader's, for the same reasons (see its class note):
    # End-Of-Central-Directory record → central directory → local headers;
    # never a forward scan for PK\x03\x04. Unlike ZipReader it reads ZIP64:
    # an archive of more than 65,535 members (the National Library of
    # Latvia's newspaper archives hold up to 517,781) records its true
    # member count, directory size and offset only in the ZIP64 end record,
    # found through the ZIP64 locator just before the classic EOCD; a
    # member's sizes or offset past 4 GiB ride its 0x0001 extra field.
    #
    # Every field is read by unpack at a checked offset: each buffer comes
    # from #read_at, which refuses a short read, and a record's variable
    # part is made available before it is read.
    #
    # Member names stay BINARY (callers decode). Methods 0 (stored) and 8
    # (deflate) only; the CRC-32 is checked on every read. Any structural
    # defect raises SeekableZip::Error, which each caller maps onto its own
    # contract (a refusal at the drop, a quarantine at parse).
    #
    #   SeekableZip.open(path) do |zip|
    #     zip.each_entry { |entry| bytes = zip.read(entry) if wanted?(entry.name) }
    #   end
    class SeekableZip
      class Error < Nabu::Error; end

      # A central-directory entry (sizes and offset as the central directory
      # states them, ZIP64-widened; +name+ binary).
      Entry = Data.define(:name, :compression, :crc32, :compressed_size, :uncompressed_size, :local_header_offset)

      EOCD_SIGNATURE = "PK\x05\x06".b
      ZIP64_LOCATOR_SIGNATURE = "PK\x06\x07".b
      ZIP64_EOCD_SIGNATURE = "PK\x06\x06".b
      CENTRAL_SIGNATURE = "PK\x01\x02".b
      LOCAL_SIGNATURE = "PK\x03\x04".b
      EOCD_MIN_SIZE = 22
      ZIP64_LOCATOR_SIZE = 20
      ZIP64_EOCD_SIZE = 56
      MAX_COMMENT = 0xFFFF
      CENTRAL_FIXED = 46
      LOCAL_FIXED = 30
      SENTINEL_32 = 0xFFFFFFFF
      ZIP64_EXTRA_ID = 0x0001
      CHUNK = 1 << 20
      METHOD_STORED = 0
      METHOD_DEFLATE = 8

      # Open +path+, yield the reader, close the handle. +chunk+: the
      # directory read size.
      def self.open(path, chunk: CHUNK)
        SourceRead.binary_file(path) { |io| yield new(io, chunk: chunk) }
      end

      # One member's bytes straight off an open handle, given its central-
      # directory facts — no end-record search, no directory pass: the read
      # for a caller that kept an Entry from an earlier directory walk.
      # BINARY, CRC-checked.
      def self.extract(io, entry)
        header = read_at(io, entry.local_header_offset, LOCAL_FIXED)
        raise Error, "bad local file header for #{entry.name.inspect}" unless field(header, 0, "a4") == LOCAL_SIGNATURE

        data_start = entry.local_header_offset + LOCAL_FIXED + field(header, 26, "v") + field(header, 28, "v")
        output = inflate(read_at(io, data_start, entry.compressed_size), entry)
        return output if entry.crc32.zero? || Zlib.crc32(output) == entry.crc32

        raise Error, "crc mismatch (#{entry.name.inspect})"
      end

      # Exactly +length+ bytes of +io+ from +offset+, or Error.
      def self.read_at(io, offset, length)
        raise Error, "read past the end of the archive (#{offset}+#{length})" if offset + length > io.size

        io.seek(offset)
        bytes = io.read(length).to_s.b
        raise Error, "short read at #{offset}+#{length}" unless bytes.bytesize == length

        bytes
      end

      # One fixed-width field of +bytes+ at +offset+ (unpack +format+).
      def self.field(bytes, offset, format) = bytes.unpack1(format, offset: offset)

      def self.inflate(compressed, entry)
        case entry.compression
        when METHOD_STORED then compressed
        when METHOD_DEFLATE
          inflater = Zlib::Inflate.new(-Zlib::MAX_WBITS)
          begin
            inflater.inflate(compressed)
          ensure
            inflater.close
          end
        else raise Error, "unsupported compression method #{entry.compression} (#{entry.name.inspect})"
        end
      rescue Zlib::Error => e
        raise Error, "inflate failed (#{entry.name.inspect}): #{e.message}"
      end
      private_class_method :read_at, :field, :inflate

      # +io+: an open binary, seekable handle (the caller owns closing it).
      def initialize(io, chunk: CHUNK)
        @io = io
        @size = io.size
        @chunk = chunk
        @entry_count, @directory_size, @directory_offset = locate_directory
      end

      # The member count the end record declares.
      attr_reader :entry_count

      # Every member in central-directory order, the directory read from disk
      # +chunk+ bytes at a time. Without a block, an Enumerator.
      def each_entry
        return enum_for(:each_entry) unless block_given?

        stream = DirectoryStream.new(self, @directory_offset, @directory_size, @chunk)
        @entry_count.times do
          stream.need(CENTRAL_FIXED)
          raise Error, "bad central directory header" unless stream.field(0, "a4") == CENTRAL_SIGNATURE

          name_len = stream.field(28, "v")
          extra_len = stream.field(30, "v")
          record = CENTRAL_FIXED + name_len + extra_len + stream.field(32, "v")
          stream.need(record)
          entry = central_entry(stream, name_len, extra_len)
          stream.advance(record)
          yield entry
        end
      end

      # The member's decompressed bytes (BINARY), CRC-checked.
      def read(entry) = self.class.extract(@io, entry)

      # Exactly +length+ bytes of the archive from +offset+ (DirectoryStream's read).
      def bytes_at(offset, length) = self.class.send(:read_at, @io, offset, length)

      # The central directory as a byte stream: a buffer of unread bytes
      # refilled +chunk+ bytes at a time, fields read relative to a cursor.
      class DirectoryStream
        def initialize(zip, offset, size, chunk)
          @zip = zip
          @position = offset
          @remaining = size
          @chunk = chunk
          @buffer = "".b
          @cursor = 0
        end

        # Make at least +count+ unread bytes available at the cursor.
        def need(count)
          return if @buffer.bytesize - @cursor >= count

          @buffer = @buffer.unpack1("a*", offset: @cursor)
          @cursor = 0
          while @buffer.bytesize < count
            raise Error, "central directory truncated" if @remaining <= 0

            take = [@chunk, @remaining].min
            @buffer << @zip.bytes_at(@position, take)
            @position += take
            @remaining -= take
          end
        end

        def field(offset, format) = @buffer.unpack1(format, offset: @cursor + offset)

        def advance(count)
          @cursor += count
        end
      end

      private

      # [member count, directory size, directory offset] from the end
      # records — the ZIP64 record when its locator precedes the EOCD.
      def locate_directory
        eocd = find_eocd
        tail = bytes_at(eocd, EOCD_MIN_SIZE)
        zip64 = zip64_directory(eocd)
        return zip64 if zip64

        size = u(tail, 12, "V")
        offset = u(tail, 16, "V")
        raise Error, "ZIP64 sentinels without a ZIP64 end record" if [size, offset].include?(SENTINEL_32)

        [u(tail, 10, "v"), size, offset]
      end

      def zip64_directory(eocd)
        return nil if eocd < ZIP64_LOCATOR_SIZE

        locator = bytes_at(eocd - ZIP64_LOCATOR_SIZE, ZIP64_LOCATOR_SIZE)
        return nil unless u(locator, 0, "a4") == ZIP64_LOCATOR_SIGNATURE

        record = bytes_at(u(locator, 8, "Q<"), ZIP64_EOCD_SIZE)
        raise Error, "bad ZIP64 end-of-central-directory record" unless u(record, 0, "a4") == ZIP64_EOCD_SIGNATURE

        [u(record, 32, "Q<"), u(record, 40, "Q<"), u(record, 48, "Q<")]
      end

      # The LAST EOCD signature in the tail whose comment reaches the end of
      # the file exactly (the ZipReader rule, without its trailer tolerance).
      def find_eocd
        window = [EOCD_MIN_SIZE + MAX_COMMENT, @size].min
        scan = bytes_at(@size - window, window)
        position = scan.bytesize
        while position.positive? && (position = scan.rindex(EOCD_SIGNATURE, position - 1))
          next if position + EOCD_MIN_SIZE > scan.bytesize
          return @size - window + position if position + EOCD_MIN_SIZE + u(scan, position + 20, "v") == scan.bytesize
        end
        raise Error, "end-of-central-directory record not found (not a zip archive?)"
      end

      def central_entry(stream, name_len, extra_len)
        usize = stream.field(24, "V")
        csize = stream.field(20, "V")
        offset = stream.field(42, "V")
        if [usize, csize, offset].include?(SENTINEL_32)
          extra = stream.field(CENTRAL_FIXED + name_len, "a#{extra_len}")
          usize, csize, offset = widen(extra, usize, csize, offset)
        end
        Entry.new(name: stream.field(CENTRAL_FIXED, "a#{name_len}"), compression: stream.field(10, "v"),
                  crc32: stream.field(16, "V"), compressed_size: csize, uncompressed_size: usize,
                  local_header_offset: offset)
      end

      # The ZIP64 extra field carries, in this order, only the values whose
      # 32-bit field holds the sentinel.
      def widen(extra, usize, csize, offset)
        cursor = 0
        while cursor + 4 <= extra.bytesize
          length = u(extra, cursor + 2, "v")
          if u(extra, cursor, "v") == ZIP64_EXTRA_ID
            at = cursor + 4
            return [usize, csize, offset].map do |value|
              next value unless value == SENTINEL_32
              raise Error, "ZIP64 extra field too short" if at + 8 > extra.bytesize

              u(extra, at, "Q<").tap { at += 8 }
            end
          end
          cursor += 4 + length
        end
        raise Error, "ZIP64 sentinel without a ZIP64 extra field"
      end

      def u(bytes, offset, format) = bytes.unpack1(format, offset: offset)
    end
  end
end
