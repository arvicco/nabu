# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_define `lang` for a language with no dictionary of its own: the
  # pointer (config/dictionary_pointers.yml) names the dictionary filed
  # under another code — Eblaite → the Ebla glossary, Early Akkadian as
  # Oracc tags it — in place of the bare list of shelf languages.
  class ToolsDictionaryPointerTest < Minitest::Test
    include StoreTestDB

    EBLA = "oracc-dcclt-ebla-akk-x-earakk"

    def setup
      @catalog = store_test_db
      oracc = Nabu::Store::Source.create(slug: "oracc", name: "Oracc", adapter_class: "X", license_class: "open")
      id = @catalog[:dictionaries].insert(source_id: oracc.id, slug: EBLA, language: "akk-x-earakk",
                                          title: "DCCLT Ebla glossary")
      @catalog[:dictionary_entries].insert(dictionary_id: id, urn: "urn:e:en", entry_id: "en", key_raw: "en",
                                           headword: "en", headword_folded: "en", body: "lord",
                                           content_sha256: "x")
    end

    def call(args) = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil).call("nabu_define", args)

    def test_an_eblaite_lang_is_pointed_to_the_ebla_glossary
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("lemma" => "en", "lang" => "xeb") }
      assert_match(/no Eblaite \(xeb\) dictionary of its own/, error.message)
      assert_match(/open it with dictionary=#{EBLA}\z/, error.message)
      other = assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("lemma" => "en", "lang" => "hit") }
      assert_match(/\Alang must be one of akk-x-earakk/, other.message)
    end
  end
end
