# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # eltec-srp-ijk — the ijekavian ELTeC-plus companion of eltec-srp: one
  # document per text keyed by the FILE id, admitted only when the author's
  # death year is established at or before the life+70 cutoff. The fixture
  # holds four real level-1 files (two trimmed) — Марко Цар (d. 1953, the
  # nearest the cutoff), Милка Гргурова's SRP1900c (whose root xml:id says
  # SRP1898c), Милан Трифуновић ("(1885?-1907)") and Олга Ракић (no dates,
  # excluded) — and the html-ext viewer page for Andrić's 1920 text.
  class EltecSrpIjkTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("eltec-srp-ijk")
    URN = "urn:nabu:eltec-srp-ijk"

    def conformance_adapter = Nabu::Adapters::EltecSrpIjk.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "eltec-srp-ijk"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(id) = documents.find { |d| d.urn == "#{URN}:#{id}" } || flunk("#{id} missing")

    def test_discovers_the_admitted_texts_keyed_by_the_file_id
      assert_equal %W[#{URN}:srp1888a #{URN}:srp1900c #{URN}:srp1906c],
                   conformance_adapter.discover(FIXTURES).map(&:id).sort
    end

    def test_the_file_id_wins_over_a_copied_root_xml_id
      meta = doc("srp1900c").metadata
      assert_equal "SRP1900c", meta["eltec_id"]
      assert_equal "SRP1898c", meta["xml_id"], "upstream's copied header id rides, never mints the urn"
      refute doc("srp1888a").metadata.key?("xml_id")
    end

    def test_undated_authors_and_the_external_viewer_pages_are_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 2, skips.skipped_by_rule
      assert skips.clean?
      assert_includes skips.notes, "SRP1899b_OlgaR_Provala.xml: Ракић, Олга — death year not established " \
                                   "(life + 70; cutoff 1956)"
      assert_includes skips.notes,
                      "html-ext/SRP1920a.html: a viewer page for a text in another repository " \
                      "(https://raw.githubusercontent.com/COST-ELTeC/ELTeC-srp-ext/master/level1/" \
                      "SRP1920a_IvoA_AlijaGj.xml) — no text here"
      assert_equal 1956, Nabu::Adapters::EltecSrpIjk::AUTHOR_DEATH_CUTOFF
    end

    def test_a_death_after_the_cutoff_is_excluded
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "level1"))
        source = File.read(File.join(FIXTURES, "level1", "SRP1888a_MarkoC_Venecija.xml"))
        File.write(File.join(dir, "level1", "SRP1888a_MarkoC_Venecija.xml"), source.sub("(1859-1953)", "(1859-1957)"))
        assert_empty conformance_adapter.discover(dir).to_a
      end
    end

    def test_a_qualified_birth_year_still_yields_the_death_year
      meta = doc("srp1906c").metadata
      assert_equal 1907, meta["author_death"]
      assert_equal "Трифуновић, Милан М.", meta["author"]
    end

    def test_passages_carry_div_path_citations_kinds_and_pages
      d = doc("srp1906c")
      assert_equal "srp", d.language
      assert_equal "Раде", d.title
      first = d.passages.first
      assert_equal "#{URN}:srp1906c:1.1", first.urn
      assert_equal "РАДЕ.", first.text
      assert_equal({ "kind" => "head", "page" => "9" }, first.annotations)
      assert_equal "— За што ти Раде не поздрављаш старе људе.", d.passages[2].text
    end

    def test_metadata_mines_dates_places_and_the_ocr_claim
      meta = doc("srp1888a").metadata
      assert_equal 1888, meta["date"]["not_before"]
      assert_equal 1888, meta["date"]["not_after"]
      assert_equal "Задар", meta["place"]
      assert_equal "Цар, Марко", meta["author"]
      assert_equal 1953, meta["author_death"]
      assert_equal "Cyrl", meta["script"]
      assert_equal "corrected-ocr", meta["text_nature"]
      assert_equal "corrected-ocr", doc("srp1906c").metadata["text_nature"],
                   "the 'Књига, сканирање и OCR' + 'Корекција текста' pair counts too"
    end

    def test_the_date_rides_the_structured_metadata_dates_lane
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["eltec-srp-ijk"]
    end

    def test_manifest_states_the_absent_licence_and_the_public_domain_ground
      manifest = Nabu::Adapters::EltecSrpIjk.manifest
      assert_equal "open", manifest.license_class
      assert_includes manifest.license, "No licence statement upstream"
      assert_includes manifest.license, "life + 70"
      assert_equal "eltec-tei", manifest.parser_family
      assert_equal ["level1", "html-ext", "README.md"], Nabu::Adapters::EltecSrpIjk::SPARSE_PATHS
      assert_equal({ requests: 1, delay: 0.0 }, Nabu::Adapters::EltecSrpIjk.fetch_declaration)
    end

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "eltec-srp-ijk", name: "srpELTeC-ijk",
                                          adapter_class: "Nabu::Adapters::EltecSrpIjk", license_class: "open")
      load = lambda {
        Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                            full: true)
      }
      load.call
      counts = [catalog[:documents].count, catalog[:passages].count]
      assert_equal 3, counts.first
      revisions = catalog[:documents].select_hash(:urn, :revision)
      load.call
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
    end
  end
end
