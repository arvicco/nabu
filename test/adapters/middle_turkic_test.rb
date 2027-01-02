# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "support/adapter_conformance"

module Adapters
  # middle-turkic — the Uppsala database of Middle Turkic documents
  # (Károly & Németh, eds; CC BY 4.0): Khwarezmian Turkic and Middle Karaim
  # manuscripts in the editors' Latin transcription, read from the site's
  # manuscript pages (metadata) and transcription fragments (text). One
  # document per manuscript; one passage per folio side of a chapter.
  # Fixture: three real manuscript pages (K1057, JSul.III.02, JSul.III.65),
  # four transcription fragments (K1057 trimmed at folio 73r; Esther 1–2 of
  # JSul.III.65; Ruth 1 of JSul.III.02), the two set lists, and the rejected
  # grain — a fragment answering "Transcription Is Not Available!".
  class MiddleTurkicTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("middle-turkic")
    URN = "urn:nabu:middle-turkic"
    ADAPTER = Nabu::Adapters::MiddleTurkic
    FETCH = Nabu::Adapters::MiddleTurkicFetch

    def conformance_adapter = ADAPTER.new(delay: 0)
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "middle-turkic"
    def conformance_search_source(passage) = ADAPTER.search_source(passage.text)

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def passage(key, citation)
      doc(key).passages.find { |p| p.urn == "#{URN}:#{key}:#{citation}" } ||
        flunk("#{key}:#{citation} missing")
    end

    # --- discover + the rejected grain --------------------------------------------

    def test_discovers_one_document_per_manuscript_page_with_a_transcription
      ids = conformance_adapter.discover(FIXTURES).map(&:id)
      assert_equal %W[#{URN}:K1057 #{URN}:ONUk #{URN}:JSul.I.04 #{URN}:JSul.III.02 #{URN}:JSul.III.65], ids
    end

    def test_a_fragment_without_a_transcription_is_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 1, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
      assert(skips.notes.any? { |note| note.include?("JSul.III.65/017.000.html") && note.include?("Not Available") })
    end

    def test_a_workdir_without_pages_discovers_nothing
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    # --- parse: the Khwarezmian fortune-telling book -------------------------------

    def test_k1057_is_khwarezmian_turkic_folio_by_folio
      k = doc("K1057")
      assert_equal "zkh", k.language
      assert_equal %W[#{URN}:K1057:1.71v #{URN}:K1057:1.72r #{URN}:K1057:1.72v], k.passages.map(&:urn)
      first = passage("K1057", "1.71v")
      assert_equal "zkh", first.language
      assert first.text.start_with?("بسم الله الرحمن الرحيم\nKim ärsä ne kim ḥāǰat tiläsä bu kitāb ičindä tapïlur.")
      assert_equal 9, first.annotations.fetch("lines")
    end

    def test_a_footnote_rides_the_passage_and_leaves_the_line
      first = passage("K1057", "1.71v")
      assert_equal ["(3) K1507: spelled محاب; a scribal error."], first.annotations.fetch("notes")
      assert_includes first.text, "bu ma mu[ǰ]āb turur yaʿnī"
    end

    def test_a_boxed_table_reads_row_by_row_with_its_cells_joined
      table = passage("K1057", "1.72r")
      assert table.text.start_with?("alīf: bir | bā: eki | tā: tört | s̠ā: säkiz | ǰīm: üč\n")
      assert_equal 6, table.annotations.fetch("lines")
    end

    # --- parse: the Karaim manuscripts --------------------------------------------

    def test_karaim_passages_cite_book_chapter_and_folio
      urns = doc("JSul.III.65").passages.map { |p| p.urn.delete_prefix("#{URN}:JSul.III.65:") }
      assert_equal %w[17.1.5r 17.1.5v 17.1.6r 17.1.5v-2 17.2.5v 17.2.7r 17.2.7v 17.2.9r], urns
    end

    # JSul.I.04 (the Lutsk Job of 1814) prints each folio as one running row
    # of numbered verses — <tr><td colspan="2">[1] …</td></tr> — with no
    # line-index cell.
    def test_a_folio_printed_as_one_unnumbered_row_is_kept
      job = doc("JSul.I.04")
      assert_equal "kdr", job.language
      assert_equal %w[1r 1v 2r 2v 3r 3v 4r 4v 5r 5v].map { |folio| "#{URN}:JSul.I.04:18.1.#{folio}" },
                   job.passages.map(&:urn)
      first = passage("JSul.I.04", "18.1.1r")
      assert first.text.start_with?("[1] Kiši edi jerinde ʿUcnun Ijov aty anyn da edi ol kiši ol tügel")
      assert first.text.end_with?("[2] Da tuvduruldular anar jedi er ulanlar da üč qyzlar.")
      assert_equal 1, first.annotations.fetch("lines")
      assert_match(/only the Karaim text/, first.annotations.fetch("notes").first)
    end

    # ONUk and ADub.III.73 put the folio label inside the facsimile link:
    # <h5><a class="open-image" data-facs="ONUk.1v.jpg">1v</a></h5>.
    def test_a_folio_label_inside_the_facsimile_link_opens_its_page
      onuk = doc("ONUk")
      assert_equal %W[#{URN}:ONUk:1.1r #{URN}:ONUk:1.1v], onuk.passages.map(&:urn)
      first = passage("ONUk", "1.1r")
      assert first.text.start_with?("qara ḫān ulusnï tüzätti bilib ḫudānï unutub yaman iš qïlïb")
      refute_match(/1v\z/, first.text, "the next folio's label never joins the last line")
      assert_equal "zkh", onuk.language
      refute onuk.metadata.key?("date"), "ONUk's Date of Copying is Unknown"
    end

    def test_a_chapter_opening_mid_page_continues_the_previous_folio
      opening = passage("JSul.III.65", "17.2.5v")
      assert_equal "5v", opening.annotations.fetch("folio")
      assert_equal "…13", opening.annotations.fetch("first_line")
      assert opening.text.start_with?("אחר הדברים ב׳\n[1] Son ol islerden ol ušpulardan japyrylɣacoq qaḥiri ol bijnin")
    end

    def test_the_karaim_text_keeps_the_verse_numbers_and_hebrew_cues
      ruth = passage("JSul.III.02", "8.1.223r")
      assert_equal "kdr", ruth.language
      assert_includes ruth.text, "[1] Da edi šaraʿat etkän künlärindä ol"
      assert_includes ruth.text, "[2] ושם. Da aty ol kišiniŋ Elimeleḫ"
      assert_equal "Ruth 1", ruth.annotations.fetch("heading")
    end

    def test_a_passage_wholly_in_hebrew_letters_is_hebrew
      assert_equal "heb", ADAPTER.passage_language("ויהי בימי אחשורוש הוא אחשורוש המלך מהדו ועד כוש", "kdr")
      assert_equal "kdr", ADAPTER.passage_language("[2] בימים Ol vaḥtlarda", "kdr")
    end

    def test_the_search_form_rejoins_words_split_at_a_line_end
      page = passage("JSul.III.65", "17.1.5r")
      assert_includes page.text, "tirlik-\nte tuttu"
      assert_includes page.text_normalized, "tirlikte"
      assert_equal "a b", ADAPTER.search_source("a\nb")
    end

    # --- metadata: date, place, variety, licence ------------------------------------

    def test_the_oldest_karaim_manuscript_is_dated_and_placed
      meta = doc("JSul.III.02").metadata
      assert_equal({ "not_before" => 1648, "not_after" => 1687, "raw" => "After 1648, before 1687" },
                   meta.fetch("date"))
      assert_equal "Crimea", meta.fetch("orig_place")
      assert_equal "Eastern Karaim", meta.fetch("variety")
      assert_equal "Hebrew", meta.fetch("ms_script")
      assert_equal "Warsaw, Poland", meta.fetch("settlement")
      assert_match(/Sulimowicz-Keruth, Anna and Michał Németh\. 2025/, meta.fetch("citation"))
      assert_equal "Creative Commons Attribution 4.0 International", meta.fetch("licensing")
    end

    def test_k1057_dates_around_1362_and_names_no_place_of_copying
      meta = doc("K1057").metadata
      assert_equal({ "not_before" => 1362, "not_after" => 1362, "raw" => "Around 1362", "circa" => true },
                   meta.fetch("date"), "the page's \"Around\" rides as circa, never an exact year")
      refute meta.key?("orig_place"), "upstream: Place of Copying Unknown"
      assert_equal "Istanbul, Türkiye", meta.fetch("settlement")
      assert_equal "Arabic", meta.fetch("ms_script")
      assert_equal "K1057 — A fortune-telling book in Khwarezmian Turkic.", doc("K1057").title
    end

    def test_a_century_date_bands_the_century
      meta = doc("JSul.III.65").metadata
      assert_equal({ "not_before" => 1701, "not_after" => 1800, "raw" => "18th century" }, meta.fetch("date"))
      assert_equal "Halych", meta.fetch("orig_place")
      assert_equal "South-Western Karaim", meta.fetch("variety")
    end

    # The Karaim variety label rides as the dialect facet the
    # middle-turkic-karaim-variety lect rule reads (kdr:mid/east, /nw, /sw);
    # a Khwarezmian page's Language field names the language, no variety.
    def test_the_karaim_variety_label_rides_as_the_dialect_facet
      assert_equal({ "values" => ["Eastern Karaim"] }, doc("JSul.III.02").metadata.dig("facets", "dialect"))
      assert_equal({ "values" => ["South-Western Karaim"] }, doc("JSul.III.65").metadata.dig("facets", "dialect"))
      refute doc("K1057").metadata.key?("facets"), "Khwarezmian Turkic is the language, not a Karaim variety"
    end

    def test_the_date_ladder_reads_every_form_upstream_uses
      {
        "5480 A.M. / 1720 A.D." => [1720, 1720], "1814" => [1814, 1814], "Around 1362" => [1362, 1362, true],
        "After 1648, before 1687" => [1648, 1687], "18th century" => [1701, 1800],
        "mid-19th century" => [1826, 1875, true], "Second half of the 19th century" => [1851, 1900],
        "19th/20th century" => [1801, 2000], "19th century" => [1801, 1900]
      }.each do |raw, (from, to, circa)|
        expected = { "not_before" => from, "not_after" => to, "raw" => raw }
        expected["circa"] = true if circa
        assert_equal(expected, ADAPTER.date_of(raw), raw)
      end
      assert_nil ADAPTER.date_of("Unknown")
    end

    def test_the_main_hand_is_the_widest_folio_range_or_the_unqualified_value
      # ADub.III.73's Date of Copying and ADub.III.84's Place of Copying, as rendered.
      assert_equal "5480 A.M. / 1720 A.D.",
                   ADAPTER.main_segment(["mid-19th century, folios 1r–2v", "5480 A.M. / 1720 A.D., folios 3r–387v",
                                         "turn of the 20th century, folio 388r–388v"])
      assert_equal "Halych", ADAPTER.main_segment(["Halych", "Unknown, folio 78v", "Unknown, folio 144r"])
    end

    def test_middle_turkic_registers_the_structured_dating_lane
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("middle-turkic")
    end

    # --- manifest + registry --------------------------------------------------------

    def test_manifest_records_the_licence
      manifest = ADAPTER.manifest
      assert_equal "middle-turkic", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "CC BY 4.0"
      assert_includes manifest.license, "Károly and Michał Németh"
    end

    def test_registry_row_is_wired
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["middle-turkic"]
      refute_nil entry
      assert entry.wired, "wired since its first sync of 2027-01-01"
      assert_equal ADAPTER, entry.adapter_class
    end

    def test_load_twice_is_idempotent
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "middle-turkic", name: "Middle Turkic",
                                          adapter_class: "Nabu::Adapters::MiddleTurkic",
                                          license_class: "attribution")
      first = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 5, first.added
      passages = db[:passages].count
      assert_equal 26, passages
      second = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 5, second.skipped
      assert_equal passages, db[:passages].count
      assert_equal [1], db[:passages].distinct.select_map(:revision)
    ensure
      db&.disconnect
    end

    # --- fetch (WebMock only) -------------------------------------------------------

    def fixture(path) = File.read(File.join(FIXTURES, path))

    HELD = {
      %w[K1057 1 0] => "transcripts/khwarezmian-turkic/K1057/001.000.html",
      %w[JSul.III.65 17 1] => "transcripts/middle-karaim/JSul.III.65/017.001.html",
      %w[JSul.III.65 17 2] => "transcripts/middle-karaim/JSul.III.65/017.002.html",
      %w[JSul.III.02 8 1] => "transcripts/middle-karaim/JSul.III.02/008.001.html"
    }.freeze

    def stub_site
      FETCH::SETS.each do |set|
        stub_request(:get, FETCH.list_url(set)).to_return(status: 200, body: fixture("lists/#{set}.html"))
      end
      stub_request(:get, %r{/manuscripts/[\w-]+/[^/]+\z}).to_return(status: 404)
      { "khwarezmian-turkic" => %w[K1057], "middle-karaim" => %w[JSul.III.02 JSul.III.65] }.each do |set, marks|
        marks.each do |mark|
          stub_request(:get, FETCH.page_url(set, mark)).to_return(status: 200,
                                                                  body: fixture("pages/#{set}/#{mark}.html"))
        end
      end
      unavailable = fixture("transcripts/middle-karaim/JSul.III.65/017.000.html")
      stub_request(:get, /mstranscript/).to_return do |request|
        query = URI.decode_www_form(request.uri.query).to_h
        key = [query["msName"], query["msBook"], query.fetch("msChapter", "0")]
        { status: 200, body: HELD[key] ? fixture(HELD[key]) : unavailable }
      end
    end

    def test_fetch_crawls_lists_pages_and_fragments_into_the_tree
      stub_site
      Dir.mktmpdir do |dir|
        result = FETCH.sync!(dir: dir, delay: 0, now: Time.utc(2027, 1, 1))
        assert_equal 14, result.manuscripts
        assert_equal 11, result.failed.size, "ONUk and ten Karaim pages answer 404 in this stub"
        # K1057: 1 book; JSul.III.02: 161 chapters; JSul.III.65: 10 chapters.
        assert_equal 1 + 161 + 10, result.fragments
        assert_equal result.fragments - 4, result.unavailable
        assert File.file?(File.join(dir, "pages/middle-karaim/JSul.III.65.html"))
        assert_equal fixture(HELD[%w[JSul.III.02 8 1]]),
                     File.read(File.join(dir, "transcripts/middle-karaim/JSul.III.02/008.001.html"))
        assert File.file?(File.join(dir, "transcripts/khwarezmian-turkic/K1057/001.000.html"))
        assert_equal 3, ADAPTER.new.discover(dir).count
        assert_requested :get, FETCH.fragment_url("middle karaim", "JSul.III.65", "17", 2)
      end
    end

    def test_a_held_fragment_is_not_asked_again_within_the_refresh_window
      stub_site
      Dir.mktmpdir do |dir|
        FETCH.sync!(dir: dir, delay: 0, now: Time.utc(2027, 1, 1))
        WebMock.reset_executed_requests!
        again = FETCH.sync!(dir: dir, delay: 0, now: Time.utc(2027, 1, 2))
        assert_equal 0, again.fragments
        assert_not_requested :get, /mstranscript/
      end
    end

    def test_the_fragment_url_is_the_one_the_site_builds
      assert_equal "https://middleturkic.lingfil.uu.se/mstranscript?msNav=middle%20karaim&msName=JSul.III.65" \
                   "&msBook=17&msChapter=1", FETCH.fragment_url("middle karaim", "JSul.III.65", "17", 1)
      assert_equal "https://middleturkic.lingfil.uu.se/mstranscript?msNav=khwarezmian%20turkic&msName=K1057&msBook=1",
                   FETCH.fragment_url("khwarezmian turkic", "K1057", "1", 0)
    end

    def test_a_crawl_whose_lists_name_nothing_aborts
      FETCH::SETS.each { |set| stub_request(:get, FETCH.list_url(set)).to_return(status: 200, body: "<html></html>") }
      Dir.mktmpdir do |dir|
        error = assert_raises(Nabu::FetchError) { ADAPTER.new(delay: 0).fetch(dir) }
        assert_match(/name no manuscript/, error.message)
      end
    end
  end
end
