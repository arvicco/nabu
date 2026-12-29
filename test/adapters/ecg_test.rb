# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "support/paced_crawl_conformance"
require "fileutils"
require "tmpdir"

module Adapters
  # The Epigraphic Corpus of Georgia (Ilia State University; every record
  # CC BY-NC-SA 3.0 → class nc): one document per inscription record plus
  # its Georgian and English translation siblings, crawled on the
  # paced-crawl rail from the site's list page. Fixtures: four whole
  # records, the list cut to six articles, the two rejected grains
  # (test/fixtures/ecg/README.md).
  class EcgTest < Minitest::Test
    include AdapterConformance
    include PacedCrawlConformance

    FIXTURES = Nabu::TestSupport.fixtures("ecg")
    CANONICAL = File.join(FIXTURES, "canonical")
    E = Nabu::Adapters::Ecg
    BROWSE = "https://epigraphy.iliauni.edu.ge/browse.html"
    RECORD = %r{\Ahttps://epigraphy\.iliauni\.edu\.ge/xml/([A-Za-z]*\d+)\.xml\z}

    def conformance_adapter = E.new
    def conformance_workdir = CANONICAL
    def conformance_expected_source_id = "ecg"

    def quiet_adapter(slice: E::SLICE) = E.new(delay: 0, slice: slice, timeout_backoff: 0, sleeper: ->(_) {})

    def documents
      @documents ||= conformance_adapter.discover(CANONICAL).to_h do |ref|
        [ref.id.delete_prefix("urn:nabu:ecg:"), conformance_adapter.parse(ref)]
      end
    end

    def doc(id) = documents.fetch(id) { flunk("#{id} missing") }
    def record(name) = File.read(File.join(CANONICAL, "xml", "#{name}.xml"))
    def home_page = File.read(File.join(FIXTURES, "rejected", "xml-ECG01-home-page.html"))
    def browse = File.read(File.join(CANONICAL, "browse.html"))

    def test_manifest_quotes_the_in_record_licence
      manifest = E.manifest
      assert_equal "nc", manifest.license_class
      assert_includes manifest.license, "http://creativecommons.org/licenses/by-nc-sa/3.0/"
      assert_includes manifest.license, "დოკუმენტი ვრცელდება Creative Commons " \
                                        "Attribution-NonCommercial-ShareAlike 3.0 ლიცენზიით."
      assert_equal "epidoc-inscription", manifest.parser_family
    end

    def test_one_document_per_held_record_plus_translation_siblings
      assert_equal %w[ecg002 ecg002-en ecg002-ka ecg0100 ecg0100-ka ecg400 ecg400-ka ecg902], documents.keys.sort
      assert_equal "წილკნის აკლდამის ბერძნული წარწერა (Tsilkani Tomb Greek inscription)", doc("ecg002").title
      assert_equal "eng", doc("ecg002-en").language
      assert_equal "kat", doc("ecg002-ka").language
      assert doc("ecg002-en").first.text.start_with?("I, Tikas and the priest")
    end

    def test_the_greek_edition_reads_line_by_line_with_its_lemmata
      greek = doc("ecg002")
      assert_equal "grc", greek.language
      assert_equal 7, greek.count
      line = greek.find { |p| p.urn == "urn:nabu:ecg:ecg002:2" }
      assert_equal "ἐγὼ Τικᾶς καὶ ἡσυ[χαστὴς]", line.text, "the restored letters print in square brackets"
      assert_includes line.annotations["words"], { "form" => "ἐγὼ", "lemma" => "ἐγώ" }
      assert_nil greek.metadata["upstream_language"]
    end

    def test_georgian_within_the_old_georgian_band_reads_oge
      khtsisi = doc("ecg902")
      assert_equal "oge", khtsisi.language
      assert_equal %w[oge], khtsisi.map(&:language).uniq
      assert_equal "ka", khtsisi.metadata["upstream_language"]
      assert_equal "სახელითა ღმრთისაითა მე გლახაკ", khtsisi.first.text, "abbreviations read expanded"
      assert_equal "oge", doc("ecg400").language, "X–XI closes at 1100, inside the band"
    end

    def test_later_georgian_keeps_the_modern_code
      karzameti = doc("ecg0100")
      assert_equal "kat", karzameti.language
      assert_equal "ka", karzameti.metadata["upstream_language"]
      assert_equal({ "not_before" => 1500, "not_after" => 1600, "raw" => "XVI", "evidence" => "historical context" },
                   karzameti.metadata["date"])
      assert_equal "ECG0100", karzameti.metadata["idno"], "the record filed under its list id, served as ECG100.xml"
    end

    def test_an_attribute_less_date_is_read_from_its_label
      assert_equal({ "raw" => "1002", "not_before" => 1002, "not_after" => 1002, "basis" => "label" },
                   doc("ecg902").metadata["date"])
    end

    def test_the_header_axes_are_mined
      meta = doc("ecg002").metadata
      assert_equal({ "value" => "საამშენებლო", "english" => "Building" }, meta.dig("facets", "genre"))
      assert_equal({ "value" => "აკლდამა", "raw" => "http://www.eagle-network.eu/voc/objtyp/lod/447" },
                   meta.dig("facets", "object_type"))
      assert_equal "წილკანი", meta.dig("place", "ancient")
      assert_equal "Tsilkani", meta.dig("place", "ancient_en")
      assert_equal "https://memkvidreoba.gov.ge/objects/immovable/immovableObject?id=11883",
                   meta.dig("place", "heritage_ref")
      assert_equal ["თინათინ ყაუხჩიშვილი"], meta["editors"]
      assert_equal "აქაროს მთა, დაღესტანი", doc("ecg400").metadata.dig("place", "ancient")
    end

    def test_the_inscribed_script_rides_a_facet
      assert_equal({ "value" => "Asomtavruli", "raw" => "mtavruli" }, doc("ecg902").metadata.dig("facets", "script"))
      assert_equal({ "value" => "ამოკვეთილი" }, doc("ecg902").metadata.dig("facets", "execution"))
      assert_nil doc("ecg002").metadata.dig("facets", "script")
    end

    def test_label_dates_cover_years_ranges_and_centuries
      parser = Nabu::Adapters::EcgEpidocParser.new(urn_prefix: "urn:nabu:ecg:")
      {
        "1010-1033" => [1010, 1033], "991-1048/49" => [991, 1049], "XI" => [1001, 1100],
        "X-XI" => [901, 1100], "IV-III BC" => [-400, -201], "XV ს-ის 70-იანი წლები" => nil, "" => nil
      }.each do |label, bounds|
        read = parser.send(:label_bounds, label)
        bounds ? assert_equal(bounds, read, label) : assert_nil(read, label)
      end
    end

    def test_discovery_states_the_unserved_and_the_repeated_listings
      skips = conformance_adapter.discovery_skips(CANONICAL)
      assert_equal 2, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
      assert_includes skips.notes, "ECG01: awaiting the crawl"
      assert(skips.notes.any? { |note| note.start_with?("ECG01: listed 2 times") })
      Dir.mktmpdir do |dir|
        FileUtils.cp_r("#{CANONICAL}/.", dir)
        File.write(File.join(dir, E::LEDGER_FILE), JSON.generate("no-record" => ["ECG01"]))
        assert(conformance_adapter.discovery_skips(dir).notes.any? { |note| note.include?("ledgered no-record") })
      end
    end

    def test_the_list_page_is_the_census
      listing = E.listing(browse)
      assert_equal %w[ECG002 ECG01 ECG01 ECG0100 ECG400 ECG902], listing.ids
      assert_equal 510, listing.advertised
      assert_equal({ "ECG01" => 2 }, listing.repeats)
      assert_equal %w[ECG0100 ECG100], E.spellings("ECG0100")
      assert_equal %w[ECG01], E.spellings("ECG01")
      assert_equal %w[ECG902], E.spellings("ECG902")
    end

    # -- fetch -----------------------------------------------------------------

    def test_fetch_reads_the_list_then_crawls_the_records
      served = { "ECG002" => record("ECG002"), "ECG100" => record("ECG0100"), "ECG400" => record("ECG400"),
                 "ECG902" => record("ECG902") }
      asked = []
      stub_request(:get, BROWSE).to_return(status: 200, body: browse)
      stub_request(:get, RECORD).to_return do |request|
        name = File.basename(request.uri.path, ".xml")
        asked << name
        { status: 200, body: served.fetch(name) { home_page } }
      end
      Dir.mktmpdir do |dir|
        report = quiet_adapter.fetch(dir)
        refute_nil report.sha
        assert_equal %w[ECG002 ECG01 ECG0100 ECG100 ECG400 ECG902], asked
        assert_equal record("ECG0100"), File.read(File.join(dir, "xml", "ECG0100.xml"))
        assert_equal ["ECG01"], JSON.parse(File.read(File.join(dir, E::LEDGER_FILE)))["no-record"]
        assert_equal 8, quiet_adapter.discover(dir).count
        assert(quiet_adapter.discovery_skips(dir).notes.any? { |note| note.include?("ledgered no-record") })
      end
    end

    def test_a_list_naming_nothing_is_refused
      stub_request(:get, BROWSE).to_return(status: 200, body: home_page)
      Dir.mktmpdir do |dir|
        assert_raises(Nabu::FetchError) { quiet_adapter.fetch(dir) }
        refute File.exist?(File.join(dir, "browse.html"))
      end
    end

    def test_the_lane_keeps_its_declared_etiquette
      lane = E::RECORD_CRAWL
      assert_equal ["records", ".ecg-crawl.json", 3.0, 260], [lane.name, lane.ledger_file, lane.delay, lane.slice]
      Dir.mktmpdir { |dir| assert_equal ["records"], quiet_adapter.paced_crawls(dir).keys }
    end

    # -- the paced-crawl conformance hooks -------------------------------------

    def paced_crawl_engine(dir:, ids:, slice:, script:)
      stub_request(:get, RECORD).to_return do |request|
        case script.call(File.basename(request.uri.path, ".xml"))
        when :ok then { status: 200, body: record("ECG002") }
        when :denied then { status: 403, body: PacedCrawlConformance::PC_REFUSAL_BODY }
        when :empty then { status: 200, body: home_page }
        when :timeout then raise Net::ReadTimeout
        when :unserved then { status: 500, body: "server error" }
        when :fatal then raise OpenSSL::SSL::SSLError, PacedCrawlDroppedWireLaw::PCD_CERT
        end
      end
      articles = ids.map { |id| %(<article class="inscription-item" data-id="#{id}"></article>) }.join
      File.write(File.join(dir, "browse.html"), "<html><body>#{articles}</body></html>")
      quiet_adapter(slice: slice).record_crawl(dir)
    end

    def paced_crawl_hold!(dir, id)
      FileUtils.mkdir_p(File.join(dir, "xml"))
      File.write(File.join(dir, "xml", "#{id}.xml"), record("ECG002"))
    end
  end
end
