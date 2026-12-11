# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

module Adapters
  # Nabu::Adapters::RktsKanjur — the Lhasa (H) and Lithang (J) Kanjur
  # e-texts as served by rKTs, first registrant of the `rkts-etext`
  # family. Fixture: trimmed real catalogue and volume files laid out as
  # the sparse clone holds them (test/fixtures/rkts-kanjur/README.md).
  class RktsKanjurTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("rkts-kanjur")
    URN = "urn:nabu:rkts-kanjur"
    KLASS = Nabu::Adapters::RktsKanjur

    def conformance_adapter = KLASS.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "rkts-kanjur"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def urns(document) = document.passages.map(&:urn)

    # -- registry / manifest ----------------------------------------------------

    def test_registry_resolves_rkts_kanjur_unwired_until_the_first_real_sync
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["rkts-kanjur"]
      refute_nil entry, "rkts-kanjur must be registered in config/sources/"
      refute entry.wired, "wired: false until the first real sync is verified"
      assert_equal "manual", entry.sync_policy
      assert_equal %w[tibetan buddhist], entry.axes
      assert_equal "rkts-kanjur", entry.adapter_class.manifest.id
    end

    def test_manifest_credits_rkts_and_adarsha_and_quotes_the_readme
      manifest = KLASS.manifest
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "The data is under the CC0 License. If you use these files we ask you " \
                                        "to provide a reference to this github repository and to the rKTs project."
      assert_includes manifest.license, "Adarsha"
      assert_includes manifest.license, "public domain"
      assert_includes manifest.credit, "rKTs"
      assert_includes manifest.credit, "Adarsha"
      assert_equal "https://github.com/brunogml/rKTs", manifest.upstream_url
      assert_equal "rkts-etext", manifest.parser_family
    end

    def test_fetch_is_sparse_scoped_to_the_two_editions_and_their_catalogues
      assert_equal ["/README.md", "/etexts/README.md", "/etexts/H/", "/etexts/J/",
                    "/Collections/H Lhasa Kanjur/H.xml", "/Collections/J Lithang Kanjur/J.xml",
                    "/Collections/D Derge Kanjur/D.xml"], KLASS::SPARSE_PATHS
    end

    def test_fetch_clones_only_the_cone_from_a_local_upstream
      Dir.mktmpdir do |tmp|
        upstream = File.join(tmp, "upstream")
        FileUtils.mkdir_p(upstream)
        FileUtils.cp_r(File.join(FIXTURES, "."), upstream)
        FileUtils.mkdir_p(File.join(upstream, "etexts", "Gpb"))
        File.write(File.join(upstream, "etexts", "Gpb", "1.xml"), "<list/>\n")
        git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
        git.call("init", "--quiet")
        git.call("add", "-A")
        git.call("-c", "user.name=t", "-c", "user.email=t@example.org", "commit", "--quiet", "-m", "seed")
        workdir = File.join(tmp, "work")
        KLASS.new(repo_url: upstream).fetch(workdir)
        assert File.exist?(File.join(workdir, "etexts", "H", "4060.xml"))
        assert File.exist?(File.join(workdir, "Collections", "J Lithang Kanjur", "J.xml"))
        refute File.exist?(File.join(workdir, "etexts", "Gpb")), "the Old Tantra e-texts stay out of the cone"
        assert_equal 10, KLASS.new.discover(workdir).count
      end
    end

    # -- discover: one document per catalogue item ---------------------------------

    def test_discover_yields_one_ref_per_resolvable_catalogue_item_lhasa_then_lithang
      assert_equal %W[#{URN}:h6 #{URN}:h21 #{URN}:h22 #{URN}:h23 #{URN}:h95
                      #{URN}:j19 #{URN}:j20 #{URN}:j191 #{URN}:j192 #{URN}:j202-b],
                   conformance_adapter.discover(FIXTURES).map(&:id)
    end

    def test_discover_yields_nothing_before_a_first_fetch
      Dir.mktmpdir { |empty| assert_empty conformance_adapter.discover(empty).to_a }
    end

    def test_rejected_grains_are_skipped_by_rule_and_counted
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 5, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
      notes = skips.notes.join("\n")
      assert_match(/H95a.*575b7/, notes, "a catalogue start the e-text does not carry")
      assert_match(/H95b.*581a6/, notes)
      assert_match(/no <ref>.*825/, notes, "the catalogue's ref-less item")
      assert_match(%r{etexts/H/4126\.xml.*empty}, notes)
      assert_match(%r{etexts/J/1KG9977\.xml.*no catalogue item}, notes, "the Lithang par byang volume")
    end

    def test_a_volume_file_of_unknown_shape_is_unrecognized
      Dir.mktmpdir do |tmp|
        FileUtils.cp_r(File.join(FIXTURES, "."), tmp)
        File.write(File.join(tmp, "etexts", "J", "notes.txt"), "x")
        skips = conformance_adapter.discovery_skips(tmp)
        assert_equal 1, skips.unrecognized
        assert_match(%r{etexts/J/notes\.txt}, skips.notes.join("\n"))
      end
    end

    # -- identity: edition ref + the rKTs work key ---------------------------------

    def test_the_same_work_in_two_editions_is_two_documents_joined_by_the_rkts_id
      lhasa = doc("h21")
      lithang = doc("j19")
      assert_equal "18", lhasa.metadata["rkts"]
      assert_equal "18", lithang.metadata["rkts"]
      assert_equal %w[Lhasa H H21], lhasa.metadata.values_at("edition", "sigla", "ref")
      assert_equal %w[Lithang J J19], lithang.metadata.values_at("edition", "sigla", "ref")
      assert_equal ["toh18"], lhasa.metadata["derge_toh"], "the Derge witness of the same rKTs work"
      assert_equal ["toh18"], lithang.metadata["derge_toh"]
    end

    def test_documents_carry_title_section_volumes_and_the_catalogue_span
      h21 = doc("h21")
      assert_equal "'phags pa bcom ldan 'das ma shes rab kyi pha rol tu phyin pa lnga bcu pa", h21.title
      assert_equal "Ar+ya b+ha ga ba ti pra dz+nyA pA ra mi ta pany+tsa sha ti ka", h21.metadata["sanskrit_title"]
      assert_equal "sna tshogs", h21.metadata["section"]
      assert_equal [34], h21.metadata["volumes"]
      assert_equal ["34:248b7-252b2"], h21.metadata["loc"]
      assert_equal "xct", h21.language
    end

    def test_colophon_persons_ride_with_their_bdrc_ids
      j191 = doc("j191")
      assert_equal ["rgya gar gyi mkhan po su ren dra bo d+hi", "zhu chen gyi lo ts+tsha ba ban de ye shes sde"],
                   j191.metadata["translators"]
      assert_equal %w[bdr:P8228 bdr:P8205], j191.metadata["translator_rids"]
      refute j191.metadata.key?("revisors"), "absent persons add no keys"
    end

    def test_a_ref_with_a_parenthesised_part_letter_keys_as_a_dash_suffix
      j202b = doc("j202-b")
      assert_equal "J202(b)", j202b.metadata["ref"]
      assert_equal ["toh261"], j202b.metadata["derge_toh"]
    end

    def test_editions_carry_their_print_dating_as_an_edition_class_envelope
      lhasa = doc("h21").metadata["date"]
      assert_equal [1920, 1934, "edition"], lhasa.values_at("not_before", "not_after", "class")
      lithang = doc("j19").metadata["date"]
      assert_equal [1608, 1623, "edition"], lithang.values_at("not_before", "not_after", "class")
      assert_includes doc("j19").metadata["imprint"], "Lijiang"
    end

    # -- passages: one per folio line ---------------------------------------------

    def test_passages_are_folio_lines_cited_page_dot_line
      h22 = doc("h22")
      assert_equal %W[#{URN}:h22:252b.2 #{URN}:h22:252b.3 #{URN}:h22:252b.4 #{URN}:h22:252b.5
                      #{URN}:h22:252b.6 #{URN}:h22:252b.7 #{URN}:h22:253a.1], urns(h22)
      assert h22.passages[1].text.start_with?("pa thams cad kyi yum yi ge gcig ma zhes bya ba/"),
             "the EWTS line verbatim"
    end

    def test_passage_counts_follow_the_catalogue_spans
      counts = documents.to_h { |d| [d.urn.delete_prefix("#{URN}:"), d.passages.size] }
      assert_equal({ "h6" => 13, "h21" => 52, "h22" => 7, "h23" => 33, "h95" => 7,
                     "j19" => 39, "j20" => 7, "j191" => 11, "j192" => 10, "j202-b" => 7 }, counts)
    end

    def test_a_line_two_texts_share_is_in_both_and_flagged
      h21 = doc("h21")
      h22 = doc("h22")
      assert_equal "#{URN}:h21:252b.2", h21.passages.last.urn
      assert_equal true, h21.passages.last.annotations["shared_line"]
      assert_equal true, h22.passages.first.annotations["shared_line"]
      assert_equal h21.passages.last.text, h22.passages.first.text
      refute h21.passages.first.annotations.key?("shared_line"), "248b7 is not an endpoint of a fixture text"
    end

    def test_the_title_page_line_never_becomes_a_passage
      documents.each do |document|
        refute(document.passages.any? { |p| p.urn.end_with?(":1a.1") }, "#{document.urn} took a title-page line")
      end
    end

    def test_a_multi_volume_text_volume_prefixes_its_citations
      h6 = doc("h6")
      assert_equal "#{URN}:h6:10.1b.1", h6.passages.first.urn
      assert_equal "#{URN}:h6:11.496b.6", h6.passages.last.urn
      assert_equal 10, h6.passages.first.annotations["volume"]
      assert_equal [10, 11], h6.metadata["volumes"]
      assert_equal ["toh6"], h6.metadata["derge_toh"]
    end

    def test_a_catalogue_end_beyond_the_etext_volume_runs_to_the_volume_end_and_says_so
      h95 = doc("h95")
      assert_equal "#{URN}:h95:470a.4", h95.passages.last.urn
      assert_match(/575b7.*470a4/, h95.metadata["span_note"])
    end

    # -- idempotency -------------------------------------------------------------------

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "rkts-kanjur", name: "rKTs Kanjur",
                                          adapter_class: "Nabu::Adapters::RktsKanjur",
                                          license_class: "attribution")
      first = Nabu::Store::Loader.new(db: catalog, source: source)
                                 .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      assert_equal 10, first.added
      assert_equal 0, first.errored
      counts = [catalog[:documents].count, catalog[:passages].count]
      revisions = catalog[:documents].select_hash(:urn, :revision)
      Nabu::Store::Loader.new(db: catalog, source: source)
                         .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
    end
  end
end
