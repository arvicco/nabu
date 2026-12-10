# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "tmpdir"
require "fileutils"

module Adapters
  # Henrik Ibsens skrifter (Centre for Ibsen Studies, University of Oslo;
  # CC BY-NC 4.0 → nc) over the edition's main-text archive Corpus.zip.
  # Fixture: a trimmed re-pack (test/fixtures/ibsen-skrifter/README.md —
  # grains, trimming recipe, licence).
  class IbsenSkrifterTest < Minitest::Test
    include AdapterConformance

    SLUG = "ibsen-skrifter"
    FIXTURES = File.expand_path("../fixtures/ibsen-skrifter", __dir__)

    def conformance_adapter = Nabu::Adapters::IbsenSkrifter.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = SLUG

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(id) = documents.find { |d| d.urn == "urn:nabu:#{SLUG}:#{id}" } || flunk("#{id} missing")

    def test_manifest_is_nc_with_the_editions_statement
      manifest = Nabu::Adapters::IbsenSkrifter.manifest
      assert_equal "nc", manifest.license_class
      assert_match(/Ibsens tekster: CC BY-NC 4\.0/, manifest.license)
      assert_match(%r{https://www\.ibsen\.uio\.no/}, manifest.license)
      assert_match(/Henrik Ibsens skrifter/, manifest.credit)
    end

    def test_one_document_per_play_letter_and_poem
      ids = conformance_adapter.discover(FIXTURES).map(&:id).map { |urn| urn.delete_prefix("urn:nabu:#{SLUG}:") }
      assert_equal %w[Noht
                      B18440520PL B18441006HSte B18450801AWE B184508JSte Budat1850-51CE
                      BlaDigt8191Resignation BlaDigtftResignation DSvanen DEnLoeverdagsafHardanger
                      DiSpillemaend], ids
    end

    def test_macos_archive_junk_is_skipped_by_rule_and_counted
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 1, skips.skipped_by_rule, "__MACOSX/Corpus/Drama/._KKht.xml"
      assert_equal 0, skips.unrecognized
      assert(skips.notes.any? { |note| note.include?("__MACOSX/Corpus/Drama/._KKht.xml") })
    end

    def test_junk_and_content_members_classify_by_name
      klass = Nabu::Adapters::IbsenSkrifter
      assert_equal :content, klass.member_class("Corpus/Drama/PGht.xml")
      assert_equal :content, klass.member_class("Corpus/Letters/B1890-1905ht.xml")
      assert_equal :junk, klass.member_class("Corpus/.DS_Store")
      assert_equal :junk, klass.member_class("__MACOSX/Corpus/._.DS_Store")
      assert_equal :directory, klass.member_class("Corpus/Poems/")
      assert_equal :unrecognized, klass.member_class("Corpus/Drama/PGht_noter.xml.bak")
    end

    def test_play_document_shape_and_dating
      d = doc("Noht")
      assert_equal "da-no", d.language
      assert_equal "Henrik Ibsen, Norma", d.title
      m = d.metadata
      assert_equal "drama", m["ibsen_kind"]
      assert_equal "Henrik Ibsens skrifter 2005, bind 1", m["edition_volume"]
      assert_equal "Hovedtekst, tekstgrunnlag: 1. utg. 1851", m["base_text"]
      assert_equal "Førsteutgave", m["witness_edition"]
      assert_equal "Kristiania", m["imprint_place"]
      assert_nil m["place"], "a publication place is an imprint, never a place claim"
      assert_equal({ "not_before" => 1851, "not_after" => 1851, "raw" => "base text 1851-06-01, 1851-06-08" },
                   m["date"])
    end

    def test_play_passages_carry_act_scene_and_speaker
      passages = doc("Noht").passages
      assert_equal 125, passages.size
      first = passages.first
      assert_equal "urn:nabu:#{SLUG}:Noht:1", first.urn
      assert_equal "NORMA", first.text
      assert_equal "titlePart", first.annotations["type"]
      line = passages.find { |p| p.text == "Her staae vi paa Frihedens frieste Jord," } || flunk("line missing")
      assert_equal({ "act" => "1", "scene" => "1", "speaker" => "ARIOVIST", "who" => "ARIOVIST" }, line.annotations)
      stage = passages.find { |p| p.text == "(afsides)" }
      assert_equal "stage", stage.annotations["type"]
    end

    def test_editorial_metrical_notes_drop_and_ibsens_footnote_follows
      texts = doc("Noht").passages.map(&:text)
      assert_includes texts, "Ja, ja, ja, ja!"
      refute(texts.any? { |t| t.include?("Identisk rim") }, "the editors' metrical notes are apparatus")
      note = doc("Noht").passages.find { |p| p.annotations["type"] == "note" }
      assert note.text.start_with?("*)(NB. Druiderne vare hedenske Hunde"), note.text[0, 40]
      assert_equal "bottom", note.annotations["place"]
    end

    def test_letter_metadata_mines_recipient_place_and_date
      d = doc("B18440520PL")
      assert_equal "da-no", d.language
      assert_equal "Henrik Ibsen to Poul Lieungh, 20. mai 1844", d.title
      m = d.metadata
      assert_equal "letter", m["ibsen_kind"]
      assert_equal ["POUL LIEUNGH"], m["recipient"]
      assert_equal ["pePL"], m["recipient_ref"]
      assert_equal ["HENRIK IBSEN"], m["sender"]
      assert_equal "Grimstad", m["place"]
      assert_equal "GRIMSTAD", m["place_raw"]
      assert_equal "plGri", m["place_register_id"]
      assert_equal "1844-05-20", m["date_when"]
      assert_equal({ "not_before" => 1844, "not_after" => 1844, "raw" => "20. mai 1844 (1844-05-20)" }, m["date"])
      assert_equal "NBO", m["repository"]
      assert_equal "Ms.fol. 3223", m["shelfmark"]
    end

    def test_letter_window_dates_band_both_years
      m = doc("Budat1850-51CE").metadata
      assert_equal({ "not_before" => 1850, "not_after" => 1851,
                     "raw" => "[Nyttår 1850/51] (1850-12-25 – 1851-01-31)" }, m["date"])
    end

    # The header values of the full archive's B18910226PeHa (1890–1905
    # file): a typed year outside Ibsen's life is rejected, the written one
    # answers.
    def test_a_typed_year_outside_the_life_is_an_upstream_slip
      data = { "date_when" => "1991-02-26", "date_text" => "26. februar 1891" }
      adapter = conformance_adapter
      assert_equal({ "not_before" => 1891, "not_after" => 1891,
                     "raw" => "26. februar 1891 (typed 1991-02-26 rejected)" }, adapter.send(:letter_date, data))
      assert_equal "1991-02-26", adapter.send(:rejected_letter_date, data)
      assert_nil adapter.send(:rejected_letter_date, { "date_when" => "1844-05-20" })
    end

    def test_letter_passages_are_its_blocks_in_order
      passages = doc("B18440520PL").passages
      assert_equal ["Herr Handelsbetjent P Lieungh", "Skien", "Grimstad den 20 Mai 1844.", "Kjære Poul"],
                   passages.first(4).map(&:text)
      assert_equal({ "type" => "addrLine", "section" => "envelope" }, passages.first.annotations)
      assert_equal "Henrik J. Ibsen", passages[5].text
      assert_equal({ "section" => "postscript" }, passages.last.annotations)
      assert_equal(%w[1 2 3 4 5 6 7], passages.map { |p| p.urn.split(":").last })
    end

    def test_poem_dates_follow_the_precedence
      assert_equal({ "not_before" => 1851, "not_after" => 1851, "raw" => "contents table Svanen [1851]" },
                   doc("DSvanen").metadata["date"])
      assert_equal({ "not_before" => 1850, "not_after" => 1850, "raw" => "earliest dated witness 1850" },
                   doc("BlaDigt8191Resignation").metadata["date"])
      assert_equal({ "not_before" => 1892, "not_after" => 1892, "raw" => "contents table Resignation [1892]" },
                   doc("BlaDigtftResignation").metadata["date"])
      assert_equal({ "not_before" => 1871, "not_after" => 1871, "raw" => "collection imprint 1871" },
                   doc("DiSpillemaend").metadata["date"])
    end

    def test_poem_document_shape
      d = doc("DSvanen")
      assert_equal "Henrik Ibsen, Svanen", d.title
      m = d.metadata
      assert_equal "poem", m["ibsen_kind"]
      assert_equal "D1850-71ht", m["collection"]
      assert_equal "Svanen [1851]", m["contents_label"]
      assert_equal ["DSvanen_Andhr"], m["witnesses"]
      assert_equal "Naar den taagede Høst,", d.passages[1].text
    end

    def test_a_serial_poem_reads_both_instalments
      d = doc("DEnLoeverdagsafHardanger")
      assert_equal 2, d.metadata["instalments"]
      assert_equal 168, d.passages.size
      assert_equal "(Slutning)", d.passages.find { |p| p.text == "(Slutning)" }&.text
    end

    def test_the_1871_collection_keeps_its_reformed_orthography
      assert_equal "Til hende stod mine tanker", doc("DiSpillemaend").passages[1].text
    end

    def test_language_codes_map_the_editions_tags
      map = Nabu::Adapters::IbsenSkrifter::LANGUAGES
      assert_equal "da-no", map.fetch("da-no")
      assert_equal "de", map.fetch("ger")
      assert_equal "fr", map.fetch("fre")
      assert_equal "da", map.fetch("dan")
    end

    def test_idempotent_double_parse
      second = conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
      assert_equal(documents.map { |d| [d.urn, d.passages.map(&:urn), d.metadata] },
                   second.map { |d| [d.urn, d.passages.map(&:urn), d.metadata] })
    end

    def test_fetch_is_a_manual_drop_of_the_archive
      Dir.mktmpdir do |root|
        workdir = File.join(root, "canonical", SLUG)
        FileUtils.mkdir_p(workdir)
        drop = Nabu::Adapters::IbsenSkrifter.drop_dir(workdir)
        assert_equal File.join(root, "incoming", SLUG), drop
        error = assert_raises(Nabu::ManualDrop::AwaitingAcquisition) { conformance_adapter.fetch(workdir) }
        assert_includes error.message, "Corpus.zip"
        assert_includes error.message, "10.18710/475UNT"

        FileUtils.mkdir_p(drop)
        FileUtils.cp(File.join(FIXTURES, "Corpus.zip"), drop)
        report = conformance_adapter.fetch(workdir)
        assert File.file?(File.join(workdir, "Corpus.zip"))
        assert_equal Nabu::ManualDrop.pin(workdir), report.sha
        assert_equal 11, conformance_adapter.discover(workdir).count
      end
    end

    def test_a_drop_without_the_corpus_tree_is_refused
      Dir.mktmpdir do |root|
        workdir = File.join(root, "canonical", SLUG)
        drop = Nabu::Adapters::IbsenSkrifter.drop_dir(workdir)
        FileUtils.mkdir_p(drop)
        File.write(File.join(drop, "Corpus.zip"), "<html>not a zip</html>")
        error = assert_raises(Nabu::FetchError) { conformance_adapter.fetch(workdir) }
        assert_match(/refused/, error.message)
      end
    end
  end
end
