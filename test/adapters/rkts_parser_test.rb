# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::RktsParser — the rkts-etext family's readers: the rKTs
  # per-edition catalogue (one <item> per text, <loc> volume spans) and the
  # per-volume e-text files (one <item> per folio line). Fixtures are the
  # trimmed real files of test/fixtures/rkts-kanjur/.
  class RktsParserTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("rkts-kanjur")
    PARSER = Nabu::Adapters::RktsParser

    def lhasa_catalog = PARSER.read_catalog(File.join(FIXTURES, "Collections", "H Lhasa Kanjur", "H.xml"))
    def lithang_catalog = PARSER.read_catalog(File.join(FIXTURES, "Collections", "J Lithang Kanjur", "J.xml"))

    def test_catalog_items_carry_ref_rkts_title_and_locs
      h21 = lhasa_catalog.find { |item| item.ref == "H21" }
      assert_equal "18", h21.rkts
      assert_equal "'phags pa bcom ldan 'das ma shes rab kyi pha rol tu phyin pa lnga bcu pa", h21.title
      assert_equal 1, h21.locs.size
      loc = h21.locs.first
      assert_equal "4060", loc.json
      assert_equal 34, loc.voln
      assert_equal "sna tshogs", loc.section
      assert_equal "248b7-252b2", loc.span
    end

    def test_multi_volume_items_keep_every_loc_in_order
      h6 = lhasa_catalog.find { |item| item.ref == "H6" }
      spans = h6.locs.map { |loc| [loc.json, loc.span] }
      assert_equal [%w[4036 1b1-467a3], %w[4037 1b1-496b6]], spans
      assert_equal [10, 11], h6.locs.map(&:voln)
    end

    def test_translators_split_name_from_the_bdrc_person_id
      j191 = lithang_catalog.find { |item| item.ref == "J191" }
      assert_equal ["rgya gar gyi mkhan po su ren dra bo d+hi", "zhu chen gyi lo ts+tsha ba ban de ye shes sde"],
                   j191.translators.map(&:name)
      assert_equal %w[bdr:P8228 bdr:P8205], j191.translators.map(&:rid)
      assert_equal "Ar+ya tsa tur d+harma nir de sha na nA ma ma hA yA na sU tra", j191.sanskrit_title
    end

    def test_empty_fields_read_as_nil_and_a_refless_item_is_kept_for_the_census
      h95b = lhasa_catalog.find { |item| item.ref == "H95b" }
      assert_nil h95b.rkts
      assert_nil h95b.title
      refless = lithang_catalog.find { |item| item.ref.nil? }
      refute_nil refless, "the catalogue's one ref-less item must reach the adapter (it skips it by rule)"
      assert_equal "825", refless.rkts
    end

    def test_volume_lines_carry_compact_labels_and_verbatim_text
      lines = PARSER.read_volume(File.join(FIXTURES, "etexts", "H", "4060.xml"))
      assert_equal "1a1", lines.first.label
      assert_equal "@#/ /sher phyin sna tshogs bzhugs so/ /", lines.first.text
      assert_includes lines.map(&:label), "252b2"
    end

    def test_an_empty_volume_file_reads_as_no_lines
      assert_empty PARSER.read_volume(File.join(FIXTURES, "etexts", "H", "4126.xml"))
    end

    def test_span_shapes
      assert_equal [["248b7"], ["252b2"]], PARSER.span_candidates("248b7-252b2")
      assert_equal [["334a1"], ["334a1"]], PARSER.span_candidates("334a1"), "a one-line span"
      assert_equal [["87b1"], []], PARSER.span_candidates("87b1-"), "an open end"
      assert_equal [[], ["155b3"]], PARSER.span_candidates("-155b3"), "an open start"
      assert_equal [%w[281/285a1 281a1 285a1], ["286b8"]], PARSER.span_candidates("281/285a1-286b8"),
                   "a doubled folio number tries itself, then each reading"
      assert_equal [["1'a6"], ["1'b2"]], PARSER.span_candidates("1'a6-1'b2"), "a primed folio stays verbatim"
    end

    def test_passage_labels_put_a_dot_before_the_line_number
      assert_equal "252b.2", PARSER.passage_label("252b2")
      assert_equal "133c.1", PARSER.passage_label("133c1")
      assert_equal "1'a.6", PARSER.passage_label("1'a6")
      assert_equal "0a.1", PARSER.passage_label("0a1")
      assert_equal "xyz", PARSER.passage_label("xyz"), "an unforeseen shape stays verbatim"
    end

    def test_folio_number_is_the_leading_integer
      assert_equal 575, PARSER.folio_number("575b7")
      assert_nil PARSER.folio_number("b7")
    end
  end
end
