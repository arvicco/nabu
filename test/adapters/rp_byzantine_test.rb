# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The Robinson–Pierpont Byzantine text adapter: the current edition's CSV
# views (editions/rp2018-2023/), one document per book on the sblgnt
# stems plus the two appendix sections. Shared conformance suite against
# the real trimmed fixtures (3 John whole, Matthew 1:1–6, Acts 8:35–39,
# 2 Timothy 2:1–7, the two appendices whole, one specimen per rejected
# grain). No network: fetch runs against a local git repo.
class RpByzantineTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("rp-byzantine")
  PREFIX = "urn:nabu:rp-byzantine:"

  def conformance_adapter
    Nabu::Adapters::RpByzantine.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "rp-byzantine"
  end

  def test_manifest
    manifest = Nabu::Adapters::RpByzantine.manifest
    assert_equal "rp-byzantine", manifest.id
    assert_equal "open", manifest.license_class
    assert_equal "https://github.com/byztxt/byzantine-majority-text", manifest.upstream_url
    assert_equal "rp-byzantine-csv", manifest.parser_family
    assert_includes File.read(File.join(FIXTURES, "LICENSE")),
                    "THIS REPOSITORY, INCLUDING CODE AND TEXTUAL CONTENTS, IS IN THE PUBLIC DOMAIN."
  end

  def test_discover_mints_the_books_on_the_sblgnt_stems_and_the_appendices
    refs = conformance_adapter.discover(FIXTURES).to_a
    assert_equal %w[2tim 3john act24 acts matt pa].map { "#{PREFIX}#{_1}" }, refs.map(&:id)
    titles = refs.to_h { |r| [r.id.delete_prefix(PREFIX), r.metadata["title"]] }
    assert_equal "3 John", titles["3john"]
    assert_equal "John 7:53–8:11 (the Pericope Adulterae, appendix)", titles["pa"]
  end

  def test_every_new_testament_book_code_maps_to_a_held_stem
    assert_equal 27, Nabu::Adapters::RpByzantine::BOOKS.size
    assert_equal(Nabu::Store::WorkRegistry::NT_BOOKS,
                 Nabu::Adapters::RpByzantine::BOOK_CODES.map { Nabu::Adapters::RpByzantine::BOOKS[_1].first })
  end

  def test_an_unknown_book_file_is_a_parse_error
    Dir.mktmpdir do |dir|
      text = File.join(dir, Nabu::Adapters::RpByzantine::TEXT_DIR)
      FileUtils.mkdir_p(text)
      File.write(File.join(text, "XYZ.csv"), "chapter,verse,text\n1,1,x\n")
      assert_raises(Nabu::ParseError) { conformance_adapter.discover(dir).to_a }
    end
  end

  def test_rejected_grains_are_skipped_by_rule_and_counted
    skips = conformance_adapter.discovery_skips(FIXTURES)
    assert_equal 9, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.include?("csv/unaccented/3JO.csv") })
    assert(skips.notes.any? { |n| n.include?("tei/accented/BYZ/byz.xml") })
    assert(skips.notes.any? { |n| n.end_with?("LICENSE") })
  end

  def test_an_unexpected_file_is_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      File.write(File.join(dir, "editions", "rp2018-2023", "notes.txt"), "x")
      skips = conformance_adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
    end
  end

  def test_third_john_round_trips_with_text_apparatus_and_tokens
    document = parse("3john")
    assert_equal "grc", document.language
    assert_equal 14, document.size
    first = document.first
    assert_equal "#{PREFIX}3john:1.1", first.urn
    assert_equal "Ὁ πρεσβύτερος Γαΐῳ τῷ ἀγαπητῷ, ὃν ἐγὼ ἀγαπῶ ἐν ἀληθείᾳ.", first.text
    assert_equal "3JO 1:1", first.annotations["citation"]
    assert_equal 10, first.annotations["tokens"].size
    assert_equal({ "form" => "πρεσβύτερος", "unaccented" => "πρεσβυτερος", "strong" => "G4245", "rmac" => "A-NSM-C" },
                 first.annotations["tokens"][1])
    noted = document.find { |p| p.urn == "#{PREFIX}3john:1.4" }
    assert_equal ["NA27 ἀληθείᾳ > τῇ ἀληθείᾳ"], noted.annotations["apparatus"]
    refute first.annotations.key?("apparatus")
  end

  def test_document_metadata_carries_the_edition_and_the_work_key
    meta = parse("matt").metadata
    assert_equal "matt", meta["book"], "the work_eras key"
    assert_equal 2018, meta["edition_year"]
    assert_equal "rp2018-2023", meta["text_version"]
  end

  def test_an_empty_verse_record_mints_no_passage_and_is_listed
    document = parse("acts")
    assert_equal(%w[8.35 8.36 8.38 8.39], document.map { |p| p.urn.split(":").last })
    assert_equal ["8.37"], document.metadata["omitted_verses"]
  end

  def test_a_mid_verse_paragraph_mark_stays_in_the_text
    verse = parse("matt").find { |p| p.urn.end_with?(":1.6") }
    assert_includes verse.text, " ¶Δαυὶδ δὲ ὁ βασιλεὺς"
    assert(verse.annotations["tokens"].none? { |t| t["form"].include?("¶") })
  end

  def test_the_appendices_are_their_own_documents_without_tokens
    pa = parse("pa")
    assert_equal 12, pa.size
    assert_equal "#{PREFIX}pa:7.53", pa.first.urn
    assert_equal "Καὶ ἀπῆλθεν ἕκαστος εἰς τὸν οἶκον αὐτοῦ·", pa.first.text
    assert(pa.none? { |p| p.annotations.key?("tokens") })
    assert_equal true, pa.metadata["appendix"]
    assert_equal "john-pa", pa.metadata["book"]
    act24 = parse("act24")
    assert_equal(%w[24.6 24.7 24.8], act24.map { |p| p.urn.split(":").last })
    assert_equal ["Byz σοῦ· > σέ·"], act24.passages.last.annotations["apparatus"]
  end

  def test_fetch_sparse_clones_the_current_edition_and_the_licence
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      FileUtils.cp_r(File.join(FIXTURES, "."), upstream)
      FileUtils.mkdir_p(File.join(upstream, "editions", "rp2005", "csv"))
      File.write(File.join(upstream, "editions", "rp2005", "csv", "MAT.csv"), "chapter,verse,text\n")
      File.write(File.join(upstream, "README.md"), "readme\n")
      Nabu::Shell.run("git", "init", "-q", upstream)
      git(upstream, "add", ".")
      git(upstream, "-c", "user.email=t@t", "-c", "user.name=t", "-c", "gc.auto=0",
          "-c", "maintenance.auto=false", "commit", "-q", "-m", "seed")

      work = File.join(root, "canonical")
      adapter = conformance_adapter
      adapter.define_singleton_method(:repo_url) { upstream }
      report = adapter.fetch(work)

      assert_equal git(upstream, "rev-parse", "HEAD"), report.sha
      assert File.file?(File.join(work, "LICENSE"))
      refute File.exist?(File.join(work, "editions", "rp2005")), "older editions stay out"
      refute File.exist?(File.join(work, "README.md"))
      assert_equal 6, adapter.discover(work).count
    end
  end

  def test_registry_resolves_the_source_unwired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["rp-byzantine"]
    refute_nil entry
    assert_equal Nabu::Adapters::RpByzantine, entry.adapter_class
    refute entry.wired, "wired only after the first real sync is verified"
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
