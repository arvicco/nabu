# frozen_string_literal: true

require "test_helper"

# The minimal BSON reader against real mongodump bytes (the Sefaria
# lexicon fixtures) — no hand-made BSON except the malformation cases,
# which are truncations of a real document.
class BsonReaderTest < Minitest::Test
  ENTRIES = File.join(Nabu::TestSupport.fixtures("sefaria-lexicons"), "lexicon_entry.bson")

  def raw_documents
    File.open(ENTRIES, "rb") { |io| Nabu::BsonReader.each_raw(io).to_a }
  end

  def test_raw_documents_split_on_their_length_prefixes_and_cover_the_file
    raws = raw_documents
    assert_equal 38, raws.size
    assert_equal File.size(ENTRIES), raws.sum(&:bytesize)
    raws.each { |raw| assert_equal raw.bytesize, raw.unpack1("l<") }
  end

  def test_a_document_decodes_to_ordered_hash_with_nested_arrays_and_object_id
    entry = File.open(ENTRIES, "rb") { |io| Nabu::BsonReader.each_document(io).find { |doc| doc["rid"] == "BDB00002" } }
    assert_equal %w[_id headword parent_lexicon content rid strong_numbers next_hw prev_hw quotes GK TWOT],
                 entry.keys
    assert_match(/\A\h{24}\z/, entry["_id"], "an ObjectId decodes to its hex")
    assert_equal "אָב", entry["headword"]
    assert_equal Encoding::UTF_8, entry["headword"].encoding
    assert_equal %w[1 25], entry["strong_numbers"]
    assert_kind_of Array, entry.dig("content", "senses")
  end

  def test_truncated_input_is_malformed_never_guessed
    raw = raw_documents.first
    assert_raises(Nabu::BsonReader::MalformedError) do
      Nabu::BsonReader.each_raw(StringIO.new(raw.byteslice(0, raw.bytesize - 3))).to_a
    end
    assert_raises(Nabu::BsonReader::MalformedError) { Nabu::BsonReader.decode("#{raw}\x00".b) }
  end
end
