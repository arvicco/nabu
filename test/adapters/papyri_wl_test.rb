# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The Papyri-Wörterlisten (Hagedorn and Maresch, Cologne) — the word lists
# of the indexes of Greek and Latin documentary papyri and ostraca, as two
# dictionary shelves (Greek, Latin), one document per language × category
# directory, the entry file the grain. The dictionary-shelf mirror of
# AdapterConformance: manifest and licence, discovery from upstream's own
# entry list (corpus.xml), the rejected grains skipped by rule with the
# README's advertised count, discover→parse round-trip, id stability, NFC,
# loader idempotency, cross-shelf pointers and define. Fixture: 21 whole
# entry files, a trimmed corpus.xml, the README and the licence
# (test/fixtures/papyri-wl/README.md).
class PapyriWlTest < Minitest::Test
  include StoreTestDB

  ADAPTER = Nabu::Adapters::PapyriWl
  FIXTURES = File.join(Nabu::TestSupport.fixtures("papyri-wl"), "papyri-wl-data")

  def adapter = ADAPTER.new
  def refs = adapter.discover(FIXTURES).to_a

  def documents
    @documents ||= begin
      a = adapter
      a.discover(FIXTURES).map { |ref| a.parse(ref) }
    end
  end

  def entry(id) = documents.flat_map(&:entries).find { |e| e.entry_id == id }

  # --- manifest ------------------------------------------------------------------

  def test_manifest_quotes_the_cc_by_licence_and_is_attribution_class
    manifest = ADAPTER.manifest
    assert_equal "papyri-wl", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license,
                    "Dieses Dokument wurde unter der Creative Commons Attribution 4.0 Unported-Lizenz (CC BY 4.0) " \
                    "veröffentlicht."
    assert_match(/Hagedorn/, manifest.license)
    assert_equal "https://github.com/cceh/papyri-wl-data", manifest.upstream_url
    assert_equal "papyri-wl-tei", manifest.parser_family
    assert_equal :dictionary, ADAPTER.content_kind
  end

  def test_the_fixture_entry_header_states_the_licence_the_manifest_quotes
    header = File.read(File.join(FIXTURES, "current", "grc", "general", "wl-grc-00001.xml"))
    assert_includes header, "Creative Commons Attribution 4.0 Unported-Lizenz (CC BY 4.0)</ref> veröffentlicht."
    assert_includes header, '<licence target="https://creativecommons.org/licenses/by/4.0/"'
  end

  # --- discover ------------------------------------------------------------------

  def test_discover_yields_one_document_per_language_and_category_from_the_entry_list
    assert_equal(%w[grc/general grc/persons grc/geography grc/monthsDays grc/religion
                    la/general la/persons la/geography la/monthsDays la/religion],
                 refs.map { |r| r.id.delete_prefix("papyri-wl:") })
    assert(refs.all? { |r| r.source_id == "papyri-wl" })
    assert_equal(%w[papyri-wl papyri-wl-lat], refs.map { |r| r.metadata.fetch("dictionary") }.uniq)
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_the_index_readme_and_licence_skip_by_rule_and_the_advertised_count_is_reported
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? do |n|
      n.start_with?("current/corpus.xml: skipped by rule — upstream's aggregate teiCorpus")
    end)
    assert(skips.notes.any? { |n| n.start_with?("README.md: skipped by rule") })
    assert(skips.notes.any? { |n| n.start_with?("LICENSE: skipped by rule") })
    count = skips.notes.find { |n| n.start_with?("reconciliation:") }
    assert_equal "reconciliation: upstream's README advertises 38606 entries (36216 grc, 2390 la; " \
                 "28. Fassung, Stand 20. November 2026); corpus.xml lists 21; 21 listed entry files present",
                 count
  end

  def test_an_entry_file_outside_the_list_is_unrecognized_and_a_listed_gap_is_noted
    Dir.mktmpdir do |root|
      FileUtils.cp_r(File.join(FIXTURES, "."), root)
      FileUtils.cp(File.join(root, "current", "grc", "general", "wl-grc-00001.xml"),
                   File.join(root, "current", "grc", "general", "wl-grc-99999.xml"))
      FileUtils.rm(File.join(root, "current", "la", "religion", "wl-la-00672.xml"))
      skips = adapter.discovery_skips(root)
      assert_equal 1, skips.unrecognized
      assert_includes skips.notes, "current/grc/general/wl-grc-99999.xml: an entry file corpus.xml does not list"
      assert_includes skips.notes, "current/la/religion/wl-la-00672.xml: listed in corpus.xml but absent"
    end
  end

  # --- parse ---------------------------------------------------------------------

  def test_parse_yields_a_greek_and_a_latin_shelf_with_every_listed_entry
    assert_equal [10, 2, 1, 1, 1, 2, 1, 1, 1, 1], documents.map(&:size)
    assert_equal((%w[grc] * 5) + (%w[lat] * 5), documents.map(&:language))
    assert_equal 21, documents.sum(&:size)
  end

  def test_entry_ids_are_upstream_pwl_ids_unique_and_stable
    first = documents.flat_map { |d| d.entries.map(&:entry_id) }
    second = refs.flat_map { |ref| adapter.parse(ref).entries.map(&:entry_id) }
    assert_equal first, second
    assert_equal first.uniq, first
    assert_equal %w[wl-grc-00001 wl-grc-00010 wl-grc-00018 wl-grc-00047 wl-grc-00050 wl-grc-00652
                    wl-grc-00959 wl-grc-03177 wl-grc-11842 wl-grc-35712], documents.first.entries.map(&:entry_id)
  end

  def test_a_general_word_carries_its_volumes_and_category
    e = entry("wl-grc-00001")
    assert_equal "ἄβα", e.headword
    assert_equal "αβα", e.headword_folded
    assert_nil e.gloss, "the word lists give no meanings"
    assert_equal({ "category" => "general", "volumes" => ["P.Lond. Herm."], "added" => "before 2016" },
                 e.annotations)
    assert_equal "ἄβα — word (Greek), Papyri-Wörterlisten\nIndexed in: P.Lond. Herm.", e.body
  end

  def test_a_volume_note_rides_the_body_beside_its_siglum
    e = entry("wl-grc-00010")
    assert_equal 18, e.annotations.fetch("volumes").size
    assert_includes e.annotations.fetch("volumes"), "P.Clackson"
    assert_includes e.body, "P.Clackson (Index 4) · P.Daris"
    assert e.body.end_with?("Zuckerman, Registre fiscal (II)")
  end

  def test_names_months_and_religion_are_entries_of_their_own_category
    assert_equal(["Κοοϩα", "personal name", "persons"],
                 entry("wl-grc-21565").then { |e| [e.headword, e.gloss, e.annotations["category"]] })
    assert_equal(["α ς τοπαρχία", "geographical name", "geography"],
                 entry("wl-grc-13003").then { |e| [e.headword, e.gloss, e.annotations["category"]] })
    assert_equal(["Ἀγριάνιος", "month or day name", "monthsDays"],
                 entry("wl-grc-16741").then { |e| [e.headword, e.gloss, e.annotations["category"]] })
    assert_equal(%w[Concordia religion religion lat],
                 entry("wl-la-00672").then { |e| [e.headword, e.gloss, e.annotations["category"], e.language] })
    assert entry("wl-la-00023").body.start_with?("Aberus — personal name (Latin), Papyri-Wörterlisten\n")
  end

  def test_a_partial_word_keeps_its_brackets_and_folds_without_them
    e = entry("wl-grc-00018")
    assert_equal "αβλανα[", e.headword
    assert_equal "αβλανα", e.headword_folded
    assert_equal "part", e.annotations["extent"]
    assert_includes e.body, "(incompletely preserved)"
    person = entry("wl-grc-29313")
    assert_equal ["]ασζητ", "ασζητ"], [person.headword, person.headword_folded]
    abbreviation = entry("wl-grc-35712")
    assert_equal ["σκοπελ( )", "σκοπελ"], [abbreviation.headword, abbreviation.headword_folded]
    assert_equal "2026-11-20", abbreviation.annotations["added"]
  end

  def test_a_homograph_number_leaves_the_lookup_key
    e = entry("wl-grc-00652")
    assert_equal ["ἄν 2", "αν"], [e.headword, e.headword_folded]
  end

  def test_pointer_notes_become_crossrefs_within_and_across_shelves
    xr = entry("wl-grc-00047").crossrefs
    assert_equal([["see", "s. auch ἀγγαρία, ἐγγαρία und Lateinisch angaria", "ἀγγαρία", "wl-grc-00050", nil]],
                 xr.map { |c| [c.kind, c.label, c.target, c.target_id, c.to_dictionary] })
    assert_equal([%w[equals wl-grc-03177]], entry("wl-grc-00652").crossrefs.map { |c| [c.kind, c.target_id] })
    assert_equal([%w[wl-la-00767 papyri-wl-lat]],
                 entry("wl-grc-00959").crossrefs.map { |c| [c.target_id, c.to_dictionary] })
    assert_equal([["wl-la-02132", nil], %w[wl-grc-16746 papyri-wl]],
                 entry("wl-la-00002").crossrefs.map { |c| [c.target_id, c.to_dictionary] })
    assert_includes entry("wl-grc-00047").body, "\ns. auch ἀγγαρία, ἐγγαρία und Lateinisch angaria"
  end

  def test_entry_output_is_nfc_and_non_empty
    documents.flat_map(&:entries).each do |e|
      [e.headword, e.headword_folded, e.body, e.key_raw].each { |text| assert text.unicode_normalized?(:nfc) }
      refute_empty e.body
    end
  end

  # --- loader + define -----------------------------------------------------------

  def source_row
    Nabu::Store::Source.create(slug: "papyri-wl", name: ADAPTER.manifest.name, adapter_class: ADAPTER.name,
                               license: ADAPTER.manifest.license, license_class: "attribution", enabled: false)
  end

  def test_loading_twice_is_idempotent_and_pointers_resolve_across_shelves
    db = store_test_db
    loader = Nabu::Store::DictionaryLoader.new(db: db, source: source_row)
    first = loader.load_from(adapter, workdir: FIXTURES)
    assert_equal 21, first.added
    assert_equal 0, first.errored
    urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    loader.load_from(adapter, workdir: FIXTURES)
    assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_includes urns.map(&:first), "urn:nabu:dict:papyri-wl:wl-grc-00001"
    assert_includes urns.map(&:first), "urn:nabu:dict:papyri-wl-lat:wl-la-00767"
    resolved = db[:dictionary_crossrefs].exclude(to_entry_id: nil).count
    assert_equal 8, resolved, "every pointer whose target is in the fixture resolves (Aprilis's two stay open)"
  end

  def test_define_finds_a_greek_word_and_a_latin_name
    db = store_test_db
    Nabu::Store::DictionaryLoader.new(db: db, source: source_row).load_from(adapter, workdir: FIXTURES)
    define = Nabu::Query::Define.new(catalog: db, lects: nil)
    hit = define.run("ἀγγαρεία", lang: "grc").find { |r| r.dictionary_slug == "papyri-wl" }
    refute_nil hit
    assert_equal "ἀγγαρεία", hit.headword
    refute_nil(define.run("annonarius", lang: "lat").find { |r| r.dictionary_slug == "papyri-wl-lat" })
  end

  # --- fetch + registry ----------------------------------------------------------

  def test_fetch_takes_the_sparse_cone_only
    Dir.mktmpdir do |upstream|
      FileUtils.cp_r(File.join(FIXTURES, "."), upstream)
      FileUtils.mkdir_p(File.join(upstream, "staging"))
      File.write(File.join(upstream, "staging", "conversion.xpl"), "<p:declare-step/>")
      Nabu::Shell.run("git", "-C", upstream, "init", "--quiet", "--initial-branch=master")
      Nabu::Shell.run("git", "-C", upstream, "add", ".")
      Nabu::Shell.run("git", "-C", upstream, "-c", "user.email=t@e.st", "-c", "user.name=t",
                      "commit", "--quiet", "-m", "wl")
      Dir.mktmpdir do |root|
        workdir = File.join(root, "work")
        ADAPTER.new(repo_url: upstream).fetch(workdir)
        assert File.file?(File.join(workdir, "current", "corpus.xml"))
        assert File.file?(File.join(workdir, "README.md"))
        refute File.exist?(File.join(workdir, "staging")), "the conversion workflow stays outside the cone"
        assert_equal(21, ADAPTER.new.discover(workdir).sum { |ref| ADAPTER.new.parse(ref).size })
      end
    end
  end

  def test_registry_row_exists_unwired_with_manual_sync_policy
    row = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))["papyri-wl"]
    refute_nil row
    assert_equal ADAPTER, row.adapter_class
    assert_equal "manual", row.sync_policy
    refute row.wired
  end
end
