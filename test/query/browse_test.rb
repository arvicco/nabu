# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Browse: the author and work browse, paged with an exact
  # total. Rows are real catalogue rows (2026-12-27): Perseus' Homer and
  # Plato, Greek and English, beside one private holding that must never
  # be named or counted when its class is held out.
  class BrowseTest < Minitest::Test
    include StoreTestDB

    DOCS = [
      ["perseus-greek", "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", "Iliad", "grc", "Homer"],
      ["perseus-greek", "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4", "Iliad", "eng", "Homer"],
      ["perseus-greek", "urn:cts:greekLit:tlg0012.tlg002.perseus-grc2", "Odyssey", "grc", "Homer"],
      ["perseus-greek", "urn:cts:greekLit:tlg0059.tlg030.perseus-grc2", "Republic", "grc", "Plato"],
      ["adhoc", "urn:cts:greekLit:tlg0059.tlg030.adhoc-grc1", "Republic", "grc", "Plato Secretus"]
    ].freeze

    def setup
      @catalog = store_test_db
      sources = {}
      DOCS.each do |slug, urn, title, language, author|
        source = sources[slug] ||= Nabu::Store::Source.create(
          slug: slug, name: slug, adapter_class: "TestAdapter",
          license_class: slug == "adhoc" ? "research_private" : "open"
        )
        doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                           content_sha256: "x", revision: 1)
        @catalog[:document_facets].insert(document_id: doc.id, facet: "author", value: author)
        @catalog[:passages].insert(document_id: doc.id, urn: "#{urn}:1.1", sequence: 0, language: language,
                                   text: title, text_normalized: title, content_sha_raw: "x", revision: 1,
                                   withdrawn: false, annotations_json: "{}")
      end
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
      @browse = Nabu::Query::Browse.new(catalog: @catalog)
    end

    HELD_OUT = %w[research_private restricted].freeze

    def test_authors_are_counted_by_live_documents_most_first
      page = @browse.authors(exclude: HELD_OUT)

      assert_equal 2, page.total
      assert_equal([%w[Homer 3], %w[Plato 1]], page.rows.map { |row| [row.author, row.documents.to_s] })
    end

    def test_a_held_out_class_is_never_named_or_counted
      names = @browse.authors.rows.map(&:author)

      assert_includes names, "Plato Secretus", "without exclusion every author is listed"
      refute_includes @browse.authors(exclude: HELD_OUT).rows.map(&:author), "Plato Secretus"
      republic = @browse.works(exclude: HELD_OUT).rows.find { |row| row.title == "Republic" }

      assert_equal 1, republic.documents, "the private edition is not counted among the holdings"
    end

    def test_authors_page_with_offset_and_keep_the_total
      page = @browse.authors(limit: 1, offset: 1, exclude: HELD_OUT)

      assert_equal 2, page.total
      assert_equal ["Plato"], page.rows.map(&:author)
    end

    def test_prefix_is_case_blind_and_literal
      assert_equal ["Homer"], @browse.authors(prefix: "hom", exclude: HELD_OUT).rows.map(&:author)
      assert_empty @browse.authors(prefix: "%", exclude: HELD_OUT).rows, "a LIKE wildcard is taken literally"
    end

    def test_authors_narrow_to_a_source_and_a_language
      assert_equal ["Homer"], @browse.authors(lang: "eng").rows.map(&:author)
      assert_equal ["Plato Secretus"], @browse.authors(source: "adhoc").rows.map(&:author)
    end

    def test_works_list_the_registry_with_holdings
      page = @browse.works(exclude: HELD_OUT)

      assert_equal 2, page.total, "the registry files a work held more than once (the Odyssey is held once)"
      iliad = page.rows.first

      assert_equal ["Iliad", 2], [iliad.title, iliad.documents]
      assert_equal "cts:tlg0012.tlg001", iliad.key
    end

    def test_works_by_prefix_and_language
      assert_equal ["Republic"], @browse.works(prefix: "rep").rows.map(&:title)
      assert_equal ["cts:tlg0012.tlg001"], @browse.works(prefix: "cts:tlg0012").rows.map(&:key)
      assert_equal ["Iliad"], @browse.works(lang: "grc", source: "perseus-greek", prefix: "il").rows.map(&:title)
    end

    def test_an_authors_works_take_in_the_works_held_once
      page = @browse.works(author: "homer", exclude: HELD_OUT)

      assert_equal 2, page.total
      assert_equal([["cts:tlg0012.tlg001", 2], ["urn:cts:greekLit:tlg0012.tlg002.perseus-grc2", 1]],
                   page.rows.map { |row| [row.key, row.documents] })
      assert_equal ["Republic"], @browse.works(author: "Plato", exclude: HELD_OUT).rows.map(&:title)
      assert_empty @browse.works(author: "Secretus", exclude: HELD_OUT).rows, "a private author's works stay out"
    end

    # The author is matched as a name first: "Vergil" is Vergil, and the
    # names merely containing it (the Appendix Vergiliana, Polydore
    # Vergil — live facet values) follow, each row naming the author it
    # was matched on and whether the name was the one asked for.
    def test_an_exact_author_name_comes_first_and_wider_matches_are_labelled
      latin = Nabu::Store::Source.create(slug: "perseus-latin", name: "L", adapter_class: "TestAdapter",
                                         license_class: "open")
      [["urn:x:aeneid", "Aeneid", "Vergil"], ["urn:x:culex", "Culex", "Appendix Vergiliana"],
       ["urn:x:ciris", "Ciris", "Appendix Vergiliana"], ["urn:x:anglica", "Anglica Historia", "Polydore Vergil"]]
        .each do |urn, title, author|
          doc = Nabu::Store::Document.create(source_id: latin.id, urn: urn, title: title, language: "lat",
                                             content_sha256: "x", revision: 1)
          @catalog[:document_facets].insert(document_id: doc.id, facet: "author", value: author)
        end

      rows = @browse.works(author: "vergil", exclude: HELD_OUT).rows
      assert_equal(["Aeneid", "Anglica Historia", "Ciris", "Culex"], rows.map(&:title))
      assert_equal([true, false, false, false], rows.map(&:exact))
      assert_equal(["Vergil", "Polydore Vergil", "Appendix Vergiliana", "Appendix Vergiliana"], rows.map(&:author))
      plato = @browse.works(author: "Plato", exclude: HELD_OUT).rows.first
      assert plato.exact
      assert_equal "Plato", plato.author
    end

    def test_an_unknown_source_names_the_nearest
      error = assert_raises(Nabu::Query::Browse::Error) { @browse.authors(source: "perseus-gree") }

      assert_match(/perseus-greek/, error.message)
    end
  end
end
