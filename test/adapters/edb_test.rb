# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# EDB adapter tests: discovery over the unpacked Zenodo zip (EDB/ record
# files, the __MACOSX AppleDouble member skipped by rule), the edb-epidoc
# line grain (upstream <lb n> numbers, textpart-relative), the edition
# xml:lang language minting (la / grc / the bilingual "la, grc" tag), the
# Leiden reading-text policy (expansions read expanded, symbol
# descriptions in double parentheses), the whole-inscription :text
# fallback, the header layers mined into metadata, and the quarantine
# classes (licence drift, localID drift, malformed XML). Includes the
# shared AdapterConformance suite; fixtures are 6 whole real records + the
# rejected AppleDouble member (test/fixtures/edb/README.md).
class EdbTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("edb")

  ZIP_URL = Nabu::Adapters::Edb::ZIP_URL

  ALL_URNS = %w[
    urn:nabu:edb:10079 urn:nabu:edb:10699 urn:nabu:edb:12677
    urn:nabu:edb:2617 urn:nabu:edb:28716 urn:nabu:edb:36102
  ].freeze

  def conformance_adapter
    Nabu::Adapters::Edb.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "edb"
  end

  def conformance_metadata_only?(document)
    document.metadata["text_layer"] == "none"
  end

  # --- manifest ---------------------------------------------------------------

  def test_manifest_records_the_in_file_licence_as_governing
    manifest = Nabu::Adapters::Edb.manifest
    assert_equal "edb", manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/CC BY-NC-SA 3\.0/, manifest.license, "the statement every file carries")
    assert_match(/cc-by-4\.0/, manifest.license, "the Zenodo licence field, recorded beside it")
    assert_match(/CC BY-SA 4\.0/, manifest.license, "the project site's footer, recorded beside it")
    assert_equal "edb-epidoc", manifest.parser_family
    assert_equal "https://zenodo.org/records/3575485", manifest.upstream_url
  end

  def test_remote_probe_heads_the_zenodo_artifact
    assert_equal :http_zip, Nabu::Adapters::Edb.remote_probe_strategy
    targets = Nabu::Adapters::Edb.http_probe_targets
    assert_equal [ZIP_URL], targets.map(&:zip_url)
  end

  def test_the_unpacked_zip_is_upstreams_own_tree
    assert_empty Nabu::Adapters::Edb.materialized_paths
  end

  # --- discover + the rejected grain --------------------------------------------

  def test_discover_mints_one_ref_per_record_file_sorted
    refs = Nabu::Adapters::Edb.new.discover(FIXTURES).to_a
    assert_equal ALL_URNS, refs.map(&:id)
    refs.each { |ref| assert_equal "edb", ref.source_id }
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty Nabu::Adapters::Edb.new.discover(dir).to_a
      assert_equal 0, Nabu::Adapters::Edb.new.discovery_skips(dir).skipped_by_rule
    end
  end

  def test_the_macosx_appledouble_member_is_skipped_by_rule
    skips = Nabu::Adapters::Edb.new.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule, "__MACOSX/._EDB — the zip's Finder-metadata member"
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |note| note.include?("__MACOSX") })
  end

  def test_an_unknown_file_in_the_tree_is_unrecognized_never_silent
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "EDB"), dir)
      File.write(File.join(dir, "EDB", "readme.txt"), "x")
      File.write(File.join(dir, ".zip-fetch.json"), "{}")
      adapter = Nabu::Adapters::Edb.new
      assert_equal ALL_URNS, adapter.discover(dir).map(&:id)
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert(skips.notes.any? { |note| note.include?("readme.txt") })
    end
  end

  # --- the Latin exemplar ---------------------------------------------------------

  def test_latin_record_reads_the_expanded_line_text
    document = parse("urn:nabu:edb:10079")
    assert_equal "lat", document.language
    assert_equal "Inscription from Rome, Coem. Praetextati - ICVR V, 13931", document.title
    assert_equal (1..8).map { |n| "urn:nabu:edb:10079:#{n}" }, document.map(&:urn)
    assert_equal "depositio Annali die pridie kalendas iunias in pace Ricomere et Clearco",
                 document.first.text, "expan reads abbr+ex expanded"
    assert_equal ["A", "n", "na", "li in", "pa", "ce"], document.to_a[2..].map(&:text),
                 "<lb break=\"no\"> delimits like any lb (the family's print-margin rule)"
  end

  def test_latin_record_metadata_layers
    metadata = parse("urn:nabu:edb:10079").metadata
    assert_equal "299799", metadata["tm_nr"]
    assert_equal "http://www.edb.uniba.it/epigraph/10079", metadata["uri"]
    assert_equal({ "not_before" => 384, "not_after" => 384, "raw" => "0384 AD - 0384 AD" },
                 metadata["date"])
    assert_equal({ "ancient" => "Rome", "ref" => "http://www.trismegistos.org/place/2058" },
                 metadata["place"])
    assert_equal "Coem. Praetextati", metadata["findspot"], "the catacomb, from the title"
    assert_equal ["ICVR V, 13931"], metadata["icvr"]
    assert_equal ["ICVR V, 13931"], metadata["bibliography"]
    facets = metadata["facets"]
    assert_equal({ "value" => "Sepulcralis", "ref" => "https://www.eagle-network.eu/voc/typeins/lod/92" },
                 facets["genre"])
    assert_equal "arenatum", facets["material"]["value"]
    assert_equal "arenatum", facets["object_type"]["value"]
    assert_equal({ "value" => "Exaratus", "ref" => "https://www.eagle-network.eu/voc/writing/lod/132" },
                 facets["execution"])
    assert_equal({ "value" => "Non-Metrical" }, facets["metre"])
    assert_equal "Sepulcralis", metadata["genre"], "the kind fold's input"
    assert_equal "Non-Metrical", metadata["metre"]
    assert_equal ["Carlo Carletti"], metadata["editors"]
    refute metadata.key?("repository"), "an empty <msIdentifier/> mints nothing"
    refute metadata.key?("dimensions"), "empty height/width/depth mint nothing"
  end

  # --- the Greek exemplar + symbols ----------------------------------------------

  def test_greek_record_and_its_symbol_description
    document = parse("urn:nabu:edb:10699")
    assert_equal "grc", document.language
    assert_equal ["Γλυκέρις", "ἐν ⟨εἰ⟩ρήνῃ", "((avis cum palma))"], document.map(&:text),
                 "a <g type=\"descriptive\"> is the editor's description of a carved symbol: " \
                 "upstream's own Leiden (( )) rendering, never bare reading text"
    document.each { |passage| assert_equal "grc", passage.language }
    assert_equal 2, document.to_a[1].annotations["leiden"]["supplied_chars"]
    assert_equal ["avis cum palma"], document.metadata["symbols"]
    assert_equal "Coem. ss.Marcellini et Petri", document.metadata["repository"]
    assert_equal "Roma", document.metadata["repository_settlement"]
  end

  # --- the bilingual tag: Latin written in Greek letters ---------------------------

  def test_bilingual_edition_tag_keeps_both_languages
    document = parse("urn:nabu:edb:12677")
    assert_equal "lat", document.language, "\"la, grc\" — the first declared language leads"
    assert_equal %w[lat grc], document.metadata["edition_languages"]
    assert_equal ["Στερκορι ιν ⟨π⟩ακ⟨ε⟩"], document.map(&:text)
    assert_equal "grc", document.first.language,
                 "the family's script rule (declared residue: this line is Latin in Greek letters)"
    refute document.metadata.key?("findspot"), "a title without a locus names no findspot"
    assert_equal({ "not_before" => 290, "not_after" => 324, "raw" => "0290 AD - 0324 AD" },
                 document.metadata["date"])
  end

  # --- textparts, verse, bibliography ---------------------------------------------

  def test_textpart_record_joins_the_textpart_n_into_the_urn
    document = parse("urn:nabu:edb:28716")
    expected = (1..3).flat_map { |part| (1..4).map { |line| "urn:nabu:edb:28716:#{part}:#{line}" } }
    assert_equal expected, document.map(&:urn)
    assert_equal "((crux)) demovit dominus tenebras ut luce creata", document.first.text
    assert_equal "presule Pelagio martyr Laurentius olim", document.to_a[6].text
    metadata = document.metadata
    assert_equal "Metrical", metadata["metre"]
    assert_equal "Bauinschrift", metadata["genre"]
    assert_equal ["ICVR VII, 18371", "71, 1770", "303, 455", "305, 146, nota 49", "306, 222, n. 91"],
                 metadata["bibliography"]
    assert_equal ["ICVR VII, 18371"], metadata["icvr"]
    assert_equal({ "value" => "cross", "ref" => "https://www.eagle-network.eu/voc/decor/lod/6" },
                 metadata["facets"]["decoration"])
    assert_equal ["crux"], metadata["symbols"], "deduplicated, first-seen order"
  end

  # --- physical description ------------------------------------------------------

  def test_dimensions_hand_and_repository_are_mined
    document = parse("urn:nabu:edb:36102")
    assert_equal ["((ancora"], document.map(&:text),
                 "upstream's unbalanced converter residue is kept as written (never cleaned)"
    metadata = document.metadata
    assert_equal({ "height" => "54", "width" => "76", "depth" => "2", "unit" => "cm" }, metadata["dimensions"])
    assert_equal "Ostriana", metadata["hand"]
    assert_equal({ "max" => "4", "unit" => "cm" }, metadata["letter_height"])
    assert_equal "Coem. Maius", metadata["repository"]
    assert_equal "Crux Immissa", metadata["facets"]["decoration"]["value"]
    assert_equal ["ICVR VIII, 21792.c", "104, 21789"], metadata["bibliography"]
  end

  # --- the whole-inscription fallback + metadata-only ------------------------------

  def test_gap_only_edition_falls_back_to_one_text_passage
    document = parse("urn:nabu:edb:2617")
    assert_equal ["urn:nabu:edb:2617:text"], document.map(&:urn)
    assert_equal "[…][…][…]", document.first.text
    assert_equal 3, document.first.annotations["leiden"]["gaps"].size
    refute document.metadata.key?("date"), "no origDate mints no date key"
  end

  def test_an_edition_with_nothing_extractable_is_metadata_only
    document = parse_doctored("EDB2617.xml") do |xml|
      xml.sub(%r{<ab><lb n="1"/>.*</ab>}m, '<ab><lb n="1"/></ab>')
    end
    assert_empty document.to_a
    assert_equal "none", document.metadata["text_layer"]
  end

  def test_a_self_closed_g_contributes_nothing
    document = parse_doctored("EDB10699.xml") do |xml|
      xml.sub('<g type="descriptive">avis cum palma</g>', '<g type="Epifania"/>')
    end
    assert_equal ["Γλυκέρις", "ἐν ⟨εἰ⟩ρήνῃ"], document.map(&:text)
    refute document.metadata.key?("symbols")
  end

  def test_repeated_multi_node_facets_keep_every_value
    document = parse_doctored("EDB36102.xml") do |xml|
      xml.sub('<rs type="metre">', '<rs type="execution">Pictus</rs><rs type="metre">')
    end
    assert_equal({ "values" => %w[Insculptus Pictus],
                   "refs" => ["https://www.eagle-network.eu/voc/writing/lod/114"] },
                 document.metadata["facets"]["execution"])
  end

  def test_duplicate_line_numbers_take_the_house_b2_disambiguator
    document = parse_doctored("EDB10079.xml") { |xml| xml.sub('<lb n="2"/>', '<lb n="1"/>') }
    assert_equal "urn:nabu:edb:10079:1:b2", document.to_a[1].urn
  end

  # --- quarantines ---------------------------------------------------------------

  def test_licence_drift_quarantines_the_document
    error = assert_raises(Nabu::ParseError) do
      parse_doctored("EDB10079.xml") { |xml| xml.sub("NonCommercial-ShareAlike 3.0", "4.0") }
    end
    assert_match(/licence/i, error.message)
  end

  def test_local_id_drift_quarantines_the_document
    error = assert_raises(Nabu::ParseError) do
      parse_doctored("EDB10079.xml") do |xml|
        xml.sub('<idno type="localID">10079</idno>', '<idno type="localID">9</idno>')
      end
    end
    assert_match(/localID/, error.message)
  end

  def test_malformed_xml_quarantines_with_a_parse_error
    error = assert_raises(Nabu::ParseError) do
      parse_doctored("EDB10079.xml") { |xml| xml.sub("</ab>", "") }
    end
    assert_match(/malformed XML/, error.message)
  end

  # --- fetch (WebMock only, no network) ----------------------------------------------

  def test_fetch_downloads_verifies_the_pin_and_unpacks
    body = stub_zip_body
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body,
                                          headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |workdir|
      adapter = Nabu::Adapters::Edb.new(pin: Digest::SHA256.hexdigest(body))
      report = adapter.fetch(workdir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert_equal ALL_URNS, adapter.discover(workdir).map(&:id), "the unpacked EDB/ dir is discoverable in place"
      assert_equal 1, adapter.discovery_skips(workdir).skipped_by_rule
    end
  end

  def test_fetch_aborts_on_a_sha_pin_mismatch_with_the_tree_untouched
    stub_request(:get, ZIP_URL).to_return(status: 200, body: stub_zip_body)
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Edb.new.fetch(workdir) }
      assert_match(/sha256 pin/, error.message)
      assert_empty Dir.children(workdir), "a pin miss aborts BEFORE any tree mutation"
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, ZIP_URL).to_return(status: 500)
    Dir.mktmpdir do |workdir|
      assert_raises(Nabu::FetchError) { Nabu::Adapters::Edb.new.fetch(workdir) }
    end
  end

  # --- idempotency ---------------------------------------------------------------

  def test_loading_the_fixture_set_twice_is_idempotent
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "edb", name: "EDB", adapter_class: "Nabu::Adapters::Edb",
                                        license_class: "nc")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(Nabu::Adapters::Edb.new, workdir: FIXTURES)
    assert_equal 6, first.added
    assert_equal 0, first.errored
    assert_equal 26, db[:passages].count, "8 + 3 + 1 + 1 :text + 12 + 1"

    second = Nabu::Store::Loader.new(db: db, source: source).load_from(Nabu::Adapters::Edb.new, workdir: FIXTURES)
    assert_equal 0, second.errored
    assert_equal 6, second.skipped, "a byte-identical reload skips every document"
    assert_equal 26, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  end

  private

  def parse(urn)
    adapter = Nabu::Adapters::Edb.new
    ref = adapter.discover(FIXTURES).find { |candidate| candidate.id == urn }
    refute_nil ref, "expected discover to yield #{urn}"
    adapter.parse(ref)
  end

  # Parse a doctored copy of one fixture record (block: xml → xml).
  def parse_doctored(filename)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "EDB"))
      xml = yield File.read(File.join(FIXTURES, "EDB", filename))
      File.write(File.join(dir, "EDB", filename), xml)
      adapter = Nabu::Adapters::Edb.new
      return adapter.parse(adapter.discover(dir).first)
    end
  end

  # Zip the checked-in fixtures under the upstream layout (EDB/ + the
  # __MACOSX member at the zip root) and return the zip bytes.
  def stub_zip_body
    Dir.mktmpdir do |dir|
      staging = File.join(dir, "staging")
      FileUtils.mkdir_p(staging)
      FileUtils.cp_r(File.join(FIXTURES, "EDB"), staging)
      FileUtils.cp_r(File.join(FIXTURES, "__MACOSX"), staging)
      zip_path = File.join(dir, "edb.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip_path, ".", chdir: staging)
      return File.binread(zip_path)
    end
  end
end
