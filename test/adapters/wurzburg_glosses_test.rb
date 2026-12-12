# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::WurzburgGlosses — the Würzburg Old Irish glosses on the
  # Pauline epistles (Würzburg, Universitätsbibliothek, M.p.th.f.12), Adrian
  # Doyle's digital text of Thesaurus Palaeohibernicus I (Zenodo, CC BY
  # 4.0). The fixture is the real JSON trimmed to 17 glosses in eight MS
  # columns, values verbatim (test/fixtures/wurzburg-glosses/README.md).
  class WurzburgGlossesTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("wurzburg-glosses")
    PREFIX = "urn:nabu:wurzburg-glosses:"
    FILE_URL = Nabu::Adapters::WurzburgGlosses::FILE_URL

    def conformance_adapter
      Nabu::Adapters::WurzburgGlosses.new
    end

    def conformance_workdir
      FIXTURES
    end

    def conformance_expected_source_id
      "wurzburg-glosses"
    end

    # -- registry ---------------------------------------------------------------

    def test_registry_resolves_the_source_unwired_on_the_celtic_desk
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["wurzburg-glosses"]
      refute_nil entry, "wurzburg-glosses must be registered in config/sources/"
      refute entry.wired, "wired only after the first real sync is verified"
      assert_equal "manual", entry.sync_policy
      assert_includes entry.axes, "celtic"
      manifest = entry.adapter_class.manifest
      assert_equal "attribution", manifest.license_class, "CC BY 4.0 → attribution"
      assert_includes manifest.license, "Adrian Doyle"
    end

    # -- discover ---------------------------------------------------------------

    def test_discover_yields_one_document_per_manuscript_column_in_manuscript_order
      ids = conformance_adapter.discover(FIXTURES).map(&:id)
      assert_equal %w[1a 1b 2a 2b 4a 7c 8d 33a].map { |col| "#{PREFIX}#{col}" }, ids
    end

    def test_discover_yields_nothing_without_the_json
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    # -- parse: the column document ---------------------------------------------

    def test_a_column_document_carries_the_manuscript_and_its_dating
      document = parse("1a")
      assert_equal "Würzburg glosses, f. 1a", document.title
      assert_equal "sga", document.language
      meta = document.metadata
      assert_equal "f. 1a", meta["folio"]
      assert_equal ["EPISTOLA AD ROMANOS."], meta["epistles"]
      assert_equal "Würzburg, Universitätsbibliothek, M.p.th.f.12", meta["manuscript"]
      assert_equal "Würzburg, Universitätsbibliothek", meta["repository"], "the holding library — never a place claim"
      assert_equal "Ireland (?)", meta["orig_place"]
      assert_equal({ "not_before" => 700, "not_after" => 800 }, meta["date"].slice("not_before", "not_after"))
      assert_includes meta["date"]["raw"], "about the 8th century"
      assert_equal "Latn", meta["script"]
      assert_equal ["499"], meta["thesaurus_pages"]
    end

    def test_a_column_shared_by_two_epistles_names_both
      document = parse("7c")
      assert_equal ["EPISTOLA AD ROMANOS.", "EPISTOLA AD CORINTHIOS I."], document.metadata["epistles"]
      assert_equal %w[7c:11 7c:16 7c:17].map { |id| "#{PREFIX}#{id}" }, document.passages.map(&:urn)
      assert_equal "EPISTOLA AD CORINTHIOS I.", document.passages.last.annotations["epistle"]
    end

    # -- parse: one gloss ---------------------------------------------------------

    def test_a_gloss_is_cited_in_the_conventional_form_with_its_latin_and_translation
      gloss = passage("1a", "1")
      assert_equal "sga", gloss.language
      assert_equal ".i. generaliter airisdia do cách isinchétne tuiste aliter deo meo Specialiter óre " \
                   "donécomnacht spiritum sanctum sibi et gratiam praedicationis", gloss.text
      notes = gloss.annotations
      assert_equal "Wb. 1a1", notes["citation"]
      assert_equal "Hand Two", notes["hand"]
      assert_equal "Rom. I. 8", notes["bible_ref"]
      assert_equal "meo", notes["latin_lemma"]
      assert_equal 30, notes["lemma_position"]
      assert notes["latin_text"].start_with?("Primum quidem gratias ago Deo meo per Iesum Christum")
      assert notes["translation"].start_with?("i.e. generaliter, for He is God unto every one")
      assert_includes notes["translation"], "because He has imparted Spiritum", "footnote markers are dropped"
      assert_equal "499", notes["thesaurus_page"]
      assert_equal ["generaliter", "aliter deo meo Specialiter", "spiritum sanctum sibi et gratiam praedicationis"],
                   notes["latin_spans"]
      assert_includes notes["tagged"], "[GLat]generaliter[/GLat]", "the fully tagged form rides verbatim"
      assert notes["footnotes"].first.start_with?("g: In do-n-é-com-nacht")
    end

    def test_no_translation_placeholder_mints_no_translation
      gloss = passage("1b", "16")
      assert_equal ".i. amal as badia", gloss.text
      refute gloss.annotations.key?("translation"), "\"No translation available.\" is an absence"
      layers = Nabu::TranslationKeys.layers(passage("2b", "22").annotations,
                                            Nabu::TranslationKeys.specs_for("wurzburg-glosses"))
      assert_equal [["translation", "i.e. instead of the stony so that it is a spiritual circumcision and " \
                                    "not destruction of (the) Law."]], layers
    end

    def test_a_wholly_latin_gloss_is_latin
      assert_equal "lat", passage("4a", "1").language
      assert_equal "romani", passage("4a", "1").text
      assert_equal "lat", passage("7c", "17").language
      refute passage("7c", "17").annotations.key?("bible_ref"), "upstream's no-verse placeholder is an absence"
    end

    def test_the_scribal_hands_are_carried
      assert_equal "Hand One (Prima Manus)", passage("7c", "11").annotations["hand"]
      assert_equal "Hand One (Prima Manus) and Hand Two", passage("8d", "3").annotations["hand"]
      assert_equal "Hand Three", passage("33a", "1").annotations["hand"]
    end

    def test_inserted_and_joint_gloss_numbers_keep_their_edition_form
      assert_equal "Wb. 2a8a", passage("2a", "8a").annotations["citation"]
      assert_equal "Wb. 1b10, 11", passage("1b", "10,11").annotations["citation"]
    end

    # Upstream files Rom. III. 14's two glosses at the head of f. 2b as
    # numbers 22 and 23, continuing f. 2a's run (… 21 on Rom. III. 12)
    # before f. 2b restarts at 1 — and f. 2b's own 22 and 23 follow later.
    # The continuation is cited in the column it continues; the upstream
    # filing rides beside it.
    def test_a_leading_run_continuing_the_previous_column_is_cited_there
      column_a = parse("2a")
      assert_equal %w[2a:8a 2a:21 2a:22 2a:23].map { |id| "#{PREFIX}#{id}" }, column_a.passages.map(&:urn)
      moved = passage("2a", "22")
      assert_equal ".i. ocech cenélu serbe", moved.text
      assert_equal "f. 2b", moved.annotations["folio"]
      assert_equal "Wb. 2a22", moved.annotations["citation"]
      assert_match(/continues f\. 2a/, moved.annotations["citation_basis"])
      own = passage("2b", "22")
      assert_equal "Wb. 2b22", own.annotations["citation"]
      refute own.annotations.key?("citation_basis")
      assert_equal %w[2b:1 2b:22 2b:23].map { |id| "#{PREFIX}#{id}" }, parse("2b").passages.map(&:urn)
    end

    def test_the_known_gloss_in_the_third_hand
      gloss = passage("33a", "1")
      assert_equal ".i. cemeit", gloss.text
      assert_equal "i.e. how much!", gloss.annotations["translation"]
      assert_equal "Heb. III. 3", gloss.annotations["bible_ref"]
    end

    # -- load: idempotency --------------------------------------------------------

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "wurzburg-glosses", name: "Würzburg glosses",
                                          adapter_class: "Nabu::Adapters::WurzburgGlosses",
                                          license_class: "attribution")
      2.times do
        Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                            full: true)
      end
      assert_equal [8, 17], [catalog[:documents].count, catalog[:passages].count]
      assert_equal [1], catalog[:documents].select_map(:revision).uniq, "an unchanged file fakes no revisions"
    end

    # -- fetch (WebMock only) -----------------------------------------------------

    def test_fetch_downloads_the_pinned_file
      body = File.binread(File.join(FIXTURES, "Wb_Content_1_0.json"))
      stub_request(:get, FILE_URL).to_return(status: 200, body: body)
      Dir.mktmpdir do |workdir|
        adapter = Nabu::Adapters::WurzburgGlosses.new(file_sha256: Digest::SHA256.hexdigest(body))
        report = adapter.fetch(workdir)
        assert_equal Digest::SHA256.hexdigest(body), report.sha
        assert_equal 8, adapter.discover(workdir).count
      end
    end

    def test_fetch_aborts_on_sha_drift_before_touching_the_tree
      stub_request(:get, FILE_URL).to_return(status: 200, body: "[]")
      Dir.mktmpdir do |workdir|
        error = assert_raises(Nabu::FetchError) { Nabu::Adapters::WurzburgGlosses.new.fetch(workdir) }
        assert_match(/drifted/, error.message)
        refute File.exist?(File.join(workdir, "Wb_Content_1_0.json"))
      end
    end

    private

    def parse(column)
      adapter = conformance_adapter
      ref = adapter.discover(FIXTURES).find { |r| r.id == "#{PREFIX}#{column}" } or flunk "no column #{column}"
      adapter.parse(ref)
    end

    def passage(column, number)
      parse(column).passages.find { |p| p.urn == "#{PREFIX}#{column}:#{number}" } or
        flunk "no gloss #{column}:#{number}"
    end
  end
end
