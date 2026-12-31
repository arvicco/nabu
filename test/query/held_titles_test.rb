# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::HeldTitles: the parallel corpus (mitra-parallel) titles its
  # work pairs by DharmaNexus file ids; where the library holds the side's
  # own text (the CBETA work of a Taishō file, the Derge text of a Tōhoku
  # number) the reader sees that edition's title beside the id. The rows
  # are the live catalogue's (2026-12-31).
  class HeldTitlesTest < Minitest::Test
    include StoreTestDB

    TITLES = Nabu::Query::HeldTitles
    PAIR = "urn:nabu:mitra-parallel:SA_K05_bsu049_u:BO_K04_D0012:sa-bo"
    ZH_PAIR = "urn:nabu:mitra-parallel:SA_K05_bsu049_u:ZH_T08_0228_001:sa-zh"
    TOH12 = "The Perfection of Wisdom in Eight Thousand Lines (sher phyin brgyad stong pa)"
    T228 = "佛說佛母出生三法藏般若波羅蜜多經"
    Hit = Data.define(:urn, :document_title)

    def setup
      @catalog = store_test_db
      document("derge-kangyur", "urn:nabu:derge-kangyur:toh12", TOH12, {})
      document("cbeta", "urn:nabu:cbeta:T08n0228", T228, {})
      document("mitra-parallel", PAIR, "SA_K05_bsu049_u ∥ Tōhoku 12 — Sanskrit",
               { "direction" => "sa-bo", "side" => "root",
                 "parallel" => { "collection" => "K04", "file" => "BO_K04_D0012", "tohoku" => { "number" => "12" } },
                 "root" => { "collection" => "K05", "file" => "SA_K05_bsu049_u" } })
      document("mitra-parallel", "#{ZH_PAIR}-lzh", "Taishō 228, fasc. 001 ∥ SA_K05_bsu049_u — Chinese",
               { "direction" => "sa-zh", "side" => "parallel",
                 "parallel" => { "collection" => "T08", "file" => "ZH_T08_0228_001",
                                 "taisho" => { "cbeta" => "T08n0228", "fascicle" => "001", "number" => "0228",
                                               "volume" => "08" } },
                 "related" => ["urn:nabu:cbeta:T08n0228"],
                 "root" => { "collection" => "K05", "file" => "SA_K05_bsu049_u" } })
    end

    def test_a_tohoku_side_carries_the_held_derge_title
      assert_equal "SA_K05_bsu049_u ∥ Tōhoku 12: #{TOH12} — Sanskrit",
                   TITLES.titles(@catalog, PAIR => "SA_K05_bsu049_u ∥ Tōhoku 12 — Sanskrit").fetch(PAIR)
    end

    def test_a_hit_on_a_chinese_side_carries_the_held_cbeta_title
      hit = Hit.new(urn: "#{ZH_PAIR}-lzh:2", document_title: "Taishō 228, fasc. 001 ∥ SA_K05_bsu049_u — Chinese")
      other = Hit.new(urn: "urn:nabu:cbeta:T08n0228:1", document_title: T228)

      retitled = TITLES.retitle(@catalog, [hit, other])

      assert_equal "Taishō 228, fasc. 001: #{T228} ∥ SA_K05_bsu049_u — Chinese", retitled.first.document_title
      assert_same other, retitled.last, "a hit outside the parallel corpus is untouched"
    end

    def test_a_side_the_library_does_not_hold_keeps_its_file_id
      @catalog[:documents].where(urn: "urn:nabu:derge-kangyur:toh12").update(withdrawn: true)

      assert_equal "SA_K05_bsu049_u ∥ Tōhoku 12 — Sanskrit",
                   TITLES.title(@catalog, PAIR, "SA_K05_bsu049_u ∥ Tōhoku 12 — Sanskrit")
    end

    def test_show_names_the_held_edition_on_a_passage_card
      doc = Nabu::Store::Document.first(urn: PAIR)
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{PAIR}:2", sequence: 0, language: "san",
                                  text: "evaṃ mayā śrutam /", text_normalized: "evam maya srutam /",
                                  content_sha_raw: "x", revision: 1, withdrawn: false)
      result = Nabu::Query::Show.new(catalog: @catalog).run("#{PAIR}:2")
      cli = Nabu::CLI.new
      out, = capture_io { cli.send(:print_show_passage, cli.send(:held_titled, @catalog, result)) }

      assert_includes out, "document: #{PAIR} — SA_K05_bsu049_u ∥ Tōhoku 12: #{TOH12} — Sanskrit"
    end

    def test_no_parallel_document_reads_nothing
      assert_equal({ "urn:nabu:cbeta:T08n0228" => T228 }, TITLES.titles(@catalog, "urn:nabu:cbeta:T08n0228" => T228))
      assert_nil TITLES.title(@catalog, PAIR, nil)
    end

    private

    def document(slug, urn, title, metadata)
      source = Nabu::Store::Source.find_or_create(slug: slug) do |row|
        row.set(name: slug, adapter_class: "TestAdapter", license_class: "nc")
      end
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: "san",
                                   content_sha256: "x", revision: 1, withdrawn: false,
                                   metadata_json: JSON.generate(metadata))
    end
  end
end
