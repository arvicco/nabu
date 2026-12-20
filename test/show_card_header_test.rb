# frozen_string_literal: true

require "test_helper"

# The `show` card's header: the work a document belongs to and its author
# lead the card, before the passage list — a long document (the Iliad's
# 15,687 lines) must not bury them at its foot. The rows are real
# catalogue rows (2026-12-13): the Iliad in Perseus' Greek and English and
# the CLLG Thesaurus edition, with Perseus' author facet.
class ShowCardHeaderTest < Minitest::Test
  include StoreTestDB

  PERSEUS = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
  ENGLISH = "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4"
  CLLG = "urn:cts:greekLit:tlg0012.tlg001.cllg-grc1"

  def setup
    @catalog = store_test_db
    @sources = {}
    {
      PERSEUS => ["perseus-greek", "grc", "Iliad", "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος"],
      ENGLISH => ["perseus-greek", "eng", "Iliad", "Sing, O goddess, the anger [ mênis] of Achilles son of Peleus,"],
      CLLG => ["cllg-freed", "grc", "Ilias", "Μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος"]
    }.each { |urn, (slug, language, title, line)| seed(slug, urn, language, title, line) }
    perseus_id = @catalog[:documents].where(urn: PERSEUS).get(:id)
    @catalog[:document_facets].insert(document_id: perseus_id, facet: "author", value: "Homer")
    Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                       declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
  end

  def seed(slug, urn, language, title, line)
    source = @sources[slug] ||= Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter",
                                                           license_class: "open")
    doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                       content_sha256: "x", revision: 1)
    [line, "second line"].each_with_index do |text, index|
      @catalog[:passages].insert(document_id: doc.id, urn: "#{urn}:1.#{index + 1}", sequence: index,
                                 language: language, text: text, text_normalized: text, content_sha_raw: "x",
                                 revision: 1, withdrawn: false, annotations_json: "{}")
    end
  end

  def render(result)
    out, = capture_io { Nabu::CLI.new.send(:print_show, result, catalog: @catalog) }
    out.lines
  end

  def index_of(lines, pattern)
    lines.index { |line| line.match?(pattern) }
  end

  def test_document_card_prints_the_work_line_before_the_passage_list
    lines = render(Nabu::Query::Show.new(catalog: @catalog).run(PERSEUS))
    work = index_of(lines, /^  work: Iliad \(cts:tlg0012\.tlg001\) — this document: edition; 2 other holdings$/)
    passages = index_of(lines, /^  passages \(2\):$/)

    refute_nil work
    refute_nil passages
    assert_operator work, :<, passages
    assert_operator index_of(lines, /^    #{Regexp.escape(CLLG)} \[grc\] cllg-freed, edition$/), :<, passages
  end

  def test_document_card_names_its_author_in_the_header
    lines = render(Nabu::Query::Show.new(catalog: @catalog).run(PERSEUS))
    author = index_of(lines, /^  author: Homer$/)

    refute_nil author
    assert_operator author, :<, index_of(lines, /^  passages \(2\):$/)
  end

  def test_document_card_without_an_author_prints_no_author_line
    lines = render(Nabu::Query::Show.new(catalog: @catalog).run(CLLG))

    assert_nil index_of(lines, /author:/)
  end

  def test_range_card_prints_the_work_line_before_the_slice
    lines = render(Nabu::Query::Show.new(catalog: @catalog).run("#{PERSEUS}:1.1-1.2"))
    work = index_of(lines, /^  work: Iliad /)

    refute_nil work
    assert_operator work, :<, index_of(lines, /^  range: /)
  end

  def test_passage_card_names_the_author_beside_its_document
    result = Nabu::Query::Show.new(catalog: @catalog).run("#{PERSEUS}:1.1")

    assert_equal "Homer", result.author
    lines = render(result)
    document = index_of(lines, /^  document: #{Regexp.escape(PERSEUS)} — Iliad$/)

    refute_nil document
    assert_equal "  author: Homer\n", lines[document + 1]
  end

  def test_passage_card_keeps_its_work_line_at_the_foot
    lines = render(Nabu::Query::Show.new(catalog: @catalog).run("#{PERSEUS}:1.1"))

    assert_nil index_of(lines, /^  work: /), "the passage card's work line stays a footer, printed by #show"
  end
end
