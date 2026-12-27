# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # newar-wikisource — the Newar manuscripts transcribed on Multilingual
  # Wikisource (Wikisource Loves Manuscript in Nepal). Fixture: the
  # adapter's own fetch over a narrowed cone (README): the Svasthānī (pages
  # 1, 65, 100 — levels 3, 1, 2), the Aṣṭamīvrata story (pages 1 and 171,
  # the NS 940 colophon, both with a Nepali translation below), the
  # Pañcarakṣā (page 3, Sanskrit), Vṛddhilakṣmī's poem Ka Kha Yā Mye, and
  # the rejected grains: an Index with no pages, the mis-titled duplicate
  # Index, a Page: filed in the category, the portal page.
  class NewarWikisourceTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("newar-wikisource")
    URN = "urn:nabu:newar-wikisource"
    ADAPTER = Nabu::Adapters::NewarWikisource

    def conformance_adapter = ADAPTER.new(delay: 0)
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "newar-wikisource"
    def conformance_search_source(passage) = ADAPTER.search_source(passage.text)

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).to_h do |ref|
        [ref.id.delete_prefix("#{URN}:"), conformance_adapter.parse(ref)]
      end
    end

    def passage(key, citation)
      documents.fetch(key).find { |p| p.urn == "#{URN}:#{key}:#{citation}" } || flunk("#{key}:#{citation} missing")
    end

    # --- discovery: the grains ------------------------------------------------

    def test_discovers_the_proofread_indexes_and_the_poem_page
      assert_equal %w[384550 441790 442300 442302], documents.keys.sort
    end

    def test_rejected_grains_are_skipped_by_rule_with_their_notes
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 4, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
      ["mis-titled", "no Page:", "filed in the category", "portal"].each do |phrase|
        assert(skips.notes.any? { |note| note.include?(phrase) }, "a note names #{phrase}")
      end
    end

    def test_a_listed_member_without_its_envelope_stops_discovery
      Dir.mktmpdir do |dir|
        FileUtils.cp_r("#{FIXTURES}/.", dir)
        FileUtils.rm(File.join(dir, "indexes", "442302.json"))
        assert_raises(Nabu::FetchError) { ADAPTER.new.discover(dir).to_a }
      end
    end

    def test_an_envelope_the_listing_no_longer_names_is_outside_the_cone
      Dir.mktmpdir do |dir|
        FileUtils.cp_r("#{FIXTURES}/.", dir)
        listing = JSON.parse(File.read(File.join(dir, "members.json")))
        listing["members"].reject! { |member| member["pageid"] == 442_300 }
        File.write(File.join(dir, "members.json"), JSON.generate(listing))
        adapter = ADAPTER.new
        refute_includes adapter.discover(dir).map(&:id), "#{URN}:442300"
        assert(adapter.discovery_skips(dir).notes.any? { |note| note.start_with?("1 envelope(s)") })
      end
    end

    def test_a_workdir_without_the_listing_discovers_nothing
      Dir.mktmpdir { |dir| assert_empty ADAPTER.new.discover(dir).to_a }
    end

    # --- passages: the proofread gate and the translation cut -----------------

    def test_only_proofread_pages_mint_passages
      svasthani = documents.fetch("384550")
      assert_equal ["#{URN}:384550:p1"], svasthani.map(&:urn), "page 65 is level 1, page 100 level 2"
      assert_equal({ "1" => 1, "2" => 1, "3" => 1 }, svasthani.metadata["proofread"])
    end

    def test_the_translation_after_an_anuvad_heading_is_dropped
      text = passage("384550", "p1").text
      assert text.start_with?("ॐ नम गनसाय नम ॥ श्री ३ गुरुवेस्यति माहा मंजस्वलि नमः")
      assert text.end_with?("स्वलयाके मनतया ओ भभ्ति सर्धानस जुभ्त जुयाओ दको इन्दि चिनाओ एक")
      refute_includes text, "अनुवाद"
      assert_equal 8, text.lines.size, "the manuscript's eight lines, as typed"
    end

    def test_a_nepali_translation_after_a_blank_line_is_dropped
      text = passage("442302", "p1").text
      assert_includes text, "अष्टमी व्रतया माहात्म्य कथाजेन नेपालभाषान ल्हाय"
      refute_includes text, "नमस्कार", "the Nepali rendering below the transcription"
      assert_equal 2, documents.fetch("442302").metadata["translation_cut_pages"]
    end

    def test_the_cut_rule_keeps_a_newar_continuation_block
      wikitext = "<noinclude>x</noinclude>थ्व व्रत राजया प्रभावन\n\nथ्व नगरया जुल याना धाल\n\n" \
                 "यसपछि उनको मलाई भयो र थियो"
      text, cut = ADAPTER.transcription(wikitext)
      assert_equal "थ्व व्रत राजया प्रभावन\nथ्व नगरया जुल याना धाल", text
      assert_equal :translation, cut
    end

    def test_search_form_reads_line_breaks_as_spaces
      assert_equal "a b", ADAPTER.search_source("a\nb")
    end

    # --- dates and the ladder -------------------------------------------------

    def test_a_nepal_samvat_colophon_dates_the_manuscript_and_places_it_on_new
      ashtami = documents.fetch("442302")
      assert_equal "new", ashtami.language, "NS 940 = 1819/20, after the 1769 seam"
      date = ashtami.metadata["date"]
      assert_equal [1819, 1820], [date["not_before"], date["not_after"]]
      assert_includes date["raw"], "NS 940 (संवत् ९४०)"
      assert_equal "17th century", ashtami.metadata["catalogue_date"], "Commons' dating rides beside it"
      assert(ashtami.all? { |p| p.language == "new" })
    end

    def test_a_commons_century_places_the_svasthani_on_middle_newar
      svasthani = documents.fetch("384550")
      assert_equal "nwx", svasthani.language
      assert_equal({ "not_before" => 1601, "not_after" => 1700, "raw" => "17th century (the Commons file page)" },
                   svasthani.metadata["date"])
      assert_includes svasthani.metadata["lect_rule"], "midpoint 1650.5"
    end

    def test_the_ladder_rule_at_its_seams
      assert_equal "nwc", ADAPTER.ladder_stage(1401, 1500)
      assert_equal "nwx", ADAPTER.ladder_stage(1701, 1800), "18th century: midpoint 1750.5"
      assert_equal "nwx", ADAPTER.ladder_stage(1769, 1769)
      assert_equal "new", ADAPTER.ladder_stage(1773, 1846)
      assert_equal "new", ADAPTER.ladder_stage(nil, nil), "undated: the Index's own code"
    end

    def test_colophon_years_read_three_digits_as_nepal_samvat_only
      years = ADAPTER.colophon_years("शुभ सम्वत ९६६ मिति · संवत् १९५५ साल · नेपालि सम्वत् १०३५ मिति")
      assert_equal([966, 1955, 1035], years.map { |entry| entry["year"] })
      assert_equal([true, false, true], years.map { |entry| ADAPTER.nepal_samvat?(entry) })
    end

    def test_commons_dates_parse
      assert_equal [1601, 1700], ADAPTER.commons_bounds("{{other date|century|17}}")
      assert_equal [1701, 1800], ADAPTER.commons_bounds("18th Century")
      assert_equal [1700, 1700], ADAPTER.commons_bounds("1700")
      assert_nil ADAPTER.commons_bounds("unknown")
    end

    # --- language census, poem, metadata --------------------------------------

    def test_a_censused_sanskrit_index_claims_san
      panca = documents.fetch("442300")
      assert_equal "san", panca.language
      assert_includes panca.metadata["lect_rule"], "Pañcarakṣā"
      assert_includes passage("442300", "p3").text, "स्वाहा"
    end

    def test_the_poem_page_mints_one_passage_per_verse_line
      poem = documents.fetch("441790")
      assert_equal "nwx", poem.language, "header year 1740"
      assert_equal "kalisa janama dayivana bila chāya", passage("441790", "1").text
      assert_equal "Briddhi Lakshmi", poem.metadata["author"]
      assert_equal "composition", poem.metadata.dig("date", "class")
    end

    def test_index_metadata_carries_the_axes
      meta = documents.fetch("442302").metadata
      assert_equal "Nepal", meta["orig_place"]
      assert_equal "vrata narrative", meta["genre"]
      assert_equal "Deva", meta["script"]
      assert_equal "File:AN 90 Ashtami Bartha Katha.pdf", meta["commons_file"]
      assert_equal "pd-old", meta["scan_license"]
    end

    def test_the_catalogue_town_is_the_origin_when_a_description_names_one
      envelope = { "title" => "Index:X.pdf", "pageid" => 1, "wikitext" => "|Title=X", "pages" => [],
                   "commons" => { "wikitext" => "|description={{en|1=It was copied in Nepal Samvat 1063 in " \
                                                "Lalitpur. It is fine.}}\n|date=20th century" } }
      assert_equal "Lalitpur", ADAPTER.new.send(:orig_place, ADAPTER.new.send(:commons_fields, envelope))
    end

    def test_genre_rules
      assert_equal "vrata narrative", ADAPTER.genre("Ashtami Bartha Katha")
      assert_equal "devotional songs", ADAPTER.genre("Bhajan-52")
      assert_equal "avadāna", ADAPTER.genre("Kapisa Awadan")
      assert_equal "story", ADAPTER.genre("Vetala ya Bakham")
    end
  end
end
