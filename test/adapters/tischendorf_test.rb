# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Tischendorf's eighth edition with morphology (morphgnt/tischendorf-data
# 2.8): one document per book on the sblgnt stems, plus the first form of
# the run John prints twice. Shared conformance suite against the real
# trimmed fixtures (3 John whole, Mark 1:1–8, John 7:52–8:12 with both
# forms of the pericope, one Beta-code specimen, the release docs). No
# network: fetch runs against a local git repo.
class TischendorfTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("tischendorf")
  PREFIX = "urn:nabu:tischendorf:"

  def conformance_adapter
    Nabu::Adapters::Tischendorf.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "tischendorf"
  end

  def test_manifest_and_the_licence_statement
    manifest = Nabu::Adapters::Tischendorf.manifest
    assert_equal "tischendorf", manifest.id
    assert_equal "open", manifest.license_class
    assert_equal "tischendorf-wpl", manifest.parser_family
    assert_includes File.read(File.join(FIXTURES, "word-per-line", "2.8", "README.txt")).split.join(" "),
                    "This text and its analysis are in the Public Domain. Copy freely."
  end

  def test_discover_mints_the_books_and_the_first_form
    refs = conformance_adapter.discover(FIXTURES).to_a
    assert_equal %w[3john john john-first-form mark].map { "#{PREFIX}#{_1}" }, refs.map(&:id)
    first = refs.find { |r| r.id.end_with?("first-form") }
    assert_equal "John 7:53–8:11 (the first, unaccented form)", first.metadata["title"]
  end

  def test_every_new_testament_book_code_maps_to_a_held_stem
    assert_equal(Nabu::Store::WorkRegistry::NT_BOOKS,
                 Nabu::Adapters::Tischendorf::BOOK_CODES.map { Nabu::Adapters::Tischendorf::BOOKS[_1].first })
  end

  def test_rejected_grains_are_skipped_by_rule_and_counted
    skips = conformance_adapter.discovery_skips(FIXTURES)
    assert_equal 5, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.include?("BETA/3JO.txt") })
  end

  def test_third_john_round_trips_with_tokens
    document = parse("3john")
    assert_equal 15, document.size
    first = document.first
    assert_equal "#{PREFIX}3john:1.1", first.urn
    assert_equal "Ὁ πρεσβύτερος Γαΐῳ τῷ ἀγαπητῷ, ὃν ἐγὼ ἀγαπῶ ἐν ἀληθείᾳ.", first.text
    assert_equal "3JO 1:1", first.annotations["citation"]
    assert_equal({ "form" => "Γαΐῳ", "rmac" => "N-DSM", "strong" => "G1050", "lemma" => "Γάϊος" },
                 first.annotations["tokens"][2])
    meta = document.metadata
    assert_equal ["3john", 1872, "2.8"], [meta["book"], meta["edition_year"], meta["text_version"]]
  end

  def test_a_gospel_carries_the_first_volume_year
    assert_equal 1869, parse("mark").metadata["edition_year"]
  end

  def test_john_keeps_the_accented_pericope_and_the_first_form_is_its_own_document
    john = parse("john")
    assert_equal(%w[7.52 7.53 8.1 8.2 8.3 8.4 8.5 8.6 8.7 8.8 8.9 8.10 8.11 8.12],
                 john.map { |p| p.urn.split(":").last })
    assert_equal "καὶ ἐπορεύθη ἕκαστος εἰς τὸν οἶκον αὐτοῦ.", john.find { |p| p.urn.end_with?(":7.53") }.text
    first = parse("john-first-form")
    assert_equal 12, first.size
    assert_equal "και επορευθησαν εκαστος εις τον οικον αυτου.", first.first.text
    assert_equal({ "book" => "john-first-form", "first_form" => true },
                 first.metadata.slice("book", "first_form"))
  end

  def test_fetch_sparse_clones_the_current_release
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      FileUtils.cp_r(File.join(FIXTURES, "."), upstream)
      FileUtils.mkdir_p(File.join(upstream, "word-per-line", "2.7", "Unicode"))
      FileUtils.cp(File.join(FIXTURES, "word-per-line", "2.8", "Unicode", "3JO.txt"),
                   File.join(upstream, "word-per-line", "2.7", "Unicode"))
      Nabu::Shell.run("git", "init", "-q", upstream)
      git(upstream, "add", ".")
      git(upstream, "-c", "user.email=t@t", "-c", "user.name=t", "-c", "gc.auto=0",
          "-c", "maintenance.auto=false", "commit", "-q", "-m", "seed")

      work = File.join(root, "canonical")
      adapter = conformance_adapter
      adapter.define_singleton_method(:repo_url) { upstream }
      report = adapter.fetch(work)

      assert_equal git(upstream, "rev-parse", "HEAD"), report.sha
      refute File.exist?(File.join(work, "word-per-line", "2.7")), "older releases stay out"
      assert File.file?(File.join(work, "README.md"))
      assert_equal 4, adapter.discover(work).count
    end
  end

  # The composition-era rows (config/work_eras.yml): every book of both NT
  # editions is ruled, the two sections carry identical book rows (the
  # work's era does not depend on the edition), every row cites its
  # reasoning, and the parts that are not a book are declared undated.
  def test_every_book_has_one_ruled_composition_era_in_both_editions
    table = Nabu::WorkEras.default
    Nabu::Store::WorkRegistry::NT_BOOKS.each do |stem|
      era = table.lookup("tischendorf", stem)
      refute_nil era, "#{stem}: ruled"
      assert_equal era, table.lookup("rp-byzantine", stem), "#{stem}: the same row in both editions"
      assert_equal table.note("tischendorf", stem), table.note("rp-byzantine", stem)
      assert era.band[0] < era.band[1] && era.band[0] >= 40 && era.band[1] <= 150, "#{stem}: a sane band"
    end
    assert_equal "book", table.key_for("tischendorf")
    assert_nil table.lookup("tischendorf", "john-first-form")
    assert_includes table.works("tischendorf"), "john-first-form", "declared, not forgotten"
    %w[john-pa acts-24-longer].each do |part|
      assert_nil table.lookup("rp-byzantine", part)
      assert_includes table.works("rp-byzantine"), part
    end
  ensure
    Nabu::WorkEras.reset!
  end

  def test_registry_resolves_the_source_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["tischendorf"]
    refute_nil entry
    assert_equal Nabu::Adapters::Tischendorf, entry.adapter_class
    assert entry.wired, "wired once the first real sync was verified"
  end

  private

  def parse(tail)
    adapter = conformance_adapter
    adapter.parse(adapter.discover(FIXTURES).find { |r| r.id == "#{PREFIX}#{tail}" })
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
