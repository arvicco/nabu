# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# DOEC adapter tests: the Dictionary of Old English Corpus in Electronic
# Form, 2000 release, from its Oxford Text Archive deposit. The corpus is
# research_private (Academic Use; the DOE's own header: no copying or
# redistribution without its consent), so its bytes live only under the
# gitignored local/fixtures/doec/ (tree/ mirrors the unpacked zip; README
# with the cut and the recipe) and every data-bearing case skips when they
# are absent.
class DoecTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  SLUG = "doec"
  ZIP_URL = Nabu::Adapters::Doec::ZIP_URL
  WANDERER = "urn:nabu:doec:A3.6"
  GLOSS = "urn:nabu:doec:C78.4"
  CASKET = "urn:nabu:doec:E2"
  CAMERONS = %w[A3.6 A26 B12.5.3.5 B14.32 B15.1.13 B15.6.27 C78.4 E2].freeze

  def conformance_adapter = Nabu::Adapters::Doec.new

  def conformance_workdir
    require_fixtures!
    tree
  end

  def conformance_expected_source_id = SLUG

  def adapter = Nabu::Adapters::Doec.new

  # --- manifest and fetch contract (run without bytes) --------------------------

  def test_manifest_is_research_private_with_the_verbatim_terms
    manifest = Nabu::Adapters::Doec.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_includes manifest.license, "We ask that you not copy and/or (re)distribute the corpus without the " \
                                      "written consent of the Dictionary of Old English."
    assert_includes manifest.license, "This material may not be made available on the internet"
    assert_includes manifest.license, "To use and to make personal copies of any part of the data " \
                                      "collections only for the purposes of non-commercial research or teaching"
    assert_equal "https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/2488", manifest.upstream_url
  end

  def test_the_fetch_is_the_pinned_llds_bitstream
    assert_equal "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/2488/" \
                 "2488.zip?sequence=4&isAllowed=y", ZIP_URL
    assert_equal "29e5b3443024ce34e2b3fddf679477f11e134ec659b4f98d33727ce5331fe508",
                 Nabu::Adapters::Doec::ZIP_SHA256
    assert_empty Nabu::Adapters::Doec.materialized_paths
  end

  def test_fetch_aborts_on_a_sha_pin_mismatch_with_the_tree_untouched
    stub_request(:get, ZIP_URL).to_return(status: 200, body: zip_of({ "note.txt" => "x\n" }))
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { adapter.fetch(workdir) }
      assert_match(/sha256 pin/, error.message)
      assert_empty Dir.children(workdir)
    end
  end

  # --- discover (data-bearing) ---------------------------------------------------

  def test_fetch_of_the_zip_discovers_in_place
    require_fixtures!
    members = Dir.glob("**/*", base: tree).select { |rel| File.file?(File.join(tree, rel)) }.sort
    body = zip_of(members.to_h { |rel| [rel, File.binread(File.join(tree, rel))] })
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      fetcher = Nabu::Adapters::Doec.new(pin: Digest::SHA256.hexdigest(body))
      fetcher.fetch(workdir)
      assert_equal CAMERONS.map { |c| "urn:nabu:doec:#{c}" }, fetcher.discover(workdir).map(&:id)
    end
  end

  def test_every_other_grain_is_skipped_by_rule_and_counted
    require_fixtures!
    skips = adapter.discovery_skips(tree)
    assert_equal 11, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    notes = skips.notes.join("\n")
    assert_match(%r{html/T00160\.htm: the HTML rendering of the same text}, notes)
    assert_match(%r{sgml-corpus/textlist\.sgml: }, notes)
    assert_match(%r{doc/changes\.ps: }, notes)
  end

  def test_a_stray_file_is_unrecognized
    require_fixtures!
    Dir.mktmpdir do |workdir|
      FileUtils.cp_r(File.join(tree, "."), workdir)
      File.write(File.join(workdir, "sgml-corpus", "stray.txt"), "x")
      skips = adapter.discovery_skips(workdir)
      assert_equal 1, skips.unrecognized
      assert_equal 8, adapter.discover(workdir).count
    end
  end

  # --- parse (data-bearing) --------------------------------------------------------

  def test_the_document_is_the_text_under_its_cameron_number
    wanderer = document(WANDERER)
    assert_equal "The Wanderer", wanderer.title
    assert_equal "ang", wanderer.language
    assert_equal 44, wanderer.size
    metadata = wanderer.metadata
    assert_equal "A3.6", metadata.fetch("cameron_number")
    assert_equal "T00160", metadata.fetch("text_number")
    assert_equal "Wan", metadata.fetch("short_title")
    assert_equal "Verse", metadata.fetch("category")
    assert_equal "Poetry", metadata.fetch("text_type")
    assert_equal "Wan", metadata.fetch("title_stem")
    assert_equal ["Krapp and Dobbie 1936"], metadata.fetch("editions")
    assert_equal "Cited by line no. following ed.", metadata.fetch("reference_system")
    refute metadata.key?("date"), "the 2000 release carries no per-text date"
  end

  def test_passages_are_the_segments_by_their_sequence_number
    wanderer = document(WANDERER)
    first = wanderer.first
    assert_equal "#{WANDERER}:100", first.urn
    assert first.text.start_with?("Oft him anhaga are gebideð"), first.text
    assert_equal({ "ref" => "1", "segment" => "T00160000100" }, first.annotations)
    healde = wanderer.find { |p| p.urn == "#{WANDERER}:500" }
    assert_equal ["healde"], healde.annotations.fetch("corr")
  end

  def test_a_wholly_foreign_segment_is_latin
    gloss = document(GLOSS)
    assert_equal "Interlinear Glosses", gloss.metadata.fetch("text_type")
    assert_equal "Gloss", gloss.metadata.fetch("category")
    assert_equal %w[lat ang ang ang ang], gloss.map(&:language)
    assert_equal ["adminiculum"], gloss.passages[1].annotations.fetch("foreign")
    assert_equal 1, gloss.metadata.fetch("foreign_only_segments")
  end

  def test_an_inscription_carries_its_text_type_and_runes
    casket = document(CASKET)
    assert_equal "Runic Inscriptions", casket.metadata.fetch("text_type")
    assert_equal "Auzon Casket (Franks Casket)", casket.title
    assert_equal ["Ægili."], casket.first.annotations.fetch("rune")
  end

  def test_the_title_stem_is_the_short_titles_head
    stems = refs.to_h { |ref| [ref.id.delete_prefix("urn:nabu:doec:"), adapter.parse(ref).metadata["title_stem"]] }
    assert_equal({ "A3.6" => "Wan", "A26" => "KtPs", "B12.5.3.5" => "Lit", "B14.32" => "LawNorthu",
                   "B15.1.13" => "Ch", "B15.6.27" => "Ch", "C78.4" => "OccGl", "E2" => "RuneAuzon" }, stems)
  end

  def test_the_kind_fold_reads_the_text_type_and_the_title_stem
    kinds = Nabu::Kinds.load(classes_path: config_path("kind_classes.yml"), map_path: config_path("kind_map.yml"))
    assert_equal ["literary/poetry"], kinds.normalize(SLUG, "Poetry")
    assert_equal ["legal"], kinds.normalize(SLUG, "Ch")
    assert_equal ["legal/law"], kinds.normalize(SLUG, "LawNorthu")
    assert_equal ["ritual/liturgy"], kinds.normalize(SLUG, "Lit")
    assert_empty kinds.normalize(SLUG, "Prose"), "prose is a form, declared not a genre"
    assert_empty kinds.normalize(SLUG, "OccGl"), "an uncovered stem folds to nothing (open vocabulary)"
  end

  def test_loads_idempotently_into_the_store
    require_fixtures!
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "DOEC", adapter_class: "Nabu::Adapters::Doec",
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: tree, full: true)
    assert_equal 8, first.added
    assert_equal 195, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: tree, full: true)
    assert_equal 8, second.skipped
    assert_equal 195, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  def test_registry_resolves_the_source_wired
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))[SLUG]
    refute_nil entry
    assert_equal Nabu::Adapters::Doec, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-20"
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (no redistribution — bytes never in git)"
  end

  def tree = File.join(Nabu::TestSupport.local_fixtures(SLUG), "tree")

  def refs
    require_fixtures!
    adapter.discover(tree).to_a
  end

  def document(urn)
    ref = refs.find { |r| r.id == urn } || flunk("discover must yield #{urn}")
    adapter.parse(ref)
  end

  def config_path(name) = File.expand_path("../../config/#{name}", __dir__)

  def zip_of(members)
    Dir.mktmpdir do |dir|
      staging = File.join(dir, "staging")
      members.each do |name, body|
        path = File.join(staging, name)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, body)
      end
      Nabu::Shell.run("zip", "-q", "-r", File.join(dir, "out.zip"), *members.keys, chdir: staging)
      File.binread(File.join(dir, "out.zip"))
    end
  end
end
