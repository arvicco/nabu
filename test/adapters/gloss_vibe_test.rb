# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::GlossVibe — Bernhard Bauer's Gloss-ViBe edition of the
  # Vienna Bede (Graz GAMS o:glossvibe.bvi, CC BY 4.0 in the file). The
  # fixture is the real TEI trimmed to its header and chapters VII–VIII,
  # bytes verbatim (test/fixtures/gloss-vibe/README.md).
  class GlossVibeTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("gloss-vibe")
    PREFIX = "urn:nabu:gloss-vibe:"

    def conformance_adapter
      Nabu::Adapters::GlossVibe.new
    end

    def conformance_workdir
      FIXTURES
    end

    def conformance_expected_source_id
      "gloss-vibe"
    end

    # -- registry ---------------------------------------------------------------

    def test_registry_row_is_the_wired_attribution_source_on_the_celtic_desk
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["gloss-vibe"]
      refute_nil entry, "gloss-vibe must be registered in config/sources/"
      assert entry.wired, "wired since its first sync of 2027-01-01"
      assert_includes entry.axes, "celtic"
      manifest = entry.adapter_class.manifest
      assert_equal "attribution", manifest.license_class, "the file's CC BY 4.0 → attribution"
      assert_includes manifest.license, "Bernhard Bauer"
    end

    # -- discover ---------------------------------------------------------------

    # A chapter is the Vienna codex's document; the parallel glosses of the
    # other manuscripts on it form a sibling document, because the file
    # dates only the Vienna codex.
    def test_discover_yields_a_chapter_and_its_parallel_glosses
      assert_equal %w[VII VII-parallel VIII VIII-parallel].map { |ch| "#{PREFIX}#{ch}" },
                   conformance_adapter.discover(FIXTURES).map(&:id)
    end

    def test_discover_yields_nothing_without_the_file
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    # -- the chapter document ---------------------------------------------------

    def test_a_chapter_carries_the_manuscript_its_date_and_no_place
      document = parse("VII")
      assert_equal "Vienna Bede, c. VII. De Nocte", document.title
      assert_equal "lat", document.language
      meta = document.metadata
      assert_equal "Vienna, Österreichische Nationalbibliothek, Cod. 15298 (olim Suppl. 2698)", meta["manuscript"]
      assert_equal "Vienna, Österreichische Nationalbibliothek", meta["repository"], "holding library, no place"
      refute meta.key?("place")
      assert_equal({ "not_before" => 767, "not_after" => 833, "raw" => "Late 8th to early 9th century." },
                   meta["date"])
      assert_match(/the Vienna codex's alone/, meta["date_scope"])
      assert_equal ["fol. 1r"], meta["folios"]
      assert_equal %w[296 297 298 299], meta["edition_pages"]
    end

    def test_the_passage_census_of_the_two_chapters
      passages = %w[VII VII-parallel VIII VIII-parallel].flat_map { |ch| parse(ch).passages }
      assert_equal 225, passages.size
      assert_equal({ "lat" => 221, "obt" => 3, "sga" => 1 }, passages.map(&:language).tally)
      assert_equal(45, %w[VII-parallel VIII-parallel].sum { |ch| parse(ch).passages.size })
      assert(%w[VII VIII].all? { |ch| parse(ch).passages.none? { |p| p.annotations.key?("witness") } })
    end

    # -- Bede lines ---------------------------------------------------------------

    def test_a_bede_line_reads_expanded_with_gaps_marked
      line = passage("VII", "l3")
      assert_equal "lunam quae […]a planetarum […]", line.text
      assert_equal({ "folio" => "fol. 1r", "column" => "a", "edition_page" => "296" }, line.annotations)
    end

    def test_a_line_names_the_gloss_anchors_it_holds
      line = passage("VIII", "l6")
      assert_equal "quae tamen cunctae nisi fallor adunam finem spectant: nos", line.text
      assert_equal %w[Corr_1rb_14 Jon_299_5b], line.annotations["anchors"]
    end

    def test_the_page_break_inside_chapter_viii_moves_the_folio
      assert_equal "fol. 1v", passage("VIII", "l93").annotations["folio"]
      assert_equal "304", passage("VIII", "l93").annotations["edition_page"]
    end

    # -- glosses ------------------------------------------------------------------

    def test_a_latin_gloss_with_its_lemma_translation_glossing_and_tokens
      gloss = passage("VIII", "BVi.01b14")
      assert_equal "lat", gloss.language
      assert_equal "ad septimo numero", gloss.text
      notes = gloss.annotations
      assert_equal "Jon_299_5b", notes["target"]
      assert_equal "finem spectant:", notes["latin_lemma"]
      assert_equal "to the seventh number", notes["translation"]
      assert_equal "ad unam finem spectant", notes["glossing"]
      assert_equal "interlinear", notes["gloss_type"]
      assert_equal({ "form" => "septimo", "lemma" => "septem", "lemma_ref" => "https://lila-erc.eu/data/id/lemma/124383",
                     "pos" => "NUM" }, notes["tokens"][1])
    end

    def test_upstreams_unknown_mark_is_no_translation
      gloss = passage("VIII", "BVi.01c22a")
      refute gloss.annotations.key?("translation"), "\"???\" is an absence"
      refute gloss.annotations.key?("glossing")
      assert_equal [{ "form" => "uiligro" }, { "form" => "cis" }, { "form" => "forais" }], gloss.annotations["tokens"]
    end

    # -- the Irish glosses corph holds (the twin decision) ----------------------

    def test_an_irish_gloss_with_its_corph_reference_is_left_and_named
      document = parse("VII")
      refute document.passages.any? { |p| p.urn.end_with?(":BVi.01a09a.02") }, "held as corph 0058 S0058-2"
      assert_includes document.metadata["held_elsewhere"],
                      { "gloss" => "BVi.01a09a.02", "language" => "#sga", "corph" => "urn:nabu:corph:0058:S0058-2" }
      assert_equal 7, document.metadata["held_elsewhere"].size
    end

    def test_the_one_unreferenced_irish_gloss_corph_holds_is_left
      held = parse("VIII").metadata["held_elsewhere"]
      assert_includes held,
                      { "gloss" => "BVi.01c16.12", "language" => "#sga", "corph" => "urn:nabu:corph:0058:S0058-12" }
    end

    def test_an_irish_gloss_corph_lacks_is_taken_as_old_irish
      gloss = passage("VIII", "BVi.01c22a")
      assert_equal "sga", gloss.language
      assert_equal "% uiligro percis (?) forais", gloss.text
      assert_equal "bilingual", gloss.annotations["subtype"]
    end

    # -- parallel glosses of the other witnesses ----------------------------------

    # The file's witness list names the three manuscripts and dates none of
    # them, so their glosses carry no date — never the Vienna codex's.
    def test_the_parallel_glosses_carry_no_date_and_say_why
      document = parse("VII-parallel")
      assert_equal "Vienna Bede, c. VII. De Nocte — parallel glosses of other manuscripts", document.title
      meta = document.metadata
      refute meta.key?("date"), "the file dates no parallel witness"
      assert_match(/states no date for/, meta["date_scope"])
      assert_equal "#{PREFIX}VII", meta["parallel_to_document"]
      assert_equal ["Angers, Bibliothèque National, ms 477",
                    "Karlsruhe, Badische Landesbibliothek, Aug. perg. ms 167 (olim Codex Augiensis CLXVII)",
                    "St. Gallen, Stiftsbibliothek, ms 251"], meta["manuscripts"]
      refute meta.key?("manuscript")
      refute meta.key?("repository")
    end

    def test_an_angers_old_breton_reading_names_the_held_irish_gloss_it_parallels
      reading = passage("VII-parallel", "Ang.50a03")
      assert_equal "obt", reading.language
      assert_equal "cenitguelhumni", reading.text
      notes = reading.annotations
      assert_equal "Angers, Bibliothèque National, ms 477", notes["witness"]
      assert_equal "Ang", notes["witness_id"]
      assert_equal "BVi.01a11.03", notes["parallel_to"]
      assert_equal "urn:nabu:corph:0058:S0058-3", notes["parallel_to_held"]
      assert_equal "although we do not see it", notes["translation"]
      assert_equal "guil/guel", notes["tokens"][3]["lemma"]
    end

    def test_a_latin_reading
      reading = passage("VII-parallel", "Ang.50a02c")
      assert_equal "lat", reading.language
      assert_equal "fit lumen ineis in hoc tempore.", reading.text
      assert_equal "light is caused in them at this time", reading.annotations["translation"]
    end

    # -- not taken ------------------------------------------------------------------

    def test_marks_corrections_and_numbers_are_counted_not_passages
      meta = parse("VII").metadata
      assert_equal({ "signe_de_renvoi" => 10, "correction" => 3, "number" => 1 }, meta["not_taken"])
      assert_includes meta["corrections"], { "target" => "Corr_1ra_9", "text" => "nocte" }
    end

    # -- load: idempotency --------------------------------------------------------

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "gloss-vibe", name: "Gloss-ViBe", adapter_class: "Nabu::Adapters::GlossVibe",
                                          license_class: "attribution")
      2.times do
        Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                            full: true)
      end
      assert_equal [4, 225], [catalog[:documents].count, catalog[:passages].count]
      assert_equal [1], catalog[:documents].select_map(:revision).uniq
    end

    # -- fetch (WebMock only) -----------------------------------------------------

    def test_fetch_downloads_the_tei
      body = File.binread(File.join(FIXTURES, "glossvibe.bvi.xml"))
      stub_request(:get, Nabu::Adapters::GlossVibe::FILE_URL).to_return(status: 200, body: body)
      Dir.mktmpdir do |workdir|
        adapter = Nabu::Adapters::GlossVibe.new
        report = adapter.fetch(workdir)
        assert_equal Digest::SHA256.hexdigest(body), report.sha
        assert_equal 4, adapter.discover(workdir).count
      end
    end

    private

    def parse(chapter)
      adapter = conformance_adapter
      ref = adapter.discover(FIXTURES).find { |r| r.id == "#{PREFIX}#{chapter}" } or flunk "no chapter #{chapter}"
      adapter.parse(ref)
    end

    def passage(chapter, id)
      parse(chapter).passages.find { |p| p.urn == "#{PREFIX}#{chapter}:#{id}" } or flunk "no passage #{chapter}:#{id}"
    end
  end
end
