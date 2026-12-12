# frozen_string_literal: true

module Nabu
  # A minimal, read-only BSON decoder (bsonspec.org 1.1) in plain Ruby —
  # enough to read a mongodump collection file (<collection>.bson: the
  # documents back to back, each length-prefixed) without a gem. Written
  # for the Sefaria lexicon dump (Sefaria publishes its lexicons only
  # inside the public MongoDB dump); nothing in it is Sefaria-specific.
  #
  # Decoded shape: a document → Hash (insertion order kept), an array →
  # Array, strings → UTF-8 String, int32/int64 → Integer, double → Float,
  # bool/null as Ruby's, ObjectId → its 24-char hex String, UTC datetime →
  # Time (UTC), binary → BINARY String. Any other element type is a
  # MalformedError: the reader never guesses at bytes it cannot name.
  module BsonReader
    class MalformedError < Nabu::Error; end

    module_function

    # Yield each document of +io+ as its raw bytes (BINARY String), in file
    # order. The raw form is what a filter writes back verbatim.
    def each_raw(io)
      return enum_for(:each_raw, io) unless block_given?

      while (head = io.read(4))
        raise MalformedError, "truncated document length" if head.bytesize < 4

        length = head.unpack1("l<")
        raise MalformedError, "impossible document length #{length}" if length < 5

        rest = io.read(length - 4)
        raise MalformedError, "truncated document (want #{length} bytes)" if rest.nil? || rest.bytesize < length - 4

        yield (head + rest).b
      end
    end

    # Yield each document of +io+ decoded to a Hash.
    def each_document(io)
      return enum_for(:each_document, io) unless block_given?

      each_raw(io) { |raw| yield decode(raw) }
    end

    # Decode one whole document's bytes.
    def decode(bytes)
      bytes = bytes.b
      document, offset = read_document(bytes, 0)
      raise MalformedError, "trailing bytes after document" unless offset == bytes.bytesize

      document
    end

    def read_document(bytes, offset, array: false)
      length = int32(bytes, offset)
      finish = offset + length
      raise MalformedError, "document overruns its buffer" if finish > bytes.bytesize
      raise MalformedError, "document not NUL-terminated" unless bytes.getbyte(finish - 1).zero?

      cursor = offset + 4
      pairs = []
      while cursor < finish - 1
        type = bytes.getbyte(cursor)
        name, cursor = cstring(bytes, cursor + 1)
        value, cursor = read_value(bytes, cursor, type, name)
        pairs << [name, value]
      end
      [array ? pairs.map(&:last) : pairs.to_h, finish]
    end

    def read_value(bytes, cursor, type, name)
      case type
      when 0x01 then [bytes.byteslice(cursor, 8).unpack1("E"), cursor + 8]
      when 0x02 then string(bytes, cursor)
      when 0x03 then read_document(bytes, cursor)
      when 0x04 then read_document(bytes, cursor, array: true)
      when 0x05 then binary(bytes, cursor)
      when 0x07 then [bytes.byteslice(cursor, 12).unpack1("H*"), cursor + 12]
      when 0x08 then [bytes.getbyte(cursor) == 1, cursor + 1]
      when 0x09 then [Time.at(Rational(int64(bytes, cursor), 1000)).utc, cursor + 8]
      when 0x0A then [nil, cursor]
      when 0x10 then [int32(bytes, cursor), cursor + 4]
      when 0x12 then [int64(bytes, cursor), cursor + 8]
      else
        raise MalformedError, format("unsupported element type 0x%<type>02x at %<name>p", type: type, name: name)
      end
    end

    def cstring(bytes, cursor)
      stop = bytes.index("\x00".b, cursor) or raise MalformedError, "unterminated element name"
      [utf8(bytes.byteslice(cursor, stop - cursor)), stop + 1]
    end

    def string(bytes, cursor)
      length = int32(bytes, cursor)
      raise MalformedError, "bad string length #{length}" if length < 1

      [utf8(bytes.byteslice(cursor + 4, length - 1)), cursor + 4 + length]
    end

    def binary(bytes, cursor)
      length = int32(bytes, cursor)
      [bytes.byteslice(cursor + 5, length), cursor + 5 + length]
    end

    def utf8(raw)
      text = raw.dup.force_encoding(Encoding::UTF_8)
      raise MalformedError, "string is not valid UTF-8: #{raw.inspect}" unless text.valid_encoding?

      text
    end

    def int32(bytes, cursor) = bytes.byteslice(cursor, 4).unpack1("l<")
    def int64(bytes, cursor) = bytes.byteslice(cursor, 8).unpack1("q<")
  end
end
