# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"

module Store
  # Nabu::Store::CenturyPlacement — which century a dated document counts
  # in, and which dated documents count in none: a range over two
  # centuries, a work the TLG canon titles as fragments or marks as
  # doubtful (with every edition of it), a document the table names.
  class CenturyPlacementTest < Minitest::Test
    include StoreTestDB

    Placement = Nabu::Store::CenturyPlacement

    def setup
      @catalog = store_test_db
      @canon = Nabu::Store::Source.create(slug: "cllg-freed", name: "C", adapter_class: "T", license_class: "open")
      @other = Nabu::Store::Source.create(slug: "p", name: "P", adapter_class: "T", license_class: "open")
    end

    def document(urn, source: @other, metadata: {})
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "grc",
                                   content_sha256: urn, revision: 1, withdrawn: false,
                                   metadata_json: JSON.generate(metadata)).id
    end

    # Canon records as the CLLG catalogue writes them (descriptions
    # verbatim from canonical cllg-freed metadata.xml).
    def canon
      {
        dorotheus: document("urn:cts:greekLit:tlg1337.tlg001.cllg-grc1", source: @canon, metadata: {
                              "tlg" => "tlg1337.tlg001", "work_title" => "Fragmenta Graeca",
                              "description" => "Dorotheus Astrol. (c. 1 B.C.-A.D. 1), Fragmenta Graeca (1337: 001)"
                            }),
        herodian: document("urn:cts:greekLit:tlg0087.tlg036.cllg-grc1", source: @canon, metadata: {
                             "tlg" => "tlg0087.tlg036", "work_title" => "Partitiones",
                             "description" => "Aelius Herodianus et Pseudo-Herodianus Gramm., Rhet. (c. A.D. 2), " \
                                              "Partitiones (+ Ἐπιμερισμοί) [Sp.?] (e codd. Paris. 2543 % 2570) " \
                                              "(0087: 036)"
                           }),
        testimonia: document("urn:cts:greekLit:tlg0085.tlg011.cllg-grc1", source: @canon, metadata: {
                               "tlg" => "tlg0085.tlg011", "work_title" => "Testimonia",
                               "description" => "Aeschylus Trag. (c. 6-5 B.C.), Testimonia (0085: 011)"
                             }),
        dubia: document("urn:cts:greekLit:tlg0001.tlg099.cllg-grc1", source: @canon, metadata: {
                          "tlg" => "tlg0001.tlg099", "work_title" => "Opus", "dubia" => true
                        }),
        choephoroe: document("urn:cts:greekLit:tlg0085.tlg006.cllg-grc1", source: @canon, metadata: {
                               "tlg" => "tlg0085.tlg006", "work_title" => "Choephoroe",
                               "description" => "Aeschylus Trag. (c. 6-5 B.C.), Choephoroe (0085: 006)"
                             })
      }
    end

    def test_a_range_over_two_centuries_is_too_wide
      refute Placement.too_wide?(-300, -101) # Polybius: 3rd–2nd c. BCE
      refute Placement.too_wide?(-30, 14) # across the era: two centuries
      refute Placement.too_wide?(301, 400)
      assert Placement.too_wide?(-200, 200) # 2nd c. BCE – 2nd c. CE: four
      assert Placement.too_wide?(1, 600) # I – VI
      assert Placement.too_wide?(201, 500) # three
      refute Placement.too_wide?(nil, 600)
      refute Placement.too_wide?(1, nil)
      assert_equal 4, Placement.centuries(-200, 200)
      assert_equal 2, Placement.centuries(-100, 100)
    end

    def test_the_sql_rule_agrees_with_the_ruby_rule
      id = document("urn:x")
      bounds = [[-300, -101], [-30, 14], [-200, 200], [1, 600], [201, 500], [nil, 600], [1, nil], [-100, 100],
                [-201, -1], [-201, 1]]
      bounds.each do |nb, na|
        @catalog[:document_axes].insert(document_id: id, not_before: nb, not_after: na, precision: "x",
                                        axis_source: "hgv")
      end
      sql = @catalog[:document_axes].select_map([:not_before, :not_after,
                                                 Sequel.case([[Placement.too_wide_expr, 1]], 0).as(:wide)])
      sql.each { |nb, na, wide| assert_equal Placement.too_wide?(nb, na), wide == 1, [nb, na].inspect }
    end

    # The index-shaped form names exactly the rows the rule does, across
    # the era, at century edges and with a year 0 held; and its plan
    # reads the years' index, never the table whole.
    def test_the_index_search_names_exactly_the_too_wide_rows
      id = document("urn:x")
      bounds = [[-300, -101], [-30, 14], [-200, 200], [1, 600], [201, 500], [nil, 600], [1, nil], [-100, 100],
                [-201, -1], [-201, 1], [-101, 100], [-101, 101], [100, 201], [100, 300], [101, 300], [0, 900],
                [-1, 0], [-2500, -2301], [-2500, -2300], [1901, 2000], [1801, 2026], [500, 100]]
      bounds.each do |nb, na|
        @catalog[:document_axes].insert(document_id: id, not_before: nb, not_after: na, precision: "x",
                                        axis_source: "hgv")
      end
      search = Placement.too_wide_search(@catalog[:document_axes])
      expected = bounds.select { |nb, na| Placement.too_wide?(nb, na) }.sort_by(&:to_s)
      found = @catalog[:document_axes].where(search).select_map(%i[not_before not_after]).sort_by(&:to_s)
      assert_equal expected, found
      plan = @catalog[:document_axes].where(search).select(1).explain(query_plan: true)
      refute_match(/SCAN document_axes/, plan)
      assert_nil Placement.too_wide_search(@catalog[:document_axes].where(id: -1))
    end

    def test_the_canon_names_its_fragments_testimonia_and_doubtful_works
      canon
      assert_equal %w[tlg0001.tlg099 tlg0085.tlg011 tlg0087.tlg036 tlg1337.tlg001].to_set,
                   Placement.author_dated_works(@catalog)
    end

    # On the real CLLG catalogue records (test/fixtures/cllg-freed), as the
    # adapter stores them: Mnaseas' and Aeschylus' "Fragmenta" and the
    # Chrysostom homily the canon marks "[Sp.]" are dated only by their
    # author; the Iliad, the Republic and the anonymous chronicle are not.
    def test_the_canon_labels_read_off_the_loaded_cllg_records
      @catalog[:sources].where(id: @canon.id).delete
      source = Nabu::Store::Source.create(slug: "cllg-freed", name: "C", adapter_class: "Nabu::Adapters::CllgFreed",
                                          license_class: "attribution")
      Nabu::Store::Loader.new(db: @catalog, source: source)
                         .load_from(Nabu::Adapters::CllgFreed.new, workdir: Nabu::TestSupport.fixtures("cllg-freed"))
      assert_equal %w[tlg0085.tlg011 tlg1514.tlg002 tlg2062.tlg473].to_set, Placement.author_dated_works(@catalog)
    end

    # Every edition of a work the canon names follows it, by its TLG numbers.
    def test_every_edition_of_an_author_dated_work_is_not_placed
      ids = canon
      perseus = document("urn:cts:greekLit:tlg1337.tlg001.perseus-grc1")
      glaux = document("urn:nabu:glaux:1337-001")
      lettered = document("urn:nabu:glaux:0087-036a")
      diorisis = document("urn:nabu:diorisis:1337:001")
      kept = [document("urn:cts:greekLit:tlg0085.tlg006.perseus-grc2"), document("urn:nabu:glaux:0085-006"),
              document("urn:nabu:diorisis:0085:006"), document("urn:nabu:other:tlg1337.tlg001")]
      unplaced = Placement.unplaced_ids(@catalog, table: nil)
      expected = ids.values_at(:dorotheus, :herodian, :testimonia, :dubia) + [perseus, glaux, lettered, diorisis]
      assert_equal expected.to_set, unplaced
      (kept + [ids[:choephoroe]]).each { |id| refute_includes unplaced, id }
    end

    def test_the_table_names_documents_by_urn
      stone = document("urn:nabu:edcs:31900114")
      document("urn:nabu:edcs:1")
      table = Placement::Overrides.new("documents" => { "urn:nabu:edcs:31900114" => {
                                         "reason" => "the date is the erased dedication's", "source" => "EDCS"
                                       } })
      assert_equal [stone].to_set, Placement.unplaced_ids(@catalog, table: table)
    end

    def test_a_table_row_without_its_reason_or_source_is_refused
      assert_raises(Placement::ConfigError) do
        Placement::Overrides.new("documents" => { "urn:x" => { "reason" => "why" } })
      end
    end

    # The shipped table loads, and every row names a reason and a source.
    def test_the_shipped_table_loads
      table = Placement::Overrides.load(Placement::DEFAULT_PATH)
      assert_includes table.urns, "urn:nabu:edcs:31900114"
    end

    def test_the_unplaced_row_has_its_own_label
      assert_equal "not placed in a century", Placement.label(Placement::UNPLACED)
      assert_equal "4th c. CE", Placement.label(4)
    end
  end
end
