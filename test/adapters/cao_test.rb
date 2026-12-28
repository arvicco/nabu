# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# CAO adapter tests: the diplomatic chansonnier editions of the Corpus
# dell'antico occitano against trimmed real pages in test/fixtures/cao
# (C, A, G and one prose translation, the chosen columns kept; a notes page
# as the rejected-grain specimen). No network: fetch runs against WebMock.
class CaoTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("cao")

  def conformance_adapter = Nabu::Adapters::Cao.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "cao"

  def adapter = Nabu::Adapters::Cao.new
  def refs = adapter.discover(FIXTURES).to_a
  def document(slug) = adapter.parse(refs.find { |ref| ref.id == "urn:nabu:cao:#{slug}" })
  def passage(slug, label) = document(slug).find { |p| p.urn == "urn:nabu:cao:#{slug}:#{label}" }

  def test_manifest_quotes_the_fedoa_licence
    manifest = Nabu::Adapters::Cao.manifest
    assert_equal "cao", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/Creative Commons Attribuzione 4\.0 Internazionale/, manifest.license)
    assert_equal "cao-html", manifest.parser_family
  end

  def test_one_document_per_edition_page_in_index_order
    assert_equal %w[urn:nabu:cao:a urn:nabu:cao:c urn:nabu:cao:g urn:nabu:cao:passione-volg], refs.map(&:id)
    assert_equal 25, Nabu::Adapters::Cao::EDITIONS.size, "the index links 25 diplomatic editions"
  end

  def test_the_notes_page_is_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(%r{\Anote-c/index\.html: skipped by rule}, skips.notes.first)
  end

  def test_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty adapter.discover(dir).to_a }
  end

  def test_passage_is_a_column_cited_by_the_editors_label
    doc = document("c")
    assert_equal(%w[1rA 2rB 10rB 47rB 70rA 70rA:b2], doc.map { |p| p.urn.delete_prefix("urn:nabu:cao:c:") })
    assert_equal "Chansonnier C — Paris, Bibliothèque nationale de France, fr. 856", doc.title
    assert_equal "C", doc.metadata["siglum"]
    assert_equal "Paris, Bibliothèque nationale de France, fr. 856", doc.metadata["shelfmark"]
    assert_equal "chansonnier", doc.metadata["genre"]
  end

  def test_lines_keep_their_numbers_from_the_list_start
    lines = passage("c", "1rA").annotations["lines"]
    assert_equal ["36", "guelh contra mesura · e brau respos"], lines.first
  end

  def test_a_word_divided_at_the_line_end_is_rejoined_in_the_reading
    column = passage("c", "47rB")
    assert_includes column.annotations["lines"].map(&:last), "uer · de ioi las alas con-"
    assert_includes column.text, "QUant uey la lauzeta mouer · de ioi las alas contral ray ·"
  end

  def test_the_lark_song_reads_sas_alas_in_chansonnier_a
    assert_includes passage("a", "90rA").text, "Deioi sas alas contral rai"
  end

  def test_the_editors_reference_is_an_item_never_text
    column = passage("c", "47rB")
    item = column.annotations["items"].first
    assert_equal({ "raw" => "BnVent 70.43 (C 132)", "witness" => "C 132", "bdt" => ["70.43"], "author" => "BnVent" },
                 item)
    refute_includes column.text, "BnVent"
    assert_includes passage("c", "2rB").text, "daissi enan · folquet de marcelha ."
  end

  def test_grey_references_of_the_older_pages_are_read_too
    assert_equal "G 75", passage("g", "41rA").annotations["items"].first["witness"]
    assert_equal "G 13", passage("g", "7vA").annotations["items"].first["witness"], "a trailing ≡ is not the witness"
    refute_includes passage("g", "41rA").text, "PVid"
  end

  def test_a_marginal_line_keeps_its_label
    numbers = passage("c", "10rB").annotations["lines"].map(&:first)
    assert_includes numbers, "26a"
  end

  def test_reference_parts
    item = Nabu::Adapters::CaoHtmlParser.item("RbVaq - AdPoit - Perd 392.7 = 1.1 = 370.13a (C 900)")
    assert_equal "C 900", item["witness"]
    assert_equal %w[392.7 1.1 370.13a], item["bdt"]
    assert_equal "RbVaq - AdPoit - Perd", item["author"]
  end

  def test_fetch_reads_every_edition_page_politely
    Dir.mktmpdir do |dir|
      body = File.read(File.join(FIXTURES, "c", "index.html"))
      Nabu::Adapters::Cao::EDITIONS.each_key do |slug|
        stub_request(:get, Nabu::Adapters::Cao.page_url(slug)).to_return(status: 200, body: body)
      end
      fetcher = Nabu::Adapters::Cao.new
      pauses = 0
      fetcher.define_singleton_method(:pause) { pauses += 1 }
      report = fetcher.fetch(dir)
      assert_equal 25, Dir.glob(File.join(dir, "*", "index.html")).size
      assert_equal 24, pauses, "one pause between every two requests"
      assert_equal 25, report.repos.size
    end
  end
end
