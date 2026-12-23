# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# The Glossarium Græco-Arabicum: one grc dictionary shelf, one entry per
# Greek–Arabic word record, documents = the Greek works' record files.
# Real fixtures (test/fixtures/glossga/README.md): the first 20 records
# (Aelianus, Tactica theoria) as the fetch lands them, and the whole
# sources and authors listings. A dictionary shelf serves entries, not
# passages, so the passage conformance suite is mirrored for the
# dictionary shape (the leme stance): manifest, discover round-trip,
# entry-id uniqueness and stability, NFC, the DictionaryLoader contract.
class GlossgaTest < Minitest::Test
  include StoreTestDB

  ADAPTER = Nabu::Adapters::Glossga

  def fixtures = Nabu::TestSupport.fixtures("glossga")

  def document
    @document ||= begin
      adapter = ADAPTER.new
      adapter.parse(adapter.discover(fixtures).first)
    end
  end

  def entry(id) = document.entries.find { |e| e.entry_id == id }

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(fixtures, "."), dir)
      yield dir
    end
  end

  # The held read's shape: a copy of the fixture with the held-read
  # specimens (held/records/, kept apart so records/100001.jsonl stays
  # exactly what the fetch lands) appended to their work files — the
  # Aelian file then reads as the held read's first 21 lines.
  def with_held_read
    with_copy do |dir|
      Dir.glob(File.join(fixtures, "held", "records", "*.jsonl")).each do |specimen|
        File.open(File.join(dir, "records", File.basename(specimen)), "a") { |io| io.write(File.read(specimen)) }
      end
      yield dir
    end
  end

  # Rewrites the fixture's record file through +block+ (record → record or
  # nil to drop) and parses it.
  def parse_rewritten(dir, &block)
    path = File.join(dir, "records", "100001.jsonl")
    records = File.readlines(path).filter_map { |line| block.call(JSON.parse(line)) }
    File.write(path, records.map { |r| "#{JSON.generate(r)}\n" }.join)
    adapter = ADAPTER.new
    adapter.parse(adapter.discover(dir).first)
  end

  def test_manifest_carries_the_verbatim_licence
    manifest = ADAPTER.manifest
    assert_equal "glossga", manifest.id
    assert_match(/"license":\{"name":"CC BY 4\.0"/, manifest.license)
    assert_match(/"attribution":"Glossarium Græco-Arabicum, Berlin-Brandenburg Academy of Sciences and Humanities"/,
                 manifest.license)
    assert_match(/Telota DH is licensed under CC BY 4\.0/, manifest.license)
    assert_equal "attribution", manifest.license_class
    assert_equal "glossga-json", manifest.parser_family
    assert_equal :dictionary, ADAPTER.content_kind
    assert_equal [], ADAPTER.materialized_paths
  end

  def test_discover_yields_one_ref_per_work_file_and_nothing_before_a_fetch
    refs = ADAPTER.new.discover(fixtures).to_a
    assert_equal %w[glossga:100001 glossga:100002], refs.map(&:id)
    assert(refs.all? { |r| r.source_id == "glossga" })
    Dir.mktmpdir { |empty| assert_empty ADAPTER.new.discover(empty).to_a }
  end

  def test_one_grc_shelf_one_entry_per_record
    assert_equal "glossga", document.slug
    assert_equal "grc", document.language
    assert_equal 20, document.size
    # Upstream's first page skips 100016 and 100020 (ids are not dense).
    assert_equal %w[100001 100002 100003 100004 100005 100006 100007 100008 100009 100010 100011 100012 100013
                    100014 100015 100017 100018 100019 100021 100022], document.entries.map(&:entry_id)
  end

  # Upstream's Greek arrives decomposed (not NFC) on most records — the
  # fixture keeps those bytes; key_raw keeps them, the display text and
  # the fold are NFC.
  def test_non_nfc_greek_is_normalized_at_the_boundary_and_kept_raw_in_key_raw
    raw = JSON.parse(File.readlines(File.join(fixtures, "records", "100001.jsonl")).first)["gr_lexeme"]
    refute raw.unicode_normalized?(:nfc), "the fixture holds upstream's decomposed bytes"
    right = entry("100001")
    assert_equal raw, right.key_raw
    assert_equal raw.unicode_normalize(:nfc), right.headword
    assert right.headword.unicode_normalized?(:nfc)
  end

  # Record 100001: δεξιός → يمين at Aelian. Tact. 384b21 / Arabic 23.5.
  def test_a_record_renders_both_sides_with_their_loci
    right = entry("100001")
    assert_equal "δεξιός", right.headword
    assert_equal Nabu::Normalize.search_form("δεξιός", language: "grc"), right.headword_folded
    assert_equal "يمين", right.gloss
    assert_equal ["δεξιός adj. → يمين, noun, root ymn",
                  "Greek: ἐκ δεξιων — Aelian. Tact. 384b21",
                  "Arabic: ilā ǧihati l-yamīni — Arabic edition 23.5",
                  "Work: Aelian. Tact. = Tactica theoria; by Aelianus Tacticus (1st – 2nd century AD)"],
                 right.body.lines(chomp: true)
    assert_equal([["Aelian. Tact. 384b21", nil, "Aelian. Tact. 384b21"]],
                 right.citations.map { |c| [c.urn_raw, c.cts_work, c.label] })
  end

  # Record 100006 carries both quotations and a Greek annotation; 100010
  # the editor's Arabic note.
  def test_quotations_and_annotations_ride_the_body
    fitting = entry("100006").body.lines(chomp: true)
    assert_equal "Greek: συμμέτρως (adv.) — Aelian. Tact. 266b16", fitting[1]
    assert_equal "Greek text: ὁρίσαι συμμέτρως καὶ εὐχρήστως ἔχοντα", fitting[2]
    assert_equal "Arabic: Arabic edition 10.11", fitting[3]
    assert_equal "Arabic text: ḥattā taṣīra lahum hayʾatun malīḥatun ḥasanatun", fitting[4]
    assert_equal "Arabic: ḥadda bihī (ḥadda bihī corr. Wüstenfeld : ǧarrabahū ed.) — Arabic edition 11.7",
                 entry("100010").body.lines(chomp: true)[2]
  end

  def test_annotations_carry_the_root_in_arabic_script_and_the_record_facts
    annotations = entry("100010").annotations
    assert_equal "حدد", annotations["root"]
    assert_equal "ḥdd", annotations["root_dmg"]
    assert_equal({ "greek_pos" => "noun", "arabic_pos" => "verb", "arabic_lexeme" => "حدّ", "arabic_stem" => 1,
                   "work" => "Aelian. Tact.", "work_title" => "Tactica theoria",
                   "greek_authors" => ["Aelianus Tacticus"], "arabic_reference" => "11.7" },
                 annotations.slice("greek_pos", "arabic_pos", "arabic_lexeme", "arabic_stem", "work", "work_title",
                                   "greek_authors", "arabic_reference"))
    assert_match(%r{\Ahttps://digilib\.bbaw\.de/digilib/Scaler\?fn=/projects/glossga/Aelian\.Tact/},
                 annotations["filecard"])
    refute annotations.key?("translators"), "the Aelian source links no Arabic-background person"
  end

  # A record without a Greek part of speech (100007's key is absent on the
  # wire for some records) simply carries none.
  def test_a_missing_part_of_speech_is_absent_not_invented
    with_copy do |dir|
      doc = parse_rewritten(dir) { |r| r.except("greek_pos") }
      right = doc.entries.first
      refute right.annotations.key?("greek_pos")
      assert_equal "δεξιός → يمين, noun, root ymn", right.body.lines(chomp: true).first
    end
  end

  # The translators come from the sidecars: a work's linked persons split
  # by upstream's own background field, with their lifespans.
  def test_translators_and_their_lifespans_come_from_the_sidecars
    with_copy do |dir|
      doc = parse_rewritten(dir) { |r| r.merge("source" => r["source"].merge("id" => 100_014)) }
      right = doc.entries.first
      assert_equal ["Isḥāq b. Ḥunayn"], right.annotations["translators"]
      assert_equal ["Isḥāq b. Ḥunayn (c. 830 – c. 910/11 AD)"], right.annotations["translator_lifespans"]
      assert_equal ["Aristotle"], right.annotations["greek_authors"]
      assert_match(%r{; by Aristotle \(384 – 322 BC\); Arabic by Isḥāq b\. Ḥunayn \(c\. 830 – c\. 910/11 AD\)\z},
                   right.body.lines(chomp: true).last)
    end
    context = ADAPTER::Context.new(fixtures)
    assert_equal([["Aristotle"], ["Isḥāq b. Ḥunayn", "Eustathios", "Abū Bišr Mattā"]],
                 context.persons(100_022).map { |people| people.map { |p| p["full_name"].unicode_normalize(:nfc) } })
  end

  def test_the_expression_stands_in_for_an_empty_lexeme_and_no_greek_skips_by_rule
    with_copy do |dir|
      doc = parse_rewritten(dir) do |r|
        case r["id"]
        when 100_001 then r.merge("gr_lexeme" => nil)
        when 100_002 then r.merge("gr_lexeme" => " ", "gr_expression" => nil)
        else r
        end
      end
      assert_equal "ἐκ δεξιων", doc.entries.find { |e| e.entry_id == "100001" }.headword
      assert_nil doc.entries.find { |e| e.entry_id == "100002" }, "a record with no Greek mints no entry"
      assert_equal 19, doc.size
    end
  end

  def test_an_unmappable_root_keeps_the_dmg_but_claims_no_arabic_root
    with_copy do |dir|
      doc = parse_rewritten(dir) { |r| r["id"] == 100_001 ? r.merge("ar_root" => "y?n") : r }
      annotations = doc.entries.first.annotations
      assert_equal "y?n", annotations["root_dmg"]
      refute annotations.key?("root")
    end
  end

  def test_a_missing_sidecar_quarantines_the_document
    with_copy do |dir|
      File.delete(File.join(dir, "authors.json"))
      adapter = ADAPTER.new
      error = assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
      assert_match(/authors sidecar missing/, error.message)
    end
  end

  def test_entry_ids_are_unique_and_stable_and_the_text_is_nfc
    snapshot = -> { ADAPTER.new.then { |a| a.discover(fixtures).flat_map { |r| a.parse(r).map(&:entry_id) } } }
    first = snapshot.call
    assert_equal first.uniq, first
    assert_equal first, snapshot.call
    document.entries.each do |e|
      refute_empty e.body
      assert e.headword.unicode_normalized?(:nfc)
      assert e.body.unicode_normalized?(:nfc)
    end
  end

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: "glossga", name: "glossga", adapter_class: ADAPTER.name,
      license: ADAPTER.manifest.license, license_class: "attribution"
    )
    with_held_read do |workdir|
      load = -> { Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(ADAPTER.new, workdir: workdir) }
      load.call
      urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
      load.call
      assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
      assert_equal 21, urns.size, "20 Aelian entries + 101051; the two headwordless records mint none"
      assert_equal "urn:nabu:dict:glossga:100001", urns.first.first
    end
    assert_equal 1, db[:dictionaries].count
  end

  # The two record classes that mint no entry, pinned by real specimens:
  # 100023 (the Aelian file's 21st record) is an empty file card — no
  # word on either side, only the card image; 101152 (from the
  # Alexander work file) carries an Arabic word (دعا, root dʿw) whose
  # Greek side was never keyed. Both are skipped by rule and counted.
  def test_headwordless_records_are_counted_discovery_skips
    adapter = ADAPTER.new
    with_held_read do |workdir|
      by_doc = adapter.discover(workdir).to_h { |ref| [ref.id, adapter.parse(ref).map(&:entry_id)] }
      assert_equal ["101051"], by_doc["glossga:100002"]
      assert_equal 20, by_doc["glossga:100001"].size
      refute_includes by_doc["glossga:100001"], "100023"
      skips = adapter.discovery_skips(workdir)
      assert_equal 2, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
      assert_equal ["1 word record(s) with an Arabic word but no Greek lexeme or expression skipped by rule — " \
                    "the card's Greek side was never keyed, so no Greek headword files it",
                    "1 word record(s) with no word on either side skipped by rule — empty file cards " \
                    "(1 carrying only the card image)"],
                   skips.notes
    end
    Dir.mktmpdir { |empty| assert_equal 0, adapter.discovery_skips(empty).skipped_by_rule }
  end

  # Upstream's own counts, as the fixtures hold them: meta.total 108,459;
  # the 80 works' words_count sum to 108,456 (three records name no work).
  def test_upstream_advertised_counts_reconcile_as_recorded
    page = JSON.parse(File.read(File.join(fixtures, "api", "words-page-1-limit-20.json")))
    assert_equal 108_459, page.dig("meta", "total")
    sources = JSON.parse(File.read(File.join(fixtures, "sources.json")))
    assert_equal 80, sources.dig("meta", "total")
    assert_equal(108_456, sources["data"].sum { |s| s["words_count"] })
    authors = JSON.parse(File.read(File.join(fixtures, "authors.json")))["data"]
    assert_equal({ "greek" => 25, "arabic" => 13 }, authors.map { |a| a["background"] }.tally)
  end

  def test_registry_row_is_wired_with_manual_sync_policy
    entry = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))["glossga"]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert_equal "manual", entry.sync_policy
    assert entry.wired, "wired since the first real sync was verified"
  end

  def test_the_probe_is_liveness_only_on_the_api_index
    target = ADAPTER.http_probe_targets.first
    assert_equal :http_zip, ADAPTER.remote_probe_strategy
    assert target.liveness_only
    assert_equal "https://glossga.bbaw.de/api", target.zip_url
  end

  def test_the_facet_map_projects_root_pos_work_and_persons_unkeyed
    map = Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    assert_equal({ "root" => "root", "greek_pos" => "word_class", "work" => "work",
                   "greek_authors" => "author", "translators" => "translator" },
                 map.entry_fields_for("glossga"))
    assert_nil map.entry_keys_for("glossga"), "the root stays out of define --root until ranked"
  end
end
