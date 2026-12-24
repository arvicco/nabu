# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# ERAB adapter tests: the Estonian runosong database of the Estonian
# Folklore Archives from github.com/rahvaluule/erab. The repository states
# no licence, so the sample bytes live in the gitignored
# local/fixtures/erab/ (its README records the recipe) and every
# data-bearing case SKIPs when they are absent; public clones pass without
# the bytes.
class ErabTest < Minitest::Test
  include AdapterConformance

  SLUG = "erab"
  ADAPTER = Nabu::Adapters::Erab
  ROOT = Nabu::TestSupport.local_fixtures(SLUG)
  FIXTURES = File.join(ROOT, "canonical")
  URN = "urn:nabu:erab:"

  URNS = %w[
    ekla199005001012 ekla199005001015 eksc00020000 eksc02270001 eksc02290000
    hasp00610002 hgrq04590001 hwIV00040000 vk0200070000
  ].map { |nro| "#{URN}#{nro}" }.freeze

  def conformance_adapter = ADAPTER.new
  def conformance_expected_source_id = SLUG

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def adapter
    @adapter ||= ADAPTER.new
  end

  def document(nro)
    ref = adapter.discover(conformance_workdir).find { |r| r.id == "#{URN}#{nro}" }
    refute_nil ref, "no ref for #{nro}"
    adapter.parse(ref)
  end

  def require_fixtures!
    skip "restricted fixture absent: #{ROOT}" unless Nabu::TestSupport.local_fixtures?(SLUG)
  end

  # --- manifest (runs everywhere, no bytes) --------------------------------------

  def test_manifest_records_the_unstated_licence_and_credits_the_archive
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_match(/state no terms/, manifest.license)
    assert_equal "https://github.com/rahvaluule/erab", manifest.upstream_url
    assert_equal "runosong-xml", manifest.parser_family
    assert_includes manifest.credit, "Eesti Rahvaluule Arhiiv"
  end

  # The 19 item ids of irregular form in the archive's files (read from the
  # held tree 2026-12-24): joined items ("e0001422406-7"), a dot, comma or
  # space inside the number, a trailing "?". Each is taken, keyed by the id
  # with every other character run turned to "_" (a trailing one dropped).
  def test_irregular_item_ids_are_taken_under_a_urn_safe_key
    {
      "e0001422406-7" => "e0001422406-7", "era2166.00510027" => "era2166.00510027",
      "era217214-90004" => "era217214-90004", "estk0803512, 4" => "estk0803512_4",
      "estk0903740 25" => "estk0903740_25", "estk10031349 B" => "estk10031349_B",
      "estk100355000?" => "estk100355000", "estk 803540005" => "estk_803540005"
    }.each do |nro, key|
      assert ADAPTER.taken_id?(nro), "#{nro.inspect} is an item id the adapter takes"
      assert_equal key, ADAPTER.document_key(nro)
    end
  end

  def test_regular_ids_keep_their_key_and_junk_is_still_unrecognized
    assert_equal "eksc02270001", ADAPTER.document_key("eksc02270001")
    assert ADAPTER.taken_id?("eksc02270001")
    ["", "0123", "eksc/0227", "<b>"].each { |nro| refute ADAPTER.taken_id?(nro), nro.inspect }
  end

  def test_registry_resolves_erab_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "erab is wired since its verified first sync (2026-12-24)"
  end

  # --- discover ------------------------------------------------------------------

  def test_discover_takes_the_original_orthography_items
    refs = adapter.discover(conformance_workdir).to_a
    assert_equal URNS, refs.map(&:id)
    assert(refs.all? { |ref| ref.path.include?("/xml_koll/") })
    skips = adapter.discovery_skips(conformance_workdir)
    assert_equal [0, 0], [skips.skipped_by_rule, skips.unrecognized]
  end

  # --- parse ---------------------------------------------------------------------

  def test_the_original_is_the_text_and_the_normalized_line_rides_beside_it
    doc = document("eksc02270001")
    assert_equal "et", doc.language
    assert_equal "EKS c 227 (1): Lauliku vaev", doc.title
    assert_equal 6, doc.size
    line = doc.passages[3]
    assert_equal "Kui on rehe peksijalle,", line.text
    assert_equal "Kui on rehepeksijalle,", line.annotations["normalized"]
    assert doc.metadata["normalized"]
    assert_equal ["Maarja-Magdaleena"], doc.metadata["parishes"]
    assert_equal ["Tartumaa"], doc.metadata["counties"]
    assert_equal({ "not_before" => 1913, "not_after" => 1913, "raw" => "1913" }, doc.metadata["date"])
    assert_equal ["Laulud laulust (Laulust ja laulikust)"], doc.metadata["song_class"]
    assert_equal ["regilaul"], doc.metadata["genre"], "an empty ZANR is the database's default class"
  end

  def test_unaligned_renderings_keep_the_original_only
    doc = document("hasp00610002")
    refute doc.metadata["normalized"], "the normalization writes out the 'etc bis' repeat"
    assert(doc.passages.none? { |passage| passage.annotations.key?("normalized") })
    called = doc.passages.find { |passage| passage.annotations["notes"] }
    assert_equal "Panin pea kivi -*-", called.text
    assert_match(/\A\*1 Tundub/, called.annotations["notes"].first)
    assert_equal "editorial", doc.passages[4].annotations["kind"]
  end

  def test_south_estonian_places_read_vro
    assert_equal "vro", document("eksc02290000").language, "Halliste, a Mulgi parish"
    assert_equal "vro", document("hgrq04590001").language, "Räpina, Võrumaa"
    assert_equal "vro", document("hwIV00040000").language, "Setumaa or Võrumaa"
    assert_equal "et", document("eksc00020000").language, "Kihelkonna, Saaremaa"
    assert_equal "et", document("vk0200070000").language, "no place tied"
  end

  def test_headings_pages_and_bare_lines
    doc = document("ekla199005001015")
    assert_equal "caption", doc.passages.first.annotations["kind"]
    assert_equal "Pulma laulud:", doc.passages.first.text
    assert(doc.passages.any? { |passage| passage.annotations["page"] })
    setu = document("hwIV00040000")
    assert_includes setu.passages.map(&:text), "Tere tatt vaglakott", "a line standing bare in TEXT"
    assert_equal ["varia"], setu.metadata["genre"]
    assert_equal({ "not_before" => 1872, "not_after" => 1872, "raw" => "1872-1873" }, setu.metadata["date"])
  end

  def test_a_zero_year_mints_no_date
    refute document("ekla199005001012").metadata.key?("date")
  end

  def test_prose_records_keep_their_genre
    doc = document("vk0200070000")
    assert_equal ["andmed"], doc.metadata["genre"]
    assert_equal(["prose"], doc.passages.map { |passage| passage.annotations["kind"] })
  end

  # --- fetch (local git only, no network) ------------------------------------------

  def test_fetch_clones_and_discovers
    require_fixtures!
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      FileUtils.mkdir_p(upstream)
      FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), upstream)
      git(upstream, "init", "-q")
      git(upstream, "add", ".")
      git(upstream, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
      local = ADAPTER.new
      local.define_singleton_method(:repo_url) { upstream }
      workdir = File.join(root, "work")
      assert_instance_of Nabu::FetchReport, local.fetch(workdir)
      assert_equal URNS, local.discover(workdir).map(&:id)
    end
  end

  private

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
