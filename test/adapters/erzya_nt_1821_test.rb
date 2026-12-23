# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# ErzyaNt1821 adapter tests: the Erzya New Testament of 1821–1827 from the
# EMERALD XML (myv-NT-1821_XML02.xml) with Matthew's VRT token layer.
# Fixtures are line ranges cut verbatim from the upstream files
# (test/fixtures/erzya-nt-1821/README.md).
class ErzyaNt1821Test < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("erzya-nt-1821")
  KLASS = Nabu::Adapters::ErzyaNt1821
  BASE = "urn:nabu:erzya-nt-1821"

  def conformance_adapter = KLASS.new
  def conformance_workdir = FIXTURES
  def adapter = KLASS.new

  def document(stem)
    @documents ||= adapter.discover(FIXTURES).to_h { |ref| [ref.id, adapter.parse(ref)] }
    @documents.fetch("#{BASE}:#{stem}")
  end

  def passage(stem, cite)
    document(stem).passages.find { |p| p.urn == "#{BASE}:#{stem}:#{cite}" } ||
      flunk("#{stem}:#{cite} missing")
  end

  def test_manifest_credits_the_keyers_and_cites_the_doi
    manifest = KLASS.manifest
    assert_equal "attribution", manifest.license_class
    assert_match(%r{10\.5281/zenodo\.2629443}, manifest.license)
    assert_match(/Averyanova/, manifest.license)
  end

  def test_one_document_per_book_on_the_sblgnt_stems_and_the_title_page
    assert_equal %w[front matt mark jude].map { |s| "#{BASE}:#{s}" }, adapter.discover(FIXTURES).map(&:id)
  end

  def test_the_other_renderings_are_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 4, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.include?("myv-NT-1821_XML01.xml: skipped by rule") })
  end

  def test_books_carry_their_print_year
    matt = document("matt")
    assert_equal "Matthew (Erzya, 1821)", matt.title
    assert_equal({ "datefrom" => "18210101", "dateto" => "18211231" }, matt.metadata.slice("datefrom", "dateto"))
    assert_equal "18270101", document("jude").metadata["datefrom"]
    assert_equal "myv", matt.language
  end

  def test_a_verse_is_a_passage_with_the_vrt_tokens_where_the_text_agrees
    verse = passage("matt", "1.1")
    assert_equal "Сіормадома родонь Іисусань Христань Ціорань Давидань, Ціорань Авраамонь.", verse.text
    assert_equal "b.MAT.1.1", verse.annotations["sentence_id"]
    tokens = verse.annotations["tokens"]
    assert_equal({ "form" => "Сіормадома" }, tokens.first, "the VRT's _ cells are dropped")
    assert_equal({ "form" => "родонь", "lemma" => "род", "pos" => "N", "msd" => "N SP Gen Indef" }, tokens[1])
    # The XML's 9.25 is not the VRT's 9.25: no tokens.
    assert_nil passage("matt", "9.25").annotations["tokens"]
  end

  def test_a_repeated_verse_id_takes_a_suffix_and_the_second_gets_the_matching_tokens
    first = passage("matt", "9.26")
    second = passage("matt", "9.26-2")
    assert_match(/\AІисусъ велявць/, first.text)
    assert_equal "И тусь теде куля вясемень те масторгава.", second.text
    assert_nil first.annotations["tokens"]
    assert_equal "куля", second.annotations["tokens"][3]["form"]
  end

  def test_a_doubted_id_drops_the_query_mark_in_the_urn_and_keeps_it_as_given
    doubted = passage("mark", "1.16-2")
    assert_equal "b.MRK.1.16?", doubted.annotations["sentence_id"]
  end

  def test_the_title_page_is_its_own_document
    front = document("front")
    assert_equal 5, front.size
    assert_match(/Петербургсе/, front.passages[2].text)
  end

  def test_fetch_clones_only_the_new_testament_cone
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_repo(upstream)
      workdir = File.join(root, "canonical")
      a = adapter
      a.define_singleton_method(:repo_url) { upstream }
      a.fetch(workdir)
      assert File.file?(File.join(workdir, KLASS::DIR, KLASS::TEXT))
      refute File.exist?(File.join(workdir, "emerald", "dictionaries"))
    end
  end

  private

  def make_repo(dir)
    run = ->(*argv) { Nabu::Shell.run("git", "-C", dir, *argv) }
    Nabu::Shell.run("git", "init", "--quiet", dir)
    run.call("config", "user.email", "test@example.invalid")
    run.call("config", "user.name", "Test")
    FileUtils.mkdir_p(File.join(dir, "emerald", "dictionaries"))
    File.write(File.join(dir, "emerald", "dictionaries", "x.xml"), "<r/>\n")
    FileUtils.cp_r(File.join(FIXTURES, "emerald", "myv_new-testament_1821-1827"), File.join(dir, "emerald"))
    run.call("add", ".")
    run.call("commit", "--quiet", "-m", "init")
  end
end
