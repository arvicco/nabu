# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::HitAnchors: a hit on a note written beside a verse names
  # the verse — the Masorah notes of the Corpus Masoreticum carry the
  # verses they stand on ("on", the held Leningrad verses), and the hit
  # shows them with the verse's own opening words. The annotation shape is
  # the live catalogue's (corpus-masoreticum b32inf 009 3r, 2026-12-28).
  class HitAnchorsTest < Minitest::Test
    include StoreTestDB

    ANCHORS = Nabu::Query::HitAnchors
    NOTE = "urn:nabu:corpus-masoreticum:b32inf:009-b32inf-c-3r.2"
    PS_1_1 = "אַ֥שְֽׁרֵי הָאִ֗ישׁ אֲשֶׁ֤ר ׀ לֹ֥א הָלַךְ֮ בַּעֲצַ֪ת רְשָׁ֫עִ֥ים"

    def setup
      @catalog = store_test_db
    end

    def test_a_note_hit_names_the_verses_it_stands_beside_with_their_text
      add("oshb", "urn:nabu:oshb:ps", "hbo", "urn:nabu:oshb:ps:1.1", PS_1_1)
      add("corpus-masoreticum", "urn:nabu:corpus-masoreticum:b32inf:009-b32inf-c-3r", "hbo", NOTE, "ל",
          annotations: { "on" => [{ "ref" => "Psalms 1:1", "urn" => "urn:nabu:oshb:ps:1.1" },
                                  { "ref" => "Psalms 2:12", "urn" => "urn:nabu:oshb:ps:2.12" }] })

      anchors = ANCHORS.for(@catalog, [NOTE, "urn:nabu:oshb:ps:1.1"])
      assert_equal [NOTE], anchors.keys, "a hit on the verse itself carries no anchor"
      first, second = anchors.fetch(NOTE)
      assert_equal ["Psalms 1:1", "urn:nabu:oshb:ps:1.1", PS_1_1], [first.ref, first.urn, first.text]
      assert_equal "Psalms 2:12", second.ref
      assert_nil second.text, "a verse the catalogue does not hold names itself without text"
      assert_equal "Psalms 1:1 — #{PS_1_1}", first.line
    end

    def test_no_hits_read_nothing
      assert_equal({}, ANCHORS.for(@catalog, []))
    end

    private

    def add(slug, doc_urn, language, urn, text, annotations: nil)
      source = Nabu::Store::Source.find_or_create(slug: slug) do |row|
        row.set(name: slug, adapter_class: "TestAdapter", license_class: "open")
      end
      document = Nabu::Store::Document.create(source_id: source.id, urn: doc_urn, title: slug, language: language,
                                              content_sha256: "x", revision: 1, withdrawn: false)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: 0, language: language, text: text,
        text_normalized: text, content_sha_raw: "x", revision: 1, withdrawn: false,
        annotations_json: annotations && JSON.generate(annotations)
      )
    end
  end
end
