# frozen_string_literal: true

require "test_helper"
require "json"

module Store
  # The cdli-related KindBuilder walker: a source whose documents carry no
  # genre of their own but link each tablet to its CDLI record (metadata
  # "related" → urn:nabu:cdli:p…) takes the genre that record carries,
  # folded through CDLI's own kind rule — the MTAAC gold corpus, whose
  # tablets are administrative records and royal inscriptions alike.
  class KindBuilderRelatedTest < Minitest::Test
    include StoreTestDB

    CLASSES = <<~YAML
      classes:
        administrative: {desc: "d"}
        royal: {desc: "d"}
        letter: {desc: "d"}
        unknown: {desc: "d"}
    YAML

    MAP = <<~YAML
      sources:
        cdli:
          facet: genre
          map:
            "Administrative": administrative
            "Royal/Monumental": royal
            "Letter": letter
        mtaac:
          walk: cdli-related
    YAML

    def setup
      @db = store_test_db
      @kinds = Dir.mktmpdir do |dir|
        File.write(File.join(dir, "c.yml"), CLASSES)
        File.write(File.join(dir, "m.yml"), MAP)
        break Nabu::Kinds.load(classes_path: File.join(dir, "c.yml"), map_path: File.join(dir, "m.yml"))
      end
    end

    def doc(slug, urn, metadata: {}, withdrawn: false)
      source = Nabu::Store::Source.where(slug: slug).first ||
               Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "X", license_class: "open")
      Nabu::Store::Document.create(source_id: source.id, urn: urn, language: "sux", title: urn,
                                   canonical_path: urn, content_sha256: Digest::SHA256.hexdigest(urn),
                                   withdrawn: withdrawn, metadata_json: JSON.generate(metadata))
    end

    def cdli(number, genre, withdrawn: false)
      record = doc("cdli", "urn:nabu:cdli:#{number}", withdrawn: withdrawn)
      @db[:document_facets].insert(document_id: record.id, facet: "genre", value: genre, raw: genre)
      record
    end

    def tablet(number)
      doc("mtaac", "urn:nabu:mtaac:#{number.upcase}", metadata: { "related" => ["urn:nabu:cdli:#{number}"] })
    end

    def kinds_of(document)
      @db[:document_facets].where(facet: "kind", document_id: document.id).order(:value).select_map(%i[value raw])
    end

    def rebuild!
      Nabu::Store::KindBuilder.rebuild!(catalog: @db, kinds: @kinds)
    end

    def test_a_tablet_takes_the_genre_of_its_cdli_record_through_the_cdli_fold
      cdli("p100065", "Administrative")
      cdli("p226171", "Royal/Monumental")
      loan = tablet("p100065")
      brick = tablet("p226171")
      rebuild!
      assert_equal [["administrative", "cdli p100065: Administrative"]], kinds_of(loan)
      assert_equal [["royal", "cdli p226171: Royal/Monumental"]], kinds_of(brick)
    end

    def test_no_held_record_or_an_unmapped_genre_mints_nothing
      cdli("p100001", "Fiction")
      odd = tablet("p100001")
      missing = tablet("p999999")
      cdli("p100002", "Letter", withdrawn: true)
      withdrawn = tablet("p100002")
      rebuild!
      assert_empty kinds_of(odd), "a derived claim never mints unmapped noise"
      assert_empty kinds_of(missing), "no CDLI record held, no claim"
      assert_empty kinds_of(withdrawn), "a withdrawn record speaks for nothing"
    end

    def test_a_cdli_sync_refreshes_the_linked_source
      cdli("p100065", "Administrative")
      loan = tablet("p100065")
      Nabu::Store::KindBuilder.refresh_source!(catalog: @db, kinds: @kinds, slug: "cdli")
      assert_equal [["administrative", "cdli p100065: Administrative"]], kinds_of(loan)
      Nabu::Store::KindBuilder.refresh_source!(catalog: @db, kinds: @kinds, slug: "cdli")
      assert_equal 1, kinds_of(loan).size, "a re-projection never duplicates"
    end
  end
end
