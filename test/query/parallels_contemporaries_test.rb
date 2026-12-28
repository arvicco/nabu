# frozen_string_literal: true

require "test_helper"

module Query
  # The order of the parallels page (PassageCopies#fold_parallels): the
  # texts composed before the passage — its possible sources — first; then
  # the texts of its own date, its contemporaries (Luke and Mark beside
  # Matthew: sibling witnesses of a shared tradition, never its later
  # reception); then the rest, each tier by score. Without the middle tier
  # Luke 22:30 stood at rank 58, behind 57 patristic quotations of Matthew
  # 19:28.
  class ParallelsContemporariesTest < Minitest::Test
    include StoreTestDB

    MATT = "urn:nabu:sblgnt:matt:19.28"
    LUKE = "urn:nabu:rp-byzantine:luke:22.30"
    ORIGEN = "urn:cts:greekLit:tlg2042.tlg030.cllg-grc1:16.4"
    CHRYSOSTOM = "urn:cts:greekLit:tlg2062.tlg152.cllg-grc1:64.1"
    DEUT = "urn:cts:greekLit:tlg0527.tlg005.1st1K-grc1:8.3"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @sources = {}
      { MATT => [1, 100], LUKE => [1, 100], ORIGEN => [185, 254], CHRYSOSTOM => [347, 407],
        DEUT => [-300, -201] }.each do |urn, (from, to)|
        passage(urn)
        document_id = @catalog[:passages].where(urn: urn).get(:document_id)
        @catalog[:document_axes].insert(document_id: document_id, not_before: from, not_after: to,
                                        axis_source: "test", date_class: "composition")
      end
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
    end

    def teardown
      @fulltext.disconnect
    end

    def passage(urn)
      slug = urn.split(":")[2]
      source = @sources[slug] ||= Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter",
                                                             license_class: "open")
      document = Nabu::Store::Document.create(source_id: source.id, urn: urn.sub(/:[^:]+\z/, ""), title: "t",
                                              language: "grc", content_sha256: "x", revision: 1)
      @catalog[:passages].insert(document_id: document.id, urn: urn, sequence: 0, language: "grc", text: "x",
                                 text_normalized: "x", content_sha_raw: "x", revision: 1, withdrawn: false,
                                 annotations_json: "{}")
    end

    def hit(urn, score)
      Nabu::Query::Parallels::Hit.new(urn: urn, language: "grc", document_title: nil, license_class: "open",
                                      score: score, shared_gram_count: 3, loci: 1, evidence: [])
    end

    def folded(hits)
      result = Nabu::Query::Parallels::Result.new(anchor_urn: MATT, anchor_title: nil, gram_count: 35, hits: hits,
                                                  lemma_echoes: [])
      Nabu::Query::PassageCopies.new(catalog: @catalog, fulltext: @fulltext).fold_parallels(result)
    end

    def test_a_contemporary_comes_after_the_sources_and_before_the_later_reception
      page = folded([hit(CHRYSOSTOM, 0.61), hit(ORIGEN, 0.47), hit(LUKE, 0.02), hit(DEUT, 0.01)])

      assert_equal([DEUT, LUKE, CHRYSOSTOM, ORIGEN], page.groups.map { |group| group.hit.urn })
      assert_equal [DEUT], page.earlier
      assert_equal [LUKE], page.contemporaries
    end

    def test_an_undated_anchor_reorders_nothing
      @catalog[:document_axes].delete
      page = folded([hit(ORIGEN, 0.47), hit(LUKE, 0.02)])

      assert_equal([ORIGEN, LUKE], page.groups.map { |group| group.hit.urn })
      assert_empty page.contemporaries
    end
  end
end
