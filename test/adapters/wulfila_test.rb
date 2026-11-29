# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The Project Wulfila adapter: the Gothic Bible after Streitberg 1919, one
# pinned data.zip. Fixtures are 14 real readings in nine books, cut whole
# from the release's edition.xml with their tokens.xml segments and the
# lemma/grammar records they cite (test/fixtures/wulfila/README.md), plus
# one pinned specimen of the rejected schema grain. Fetch runs against a
# WebMock stub of the zip URL with the sha pin overridden to the stub's own.
class WulfilaTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("wulfila"), "release")
  ZIP_URL = "https://www.wulfila.be/gothic/text/data.zip"
  URN = "urn:nabu:wulfila"

  DOC_URNS = %w[mt mk eph neh sk sign cal].map { |code| "#{URN}:#{code}" }.freeze

  def conformance_adapter
    Nabu::Adapters::Wulfila.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "wulfila"
  end

  # --- manifest -----------------------------------------------------------------

  def test_manifest_carries_the_copyright_page_verbatim
    manifest = Nabu::Adapters::Wulfila.manifest
    assert_equal "wulfila", manifest.id
    assert_equal "nc", manifest.license_class
    assert_equal "wulfila", manifest.parser_family
    assert_includes manifest.license, "The Gothic text, dictionary and facsimile editions reproduced on this " \
                                      "website are based on historical works in the public domain"
    assert_includes manifest.license, "These contributions are freely available for non-commercial use, " \
                                      "provided that appropriate credit is given to the Wulfila project."
  end

  def test_the_pin_is_the_data_zip
    assert_equal "1f6498c8f4e31d984543d4e48e9a448f77f531c823cf98aa6618708428074f73",
                 Nabu::Adapters::Wulfila::RELEASE_SHA256
    assert_equal ZIP_URL, Nabu::Adapters::Wulfila::ZIP_URL
  end

  # --- discover: grains ----------------------------------------------------------

  def test_discover_mints_one_document_per_book_from_upstreams_abbreviations
    assert_equal DOC_URNS, Nabu::Adapters::Wulfila.new.discover(FIXTURES).map(&:id)
  end

  def test_the_schema_grain_is_skipped_by_rule_never_dropped_silently
    skips = Nabu::Adapters::Wulfila.new.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_equal ["schema/notes.rng: a RELAX NG schema — validation grammar, not text"], skips.notes
  end

  def test_a_stray_file_and_an_unknown_book_are_unrecognized
    with_copy do |dir|
      File.write(File.join(dir, "notes.txt"), "x")
      path = File.join(dir, "edition.xml")
      File.write(path, File.read(path).sub('<div type="book" xml:id="B21" n="21">',
                                           '<div type="book" xml:id="B22" n="22">'))
      skips = Nabu::Adapters::Wulfila.new.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert_includes skips.notes, "notes.txt: not a release grain — unrecognized, review"
      assert(skips.notes.any? { |n| n.start_with?("edition.xml book n=22 (B22, Der gotische Kalender): ") })
      assert_equal DOC_URNS - ["#{URN}:cal"], Nabu::Adapters::Wulfila.new.discover(dir).map(&:id)
    end
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty Nabu::Adapters::Wulfila.new.discover(dir).to_a
      assert_equal 0, Nabu::Adapters::Wulfila.new.discovery_skips(dir).skipped_by_rule
    end
  end

  # --- parse: the reading grain ----------------------------------------------------

  def test_one_passage_per_reading_the_first_bare_the_second_by_siglum
    assert_equal %W[#{URN}:mt:5.15 #{URN}:mt:11.25 #{URN}:mt:26.70 #{URN}:mt:26.70.c], urns("mt")
    assert_equal %W[#{URN}:eph:incipit #{URN}:eph:incipit.b #{URN}:eph:4.23 #{URN}:eph:4.23.b], urns("eph")
    assert_equal %W[#{URN}:mk:13.16 #{URN}:mk:explicit], urns("mk")
    assert_equal ["#{URN}:sk:1.1"], urns("sk")
    assert_equal ["#{URN}:cal:10.23"], urns("cal")
  end

  def test_each_reading_names_its_witness_and_segment
    mt = parse("mt")
    first, second = mt.passages.last(2)
    assert_equal({ "reading" => "S220", "witness" => "CA", "type" => "biblical", "var" => "same-incomplete",
                   "pages" => ["37 (fol. 20r)"], "lacuna" => ["end"] }, first.annotations.except("tokens"))
    assert_equal "C", second.annotations["witness"]
    assert_equal "explicit", parse("mk").passages.last.annotations["type"]
  end

  # The text is the project's own gotica.txt rendering of each reading
  # (these lines are verbatim from it): Streitberg's signs kept.
  def test_the_text_is_upstreams_own_rendering_with_streitbergs_signs
    texts = DOC_URNS.flat_map { |urn| parse(urn.split(":").last).map(&:text) }
    assert_includes texts, ". . . . ak ana lukarnastaþin, jah liuteiþ allaim þaim in þamma garda."
    assert_includes texts, "iþ is laugnida faura þaim allaim qiþands: ni wait ƕa qiþis."
    assert_includes texts, "inuh jainamma mela andhaf(jands) . . . ."
    assert_includes texts, ". . . . (h)un(da) (·m·) (·e·) (845). —"
    assert_includes texts, ". . . . «saei fraþjai aiþþau sokjai guþ. allai uswandidedun, samana unbrukjai " \
                           "waurþun», jah ju uf dauþaus atdrusun staua(i)."
    assert_includes texts, "Ik Gudilub ‘dkn’ þo frabauhtaboka fram mis gawaurhta þus ‘dkn’ Alamoda fidwor " \
                           "unkjane hugsis Kaballarja jah (s)killiggans ·rlg· andnam jah ufmelida."
    assert_includes texts, "·kg· þize ana Gutþiudai managaize marwtre jah Friþareikei[kei]s."
  end

  def test_a_word_internal_page_break_is_a_milestone_not_text
    parser = Nabu::Adapters::WulfilaParser.new(<<~XML)
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><div type="book" n="1"><div type="chapter" n="7">
      <ab type="verse" n="12"><app><rdg xml:id="S67" wit="#CA"><w xml:id="T1166"><unclear>tau</unclear><pb ed="CA" n="13 (fol. 7r)" break="no"/>jaina</w><add><w xml:id="T1">ga</w></add></rdg></app></ab>
      </div></div></body></text></TEI>
    XML
    reading = parser.book("1").readings.first
    assert_equal "(tau)jaina <ga>", reading.text
    assert_equal ["13 (fol. 7r)"], reading.pages
  end

  # --- parse: the token layer --------------------------------------------------------

  def test_a_single_analysis_rides_flat_with_its_ambiguous_tags_joined
    tokens = parse("mt").first.annotations.fetch("tokens")
    assert_includes tokens, { "id" => "T6", "form" => "allaim", "lemma" => "alls", "lemma_id" => 215,
                              "pos" => "Adjective",
                              "morph" => "STRONG-MASC-DAT-PLUR|STRONG-FEM-DAT-PLUR|STRONG-NEUT-DAT-PLUR" }
    assert_includes tokens, { "id" => "T1", "form" => "ak", "lemma" => "ak", "lemma_id" => 173, "pos" => "Conjunction" }
  end

  def test_enclisis_rides_as_parts_and_a_homograph_as_candidate_analyses
    inuh = token("mt", "T3313")
    assert_equal [{ "form" => "in", "lemma" => "in", "lemma_id" => 1547, "pos" => "Preposition, +ADG" },
                  { "form" => "uh", "lemma" => "-uh", "lemma_id" => 3112, "pos" => "Particle, clitic" }],
                 inuh["parts"]
    refute inuh.key?("lemma")
    seina = token("mk", "T33702")
    assert_equal(%w[Seina sik seins], seina["analyses"].map { |a| a["lemma"] })
    refute seina.key?("lemma"), "an unresolved homograph carries no flat lemma"
  end

  def test_emendation_var_and_derivation_ride_verbatim
    andhafjands = token("mt", "T3316")
    assert_equal "andhaf(jands)", andhafjands["emendation"]
    assert_equal "present-participle", andhafjands["derivation"]
    assert_equal "missing", token("mt", "T3547")["var"]
    assert_equal({ "id" => "T67328", "form" => "·kg·" }, token("cal", "T67328"), "an unanalysed numeral")
    assert_equal({ "id" => "T51442", "form" => "anuþ~þan~niujaiþ", "var" => "same" }, token("eph", "T51442"))
  end

  # --- parse: document metadata ---------------------------------------------------------

  def test_the_biblical_books_date_by_the_editions_creation_note
    meta = parse("mt").metadata
    assert_equal({ "not_before" => 301, "not_after" => 400, "class" => "composition" },
                 meta["date"].slice("not_before", "not_after", "class"))
    assert_equal "biblical", meta["text_type"]
    assert_equal({ "C" => 1, "CA" => 3 }, meta["witnesses"])
    assert_equal "Matthaeus", meta["head"]
    assert_equal "Matthew", parse("mt").title
    assert_equal "got", parse("mt").language
  end

  def test_the_minor_fragments_carry_their_own_type_and_no_date
    { "sk" => "skeireins", "sign" => "signature", "cal" => "calendar" }.each do |code, type|
      meta = parse(code).metadata
      assert_equal type, meta["text_type"]
      refute meta.key?("date"), "#{code}: upstream dates the Bible translation only"
    end
    assert_equal "biblical", parse("eph").metadata["text_type"], "the incipit frames, it is not a type"
  end

  def test_every_text_type_folds_in_the_kind_map
    map = YAML.safe_load_file(File.expand_path("../../config/kind_map.yml", __dir__)).dig("sources", "wulfila")
    assert_equal "text_type", map["metadata"]
    types = DOC_URNS.map { |urn| parse(urn.split(":").last).metadata["text_type"] }.uniq
    assert_empty types - map["map"].keys
  end

  def test_idempotent_two_parses_are_identical
    view = ->(document) { document.map { |p| [p.urn, p.text, p.annotations] } }
    assert_equal view.call(parse("eph")), view.call(parse("eph"))
  end

  # --- the alignment hub: a sibling edition of PROIEL gothic-nt ------------------------

  def test_the_nt_hub_carries_the_seventeen_gothic_books_beside_proiel
    registry = Nabu::AlignmentRegistry.load(File.expand_path("../../config/alignments.yml", __dir__))
    nt = registry.work("nt")
    witness = nt.witnesses.find { |w| w.label == "Wulfila (Gothic, Streitberg)" }
    refute_nil witness
    assert_equal "cts-verse", witness.extractor
    assert_equal 17, witness.document_urns.size
    assert_equal "PHILEM", witness.book_for("#{URN}:phm")
    refute_nil(nt.witnesses.find { |w| w.document_urns == ["urn:nabu:proiel:gothic-nt"] })
    minted = Nabu::Adapters::Wulfila::BOOKS.values.map { |code, _| "#{URN}:#{code}" }
    urns = registry.works.flat_map { |work| work.witnesses.flat_map(&:document_urns) }.grep(/\A#{URN}:/)
    assert_empty urns - minted, "no hub urn dangles"
    refute_includes urns, "#{URN}:neh", "Nehemiah has no ot work token"
  end

  # --- store: idempotent double-load -----------------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "wulfila", name: "Wulfila", adapter_class: "Nabu::Adapters::Wulfila",
                                        license_class: "nc")
    adapter = Nabu::Adapters::Wulfila.new
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 7, first.added
    assert_equal 0, first.errored
    assert_equal 14, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 0, second.errored
    assert_equal 7, second.skipped, "a byte-identical reload skips every document"
    assert_equal 14, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry --------------------------------------------------------------------------

  def test_registry_resolves_wulfila_unwired_on_a_manual_policy
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["wulfila"]
    refute_nil entry, "wulfila must be registered in config/sources/"
    assert_equal Nabu::Adapters::Wulfila, entry.adapter_class
    assert_equal Nabu::Adapters::Wulfila.manifest, entry.manifest
    assert_equal "manual", entry.sync_policy
    refute entry.wired, "wired: false until the first real sync is verified"
  end

  # --- fetch -----------------------------------------------------------------------------

  def test_fetch_downloads_verifies_the_pin_and_unpacks_the_zip_root
    body = zip_body
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      adapter = Nabu::Adapters::Wulfila.new(pin: Digest::SHA256.hexdigest(body))
      report = adapter.fetch(dir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert File.exist?(File.join(dir, "edition.xml")), "the zip root maps onto the workdir"
      assert_equal DOC_URNS, adapter.discover(dir).map(&:id)
      assert_equal 0, adapter.discovery_skips(dir).unrecognized, "the fetch state file is not a grain"
    end
  end

  def test_fetch_rejects_a_sha_drift_loudly
    stub_request(:get, ZIP_URL).to_return(status: 200, body: zip_body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Wulfila.new.fetch(dir) }
      assert_match(/pin/, error.message)
      assert_empty Dir.children(dir), "a failed pin never touches the tree"
    end
  end

  private

  def parse(code)
    adapter = Nabu::Adapters::Wulfila.new
    adapter.parse(adapter.discover(FIXTURES).find { |r| r.id == "#{URN}:#{code}" })
  end

  def urns(code) = parse(code).map(&:urn)

  def token(code, id)
    parse(code).flat_map { |p| p.annotations.fetch("tokens") }.find { |t| t["id"] == id }
  end

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  # A real-fixture zip shaped like the release: the data files at its root.
  def zip_body
    Dir.mktmpdir do |staging|
      zip = File.join(staging, "data.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, ".", chdir: FIXTURES)
      File.binread(zip)
    end
  end
end
