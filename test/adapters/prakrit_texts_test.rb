# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# prakrit-texts (P118-3): the Prakrit Digital Texts Project's TEI tree
# (github.com/aso2101/prakrit_texts) composing the `ollett-tei` family.
# Fixtures (test/fixtures/prakrit-texts/README.md): four trimmed licensed
# files, one trimmed template-comment Āgama (no in-file grant — admitted
# under the README's own statement), the
# trimmed SARIT Sētubandha (excluded — a declared overlap), and, outside
# tei/, the trimmed not-well-formed ācāraniryukti (the quarantine case).
class PrakritTextsTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("prakrit-texts")

  AYARA = "urn:nabu:prakrit-texts:Agam_01_Angsuttam_01_Moolam_Aayaro_003701-s1-2"
  NANDI = "urn:nabu:prakrit-texts:Agam_44_Chuliyaa_01_Moolam_Nandisuyam_003787-s1-3"
  DESINAMAMALA = "urn:nabu:prakrit-texts:DēNāMā-1-2"
  GAUDAVAHO = "urn:nabu:prakrit-texts:GaüḍVa-1-3"
  TARA = "urn:nabu:prakrit-texts:Tārā-1-3"

  STATEMENT = "Prakrit Digital Texts Project. Distributed under a Creative Commons " \
              "Attribution-ShareAlike 4.0 license."
  README_STATEMENT = "Repository README: \"All of the TEI files include a license. In most, if not all, " \
                     "cases, the text is distributed under a Creative Commons Attribution-ShareAlike 4.0 " \
                     "License.\" (the file specifies no licence of its own)"

  def conformance_adapter
    Nabu::Adapters::PrakritTexts.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "prakrit-texts"
  end

  def test_manifest
    manifest = Nabu::Adapters::PrakritTexts.manifest
    assert_equal "prakrit-texts", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_equal "ollett-tei", manifest.parser_family
    assert_equal "https://github.com/aso2101/prakrit_texts", manifest.upstream_url
    assert_includes manifest.license, STATEMENT
  end

  def test_discover_admits_every_file_but_the_declared_overlap
    assert_equal [AYARA, NANDI, DESINAMAMALA, GAUDAVAHO, TARA], conformance_adapter.discover(FIXTURES).map(&:id)
  end

  def test_the_declared_overlap_is_censused_with_its_reason_never_silent
    skips = conformance_adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_predicate skips, :clean?
    assert_match(%r{\Atei/Pravarasēna/Sētu\.xml: .*urn:nabu:sarit:pravarasena-setubandha}, skips.notes.first)
  end

  # The nine Śvētāmbara Āgama files carry only the upstream template
  # comment in <availability> ("add whatever license you like"); the
  # repository README's own statement governs them at face value (the
  # kannada-texts fallback): "In most, if not all, cases, the text is
  # distributed under a Creative Commons Attribution-ShareAlike 4.0
  # License."
  def test_a_grantless_file_takes_the_readme_statement
    doc = conformance_adapter.parse(conformance_adapter.discover(FIXTURES).find { |ref| ref.id == AYARA })
    assert_equal "CC BY-SA 4.0", doc.metadata["license"]
    assert_equal "https://creativecommons.org/licenses/by-sa/4.0/", doc.metadata["license_url"]
    assert_equal README_STATEMENT, doc.metadata["license_statement"]
    assert_equal "pka-Latn", doc.language
  end

  def test_not_well_formed_upstream_file_quarantines
    path = File.join(FIXTURES, "quarantine", "ācāraniryukti-1-66.xml")
    ref = Nabu::DocumentRef.new(source_id: "prakrit-texts", id: "urn:nabu:prakrit-texts:ācāraniryukti",
                                path: path, metadata: {})
    assert_raises(Nabu::ParseError) { conformance_adapter.parse(ref) }
  end

  def test_every_admitted_file_carries_its_grant_verbatim
    adapter = conformance_adapter
    adapter.discover(FIXTURES).each do |ref|
      doc = adapter.parse(ref)
      assert_equal(ref.id == AYARA ? README_STATEMENT : STATEMENT, doc.metadata["license_statement"], ref.id)
      assert_equal "CC BY-SA 4.0", doc.metadata["license"]
      assert_nil doc.metadata["date"], "no composition date is minted for Prakrit works"
    end
  end

  def test_languages_census
    adapter = conformance_adapter
    langs = adapter.discover(FIXTURES).to_h { |ref| [ref.id, adapter.parse(ref).language] }
    assert_equal({ AYARA => "pka-Latn", NANDI => "pka-Latn", DESINAMAMALA => "pra-Latn",
                   GAUDAVAHO => "pra-Latn", TARA => "pra-Latn" },
                 langs)
  end

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "prakrit-texts", name: "Prakrit Texts",
                                        adapter_class: "Nabu::Adapters::PrakritTexts", license_class: "attribution")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                                full: true)
    assert_equal 5, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    revisions = catalog[:documents].select_hash(:urn, :revision)
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  def test_fetch_sparse_clones_only_the_tei_cone_and_readme
    Dir.mktmpdir("nabu-prakrit-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.mkdir_p(upstream)
      FileUtils.cp_r(File.join(FIXTURES, "tei"), upstream)
      File.write(File.join(upstream, "README.md"), "# Prakrit Digital Text Project (PDTP)\n")
      FileUtils.mkdir_p(File.join(upstream, "txt"))
      File.write(File.join(upstream, "txt", "GāSa.txt"), "generated, outside the cone")
      Nabu::Shell.run("git", "init", "-q", upstream)
      Nabu::Shell.run("git", "-C", upstream, "add", ".")
      Nabu::Shell.run("git", "-C", upstream, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")

      adapter = conformance_adapter
      adapter.define_singleton_method(:repo_url) { upstream }
      work = File.join(root, "canonical")
      adapter.fetch(work)
      assert File.file?(File.join(work, "README.md"))
      refute File.exist?(File.join(work, "txt")), "generated txt/ never materializes"
      assert_equal 5, adapter.discover(work).count
      assert_equal 1, adapter.discovery_skips(work).skipped_by_rule
    end
  end

  def test_registered_and_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["prakrit-texts"]
    refute_nil entry
    assert_equal Nabu::Adapters::PrakritTexts, entry.adapter_class
    assert entry.wired, "flipped wired after the verified 2026-10-11 first sync (counts in sources.yml)"
  end
end
