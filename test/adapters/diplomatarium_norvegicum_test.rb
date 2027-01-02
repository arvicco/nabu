# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::DiplomatariumNorvegicum: the Dokumentasjonsprosjektet's
# keyed text of Diplomatarium Norvegicum I–XXIII (dokpro.uio.no). Fixtures:
# six whole letter pages — I 50 (Latin, 1254, a footnote), II 105 (Old
# Norwegian, 1310), III 710 (Middle Norwegian, 1431, three printed pages
# and a Tillegg), V 383 (Middle Low German, 1398), XVI 185 (Swedish, 1455,
# its head on an empty page 197), XXIII 538 (Danish, 1548) — the six
# volume lists trimmed to those rows (I keeps letter 1 as well, listed but
# not held), the empty list of volume 24 and the bare page of id 13176,
# the one id without a letter (the two rejected grains).
class DiplomatariumNorvegicumTest < Minitest::Test
  include AdapterConformance
  include PacedCrawlUnservedWiring
  include StoreTestDB

  ADAPTER = Nabu::Adapters::DiplomatariumNorvegicum
  PARSER = Nabu::Adapters::DiplomatariumNorvegicumParser
  FIXTURES = Nabu::TestSupport.fixtures("diplomatarium-norvegicum")
  PREFIX = "urn:nabu:diplomatarium-norvegicum:"

  def adapter(**) = ADAPTER.new(**)
  def conformance_adapter = ADAPTER.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "diplomatarium-norvegicum"
  def conformance_search_source(passage) = ADAPTER.search_source(passage.text)

  def pcu_lane(dir)
    lane = adapter
    [lane.paced_crawls(dir).values.first, ->(id) { lane.send(:letter_path, dir, id) }]
  end

  def parse(urn) = adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })

  def test_manifest_credits_the_editors_and_the_project
    manifest = adapter.manifest
    assert_equal "attribution", manifest.license_class
    assert_equal "dipnorv-html", manifest.parser_family
    assert_match(/Dokumentasjonsprosjektet/, manifest.credit)
    assert_match(/Lange/, manifest.credit)
  end

  def test_discover_yields_the_held_letters_in_list_order
    ids = adapter.discover(FIXTURES).map(&:id)
    assert_equal %w[1:50 2:105 3:710 5:383 16:185 23:538].map { |key| "#{PREFIX}#{key}" }, ids
  end

  def test_the_empty_id_and_the_empty_list_are_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |note| note.include?("letters/15/13176.html") && note.include?("no letter") })
    assert(skips.notes.any? { |note| note.include?("volume-24.html") && note.include?("walk's end") })
  end

  def test_the_list_reads_upstream_count_and_rows
    list = PARSER.listing(File.read(File.join(FIXTURES, "map", "volume-03.html")))
    assert_equal 1182, list.count, "upstream's own total for volume III"
    assert_equal 3, list.volume
    assert_equal 1, list.rows.size
    row = list.rows.first
    assert_equal ["3000", "710", "8 Juni 1431.", "Arneberg."], [row.id, row.number, row.date, row.place]
    empty = PARSER.listing(File.read(File.join(FIXTURES, "map", "volume-24.html")))
    assert_equal [0, []], [empty.count, empty.rows]
  end

  def test_latin_papal_letter_carries_its_regest_and_footnote
    document = parse("#{PREFIX}1:50")
    assert_equal "lat", document.language
    assert_equal "Diplomatarium Norvegicum I 50 (2 Januar 1254, Lateran)", document.title
    meta = document.metadata
    assert_equal({ "not_before" => 1254, "not_after" => 1254, "raw" => "2 Januar 1254." }, meta.fetch("date"))
    assert_equal "Lateran", meta.fetch("place")
    assert_equal 1, meta.fetch("volume")
    assert_equal 37, meta.fetch("page")
    assert_match(/\AInnocents IV paalægger Biskoppen af Hammer/, meta.fetch("regest"))
    assert_equal 1, meta.fetch("footnotes").size
    refute meta.key?("editorial_matter")
    assert_equal %W[#{PREFIX}1:50:s37 #{PREFIX}1:50:s38], document.passages.map(&:urn)
    first = document.passages.first
    assert first.text.start_with?("Innocentius episcopus etc.\n[Petro] episcopo Amarensi.\nCum, sicut"),
           "the footnote digit after Amarensi is not text"
  end

  def test_old_norwegian_royal_letter_stages_under_no
    document = parse("#{PREFIX}2:105")
    assert_equal "no", document.language
    assert document.passages.first.text.start_with?("Hakon með guðs miskunn Noregs konongr")
    assert_equal "Fitjar", document.metadata.fetch("place")
  end

  def test_three_printed_pages_and_the_tillegg
    document = parse("#{PREFIX}3:710")
    assert_equal "no", document.language
    assert_equal([509, 510, 511], document.passages.map { |passage| passage.annotations.fetch("page") })
    assert_equal "Arneberg", document.metadata.fetch("place")
    assert document.metadata.fetch("addendum")
    refute(document.passages.any? { |passage| passage.text.include?("Tillegg") })
    assert_includes document.passages[1].text, "Sighridh Þorgiulsdottir"
  end

  def test_the_search_form_joins_a_line_end_hyphen
    passage = parse("#{PREFIX}3:710").passages[1]
    assert_includes passage.text, "gø-\nrandhe"
    assert_includes passage.text_normalized, "gørandhe"
  end

  def test_low_german_letter_is_gml
    document = parse("#{PREFIX}5:383")
    assert_equal "gml", document.language
    assert_equal "Kjöbenhavn", document.metadata.fetch("place")
  end

  def test_a_head_starting_on_an_empty_page_still_reads
    document = parse("#{PREFIX}16:185")
    meta = document.metadata
    assert_equal [197, "185.", "19 Marts 1455.", "Strengnes"],
                 [meta.fetch("page"), meta.fetch("number"), meta.fetch("date_line"), meta.fetch("place")]
    assert_equal([198, 199], document.passages.map { |passage| passage.annotations.fetch("page") })
  end

  def test_volume_xxiii_leaves_the_editorial_matter_out_and_is_danish
    document = parse("#{PREFIX}23:538")
    assert_equal "da", document.language
    meta = document.metadata
    %w[regest source_note addendum footnotes].each { |key| refute meta.key?(key), key }
    assert_match(/seventy years/, meta.fetch("editorial_matter"))
    assert_equal "Koldinghus slott", meta.fetch("place")
    assert_equal 1548, meta.fetch("date").fetch("not_before")
  end

  def test_year_envelopes_read_the_editors_figures
    envelope = ->(line) { PARSER.year_envelope(line) }
    assert_equal [1494, 1494], envelope.call("22 Septbr. [14]94.")
    assert_equal [1364, 1380], envelope.call("22 Juli 13[64-80].")
    assert_equal [1480, 1489], envelope.call("7 Septbr. 148..")
    assert_equal [1549, 1549], envelope.call("14 August (15)49.")
    assert_equal [1501, 1600], envelope.call("[Midten av 16. h.å.?]")
    assert_equal [1310, 1311], envelope.call("mell. Aug. 1310 og Aug. 1311.")
    assert_equal [1486, 1491], envelope.call("11 Marts 1486 [1491?]")
    assert_nil envelope.call("10 Decbr.")
  end

  def test_place_lines
    assert_equal ["Oslo", true], PARSER.place("[Oslo.]")
    assert_equal ["Rom, Vatikanet", false], PARSER.place("Rom, Vatikanet.")
    assert_nil PARSER.place("uden Sted.")
    assert_nil PARSER.place("[Uten sted]")
    assert_nil PARSER.place("")
  end

  def test_language_by_family_and_date
    assert_equal "no", ADAPTER.language("nordic", [1400, 1400])
    assert_equal "no", ADAPTER.language("nordic", nil)
    assert_equal "da", ADAPTER.language("nordic", [1526, 1530])
    assert_equal "enm", ADAPTER.language("en", [1439, 1439])
    assert_equal "de", ADAPTER.language("gmh", [1523, 1523])
    assert_equal "und", ADAPTER.language("und", nil)
  end

  def test_the_read_is_declared_for_pricing
    assert_equal({ requests: 19_137, delay: 1.0 }, ADAPTER.fetch_declaration)
  end

  def test_load_twice_is_idempotent
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "diplomatarium-norvegicum", name: "Diplomatarium Norvegicum",
                                        adapter_class: ADAPTER.name, license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 6, first.added
    assert_equal 0, first.errored
    passages = db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 6, second.skipped
    assert_equal passages, db[:passages].count
  ensure
    db&.disconnect
  end

  # --- fetch: the volume lists, then the paced letter lane (no network) -----

  def test_fetch_walks_the_lists_until_an_empty_one_then_reads_the_letters
    stub_request(:get, format(ADAPTER::LIST_URL, 1))
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "map", "volume-01.html")))
    stub_request(:get, format(ADAPTER::LIST_URL, 2))
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "map", "volume-24.html")))
    stub_request(:get, format(ADAPTER::LETTER_URL, "1"))
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "letters", "01", "50.html")))
    stub_request(:get, format(ADAPTER::LETTER_URL, "50"))
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "letters", "15", "13176.html")))
    Dir.mktmpdir do |dir|
      adapter(delay: 0).fetch(dir)
      assert_equal ["volume-01.html"], Dir.children(File.join(dir, "map")), "the empty list is not stored"
      assert File.file?(File.join(dir, "letters", "01", "1.html"))
      refute File.exist?(File.join(dir, "letters", "01", "50.html")), "a page with no letter is not stored"
      ledger = JSON.parse(File.read(File.join(dir, ADAPTER::LEDGER_FILE)))
      assert_equal ["01/50"], ledger.fetch("no-letter")
    end
  end

  def test_a_crawl_start_seeds_the_lists_once
    stub_request(:get, format(ADAPTER::LIST_URL, 1))
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "map", "volume-01.html")))
    stub_request(:get, format(ADAPTER::LIST_URL, 2))
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "map", "volume-24.html")))
    Dir.mktmpdir do |dir|
      assert_match(/1 volume\(s\), 2 letter\(s\)/, adapter(delay: 0).ensure_crawl_census!(dir))
      assert_nil adapter(delay: 0).ensure_crawl_census!(dir)
      refute adapter.paced_crawls(dir).values.first.universe_empty?
      lane = adapter
      assert_equal(%w[01/1 01/50], lane.send(:listed_rows, dir).map { |row| lane.send(:crawl_id, row) })
    end
  end
end
