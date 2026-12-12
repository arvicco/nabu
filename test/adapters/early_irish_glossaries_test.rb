# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::EarlyIrishGlossaries — the Early Irish Glossaries
  # Database's TEI archive (Russell, Moran, Arbuthnot; Zenodo 8262354, CC BY
  # 4.0): Sanas Cormaic, O'Mulconry's Glossary, Dúil Dromma Cetta, Loman and
  # Irsan, one TEI file per manuscript version. Fixtures are four of the 18
  # files trimmed line-verbatim to a few entries each
  # (test/fixtures/early-irish-glossaries/README.md).
  class EarlyIrishGlossariesTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("early-irish-glossaries")
    PREFIX = "urn:nabu:early-irish-glossaries:"
    Klass = Nabu::Adapters::EarlyIrishGlossaries

    def conformance_adapter
      Klass.new
    end

    def conformance_workdir
      FIXTURES
    end

    def conformance_expected_source_id
      "early-irish-glossaries"
    end

    # -- registry ---------------------------------------------------------------

    def test_registry_resolves_the_source_unwired_on_the_celtic_desk
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["early-irish-glossaries"]
      refute_nil entry
      refute entry.wired, "wired only after the first real sync is verified"
      assert_equal "manual", entry.sync_policy
      assert_includes entry.axes, "celtic"
      manifest = entry.adapter_class.manifest
      assert_equal "attribution", manifest.license_class, "CC BY 4.0 → attribution"
      assert_includes manifest.license, "Any use of the text should be appropriately acknowledged"
    end

    def test_every_version_is_pinned
      assert_equal 18, Klass::VERSIONS.size
      assert_equal Klass::VERSIONS.keys.sort, Klass::PINS.keys.sort
      Klass::PINS.each_value { |sha| assert_match(/\A\h{64}\z/, sha) }
    end

    # -- discover ---------------------------------------------------------------

    def test_discover_yields_one_document_per_version_in_the_databases_order
      assert_equal %w[Y H1a D1 OM2].map { |siglum| "#{PREFIX}#{siglum}" },
                   conformance_adapter.discover(FIXTURES).map(&:id)
    end

    def test_discover_yields_nothing_in_an_empty_workdir
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    # -- parse: the version document --------------------------------------------

    def test_a_version_document_carries_its_manuscript_and_the_composition_era
      document = parse("Y")
      assert_equal "Sanas Cormaic (Cormac's Glossary), version Y", document.title
      assert_equal "sga", document.language
      meta = document.metadata
      assert_equal "Y", meta["siglum"]
      assert_equal "Sanas Cormaic (Cormac's Glossary)", meta["glossary"]
      assert_equal "Dublin, Trinity College, 1337 (H.3.18), Yellow Book of Lecan", meta["manuscript"]
      assert_equal "Dublin, Trinity College", meta["repository"]
      assert_match(/\AK\. Meyer \(ed\.\), ‘Sanas Cormaic’/, meta["printed_edition"])
      date = meta["date"]
      assert_equal "composition", date["class"]
      assert_equal 600, date["not_before"]
      assert_nil date["not_after"], "upstream: compiled \"onwards\" — open-ended"
      assert_includes date["raw"], "compiled from the seventh or eighth century onwards"
      assert_equal "Latn", meta["script"]
      refute meta.key?("sampled")
    end

    def test_a_version_titled_wrongly_upstream_takes_its_siglum_and_keeps_the_upstream_title
      meta = parse("H1a").metadata
      assert_equal "Sanas Cormaic (Cormac's Glossary), version H1a", parse("H1a").title
      assert_equal "Sanas Cormaic (Cormac's Glossary), version H1b", meta["title_upstream"]
      assert meta["sampled"], "H1a/H1b/K carry headwords only"
    end

    # -- parse: entries -----------------------------------------------------------

    def test_an_entry_is_headword_plus_explanation_cited_by_its_number
      entry = passage("Y", "1")
      assert_equal "Adam .i. terra robrum i.e. hommo ł terrigena, on talmuidecht, ł truncus .i. tamhan.", entry.text
      assert_equal "sga", entry.language
      notes = entry.annotations
      assert_equal "Corm. Y 1", notes["citation"]
      assert_equal "Y.1", notes["entry_id"]
      assert_equal ["Adam"], notes["headwords"]
      tokens = notes["tokens"]
      assert_equal({ "form" => "Adam", "lemma" => "Ádam", "lang" => "sga", "headword" => true }, tokens.first)
      assert_includes tokens, { "form" => "terra", "lang" => "lat" }
      assert_includes tokens, { "form" => "talmuidecht", "lang" => "sga" }
    end

    def test_a_homonym_index_splits_off_the_lemma
      token = passage("Y", "Add.1301").annotations["tokens"].first
      assert_equal({ "form" => "Uibne", "lemma" => "uibne", "homonym" => "1", "lang" => "sga", "headword" => true },
                   token)
      assert_equal "Corm. YAdd 1301", passage("Y", "Add.1301").annotations["citation"]
    end

    def test_additional_entries_and_inserted_numbers_keep_their_ids
      urns = parse("Y").passages.map(&:urn)
      assert_equal %w[1 2 20 Add.82 292a 301 Add.1301].map { |id| "#{PREFIX}Y:#{id}" }, urns, "file order"
    end

    def test_a_second_headword_and_a_pictish_word_are_tokens
      tokens = passage("Y", "301").annotations["tokens"].select { |token| token["headword"] }
      assert_equal [{ "form" => "Catit", "lemma" => "catit", "lang" => "xpi", "headword" => true },
                    { "form" => "Cartait", "lang" => "xpi", "headword" => true }], tokens
      assert_equal %w[Catit Cartait], passage("Y", "301").annotations["headwords"]
    end

    def test_a_column_break_rides_beside_the_text
      entry = passage("Y", "20")
      assert_equal ["col. 4"], entry.annotations["column_breaks"]
      assert_includes entry.text, "ab arceo finem Deo"
    end

    def test_a_sampled_entry_is_its_headword_and_the_gap
      entry = passage("H1a", "1")
      assert_equal "⟨A⟩dam […]", entry.text
      assert_equal "rest of entry (sampling)", entry.annotations["gaps"].first
      assert_equal "Adam", entry.annotations["tokens"].first["form"]
      assert_equal "saa […]", passage("H1a", "1116").text
    end

    def test_notes_leave_the_text_and_expansions_stay_inline
      entry = passage("D1", "641")
      refute_includes entry.text, "Written on slip"
      assert_includes entry.text, "Conosnad .i. collad. ut est intan"
      assert_equal ["Written on slip inserted between pp. 70–71."], entry.annotations["notes"]
    end

    def test_a_scribal_deletion_keeps_its_letters_in_erasure_brackets_and_a_range_id_survives
      entry = passage("OM2", "5-6")
      assert entry.text.end_with?("quia apes in commun⟦e⟧i viunt.")
      assert_equal "O'Mulc. OM2 5-6", entry.annotations["citation"]
    end

    def test_the_ao_ligature_placeholder_renders_as_the_letter
      entry = passage("OM2", "50")
      assert_equal "Fꜵbhar a fabro .i. on gabainn.", entry.text
      assert_equal "Fꜵbhar", entry.annotations["headwords"].first
    end

    def test_dull_dromma_cetta_cites_by_siglum
      assert_equal "D1 44", passage("D1", "44").annotations["citation"]
      assert_equal "⟨B⟩oisgell .i. geltan.", passage("D1", "44").text
    end

    # -- load: idempotency + lemma rows -------------------------------------------

    def test_double_load_is_idempotent_and_headword_lemmas_index
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "early-irish-glossaries", name: "Early Irish Glossaries",
                                          adapter_class: Klass.name, license_class: "attribution")
      2.times do
        Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                            full: true)
      end
      assert_equal [4, 19], [catalog[:documents].count, catalog[:passages].count]
      assert_equal [1], catalog[:documents].select_map(:revision).uniq
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
      folded = Nabu::Normalize.search_form("Ádam", language: "sga")
      assert fulltext[:passage_lemmas].where(lemma_folded: folded).any?, "the headword lemma indexes"
    ensure
      fulltext&.disconnect
    end

    # -- fetch (WebMock only) -----------------------------------------------------

    def test_fetch_downloads_each_pinned_version_into_its_own_folder
      bodies = %w[Y OM2].to_h { |siglum| [siglum, File.binread(File.join(FIXTURES, "#{siglum}.xml"))] }
      bodies.each { |siglum, body| stub_request(:get, Klass.file_url(siglum)).to_return(status: 200, body: body) }
      Dir.mktmpdir do |workdir|
        adapter = Klass.new(versions: bodies.keys, pins: bodies.transform_values { |b| Digest::SHA256.hexdigest(b) })
        adapter.fetch(workdir)
        assert File.file?(File.join(workdir, "Y", "Y.xml"))
        assert_equal %W[#{PREFIX}Y #{PREFIX}OM2], adapter.discover(workdir).map(&:id)
      end
    end

    def test_fetch_aborts_on_sha_drift_before_touching_the_tree
      stub_request(:get, Klass.file_url("Y")).to_return(status: 200, body: "<TEI/>")
      Dir.mktmpdir do |workdir|
        error = assert_raises(Nabu::FetchError) { Klass.new(versions: ["Y"]).fetch(workdir) }
        assert_match(/drifted/, error.message)
        refute File.exist?(File.join(workdir, "Y", "Y.xml"))
      end
    end

    private

    def parse(siglum)
      adapter = conformance_adapter
      ref = adapter.discover(FIXTURES).find { |r| r.id == "#{PREFIX}#{siglum}" } or flunk "no version #{siglum}"
      adapter.parse(ref)
    end

    def passage(siglum, id)
      parse(siglum).passages.find { |p| p.urn == "#{PREFIX}#{siglum}:#{id}" } or flunk "no entry #{siglum}:#{id}"
    end
  end
end
