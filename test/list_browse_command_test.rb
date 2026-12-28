# frozen_string_literal: true

require "test_helper"

# `nabu list --authors` / `--works [--author NAME]` / `--offset`: the
# author and work browse the assistant's list tool shares
# (Query::Browse). Rows are real catalogue rows (2026-12-27): Perseus'
# Homer, Greek and English.
class ListBrowseCommandTest < Minitest::Test
  include StoreTestDB

  DOCS = [
    ["urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", "Iliad", "grc"],
    ["urn:cts:greekLit:tlg0012.tlg001.perseus-eng4", "Iliad", "eng"],
    ["urn:cts:greekLit:tlg0012.tlg002.perseus-grc2", "Odyssey", "grc"]
  ].freeze

  def setup
    @catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus", adapter_class: "TestAdapter",
                                        license_class: "open")
    DOCS.each do |urn, title, language|
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                         content_sha256: "x", revision: 1)
      @catalog[:document_facets].insert(document_id: doc.id, facet: "author", value: "Homer")
    end
    Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                       declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
  end

  def run_browse(slug = "", **opts)
    cli = Nabu::CLI.new([], { "limit" => 50, "offset" => 0 }.merge(opts.transform_keys(&:to_s)))
    out, = capture_io { cli.send(:print_list_browse, @catalog, slug) }
    out
  end

  def test_authors_with_their_document_counts
    assert_equal "Homer — 3\n", run_browse(authors: true)
  end

  def test_an_authors_works_take_in_the_work_held_once
    out = run_browse(works: true, author: "homer")

    assert_equal ["Iliad (cts:tlg0012.tlg001) [grc] — 2",
                  "Odyssey (urn:cts:greekLit:tlg0012.tlg002.perseus-grc2) [grc] — 1"], out.lines.map(&:chomp)
  end

  def test_a_name_merely_containing_the_one_asked_for_is_labelled
    out = run_browse(works: true, author: "hom")

    assert_equal "Iliad (cts:tlg0012.tlg001) [grc] — 2  · by Homer (a name containing \"hom\")", out.lines.first.chomp
  end

  def test_offset_reads_on_and_counts_what_is_left
    out = run_browse(works: true, author: "homer", limit: 1, offset: 0)

    assert_match(/… 1 more/, out)
    assert_match(/\AOdyssey/, run_browse(works: true, author: "homer", limit: 1, offset: 1))
  end

  def test_author_needs_works
    error = assert_raises(Thor::Error) do
      Nabu::CLI.new([], { "author" => "homer", "limit" => 50 }).send(:validate_list_flags!, "")
    end
    assert_match(/give it with --works/, error.message)
  end
end
