# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Bokselskap (bokselskap.no, Det norske språk- og litteraturselskap) under
# the research_private posture: the files are used by permission in a
# private research library, credited beside every passage, nothing
# republished — so the fixture bytes live under the gitignored
# local/fixtures/bokselskap/ and every data-bearing case SKIPs when they are
# absent (the niupepa mold); public clones pass without the bytes.
#
# Fixture ground truth (local/fixtures/bokselskap/README.md): canonical/
# is the source's tree — bokselskap-xml.zip (ten real files of the
# publisher's archive of 2026-12-15, Arne verbatim, the rest trimmed at
# element boundaries), catalog/ (the held catalogue and download page cut
# to the fixture's editions + one letter row), editions/ (the page route's
# held zips: arne, brand, haugtussa, kransen — superseded by the archive —
# and bylov, which the archive lacks; the EPUB twin and an online-reader
# page as rejected-grain specimens).
class BokselskapTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  SLUG = "bokselskap"
  ADAPTER = Nabu::Adapters::Bokselskap
  ROOT = Nabu::TestSupport.local_fixtures(SLUG)
  FIXTURES = File.join(ROOT, "canonical")
  URN = "urn:nabu:bokselskap:"
  BASE = "https://www.bokselskap.no"
  ARCHIVE_EDITIONS = %w[arne skabelsen brand varanger bjornsonsbrevveksling haugtussa kransen].freeze

  def conformance_adapter = ADAPTER.new
  def conformance_expected_source_id = SLUG

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def adapter = ADAPTER.new

  def document(slug, dir: conformance_workdir)
    ref = adapter.discover(dir).find { |r| r.id == "#{URN}#{slug}" }
    refute_nil ref, "no ref for #{slug}"
    adapter.parse(ref)
  end

  def passage(doc, text)
    doc.find { |p| p.text == text } || flunk("no passage reads #{text.inspect}")
  end

  # --- manifest + declarations (run everywhere, no bytes) ----------------------

  def test_manifest_is_research_private_and_records_the_grant_by_date_only
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_match(/nothing republished/i, manifest.license)
    assert_match(/credited beside every passage/i, manifest.license)
    assert_match(/XML files given for that use by email, 2026-12-15/, manifest.license)
    refute_match(/Wiger/i, manifest.license, "the grant's date and channel — never who granted it")
    assert_includes manifest.credit, "bokselskap.no"
    assert_includes manifest.credit, "Det norske språk- og litteraturselskap"
    assert_equal "bokselskap-tei", manifest.parser_family
  end

  # The page crawl is retired: no paced-crawl lane, no schedule — the rail
  # roster and the crawl start read nothing for this source any more.
  def test_the_crawl_is_retired
    assert_empty Nabu::PacedCrawl.schedules_of(ADAPTER)
    assert_nil Nabu::PacedCrawl.suspension(ADAPTER)
    refute ADAPTER.method_defined?(:paced_crawls)
    refute ADAPTER.method_defined?(:ensure_crawl_census!)
  end

  # A manual drop has no unattended upstream: the health probe sends
  # nothing to the publisher's site (the corpus-oudfries stance).
  def test_the_health_probe_sends_no_request
    assert_empty ADAPTER.upstream_repo_urls
    assert_equal :git, ADAPTER.remote_probe_strategy
    assert_empty ADAPTER.http_probe_targets
  end

  def test_the_manual_acquisition_card_names_the_archive_and_its_drop_path
    card = ADAPTER.manual_acquisition.instruction_card(drop_dir: "/x/incoming/bokselskap")
    assert_includes card, "/x/incoming/bokselskap/bokselskap-xml.zip"
    assert_match(/TEI files/, card)
    assert_equal File.expand_path("/lib/incoming/bokselskap"), ADAPTER.drop_dir("/lib/canonical/bokselskap")
  end

  def test_the_two_nidaros_liturgical_books_are_latin_every_other_edition_nor
    assert_equal "lat", ADAPTER.edition_language("missale")
    assert_equal "lat", ADAPTER.edition_language("breviarium")
    ARCHIVE_EDITIONS.each { |slug| assert_equal "nor", ADAPTER.edition_language(slug) }
  end

  # The shipped file table: 453 files to 448 slugs, four skipped.
  def test_the_file_table_links_the_archive_to_the_site_slugs
    table = Nabu::Adapters::BokselskapFiles.table
    assert_equal 453, table.editions.size
    assert_equal 448, table.slugs.size
    assert_equal 4, table.skipped.size
    assert_equal "arne", table.slug_for("BS_Bjornson_Arne_tekst.xml")
    assert_equal "skabelsen", table.slug_for("BS_Wergeland_Skabelsen_tekst.xml.xml"), "upstream's double suffix"
    assert_equal "peik", table.slug_for("BS_Ring_Peik_ tekst.xml"), "a name with a space, as named"
    assert_equal(%w[NSL_Kielland_Brev1.xml NSL_Kielland_Brev2.xml NSL_Kielland_Brev3.xml NSL_Kielland_Brev4.xml],
                 table.editions.select { |_, slug| slug == "brev18691906" }.keys.sort,
                 "an edition in four volumes")
    assert_match(/superseded/, table.skip_reason("BS_Wessel_Kierlighed_tekst.xml"))
    assert_nil table.slug_for("NSL_Fasting_UtvalgteDikt_kommentarer.xml")
  end

  def test_the_catalogue_slug_for_a_zip_is_exact_else_the_one_slug_extending_it
    entries = %w[arne koren1810hele kvinder kvinderbrev].to_h do |slug|
      [slug, ADAPTER::Entry.new(slug: slug, title: nil, author: nil, year: nil, genres: [], period: nil,
                                publisher: nil, series: nil)]
    end
    assert_equal "arne", ADAPTER.catalogue_entry_for("arne", entries).slug
    assert_equal "koren1810hele", ADAPTER.catalogue_entry_for("koren1810", entries).slug
    assert_nil ADAPTER.catalogue_entry_for("kvind", entries), "two candidates — no guess"
  end

  # --- census (the held pages) ----------------------------------------------------

  def test_the_held_download_page_and_catalogue_read_offline
    census = adapter.census(conformance_workdir)
    assert_equal %w[arne bjornsonsbrevveksling haugtussa brand varanger kransen skabelsen bylov],
                 census.downloads.map(&:slug)
    assert_equal 1, census.letters, "a single letter row — the rejected grain"
    arne = census.entries.fetch("arne")
    assert_equal ["Arne", "Bjørnstjerne Bjørnson", 1859, ["Romaner"], "Nasjonalromantikk", "bokselskap.no"],
                 [arne.title, arne.author, arne.year, arne.genres, arne.period, arne.publisher]
  end

  # --- discover --------------------------------------------------------------------

  def test_discover_takes_the_archive_editions_then_the_page_zips_it_lacks
    refs = adapter.discover(conformance_workdir).to_a
    assert_equal(ARCHIVE_EDITIONS + %w[bylov], refs.map { |r| r.id.delete_prefix(URN) })
    letters = refs.find { |r| r.id == "#{URN}bjornsonsbrevveksling" }
    assert_equal %w[NSL_Bjornson_Danske_brev1.xml NSL_Bjornson_Danske_brev2.xml], letters.metadata["files"]
    assert_equal "publisher-xml", letters.metadata["route"]
    assert_equal "page", refs.last.metadata["route"]
  end

  def test_skips_by_rule_account_for_every_other_file
    skips = adapter.discovery_skips(conformance_workdir)
    assert_equal 8, skips.skipped_by_rule,
                 "2 archive members (a superseded transcription, a commentary volume) + 4 superseded page " \
                 "zips + the EPUB twin + the online-reader page"
    assert_equal 0, skips.unrecognized
    %w[BS_Wessel_Kierlighed_tekst.xml NSL_Fasting_UtvalgteDikt_kommentarer.xml editions/arne.zip
       editions/arne.epub editions/arne-tittelside.html].each do |name|
      assert(skips.notes.any? { |n| n.include?(name) && n.include?("skipped by rule") }, name)
    end
  end

  def test_an_archive_member_the_table_does_not_name_is_unrecognized_loudly
    staged do |dir|
      archive = File.join(dir, "bokselskap-xml.zip")
      member = Nabu::ZipReader.new(File.binread(archive)).then do |zip|
        entry = zip.entries.find { |e| e.name == "HIS_Ibsen_Brand_tekst.xml" }
        zip.extract(entry)
      end
      Dir.mktmpdir do |tmp|
        File.binwrite(File.join(tmp, "NSL_Unknown_tekst.xml"), member)
        Nabu::Shell.run("zip", "-q", "-j", archive, File.join(tmp, "NSL_Unknown_tekst.xml"))
      end
      File.write(File.join(dir, "notes.txt"), "x")
      skips = adapter.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert(skips.notes.any? { |n| n.include?("NSL_Unknown_tekst.xml") && n.include?("does not name") })
      assert(skips.notes.any? { |n| n.include?("notes.txt") })
      assert_equal 8, adapter.discover(dir).count, "an unnamed member mints nothing"
    end
  end

  def test_without_the_archive_the_held_page_zips_are_read
    staged do |dir|
      FileUtils.rm(File.join(dir, "bokselskap-xml.zip"))
      refs = adapter.discover(dir).to_a
      assert_equal(%w[arne brand bylov haugtussa kransen], refs.map { |r| r.id.delete_prefix(URN) })
      assert(refs.all? { |r| r.metadata["route"] == "page" })
    end
  end

  def test_an_empty_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty adapter.discover(dir).to_a
      assert_nil adapter.census(dir)
    end
  end

  # --- fetch: the manual drop --------------------------------------------------------

  def test_fetch_without_a_drop_prints_the_card
    Dir.mktmpdir do |root|
      work = File.join(root, "canonical", SLUG)
      error = assert_raises(Nabu::ManualDrop::AwaitingAcquisition) { adapter.fetch(work) }
      assert_includes error.message, File.join(root, "incoming", SLUG, "bokselskap-xml.zip")
    end
  end

  def test_fetch_moves_the_dropped_archive_in_and_a_redrop_is_a_no_op
    require_fixtures!
    Dir.mktmpdir do |root|
      work = File.join(root, "canonical", SLUG)
      drop = File.join(root, "incoming", SLUG)
      FileUtils.mkdir_p(drop)
      FileUtils.cp(File.join(FIXTURES, "bokselskap-xml.zip"), drop)
      first = adapter.fetch(work)
      assert File.file?(File.join(work, "bokselskap-xml.zip"))
      refute File.exist?(File.join(drop, "bokselskap-xml.zip")), "the drop is moved in"
      assert_match(/\A\h{64}\z/, first.sha)
      second = adapter.fetch(work)
      assert_equal first.sha, second.sha
      assert_match(/already up to date/, second.notes)
    end
  end

  def test_a_drop_that_is_no_archive_of_the_publisher_is_refused
    Dir.mktmpdir do |root|
      work = File.join(root, "canonical", SLUG)
      drop = File.join(root, "incoming", SLUG)
      FileUtils.mkdir_p(drop)
      File.write(File.join(drop, "bokselskap-xml.zip"), "<html>not a zip</html>")
      error = assert_raises(Nabu::FetchError) { adapter.fetch(work) }
      assert_match(/not a readable zip/, error.message)
      refute File.exist?(File.join(work, "bokselskap-xml.zip"))
    end
  end

  # --- parse: the archive route -------------------------------------------------------

  # Arne's 46 sibling editions were first held from pages: the document URN
  # is the same slug, and here every one of the page route's 636 passages
  # keeps its URN and text.
  def test_a_novel_keeps_the_page_routes_passage_urns
    doc = document("arne")
    assert_equal ["nor", "Arne", 636], [doc.language, doc.title, doc.size]
    first = doc.first
    assert_equal ["#{URN}arne:2.1", "Første kapitel.", { "division" => "Første kapitel.", "type" => "head" }],
                 [first.urn, first.text, first.annotations]
    assert doc.to_a[1].text.start_with?("DER var et dypt stup nede mellem to fjell;"),
           "division 1 is the contents list (it mints nothing); the text opens division 2"
    assert_equal(298, doc.count { |p| p.annotations["type"] == "verse" })
  end

  def test_the_novel_carries_the_catalogue_and_header_axes
    meta = document("arne").metadata
    assert_equal({ "not_before" => 1859, "not_after" => 1859, "raw" => "1859" }, meta["date"])
    assert_equal ["Bjørnstjerne Bjørnson", ["Romaner"], "Nasjonalromantikk", "bokselskap.no"],
                 meta.values_at("author", "genres", "period", "publisher")
    assert_equal "novel", meta["tei_text_type"]
    assert_equal "publisher-xml", meta["route"]
    assert_equal ["BS_Bjornson_Arne_tekst.xml"], meta["files"]
    assert_equal "#{BASE}/boker/arne", meta["source_url"]
    assert_match(/Samlede Digter-Verker, standardutg\. i 9 bind/, meta["edition_statement"])
    assert_match(/Gyldendal.*1919-1920/, meta["source_edition"])
  end

  def test_a_play_carries_speakers_stage_directions_and_its_cast
    doc = document("brand")
    stage = passage(doc, "(raaber efter Brand).")
    assert_equal "#{URN}brand:4.5", stage.urn, "the page route's URN"
    assert_equal({ "division" => "FØRSTE HANDLING.", "page" => "5", "speaker" => "Bonden", "type" => "stage" },
                 stage.annotations)
    line = passage(doc, "Hej, Fremmedkarl, far ej saa fort!")
    assert_equal %w[Bonden verse], line.annotations.values_at("speaker", "type")
    cast = doc.select { |p| p.annotations["type"] == "cast" }
    assert_equal [21, "Brand."], [cast.size, cast.first.text]
    assert_equal "Et dramatisk Digt", doc.metadata["subtitle"]
  end

  def test_verse_lines_are_passages_and_the_prologue_is_a_division
    doc = document("haugtussa")
    assert_equal "Til deg, du Hei og bleike Myr", doc.first.text
    assert_equal "#{URN}haugtussa:2.1", doc.first.urn, "the front's prologue, after the illustration"
    assert_equal(519, doc.count { |p| p.annotations["type"] == "verse" })
  end

  def test_a_critical_edition_drops_the_editors_matter_and_every_note
    doc = document("kransen")
    assert_equal 31, doc.size
    assert doc.metadata["apparatus"]
    assert_equal ["Forord", "En historisk litterær begivenhet", "Ordforklaringer", "Bibliografi"],
                 doc.metadata["editorial_divisions"], "the foreword and essay lack apparatus; commentary " \
                                                      "and bibliography are typed so"
    opening = doc.find { |p| p.text.start_with?("Ved skiftet") }
    assert_equal "#{URN}kransen:4.4", opening.urn
    assert opening.text.start_with?("Ved skiftet efter Ivar unge Gjesling paa Sundbu i aaret 1306 kom hans " \
                                    "jordegods i Sil til datteren Ragnfrid og hendes husbond Lavrans"),
           "the commentary notes are out of the text"
    refute(doc.any? { |p| p.text.include?("Omslag, 1. utgave") }, "an illustration's caption is no text")
  end

  def test_the_printed_page_is_where_the_passage_starts
    doc = document("kransen")
    pages = doc.select { |p| p.annotations["page"] }.map { |p| [p.text[0, 12], p.annotations["page"]] }
    assert_equal ["Ved skiftet ", "3"], pages.first
    assert_includes pages, ["Men da de fæ", "4"], "a page break inside the previous paragraph moves the page"
  end

  # Bjørnson's Danish correspondence: two volumes read as one edition (the
  # fixture's two files), the salute and the dateline their own passages,
  # dated by the letters' own typed dates (composition).
  def test_a_letter_edition_in_volumes_is_dated_by_its_letters
    doc = document("bjornsonsbrevveksling")
    assert_equal 71, doc.size
    assert_equal({ "not_before" => 1854, "not_after" => 1864, "class" => "composition",
                   "raw" => "5 dated letter(s), 1854–1864" }, doc.metadata["date"])
    assert_equal "Kjære Emmy!", doc.to_a[2].text
    assert_equal "#{URN}bjornsonsbrevveksling:7.1", passage(doc, "Til H. C. Andersen.").urn,
                 "the second volume continues the division count"
  end

  # Qvigstad's tales stand in Sámi and in Norwegian translation, division
  # by division (div xml:lang sme / nob).
  def test_a_sami_division_carries_sme
    doc = document("varanger")
    assert_equal "nor", doc.language
    sami = passage(doc, "1. VUORÂČÂS JÂ RIEVÂN.")
    assert_equal "sme", sami.language
    assert_equal "nor", passage(doc, "1. KRÅKEN OG REVEN.").language, "the bokmål translation keeps the edition's code"
    assert_equal({ "nor" => 12, "sme" => 6 }, doc.map(&:language).tally)
  end

  def test_a_double_suffixed_member_parses
    doc = document("skabelsen")
    assert_equal 35, doc.size
    assert_equal "[Dedikasjon]", doc.first.text
  end

  # --- parse: the page route ------------------------------------------------------------

  def test_an_edition_the_archive_lacks_is_still_read_from_its_page_zip
    doc = document("bylov")
    assert_equal "page", doc.metadata["route"]
    assert_equal 6, doc.size
    prologue = doc.find { |p| p.text.start_with?("MAGNUS meðr") }
    assert prologue.text.start_with?("MAGNUS meðr guðs mískun Norex konungr sun. hakonar/ konungs.")
    assert_equal ["INTRODUKSJON", "division 3"], doc.metadata["editorial_divisions"]
    assert_equal({ "not_before" => 1276, "not_after" => 1276, "raw" => "1276" }, doc.metadata["date"])
    assert_equal ["Kildetekster"], doc.metadata["genres"]
  end

  def test_a_damaged_page_zip_is_a_parse_error
    staged do |dir|
      File.write(File.join(dir, "editions", "bylov.zip"), "not a zip")
      assert_raises(Nabu::ParseError) { document("bylov", dir: dir) }
    end
  end

  # --- idempotency + registry ------------------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "Bokselskap", adapter_class: "Nabu::Adapters::Bokselskap",
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: catalog, source: source)
                               .load_from(adapter, workdir: conformance_workdir, full: true)
    assert_equal 8, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    assert_equal [8, 636 + 35 + 84 + 18 + 71 + 540 + 31 + 6], counts
    revisions = catalog[:documents].select_hash(:urn, :revision)
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: conformance_workdir, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  def test_registry_resolves_bokselskap_wired_grant_gated_and_manual
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-20"
    assert entry.grant_required?
    assert entry.index_deferred?, "~620k passages: the index runs once after the load"
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (the permission forbids republishing — bytes live in local/fixtures/, " \
         "never in git)"
  end

  # A scratch copy of the canonical fixture tree.
  def staged
    require_fixtures!
    Dir.mktmpdir("bokselskap-test") do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end
end
