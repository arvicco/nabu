# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# The PTS Pāli-English Dictionary shelf — the dictionary-shelf mirror of
# AdapterConformance (the Bailly/DPD stance): manifest and licence class,
# discover (nothing before a fetch), the rows skipped by rule, discover→parse
# round-trip, id uniqueness/stability, NFC, the DictionaryLoader idempotency
# contract, and the pinned zip fetch (WebMock only). Fixture: 16 real rows of
# the roman tab file (see test/fixtures/pts-ped/README.md).
class PtsPedTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("pts-ped")
  ADAPTER = Nabu::Adapters::PtsPed
  ENTRY_IDS = %w[a aṃsa aṃsi akka ati-ambila ābandhati āraddha āluḷa kasāya nibbāna bhikkhu vāseti1 vāseti].freeze

  def document
    @document ||= begin
      adapter = ADAPTER.new
      adapter.parse(adapter.discover(FIXTURES).first)
    end
  end

  def entry(id) = document.entries.find { |e| e.entry_id == id }

  def test_manifest_identifies_the_shelf_as_non_commercial
    manifest = ADAPTER.manifest
    assert_equal "pts-ped", manifest.id
    assert_equal "nc", manifest.license_class
    assert_includes manifest.license, "Corrected reprint © The Pali Text Society / Commercial Rights Reserved / " \
                                      "Creative Commons Licence by-nc/3.0/"
    assert_equal "https://github.com/vpnry/ptsped", manifest.upstream_url
    assert_includes manifest.credit, "Buddhadust"
    assert_equal :dictionary, ADAPTER.content_kind
  end

  def test_the_licence_quote_is_the_files_own_wording
    licence = File.read(File.join(FIXTURES, "PTSPED-2021"), encoding: "UTF-8").lines.first
    assert licence.start_with?("000License\t")
    assert_includes licence, "Corrected reprint © The Pali Text Society<br><br>Commercial Rights Reserved<br><br>" \
                             "Creative Commons Licence by-nc/3.0/"
  end

  def test_discover_yields_the_one_dictionary_and_nothing_before_a_fetch
    refs = ADAPTER.new.discover(FIXTURES).to_a
    assert_equal ["pts-ped:PTSPED-2021"], refs.map(&:id)
    assert_equal "pts-ped", refs.first.metadata["dictionary"]
    Dir.mktmpdir { |empty| assert_empty ADAPTER.new.discover(empty).to_a }
  end

  def test_front_matter_and_the_converters_twins_skip_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule
    assert_includes skips.notes, "PTSPED-2021 row 000License: skipped by rule — front matter, not a headword"
    assert_includes skips.notes, "PTSPED-2021 row 002info: skipped by rule — front matter, not a headword"
    assert_includes skips.notes, "PTSPED-2021 row atiambila: skipped by rule — the converter's hyphenless twin"
    Dir.mktmpdir { |empty| assert_equal 0, ADAPTER.new.discovery_skips(empty).skipped_by_rule }
  end

  def test_parse_yields_every_headword_row_in_file_order
    assert_equal "pts-ped", document.slug
    assert_equal "pli", document.language
    assert_equal ENTRY_IDS, document.entries.map(&:entry_id)
  end

  def test_amsa_reads_with_its_first_sense_and_folds_for_define
    amsa = entry("aṃsa")
    assert_equal "aṃsa", amsa.headword
    assert_equal Nabu::Normalize.search_form("aṃsa", language: "pli"), amsa.headword_folded
    assert_equal "the shoulder", amsa.gloss
    assert amsa.body.start_with?("Aṃsa1 [Vedic aṃsa; cf. Greek ὦμοϛ, Latin umerus, Goth ams, Arm. us]\n(a) the " \
                                 "shoulder A V 110; Snp 609."), amsa.body
    refute_match(/<|&[a-z]+;/, amsa.body)
  end

  def test_the_gloss_skips_part_of_speech_etymology_variants_and_citations
    assert_equal "too sour", entry("ati-ambila").gloss
    assert_equal "begun, started, bent on, undertaking, holding on to, resolved, firm", entry("āraddha").gloss
    assert_equal "a kind of paste or gum used in colouring walls", entry("kasāya").gloss
    assert_equal "an almsman, a mendicant, a Buddhist monk or priest, a bhikkhu", entry("bhikkhu").gloss
    assert_equal "name of a plant: Calotropis Gigantea, swallowwort", entry("akka").gloss
    assert_equal "causative of vasati", entry("vāseti1").gloss
    assert_nil entry("nibbāna").gloss, "the article opens on its etymology section"
  end

  # A note that opens with "(" and never closes with ")": upstream closes
  # the etymology with "]" (ābandhati), or nests a bracket inside the note
  # and leaves the parenthesis open (āluḷa). The gloss is the meaning after
  # the note, never the note cut open.
  def test_a_note_upstream_never_closes_is_not_the_gloss
    assert_equal "to bind to, tie, fasten on to, hold fast",
                 entry("ābandhati").gloss
    assert_equal "being in motion, confusion or agitation, disturbed, agitated", entry("āluḷa").gloss
    document.entries.each do |e|
      refute Nabu::Query::GlossMend.cut_note?(e.gloss), "#{e.entry_id}: #{e.gloss.inspect} opens a note it never closes"
    end
  end

  def test_a_homograph_digit_leaves_the_headword_and_stays_in_the_id
    first = entry("vāseti1")
    assert_equal "vāseti", first.headword
    assert_equal "vāseti1", first.key_raw
    assert_equal entry("vāseti").headword_folded, first.headword_folded
  end

  def test_homograph_articles_in_one_row_stay_one_entry
    assert_equal %w[A-1 A-2 A-3 A-4], entry("a").body.scan(/^A-\d/), "the print's four articles A-¹ … A-⁴"
  end

  def test_tabs_inside_the_article_stay_in_the_body
    assert_includes entry("āraddha").body, "Āraddha (adjective)"
  end

  def test_entry_ids_are_unique_and_stable_across_independent_passes
    snapshot = lambda do
      adapter = ADAPTER.new
      adapter.parse(adapter.discover(FIXTURES).first).map(&:entry_id)
    end
    first = snapshot.call
    assert_equal first.uniq, first
    assert_equal first, snapshot.call
  end

  def test_entry_output_is_nfc_and_non_empty
    raw = File.read(File.join(FIXTURES, "PTSPED-2021"), encoding: "UTF-8")
    refute raw.unicode_normalized?(:nfc), "the fixture carries upstream's non-NFC rows (a, aṃsi)"
    document.entries.each do |e|
      assert e.headword.unicode_normalized?(:nfc)
      assert e.body.unicode_normalized?(:nfc)
      refute_empty e.body
    end
  end

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "pts-ped", name: "pts-ped", adapter_class: ADAPTER.name,
                                        license: ADAPTER.manifest.license, license_class: "nc")
    load = lambda do
      Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(ADAPTER.new, workdir: FIXTURES)
    end
    load.call
    urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    load.call
    assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_equal 13, urns.size
  end

  # --- fetch (WebMock only, no network) --------------------------------------

  # The upstream zip's shape: the one tab file at the root.
  def zip_body
    @zip_body ||= Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(FIXTURES, "PTSPED-2021"), dir)
      zip = File.join(dir, "bundle.zip")
      Nabu::Shell.run("zip", "-q", zip, "PTSPED-2021", chdir: dir)
      File.binread(zip)
    end
  end

  def test_the_zip_url_names_the_pinned_commit
    assert_equal "https://raw.githubusercontent.com/vpnry/ptsped/a88ef8153a75f15c0ecc8d23c4a7348a33a53991/" \
                 "tabfiles/Tabfile_PTSPED-2021.zip", ADAPTER::ZIP_URL
    assert_match(/\A[0-9a-f]{64}\z/, ADAPTER::ZIP_SHA256)
  end

  def test_fetch_pins_the_zip_sha_and_unpacks_the_file
    body = zip_body
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      fetcher = ADAPTER.new(pin: Digest::SHA256.hexdigest(body))
      report = fetcher.fetch(workdir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert_equal ["pts-ped:PTSPED-2021"], fetcher.discover(workdir).map(&:id)
      assert_equal 13, fetcher.parse(fetcher.discover(workdir).first).size
    end
  end

  def test_fetch_refuses_a_body_that_misses_the_pin
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: zip_body)
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(workdir) }
      assert_match(/sha256/, error.message)
      refute File.exist?(File.join(workdir, "PTSPED-2021")), "a refused fetch leaves no tree"
    end
  end

  def test_registry_row_exists_wired_with_frozen_sync_policy
    row = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))["pts-ped"]
    refute_nil row
    assert_equal ADAPTER, row.adapter_class
    assert_equal "frozen", row.sync_policy
    assert row.wired, "wired after the verified first sync of 2026-12-13"
  end
end
