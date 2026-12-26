# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "tmpdir"

module Adapters
  # kw-wikisource: the traditional Cornish texts on Multilingual
  # Wikisource. Fixture envelopes are real api.php captures (2026-12-23):
  # 14 admitted pages (the big ones trimmed — see the fixture README) and
  # two censused exclusions (the Creacon landing page, the Lord's Prayer
  # in a revived spelling).
  class KwWikisourceTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("kw-wikisource")

    def conformance_adapter = Nabu::Adapters::KwWikisource.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "kw-wikisource"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(pageid) = documents.find { |d| d.urn.end_with?(":#{pageid}") } || flunk("#{pageid} missing")

    def envelope(pageid) = JSON.parse(File.read(File.join(FIXTURES, "pages", "#{pageid}.json")))

    def cited(document, citation)
      document.passages.find { |passage| passage.annotations["citation"] == citation } || flunk("no #{citation}")
    end

    def test_discovery_census
      ids = conformance_adapter.discover(FIXTURES).map { |ref| ref.id.split(":").last.to_i }
      assert_equal [8133, 8134, 8135, 32_104, 38_184, 45_995, 50_738, 50_739, 52_758, 52_759, 52_761,
                    62_760, 188_740, 391_626], ids.sort
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [2, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_match(/\A2 censused exclusion/, skips.notes.first)
      assert_equal :excluded, conformance_adapter.page_class(envelope(27_809)), "the revived-spelling Pater"
      assert_equal :excluded, conformance_adapter.page_class(envelope(52_762)), "the Creacon landing page"
    end

    def test_an_uncensused_page_is_unrecognized_never_admitted
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "pages"))
        page = envelope(38_184).merge("title" => "A page the census has not read")
        File.write(File.join(dir, "pages", "38184.json"), JSON.generate(page))
        adapter = conformance_adapter
        assert_empty adapter.discover(dir).to_a
        skips = adapter.discovery_skips(dir)
        assert_equal [0, 1], [skips.skipped_by_rule, skips.unrecognized]
        assert_equal ["uncensused page: A page the census has not read"], skips.notes
      end
    end

    def test_the_ordinalia_cite_by_norris_line_and_folio
      origo = doc(52_758)
      assert_equal "cnx", origo.language
      first = cited(origo, "OM 1")
      assert_equal ["En tas a nef y'm gylwyr·", "cnx"], [first.text, first.language]
      assert_equal({ "line" => "1", "folio" => "1a", "speaker" => "DEUS PATER",
                     "section" => "ORDINALE DE ORIGINE MUNDI" }, first.annotations.except("citation"))
      assert_equal "a rys thyugh yn parathys", cited(origo, "OM 320").text, "the misprinted 310 is ignored"
      rubric = origo.passages.find { |passage| passage.text == "Hic faciat Adam et dicit Deus" }
      assert_equal %w[lat stage], [rubric.language, rubric.annotations["kind"]]
      assert_equal "ordinalia", origo.metadata["work"]
      assert_match(/\AEdwin Norris, The Ancient Cornish Drama \(Oxford 1859\)/, origo.metadata["base_edition"])
    end

    def test_pascon_cites_stanza_and_line
      pascon = doc(8135)
      assert_equal "Tays ha mab han speris sans", cited(pascon, "PA 1.1").text
      assert_equal "ȝe gryst y fyth anbarth cleth", pascon.passages.last.text
      assert_equal "PA 259.8", pascon.passages.last.annotations["citation"]
      refute(pascon.passages.any? { |passage| passage.text.start_with?("Scan settings") })
    end

    def test_meriasek_creacon_and_the_charter_carry_their_editions_numbers
      meriasek = doc(45_995)
      assert_equal ["Guelwys off mytern massen", "cnx"], cited(meriasek, "BM 3156").to_h.values_at(:text, :language)
      assert_equal "MS. rechys", cited(meriasek, "BM 3166").annotations["apparatus"]
      assert_equal "Camborne, Cornwall — attributed", meriasek.metadata["place"]
      assert_equal 1504, meriasek.metadata.dig("date", "not_before")
      creacon = doc(62_760)
      assert_equal "creacon-of-the-world", creacon.metadata["work"]
      assert_equal "{N yn; vertewe}", cited(creacon, "CW 8").annotations["apparatus"]
      assert_equal "eng", creacon.passages.find { |passage| passage.annotations["kind"] == "stage" }.language
      assert_equal "kam na veȝo", doc(8134).passages.find { |passage| passage.text == "kam na veȝo" }.text
      assert_equal "CF 5", doc(8134).passages[4].annotations["citation"]
    end

    def test_the_vocabularium_is_old_cornish_twice
      words = doc(8133)
      assert_equal "oco", words.language
      first = words.passages.first
      assert_equal ["a: in guan a scient", "oco"], [first.text, first.language]
      assert_equal({ "citation" => "VC 391", "entry" => "391", "latin" => "energuminus", "kind" => "entry" },
                   first.annotations)
      manuscript = doc(391_626)
      assert_equal "oco", manuscript.language
      assert manuscript.passages.first.text.start_with?("Ꝺs̄ omp̄ſ. Duẏ chefuidoc.")
    end

    def test_an_entry_number_fused_to_the_latin_is_still_the_entry
      words = doc(8133).passages
      bregaud = words.find { |passage| passage.text == "bregaud" }
      assert_equal ["866", "idromellum l. mulsum"], bregaud.annotations.values_at("entry", "latin"),
                   "one space before the number"
      caites = words.find { |passage| passage.text == "caites" }
      assert_equal ["196", "ancilla l. abra l. serua"], caites.annotations.values_at("entry", "latin"),
                   "no space before the number"
      pi = words.select { |passage| passage.text == "pi" }
      cited = pi.map { |passage| passage.annotations.values_at("entry", "citation") }
      assert_equal [["137", "VC 137"], ["830", "VC 830"]], cited
      assert(pi.none? { |passage| passage.annotations.key?("latin") }, "no Latin printed")
    end

    def test_late_cornish_with_pryces_english
      song = doc(50_738)
      assert_equal "kw", song.language
      assert_equal %w[eng kw], song.passages.map(&:language).uniq.sort
      english = song.passages.find { |passage| passage.language == "eng" }
      assert_equal ["Whither are you going pretty fair mad, said he,", "translation"],
                   [english.text, english.annotations["kind"]]
      refute(song.passages.any? { |passage| passage.text.start_with?("☞") })
      assert_equal(["Mousehole, Cornwall", 1776], doc(38_184).metadata.values_at("place", "date").then do |p, d|
        [p, d["not_before"]]
      end)
    end

    def test_tregear_names_its_1969_edition
      tregear = doc(52_761)
      assert_match(/\AChristopher Bice's edition \(1969, reissued/, tregear.metadata["base_edition"])
      assert_equal "DE CREATIONE HOMINI", tregear.passages.first.annotations["section"]
    end

    def test_dates_and_places_feed_the_structured_lane
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["kw-wikisource"]
      origo = doc(52_758).metadata
      assert_equal [1375, 1425, "composition"], origo["date"].values_at("not_before", "not_after", "class")
      assert_equal "Penryn (Glasney College), Cornwall — attributed", origo["place"]
      assert_equal "mystery play", origo.dig("facets", "genre", "value")
    end

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "kw-wikisource", name: "Cornish Wikisource",
                                          adapter_class: "Nabu::Adapters::KwWikisource", license_class: "attribution")
      load = lambda {
        Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                            full: true)
      }
      assert_equal 14, load.call.added
      counts = [catalog[:documents].count, catalog[:passages].count]
      revisions = catalog[:documents].select_hash(:urn, :revision)
      load.call
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
    end
  end
end
