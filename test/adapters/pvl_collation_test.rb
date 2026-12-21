# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "yaml"

# PvlCollation adapter tests: the Primary Chronicle's interlinear
# collation (djbpitt/pvl-collatex pvl.xml, CC BY-NC-SA 3.0 by the project
# site) — one document per witness, one passage per block the witness
# reads, every witness filed under the one work config/works.yml declares
# so align lines them up. No network: fetch runs against a WebMock stub of
# the commit-pinned raw URL.
class PvlCollationTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("pvl-collation")
  URL = "https://raw.githubusercontent.com/djbpitt/pvl-collatex/9da3132d2a21040ea1530601395a9adb2ed4f8db/pvl.xml"
  PREFIX = "urn:nabu:pvl-collation:"
  SIGLA = %w[lav tro rad aka ipa xle kom nak tol bych shakh likh ost].freeze

  def conformance_adapter = Nabu::Adapters::PvlCollation.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "pvl-collation"

  # --- manifest ---------------------------------------------------------------

  def test_manifest_quotes_the_sites_licence
    manifest = Nabu::Adapters::PvlCollation.manifest
    assert_equal "pvl-collation", manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/Creative Commons BY-NC-SA 3\.0 Unported License/, manifest.license)
    assert_match(/no licence file/, manifest.license)
    assert_equal "pvl-collation", manifest.parser_family
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_mints_one_ref_per_witness
    assert_equal SIGLA.map { "#{PREFIX}#{_1}" }, conformance_adapter.discover(FIXTURES).map(&:id)
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
  end

  # --- parse ------------------------------------------------------------------

  def test_a_witness_document_cites_the_works_lines
    document = parse("lav")
    assert_equal "orv", document.language
    assert_equal "Laurentian copy (Lav) — Povestʹ vremennyx let", document.title
    assert_equal "#{PREFIX}lav:0.1", document.first.urn
    assert_equal "Се повѣсти времѧньных лѣт.", document.first.text
    assert_equal 14, document.size
    assert_equal (0...14).to_a, document.map(&:sequence)
  end

  def test_every_witness_reads_the_same_citation_under_its_own_urn
    tails = SIGLA.to_h { |siglum| [siglum, parse(siglum).map { |p| p.urn.delete_prefix("#{PREFIX}#{siglum}:") }] }
    assert_includes tails.fetch("ost"), "8.22"
    assert_includes tails.fetch("ipa"), "286.7pp"
    assert_equal %w[54.16 56.28 132.1 166.10], tails.fetch("kom")
  end

  def test_witness_metadata_names_the_witness_and_counts_its_gaps
    meta = parse("tro").metadata
    assert_equal "Tro", meta["siglum"]
    assert_equal "Trinity copy", meta["witness"]
    assert_equal "manuscript", meta["witness_kind"]
    assert_equal 18, meta["blocks"]
    assert_equal 1, meta["absent_blocks"]
    assert_equal "paradosis", parse("ost").metadata["witness_kind"]
    assert_equal "edition", parse("likh").metadata["witness_kind"]
  end

  def test_the_attributed_composition_era_and_locus_ride_every_witness
    meta = parse("ipa").metadata
    assert_equal 1110, meta.dig("era_band", "not_before")
    assert_equal 1118, meta.dig("era_band", "not_after")
    assert_match(/attributed/, meta.dig("era_band", "raw"))
    assert_equal "Kyiv", meta["place"]
  end

  def test_the_collation_file_is_parsed_once_per_adapter
    adapter = conformance_adapter
    calls = 0
    parser = Nabu::Adapters::PvlCollationParser
    original = parser.instance_method(:parse)
    parser.define_method(:parse) { |path| (calls += 1) && original.bind_call(self, path) }
    adapter.discover(FIXTURES).each { |ref| adapter.parse(ref) }
    assert_equal 1, calls
  ensure
    parser.define_method(:parse, original)
  end

  # --- the work registry --------------------------------------------------------

  def test_works_yml_files_every_witness_under_one_work_as_an_edition
    holders = Nabu::Store::WorkRegistry.load_declared.holders.select { |holder| holder.key == "pvl" }
    assert_equal conformance_adapter.discover(FIXTURES).map(&:id), holders.map(&:urn),
                 "every witness, in the adapter's order"
    assert(holders.all? { |holder| holder.role == "edition" },
           "each witness cites the work's lines, so align must line it up (witness-role holdings are skipped)")
  end

  def test_align_lines_the_witnesses_up_at_one_citation
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "pvl-collation", name: "PVL collation",
                                        adapter_class: "Nabu::Adapters::PvlCollation", license_class: "nc")
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true)
    Nabu::Store::WorkRegistry.rebuild!(catalog: catalog)
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    result = Dir.mktmpdir do |dir|
      File.write(File.join(dir, "alignments.yml"), "{}\n")
      Nabu::Query::Align.new(catalog: catalog, fulltext: fulltext,
                             registry: Nabu::AlignmentRegistry.load(File.join(dir, "alignments.yml"))).run("pvl 0.1")
    end
    assert_equal "pvl", result.work
    assert_equal 13, result.witnesses.size
    attested = result.witnesses.select { |witness| witness.status == :ok }.map(&:document_urn)
    assert_equal %w[lav tro rad aka ipa xle bych shakh likh ost].map { "#{PREFIX}#{_1}" }.sort, attested.sort,
                 "the Novgorod copies begin at 54.16"
    ost = result.witnesses.find { |witness| witness.document_urn == "#{PREFIX}ost" }
    assert_equal ["Повѣсть временьныхъ лѣтъ чьрноризьца Феодосиева"], ost.sentences.map(&:text)
  ensure
    fulltext&.disconnect
  end

  # --- fetch (WebMock only) ---------------------------------------------------

  def test_fetch_downloads_the_pinned_file
    stub_request(:get, URL).to_return(status: 200, body: File.binread(File.join(FIXTURES, "pvl.xml")))
    Dir.mktmpdir do |workdir|
      report = conformance_adapter.fetch(workdir)
      assert_match(/\A\h{64}\z/, report.sha)
      assert_equal 13, conformance_adapter.discover(workdir).count
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, URL).to_return(status: 404)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { conformance_adapter.fetch(workdir) } }
  end

  def test_probe_heads_the_pinned_file
    assert_equal [URL], Nabu::Adapters::PvlCollation.http_probe_targets.map(&:zip_url)
  end

  # --- store ------------------------------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "pvl-collation", name: "PVL collation",
                                        adapter_class: "Nabu::Adapters::PvlCollation", license_class: "nc")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                                full: true)
    assert_equal 13, first.added
    assert_equal 0, first.errored
    assert_equal 153, catalog[:passages].count

    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                                 full: true)
    assert_equal 0, second.errored
    assert_equal 13, second.skipped
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  def test_registry_resolves_the_source_unwired
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["pvl-collation"]
    refute_nil entry
    assert_equal Nabu::Adapters::PvlCollation, entry.adapter_class
    refute entry.wired, "wired: false until the first real sync is verified"
    assert_equal Nabu::Adapters::PvlCollation.manifest, entry.manifest
  end

  private

  def parse(siglum)
    adapter = conformance_adapter
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == "#{PREFIX}#{siglum}" })
  end
end
