# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "support/paced_crawl_conformance"
require "tmpdir"
require "fileutils"
require "json"

module Adapters
  # e-rara: the pre-1800 Latin/Greek prints of e-rara.ch over the per-title
  # plain text + the OAI-PMH MODS record, census from e-rara's mailed title
  # list (a ManualDrop file). Fixtures (test/fixtures/e-rara/README.md): an
  # 13-row cut of the list, four book titles and one volume of a
  # multi-volume work (record + text, three texts trimmed by blocks), the
  # work's METS, and two real refusal answers.
  class ERaraTest < Minitest::Test
    include AdapterConformance
    include PacedCrawlConformance

    FIXTURES = Nabu::TestSupport.fixtures("e-rara")
    E = Nabu::Adapters::ERara
    TEXT = %r{\Ahttps://www\.e-rara\.ch/download/fulltext/plain/(\d+)\z}
    # WebMock hands the OAI query back with its parameters re-ordered.
    RECORD = %r{\Ahttps://www\.e-rara\.ch/oai\?}

    # The otid of a stubbed text request (WebMock's uri carries the port).
    def text_otid(request) = request.uri.path[%r{/plain/(\d+)\z}, 1]

    # [metadataPrefix, otid] of a stubbed OAI GetRecord request.
    def record_request(request)
      query = request.uri.query_values
      [query.fetch("metadataPrefix"), query.fetch("identifier")[/\d+\z/]]
    end

    def conformance_adapter = E.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "e-rara"

    def quiet(slice: 10) = E.new(delay: 0, slice: slice, timeout_backoff: 0)

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(otid) = documents.find { |d| d.urn == "urn:nabu:e-rara:#{otid}" } || flunk("#{otid} missing")

    def fixture(*path) = File.binread(File.join(FIXTURES, *path))

    # A list whose crawl order is exactly +ids+: one Latin book row each,
    # a year apart.
    def write_list(dir, ids)
      rows = ids.each_with_index.map { |id, index| "Title #{id};book;#{id};Freigegeben;lat;#{1600 + index};;;;" }
      File.binwrite(File.join(dir, E::LIST_NAME), "﻿#{E::LIST_HEADER};;\r\n#{rows.join("\r\n")}\r\n")
    end

    def hold!(dir, otid, record: fixture("records", "6100348.xml"), text: fixture("text", "6100348.txt"))
      FileUtils.mkdir_p(File.join(dir, "records"))
      FileUtils.mkdir_p(File.join(dir, "text"))
      File.binwrite(File.join(dir, "records", "#{otid}.xml"), record)
      File.binwrite(File.join(dir, "text", "#{otid}.txt"), text)
    end

    # The paced-crawl conformance drives the titles lane through its real
    # wiring: the list is the universe, record + text on disk the held
    # rule, and the script answers over the stubbed e-rara routes (:ok a
    # real text + record, :denied a 403, :empty a 404 — upstream's own
    # no-OCR answer — :timeout a transport timeout, :fatal a 500).
    def paced_crawl_engine(dir:, ids:, slice:, script:)
      write_list(dir, ids)
      stub_request(:get, TEXT).to_return do |request|
        case script.call(text_otid(request))
        when :ok then { status: 200, body: fixture("text", "6100348.txt") }
        when :denied then { status: 403, body: PacedCrawlConformance::PC_REFUSAL_BODY }
        when :empty then { status: 404, body: fixture("responses", "no-text-404.html") }
        when :timeout then raise Net::ReadTimeout
        when :unserved then { status: 500, body: "" }
        when :fatal then raise OpenSSL::SSL::SSLError, PacedCrawlDroppedWireLaw::PCD_CERT
        end
      end
      stub_request(:get, RECORD).to_return(status: 200, body: fixture("records", "6100348.xml"))
      quiet(slice: slice).titles_crawl(dir)
    end

    def paced_crawl_hold!(dir, id) = hold!(dir, id)

    # -- the list -------------------------------------------------------------

    def test_the_list_reads_every_row_by_its_anchor
      list = E.read_list(File.join(FIXTURES, E::LIST_NAME))
      assert_equal 13, list.rows.size
      assert_empty list.unrecognized
      broken = list.rows.find { |row| row.otid == "17171302" }
      assert_equal "book", broken.type
      assert_empty broken.languages, "the row that lost its language field claims none — never a guess"
      assert_equal 1613, broken.year
      assert_match(/Institutiones religionis; ut vocat; christianae/, broken.title,
                   "semicolons inside a title stay in the title")
      part = list.rows.find { |row| row.otid == "1459225" }
      assert_equal ["journal", "[Historia sacramentaria]"], [part.parent_type, part.parent_title]
      assert_equal %w[lat grc], list.rows.find { |row| row.otid == "19625882" }.languages
    end

    def test_a_file_that_is_not_the_list_is_refused_with_one_sentence
      Dir.mktmpdir do |dir|
        path = File.join(dir, E::LIST_NAME)
        File.write(path, "<!DOCTYPE html><html>Error - 404</html>")
        assert_match(/not e-rara's title list/, E.list_complaint(path))
        assert_nil E.list_complaint(File.join(FIXTURES, E::LIST_NAME))
      end
    end

    def test_crawl_order_is_greek_first_then_print_year_with_works_in_place
      rows = E.read_list(File.join(FIXTURES, E::LIST_NAME)).rows
      order = E.crawl_rows(rows).map(&:otid)
      assert_equal %w[884441 150752 19625882], order.first(3), "the Greek-bearing titles lead, by print year"
      assert_equal %w[1459225 1470459 15317116 2425875 17171302 6100348 15039349 4713190], order.drop(3),
                   "then print year ascending, otid breaking the tie"
      refute_includes order, "29775217", "a cartographic sheet is never crawled"
      refute_includes order, "29963127", "nor an illustration sheet"
    end

    def test_a_work_expands_to_the_volumes_its_own_logical_div_points_at
      mets = fixture("works", "15317116.xml")
      assert_equal %w[15317117 15318020 15318907], E.volume_ids(mets, "15317116")
      assert_empty E.volume_ids(mets, "15317117"), "a volume id never expands the work's METS"
      diagnosis = conformance_adapter.titles_crawl(FIXTURES).diagnose
      assert_equal 12, diagnosis.census, "9 text-type rows + the held work's 3 volumes (the journal's METS " \
                                         "is not held, so it expands to nothing yet)"
    end

    # -- documents ------------------------------------------------------------

    def test_one_document_per_held_title_in_crawl_order
      refs = conformance_adapter.discover(FIXTURES).to_a
      assert_equal %w[884441 150752 19625882 15317117 6100348].map { |otid| "urn:nabu:e-rara:#{otid}" }, refs.map(&:id)
      assert_equal "15317116", refs[3].metadata["work"], "a volume names the work that expanded it"
      assert_nil refs[0].metadata["work"]
    end

    def test_a_greek_bearing_disputation_carries_the_record_axes
      d = doc("19625882")
      assert_equal "lat", d.language, "the record's first language code"
      meta = d.metadata
      assert_equal %w[lat grc], meta["languages"]
      assert_equal({ "not_before" => 1679, "not_after" => 1679, "raw" => "[ca. 1679]", "class" => "edition" },
                   meta["date"], "the print year, class edition — never a composition claim")
      assert_equal "Basileae", meta["place"], "the imprint place as the record transcribes it"
      assert_equal "sz", meta["place_country"]
      assert_equal({ "values" => %w[theses Hochschulschrift] }, meta.dig("facets", "genre"))
      assert_equal ["PDM 1.0", "https://creativecommons.org/publicdomain/mark/1.0/"],
                   meta.values_at("rights", "rights_url")
      assert_equal "machine-ocr", meta["text_nature"]
      assert_equal "https://doi.org/10.3931/e-rara-72046", meta["permalink"]
      assert_equal "typis Iacobi Bertschii", meta["publisher"]
      assert_equal(%w[prt hnr], meta["names"].map { |name| name["roles"].first })
      assert_nil meta["author"], "a printer and an honoree are no author"
      assert_match(/\AIuveni \.\.\. Ioh\. Rodolfo Wetstenio/, d.title)
    end

    def test_a_volume_reads_its_works_fields_and_keeps_its_own_rights
      d = doc("15317117")
      assert_equal "C. Plinii Secundi Historiae mundi libri XXXVII — 1", d.title
      meta = d.metadata
      assert_equal "lat", d.language
      assert_equal "Pline l'Ancien", meta["author"], "the work's primary name"
      assert_equal "Genève", meta["place"], "brackets stripped"
      assert_equal 1601, meta.dig("date", "not_before")
      assert_equal "15317116", meta["work_otid"]
      assert_equal "CC BY-SA 4.0", meta["rights"], "the per-title statement, read — never assumed PDM"
      assert_equal "Bibliothèque de Genève", meta["holding_library"]
    end

    def test_passages_are_the_text_bearing_pages_cited_by_their_ordinal
      d = doc("6100348")
      assert_equal 4, d.size, "the trimmed text holds four page blocks"
      assert_equal (1..4).map { |n| "urn:nabu:e-rara:6100348:#{n}" }, d.passages.map(&:urn)
      assert_equal({ "text_page" => 2 }, d.passages[1].annotations)
      assert_includes d.passages.map(&:text).join("\n"), "PHTHISI"
      assert_equal 4, d.metadata["pages_with_text"]
      assert_match(/never the printed page number/, d.metadata["ocr_note"])
    end

    def test_page_blocks_split_on_the_blank_line_and_keep_ordinal_gaps
      blocks = E.page_blocks("Prima pagina\nlinea\n\n— ; —\n\nTertia")
      assert_equal [[1, "Prima pagina\nlinea"], [2, "— ; —"], [3, "Tertia"]], blocks
      Dir.mktmpdir do |dir|
        FileUtils.cp_r(File.join(FIXTURES, "."), dir)
        File.binwrite(File.join(dir, "text", "6100348.txt"), "Prima\n\n— ; —\n\nTertia pagina")
        adapter = E.new
        ref = adapter.discover(dir).find { |r| r.id.end_with?(":6100348") }
        d = adapter.parse(ref)
        assert_equal %w[urn:nabu:e-rara:6100348:1 urn:nabu:e-rara:6100348:3], d.passages.map(&:urn),
                     "a letterless block mints nothing and leaves an honest gap"
        assert_equal 1, d.metadata["pages_letterless"]
      end
    end

    def test_language_codes_map_to_iso639_part3
      assert_equal "deu", E.language_for(%w[ger lat])
      assert_equal "grc", E.language_for(%w[gre]), "MARC gre on a pre-1800 print is the classics' Greek"
      assert_equal "fra", E.language_for(%w[mul fre lat]), "mul claims nothing; the next code does"
      assert_equal "und", E.language_for([])
    end

    # -- page language by script, the OCR figure ------------------------------

    # The fields the page-script reading adds to a document's metadata.
    OCR_KEYS = %w[ocr_claimed_scripts ocr_claimed_script_letter_share ocr_claimed_script_page_share
                  ocr_pages_without_claimed_script page_languages].freeze

    def test_a_greek_and_latin_record_labels_each_page_by_its_own_script
      d = doc("150752")
      assert_equal "grc", d.language, "the document keeps the record's first code"
      assert_equal %w[grc grc grc lat lat lat grc grc], d.passages.map(&:language),
                   "pages 1-2 are short noise and page 3 the mixed title page (the document's language); " \
                   "4-6 the Latin preface — page 5 with a Greek quotation; 7-8 the Greek text"
      assert_equal({ "grc" => 5, "lat" => 3 }, d.metadata["page_languages"])
      assert_equal({ "lat" => 7 }, doc("19625882").metadata["page_languages"],
                   "Greek type read as Latin letters stays Latin by its letters — the figure is what flags it")
    end

    def test_the_page_rule_needs_both_claims_enough_letters_and_a_clear_majority
      page = ->(text) { E.page_script(text) }
      both = %w[lat grc]
      greek = "λόγος καὶ ἀνθρώπος " * 3
      latin = "verbum et homo est " * 3
      assert_equal "grc", E.page_language(page.call(greek), languages: both, fallback: "lat")
      assert_equal "lat", E.page_language(page.call(latin), languages: both, fallback: "grc")
      assert_equal "lat", E.page_language(page.call(latin), languages: ["grc"], fallback: "lat"),
                   "one claimed language: never relabelled"
      assert_equal "grc", E.page_language(page.call(latin), languages: ["grc"], fallback: "grc"),
                   "a Greek-claimed page without Greek letters is bad OCR, not Latin"
      assert_equal "grc", E.page_language(page.call("verbum et homo"), languages: both, fallback: "grc"),
                   "too short to call"
      assert_equal "lat", E.page_language(page.call(greek + latin), languages: both, fallback: "lat"),
                   "too mixed to call"
      german = %w[deu grc lat]
      assert_equal "deu", E.page_language(page.call(latin), languages: german, fallback: "deu"),
                   "Latin letters cannot tell Latin from a second claimed Latin-script language"
      assert_equal "grc", E.page_language(page.call(greek), languages: german, fallback: "deu")
      marks = E.page_script("α΄ ΄΅ b")
      assert_equal [2, 1, 1], [marks.letters, marks.scripts["Greek"], marks.scripts["Latin"]],
                   "a script's signs that are not letters (tonos, dialytika tonos) never count — a share stays <= 1"
    end

    def test_a_single_language_record_never_relabels_and_its_bad_ocr_is_counted
      d = doc("884441")
      assert_equal ["grc"], d.passages.map(&:language).uniq
      meta = d.metadata
      assert_equal ["Greek"], meta["ocr_claimed_scripts"]
      assert_equal 3, meta["ocr_pages_without_claimed_script"], "Greek type read without one Greek letter"
      assert_in_delta 0.0, meta["ocr_claimed_script_letter_share"]
      assert_in_delta 0.0, meta["ocr_claimed_script_page_share"]
      assert_nil meta["page_languages"], "nothing relabelled, so no tally"
    end

    def test_the_ocr_figure_is_measured_over_the_page_letters
      d = doc("150752")
      texts = d.passages.map(&:text)
      letters = texts.map { |text| text.scan(/\p{L}/).size }
      claimed = texts.map { |text| text.scan(/[\p{L}&&[\p{Greek}\p{Latin}]]/).size }
      meta = d.metadata
      assert_equal %w[Greek Latin], meta["ocr_claimed_scripts"].sort
      assert_equal (claimed.sum.to_f / letters.sum).round(4), meta["ocr_claimed_script_letter_share"]
      assert_equal (letters.zip(claimed).count { |all, mine| mine * 2 >= all }.to_f / texts.size).round(4),
                   meta["ocr_claimed_script_page_share"]
      assert_equal 0, meta["ocr_pages_without_claimed_script"]
    end

    def test_the_page_reading_is_a_pure_relabel
      baseline = Class.new(E) { def self.page_language(_page, languages:, fallback:) = fallback } # rubocop:disable Lint/UnusedMethodArgument
      adapter = baseline.new
      adapter.discover(FIXTURES).each do |ref|
        before = adapter.parse(ref)
        after = doc(ref.id.delete_prefix("urn:nabu:e-rara:"))
        assert_equal [before.urn, before.language, before.title], [after.urn, after.language, after.title]
        assert_equal before.metadata.except(*OCR_KEYS), after.metadata.except(*OCR_KEYS), ref.id
        assert_equal before.passages.map { |p| [p.urn, p.text, p.sequence, p.annotations] },
                     after.passages.map { |p| [p.urn, p.text, p.sequence, p.annotations] }, ref.id
        assert_equal [before.language], before.passages.map(&:language).uniq, "the baseline is the old labelling"
      end
    end

    # -- the census of skips --------------------------------------------------

    def test_rejected_grains_and_works_are_skipped_by_rule_and_counted
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 4, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
      sheet = "skipped by rule (a single sheet without an OCR route)"
      assert_includes skips.notes, "1 list row(s) of type cartographic #{sheet}"
      assert_includes skips.notes, "1 list row(s) of type illustration_document #{sheet}"
      assert(skips.notes.any? { |note| note.start_with?("1 list row(s) of type multivolumework") })
      assert(skips.notes.any? { |note| note.start_with?("1 list row(s) of type journal") })
    end

    def test_a_held_text_outside_the_list_is_unrecognized
      Dir.mktmpdir do |dir|
        FileUtils.cp_r(File.join(FIXTURES, "."), dir)
        hold!(dir, "99999999")
        skips = E.new.discovery_skips(dir)
        assert_equal 1, skips.unrecognized
        assert(skips.notes.any? { |note| note.include?("text/99999999.txt") })
        refute(E.new.discover(dir).any? { |ref| ref.id.end_with?(":99999999") })
      end
    end

    def test_a_record_without_its_text_is_not_a_document
      Dir.mktmpdir do |dir|
        FileUtils.cp_r(File.join(FIXTURES, "."), dir)
        FileUtils.rm(File.join(dir, "text", "6100348.txt"))
        refute(E.new.discover(dir).any? { |ref| ref.id.end_with?(":6100348") }, "held = record AND text")
      end
    end

    # -- fetch ----------------------------------------------------------------

    # canonical/e-rara/ and its incoming/e-rara/ drop dir, the list dropped.
    def with_canonical(drop: true)
      Dir.mktmpdir do |root|
        workdir = File.join(root, "canonical", "e-rara")
        incoming = File.join(root, "incoming", "e-rara")
        FileUtils.mkdir_p([workdir, incoming])
        FileUtils.cp(File.join(FIXTURES, E::LIST_NAME), incoming) if drop
        yield workdir, incoming
      end
    end

    def test_without_the_list_the_sync_prints_the_instruction_card
      with_canonical(drop: false) do |workdir, _incoming|
        error = assert_raises(Nabu::ManualDrop::AwaitingAcquisition) { quiet.fetch(workdir) }
        assert_match(%r{incoming/e-rara/pre-latin-greek-1800\.csv}, error.message)
      end
    end

    def test_fetch_ingests_the_list_then_crawls_works_first_and_ledgers_refusals
      with_canonical do |workdir, incoming|
        stub_request(:get, RECORD).to_return do |request|
          prefix, otid = record_request(request)
          if prefix == "mets"
            otid == "15317116" ? { status: 200, body: fixture("works", "15317116.xml") } : { status: 404, body: "" }
          elsif otid == "4713190"
            { status: 200, body: fixture("responses", "oai-iddoesnotexist.xml") }
          else
            { status: 200, body: fixture("records", "#{otid}.xml") }
          end
        end
        texts = { "19625882" => fixture("text", "19625882.txt"), "15317117" => fixture("text", "15317117.txt"),
                  "6100348" => fixture("text", "6100348.txt"), "4713190" => fixture("text", "6100348.txt") }
        stub_request(:get, TEXT).to_return do |request|
          otid = text_otid(request)
          if otid == "15318020" then { status: 429, body: "slow down", headers: { "Retry-After" => "3600" } }
          elsif texts.key?(otid) then { status: 200, body: texts[otid] }
          else { status: 404, body: fixture("responses", "no-text-404.html") }
          end
        end

        report = quiet(slice: 20).fetch(workdir)
        assert File.file?(File.join(workdir, E::LIST_NAME)), "the drop moved into canonical"
        refute File.file?(File.join(incoming, E::LIST_NAME))
        assert File.file?(File.join(workdir, "works", "15317116.xml"))
        assert_match(/CLEAN STOP at 15318020/, report.notes, "a 429 ends the slice, the title stays selectable")
        ledger = JSON.parse(File.read(File.join(workdir, E::LEDGER_FILE)))
        works = JSON.parse(File.read(File.join(workdir, E::WORKS_LEDGER_FILE)))
        assert_equal ["1470459"], works["denied"], "a work METS that is not served is ledgered"
        assert_includes ledger["no-text"], "1459225", "a 404 text ledgers no-text without the record GET"
        assert_requested(:get, format(E::RECORD_URL, "mods", "1459225"), times: 0)
        assert_equal %w[urn:nabu:e-rara:19625882 urn:nabu:e-rara:15317117], E.new.discover(workdir).map(&:id)
      end
    end

    def test_a_site_wide_refusal_stops_clean_and_ledgers_nothing
      with_canonical do |workdir, _incoming|
        FileUtils.mv(File.join(workdir, "..", "..", "incoming", "e-rara", E::LIST_NAME), workdir)
        stub_request(:get, TEXT).to_return(status: 403, body: "<html>403 Forbidden</html>")
        stub_request(:get, E::IDENTIFY_URL).to_return(status: 403, body: "<html>403 Forbidden</html>")
        report = quiet(slice: 5).titles_crawl(workdir).slice!
        assert_empty(report.refused.select { |_klass, count| count.positive? })
        ledger = File.join(workdir, E::LEDGER_FILE)
        denied = File.file?(ledger) ? JSON.parse(File.read(ledger)).fetch("denied", []) : []
        assert_empty denied, "a block is never written down as per-title denials"
        assert_requested(:get, TEXT, times: 1)
      end
    end

    def test_an_oai_error_ledgers_no_record_and_stores_nothing
      with_canonical do |workdir, _incoming|
        FileUtils.mv(File.join(workdir, "..", "..", "incoming", "e-rara", E::LIST_NAME), workdir)
        stub_request(:get, TEXT).to_return(status: 200, body: fixture("text", "6100348.txt"))
        stub_request(:get, RECORD).to_return(status: 200, body: fixture("responses", "oai-iddoesnotexist.xml"))
        report = quiet(slice: 1).titles_crawl(workdir).slice!
        assert_equal({ "no-record" => 1 }, report.refused.select { |_klass, count| count.positive? })
        assert_empty Dir.glob(File.join(workdir, "text", "*"))
      end
    end

    def test_crawl_sha_moves_with_the_held_titles
      with_canonical do |workdir, _incoming|
        stub_request(:get, RECORD).to_return(status: 404, body: "")
        stub_request(:get, TEXT).to_return(status: 404, body: fixture("responses", "no-text-404.html"))
        first = quiet(slice: 2).fetch(workdir).sha
        assert_equal first, quiet(slice: 0).fetch(workdir).sha, "an idle sync keeps the crawl identity"
        hold!(workdir, "6100348")
        refute_equal first, quiet(slice: 0).fetch(workdir).sha
      end
    end

    # -- registration ---------------------------------------------------------

    def test_manifest_is_research_private_and_states_the_grant_terms
      manifest = E.manifest
      assert_equal "research_private", manifest.license_class
      assert_match(/non-commercial research library/, manifest.license)
      assert_match(/never redistributed/, manifest.license)
      assert_match(/uncorrected OCR/, manifest.license)
    end

    def test_registry_row_is_registered_wired_and_manual
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["e-rara"]
      refute_nil entry, "e-rara must be registered in config/sources/"
      assert_equal E, entry.adapter_class
      assert entry.wired, "wired after the verified first slice of 2026-11-28"
      assert_equal "manual", entry.sync_policy
      assert_predicate entry, :index_deferred?
    end

    def test_the_lanes_declare_the_schedule_and_the_pace
      assert_equal [E::SCHEDULE], Nabu::PacedCrawl.schedules_of(E)
      assert_equal 0.5, E::TITLES_CRAWL.delay, "two request starts per second at most"
      assert_equal %w[works titles], quiet.paced_crawls(FIXTURES).keys
    end
  end
end
