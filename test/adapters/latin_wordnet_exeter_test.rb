# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# LatinWordnetExeter adapter tests: the Exeter export of Latin WordNet 2.0
# (seventeen CSV tables) as a dictionary shelf, one document per part of
# speech. Dictionary-shaped, so it cannot include the passage-shaped
# AdapterConformance suite; like CalfaLexiconTest it mirrors those checks
# for the dictionary shape and adds the DictionaryLoader contract, the
# define lookup and the source-specific pins (the URI join, the swapped
# rows, the word-level relations). Fixture: trimmed real tables (README).
class LatinWordnetExeterTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("latin-wordnet-exeter")

  def adapter = Nabu::Adapters::LatinWordnetExeter.new

  def documents(workdir = FIXTURES)
    a = adapter
    a.discover(workdir).to_h { |ref| [ref.metadata.fetch("pos"), a.parse(ref)] }
  end

  def entries
    @entries ||= documents.values.flat_map(&:entries)
  end

  def entry(id)
    entries.find { |e| e.entry_id == id }
  end

  # --- manifest + content kind ----------------------------------------------

  def test_manifest_records_the_by_sa_grant_verbatim
    manifest = adapter.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal "latin-wordnet-exeter", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "All data is made freely available under a Creative Commons " \
                                      "Attribution-ShareAlike 4.0 International (CC BY-SA 4.0) license"
    assert_equal "lwn-csv", manifest.parser_family
    assert_equal :dictionary, Nabu::Adapters::LatinWordnetExeter.content_kind
  end

  # --- discover → parse round-trip ------------------------------------------

  def test_discover_yields_one_ref_per_part_of_speech
    refs = adapter.discover(FIXTURES).to_a
    assert_equal %w[latin-wordnet-exeter:a latin-wordnet-exeter:n latin-wordnet-exeter:r latin-wordnet-exeter:v],
                 refs.map(&:id)
    assert(refs.all? { |ref| ref.source_id == "latin-wordnet-exeter" })
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_every_lemma_row_is_one_entry_under_one_dictionary
    docs = documents
    assert_equal({ "a" => 1, "n" => 5, "r" => 2, "v" => 2 }, docs.transform_values(&:size))
    assert_equal ["latin-wordnet-exeter"], docs.values.map(&:slug).uniq
    assert_equal ["lat"], docs.values.map(&:language).uniq
    assert_equal entries.map(&:entry_id).uniq, entries.map(&:entry_id), "entry ids are unique across the shelf"
  end

  def test_a_sense_shows_its_gloss_and_semantic_field
    urbs = entry("n:u1243")
    assert_equal "urbs", urbs.headword
    assert_equal "people living in a large densely populated municipality", urbs.gloss
    assert_includes urbs.body, "Latin WordNet 2.0, Exeter export — noun; morphology n-s---fn3i; " \
                               "principal parts urb; pronunciation [ʊrps]."
    assert_includes urbs.body, "2. n#06287351: a large and densely populated urban area [semantic field: " \
                               "307.1 Community Planning And Development; 351 Public Administration; " \
                               "910 Geography & travel]"
    assert_equal ["Community Planning And Development", "Public Administration", "Geography & travel"],
                 urbs.annotations["semantic_field"]
    assert_equal "u1243", urbs.annotations["exeter_uri"]
  end

  def test_synset_relations_name_their_latin_lemmas
    abactius = entry("a:36336")
    assert_includes abactius.body, "1. a#01072373: taken dishonestly\n   similar to (&): a#01071260 (abactius)"
  end

  def test_word_level_relations_name_the_words_at_the_other_end
    assert_includes entry("r:u1233").body, "   pertainym / derived from (\\): urbs (n)",
                    "urbanatim's word-level row points at urbs's URI"
    assert_includes entry("n:u1243").body, "Relations of the word:\n   relation /: urbanatim (r); urbane (r); … 9 more",
                    "an export symbol beyond the Princeton set renders verbatim"
  end

  def test_the_swapped_verb_rows_join_by_uri_occurrence_not_row_position
    # Upstream's v lemmas-synsets table holds the id-less accedo row BEFORE
    # the a0268 row; the lemma table has them the other way round.
    assert_equal ["v#01404337"], entry("v:a0268").annotations["synsets"]
    assert_empty entry("v:-:accedo").annotations["synsets"]
    assert_includes entry("v:-:accedo").body, "No synsets assigned in this export."
    assert_nil entry("v:-:accedo").gloss
  end

  def test_a_repeated_uri_keeps_both_rows_apart
    apostola = entry("n:a2445")
    apostolus = entry("n:a2445~apostolus")
    assert_equal %w[n#07079534 n#07079266], apostola.annotations["synsets"]
    assert_equal %w[n#07079534], apostolus.annotations["synsets"]
  end

  def test_an_l_prefixed_synset_is_read_like_any_other
    assert_equal "brother of Moses, and first high-priest of the Hebrews", entry("n:58412").gloss
  end

  def test_output_is_nfc_with_the_latin_fold
    entries.each do |e|
      assert_equal e.body, e.body.unicode_normalize(:nfc)
      assert_equal Nabu::Normalize.search_form(e.headword, language: "lat"), e.headword_folded
    end
    assert_equal "aaron", entry("n:58412").headword_folded
  end

  def test_ids_and_content_are_stable_across_independent_parses
    snapshot = -> { documents.values.flat_map(&:entries).map { |e| [e.entry_id, Nabu::Store::ContentHash.dictionary_entry(e)] } }
    assert_equal snapshot.call, snapshot.call
  end

  def test_bzip2_compressed_tables_are_read_through_bzcat
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "csv"), dir)
      Dir.glob(File.join(dir, "csv", "*.bz2")).each do |path|
        plain = path.delete_suffix(".bz2")
        FileUtils.mv(path, plain)
        Nabu::Shell.run("bzip2", "-z", plain) # writes <plain>.bz2 = path
      end
      assert_equal "BZh", File.binread(File.join(dir, "csv", "lwn2-n-lemmas.csv.bz2"), 3)
      compressed = documents(dir).values.flat_map(&:entries).map(&:body)
      assert_equal entries.map(&:body), compressed
    end
  end

  def test_a_missing_companion_table_quarantines_the_document
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "csv"), dir)
      File.delete(File.join(dir, "csv", "lwn2-semfields.csv.bz2"))
      a = adapter
      error = assert_raises(Nabu::ParseError) { a.parse(a.discover(dir).first) }
      assert_match(/lwn2-semfields/, error.message)
    end
  end

  # --- DictionaryLoader contract + define -------------------------------------

  def test_loads_idempotently_and_define_finds_the_entry_under_la
    db = store_test_db
    source = create_source(db)
    first = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 0, first.errored
    assert_equal 10, db[:dictionary_entries].count
    second = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 0, second.errored
    assert_equal 10, db[:dictionary_entries].count, "a byte-identical reload upserts, never duplicates"

    hits = Nabu::Query::Define.new(catalog: db, lila: nil, form_lemma: nil, verb_lemma: nil, lects: nil)
                              .run("accedo", lang: "la", limit: nil)
    assert_equal ["urn:nabu:dict:latin-wordnet-exeter:v:-:accedo", "urn:nabu:dict:latin-wordnet-exeter:v:a0268"],
                 hits.map(&:urn).sort
    assert_equal ["Latin WordNet 2.0 (Exeter export)"], hits.map(&:dictionary_title).uniq
    assert_equal ["attribution"], hits.map(&:license_class).uniq
  ensure
    db&.disconnect
  end

  # --- registry -----------------------------------------------------------------

  def test_registry_row_is_unwired_with_manual_sync_policy
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    row = registry["latin-wordnet-exeter"]
    refute_nil row, "config/sources/ must register latin-wordnet-exeter"
    assert_equal Nabu::Adapters::LatinWordnetExeter, row.adapter_class
    refute row.wired, "wired only after the first real sync is verified"
    assert_equal "manual", row.sync_policy
  end

  # --- fetch (local git only, no network) ------------------------------------

  def test_fetch_takes_the_csv_cone
    Dir.mktmpdir("nabu-lwn2-fetch") do |root|
      upstream = File.join(root, "upstream")
      build_upstream_repo(upstream)
      work = File.join(root, "canonical")

      lwn = adapter
      lwn.define_singleton_method(:repo_url) { upstream }
      report = lwn.fetch(work)

      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      refute File.exist?(File.join(work, "json")), "outside the sparse cone"
      assert_equal 4, lwn.discover(work).count
    end
  end

  private

  def create_source(_db)
    Nabu::Store::Source.create(
      slug: "latin-wordnet-exeter", name: "Latin WordNet 2.0 — the Exeter export",
      adapter_class: "Nabu::Adapters::LatinWordnetExeter", license_class: "attribution"
    )
  end

  def build_upstream_repo(upstream)
    FileUtils.mkdir_p(File.join(upstream, "json"))
    FileUtils.cp_r(File.join(FIXTURES, "csv"), upstream)
    File.write(File.join(upstream, "README.md"), "# Latin WordNet 2.0\n")
    File.write(File.join(upstream, "json", "other.json"), "{}\n")
    Nabu::Shell.run("git", "init", "-q", upstream)
    git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
    git.call("add", ".")
    git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-m", "seed")
  end
end
