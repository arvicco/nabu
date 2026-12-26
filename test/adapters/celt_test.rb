# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# Nabu::Adapters::Celt: CELT, the Corpus of Electronic Texts (University
# College Cork) — the texts composed before 1700, one TEI P4 file per text
# (family celt-tei). The texts are held for private research and must not
# be redistributed ("please do not download our texts and make them
# available on your server"), so the samples live under the gitignored
# local/fixtures/celt/ (tree/ mirrors canonical/celt/; README with the
# recipe) and every data-bearing case skips when they are absent — the
# ycoe restricted-fixture mold. The census rule, the date and language
# rules and the boundary's byte handling run everywhere.
class CeltTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB
  include PacedCrawlConformance

  SLUG = "celt"
  C = Nabu::Adapters::Celt
  P = Nabu::Adapters::CeltTeiParser
  AIDED = "urn:nabu:celt:G301043"
  DOIRE = "urn:nabu:celt:G400032"
  HYMN = "urn:nabu:celt:L400002"
  NEWTOWN = "urn:nabu:celt:E650001-004"
  TEXT_URL = %r{\Ahttps://celt\.ucc\.ie/texts/}

  def conformance_adapter = C.new

  def conformance_workdir
    require_fixtures!
    tree
  end

  def conformance_expected_source_id = SLUG

  def adapter(**) = C.new(**)

  def quiet_adapter(slice: C::SLICE) = C.new(delay: 0, slice: slice, timeout_backoff: 0)

  # --- the manifest and the census rule (no bytes) ---------------------------------

  def test_manifest_is_research_private_with_the_terms_quoted
    manifest = C.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_equal "celt-tei", manifest.parser_family
    assert_includes manifest.license, "printed out for *private* use, teaching, and research"
    assert_includes manifest.license, "please do not download our texts and make them available on your server"
    assert_includes manifest.license, "Available with prior consent of the CELT programme for purposes of " \
                                      "academic research and teaching only."
    assert_equal "https://celt.ucc.ie/publishd.html", manifest.upstream_url
  end

  def test_the_scope_rule_names_every_reason
    irish = "Irish Texts: Narrative literature"
    english = "English Texts: 16th–18th Century"
    rows = [
      listing("G301043", irish), listing("T301043", "Translations from Irish or Latin, mainly into English"),
      listing("D301009", "German translations from Irish"),
      listing("F301044", "French translation(s) from Irish"),
      listing("I3000012", "Modern Irish translations from Old/Middle Irish"),
      listing("G402575", "Translations from Irish or Latin, mainly into English"), listing("G402575", irish),
      listing("I100078", "Translations from French, Latin and Italian into English: 9th-17th Century"),
      listing("E650001-004", english), listing("E610001", english),
      listing("E790001", english), listing("E700001-0010", english),
      listing("F250001-001", "French, Catalan or Occitan Texts: 13th to 16th Century"),
      listing("F830000-001", "French Texts: 17th to 19th Century"),
      listing("E900011", "English Texts: 20th Century", url: false),
      listing("G402561", irish, url: false)
    ]
    assert_equal({ "G301043" => :in, "T301043" => "translation", "D301009" => "german",
                   "F301044" => "modern-translation", "I3000012" => "modern-translation", "G402575" => :in,
                   "I100078" => :in, "E650001-004" => :in, "E610001" => :in, "E790001" => "later",
                   "E700001-0010" => "later", "F250001-001" => :in, "F830000-001" => "later",
                   "E900011" => "later", "G402561" => "no-xml" }, C.scope(rows))
  end

  def test_the_composition_envelope_reads_ranges_dates_and_prose
    assert_equal [900, 1200], C.envelope("ranges" => [{ "from" => "900", "to" => "1200" }])
    assert_equal [1892, 1983], C.envelope("ranges" => [{ "from" => "1892", "to" => "1893" },
                                                       { "from" => "1952", "to" => "1983" }])
    assert_equal [1652, 1652], C.envelope("dates" => ["June 1652"])
    assert_equal [1840, 1849], C.envelope("dates" => ["1840s"])
    assert_equal [1329, 1469], C.envelope("text" => "The Latin original was written between 1329 and 1334; " \
                                                    "the translation c. 1469")
    assert_equal [1101, 1200], C.envelope("text" => "12th century")
    # G600013: "Irish translation: <dateRange exact="none">1501–1600</dateRange>
    # English translation: <date>1928</date>" — the range states its years
    # only as text, and a range outranks the dates.
    assert_equal [1501, 1600], C.envelope("ranges" => [{ "text" => "1501–1600" }], "dates" => ["1928"])
    assert_equal [1701, 1800], C.envelope("ranges" => [{ "text" => "late 18th century" }])
    assert_nil C.envelope("text" => "By unknown authors.")
    assert_nil C.envelope(nil)
  end

  def test_the_irish_stage_is_the_one_the_header_names_else_the_dated_band
    usage = ->(text) { [{ "id" => "ga", "text" => text }, { "id" => "la", "text" => "Some words are in Latin." }] }
    assert_equal "mga", C.irish_code(usage.call("The text is in Middle Irish."), [900, 1200])
    assert_equal "sga", C.irish_code(usage.call("The text is in Old Irish."), nil)
    assert_equal "ghc", C.irish_code(usage.call("The text is in Early Modern Irish."), [1628, 1634])
    assert_equal "ghc", C.irish_code(usage.call("The first poem is in Classical Modern Irish."), [1650, 1659])
    assert_equal "mga", C.irish_code(usage.call("The text is in Old and Middle Irish."), [1100, 1135])
    assert_equal "mga", C.irish_code(usage.call("Most of the later annals are in Old, Middle, and Early Modern " \
                                                "Irish."), [550, 1588])
    assert_equal "sga", C.irish_code(usage.call("The text is in Old and Middle Irish."), nil),
                 "several stages and no date: the first named"
    assert_equal "ga", C.irish_code([], nil)
    assert_equal "ghc", C.irish_code(usage.call("The text and footnotes are in (Early) Modern Irish."), [1001, 1352]),
                 "the editors' hedge on Early Modern (G600011), never post-1700 Modern Irish"
    assert_equal "ghc", C.irish_code(usage.call("Over 99% of the text is in early Modern Irish."), [976, 1500])
    assert_equal "ga", C.irish_code(usage.call("The text is in Modern Irish."), [1530, 1530])
  end

  def test_language_codes_by_language_and_period
    code = lambda { |lang, from, text = ""|
      C.language_code(lang, lang_usage: [{ "id" => lang, "text" => text }],
                            envelope: from && [from, from])
    }
    assert_equal "la", code.call("la", 747)
    assert_equal "enm", code.call("en", 1480)
    assert_equal "en", code.call("en", 1652)
    assert_equal "xno", code.call("fr", 1200, "Whole text is in Anglo-Norman French.")
    assert_equal "frm", code.call("fr", 1550)
    assert_equal "frm", code.call("fr", 1330), "the registry's Old/Middle French seam"
    assert_equal "fro", code.call("fr", 1329)
    assert_equal "pro", code.call("oc", 1398)
    assert_equal "es", code.call("es", 1588)
    assert_equal "it", code.call("it", 1669)
    assert_equal "grc", code.call("gr", 1630)
  end

  # --- the adapter boundary: SGML-era bytes (regression, no fixture needed) ---------

  # The prolog and a line of G301043 (Aided Chuind Chétchathaig) as served:
  # an ISO-8859-1 declaration, a DOCTYPE whose DTD answers 403, CELT's own
  # entities and a raw Latin-1 byte (0xE9 é, as the 19th-c. English files
  # carry them). Every one of these stops an XML reader.
  OFFENDING = "<?xml version=\"1.0\" encoding=\"iso-8859-1\"?>\r\n" \
              "<!DOCTYPE TEI.2 SYSTEM \"/dtds/tei/p4x/teicelt.dtd\" [\r\n" \
              "<!ENTITY % TEIbase \"TEI.prose\">\r\n]>\r\n" \
              "<l>i cath Chomair, &umacr;ada a <sup resp=\"OB\">&fdot;</sup>ich, &ampersir; B\xE9lbuidi " \
              "&sdot; &mmacr; &amp;</l>".b

  def test_prepare_transcodes_drops_the_doctype_and_expands_celt_entities
    prepared = P.prepare(OFFENDING, path: "G301043.xml")
    assert_equal Encoding::UTF_8, prepared.encoding
    assert_equal "<l>i cath Chomair, ūada a <sup resp=\"OB\">ḟ</sup>ich, ⁊ Bélbuidi " \
                 "ṡ m̄ &amp;</l>", prepared.strip
    assert Nokogiri::XML(prepared, &:strict).root
  end

  def test_an_unknown_entity_is_a_parse_error_never_a_silent_drop
    error = assert_raises(Nabu::ParseError) { P.prepare("<p>&zzqx;</p>".b, path: "x.xml") }
    assert_match(/unknown named entity &zzqx;/, error.message)
  end

  # --- the real list page (local fixtures) ------------------------------------------

  def test_the_census_reconciles_the_list_of_published_texts
    require_fixtures!
    html = File.read(File.join(tree, "map", "publishd.html"))
    listings = C.listings(html)
    verdicts = C.scope(listings)
    assert_equal 1303, verdicts.size, "1,309 rows; four ids listed twice; two HTML ids beside their masters"
    assert_equal({ in: 505, "translation" => 176, "later" => 590, "german" => 22, "modern-translation" => 4,
                   "no-xml" => 6 }, verdicts.values.tally)
    census = C.census(html)
    assert_equal 505, census.size
    assert_equal({ "G" => 415, "L" => 26, "E" => 55, "F" => 3, "S" => 2, "I" => 2, "C" => 1, "O" => 1 },
                 census.map { |row| row.id[0] }.tally)
    assert_equal %w[G402361 G402362 G402561 L400003 L600001 L300002-001],
                 verdicts.select { |_, verdict| verdict == "no-xml" }.keys
    by_id = census.to_h { |row| [row.id, row.url] }
    assert_equal "https://celt.ucc.ie/texts/xml/G301043.xml", by_id.fetch("G301043")
    assert_equal "https://celt.ucc.ie/texts/L400002.xml", by_id.fetch("L400002")
    assert_equal "https://celt.ucc.ie/texts/xml/G100004P.xml", by_id.fetch("G100004P"), "mislinked to G100004.xml"
    assert_equal "https://celt.ucc.ie/texts/E600000.xml", by_id.fetch("E600000"), "linked as texts/E600000/.xml"
  end

  # --- discover and the skips -------------------------------------------------------

  def test_discover_yields_the_four_in_scope_texts
    require_fixtures!
    assert_equal [NEWTOWN, AIDED, DOIRE, HYMN], adapter.discover(tree).map(&:id).sort
  end

  def test_rejected_grains_are_skipped_by_rule_and_counted
    require_fixtures!
    skips = adapter.discovery_skips(tree)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_equal ["E850004-029.xml: later", "T301043.xml: translation",
                  "published/L600001/index.html: html rendering (not taken)"], skips.notes
  end

  def test_a_held_text_its_header_dates_after_1700_is_skipped
    require_fixtures!
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "texts"))
      # Davis's "The Right Road" (1840s) under an id the scope cannot date.
      FileUtils.cp(File.join(tree, "texts", "E850004-029.xml"), File.join(dir, "texts", "G999999.xml"))
      FileUtils.cp(File.join(tree, "texts", "G301043.xml"), File.join(dir, "texts", "G301043.xml"))
      assert_equal [AIDED], adapter.discover(dir).map(&:id)
      assert_equal ["G999999.xml: composed-after-1700"], adapter.discovery_skips(dir).notes
    end
  end

  # --- parse ------------------------------------------------------------------------

  def test_aided_chuind_is_middle_irish_prose_with_verse_and_notes
    document = parse(AIDED)
    assert_equal "mga", document.language
    assert_equal "Aided Chuind Chétchathaig", document.title
    passages = document.passages
    head = passages.first
    assert_equal "#{AIDED}:1.1", head.urn
    assert_equal "Oided Chuind Cētchathaich annso", head.text
    assert_equal [{ "n" => "1", "type" => "auth", "text" => "oiged MS." }], head.annotations.fetch("notes")
    assert_equal "274", head.annotations.fetch("page")
    prose = passages.find { |passage| passage.text.start_with?("Eochaid Bēlbuidi mac Feidlimid") }
    assert_includes prose.text, "⁊ romillead rīgi"
    assert prose.text.end_with?("ut poeta dixit:"), "the paragraph's text before its poem"
    quatrain = passages[passages.index(prose) + 1]
    assert_equal "Eochaid Bēlbuidi robīth / i cath Chomair, ūada a ḟich, / " \
                 "ūair nī roibi neach 'na dū, / frīth hē i mbāegal is a chū.",
                 quatrain.text
    assert_equal "mga", quatrain.language
    last = passages.last
    assert_equal "Finit. Amen.", last.text
    assert_equal "276", last.annotations.fetch("page")
  end

  def test_aided_chuind_metadata_mines_the_header
    meta = parse(AIDED).metadata
    assert_equal({ "not_before" => 900, "not_after" => 1200, "class" => "composition",
                   "raw" => "In the Middle Irish period, based on earlier models. c.900–1200" }, meta.fetch("date"))
    assert_equal "T301043", meta.fetch("translation_file")
    assert_equal ["Osborn Bergin"], meta.fetch("editors")
    refute meta.key?("authors"), "\"Unknown\" names no author"
    assert_equal ["Available with prior consent of the CELT programme for purposes of academic research and " \
                  "teaching only."], meta.fetch("availability")
    assert_equal ["tale/saga", "prose", "medieval", "Ulster Cycle", "aided (death-tale)", "Conn Cétchathach"],
                 meta.fetch("keywords")
    assert_equal 2, meta.fetch("manuscripts").size
    assert_equal 845, meta.fetch("words")
    assert_equal "Oided Chuind Chētchathaich annso", meta.fetch("title_original")
  end

  def test_is_aire_charaim_doire_is_a_quatrain_with_its_names
    document = parse(DOIRE)
    assert_equal "mga", document.language
    texts = document.passages.map(&:text)
    assert_equal ["Is aire charaim Doire", "Derry"], texts.first(2)
    assert_equal "en", document.passages[1].language, "the English subtitle's own @lang"
    intro = document.passages[2]
    assert_equal [{ "value" => "Cholum Chille" }], intro.annotations.fetch("persons")
    assert_equal [{ "value" => "Doire" }], intro.annotations.fetch("places")
    assert_equal "Is aire charaim Doire, / ar a réide, ar a gloine; / ar is lomlán aingel finn / " \
                 "ón chinn co n-ice ar-oile.", texts.last
    assert_equal [1100, 1200], document.metadata.fetch("date").values_at("not_before", "not_after")
  end

  def test_the_hymn_is_latin_lines_with_their_variants
    document = parse(HYMN)
    assert_equal "la", document.language
    assert_equal "Hymnum S. Cú Chuimne in laudem S. Mariae", document.passages.first.text
    first_line = document.passages.select { |passage| passage.text.start_with?("Cantemus") }.last
    assert_equal "Cantemus in omni die concinnantes uarie", document.passages[1].text, "the second heading"
    assert_equal "Cantemus in omni die concinnantes uarie", first_line.text
    assert_equal({ "wit" => "C", "text" => "concinentes" }, first_line.annotations.fetch("variants")[2])
    refute(document.passages.any? { |passage| passage.text.include?("Karlsruhe") }, "the front's witness list drops")
    assert_equal({ "not_before" => 700, "not_after" => 747 },
                 document.metadata.fetch("date").slice("not_before", "not_after"))
    assert_equal ["Cú Chuimne Sapiens"], document.metadata.fetch("authors")
  end

  def test_the_newtown_articles_are_early_modern_english_with_places
    document = parse(NEWTOWN)
    assert_equal "en", document.language
    opening = document.passages.find { |passage| passage.text.start_with?("Articles of agreement") }
    assert_includes opening.annotations.fetch("places"), { "value" => "Connaght", "reg" => "Connaught" }
    assert_includes opening.annotations.fetch("persons").map { |person| person["value"] }, "Donogh O Harte"
    assert_equal [1652, 1652], document.metadata.fetch("date").values_at("not_before", "not_after")
  end

  def test_load_twice_is_idempotent
    require_fixtures!
    db = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "CELT", adapter_class: "Nabu::Adapters::Celt",
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: tree)
    assert_equal 4, first.added
    assert_equal 0, first.errored
    passages = db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: tree)
    assert_equal 4, second.skipped
    assert_equal passages, db[:passages].count
  ensure
    db&.disconnect
  end

  # --- the first full read's quarantine, as regressions (local cuts/) ---------------
  #
  # cuts/<id>.xml: the served prolog and header of a text with the body
  # blocks that stopped it (README: each cut and its recipe).

  # Each named character, with the authority the parser's table cites.
  NAMED = {
    "G100001A" => "Ninnidh mc. Setṅi.", # ndot: CELT method.html, the séimhiú dot-over
    "G301900" => "DÍUDERC ṄDÉR", # Ndot
    "G102900" => "Uí Chuirp a ro-ḟeas. Ar̄.", # rmacr: method.html, macrons on non-vowels
    "G503000" => "Cīa līn ro-buī ạ glinn i n-glinn.", # aunderdot: G503000's own header
    "G600011" => "✠ sator", # mcr: the HTML rendering's &#x2720;
    "G800011A" => "᚜ᚁᚂᚃᚄᚅ ᚆ", # the Ogham letters + space mark, as rendered
    "G103006" => "Cia mesam hi trebod?", # ISOnum quest
    "G300011" => "trénfiru an ts˙idho", # ISOdia dot, the spacing dot above
    "L201090" => "Θ", # ISOgrk1
    "E580000-001" => "⅓", # ISOnum frac13
    "G600005" => "K₂SO₄. Al₂(SO₄)₃. 24H₂O" # sub2 sub3 sub4
  }.freeze

  def test_the_named_characters_the_first_read_stopped_on_now_resolve
    NAMED.each do |id, expected|
      texts = parse_cut(id).passages.map(&:text)
      assert(texts.any? { |text| text.include?(expected) }, "#{id}: #{expected}")
    end
    medicine = parse_cut("G600011").passages.map(&:text).join(" ")
    assert_includes medicine, "℈"
    assert_includes medicine, "℥"
    variants = parse_cut("G103006").passages.flat_map { |passage| passage.annotations.fetch("variants", []) }
    assert_includes variants, { "wit" => "L", "text" => "tairrseach (!)" }
    assert(parse_cut("G103006").passages.any? { |passage| passage.text.include?("Dirna (.i. cloch) in Dagdai") })
  end

  def test_a_reference_inside_a_comment_is_not_text
    bytes = File.binread(cut_path("G201015"))
    assert_includes bytes, "<!--&supa;-->"
    prepared = P.prepare(bytes, path: cut_path("G201015"))
    assert_includes prepared, "<!--&supa;-->", "left as served inside the comment"
    refute(parse_cut("G201015").passages.any? { |passage| passage.text.include?("supa") })
  end

  def test_the_markup_slips_are_mended_by_their_exact_bytes
    assert_includes parse_cut("G600009C").passages.first.text, "atāit supositoria"
    assert_includes parse_cut("G600030").passages.first.annotations.fetch("places"), { "value" => "Baibileoin" }
    assert_includes parse_cut("G100056").passages.first.annotations.fetch("persons"),
                    { "value" => "Damascenus", "reg" => "Johannes Damascenus" }
    notes = parse_cut("E600001-030").passages.first.annotations.fetch("notes").map { |note| note["text"] }
    assert(notes.any? { |text| text.include?("Anglo-Saxons to have derived their letters from the Irish") })
    texts = parse_cut("G600021").passages
    assert_includes texts.first.text, "as leor mar dosis"
    assert_includes texts.last.annotations.fetch("notes").first["text"], "Ó Conchubhair"
    assert_includes parse_cut("G300010").metadata.fetch("keywords"), "Giolla Riabach Ó Cléirigh"
    assert parse_cut("E660001-001").passages.first.text.start_with?("Whereas an unnatural insurrection")
    assert parse_cut("E670001-001").passages.first.text.start_with?("The great Case of Liberty of Conscience")
    assert_equal %w[1.1 2.1 3.1], parse_cut("G301004").passages.map { |passage| passage.urn.split(":").last },
                 "sections 1 and 2 closed before the next opens, never nested"
  end

  def test_a_creation_range_stated_as_text_dates_the_text_and_keeps_it_in_scope
    document = parse_cut("G600013")
    assert_equal [1501, 1600], document.metadata.fetch("date").values_at("not_before", "not_after")
    assert_equal "ghc", document.language, "(Early) Modern Irish"
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "texts"))
      FileUtils.cp(cut_path("G600013"), File.join(dir, "texts", "G600013.xml"))
      assert_equal ["urn:nabu:celt:G600013"], adapter.discover(dir).map(&:id)
      assert_equal [], adapter.discovery_skips(dir).notes
    end
  end

  # The names no authority establishes, and the one text served cut short:
  # each still stops its text.
  def test_what_still_stops_names_itself
    { "G600005" => /unknown named entity &yogh;/, "G301900" => /unknown named entity &etilde;/,
      "G600024" => /unknown named entity &iacugr;/, "O100079A" => /Premature end of data/ }.each do |id, message|
      error = assert_raises(Nabu::ParseError, id) { parse_cut(id, dir: "stops") }
      assert_match message, error.message
    end
  end

  # --- fetch: the list, then the paced texts lane (no network) -----------------------

  def test_fetch_reads_the_list_then_the_texts_it_scopes_in
    require_fixtures!
    stub_request(:get, C::LIST_URL).to_return(status: 200, body: File.binread(File.join(tree, "map", "publishd.html")))
    stub_request(:get, TEXT_URL).to_return(status: 200, body: File.binread(File.join(tree, "texts", "G301043.xml")))
    Dir.mktmpdir do |dir|
      report = quiet_adapter(slice: 2).fetch(dir)
      assert File.file?(File.join(dir, "map", "publishd.html"))
      assert_equal 2, Dir.children(File.join(dir, "texts")).size
      assert_match(/census/, report.notes)
    end
    assert_requested(:get, "https://celt.ucc.ie/texts/xml/L100015A.xml")
  end

  def test_a_404_is_denied_and_ledgered
    require_fixtures!
    stub_request(:get, C::LIST_URL).to_return(status: 200, body: File.binread(File.join(tree, "map", "publishd.html")))
    stub_request(:get, TEXT_URL).to_return(status: 404, body: "Not Found")
    Dir.mktmpdir do |dir|
      quiet_adapter(slice: 1).fetch(dir)
      ledger = JSON.parse(File.read(File.join(dir, C::LEDGER_FILE)))
      assert_equal ["L100015A"], ledger.fetch("denied")
    end
  end

  # The list links E560001-001 under texts/, which answers 404; the master
  # is served under texts/xml/ (as for ten more on 2026-12-25). The twelve
  # the first read ledgered denied are handed back once.
  def test_a_404_asks_the_sibling_directory_and_the_first_reads_denials_are_released
    require_fixtures!
    row = %(<tr><td>t</td><td><a href="http://www.ucc.ie/celt/texts/E560001-001.xml">XML</a></td></tr>)
    stub_request(:get, C::LIST_URL)
      .to_return(status: 200, body: %(<p><font size="4">English Texts: 16th&ndash;18th Century</font></p>) \
                                    "<table>#{row}</table>")
    stub_request(:get, "https://celt.ucc.ie/texts/E560001-001.xml").to_return(status: 404, body: "Not Found")
    stub_request(:get, "https://celt.ucc.ie/texts/xml/E560001-001.xml")
      .to_return(status: 200, body: File.binread(File.join(tree, "texts", "E650001-004.xml")))
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, C::LEDGER_FILE), JSON.generate("denied" => ["E560001-001"]))
      quiet_adapter.fetch(dir)
      assert File.file?(File.join(dir, "texts", "E560001-001.xml"))
      ledger = JSON.parse(File.read(File.join(dir, C::LEDGER_FILE)))
      assert_equal [], ledger.fetch("denied")
      assert ledger.fetch("released").key?(C::SIBLING_DIR_RELEASE.name)
    end
    assert_requested(:get, "https://celt.ucc.ie/texts/xml/E560001-001.xml", times: 1)
  end

  def test_the_crawl_list_hook_fetches_the_list_once_and_no_text
    require_fixtures!
    stub_request(:get, C::LIST_URL).to_return(status: 200, body: File.binread(File.join(tree, "map", "publishd.html")))
    Dir.mktmpdir do |dir|
      crawler = quiet_adapter
      assert_equal "list: 505 text(s) in scope", crawler.ensure_crawl_census!(dir)
      refute crawler.paced_crawls(dir).values.any?(&:universe_empty?)
      assert_nil crawler.ensure_crawl_census!(dir), "a held list is not fetched again"
      assert_requested :get, C::LIST_URL, times: 1
      refute Dir.exist?(File.join(dir, "texts")), "the hook fetches no text"
    end
  end

  def test_the_lane_declares_its_pace_and_schedule
    lane = C::TEXT_CRAWL
    assert_equal ["texts", ".celt-crawl.json", 5.0, 600], [lane.name, lane.ledger_file, lane.delay, lane.slice]
    assert_equal :per_phase, lane.schedule.cadence
  end

  # --- the paced-crawl conformance, through the real wiring --------------------------

  # A held list naming exactly +ids+ under an Irish heading; the script
  # answers over the stubbed text endpoint.
  def paced_crawl_engine(dir:, ids:, slice:, script:)
    require_fixtures!
    stub_request(:get, TEXT_URL).to_return do |request|
      case script.call(File.basename(request.uri.path, ".xml"))
      when :ok then { status: 200, body: File.binread(File.join(tree, "texts", "G301043.xml")) }
      when :denied then { status: 403, body: PacedCrawlConformance::PC_REFUSAL_BODY }
      when :empty then { status: 200, body: "<html><body>maintenance</body></html>" }
      when :timeout then raise Net::ReadTimeout
      when :unserved then { status: 500, body: "server error" }
      when :fatal then raise OpenSSL::SSL::SSLError, PacedCrawlDroppedWireLaw::PCD_CERT
      end
    end
    rows = ids.map { |id| %(<tr><td>t</td><td><a href="http://www.ucc.ie/celt/texts/xml/#{id}.xml">XML</a></td></tr>) }
    FileUtils.mkdir_p(File.join(dir, "map"))
    File.write(File.join(dir, "map", "publishd.html"),
               %(<p><font size="4">Irish Texts: Narrative literature</font></p><table>#{rows.join}</table>))
    quiet_adapter(slice: slice).text_crawl(dir, releases: [])
  end

  def paced_crawl_hold!(dir, id)
    require_fixtures!
    FileUtils.mkdir_p(File.join(dir, "texts"))
    FileUtils.cp(File.join(tree, "texts", "G301043.xml"), File.join(dir, "texts", "#{id}.xml"))
  end

  private

  def listing(id, heading, url: true)
    C::Listing.new(id: id, url: url ? "https://celt.ucc.ie/texts/#{id}.xml" : nil, heading: heading)
  end

  def parse(urn)
    require_fixtures!
    ref = adapter.discover(tree).find { |candidate| candidate.id == urn } || flunk("no fixture ref #{urn}")
    adapter.parse(ref)
  end

  def cut_path(id, dir: "cuts")
    require_fixtures!
    File.join(Nabu::TestSupport.local_fixtures(SLUG), *(dir == "cuts" ? ["cuts"] : ["cuts", dir]), "#{id}.xml")
  end

  def parse_cut(id, dir: "cuts")
    path = cut_path(id, dir: dir)
    adapter.parse(Nabu::DocumentRef.new(source_id: SLUG, id: "urn:nabu:celt:#{id}", path: path, metadata: {}))
  end

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (CELT terms: private research, no redistribution — bytes never in git)"
  end

  def tree = File.join(Nabu::TestSupport.local_fixtures(SLUG), "tree")
end
