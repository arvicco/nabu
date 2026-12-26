# frozen_string_literal: true

require "test_helper"
require "digest"
require "tmpdir"
require "zlib"

# The shorto-mkcd adapter: H. L. Shorto's Mon-Khmer Comparative Dictionary
# (Pacific Linguistics 579), one PDF shelf in mkh-pro. The fixture is a
# `mutool merge` trim of thirteen real pages (test/fixtures/shorto-mkcd/
# README.md) with its stext extraction recorded, so the suite never depends
# on mutool; one live test checks the recording against mutool where it is
# installed. Dictionary sources skip the passage conformance suite (the
# baxter-sagart precedent).
class ShortoMkcdTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("shorto-mkcd")
  KLASS = Nabu::Adapters::ShortoMkcd

  RECORDED = Nokogiri::XML(Zlib.gunzip(File.binread(File.join(FIXTURES, "pl579.stext.xml.gz"))))
                     .xpath("//page").map(&:to_xml).freeze

  # The trim: 1 = PDF p. 1 (the cover, front-matter grain), 2–8 = Part 3
  # (book pp. 69, 70, 80, 94, 186, 298, 531), 9 = Appendix A's first page
  # (532), 10–11 = Appendix B (559, 571), 12 = Appendix C (the index, 572),
  # 13 = PDF p. 646 (the second copy's cover).
  PARTS = [
    KLASS::Part.new(key: "3", pages: 2..8, appendix: nil),
    KLASS::Part.new(key: "A", pages: 9..9, appendix: "South Bahnaric comparisons"),
    KLASS::Part.new(key: "B", pages: 10..11, appendix: "Palaungic comparisons")
  ].freeze

  def fake_extract
    lambda do |_path, pages|
      first, last = pages.split("-").map { Integer(_1, 10) }
      "<document>#{RECORDED[(first - 1)..(last - 1)].join}</document>"
    end
  end

  def adapter(chunk_pages: 3)
    KLASS.new(extract: fake_extract, parts: PARTS, chunk_pages: chunk_pages,
              folio_offset: nil)
  end

  def parsed
    @parsed ||= begin
      a = adapter
      a.parse(a.discover(FIXTURES).first)
    end
  end

  def entry(id) = parsed.entries.find { |e| e.entry_id == id } || flunk("#{id} missing")

  # --- manifest + registry ----------------------------------------------------

  def test_manifest_takes_the_narrower_licence_and_credits_shorto_and_the_editors
    manifest = KLASS.manifest
    assert_equal "shorto-mkcd", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "\"CC BY-SA 4.0\""
    assert_includes manifest.license, "Attribution 4.0 International"
    assert_match(%r{doi:10\.15144/PL-579}, manifest.license)
    assert_includes manifest.credit, "Paul Sidwell"
    assert_equal :dictionary, KLASS.content_kind
  end

  def test_registry_row_is_wired_manual_on_the_southeast_asian_and_etymology_desks
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    row = registry["shorto-mkcd"]
    refute_nil row, "config/sources/ must register shorto-mkcd"
    assert_equal KLASS, row.adapter_class
    assert row.wired, "wired after the verified first sync"
    assert_equal "manual", row.sync_policy
  end

  # --- grains -------------------------------------------------------------------

  def test_one_shelf_in_proto_mon_khmer
    refs = adapter.discover(FIXTURES).to_a
    assert_equal ["shorto-mkcd:579"], refs.map(&:id)
    assert_equal %w[shorto-mkcd mkh-pro], [parsed.slug, parsed.language]
  end

  def test_the_rejected_page_grains_are_skipped_by_rule_and_the_census_rides_the_skips
    a = adapter
    a.parse(a.discover(FIXTURES).first)
    skips = a.discovery_skips(FIXTURES)
    notes = skips.notes.join("\n")
    assert_match(/PDF pp\. 1–114, cover, front matter/, notes)
    assert_match(/PDF pp\. 618–645, Appendix C/, notes)
    assert_match(/PDF pp\. 646–1288, the second copy/, notes)
    assert_match(/50 etymon entries, 14 cross-reference entries from 8 pointer blocks/, notes)
    assert_equal 114 + 28 + 643, skips.skipped_by_rule
  end

  def test_every_head_on_the_sample_pages_is_an_entry
    etyma = parsed.entries.reject { |e| e.annotations["shape"] }
    assert_equal 50, etyma.size
    assert_equal %w[1 2 3 4 5 6 6a 7], etyma.first(8).map(&:entry_id)
    ids = parsed.map(&:entry_id)
    assert_equal ids.uniq, ids
    assert_includes ids, "105", "a head set at the paragraph indent still opens its entry"
    assert_includes ids, "538(I)"
    assert_includes ids, "538(II)"
    assert_equal %w[A1 A1a A2 A3 A4 A5 A6], etyma.map(&:entry_id).grep(/\AA/)
  end

  def test_a_page_gap_closes_the_open_entry
    seven = entry("7").body
    assert seven.end_with?("p. 70"), "the last entry of page 70 ends there"
    refute_includes seven, "Stieng sɒːu", "page 80's lines never glue onto page 70's last entry"
  end

  # --- the entry -----------------------------------------------------------------

  def test_head_reconstructions_gloss_and_the_daggers
    one = entry("1")
    assert_equal "ʔiʔ", one.headword
    assert_equal "we", one.gloss
    assert_equal %w[*ʔiʔ *hiʔ], one.annotations["reconstructions"]
    assert_equal %w[A B], one.annotations["etymologies"]
    refute one.annotations.key?("munda")
    two = entry("2")
    assert two.annotations["munda"], "† — a Munda cognate cited"
    assert two.annotations["austronesian"], "‡ — an Austronesian cognate cited"
    assert_equal "[ ]ʔaʔ", entry("4").headword, "a gap in the reconstruction stays in the headword"
    assert_equal "ʔaʔ", entry("4").headword_folded
  end

  def test_the_fold_drops_uncertainty_brackets_and_the_appendix_glottal_stop
    assert_equal "ʔoʔ", entry("5").headword_folded
    assert_equal "mpɔʔ", entry("105").headword_folded
    assert_equal "t1aʔ", entry("B4").headword_folded, "Appendix B prints Ɂ for Shorto's ʔ"
  end

  def test_the_body_keeps_every_paragraph_and_the_page
    body = entry("1045").body
    assert body.start_with?("†‡1045 *mat eye.\n(Mon, Katuic, Bahnaric")
    assert_includes body, "\nSora 'mʔoːd-ən"
    assert_includes body, "\nProto-Austronesian *mat2a: Malay mata"
    assert body.end_with?("p. 298")
  end

  def test_reflexes_carry_language_codes_where_the_registry_or_iso_has_one
    reflexes = entry("1045").reflexes
    old_mon = reflexes.find { |r| r.lang_name == "Old Mon" }
    assert_equal %w[omx omx mat mat], [old_mon.lang_code, old_mon.language, old_mon.word, old_mon.word_folded]
    viet = reflexes.select { |r| r.language == "vie" }.map(&:word)
    assert_equal %w[mặt mắt], viet
    biat = reflexes.find { |r| r.lang_name == "Biat" }
    assert_equal "shorto-mkcd-biat", biat.lang_code
    assert_nil biat.language, "a name without a code is display-only"
    shared = reflexes.select { |r| r.word == "mat" }.map(&:lang_name)
    assert_includes shared, "Chrau", "a list of names shares the next form"
    assert_includes shared, "Halang"
    refute(reflexes.any? { |r| r.word.start_with?("/") }, "the phonemic reading /mɔt/ is not a reflex")
  end

  def test_old_khmer_and_the_loans_under_shortos_arrow
    reflexes = entry("538(I)").reflexes
    old_khmer = reflexes.find { |r| r.language == "okz" }
    assert_equal %w[jeṅ jen], [old_khmer.word, old_khmer.word_folded]
    thai = reflexes.find { |r| r.lang_name == "Thai" }
    assert thai.borrowed, "→ Thai: a loanword into Thai"
    kuy = reflexes.select { |r| r.lang_name == "Kuy" }
    assert_equal [true, false], kuy.map(&:borrowed), "the loan scope closes with its parenthesis"
    stieng = reflexes.select { |r| r.lang_name == "Stieng" }.map(&:word)
    assert_equal %w[jɒːŋ jɔːŋ], stieng, "a parenthesis after the name does not lose it"
    refute(reflexes.any? { |r| r.word.start_with?("*") }, "intermediate reconstructions are not reflexes")
  end

  def test_middle_mon_reflexes_reach_the_registry_stage
    reflexes = entry("538(I)").reflexes
    middle = reflexes.find { |r| r.lang_name == "Middle Mon" }
    assert_equal %w[mkh-mmn mkh-mmn dayoṅ], [middle.lang_code, middle.language, middle.word],
                 "Shorto cites Old and Middle Mon from his dictionary of the inscriptions to the 16th century"
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    assert_equal "mnw:mid", lects.resolve(middle.language), "the registry's codemap row"
    modern = reflexes.find { |r| r.lang_name == "Modern Mon" }
    assert_equal "mnw", modern.language
  end

  def test_cross_references_resolve_by_etymon_number
    refs = entry("6").crossrefs.map(&:target_id)
    assert_equal %w[79 A1 1435a], refs
    assert_equal "*[d][ɔ]ʔ", entry("6").crossrefs.first.target
  end

  def test_pointer_blocks_mint_cross_reference_entries
    pointer = entry("see:*.rʔaʔ")
    assert_equal "cross-reference", pointer.annotations["shape"]
    assert_equal "rʔaʔ", pointer.headword_folded
    xref = pointer.crossrefs.first
    assert_equal ["see", "13", "*[r][n]ʔaʔ"], [xref.kind, xref.target_id, xref.target]
    hu = entry("see:*hu(u)h")
    assert_equal "1958", hu.crossrefs.first.target_id, "one block, several variant forms"
  end

  def test_the_appendices_are_marked
    assert_equal "South Bahnaric comparisons", entry("A1").annotations["appendix"]
    assert_equal "Palaungic comparisons", entry("B122").annotations["appendix"]
    assert_equal 532, entry("A1").annotations["page"]
  end

  def test_chunking_does_not_change_the_result
    one = adapter(chunk_pages: 40)
    assert_equal one.parse(one.discover(FIXTURES).first).map(&:entry_id), parsed.map(&:entry_id)
  end

  # --- conformance ----------------------------------------------------------------

  def test_output_is_nfc_and_stable
    parsed.each do |e|
      assert e.headword.unicode_normalized?(:nfc), e.entry_id
      assert e.body.unicode_normalized?(:nfc), e.entry_id
    end
    again = adapter
    doc = again.parse(again.discover(FIXTURES).first)
    assert_equal(parsed.map { |e| Nabu::Store::ContentHash.dictionary_entry(e) },
                 doc.map { |e| Nabu::Store::ContentHash.dictionary_entry(e) })
  end

  # --- DictionaryLoader contract ----------------------------------------------------

  def loader_setup
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: "shorto-mkcd", name: "Shorto MKCD", adapter_class: "Nabu::Adapters::ShortoMkcd",
      license: "CC BY-SA 4.0", license_class: "attribution", upstream_url: KLASS::URL, enabled: false
    )
    [db, Nabu::Store::DictionaryLoader.new(db: db, source: source)]
  end

  def test_loading_twice_is_idempotent_and_the_reflexes_persist
    db, loader = loader_setup
    first = loader.load_from(adapter, workdir: FIXTURES)
    assert_equal [64, 0], [first.added, first.errored]
    second = loader.load_from(adapter, workdir: FIXTURES)
    assert_equal [0, 64], [second.added, second.skipped]
    assert_equal [1], db[:dictionary_entries].select_map(:revision).uniq
    mat = db[:dictionary_entries].where(entry_id: "1045").first
    assert_equal "urn:nabu:dict:shorto-mkcd:1045", mat[:urn]
    assert_equal 22, db[:dictionary_reflexes].where(dictionary_entry_id: mat[:id]).count
  end

  def test_define_and_etym_reach_the_reconstruction
    db, loader = loader_setup
    loader.load_from(adapter, workdir: FIXTURES)
    hits = Nabu::Query::Etym.new(catalog: db, lects: nil).run("jeṅ", lang: "okz")
    assert_includes hits.map(&:headword), "*juŋ", "Old Khmer jeṅ walks up to *juŋ 'foot, leg'"
    viet = Nabu::Query::Etym.new(catalog: db, lects: nil).run("mặt", lang: "vie")
    assert_equal ["urn:nabu:dict:shorto-mkcd:1045"], viet.map(&:urn)
    direct = Nabu::Query::Etym.new(catalog: db, lects: nil).run("*mat")
    assert_includes direct.map(&:headword), "*mat"
  end

  # --- fetch -----------------------------------------------------------------------

  def test_fetch_lands_the_pdf_and_verifies_the_pin
    body = stub_pdf
    Dir.mktmpdir do |dir|
      KLASS.new(pin: Digest::SHA256.hexdigest(body)).fetch(dir)
      assert_equal body, File.binread(File.join(dir, KLASS::DIR, KLASS::FILE))
    end
  end

  def test_fetch_aborts_on_sha_drift_with_the_tree_untouched
    stub_pdf
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { KLASS.new.fetch(dir) }
      assert_match(/drifted.*re-pin/, error.message)
      assert_empty Dir.glob(File.join(dir, "**", "*.pdf"))
    end
  end

  def test_the_pin_is_the_fixture_readmes
    assert_includes File.read(File.join(FIXTURES, "README.md")), KLASS::SHA256
  end

  # --- live mutool (present on the owner's box) ------------------------------------

  def test_real_mutool_extraction_agrees_with_the_recording
    skip "mutool not on PATH — the recorded extraction carries the suite" unless mutool_available?

    live = KLASS.new(parts: PARTS, chunk_pages: 3, folio_offset: nil)
    assert_equal parsed.to_a, live.parse(live.discover(FIXTURES).first).to_a
  end

  private

  def stub_pdf
    body = File.binread(File.join(FIXTURES, KLASS::DIR, KLASS::FILE))
    stub_request(:get, KLASS::URL).to_return(status: 200, body: body)
    body
  end

  def mutool_available?
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? { |d| File.executable?(File.join(d, "mutool")) }
  end
end
