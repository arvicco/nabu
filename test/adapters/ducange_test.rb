# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Du Cange, Glossarium mediae et infimae latinitatis — the École nationale
# des chartes TEI from cceh/kosh_data as two dictionary shelves: the Latin
# glossarium (one document per letter file) and the Glossaire français.
# Trimmed-real fixtures: A.xml (9 articles), F.xml (3), glossaire.tei (7)
# + the three rejected Kosh apparatus files (test/fixtures/ducange/README.md).
class DucangeTest < Minitest::Test
  include StoreTestDB

  ADAPTER = Nabu::Adapters::Ducange

  def fixtures = Nabu::TestSupport.fixtures("ducange")

  def documents
    @documents ||= begin
      adapter = ADAPTER.new
      adapter.discover(fixtures).map { |ref| adapter.parse(ref) }
    end
  end

  def entry(slug, id)
    documents.select { |d| d.slug == slug }.flat_map(&:entries).find { |e| e.entry_id == id }
  end

  def latin(id) = entry("ducange", id)
  def french(id) = entry("ducange-fr", id)

  def test_manifest_carries_the_verbatim_license_as_class_nc
    manifest = ADAPTER.manifest
    assert_equal "ducange", manifest.id
    assert_match(/Paternité - Pas d'Utilisation Commerciale - Pas de Modification ; 2\.0 France/, manifest.license)
    assert_match(%r{École nationale des chartes, http://ducange\.enc\.sorbonne\.fr/}, manifest.license)
    assert_equal "nc", manifest.license_class
    assert_equal "https://github.com/cceh/kosh_data", manifest.upstream_url
    assert_equal "ducange-tei", manifest.parser_family
    assert_equal :dictionary, ADAPTER.content_kind
  end

  def test_the_fixture_header_states_the_license_the_manifest_quotes
    header = File.read(File.join(fixtures, "ducange", "A.xml"))
    assert_includes header, "Paternité - Pas d'Utilisation Commerciale - Pas de Modification ; 2.0 France"
    assert_includes header, "http://creativecommons.org/licenses/by-nc-nd/2.0/fr/"
  end

  def test_discover_yields_the_letter_files_then_the_glossaire_and_nothing_before_a_fetch
    refs = ADAPTER.new.discover(fixtures).to_a
    assert_equal %w[ducange:A.xml ducange:F.xml ducange-fr:glossaire.tei], refs.map(&:id)
    assert_equal(%w[ducange ducange ducange-fr], refs.map { |r| r.metadata["dictionary"] })
    assert(refs.all? { |r| r.source_id == "ducange" })
    Dir.mktmpdir { |empty| assert_empty ADAPTER.new.discover(empty).to_a }
  end

  def test_the_kosh_apparatus_skips_by_rule_with_notes
    skips = ADAPTER.new.discovery_skips(fixtures)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_equal %w[ducange/.kosh ducange/ducange_fr_mapping.json ducange/ducange_mapping.json],
                 skips.notes.map { |n| n.split(":").first }.sort
    Dir.mktmpdir { |empty| assert_equal 0, ADAPTER.new.discovery_skips(empty).skipped_by_rule }
  end

  def test_parse_yields_a_latin_shelf_per_letter_and_an_old_french_glossaire
    assert_equal [9, 3, 7], documents.map(&:size)
    assert_equal %w[ducange ducange ducange-fr], documents.map(&:slug)
    assert_equal %w[lat lat fro], documents.map(&:language)
  end

  def test_entry_ids_are_upstream_xml_ids_unique_and_stable
    snapshot = lambda do
      adapter = ADAPTER.new
      adapter.discover(fixtures).flat_map do |ref|
        adapter.parse(ref).map { |e| [ref.metadata["dictionary"], e.entry_id] }
      end
    end
    first = snapshot.call
    assert_equal first.uniq, first
    assert_equal first, snapshot.call
    assert_equal %w[AAGIATUS AAISIENTIA AASAMENTUM AASANTIA ABACISTA ABACUS1 ABACUS2 ABATIS AECENTIA2],
                 documents.first.entries.map(&:entry_id)
  end

  def test_homograph_numbers_leave_the_headword_and_ligatures_fold_to_ae
    abacus = latin("ABACUS1")
    assert_equal "ABACUS", abacus.headword
    assert_equal "abacus", abacus.headword_folded
    aecentia = latin("AECENTIA2")
    assert_equal "ÆCENTIA", aecentia.headword
    assert_equal "aecentia", aecentia.headword_folded
    assert_equal "Senticetum", aecentia.gloss
    assert_equal "aagie", french("AAGIE").headword_folded
    assert_equal "AAGIÉ", french("AAGIE").headword
  end

  def test_the_edition_layers_ride_as_annotations_and_body_labels
    aagiatus = latin("AAGIATUS")
    assert_equal({ "layer" => "benedictin", "supplements" => %w[carpentier henschel] }, aagiatus.annotations)
    lines = aagiatus.body.lines(chomp: true)
    assert_equal 2, lines.size
    assert lines.first.start_with?("[Benedictines] AAGIATUS, egressus annos alienæ tutelæ")
    assert_includes lines.first, "[Henschel: De anno 14°, communi tutelæ fine"
    assert lines.last.start_with?("[Carpentier] Nostris Aagié, eodem sensu.")
    assert_equal({ "layer" => "carpentier" }, latin("AAISIENTIA").annotations)
    assert_equal({ "layer" => "henschel" }, french("A_AIS").annotations)
    assert french("A_AIS").body.start_with?("[Henschel] A AIS, A poil.")
    refute french("AACHIER").body.start_with?("[")
  end

  def test_quotes_glosses_and_verse_render_in_the_body
    abacus = latin("ABACUS1")
    assert_equal "Abacus, vel Abax, pars capitelli, vel tabula lusoria, vel mensa marmorea, in qua antiqui mittebant…",
                 abacus.gloss
    assert_includes abacus.body, "[Benedictines: Græce ἁβαξ]"
    assert_includes abacus.body, "«Lectus erat Codro Procula minor, urceoli tres, / Ornamentum Abaci"
    assert abacus.body.end_with?("parvulus infra / Cantharus, et recubans sub eodem marmore Chiron.»")
    assert_equal "Facultas utendi ex concessione rebus non suis, idem quod Aasantia et Aisantia",
                 latin("AAISIENTIA").gloss
  end

  def test_id_pointers_name_the_entry_and_the_glossaire_points_into_the_latin_shelf
    xr = latin("AASAMENTUM").crossrefs.first
    assert_equal ["see", "Aaisientia", "AAISIENTIA", nil], [xr.kind, xr.target, xr.target_id, xr.to_dictionary]
    abacista = latin("ABACISTA").crossrefs.first
    assert_equal ["abacus", nil, nil], [abacista.target_folded, abacista.target_id, abacista.to_dictionary]
    rows = french("AACHIER").crossrefs.map { |c| [c.target_id, c.target_folded, c.to_dictionary] }
    assert_equal [["ALLECTATIO", nil, "ducange"], [nil, "esca", "ducange"], ["AESCHIER", nil, nil]], rows
    chevel = french("CHEVEL1").crossrefs.map { |c| [c.target, c.target_folded, c.target_id] }
    assert_equal [["Feudum capitale", "feudum capitale", nil], ["Feudum", nil, "FEUDUM"]], chevel
  end

  def test_entry_output_is_nfc_and_non_empty
    documents.flat_map(&:entries).each do |e|
      assert e.headword.unicode_normalized?(:nfc)
      assert e.body.unicode_normalized?(:nfc)
      refute_empty e.body
    end
  end

  def test_loading_twice_is_idempotent_and_crossrefs_resolve_within_and_across_shelves
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: "ducange", name: "ducange", adapter_class: ADAPTER.name,
      license: ADAPTER.manifest.license, license_class: "nc"
    )
    load = -> { Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(ADAPTER.new, workdir: fixtures) }
    load.call
    urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    load.call
    assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_equal 19, urns.size
    assert_includes urns.map(&:first), "urn:nabu:dict:ducange:AAISIENTIA"
    assert_includes urns.map(&:first), "urn:nabu:dict:ducange-fr:AAISIER"

    resolved = db[:dictionary_crossrefs].exclude(to_entry_id: nil)
                                        .join(:dictionary_entries, id: :to_entry_id)
                                        .select_map(Sequel[:dictionary_entries][:entry_id]).sort
    # AAISIENTIA → AASANTIA, AASAMENTUM → AAISIENTIA, AAGIE → AAGIATUS,
    # AAISIER → AAISIENTIA,
    # CHAMBERLAIN → ABATIS (the last three cross-shelf); ABACISTA's cRef
    # stays open (ABACUS1/ABACUS2 are homographs).
    assert_equal %w[AAGIATUS AAISIENTIA AAISIENTIA AASANTIA ABATIS], resolved
  end

  def test_registry_row_exists_unwired_with_manual_sync_policy
    entry = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))["ducange"]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert_equal "manual", entry.sync_policy
  end
end
