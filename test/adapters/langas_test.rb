# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "support/paced_crawl_conformance"
require "tmpdir"

module Adapters
  # LANGAS — Lenguas generales de América del Sur (CNRS; langas.cnrs.fr,
  # CC BY-NC-SA 2.0 FR → class nc): colonial and early republican documents
  # in Quechua, Guaraní and Tupi over the site's JSON interface, crawled on
  # the paced-crawl rail. One document = one record (its catalogue record,
  # its author record and its segments); one passage = one segment, the
  # paleographic transcription as text, the normalised transliteration,
  # the period European-language version and the modern translation as
  # layers. Fixtures (README): six real documents — Quechua 43 (Oré 1598),
  # 50 (O'Higgins 1819), 59 (the Huarochirí manuscript, 1608), Guaraní 10
  # (a cabildo letter, 1753), Tupi 96 (Thevet 1575) and 103 (the Oxford
  # manuscript, 1591) — and the four real corpus listings.
  class LangasTest < Minitest::Test
    include AdapterConformance
    include PacedCrawlConformance

    FIXTURES = Nabu::TestSupport.fixtures("langas")
    CANONICAL = File.join(FIXTURES, "canonical")
    L = Nabu::Adapters::Langas
    API = "https://langas.cnrs.fr/script/langasAPI.php"
    REQUEST = %r{\Ahttps://langas\.cnrs\.fr/script/langasAPI\.php\?(\w+)=(\w+)\z}

    def conformance_adapter = L.new
    def conformance_workdir = CANONICAL
    def conformance_expected_source_id = "langas"

    def quiet_adapter(slice: L::SLICE) = L.new(delay: 0, slice: slice, timeout_backoff: 0, sleeper: ->(_) {})

    def documents
      @documents ||= conformance_adapter.discover(CANONICAL).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(id) = documents.find { |d| d.urn == "urn:nabu:langas:#{id}" } || flunk("#{id} missing")

    def segment(id, seg)
      doc(id).passages.find do |p|
        p.urn == "urn:nabu:langas:#{id}:#{seg}"
      end || flunk("#{id}:#{seg}")
    end

    def raw(*parts) = File.binread(File.join(FIXTURES, *parts))

    def test_manifest_records_the_site_licence
      manifest = L.manifest
      assert_equal "nc", manifest.license_class
      assert_includes manifest.license, "https://creativecommons.org/licenses/by-nc-sa/2.0/fr/"
      assert_includes manifest.license, "LANGAS (2012-), Corpus diacrónico del quechua en línea (XVI-XIX)."
      assert_equal "langas-json", manifest.parser_family
    end

    def test_one_document_per_record_keyed_by_its_number
      assert_equal %w[10 103 43 50 59 96].map { |id| "urn:nabu:langas:#{id}" }, documents.map(&:urn).sort
      assert_equal({ "10" => "gn", "43" => "qwc", "50" => "qwc", "59" => "qwc", "96" => "tpn", "103" => "tpn" },
                   documents.to_h { |d| [d.urn.split(":").last, d.language] })
      assert_equal "Hatun Chile llaqtaq apunmi", doc(50).title
    end

    def test_a_segment_carries_the_paleography_with_its_layers
      first = segment(50, 1)
      assert_equal "Hatun Chile Llactacc Apunmi. Quellcamuyqui : Tucuy hatun Quichua, Aymara, Puquina " \
                   "Llacctacunapi causaccunaman, tucuy, tucuyman.", first.text
      assert_equal "Hatun Chile Llaqtaq apunmi qillqamuyki tukuy hatun Quichua, Aymara, Puquina " \
                   "llaqtakunapi kawsaqkunaman, tukuy-tukuyman.", first.annotations["transliteration"]
      assert_equal "El presidente de Chile os escribe a todos vosotros que vivís en los pueblos quichuas, " \
                   "aymaras y puquinas, a todos.", first.annotations["translation"]
      assert_nil first.annotations["text_layer"]
      assert_equal 12, doc(50).passages.size
      assert(doc(50).passages.all? { |p| p.language == "qwc" })
    end

    def test_upstream_markup_and_entities_leave_the_text
      fifth = segment(50, 5)
      assert_includes fifth.annotations["transliteration"], "Mexico llaqtapi"
      assert_includes fifth.annotations["translation"], "los \" cuellos rojos \"."
      refute(documents.flat_map(&:passages).any? { |p| p.text.match?(/<|&gt|&quot/) })
    end

    def test_the_period_european_version_rides_its_own_layer
      second = segment(10, 2)
      assert_equal "Ore pabȇngatu oroñemondĭy guaçuete, nde quatia orohendúramo,", second.text
      assert_equal "Ore pavẽ ngatu oroñemondýi guasu ete nde kuatia orohendu ramo,",
                   second.annotations["transliteration"]
      assert_equal "Todos nosotros nos hemos espantado grandemente oyendo tu carta:",
                   second.annotations["original_version"]
      assert_nil second.annotations["translation"]
    end

    # The Huarochirí manuscript carries no paleographic layer upstream: its
    # segments are the normalised transliteration (with the modern Spanish
    # translation), taken as the text and declared so on every passage.
    def test_a_document_without_paleography_reads_its_transliteration_and_says_so
      seventh = segment(59, 7)
      assert_equal "Ancha ñawpa pachaqa huk waka ñiŝqaŝ Yanañamca Tutañamca ŝutiyuq karqan.", seventh.text
      assert_equal "transliteration", seventh.annotations["text_layer"]
      assert_nil seventh.annotations["transliteration"]
      assert seventh.annotations["translation"].start_with?("Dicen que en tiempos muy antiguos")
      assert_equal "transliteration", doc(59).metadata["text_layer"]
      assert_equal "paleography", doc(50).metadata["text_layer"]
    end

    # Segment 1 of the Oxford manuscript has an empty paleography and no
    # transliteration — only the Portuguese heading of the period version:
    # no Tupi text, so no passage; counted on the document.
    def test_a_segment_with_no_text_in_either_layer_mints_no_passage
      assert_equal(%w[2 3 4 5], doc(103).passages.map { |p| p.urn.split(":").last })
      assert_equal 1, doc(103).metadata["segments_without_text"]
    end

    def test_windows_1252_controls_are_decoded_at_the_boundary
      # Thevet 1575, segment 1: upstream serves "b\u0092-amo" — a cp1252
      # right quote stored as the C1 control U+0092 (bytes C2 92).
      assert_includes raw("canonical", "docs", "96", "extracts.json"), "b\xC2\x92-amo".b
      first = segment(96, 1)
      assert_includes first.text, "b’-amo"
      refute_match(/[\u0080-\u009f]/, documents.flat_map(&:passages).map(&:text).join)
    end

    def test_the_record_mines_dates_places_people_and_genre
      meta = doc(10).metadata
      assert_equal({ "not_before" => 1753, "not_after" => 1753, "raw" => "1753.07.20" }, meta["date"])
      assert_equal "Concepcion", meta["place"]
      assert_equal "Jose Andonaegui", meta["recipient"]
      assert_equal "Neengyru, Nicolas", meta["author"]
      assert_equal "Ñe’engyrú, Nicolás (Concepción)", meta["author_label"]
      author = meta["persons"].first
      assert_equal({ "role" => "author", "name" => "Neengyru", "first_name" => "Nicolas", "century" => "18",
                     "office" => "corregidor" }, author)
      assert_equal({ "genre" => { "value" => "Correspondance, testaments et pétitions" } }, meta["facets"])
      assert_equal "Carta al gobernador de Buenos Aires, Jose de Andonaegui", meta["title_full"]
      assert_equal({ "paleography" => { "by" => "Capucine Boidin", "date" => "05/2013" },
                     "transliteration" => { "by" => "Angelica Otazu", "date" => "05/2013" },
                     "original_version" => { "date" => "05/2013" } }, meta["transcribers"])
      assert_equal "guarani", meta["corpus"]
    end

    def test_a_year_of_writing_dates_the_document_and_an_unnamed_author_names_none
      meta = doc(59).metadata
      assert_equal({ "not_before" => 1608, "not_after" => 1608, "raw" => "1608" }, meta["date"])
      assert_nil meta["author"]
      assert_nil meta["place"]
      assert_equal "Paris", doc(96).metadata["place"]
      assert_equal "Antérieur à 1591", doc(103).metadata["comment"]
    end

    # Upstream's siglum is cut by bytes in its database: "[q_Ore\xC3_1598_Symb]"
    # ends inside "é". The record is read with the severed byte dropped.
    def test_a_record_with_a_byte_severed_siglum_still_parses
      refute raw("canonical", "docs", "43", "document.json").dup.force_encoding("UTF-8").valid_encoding?
      assert_equal "[q_Ore_1598_Symb]", doc(43).metadata["ref"]
      assert_equal "Symbolo Feria Segunda", doc(43).title
    end

    # A held record whose segments carry no text at all would be skipped by
    # rule at discover and counted (no real specimen before the first crawl).
    def test_a_record_with_no_text_segment_is_skipped_by_rule_and_counted
      Dir.mktmpdir do |dir|
        FileUtils.cp_r(File.join(CANONICAL, "docs"), dir)
        body = raw("canonical", "docs", "103", "extracts.json").gsub(/"text_paleo":"[^"]*"/n, '"text_paleo":""')
        File.binwrite(File.join(dir, "docs", "103", "extracts.json"), body)
        adapter = conformance_adapter
        refute(adapter.discover(dir).any? { |ref| ref.id.end_with?(":103") })
        skips = adapter.discovery_skips(dir)
        assert_equal 1, skips.skipped_by_rule
        assert(skips.notes.any? { |note| note.start_with?("docs/103: no segment carries text") })
      end
    end

    def test_the_listings_are_census_and_nothing_is_a_stray
      skips = conformance_adapter.discovery_skips(CANONICAL)
      assert_equal 0, skips.unrecognized
      assert_equal 0, skips.skipped_by_rule
    end

    def test_the_census_reads_every_listed_record
      ids = L.listing_ids(CANONICAL)
      assert_equal 118, ids.size, "guarani 81 + quechua 31 + tupi 6 + aymara 0"
      assert_equal %w[1 2 3], ids.first(3)
      assert_includes ids, "59"
      assert_equal "103", ids.last
    end

    # -- fetch: the census + the documents lane ------------------------------

    RECORD_FILES = { "fiche_document" => "document.json", "fiche_auteur" => "author.json",
                     "extraits" => "extracts.json" }.freeze

    # The API over the fixtures: a fixture record answers its own files,
    # any other listed id the files of +stand_in+, or {"data":[]} when it
    # is nil.
    def stub_api(counts: nil, stand_in: "50")
      fixtures = Dir.children(File.join(CANONICAL, "docs"))
      stub_request(:get, REQUEST).to_return do |request|
        key, value = request.uri.query.to_s.split("=", 2)
        body = case key
               when "corpus_count" then counts || raw("canonical", "map", "corpus-count.json")
               when "corpus" then raw("canonical", "map", "corpus-#{value}.json")
               else
                 record = fixtures.include?(value) ? value : stand_in
                 record ? raw("canonical", "docs", record, RECORD_FILES.fetch(key)) : empty
               end
        { status: 200, body: body }
      end
    end

    def empty = raw("api", "fiche-document-9999.json")

    def test_fetch_takes_the_census_then_crawls_the_records
      stub_api
      Dir.mktmpdir do |dir|
        report = quiet_adapter.fetch(dir)
        assert_equal 118, Dir.children(File.join(dir, "docs")).size
        %w[corpus-count.json corpus-1.json corpus-2.json corpus-3.json corpus-4.json].each do |file|
          assert File.file?(File.join(dir, "map", file)), file
        end
        refute_nil report.sha
        assert_equal 118, quiet_adapter.discover(dir).count
        assert_equal 0, quiet_adapter.discovery_skips(dir).unrecognized
        %w[document.json author.json extracts.json].each do |file|
          assert_equal raw("canonical", "docs", "59", file), File.binread(File.join(dir, "docs", "59", file))
        end
      end
    end

    def test_a_record_answering_no_data_is_ledgered_empty
      stub_api(stand_in: nil)
      Dir.mktmpdir do |dir|
        quiet_adapter(slice: 3).fetch(dir)
        ledger = JSON.parse(File.read(File.join(dir, L::LEDGER_FILE)))
        assert_includes ledger["empty"], "1"
        refute Dir.exist?(File.join(dir, "docs", "1"))
      end
    end

    def test_a_listing_short_of_its_count_is_refused_as_truncated
      counts = raw("canonical", "map", "corpus-count.json").sub('"cpt":"6"', '"cpt":"7"')
      stub_api(counts: counts, stand_in: nil)
      Dir.mktmpdir do |dir|
        error = assert_raises(Nabu::FetchError) { quiet_adapter.fetch(dir) }
        assert_match(/TRUNCATED/, error.message)
        refute Dir.exist?(File.join(dir, "map"))
      end
    end

    def test_the_crawl_list_hook_takes_the_census_once
      stub_api(stand_in: nil)
      Dir.mktmpdir do |dir|
        crawler = quiet_adapter
        assert Nabu::PacedCrawl.seeds_census?(crawler)
        assert crawler.paced_crawls(dir).values.all?(&:universe_empty?)
        assert_equal "census: 118 record(s) over 4 corpora", crawler.ensure_crawl_census!(dir)
        refute crawler.paced_crawls(dir).values.any?(&:universe_empty?)
        assert_nil crawler.ensure_crawl_census!(dir), "a held census is not fetched again"
        assert_requested :get, "#{API}?corpus_count=1", times: 1
        refute Dir.exist?(File.join(dir, "docs")), "the hook fetches no record"
      end
    end

    def test_the_lane_keeps_its_declared_etiquette
      lane = L::DOCUMENT_CRAWL
      assert_equal ["documents", ".langas-crawl.json", 2.0, 200], [lane.name, lane.ledger_file, lane.delay, lane.slice]
      assert_equal 1, lane.schedule.slices_per_phase
      Dir.mktmpdir { |dir| assert_equal ["documents"], quiet_adapter.paced_crawls(dir).keys }
    end

    # -- the paced-crawl conformance hooks -----------------------------------

    def write_listing(dir, ids)
      FileUtils.mkdir_p(File.join(dir, "map"))
      rows = ids.map { |id| %({"fiche_document_id":"#{id}","Ref":"[x]"}) }.join(",")
      File.write(File.join(dir, "map", "corpus-1.json"), %({"data":[#{rows}]}))
    end

    # One record is three GETs (its catalogue record first): the script is
    # asked once per record, on the first, and its answer serves the rest.
    def paced_crawl_engine(dir:, ids:, slice:, script:)
      answers = {}
      stub_request(:get, REQUEST).to_return do |request|
        key, value = request.uri.query.to_s.split("=", 2)
        answers[value] = script.call(value) if key == "fiche_document"
        case answers.fetch(value)
        when :ok
          file = { "fiche_document" => "document.json", "fiche_auteur" => "author.json",
                   "extraits" => "extracts.json" }.fetch(key)
          { status: 200, body: raw("canonical", "docs", "50", file) }
        when :denied then { status: 403, body: PacedCrawlConformance::PC_REFUSAL_BODY }
        when :empty then { status: 200, body: empty }
        when :timeout then raise Net::ReadTimeout
        when :fatal then { status: 500, body: "server error" }
        end
      end
      write_listing(dir, ids)
      quiet_adapter(slice: slice).document_crawl(dir)
    end

    def paced_crawl_hold!(dir, id)
      target = File.join(dir, "docs", id)
      FileUtils.mkdir_p(target)
      %w[document.json author.json extracts.json].each do |file|
        File.binwrite(File.join(target, file), raw("canonical", "docs", "50", file))
      end
    end
  end
end
