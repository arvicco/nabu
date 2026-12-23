# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::OraccKeptCopy: the attic's second kept-copy form for an
  # Oracc text — the catalogue's own rows for a tablet whose upstream file
  # was emptied before any byte copy could be kept. Parsed back into the
  # document and passages exactly as held, addresses unchanged.
  class OraccKeptCopyTest < Minitest::Test
    KEPT = File.join(Nabu::TestSupport.fixtures("oracc"), "kept-copy", "attic", "dcclt", "kept", "P346017.json")
    URN = "urn:nabu:oracc:dcclt:P346017"

    def parse(path = KEPT, urn: URN)
      Nabu::Adapters::OraccKeptCopy.new.parse(path, urn: urn)
    end

    def test_parse_returns_the_document_as_the_catalogue_held_it
      document = parse
      assert_equal URN, document.urn
      assert_equal "akk", document.language
      assert_equal "CT 18, pl. 20, K 08312 + CT 19, pl. 38, K 12846 + LTBA 2, 12a (part of P346015)",
                   document.title
      assert_nil document.license_override
      assert_equal KEPT, document.canonical_path
      assert_equal({ "value" => "Neo-Assyrian" }, document.metadata.dig("facets", "period"))
      assert_equal "Malku = šarru", document.metadata["subgenre"]
    end

    def test_parse_records_where_the_copy_came_from
      assert_equal "catalogue of 2026-12-21", parse.metadata["kept_copy"]
    end

    def test_parse_returns_the_passages_with_their_addresses_text_and_annotations
      passages = parse.passages
      assert_equal 4, passages.size
      assert_equal "urn:nabu:oracc:dcclt:P346017:o.frg.1.1'", passages.first.urn
      assert_equal "x ik-ki-bu", passages.first.text
      assert_equal "akk", passages.first.language
      assert_equal 0, passages.first.sequence
      assert_equal({ "sentences" => ["o frg.1 1'"],
                     "tokens" => [{ "form" => "x", "lang" => "akk" }, { "form" => "ik-ki-bu", "lang" => "akk" }] },
                   passages.first.annotations)
      assert_equal "urn:nabu:oracc:dcclt:P346017:o.frg.1.2'", passages[1].urn
      assert_equal [0, 1, 2, 3], passages.map(&:sequence)
    end

    def test_parse_refuses_a_copy_kept_for_another_urn
      error = assert_raises(Nabu::ParseError) { parse(urn: "urn:nabu:oracc:dcclt:P349867") }
      assert_match(/urn mismatch/, error.message)
    end

    def test_parse_refuses_a_file_that_is_not_a_kept_copy
      with_kept(->(data) { data.delete("format") }) do |path|
        assert_raises(Nabu::ParseError) { parse(path) }
      end
    end

    def test_parse_refuses_a_copy_that_does_not_say_where_it_came_from
      with_kept(->(data) { data["kept_copy"].delete("origin") }) do |path|
        assert_raises(Nabu::ParseError) { parse(path) }
      end
    end

    def test_parse_refuses_a_passage_outside_the_document
      with_kept(->(data) { data["passages"][0]["urn"] = "urn:nabu:oracc:dcclt:P349867:o.1" }) do |path|
        assert_raises(Nabu::ParseError) { parse(path) }
      end
    end

    def test_parse_refuses_a_copy_with_no_passages
      with_kept(->(data) { data["passages"] = [] }) do |path|
        assert_raises(Nabu::ParseError) { parse(path) }
      end
    end

    # Read through the encoding belt: invalid bytes quarantine the text as
    # a ParseError naming the file, never a bare encoding exception.
    def test_parse_refuses_a_copy_that_is_not_valid_utf8
      Dir.mktmpdir do |dir|
        path = File.join(dir, "P346017.json")
        File.binwrite(path, File.binread(KEPT).sub("dcclt", "dccl\xFFt".b))
        error = assert_raises(Nabu::ParseError) { parse(path) }
        assert_match(/oracc kept copy: .*P346017\.json is not valid UTF-8/, error.message)
      end
    end

    private

    def with_kept(change)
      Dir.mktmpdir do |dir|
        data = JSON.parse(File.read(KEPT))
        change.call(data)
        path = File.join(dir, "P346017.json")
        File.write(path, JSON.generate(data))
        yield path
      end
    end
  end
end
