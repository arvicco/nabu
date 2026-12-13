# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# THEOT (the Textual History of the Ethiopic Old Testament) under the
# research_private posture: no licence is stated upstream, so the
# transcriptions are held privately, credited, never republished — the
# fixture bytes live under the gitignored local/fixtures/theot/ and every
# data-bearing case SKIPs when they are absent (the bokselskap mold).
#
# Fixture ground truth (retrieved 2026-12-11, local/fixtures/theot/README.md):
# canonical/ mirrors the repository's docs/reports/ tree — five transcription
# DOCX verbatim (Obadiah in EMML 6686, versified; Song of Songs in EMML 2064,
# columns; Nahum in EMIP 949 draft 08, columns; Exodus in EMML 7865, pages;
# Psalm 151 in EMIP 99, versified), Proverbs in the New Ge'ez Bible (a
# Strict Open XML save, trimmed to its first 30 paragraphs plus the head of
# its second book, Proverbs II, the opening of its chapter 6 and its closing
# verses and colophon — the numbered layout), the rejected
# specimens (the byte-identical Obadiah copy under exo/, Nahum's superseded
# draft 05, a Ruth .doc) and the six matching book pages.
class TheotTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  SLUG = "theot"
  ADAPTER = Nabu::Adapters::Theot
  ROOT = Nabu::TestSupport.local_fixtures(SLUG)
  FIXTURES = File.join(ROOT, "canonical")
  URN = "urn:nabu:theot:"
  DOCS = %w[exo:emmll-7865 nam:emip-949 oba:emml-6686 pro:the-new-ge-ez-bible ps2:emip0099 sng:emml-2064].freeze

  def conformance_adapter = ADAPTER.new
  def conformance_expected_source_id = SLUG

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def document(id)
    ref = ADAPTER.new.discover(conformance_workdir).find { |r| r.id == "#{URN}#{id}" }
    refute_nil ref, "no ref for #{id}"
    ADAPTER.new.parse(ref)
  end

  def passage(doc, tail)
    doc.find { |p| p.urn == "#{doc.urn}:#{tail}" } || flunk("no passage #{tail} in #{doc.urn}")
  end

  # --- manifest + pure readings (run everywhere, no bytes) -----------------------

  def test_manifest_is_research_private_and_credits_theot
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_match(/No licence stated/, manifest.license)
    assert_match(/manuscripts are public domain/, manifest.license)
    assert_match(/nothing republished/, manifest.license)
    assert_includes manifest.credit, "Textual History of the Ethiopic Old Testament"
    assert_equal "https://github.com/theotweb/theot", manifest.upstream_url
  end

  def test_the_sparse_cone_takes_the_transcriptions_in_every_format_and_the_book_pages
    assert_equal ["docs/reports/**/*.docx", "docs/reports/**/*.doc", "docs/reports/**/*.rtf",
                  "docs/reports/**/book_*.html"], ADAPTER::SPARSE_PATHS
  end

  def test_file_names_yield_book_siglum_label_and_draft
    {
      "THEOT Obadiah in EMML 6686, draft 06.docx" => ["oba", "EMML 6686", nil, "6"],
      "THEOT Haggai in  UNES10.34Draft09.docx" => ["hag", "UNES10.34", nil, "9"],
      "THEOT Joel in EAP704-2-6_ darft 04.docx" => ["jol", "EAP704-2-6", nil, "4"],
      "THEOT Esther in EAP 704.1.5, draft-03.docx" => ["est", "EAP 704.1.5", nil, "3"],
      "THEOT Ecclesiastes in Vat, Cerulli 075, draft 08.docx" => ["ecc", "Vat, Cerulli 075", nil, "8"],
      "THEOT Proverbs in BNAbb35, Standardized, draft 09, versified.docx" => %w[pro BNAbb35 Standardized 9],
      "THEOT Song of Songs in EMIP 244 - Hebraist Edition, draft 07.docx" => ["sng", "EMIP 244", "Hebraist Edition",
                                                                              "7"],
      "THEOT Proverbs The New Ge'ez Bible, MTR, draft 05.docx" => ["pro", "The New Ge'ez Bible", "MTR", "5"],
      "THEOT Malachi Gunda Gunde G152 draft 05.docx" => ["mal", "Gunda Gunde G152", nil, "5"],
      "THEOT PsaLM 151 IES 74 draft 06.docx" => ["ps2", "IES 74", nil, "6"],
      "Psalms in IES 77 Draft 04.docx" => ["psa", "IES 77", nil, "4"],
      "THEOT DanielBel in EMML1768 Draft 10.docx" => ["bel", "EMML1768", nil, "10"],
      "THEOT Daniel in GG106, draft 7.docx" => ["dan", "GG106", nil, "7"],
      "THEOT Song of Azariah in  Vat263 Draft 14.docx" => ["s3y", "Vat263", nil, "14"],
      "THEOT Epistle of Jeremiah in GG183 Draft12.docx" => ["lje", "GG183", nil, "12"],
      "THEOT Jonah in Abb35.docx" => ["jon", "Abb35", nil, nil],
      "Exodus_in_EMMLL_7865_prepped_02.docx" => ["exo", "EMMLL 7865", nil, nil]
    }.each do |name, (code, siglum, label, draft)|
      parts = ADAPTER.name_parts(name)
      assert_equal [code, siglum, label, draft], [parts.book.code, parts.siglum, parts.label, parts.draft], name
    end
    assert_nil ADAPTER.name_parts("THEOT Tobit in EMML 1, draft 01.docx"), "no known book: no parts"
  end

  def test_one_codex_cited_many_ways_keys_alike
    [
      ["BNd'Abb35", "BN Abb 035", "Bibliothèque nationale Abbadie 35", "BNAb. 35", "Abb35"],
      ["BodAethd12Hunt625", "Hunt 625", "Bodleian Huntington 625", "BodHunt 625"],
      ["VatCer75", "Vat, Cerulli 075", "CerVat 75", "Cerulli075", "Vat Cerulli 75"],
      ["UNES10.04", "UNES 10.04", "UNES10.4", "UNESCO 10.04"],
      ["GG152", "Gunda Gunde G152", "Gunda Gunde 152"],
      ["EAP704/1/5", "EAP 704.1.5", "EAP704-1-5"],
      ["PrinceGarEth7", "Prince Gar Eth 7", "Princeton Garrett Ethiopic 7"],
      ["DaviesAxumZion", "DavAxumZion", "Davies Axum Church of Zion"],
      ["EMIP0099", "EMIP99", "EMIP 99"],
      ["CamAdd1570", "Cam1570", "Cambridge Add. 1570"]
    ].each do |names|
      keys = names.map { |name| ADAPTER.siglum_key(name) }.uniq
      assert_equal 1, keys.size, "#{names.inspect} → #{keys.inspect}"
    end
    refute_equal ADAPTER.siglum_key("EMML 36"), ADAPTER.siglum_key("EMML 6686")
    refute_equal ADAPTER.siglum_key("UNES 10.34"), ADAPTER.siglum_key("UNES 10.4")
  end

  def test_book_page_dates_read_as_signed_year_envelopes
    {
      "17th" => [1601, 1700], "l15th" => [1451, 1500], "e17th" => [1601, 1650],
      "15-16th" => [1401, 1600], "l17e18th" => [1651, 1750], "l18-e19th" => [1751, 1850],
      "1662" => [1662, 1662], "1588/9" => [1588, 1589], "1780-86" => [1780, 1786],
      "1682-1706" => [1682, 1706], "1930/1" => [1930, 1931], "15" => [1401, 1500]
    }.each do |raw, bounds|
      assert_equal({ "not_before" => bounds[0], "not_after" => bounds[1] }, ADAPTER.date_bounds(raw), raw)
    end
    assert_nil ADAPTER.date_bounds("C3-IV-3")
    assert_nil ADAPTER.date_bounds("late 17th / early 18th"), "prose dates are not guessed"
  end

  # --- discover --------------------------------------------------------------------

  def test_discover_takes_one_file_per_book_and_manuscript
    refs = ADAPTER.new.discover(conformance_workdir).to_a
    assert_equal DOCS.map { |id| "#{URN}#{id}" }, refs.map(&:id)
    nahum = refs.find { |r| r.id == "#{URN}nam:emip-949" }
    assert_equal "8", nahum.metadata["draft"], "the later draft wins"
    obadiah = refs.find { |r| r.id == "#{URN}oba:emml-6686" }
    assert_equal "docs/reports/type1/oba/transcriptions/THEOT Obadiah in EMML 6686, draft 06.docx",
                 obadiah.metadata["upstream_path"], "the copy under its own book's directory wins"
  end

  def test_rejected_grains_are_skipped_by_rule
    skips = ADAPTER.new.discovery_skips(conformance_workdir)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.include?("Ruth in GG88, draft 07.doc") && n.include?("legacy format") })
    assert(skips.notes.any? { |n| n.start_with?("docs/reports/type1/exo/") && n.include?("duplicate copy") })
    assert(skips.notes.any? { |n| n.include?("draft 05") && n.include?("superseded by a later draft") })
  end

  def test_a_file_naming_no_known_book_is_unrecognized_loudly
    staged do |dir|
      stray = File.join(dir, "docs", "reports", "type2", "tob", "transcriptions")
      FileUtils.mkdir_p(stray)
      FileUtils.cp(File.join(dir, "docs/reports/type1/oba/transcriptions/THEOT Obadiah in EMML 6686, draft 06.docx"),
                   File.join(stray, "THEOT Tobit in EMML 1, draft 01.docx"))
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert(skips.notes.any? { |n| n.include?("Tobit") && n.include?("no known book") })
    end
  end

  # --- parse: the three layouts ------------------------------------------------------

  def test_a_versified_file_mints_one_passage_per_verse
    doc = document("oba:emml-6686")
    assert_equal "Obadiah in EMML 6686", doc.title
    assert_equal "gez", doc.language
    assert_equal 23, doc.size, "the title line 1.0, verses 1–21 and the added line 1.21.1"
    assert_equal "ዘአብድዩ ነቢይ በረከት አምላክ ትኩን ምስለ ፍቁሩ [......] ለዓለመ ዓለም አሜን", passage(doc, "1.0").text
    verse = passage(doc, "1.3")
    assert_equal "ወትዝኅርተ ልብከ አስተዓበየከ ከመ ዘይነብር ውስተ ርእሰ ኰኵሕ ልዑል ወአንኃ ቤቶ " \
                 "ወይብል በልቡ (መኑ) {ሞት} {ኢ}ያወርደኒ ውስተ ምድር", verse.text,
                 "the half-verse lines join with a space, the editorial marks verbatim"
    assert_equal({ "labels" => ["Oba 01:03a", "Oba 01:03b"] }, verse.annotations)
    assert_equal({}, passage(doc, "1.2").annotations, "an undivided verse carries no labels")
    assert_equal "ተፈጸመ ዘአብድዩ ነቢይ", passage(doc, "1.21.1").text
  end

  def test_psalm_151_cites_its_own_chapter_number
    doc = document("ps2:emip0099")
    assert_equal(%w[151.0 151.1 151.2 151.3 151.4 151.5 151.6 151.7], doc.map { |p| p.urn.split(":").last })
    assert_equal "ንዑስ አነ እምአኃዊየ። ወወሬዛ በቤተ አቡየ። ወእሬኢ አባግዓ አቡየ።", passage(doc, "151.1").text
  end

  def test_a_column_file_mints_one_passage_per_column_with_folio_and_column
    doc = document("sng:emml-2064")
    assert_equal "Song of Songs in EMML 2064 (Old Giyorgis)", doc.title
    assert_equal 25, doc.size, "ff. 131r–137r: twelve leaves of two columns and the last column"
    first = passage(doc, "b1")
    assert first.text.start_with?("መኅለይ፡ መኀለይ፡ ዝውእቱ፡ ዘሰሎሞን፡"), "the column mark is stripped"
    assert_equal({ "folio" => "131r", "column" => "1" }, first.annotations)
    assert_equal({ "folio" => "135v", "column" => "2" }, passage(doc, "b20").annotations,
                 "upstream's unclosed '(col.2' still reads as column 2")
  end

  def test_a_page_file_mints_one_passage_per_paragraph_with_its_page
    doc = document("exo:emmll-7865")
    assert_equal 7, doc.size
    assert_equal({ "page" => "1" }, passage(doc, "b1").annotations)
    assert_equal({ "page" => "27" }, passage(doc, "b7").annotations)
    refute(doc.any? { |p| p.text.include?("image name") }, "the image-name lines are marks, never text")
  end

  # Word's "Strict Open XML" save (w:conformance="strict") names the
  # wordprocessingml namespace http://purl.oclc.org/ooxml/…, not the
  # transitional schemas.openxmlformats.org one; the New Ge'ez Bible
  # Proverbs is the one such file upstream and read as empty before.
  def test_a_strict_open_xml_file_reads_like_any_other
    doc = document("pro:the-new-ge-ez-bible")
    assert_equal "Proverbs in The New Ge'ez Bible (MTR)", doc.title
    assert_equal "THEOT Proverbs in The New Ge’ez Bible", doc.metadata["front_matter"].first
    refute_empty doc
  end

  # The printed edition numbers its own chapters ("1" over "ምዕራፍ ፩") and
  # verses ("1 ምሳሌያተ …", continuation lines unnumbered): read into the
  # <ch>.<v> scheme of the versified files. Its second book, Tägsas
  # ("Proverbs II", መጽሐፈ ተግሣጽ), restarts at chapter 1: its chapters 1–5 are
  # Proverbs 25–29 and its chapter 6 is Proverbs 31:10–31.
  def test_the_new_geez_bible_reads_its_printed_chapter_and_verse_numbers
    doc = document("pro:the-new-ge-ez-bible")
    assert_equal "numbered", doc.metadata["layout"]
    tails = doc.map { |p| p.urn.split(":").last }
    assert_equal %w[1.0 1.1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 1.9 1.10 1.11 1.12 1.13 1.14
                    25.0 25.1 25.2 25.3 31.10 31.11 31.30 31.31 31.31.1], tails
    assert_equal "መጽሐፈ ምሳሌ", passage(doc, "1.0").text, "the book's title line is its verse 0"
    assert_equal "ምሳሌያተ ሰሎሞን ወልደ ዳዊት ዘነግሠ ለእስራኤል በኢየሩሳሌም።", passage(doc, "1.1").text,
                 "the printed number becomes the citation, the text verbatim"
    assert_equal "ቀዳሚሃ ለጥበብ ፈሪሀ እግዚአብሔር፤ ወአእምሮ ሠናይት ለኵሉ ዘይገብራ፤ ፈሪሀ እግዚአብሔር ቀዳሜ " \
                 "ተዐውቆ፤ ጥበበ ወተግሣጸ ይሜንኑ ረሲዓን።", passage(doc, "1.7").text,
                 "the unnumbered stich lines join their verse with a space"
    assert_equal "መጽሐፈ ተግሣጽ ዘሰሎሞን", passage(doc, "25.0").text
    first = passage(doc, "25.1")
    assert first.text.start_with?("ተግሣጸ ሰሎሞን እለ እንበለ ኑፋቄ ዘጸሐፉ አዕርክቲሁ ለሕዝቅያስ")
    assert_equal({ "edition_citation" => "II 1:1" }, first.annotations)
    assert passage(doc, "31.10").text.start_with?("እመቦ ዘረከበ ብእሲተ ጽንዕተ፤")
    assert_equal({ "edition_citation" => "II 6:1" }, passage(doc, "31.10").annotations)
    assert_equal "ተፈጸመ ተግሣጸ ሰሎሞን ወልደ ዳዊት ንጉሠ እስራኤል፤ ወስብሐት ለእግዚአብሔር ለዓለመ ዓለም አሜን።",
                 passage(doc, "31.31.1").text, "the closing colophon cites after the last verse, the Obadiah shape"
    assert_equal({}, passage(doc, "1.1").annotations, "the first book's numbers are the citation itself")
    refute(doc.any? { |p| p.text.start_with?("ምዕራፍ") }, "the chapter headings are apparatus, never text")
  end

  def test_the_new_geez_bible_is_dated_by_its_own_imprint_as_an_edition
    date = document("pro:the-new-ge-ez-bible").metadata["date"]
    assert_equal({ "not_before" => 2021, "not_after" => 2021, "class" => "edition",
                   "raw" => "The Bible Society of Ethiopia (2021)", "basis" => "the edition's front matter" }, date)
  end

  # --- metadata ---------------------------------------------------------------------

  def test_the_front_matter_rides_as_metadata
    meta = document("oba:emml-6686").metadata
    assert_equal "verse", meta["layout"]
    assert_equal "Ff.107r — 107v", meta["folios"]
    assert_equal ["https://w3id.org/vhmml/readingRoom/view/207728"], meta["image_links"]
    assert_equal "THEOT Obadiah in EMML 6686", meta["front_matter"].first
    assert(meta["front_matter"].any? { |line| line.start_with?("For the book of Obadiah") }, "the credits ride")
    assert_equal ["Obadiah", "OBA", "EMML 6686", "6", "draft"],
                 meta.values_at("book", "book_code", "siglum", "draft", "status")
  end

  def test_each_manuscript_is_dated_from_its_book_page
    {
      "oba:emml-6686" => [1601, 1700, "17th"], # "EMML6686_17th"
      "sng:emml-2064" => [1451, 1500, "l15th"], # "EMML2064 (l15th)"
      "nam:emip-949" => [1901, 2000, "20th"], # "EMIP 0949 (Mekele Mikael 172, 20th)"
      "ps2:emip0099" => [1601, 1700, "17th"], # "EMIP99 (17th)"
      "exo:emmll-7865" => [1801, 1900, "19th"] # "Recension 2 Best Representative – EMML 7865 (19th)"
    }.each do |id, (low, high, raw)|
      date = document(id).metadata["date"]
      assert_equal [low, high, raw], date.values_at("not_before", "not_after", "raw"), id
      assert_match(/book page/, date["basis"])
    end
  end

  # --- fetch (local git only, no network) ---------------------------------------------

  def test_fetch_sparse_clones_the_transcription_cone
    require_fixtures!
    Dir.mktmpdir("nabu-theot-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.cp_r(File.join(FIXTURES, "."), upstream)
      File.binwrite(File.join(upstream, "docs/reports/type1/oba/Obadiah-chart.jpg"), "\xFF\xD8 outside the cone")
      File.write(File.join(upstream, "docs/reports/type1/oba/carousel.txt"), "outside the cone")
      Nabu::Shell.run("git", "init", "-q", upstream)
      git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
      git.call("add", ".")
      git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-m", "seed")
      work = File.join(root, "canonical")
      theot = ADAPTER.new
      theot.define_singleton_method(:repo_url) { upstream }
      report = theot.fetch(work)
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert File.file?(File.join(work, "docs/reports/type1/oba/book_oba.html")), "the book pages materialize"
      assert File.file?(File.join(work, "docs/reports/type2/ruth/transcriptions/THEOT Ruth in GG88, draft 07.doc"))
      refute File.exist?(File.join(work, "docs/reports/type1/oba/Obadiah-chart.jpg")), "images stay out"
      refute File.exist?(File.join(work, "docs/reports/type1/oba/carousel.txt"))
      assert_equal DOCS.map { |id| "#{URN}#{id}" }, theot.discover(work).map(&:id)
    end
  end

  # --- idempotency + registry --------------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "THEOT", adapter_class: "Nabu::Adapters::Theot",
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: catalog, source: source)
                               .load_from(ADAPTER.new, workdir: conformance_workdir, full: true)
    assert_equal 6, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    assert_equal [6, 7 + 6 + 23 + 24 + 8 + 25], counts
    revisions = catalog[:documents].select_hash(:urn, :revision)
    Nabu::Store::Loader.new(db: catalog, source: source)
                       .load_from(ADAPTER.new, workdir: conformance_workdir, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  def test_registry_resolves_theot_live_without_a_grant_gate
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "live since the verified first sync of 2026-12-11"
    refute entry.grant_required?, "admitted with credit: no grant gate"
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (no licence upstream — bytes live in local/fixtures/, never in git)"
  end

  # A scratch copy of the canonical fixture tree.
  def staged
    require_fixtures!
    Dir.mktmpdir("theot-test") do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end
end
