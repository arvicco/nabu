# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::TartuLivonian — the University of Tartu Livonian corpus
  # (DataDOI doi:10.23673/RE-473, CC BY 4.0). The fixtures are six members
  # of the real morf_liv_korpus.zip cut at sentence boundaries
  # (test/fixtures/tartu-livonian/README.md).
  class TartuLivonianTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("tartu-livonian")
    PREFIX = "urn:nabu:tartu-livonian:"

    def conformance_adapter
      Nabu::Adapters::TartuLivonian.new
    end

    def conformance_workdir
      FIXTURES
    end

    def conformance_expected_source_id
      "tartu-livonian"
    end

    # -- registry ---------------------------------------------------------------

    def test_registry_row_is_the_unwired_frozen_attribution_source
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["tartu-livonian"]
      refute_nil entry, "tartu-livonian must be registered in config/sources/"
      refute entry.wired, "unwired until the first real sync is verified"
      assert_equal "frozen", entry.sync_policy
      assert_includes entry.axes, "uralic"
      manifest = entry.adapter_class.manifest
      assert_equal "attribution", manifest.license_class, "CC BY 4.0 → attribution"
      assert_includes manifest.license, "10.23673/RE-473"
    end

    # -- discover ---------------------------------------------------------------

    def test_discover_yields_the_written_texts_then_the_recordings
      ids = conformance_adapter.discover(FIXTURES).map(&:id)
      assert_equal %w[Kettunen_01 Kettunen_45 Magiste_01 Tarinoita_02 Tarinoita_19
                      SU0271-07_LIIVI_Grizelda_Kristin].map { |stem| "#{PREFIX}#{stem}" }, ids
    end

    def test_discover_yields_nothing_in_an_empty_workdir
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    def test_nothing_is_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [0, 0], [skips.skipped_by_rule, skips.unrecognized]
    end

    # -- a written text -----------------------------------------------------------

    def test_a_kettunen_text_carries_its_speaker_village_year_and_collection
      document = parse("Kettunen_01")
      assert_equal "liv", document.language
      assert_equal "Lauri Kettunen 1925, Kettunen_01 — Kōrli Stalte (Irē)", document.title
      meta = document.metadata
      assert_equal({ "not_before" => 1925, "not_after" => 1925, "raw" => "1925" }, meta["date"])
      assert_equal({ "ancient" => "Irē", "geo" => "57.682941, 22.31768" }, meta["place"])
      assert_equal({ "editor" => "Lauri Kettunen", "title" => "Untersuchung über die Livische Sprache",
                     "year" => "1925", "place" => "Tartu" }, meta["collection"])
      assert_equal [{ "name" => "Kōrli Stalte", "role" => "speaker", "id" => "KS", "sex" => "M", "age" => "54.0" }],
                   meta["speakers"]
      assert_equal({ "value" => "East Livonian", "raw" => "idaliivi" }, meta.dig("facets", "dialect"))
      assert_equal({ "value" => "written", "raw" => "kirjalik" }, meta.dig("facets", "text_type"))
      assert_equal "foneetiline transkriptsioon", meta["transcription"]
    end

    def test_a_sentence_is_its_words_with_punctuation_closed_up
      passage = parse("Kettunen_01").passages.first
      assert_equal "#{PREFIX}Kettunen_01:l1", passage.urn
      assert_equal Nabu::Normalize.nfc("mad́àn vo͕ʼĺ i̯emà i̯arà kùo̯lə̑n."), passage.text
      assert_equal "KS", passage.annotations["speaker"]
      assert_equal "25", passage.annotations["page"]
      assert_equal 6, passage.annotations["tokens"].size
    end

    def test_a_word_carries_lemma_meanings_part_of_speech_and_form
      token = parse("Kettunen_01").passages.first.annotations["tokens"][2]
      assert_equal({ "form" => Nabu::Normalize.nfc("i̯emà"), "lemma" => "jemā", "gloss" => "ema",
                     "gloss_en" => "mother", "pos" => "S", "morph" => "sg.nom.", "page" => "25" }, token)
    end

    def test_the_salaca_text_keeps_the_doubtful_year_and_its_genre_folder
      document = parse("Tarinoita_02")
      meta = document.metadata
      assert_equal({ "not_before" => 1888, "not_after" => 1888, "raw" => "1888?" }, meta["date"])
      assert_equal({ "value" => "Salaca Livonian", "raw" => "Īra" }, meta.dig("facets", "dialect"))
      assert_equal({ "value" => "Tarinoita", "raw" => "Tarinoita" }, meta.dig("facets", "genre"))
      assert_equal 6, document.size
      assert_equal "pealkiri", document.passages.first.annotations["tokens"].first["style"]
    end

    def test_a_west_livonian_text
      assert_equal "lääneliivi", parse("Tarinoita_19").metadata["dialect"]
    end

    # -- the editors' apparatus and upstream's blank sentences ---------------------

    def test_a_line_without_a_livonian_word_is_apparatus_of_unstated_language
      passages = parse("Magiste_01").passages
      heading = passages.first
      assert_equal "und", heading.language
      assert heading.annotations["apparatus"]
      assert_equal "I. Gotthard Demberg, 63-vuotias, Ire 26. 9. 1943.", heading.text
      assert_equal "und", passages[1].language, "Mägiste's Finnish title (an other-language word)"
      assert_equal "liv", passages[2].language
      refute passages[2].annotations.key?("apparatus")
      assert_includes passages[2].text, "käʼts [sic] vut̆tìst"
    end

    def test_a_blank_upstream_sentence_mints_no_passage_and_is_named
      document = parse("Kettunen_45")
      assert_equal(%w[l1 l2 l3 l5], document.passages.map { |p| p.urn.split(":").last })
      assert_equal ["l4"], document.metadata["blank_sentences"]
      assert_equal "(Phonogr. nr. 2).", document.passages[1].text
      assert_equal "und", document.passages[1].language
    end

    # -- a recording ---------------------------------------------------------------

    def test_a_recording_names_its_speaker_interviewers_and_tape
      document = parse("SU0271-07_LIIVI_Grizelda_Kristin")
      assert_equal "Recording SU0271-07 — Grizelda Kristiņ (Vaid)", document.title
      meta = document.metadata
      assert_equal(%w[interviewer interviewer interviewer speaker], meta["speakers"].map { |s| s["role"] })
      assert_equal({ "name" => "Grizelda Kristiņ", "role" => "speaker", "id" => "GK", "sex" => "N",
                     "age" => "100", "birth_year" => "1910", "birthplace" => "Vaid" }, meta["speakers"].last)
      assert_equal "SU0271-07", meta.dig("recording", "tape")
      assert_equal "Ulla Fraser", meta.dig("recording", "transcribed_by")
      assert_equal({ "value" => "oral", "raw" => "suuline" }, meta.dig("facets", "text_type"))
      assert_equal 2010, meta.dig("date", "not_before")
      interviewer = document.passages[1]
      assert_equal "TV", interviewer.annotations["speaker"]
      assert_equal "liv", interviewer.language
      assert_equal "nu nä nä / ohkab /", interviewer.text
    end

    # -- load: idempotency --------------------------------------------------------

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "tartu-livonian", name: "Tartu Livonian corpus",
                                          adapter_class: "Nabu::Adapters::TartuLivonian",
                                          license_class: "attribution")
      2.times do
        Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                            full: true)
      end
      assert_equal [6, 21], [catalog[:documents].count, catalog[:passages].count]
      assert_equal [1], catalog[:documents].select_map(:revision).uniq
    end

    # -- fetch (WebMock only) -----------------------------------------------------

    def test_fetch_unpacks_the_pinned_zip_into_the_text_tree
      Dir.mktmpdir do |dir|
        zip = zip_of_fixtures(dir)
        body = File.binread(zip)
        stub_request(:get, Nabu::Adapters::TartuLivonian::ZIP_URL).to_return(status: 200, body: body)
        workdir = File.join(dir, "tartu-livonian")
        FileUtils.mkdir_p(workdir)
        adapter = Nabu::Adapters::TartuLivonian.new(pin: Digest::SHA256.hexdigest(body))
        report = adapter.fetch(workdir)
        assert_equal Digest::SHA256.hexdigest(body), report.sha
        assert_equal 6, adapter.discover(workdir).count
      end
    end

    def test_fetch_aborts_on_a_pin_miss_before_touching_the_tree
      Dir.mktmpdir do |dir|
        stub_request(:get, Nabu::Adapters::TartuLivonian::ZIP_URL)
          .to_return(status: 200, body: File.binread(zip_of_fixtures(dir)))
        workdir = File.join(dir, "tartu-livonian")
        FileUtils.mkdir_p(workdir)
        error = assert_raises(Nabu::FetchError) { Nabu::Adapters::TartuLivonian.new.fetch(workdir) }
        assert_match(/misses the release sha256 pin/, error.message)
        assert_empty Dir.children(workdir), "a pin miss touches nothing"
      end
    end

    private

    # The fixture tree re-zipped under upstream's single top directory.
    def zip_of_fixtures(dir)
      staging = File.join(dir, "staging")
      FileUtils.mkdir_p(staging)
      FileUtils.cp_r(FIXTURES, File.join(staging, "liivike"))
      FileUtils.rm_f(%w[README.md manifest.yml].map { |name| File.join(staging, "liivike", name) })
      zip = File.join(dir, "morf_liv_korpus.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, "liivike", chdir: staging)
      zip
    end

    def parse(stem)
      adapter = conformance_adapter
      ref = adapter.discover(FIXTURES).find { |r| r.id == "#{PREFIX}#{stem}" } or flunk "no text #{stem}"
      adapter.parse(ref)
    end
  end
end
