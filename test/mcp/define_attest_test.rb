# frozen_string_literal: true

require "test_helper"
require "json"

module MCP
  # The define tool's `attest`: each entry's senses with the passages the
  # dictionary's own citations under that sense reach, counted, the
  # earliest dated, a few with snippets, and the entry's coverage; the
  # same record rides on an entry opened by its address (nabu_show), which
  # is what the Dictionary page draws.
  class DefineAttestTest < Minitest::Test
    include StoreTestDB

    HDT = "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2"

    def setup
      @catalog = class_template_db do |db|
        lexica = Nabu::Store::Source.create(slug: "lexica", name: "Perseus Lexica", adapter_class: "Nabu::Adapters::Lexica",
                                            license: "CC BY-SA 4.0", license_class: "attribution", enabled: true)
        Nabu::Store::DictionaryLoader.new(db: db, source: lexica)
                                     .load_from(Nabu::Adapters::Lexica.new, workdir: Nabu::TestSupport.fixtures("lexica"))
        texts = Nabu::Store::Source.create(slug: "perseus", name: "Perseus", adapter_class: "TestAdapter",
                                           license_class: "attribution", enabled: true)
        doc = Nabu::Store::Document.create(source_id: texts.id, urn: HDT, title: "Histories", language: "grc",
                                           content_sha256: "x", revision: 1)
        db[:document_axes].insert(document_id: doc.id, not_before: -430, not_after: -430, date_class: "composition",
                                  axis_source: "test")
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{HDT}:3.142", sequence: 1, language: "grc",
                                    text: "τῶν χρημάτων λόγον ὑμῖν δώσω", text_normalized: "x", content_sha_raw: "x",
                                    revision: 1)
      end
    end

    def call(name, arguments)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil, lects: nil)
      JSON.parse(tools.call(name, arguments)[:content][0][:text])
    end

    def logos(arguments = {})
      call("nabu_define", { "lemma" => "λόγος", "lang" => "grc" }.merge(arguments))
        .fetch("entries").find { |entry| entry.fetch("dictionary") == "lsj" }
    end

    def test_attest_carries_each_sense_with_its_counts_its_earliest_and_snippets
      attest = logos("attest" => true).fetch("attestations")
      assert attest.fetch("sensed")
      money = attest.fetch("senses").find { |sense| sense["path"] == "I.1" }
      assert_equal "account of money handled", money.fetch("gloss")
      assert_operator money.fetch("cited"), :>, 1
      assert_equal 1, money.fetch("resolved")
      assert_equal({ "label" => "Hdt. 3.142", "urn" => "#{HDT}:3.142", "date" => "430 BCE" }, money.fetch("earliest"))
      passage = money.fetch("passages").first
      assert_equal "τῶν χρημάτων ⟪λόγον⟫ ὑμῖν δώσω", passage.fetch("snippet")
      coverage = attest.fetch("coverage")
      assert_equal 1, coverage.fetch("resolved")
      assert_equal coverage.fetch("citations") - 1, coverage.fetch("unresolved").values.sum
      assert_includes coverage.fetch("unresolved").keys, "work not held"
    end

    def test_without_attest_the_entry_is_as_before
      refute logos.key?("attestations")
    end

    def test_an_entry_opened_by_its_address_carries_the_same_record
      urn = logos.fetch("urn")
      shown = call("nabu_show", { "urn" => urn })
      assert_equal logos("attest" => true).fetch("attestations"), shown.fetch("attestations")
    end
  end
end
