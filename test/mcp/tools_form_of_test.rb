# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module MCP
  # From a form to its lemma on the assistant's surface: a nabu_search
  # `lemma` call that misses because the word is an inflected form (tulit)
  # answers with the present-only `form_of` key — every lemma the spelling
  # belongs to, with counts, attestations and sources — read from the
  # precompiled form index (Query::FormOf), the CLI's parity.
  class ToolsFormOfTest < Minitest::Test
    def payload(result) = JSON.parse(result[:content].fetch(0).fetch(:text))

    def test_a_lemma_miss_on_a_form_names_its_lemmas
      with_corpus do |catalog, fulltext|
        body = payload(search(catalog, fulltext, "lemma" => "tulit", "lang" => "lat"))
        assert_empty body.fetch("matches")
        rows = body.fetch("form_of")
        assert_equal([["fero", 2], ["tollo", 1]], rows.map { |row| row.values_at("lemma", "passages_spelled") })
        fero = rows.first
        assert_equal({ "lat" => { "gold" => 1, "silver" => 1 } }, fero.fetch("attestations"))
        assert_equal %w[proiel silvery], fero.fetch("sources")
        assert_match(/tulit is not a lemma here — it is a form of fero \(2 passages\), tollo \(1\)/,
                     body.fetch("note"))
        assert_match(/lemma: "fero"/, body.fetch("note"))
      end
    end

    # A lemma the filters leave out is still a lemma: the note never calls
    # it "not a lemma here", and no form_of rows offer other lemmas instead.
    def test_a_filtered_miss_on_a_lemma_keeps_it_a_lemma
      with_corpus do |catalog, fulltext|
        body = payload(search(catalog, fulltext, "lemma" => "amor", "lang" => "lat", "license" => "nc"))
        assert_empty body.fetch("matches")
        refute body.key?("form_of")
        refute_match(/not a lemma here/, body.fetch("note"))
        assert_match(/amor is a lemma; no passage carrying it is left under the filters or the tier read/,
                     body.fetch("note"))
        assert_match(/spelled so it is also a form of amo \(1 passage\)/, body.fetch("note"))
      end
    end

    def test_a_plain_miss_carries_no_form_of_key
      with_corpus do |catalog, fulltext|
        body = payload(search(catalog, fulltext, "lemma" => "nusquamque", "lang" => "lat"))
        refute body.key?("form_of"), "present-only: absent when no lemma carries the spelling"
      end
    end

    def test_hits_carry_no_form_of_key
      with_corpus do |catalog, fulltext|
        body = payload(search(catalog, fulltext, "lemma" => "fero", "lang" => "lat"))
        refute_empty body.fetch("matches")
        refute body.key?("form_of")
      end
    end

    private

    def search(catalog, fulltext, args)
      Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext).call("nabu_search", args)
    end

    def with_corpus
      Dir.mktmpdir("nabu-form-of-mcp") do |root|
        fulltext_path = File.join(root, "fulltext.sqlite3")
        catalog = Nabu::Store.connect(File.join(root, "catalog.sqlite3"))
        Nabu::Store.migrate!(catalog)
        Nabu::Store.setup!(catalog)
        seed
        fulltext = Nabu::Store.connect_fulltext(fulltext_path)
        Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, lemma_tiers: { "silvery" => "silver" })
        Nabu::Query::LemmaFormIndex.ensure!(fulltext)
        Nabu::Store::LemmaRollup.rebuild!(catalog: catalog, fulltext_path: fulltext_path)
        yield catalog, fulltext
      ensure
        fulltext&.disconnect
        catalog&.disconnect
      end
    end

    def seed
      gold = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
      silver = Nabu::Store::Source.create(slug: "silvery", name: "S", adapter_class: "X", license_class: "open")
      doc = document(gold, "urn:t:lat")
      passage(doc, 1, [%w[fero tulit]])
      passage(doc, 2, [%w[tollo tulit]])
      passage(doc, 3, [%w[amor amor]])
      passage(doc, 4, [%w[amo amor]])
      passage(document(silver, "urn:s:lat"), 1, [%w[fero tulit]])
    end

    def document(source, urn)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "lat",
                                   content_sha256: "x", revision: 1)
    end

    def passage(doc, sequence, pairs)
      tokens = pairs.map { |lemma, form| { "lemma" => lemma, "form" => form } }
      text = pairs.map(&:last).join(" ")
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence,
                                  language: "lat", text: text, text_normalized: text,
                                  annotations_json: JSON.generate({ "tokens" => tokens }),
                                  content_sha_raw: "x", revision: 1)
    end
  end
end
