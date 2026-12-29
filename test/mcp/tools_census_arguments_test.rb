# frozen_string_literal: true

require "test_helper"

module MCP
  # The census arguments the command line had and the tools lacked, each a
  # pass-through of the query the command reads:
  #
  # - nabu_list's shelves of one source — `entries` (Query::List#entries),
  #   `collections`, `loans` (the census, or one code's documents) — and
  #   `by_date` (the whole library's dated documents per century), with
  #   `tier` on the census of sources;
  # - nabu_status's `tier`;
  # - nabu_language's `curve` and `mixing` (Query::LanguageCensus).
  #
  # The loans shape is the Coptic Scriptorium parser's {code => tokens};
  # the dictionary rows are Lewis & Short heads.
  class ToolsCensusArgumentsTest < Minitest::Test
    include StoreTestDB
    include TierLibrary

    def setup
      @catalog = tier_library_seed(store_test_db)
      @cs = Nabu::Store::Source.create(slug: "cs", name: "Coptic", adapter_class: "T", license_class: "open")
      mark = document(@cs, "urn:nabu:cs:nt:mark", "cop", dated: [350, 450])
      besa = document(@cs, "urn:nabu:cs:besa:letters", "cop", dated: [-50, -30])
      passage(mark, "urn:nabu:cs:nt:mark:1", { "grc" => 2, "hbo" => 1 })
      passage(mark, "urn:nabu:cs:nt:mark:2", { "grc" => 1 })
      passage(besa, "urn:nabu:cs:besa:letters:1", { "grc" => 3 })
      ls = Nabu::Store::Source.create(slug: "lexica", name: "Lexica", adapter_class: "T", license_class: "open")
      dictionary = @catalog[:dictionaries].insert(source_id: ls.id, slug: "ls", title: "Lewis & Short", language: "lat")
      [%w[n1 arma arms], ["n2", "armo", "to arm"], %w[n3 virtus manliness]].each do |entry_id, headword, gloss|
        @catalog[:dictionary_entries].insert(dictionary_id: dictionary, urn: "urn:nabu:lexica:ls:#{entry_id}",
                                             entry_id: entry_id, key_raw: headword, headword: headword,
                                             headword_folded: headword, gloss: gloss, body: headword,
                                             content_sha256: "x", revision: 1, withdrawn: false)
      end
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil, registry: tier_registry)
    end

    def document(source, urn, language, dated: nil)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn.split(":").last,
                                         language: language, content_sha256: "x", revision: 1, withdrawn: false)
      if dated
        @catalog[:document_axes].insert(document_id: doc.id, not_before: dated[0], not_after: dated[1],
                                        precision: "x", axis_source: "test")
      end
      doc
    end

    def passage(document, urn, loans)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: urn.split(":").last.to_i, language: "cop", text: "ⲡⲛⲟⲩⲧⲉ",
        text_normalized: "ⲡⲛⲟⲩⲧⲉ", content_sha_raw: "x", revision: 1, withdrawn: false,
        annotations_json: Nabu::Store::ContentHash.canonical_json({ "tokens" => [], "loans" => loans })
      )
    end

    def call(tool, args)
      result = @tools.call(tool, args)
      refute result[:isError], result.dig(:content, 0, :text)
      text = result.dig(:content, 0, :text)
      text.start_with?("{") ? JSON.parse(text) : text
    end

    def test_entries_list_a_dictionarys_heads_in_order
      page = call("nabu_list", { "browse" => "entries", "source" => "lexica", "limit" => 2 })

      assert_equal(%w[arma armo], page["rows"].map { |row| row["headword"] })
      assert_equal 3, page["total"]
      assert_equal "ls", page["rows"].first["dictionary"]
      assert_equal "nabu list lexica --entries --limit 2", page["command"]
      by_name = call("nabu_list", { "browse" => "entries", "source" => "ls", "prefix" => "vir" })

      assert_equal(["virtus"], by_name["rows"].map { |row| row["headword"] })
      assert_equal "ls", by_name["dictionary"]
    end

    def test_collections_count_a_sources_documents_per_collection
      page = call("nabu_list", { "browse" => "collections", "source" => "cs" })

      assert_equal [{ "collection" => "besa", "documents" => 1 }, { "collection" => "nt", "documents" => 1 }],
                   page["rows"]
      assert_equal "nabu list cs --collections", page["command"]
    end

    def test_loans_give_the_census_and_one_codes_documents
      census = call("nabu_list", { "browse" => "loans", "source" => "cs" })

      assert_equal [{ "code" => "grc", "docs" => 2, "passages" => 3, "tokens" => 6 },
                    { "code" => "hbo", "docs" => 1, "passages" => 1, "tokens" => 1 }], census["rows"]
      assert_equal "nabu list cs --loans", census["command"]
      documents = call("nabu_list", { "source" => "cs", "loans" => "hbo" })

      assert_equal(["urn:nabu:cs:nt:mark"], documents["rows"].map { |row| row["urn"] })
      assert_equal "nabu list cs --loans hbo --limit 20", documents["command"]
    end

    def test_by_date_counts_the_dated_library_per_century
      census = call("nabu_list", { "browse" => "by_date" })

      assert_equal(["1st c. BCE", "4th c. CE"], census["rows"].map { |row| row["century"] })
      assert_equal [{ "source" => "cs", "documents" => 1 }], census["rows"].first["sources"]
      assert_equal 2, census["dated_documents"]
      assert_equal "nabu list --by-date", census["command"]
    end

    def test_tier_narrows_the_census_of_sources_and_the_status
      sources = call("nabu_list", { "browse" => "sources", "tier" => "print" })

      assert_equal(["books"], sources["rows"].map { |row| row["source"] })
      assert_equal "nabu list --tier print", sources["command"]
      status = call("nabu_status", { "tier" => "core" })

      assert_equal(%w[cs hymns lexica poems], status["sources"].map { |row| row["slug"] })
    end

    def test_the_shelf_arguments_are_refused_off_their_lists
      [{ "browse" => "entries" }, { "browse" => "documents", "source" => "cs", "loans" => "grc" },
       { "browse" => "authors", "tier" => "core" }, { "browse" => "by_date", "source" => "cs" },
       { "browse" => "entries", "source" => "lexica", "offset" => 2 }].each do |args|
        assert_raises(Nabu::MCP::Tools::InvalidArguments, args.inspect) { @tools.call("nabu_list", args) }
      end
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_status", { "source" => "cs", "tier" => "core" })
      end
    end

    def test_language_curve_and_mixing_say_an_unbuilt_rollup_in_words
      assert_match(/rollups are not/, call("nabu_language", { "code" => "cop", "curve" => true }))
      assert_match(/rollups are not/, call("nabu_language", { "mixing" => true }))
    end

    # The rollup rows as the builder writes them (migration 038's shape).
    def test_language_curve_and_mixing_read_the_rollups
      @catalog[:language_curve].insert(language: "cop", century: -1, basis: nil, source_id: @cs.id, documents: 1,
                                       passages: 1)
      @catalog[:language_curve].insert(language: "cop", century: 4, basis: nil, source_id: @cs.id, documents: 1,
                                       passages: 2)
      @catalog[:language_mix].insert(document_id: 1, source_id: @cs.id, urn: "urn:nabu:cs:nt:mark",
                                     languages: "cop", language_count: 1, switches: 0)
      @catalog[:language_mix].insert(document_id: 2, source_id: @cs.id, urn: "urn:nabu:cs:besa:letters",
                                     languages: "cop grc", language_count: 2, switches: 1)
      curve = call("nabu_language", { "code" => "cop", "curve" => true })

      assert_equal "language_curve", curve["type"]
      assert_equal([["1st c. BCE", 1, 1], ["4th c. CE", 1, 2]],
                   curve["centuries"].map { |row| row.values_at("century", "documents", "passages") })
      assert_equal "nabu language cop --curve", curve["command"]
      mixing = call("nabu_language", { "mixing" => true })

      assert_equal 1, mixing["mixed_documents"]
      assert_equal [{ "languages" => 1, "documents" => 1 }, { "languages" => 2, "documents" => 1 }], mixing["by_size"]
      assert_equal [{ "languages" => "cop grc", "documents" => 1 }], mixing["inventories"]
      assert_equal "cs", mixing["sources"].first["slug"]
      assert_equal "nabu language --mixing", mixing["command"]
    end

    def test_language_curve_and_mixing_are_refused_out_of_shape
      [{ "curve" => true }, { "mixing" => true, "code" => "lat" },
       { "curve" => true, "mixing" => true, "code" => "lat" },
       { "curve" => true, "code" => "lat", "list" => true }].each do |args|
        assert_raises(Nabu::MCP::Tools::InvalidArguments, args.inspect) { @tools.call("nabu_language", args) }
      end
    end
  end
end
