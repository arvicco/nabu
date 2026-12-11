# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The Digital Sanskrit Buddhist Canon (University of the West) from the
# Intellexus meta-repository's TEI conversion. Its usage policy forbids
# reproduction without permission, so the fixture bytes live under the
# gitignored local/fixtures/dsbc/ and every data-bearing case SKIPs when
# they are absent (the niupepa mold); public clones pass without the bytes.
#
# Fixture ground truth (retrieved 2026-12-11, local/fixtures/dsbc/README.md):
# canonical/ mirrors the sparse fetch — corpus/dsbc/ holds four accepted
# texts (Daśabhūmikasūtra ch. 1 opening + ch. 11 whole, Yuktiṣaṣṭikā
# stanzas 1–7, the Caṇḍamahāroṣaṇatantra's print-line opening,
# Yogācārabhūmi's first blocks) and three rejected-grain specimens (the
# text-less Jñānaprasthāna record, the modern Nālandādahana drama, the
# Mahāyānasaṃgraha restoration); metadata/dsbc.csv carries their seven rows.
class DsbcTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  SLUG = "dsbc"
  ADAPTER = Nabu::Adapters::Dsbc
  ROOT = Nabu::TestSupport.local_fixtures(SLUG)
  FIXTURES = File.join(ROOT, "canonical")
  URN = "urn:nabu:dsbc:"

  def conformance_adapter = ADAPTER.new
  def conformance_expected_source_id = SLUG

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def adapter = ADAPTER.new

  def document(number)
    ref = adapter.discover(conformance_workdir).find { |r| r.id == "#{URN}#{number}" }
    refute_nil ref, "no ref for book #{number}"
    adapter.parse(ref)
  end

  def passage(doc, urn_suffix)
    doc.find { |p| p.urn == "#{doc.urn}:#{urn_suffix}" } || flunk("no passage #{doc.urn}:#{urn_suffix}")
  end

  # --- manifest + declarations (run everywhere, no bytes) ----------------------

  def test_manifest_is_noncommercial_and_credits_the_canon
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/strictly for noncommercial educational and research purposes/, manifest.license)
    assert_match(/Reproduction of DSBC contents without permission is prohibited/, manifest.license)
    assert_match(/public domain/i, manifest.license, "the underlying texts are pre-modern")
    assert_includes manifest.credit, "Digital Sanskrit Buddhist Canon"
    assert_includes manifest.credit, "University of the West"
    assert_includes manifest.credit, "Intellexus"
    assert_equal "https://github.com/con-jo-ry/ilx_skt", manifest.upstream_url
  end

  def test_the_fetch_is_a_sparse_cone_of_the_dsbc_collection_only
    assert_equal ["corpus/dsbc", "metadata/dsbc.csv", "readme.md"], ADAPTER::SPARSE_PATHS,
                 "the meta-repository is 662 MB; the DSBC cone is 35 MB of TEI plus its catalogue"
  end

  def test_modern_works_are_named_with_their_evidence
    modern = ADAPTER::MODERN_WORKS
    assert_equal 27, modern.size, "12 modern compositions + 15 modern translations or restorations"
    assert_match(/dance-drama/, modern.fetch("book_272"))
    assert_match(/restor/i, modern.fetch("book_867"))
    assert(modern.values.all? { |reason| reason.length > 20 }, "every exclusion carries its evidence")
  end

  # --- discover --------------------------------------------------------------------

  def test_discover_yields_the_texts_by_catalogue_number
    refs = adapter.discover(conformance_workdir).to_a
    assert_equal %w[255 341 39 762].map { |n| "#{URN}#{n}" }, refs.map(&:id)
    assert(refs.all? { |r| r.source_id == SLUG })
  end

  def test_discover_skips_the_textless_record_and_modern_works_by_rule
    skips = adapter.discovery_skips(conformance_workdir)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.include?("book_102") && n.include?("text-less") })
    assert(skips.notes.any? { |n| n.include?("book_272") && n.include?("modern work") })
    assert(skips.notes.any? { |n| n.include?("book_867") && n.include?("modern work") })
  end

  def test_a_file_without_a_catalogue_number_is_unrecognized_loudly
    staged do |dir|
      File.write(File.join(dir, "corpus", "dsbc", "stray.xml"), "<TEI><teiHeader/><text><body/></text></TEI>")
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert(skips.notes.any? { |n| n.include?("stray.xml") })
      refute(adapter.discover(dir).any? { |r| r.path.end_with?("stray.xml") })
    end
  end

  def test_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty adapter.discover(dir).to_a
      assert_equal 0, adapter.discovery_skips(dir).skipped_by_rule
    end
  end

  # --- parse: the three layouts --------------------------------------------------

  def test_blank_line_blocks_are_passages_and_half_verses_pair_into_one_verse
    doc = document(39)
    assert_equal "san-Latn", doc.language
    assert_equal "Daśabhūmikasūtra", doc.title
    assert_equal "|| Daśabhūmikasūtram ||", passage(doc, "1.1").text
    assert_equal "1 pramuditā nāma prathamā bhūmiḥ |", passage(doc, "1.2").text
    assert passage(doc, "1.3").text.start_with?("evaṃ mayā śrutam | ekasmin samaye bhagavān")
    assert_equal "1 pramuditā nāma prathamā bhūmiḥ", passage(doc, "1.3").annotations["section"]
    verse = doc.find { |p| p.text.start_with?("kimarthaṃ śuddhasaṃkalpa") } || flunk("no gāthā 1")
    assert_equal "kimarthaṃ śuddhasaṃkalpasmṛtijñānaguṇānvita | samudīryottamā bhūmīrna prakāśayase vibho || 1 ||",
                 verse.text, "the two half-verses, split by a blank line upstream, are one verse"
    last = doc.select { |p| p.urn.include?(":39:1.") }.last
    assert_equal "nirīkṣamāṇā anyonyaṃ sthitāḥ sarve sagauravāḥ | " \
                 "kṣaudraṃ hyaneḍakaṃ yadvatkāṅkṣanti tvamṛtopamam || 5 ||", last.text
  end

  def test_a_prose_paragraph_ending_in_a_single_danda_is_never_paired
    doc = document(39)
    para = doc.find { |p| p.text.start_with?("sarvakuśalamūlasaṃgrahaṇāya") } || flunk("no paragraph")
    assert para.text.end_with?("suvicitavicayamahāprajñālokakauśalyāya |"), "a long paragraph stays its own passage"
  end

  def test_an_overlong_line_splits_at_danda_boundaries
    doc = document(39)
    # The trim keeps chapter 11 as the file's second div: div ordinals are
    # positional, so the fixture urns read :2.k (the full file mints :11.k).
    chapter = doc.select { |p| p.urn.start_with?("#{doc.urn}:2.") }
    assert_operator chapter.size, :>=, 4, "the 10,094-character chapter is one upstream line"
    assert_equal "11 parīndanāparivartaḥ", chapter.first.annotations["section"]
    assert(chapter.all? { |p| p.text.length <= 2500 })
    assert(chapter.all? { |p| p.annotations["split"] == "long-line" })
    assert chapter.first.text.start_with?("11 parīndanāparivartaḥ | imāstāḥ khalu punarbho jinaputrā")
    raw = File.read(File.join(FIXTURES, "corpus", "dsbc", "daśabhūmikasūtra_book_39.xml"))
    whole = Nokogiri::XML(raw).remove_namespaces!.xpath("//body/div")[1].at_xpath("p").text
    assert_equal Nabu::Normalize.nfc(whole.gsub(/\s+/, " ").strip), chapter.map(&:text).join(" "),
                 "the pieces rejoin to the line — nothing dropped, nothing reordered"
  end

  def test_a_stanza_block_with_internal_line_breaks_stays_one_passage
    doc = document(255)
    assert_equal "yuktiṣaṣṭikārikā", passage(doc, "1.1").text
    assert_equal "atha yuktiṣaṣṭikārikā nāma mañjuśrikumārabhutāya namaḥ", passage(doc, "1.2").text
    assert_equal "bhāvābhāvavyatikrāntā matiryeṣāmanāśritā | tairgambhīro niralambaḥ pratyayārthaḥ pratīyate ||1",
                 passage(doc, "1.4").text
    assert_equal 10, doc.count, "title, invocation, the namaskāra stanza, stanzas 1–7"
  end

  def test_print_line_layout_takes_lines_and_page_marks_ride_as_annotations
    doc = document(762)
    assert_equal "Caṇḍamahāroṣaṇa tantra", passage(doc, "1.1").text
    assert_equal "oṃ namaḥ śrīcaṇḍamahāroṣaṇāya||", passage(doc, "1.2").text
    refute(doc.any? { |p| p.text.match?(/\A\(\s*\d+\s*\)\z/) }, "a page mark is never a passage")
    before = doc.find { |p| p.text == "samādhi samāpadyedam udājahāra|" && !p.annotations.key?("page") }
    refute_nil before, "lines before the first page mark carry no page"
    after = doc.find { |p| p.text == "śūnyatākaruṇābhinnā divyakāmasukhasthitā|" } || flunk("no line after the mark")
    assert_equal "1", after.annotations["page"]
  end

  def test_unnumbered_pada_blocks_are_not_paired
    doc = document(341)
    assert_equal "pañcavijñānasaṃyuktā manobhūmistridhāparā |", passage(doc, "1.3").text
    assert_equal "savitarkavicārābhyāṃ samādhisahitā na vā ||", passage(doc, "1.4").text
  end

  # --- parse: the header and catalogue metadata ------------------------------------

  def test_header_metadata_is_mined
    meta = document(341).metadata
    assert_equal "Asaṅga", meta["author"]
    assert_equal "P6117", meta["author_ref"]
    assert_equal ["toh4035"], meta["toh"]
    assert_equal ["T30n1579"], meta["cbeta"]
    assert_equal "https://www.dsbcproject.org/canon-text/book/341", meta["dsbc_url"]
    assert_equal "https://archive.org/search.php?query=Yog%C4%81c%C4%81rabh%C5%ABmi", meta["source_scan"]
    assert_equal "book_341", meta["dsbc_catalog"]
    refute meta.key?("gretil_witness")
  end

  def test_the_gretil_witness_rides_from_the_catalogue
    meta = document(39).metadata
    assert_equal "urn:nabu:gretil:sa_dazabhUmikasUtra", meta["gretil_witness"]
    assert_equal false, meta["best_text"], "the catalogue ranks the GRETIL witness above this one"
    assert_equal "DSBC Staff", meta["input_personnel"]
  end

  def test_empty_credit_fields_are_absent_never_blank
    meta = document(255).metadata
    refute meta.key?("author")
    refute(meta.values.any? { |v| v == "" })
  end

  # --- store -------------------------------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "DSBC", adapter_class: "Nabu::Adapters::Dsbc",
                                        license_class: "nc")
    first = Nabu::Store::Loader.new(db: catalog, source: source)
                               .load_from(adapter, workdir: conformance_workdir, full: true)
    assert_equal 4, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    revisions = catalog[:documents].select_hash(:urn, :revision)
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: conformance_workdir, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  # --- fetch (a local git repo, no network) --------------------------------------------

  def test_fetch_sparse_clones_only_the_dsbc_cone
    require_fixtures!
    Dir.mktmpdir("nabu-dsbc-fetch") do |root|
      upstream = File.join(root, "upstream")
      build_upstream_repo(upstream)
      work = File.join(root, "canonical")
      dsbc = adapter
      dsbc.define_singleton_method(:repo_url) { upstream }
      report = dsbc.fetch(work)
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert File.file?(File.join(work, "metadata", "dsbc.csv"))
      assert File.file?(File.join(work, "readme.md"))
      refute File.exist?(File.join(work, "corpus", "gretil_sa")), "other collections stay outside the cone"
      refute File.exist?(File.join(work, "metadata", "gretil_sa.csv"))
      assert_equal 4, dsbc.discover(work).count
    end
  end

  # --- registry ------------------------------------------------------------------------

  def test_registry_resolves_dsbc_live
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert_equal "manual", entry.sync_policy
    assert entry.wired, "live since the verified first sync of 2026-12-11"
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (the usage policy forbids reproduction — " \
         "bytes live in local/fixtures/, never in git)"
  end

  def staged
    require_fixtures!
    Dir.mktmpdir("nabu-dsbc") do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  def build_upstream_repo(upstream)
    FileUtils.mkdir_p(upstream)
    FileUtils.cp_r(File.join(FIXTURES, "."), upstream)
    File.write(File.join(upstream, "readme.md"), "meta-repository note (in the cone)")
    FileUtils.mkdir_p(File.join(upstream, "corpus", "gretil_sa"))
    File.write(File.join(upstream, "corpus", "gretil_sa", "sa_x.xml"), "<TEI/>")
    File.write(File.join(upstream, "metadata", "gretil_sa.csv"), "file\n")
    git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
    Nabu::Shell.run("git", "init", "-q", upstream)
    git.call("add", ".")
    git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-m", "seed")
  end
end
