# frozen_string_literal: true

require "test_helper"
require "digest"
require "fileutils"
require "tmpdir"
require "zlib"

# The jenner-khmer adapter: P. N. Jenner's dictionaries of Pre-Angkorian
# and Angkorian Khmer (Pacific Linguistics 597, 598), two PDF shelves in
# okz. The fixtures are `mutool merge` trims of real pages
# (test/fixtures/jenner-khmer/README.md) with their stext extraction
# recorded, so the suite never depends on mutool; one live test checks the
# recording against mutool where it is installed. Dictionary sources skip
# the passage conformance suite (the baxter-sagart precedent).
class JennerKhmerTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("jenner-khmer")
  KLASS = Nabu::Adapters::JennerKhmer

  def self.recorded_pages(name)
    xml = Zlib.gunzip(File.binread(File.join(FIXTURES, name)))
    Nokogiri::XML(xml).xpath("//page").map(&:to_xml)
  end

  RECORDED = { "597" => recorded_pages("pl597.stext.xml.gz"), "598" => recorded_pages("pl598.stext.xml.gz") }.freeze

  # The trims: 597 = PDF p. 4 (front matter) + pp. 29–31 (folios 1–3);
  # 598 = pp. 24–25 (folios 1–2), p. 312 (folio 289), p. 801 (folio 778).
  VOLUMES = KLASS::VOLUMES.map { |v| v.with(body_pages: v.key == "597" ? 2..4 : 1..4) }.freeze

  def fake_extract
    lambda do |path, pages|
      first, last = pages.split("-").map { Integer(_1, 10) }
      key = path.include?("597") ? "597" : "598"
      "<document>#{RECORDED.fetch(key)[(first - 1)..(last - 1)].join}</document>"
    end
  end

  def adapter(chunk_pages: 2) = KLASS.new(extract: fake_extract, volumes: VOLUMES, chunk_pages: chunk_pages)

  def parsed(key)
    @parsed ||= {}
    @parsed[key] ||= begin
      a = adapter
      a.parse(a.discover(FIXTURES).find { |r| r.metadata["volume"] == key })
    end
  end

  def entry(key, id) = parsed(key).entries.find { |e| e.entry_id == id } || flunk("#{id} missing from #{key}")

  # --- manifest + registry ----------------------------------------------------

  def test_manifest_takes_the_narrower_licence_and_credits_jenner
    manifest = KLASS.manifest
    assert_equal "jenner-khmer", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "\"CC BY-SA 4.0\""
    assert_includes manifest.license, "Attribution 4.0 International"
    assert_match(%r{doi:10\.15144/PL-597}, manifest.license)
    assert_equal :dictionary, KLASS.content_kind
  end

  def test_registry_row_is_unwired_manual_on_the_southeast_asian_desk
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    row = registry["jenner-khmer"]
    refute_nil row, "config/sources/ must register jenner-khmer"
    assert_equal KLASS, row.adapter_class
    refute row.wired, "wired: false until the first real sync is verified"
    assert_equal "manual", row.sync_policy
  end

  # --- grains -------------------------------------------------------------------

  def test_one_shelf_per_volume_in_old_khmer
    refs = adapter.discover(FIXTURES).to_a
    assert_equal %w[jenner-khmer:597 jenner-khmer:598], refs.map(&:id)
    assert_equal %w[jenner-preangkorian okz], [parsed("597").slug, parsed("597").language]
    assert_equal %w[jenner-angkorian okz], [parsed("598").slug, parsed("598").language]
  end

  def test_the_front_matter_is_skipped_by_rule
    a = adapter
    a.parse(a.discover(FIXTURES).first)
    skips = a.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_match(/597 Jenner\.pdf: PDF pp\. 1–1 front matter \(1 pages\) skipped by rule/, skips.notes.join("\n"))
  end

  def test_every_head_on_the_sample_pages_is_an_entry
    assert_equal 20, parsed("597").count, "folios 1–3 of the pre-Angkorian dictionary"
    assert_equal 15, parsed("598").count, "folios 1–2, 289 and 778 of the Angkorian dictionary"
    ids = parsed("597").map(&:entry_id)
    assert_equal ids.uniq, ids
  end

  def test_a_page_gap_closes_the_open_entry
    kanval = entry("598", "kaṅval")
    refute_includes kanval.body, "kuruṅ ni", "folio 289's opening lines never glue onto folio 2's last entry"
  end

  # --- the entry -----------------------------------------------------------------

  def test_homonyms_variants_pronunciation_and_etymology
    ka = entry("597", "ka^1")
    assert_equal "ka", ka.headword
    assert_equal 1, ka.annotations["homonym"]
    assert_equal %w[ka¹ *ko¹ *kar¹], ka.annotations["variants"]
    assert_equal "/kɔː/", ka.annotations["pronunciation"]
    assert_match(/\A\[Angkorian ka /, ka.annotations["etymology"])
    assert_equal "v.intr.", ka.annotations["word_class"]
    assert_equal "To come into being, come about, arise, come to pass, happen, take place, occur", ka.gloss
    assert_equal "ka", entry("597", "ka^2").headword
  end

  def test_senses_attestations_quotations_and_footnotes_ride_the_body
    body = entry("597", "ka^1").body
    assert_includes body, "\n2. v.tr. To bring into being"
    assert_includes body, "K.451N:6 (A.D. 680, C V:49); K.137:3"
    assert_includes body, "(K.451N:4-6), ‘Persons who protect"
    assert_includes body, "Notes:\n1. Haas, 1a."
    assert_includes body, "‘then, consequently, also, too’¹]", "footnote marks stay, as superscripts"
  end

  def test_the_dagger_marks_no_counterpart_per_volume
    assert_equal "no form registered in the Angkorian dictionary", entry("597", "kañcak").annotations["counterpart"]
    assert_equal "no equivalent in the pre-Angkorian corpus", entry("598", "kakrek").annotations["counterpart"]
    refute entry("597", "ka^1").annotations.key?("counterpart")
  end

  def test_transliteration_diacritics_survive_and_fold_like_the_inscriptions
    cymbal = entry("597", "kaṅsatāla")
    assert_equal "kaṅsatāla", cymbal.headword
    assert_equal "kansatala", cymbal.headword_folded, "the fold the DHARMA inscriptions are searched with"
    assert_equal "kakep", entry("597", "*kakep").headword_folded, "an unattested form's asterisk drops"
  end

  def test_attestations_cite_the_dharma_inscriptions
    cites = entry("597", "kaṅsatāla").citations
    assert_equal ["K.424B:5", "K.389B:15"], cites.map(&:label)
    assert_equal "urn:nabu:dharma-khmer:INSCIK00389", cites.last.cts_work
    assert_equal "B15", cites.last.citation
    roman = entry("597", "kañcak").citations.find { |c| c.label == "K.877/I:10" }
    assert_nil roman.citation, "a roman face resolves to the document"
    joint = entry("598", "kaṅkaṇa").citations.map(&:label)
    assert_includes joint, "K.194/383A:31", "the printed reference is kept verbatim"
  end

  def test_attestation_dates_and_hapax_are_mined
    kakrek = entry("598", "kakrek")
    assert_equal [1361, 1361], kakrek.annotations.values_at("attested_from", "attested_to")
    assert kakrek.annotations["hapax"]
    assert_equal [578, 777], entry("597", "ka^1").annotations.values_at("attested_from", "attested_to")
    assert entry("598", "oy").annotations["passim"]
    assert_equal 1477, entry("598", "audāryya").annotations["attested_to"], "1378-1477"
  end

  def test_cross_reference_entries_and_pointers
    kak = entry("597", "kak")
    assert_nil kak.gloss
    assert_equal "cross-reference", kak.annotations["shape"]
    xref = kak.crossrefs.first
    assert_equal %w[see kok kok], [xref.kind, xref.target, xref.target_folded]
    kinds = entry("597", "ka^2").crossrefs.map(&:kind).uniq
    assert_equal ["cf."], kinds
  end

  def test_the_printed_page_and_the_running_head
    assert_equal 1, entry("597", "ka^1").annotations["page"], "the first body page carries the title, no head"
    assert_equal 778, entry("598", "audāryya").annotations["page"]
    assert entry("598", "audāryya").body.end_with?("p. 778")
  end

  def test_the_thumb_index_never_enters_the_text
    refute_includes entry("597", "kajak").body, " c\n"
    refute_match(/kaṃjak\.\s+c\b/, entry("597", "kajak").body)
  end

  def test_chunking_does_not_change_the_result
    one = KLASS.new(extract: fake_extract, volumes: VOLUMES, chunk_pages: 40)
    ref = one.discover(FIXTURES).first
    assert_equal one.parse(ref).map(&:entry_id), parsed("597").map(&:entry_id)
  end

  # --- conformance ----------------------------------------------------------------

  def test_output_is_nfc_and_stable
    %w[597 598].each do |key|
      parsed(key).each do |e|
        assert e.headword.unicode_normalized?(:nfc), e.entry_id
        assert e.body.unicode_normalized?(:nfc), e.entry_id
      end
    end
    again = adapter
    doc = again.parse(again.discover(FIXTURES).first)
    assert_equal(parsed("597").map { |e| Nabu::Store::ContentHash.dictionary_entry(e) },
                 doc.map { |e| Nabu::Store::ContentHash.dictionary_entry(e) })
  end

  # --- fetch -----------------------------------------------------------------------

  def test_fetch_lands_both_pdfs_and_verifies_the_pins
    bodies = stub_volumes
    pinned = VOLUMES.map { |v| v.with(sha256: Digest::SHA256.hexdigest(bodies.fetch(v.key))) }
    Dir.mktmpdir do |dir|
      KLASS.new(volumes: pinned).fetch(dir)
      VOLUMES.each { |v| assert_equal bodies.fetch(v.key), File.binread(File.join(dir, v.dir, v.file)) }
    end
  end

  def test_fetch_aborts_on_sha_drift_with_the_tree_untouched
    stub_volumes
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { KLASS.new(volumes: VOLUMES).fetch(dir) }
      assert_match(/drifted.*re-pin/, error.message)
      assert_empty Dir.glob(File.join(dir, "**", "*.pdf"))
    end
  end

  def test_the_pins_are_the_fixture_readmes
    readme = File.read(File.join(FIXTURES, "README.md"))
    KLASS::VOLUMES.each { |v| assert_includes readme, v.sha256 }
  end

  # --- live mutool (present on the owner's box) ------------------------------------

  def test_real_mutool_extraction_agrees_with_the_recording
    skip "mutool not on PATH — the recorded extraction carries the suite" unless mutool_available?

    live = KLASS.new(volumes: VOLUMES)
    ref = live.discover(FIXTURES).first
    assert_equal parsed("597").to_a, live.parse(ref).to_a
  end

  private

  def stub_volumes
    VOLUMES.to_h do |v|
      body = File.binread(File.join(FIXTURES, v.dir, v.file))
      stub_request(:get, v.url).to_return(status: 200, body: body)
      [v.key, body]
    end
  end

  def mutool_available?
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? { |d| File.executable?(File.join(d, "mutool")) }
  end
end
