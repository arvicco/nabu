# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# LatinWordnetCircse adapter tests: the CIRCSE revision of the Latin
# WordNet (lwn31.ttl, OntoLex-Lemon Turtle) as a dictionary shelf joined to
# the LiLa lemma bank by lemma identifier. Dictionary-shaped, so it cannot
# include the passage-shaped AdapterConformance suite; like CalfaLexiconTest
# it mirrors those checks for the dictionary shape (manifest, discover →
# parse round-trip, id uniqueness and stability, NFC, licence class) and
# adds the DictionaryLoader contract, the define lookup and the
# source-specific pins. Fixture: a trimmed real lwn31.ttl (README there).
class LatinWordnetCircseTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("latin-wordnet-circse")

  def adapter = Nabu::Adapters::LatinWordnetCircse.new

  def document
    @document ||= adapter.parse(adapter.discover(FIXTURES).first)
  end

  def entry(id)
    document.entries.find { |e| e.entry_id == id }
  end

  # --- manifest + content kind ----------------------------------------------

  def test_manifest_takes_the_stricter_non_commercial_grant
    manifest = adapter.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal "latin-wordnet-circse", manifest.id
    assert_equal "nc", manifest.license_class
    assert_includes manifest.license,
                    "Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International License"
    assert_equal "lila-ttl", manifest.parser_family
    assert_match(/Mambrini/, manifest.credit)
    assert_equal :dictionary, Nabu::Adapters::LatinWordnetCircse.content_kind
  end

  # --- discover → parse round-trip ------------------------------------------

  def test_discover_yields_the_one_turtle_file
    refs = adapter.discover(FIXTURES).to_a
    assert_equal ["latin-wordnet-circse:lwn31.ttl"], refs.map(&:id)
    assert_equal "latin-wordnet-circse", refs.first.source_id
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_one_entry_per_lexical_entry_in_file_order
    assert_equal "latin-wordnet-circse", document.slug
    assert_equal "lat", document.language
    assert_equal %w[l_391 h_1008 l_130822], document.entries.map(&:entry_id)
  end

  def test_entries_carry_the_lila_lemma_iri_as_the_join_key
    assert_equal "http://lila-erc.eu/data/id/lemma/391", entry("l_391").annotations["lila_lemma"]
    assert_equal "http://lila-erc.eu/data/id/hypolemma/1008", entry("h_1008").annotations["lila_lemma"],
                 "a hypolemma entry joins to the LiLa hypolemma, not a lemma"
    assert_match(%r{LiLa lemma: http://lila-erc.eu/data/id/lemma/130822}, entry("l_130822").body)
  end

  def test_a_sense_shows_its_synset_definition_and_relations
    babylon = entry("l_391")
    assert_equal "babylon", babylon.headword
    assert_equal "the chief city of ancient Mesopotamia and capital of the ancient kingdom of Babylonia",
                 babylon.gloss
    assert_includes babylon.body, "1. 08936605-n (noun): the chief city of ancient Mesopotamia"
    assert_includes babylon.body, "   instance hypernym: 08542298-n (urbs)",
                    "a relation target a Latin lemma evokes is named by that lemma"
    assert_includes babylon.body,
                    "   domain region: 08936089-n \"the land between the Tigris and Euphrates; site of several…\"",
                    "a target no Latin lemma evokes is named by its definition, shortened"
    assert_includes babylon.body, "   domain member region: 06363853-n;"
    assert_includes babylon.body, "… 15 more", "23 targets: eight named, the rest counted"
  end

  def test_senses_accreting_in_a_later_statement_join_their_entry
    aduersus = entry("h_1008")
    assert_equal 10, aduersus.annotations["synsets"].size
    assert_includes aduersus.annotations["synsets"], "02494208-s",
                    "a sense listed only in the second h_1008 statement still reaches the entry"
    assert_includes aduersus.body, "10. 02494208-s (adjective satellite): sloping upward"
    assert_includes aduersus.body, "   similar: 01247284-a (aduersus)"
  end

  def test_output_is_nfc_with_the_latin_fold
    document.entries.each do |e|
      assert_equal e.body, e.body.unicode_normalize(:nfc)
      assert_equal Nabu::Normalize.search_form(e.headword, language: "lat"), e.headword_folded
    end
  end

  def test_ids_and_content_are_stable_across_independent_parses
    snapshot = lambda do
      a = adapter
      a.parse(a.discover(FIXTURES).first).entries.map { |e| [e.entry_id, Nabu::Store::ContentHash.dictionary_entry(e)] }
    end
    first = snapshot.call
    assert_equal first, snapshot.call
    assert_equal first.map(&:first).uniq, first.map(&:first)
  end

  def test_a_file_with_no_entries_is_quarantined
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "lwn31.ttl"), File.read(File.join(FIXTURES, "lwn31.ttl")).split("\n\n").first(1).join)
      assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
    end
  end

  # --- DictionaryLoader contract + define -------------------------------------

  def test_loads_idempotently_and_define_finds_the_senses_under_la
    db = store_test_db
    source = create_source(db)
    first = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 0, first.errored
    assert_equal 3, db[:dictionary_entries].count
    second = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 0, second.errored
    assert_equal 3, db[:dictionary_entries].count, "a byte-identical reload upserts, never duplicates"

    hits = Nabu::Query::Define.new(catalog: db, lila: nil, form_lemma: nil, verb_lemma: nil, lects: nil)
                              .run("urbs", lang: "la", limit: nil)
    assert_equal ["urn:nabu:dict:latin-wordnet-circse:l_130822"], hits.map(&:urn)
    hit = hits.first
    assert_equal "Latin WordNet (CIRCSE revision, LiLa)", hit.dictionary_title
    assert_equal "nc", hit.license_class
    assert_includes hit.body, "3. 08709407-n (noun): the capital city of a nation"
  ensure
    db&.disconnect
  end

  # --- registry -----------------------------------------------------------------

  def test_registry_row_is_unwired_with_manual_sync_policy
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    row = registry["latin-wordnet-circse"]
    refute_nil row, "config/sources/ must register latin-wordnet-circse"
    assert_equal Nabu::Adapters::LatinWordnetCircse, row.adapter_class
    refute row.wired, "wired only after the first real sync is verified"
    assert_equal "manual", row.sync_policy
  end

  # --- fetch (local git only, no network) ------------------------------------

  def test_fetch_takes_the_sparse_cone_at_the_release_tag
    assert_equal "v2.0", Nabu::Adapters::LatinWordnetCircse::RELEASE_TAG
    Dir.mktmpdir("nabu-lwn-fetch") do |root|
      upstream = File.join(root, "upstream")
      sha = build_upstream_repo(upstream)
      work = File.join(root, "canonical")

      lwn = adapter
      lwn.define_singleton_method(:repo_url) { upstream }
      report = lwn.fetch(work)

      assert_equal sha, report.sha
      assert File.file?(File.join(work, "lwn31.ttl"))
      refute File.exist?(File.join(work, "extra.txt")), "outside the sparse cone"
      assert_equal 1, lwn.discover(work).count
    end
  end

  private

  def create_source(_db)
    Nabu::Store::Source.create(
      slug: "latin-wordnet-circse", name: "Latin WordNet — CIRCSE revision",
      adapter_class: "Nabu::Adapters::LatinWordnetCircse", license_class: "nc"
    )
  end

  def build_upstream_repo(upstream)
    FileUtils.mkdir_p(upstream)
    FileUtils.cp(File.join(FIXTURES, "lwn31.ttl"), upstream)
    File.write(File.join(upstream, "README.md"), "# Latin WordNet Revision\n")
    File.write(File.join(upstream, "extra.txt"), "not in the cone\n")
    Nabu::Shell.run("git", "init", "-q", upstream)
    git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
    git.call("add", ".")
    git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-m", "seed")
    git.call("tag", "v2.0")
    sha = git.call("rev-parse", "HEAD").strip
    File.write(File.join(upstream, "lwn31.ttl"), "# a later, unreleased revision\n")
    git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-am", "after the tag")
    sha
  end
end
