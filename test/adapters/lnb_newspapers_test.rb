# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "tmpdir"
require "fileutils"

module Adapters
  # Five Baltic German newspapers of Riga and Libau from the National
  # Library of Latvia (public-domain texts, the library's attribution
  # terms → attribution), read in place from the per-title plain-text
  # zips. Fixture: five trimmed re-packs of real members
  # (test/fixtures/lnb-newspapers/README.md — grains, recipe).
  class LnbNewspapersTest < Minitest::Test
    include AdapterConformance

    SLUG = "lnb-newspapers"
    FIXTURES = File.expand_path("../fixtures/lnb-newspapers", __dir__)
    A = Nabu::Adapters::LnbNewspapers

    def conformance_adapter = A.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = SLUG

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(stem) = documents.find { |d| d.urn == "urn:nabu:#{SLUG}:#{stem}" } || flunk("#{stem} missing")

    def test_manifest_is_attribution_with_the_librarys_terms_and_the_five_records
      manifest = A.manifest
      assert_equal "attribution", manifest.license_class
      assert_match(/Public-domain newspapers/, manifest.license)
      assert_match(/acknowledge the National Library of Latvia, cite the dataset records/, manifest.license)
      %w[1062448 1722906 1722933 1723129.html 1723137].each do |record|
        assert_includes manifest.credit, "https://dom.lndb.lv/data/obj/#{record}"
      end
      assert_match(/National Library of Latvia/, manifest.credit)
    end

    def test_one_document_per_issue_titles_in_order
      stems = conformance_adapter.discover(FIXTURES).map { |ref| ref.id.delete_prefix("urn:nabu:#{SLUG}:") }
      assert_equal %w[rzei1802s01n001 rzei1826s01n066 duze1887s01n000 duze1901s01n145 lzpo1858s01n005
                      lzpo1915s01n001 riru1906n18 riru1935s01n001 rirt1906n007-008], stems
    end

    def test_the_member_grammar_takes_every_upstream_spelling
      {
        "1802/rzei1802s01n001_001_plaintext_s01.txt" => %w[rzei1802s01n001 001 01],
        "1906/riru1906n18_001_plaintext_s01.txt" => %w[riru1906n18 001 01],
        "1906/riru1906n187_006_plaintext_s100.txt" => %w[riru1906n187 006 100],
        "1902/duze1902s01n291a_005_plaintext_s07.txt" => %w[duze1902s01n291a 005 07],
        "1906/rirt1906n007-008_003_plaintext_s02.txt" => %w[rirt1906n007-008 003 02],
        "1918/lzpo1918s01n01_001_plaintext_s01.txt" => %w[lzpo1918s01n01 001 01]
      }.each do |name, (stem, page, segment)|
        match = A::MEMBER.match(name) or flunk("#{name} not taken")
        assert_equal [stem, page, segment], [match[:stem], match[:page], match[:segment]], name
      end
      refute_match A::MEMBER, "1903/rzei1802s01n001_001_plaintext_s01.txt", "folder and name years must agree"
      refute_match A::MEMBER, "1802/rzei1802s01n001_001_metadata.xml"
    end

    def test_issue_metadata_mines_year_place_paper_and_the_dataset_record
      d = doc("rzei1802s01n001")
      assert_equal "de", d.language
      assert_equal "Rigasche Zeitung, 1802, Nr. 1", d.title
      m = d.metadata
      assert_equal({ "not_before" => 1802, "not_after" => 1802,
                     "raw" => "1802, Nr. 1 (the archive names the year, never the day)" }, m["date"])
      assert_equal "Riga", m["place"]
      assert_equal "Rigasche Zeitung", m["paper"]
      assert_equal "https://dom.lndb.lv/data/obj/1062448", m["dataset"]
      assert_equal "http://dom.lndb.lv/data/obj/155270", m["dom_uri"]
      assert_equal "s01", m["series"]
      assert_equal "001", m["issue_number"]
      assert_equal 4, m["page_count"]
      assert_equal 11, m["segment_count"]
      assert_equal "machine-ocr", m["text_nature"]
      assert_match(/uncorrected machine reading/, m["ocr_note"])
      assert_equal "Libau", doc("lzpo1858s01n005").metadata["place"]
    end

    def test_passages_are_segments_with_their_header_fields
      passages = doc("rzei1802s01n001").passages
      assert_equal 11, passages.size
      first = passages.first
      assert_equal "urn:nabu:#{SLUG}:rzei1802s01n001:s01", first.urn
      assert first.text.start_with?("St. Petersburg, den 20. Decemb.\n\nAuf Allerhöchsten Befehl"), first.text[0, 60]
      assert_equal({ "title" => "St. Petersburg, den 20. Decemb.", "articlePage" => "1" }, first.annotations)
      poem = doc("rirt1906n007-008").passages.last
      assert_equal "urn:nabu:#{SLUG}:rirt1906n007-008:s03", poem.urn
      assert_equal({ "title" => "Die frommen Ritter.", "subTitle" => "Eine Ballade·",
                     "creator" => "Siegfried von Vegesack.", "articlePage" => "3" }, poem.annotations)
    end

    def test_header_only_segments_mint_no_passage_and_are_listed
      d = doc("duze1901s01n145")
      assert_equal(%w[s02 s12], d.passages.map { |p| p.urn.split(":").last })
      assert_equal %w[s16 s17], d.metadata["empty_segments"]
      assert_equal 4, d.metadata["segment_count"]
    end

    def test_an_issue_with_no_text_is_skipped
      segments = Nabu::Adapters::SeekableZip.open(File.join(FIXTURES, "duze_1887_1909.zip")) do |zip|
        zip.each_entry.select { |e| e.name.include?("n145_005") }.map do |e|
          [e.name[/s\d+(?=\.txt)/], 5, zip.read(e).force_encoding("UTF-8")]
        end
      end
      ref = conformance_adapter.discover(FIXTURES).find { |r| r.id.end_with?(":duze1901s01n145") }
      error = assert_raises(Nabu::DocumentSkipped) do
        A::IssueBuilder.new(ref: ref, title: A.title("duze"), segments: segments).call
      end
      assert_match(/no segment carries text \(2 header-only\)/, error.message)
    end

    def test_unnumbered_issue_keeps_its_header_number
      d = doc("duze1887s01n000")
      assert_equal "Düna Zeitung, 1887, unnumbered issue", d.title
      assert_equal "000", d.metadata["issue_number"]
      assert_equal "416", d.metadata["issue_header"]
    end

    def test_issue_spellings_without_series_and_with_ranges
      riru = doc("riru1906n18")
      assert_equal "Rigasche Rundschau, 1906, Nr. 18", riru.title
      assert_nil riru.metadata["series"]
      rirt = doc("rirt1906n007-008")
      assert_equal "Rigasche Rundschau: Illustrierte Beilage der Rigaschen Rundschau., 1906, Nr. 7-8", rirt.title
      assert_equal "0", rirt.metadata["issue_header"]
      assert_nil rirt.metadata["publication_link"], "the supplement's headers carry no publicationLink"
    end

    def test_russian_and_latvian_segments_stay_in_their_german_issue
      notice = doc("rzei1826s01n066").passages.last
      assert notice.text.start_with?("Публикацiя"), notice.text[0, 20]
      assert_equal "de", notice.language
      latvian = doc("lzpo1915s01n001").passages.last
      assert_includes latvian.text, "Oficialais wahzu ziņojums."
      assert_equal "de", latvian.language
    end

    def test_discovery_census_is_clean_and_counts_a_foreign_member
      assert_equal 0, conformance_adapter.discovery_skips(FIXTURES).unrecognized
      Dir.mktmpdir do |dir|
        FileUtils.cp(File.join(FIXTURES, "riru_1895_1939.zip"), File.join(dir, "rzei_1802_1919.zip"))
        skips = conformance_adapter.discovery_skips(dir)
        assert_equal 5, skips.unrecognized
        assert(skips.notes.first.start_with?("rzei_1802_1919.zip: unrecognized member 1906/riru1906n18_"))
        assert_empty conformance_adapter.discover(dir).to_a, "a member of another title is never a document"
      end
    end

    def test_refs_carry_json_member_facts_only
      ref = conformance_adapter.discover(FIXTURES).first
      members = ref.metadata["members"]
      assert_equal 11 * A::MEMBER_FIELDS, members.size
      assert(members.all?(Integer))
    end

    # -- the manual drop ------------------------------------------------------

    def with_drop
      Dir.mktmpdir do |root|
        workdir = File.join(root, "canonical", SLUG)
        drop = File.join(root, "incoming", SLUG)
        FileUtils.mkdir_p([workdir, drop])
        yield workdir, drop
      end
    end

    def test_empty_drop_awaits_with_the_instruction_card
      with_drop do |workdir, _drop|
        error = assert_raises(Nabu::ManualDrop::AwaitingAcquisition) { A.new.fetch(workdir) }
        assert_includes error.message, "dh@lnb.lv"
        A::TITLES.each { |title| assert_includes error.message, title.archive }
      end
    end

    def test_the_five_archives_ingest_and_parse_in_place
      with_drop do |workdir, drop|
        A::TITLES.each { |t| FileUtils.cp(File.join(FIXTURES, t.archive), File.join(drop, t.archive)) }
        report = A.new.fetch(workdir)
        refute_nil report.sha
        A::TITLES.each { |t| assert File.file?(File.join(workdir, t.archive)), t.archive }
        assert_equal 9, A.new.discover(workdir).count
      end
    end

    def test_an_archive_of_the_wrong_title_is_refused
      with_drop do |workdir, drop|
        A::TITLES.each { |t| FileUtils.cp(File.join(FIXTURES, t.archive), File.join(drop, t.archive)) }
        FileUtils.cp(File.join(FIXTURES, "riru_1895_1939.zip"), File.join(drop, "rzei_1802_1919.zip"))
        error = assert_raises(Nabu::FetchError) { A.new.fetch(workdir) }
        assert_match(/rzei_1802_1919\.zip refused — its first member .* is not a rzei segment file/, error.message)
        refute File.exist?(File.join(workdir, "rzei_1802_1919.zip")), "a refused drop is never consumed"
      end
    end

    def test_a_non_zip_drop_is_refused
      with_drop do |workdir, drop|
        A::TITLES.each { |t| FileUtils.cp(File.join(FIXTURES, t.archive), File.join(drop, t.archive)) }
        FileUtils.cp(File.join(FIXTURES, "README.md"), File.join(drop, "rirt_1901_1914.zip"))
        error = assert_raises(Nabu::FetchError) { A.new.fetch(workdir) }
        assert_match(/rirt_1901_1914\.zip refused — not a readable zip/, error.message)
      end
    end
  end
end
