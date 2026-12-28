# frozen_string_literal: true

require "test_helper"

module MCP
  # What the reader's pages ask of the tool layer beyond the record
  # fields: the lines around a passage (nabu_show `context`), the citation
  # text `nabu cite` prints (one source: Query::Cite + CiteFormat), the
  # document's own upstream address, and a date on each search hit (one
  # batched read per page, the lemma date order's DocumentDate). Every key
  # is additive and present-only; a withheld document still answers only
  # its note.
  class ToolsShowReaderTest < Minitest::Test
    include StoreTestDB

    DOC = "urn:cts:latinLit:phi0690.phi003.perseus-lat2"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @ledger = ledger_test_db
      @source = Nabu::Store::Source.create(slug: "cantus", name: "Cantus Database", adapter_class: "TestAdapter",
                                           license_class: "attribution", license: "CC BY-NC-SA 4.0",
                                           upstream_url: "https://cantusdatabase.org", enabled: true)
      @document = Nabu::Store::Document.create(
        source_id: @source.id, urn: DOC, title: "Aeneid", language: "lat", content_sha256: "x", revision: 1,
        metadata_json: JSON.generate("url" => "https://cantusdatabase.org/chant/7/")
      )
      %w[arma virumque cano troiae qui primus ab oris italiam fato].each_with_index do |word, index|
        Nabu::Store::Passage.create(document_id: @document.id, urn: "#{DOC}:1.#{index + 1}", sequence: index,
                                    language: "lat", text: "#{word} verse", text_normalized: "#{word} verse",
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1)
      end
      @catalog[:document_axes].insert(document_id: @document.id, not_before: -29, not_after: -19,
                                      date_class: "composition", axis_source: "test")
    end

    def teardown
      @fulltext.disconnect
    end

    def tools(ledger: @ledger)
      Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, ledger: ledger)
    end

    def call(tool, args, ledger: @ledger)
      text = tools(ledger: ledger).call(tool, args)[:content][0][:text]
      JSON.parse(text)
    rescue JSON::ParserError
      text
    end

    # -- (a) the lines around a passage ------------------------------------------

    def test_context_returns_the_lines_around_the_passage_with_what_lies_beyond
      body = call("nabu_show", { "urn" => "#{DOC}:1.5", "context" => 2 })

      window = body.fetch("window")
      assert_equal "#{DOC}:1.5", window.fetch("anchor")
      assert_equal((3..7).map { |line| "#{DOC}:1.#{line}" }, window.fetch("passages").map { |line| line["urn"] })
      assert_equal [2, 3], window.values_at("more_before", "more_after")
      line = window.fetch("passages").first
      assert_equal %w[lat attribution], line.values_at("language", "license_class"), "every line keeps its labels"
      assert_equal "qui verse", window.fetch("passages")[2].fetch("text")
      assert_equal "qui verse", body.fetch("text"), "the passage payload itself is unchanged"
    end

    def test_without_context_the_payload_carries_no_window
      refute call("nabu_show", { "urn" => "#{DOC}:1.5" }).key?("window")
    end

    def test_context_on_a_document_says_it_takes_a_passage
      body = call("nabu_show", { "urn" => DOC, "context" => 2 })
      refute body.key?("window")
      assert_match(/passage urn/, body.fetch("window_note"))
    end

    def test_context_is_bounded
      body = call("nabu_show", { "urn" => "#{DOC}:1.5", "context" => 100_000 })
      assert_equal 10, body.dig("window", "passages").size
      assert_operator Nabu::MCP::Tools::SHOW_CONTEXT_CAP, :<=, Nabu::MCP::Tools::SHOW_MAX_PASSAGES_CAP
    end

    def test_a_withheld_passage_answers_only_its_note_even_with_context
      secret = Nabu::Store::Source.create(slug: "adhoc", name: "Ad hoc", adapter_class: "TestAdapter",
                                          license_class: "restricted", enabled: true)
      doc = Nabu::Store::Document.create(source_id: secret.id, urn: "urn:nabu:adhoc:1", title: "S", language: "lat",
                                         content_sha256: "x", revision: 1)
      %w[alpha beta gamma].each_with_index do |word, index|
        Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:nabu:adhoc:1:#{index}", sequence: index,
                                    language: "lat", text: "#{word} secretum", text_normalized: word,
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1)
      end
      text = tools.call("nabu_show", { "urn" => "urn:nabu:adhoc:1:1", "context" => 2 })[:content][0][:text]
      assert_match(/excludes by default/, text)
      refute_match(/secretum|citation|window/, text)
    end

    # -- (b) the citation `nabu cite` prints ----------------------------------------

    def test_the_citation_is_the_text_nabu_cite_prints
      [DOC, "#{DOC}:1.3"].each do |urn|
        body = call("nabu_show", { "urn" => urn })
        expected = Nabu::Query::CiteFormat.text(Nabu::Query::Cite.new(catalog: @catalog, ledger: @ledger).run(urn))
        assert_equal expected, body.fetch("citation"), urn
        assert_includes body.fetch("citation"), "Licence: CC BY-NC-SA 4.0 [attribution]"
      end
    end

    # The printed edition's place and publisher reach the tool's citation:
    # the record is the one the Perseus adapter mines from the real Iliad
    # fixture, and the payload answers the philologist's citation task
    # (author, work, passage, editors, place, in that order).
    def test_a_perseus_citation_names_the_edition_place_and_publisher
      fixtures = File.join(Nabu::TestSupport.fixtures("perseus"), "greekLit")
      adapter = Nabu::Adapters::Perseus.new
      iliad = adapter.discover(fixtures).find { |ref| ref.id.end_with?("tlg0012.tlg001.perseus-grc2") }
      parsed = adapter.parse(iliad)
      perseus = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus", adapter_class: "Nabu::Adapters::Perseus",
                                           license_class: "attribution", license: "CC BY-SA 4.0", enabled: true)
      doc = Nabu::Store::Document.create(source_id: perseus.id, urn: parsed.urn, title: parsed.title, language: "grc",
                                         content_sha256: "x", revision: 1,
                                         metadata_json: JSON.generate(parsed.metadata))
      @catalog[:document_facets].insert(document_id: doc.id, facet: "author", value: parsed.metadata["author"])
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{parsed.urn}:9.413", sequence: 0, language: "grc",
                                  text: "εἰ μέν κ᾽ αὖθι μένων", text_normalized: "ει μεν κ αυθι μενων",
                                  annotations_json: "{}", content_sha_raw: "x", revision: 1)

      raw = tools.call("nabu_show", { "urn" => "#{parsed.urn}:9.413" })[:content][0][:text]
      assert_match(/"cit\w*"\s*:\s*"[^"]*Homer[^"]*Iliad[^"]*9\.413[^"]*Monro[^"]*Allen[^"]*Oxford/, raw)
      assert_includes JSON.parse(raw).fetch("citation"), "Oxford: Clarendon Press, 1908-1920"
    end

    def test_a_range_carries_no_citation_of_its_own
      refute call("nabu_show", { "urn" => "#{DOC}:1.1-1.3" }).key?("citation")
    end

    # -- (d) the document's own upstream address -------------------------------------

    def test_the_document_url_rides_where_the_catalogue_holds_it
      [DOC, "#{DOC}:1.3", "#{DOC}:1.1-1.3"].each do |urn|
        assert_equal "https://cantusdatabase.org/chant/7/", call("nabu_show", { "urn" => urn }).fetch("document_url"),
                     urn
      end
      @catalog[:documents].where(id: @document.id).update(metadata_json: "{}")
      refute call("nabu_show", { "urn" => "#{DOC}:1.3" }).key?("document_url"), "absent when not held"
    end

    # A git-fetched document: its file in upstream's repository at the pin.
    def test_a_git_checkouts_document_url_is_its_file_at_the_pin
      sha = "daa9bbe6fd77aaaabbbbccccddddeeeeffff0000"
      Dir.mktmpdir do |canonical|
        root = File.join(canonical, "perseus-greek")
        FileUtils.mkdir_p(File.join(root, ".git"))
        perseus = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus", adapter_class: "TestAdapter",
                                             license_class: "attribution", enabled: true,
                                             upstream_url: "https://github.com/PerseusDL/canonical-greekLit")
        iliad = Nabu::Store::Document.create(
          source_id: perseus.id, urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", title: "Iliad",
          language: "grc", content_sha256: "x", revision: 1,
          canonical_path: File.join(root, "data/tlg0012/tlg001/tlg0012.tlg001.perseus-grc2.xml")
        )
        Nabu::Store::Passage.create(document_id: iliad.id, urn: "#{iliad.urn}:1.1", sequence: 0, language: "grc",
                                    text: "μῆνιν", text_normalized: "μηνιν", annotations_json: "{}",
                                    content_sha_raw: "x", revision: 1)
        @ledger[:pins].insert(source_slug: "perseus-greek", repo_url: "https://github.com/PerseusDL/canonical-greekLit",
                              last_sync_sha: sha)

        expected = "https://github.com/PerseusDL/canonical-greekLit/blob/#{sha}/" \
                   "data/tlg0012/tlg001/tlg0012.tlg001.perseus-grc2.xml"
        assert_equal expected, call("nabu_show", { "urn" => "#{iliad.urn}:1.1" }).fetch("document_url")
        assert_equal expected, call("nabu_show", { "urn" => iliad.urn }).fetch("document_url")
        refute call("nabu_show", { "urn" => "#{iliad.urn}:1.1" }, ledger: nil).key?("document_url"),
               "without the pin no address is built"
      end
    end

    # A document the pin no longer holds — withdrawn after upstream
    # rewrote its file, or kept from the attic after upstream deleted it —
    # answers its file at the last commit that held it, never the pin.
    def test_a_document_the_pin_no_longer_holds_answers_the_last_commit_that_held_it
      Dir.mktmpdir do |canonical|
        root = File.join(canonical, "perseus-latin")
        rewritten = "data/phi0474/phi036/phi0474.phi036.perseus-lat1.xml"
        deleted = "data/phi0914/phi00131/phi0914.phi00131.perseus-lat1.xml"
        held = git_history(root, { rewritten => "old", deleted => "liber" }, { rewritten => "new", deleted => nil })
        FileUtils.mkdir_p(File.join(root, ".attic", File.dirname(deleted)))
        File.write(File.join(root, ".attic", deleted), "liber")
        repo = "https://github.com/PerseusDL/canonical-latinLit"
        latin = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus", adapter_class: "TestAdapter",
                                           license_class: "attribution", enabled: true, upstream_url: repo)
        @ledger[:pins].insert(source_slug: "perseus-latin", repo_url: repo, last_sync_sha: held.last)
        withdrawn = latin_document(latin, "urn:cts:latinLit:phi0474.phi036.perseus-lat1", File.join(root, rewritten),
                                   withdrawn: true, withdrawn_at: Time.now + 60)
        retired = latin_document(latin, "urn:cts:latinLit:phi0914.phi00131.perseus-lat1",
                                 File.join(root, ".attic", deleted), retired_upstream: true)

        assert_equal "#{repo}/blob/#{held.first}/#{rewritten}",
                     call("nabu_show", { "urn" => withdrawn.urn }).fetch("document_url")
        assert_equal "#{repo}/blob/#{held.first}/#{rewritten}",
                     call("nabu_show", { "urn" => "#{withdrawn.urn}:1.1" }).fetch("document_url")
        assert_equal "#{repo}/blob/#{held.first}/#{deleted}",
                     call("nabu_show", { "urn" => "#{retired.urn}:1.1" }).fetch("document_url")
      end
    end

    def latin_document(source, urn, path, **flags)
      document = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: "t", language: "lat",
                                              content_sha256: "x", revision: 1, canonical_path: path, **flags)
      Nabu::Store::Passage.create(document_id: document.id, urn: "#{urn}:1.1", sequence: 0, language: "lat",
                                  text: "verba", text_normalized: "verba", annotations_json: "{}",
                                  content_sha_raw: "x", revision: 1)
      document
    end

    # A git repository at +root+ with one commit per step (path => text,
    # nil deletes); the commit ids in order.
    def git_history(root, *steps)
      FileUtils.mkdir_p(root)
      git = ->(*args) { Nabu::Shell.run("git", "-C", root, "-c", "user.email=t@t", "-c", "user.name=t", *args).strip }
      git.call("init", "-q")
      steps.map do |step|
        step.each do |path, text|
          next git.call("rm", "-q", path) if text.nil?

          FileUtils.mkdir_p(File.dirname(File.join(root, path)))
          File.write(File.join(root, path), text)
          git.call("add", path)
        end
        git.call("commit", "-q", "-m", "step")
        git.call("rev-parse", "HEAD")
      end
    end

    # -- (c) a date on each search hit -------------------------------------------------

    def test_search_hits_carry_their_documents_date_when_one_is_held
      undated = Nabu::Store::Document.create(source_id: @source.id, urn: "urn:nabu:cantus:x", title: "X",
                                             language: "lat", content_sha256: "x", revision: 1)
      Nabu::Store::Passage.create(document_id: undated.id, urn: "urn:nabu:cantus:x:1", sequence: 0, language: "lat",
                                  text: "arma nova", text_normalized: "arma nova", annotations_json: "{}",
                                  content_sha_raw: "x", revision: 1)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

      matches = call("nabu_search", { "query" => "arma" }).fetch("matches").to_h { |hit| [hit["urn"], hit] }
      assert_equal({ "span" => "29–19 BCE", "basis" => "composition", "basis_label" => "composition",
                     "century" => "1st c. BCE",
                     "not_before" => -29, "not_after" => -19 },
                   matches.fetch("#{DOC}:1.1").fetch("date"))
      refute matches.fetch("urn:nabu:cantus:x:1").key?("date"), "an undated document's hit adds no key"
    end
  end
end
