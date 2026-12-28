# frozen_string_literal: true

require "test_helper"

module Query
  # Query::SignNotes — what the generic sign card adds from the library
  # itself: the Translingual character entry of English Wiktionary (the
  # letter's name, value and descent, the shelf named), and the held texts
  # about the sign's writing system (In Lebor Ogaim for ogham, the Old
  # English Rune Poem for the runes — with the rune's own stanza). The
  # Translingual shelf loads end to end from its real fixture; the two
  # texts are store rows carrying their real URNs and first lines.
  class SignNotesTest < Minitest::Test
    include StoreTestDB

    RUNE_POEM = "urn:nabu:aspr:A12"
    OGAM_TRACT = "urn:nabu:celt:G502003:1.3.1"
    NORWEGIAN = "urn:nabu:rune-poems:norwegian"

    def setup
      @catalog = class_template_db do |db|
        source = Nabu::Store::Source.create(slug: "wiktionary-mul", name: "wiktionary-mul",
                                            adapter_class: Nabu::Adapters::WiktionaryMul.name,
                                            license_class: "attribution")
        Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                     .load_from(Nabu::Adapters::WiktionaryMul.new,
                                                workdir: Nabu::TestSupport.fixtures("wiktionary-mul"))
        aspr = Nabu::Store::Source.create(slug: "aspr", name: "aspr", adapter_class: "Nabu::Adapters::Aspr",
                                          license_class: "attribution")
        self.class.store_passage(db, aspr, document: RUNE_POEM, title: "The Rune Poem", number: 1,
                                           text: "F byþ frofur fira gehwylcum.")
        celt = Nabu::Store::Source.create(slug: "celt", name: "celt", adapter_class: "Nabu::Adapters::Celt",
                                          license_class: "research_private")
        self.class.store_passage(db, celt, document: "urn:nabu:celt:G502003", title: "Auraicept na n-Éces",
                                           number: "1.3.1", text: "OGAM")
        poems = Nabu::Store::Source.create(slug: "rune-poems", name: "rune-poems",
                                           adapter_class: "Nabu::Adapters::RunePoems", license_class: "attribution")
        self.class.store_passage(db, poems, document: NORWEGIAN, title: "The Norwegian Rune Poem", number: 1,
                                            text: "ᚠ Fé vældr frænda róge; / føðesk ulfr í skóge.",
                                            annotations: { "translation" => "Wealth is a source of discord among " \
                                                                            "kinsmen; the wolf lives in the forest." })
      end
    end

    def self.store_passage(db, source, document:, title:, number:, text:, annotations: {})
      id = db[:documents].where(urn: document).get(:id) ||
           db[:documents].insert(source_id: source.id, urn: document, title: title, language: "und",
                                 content_sha256: "x")
      db[:passages].insert(document_id: id, urn: "#{document}:#{number}", sequence: 1, text: text,
                           text_normalized: text, content_sha_raw: "x", annotations_json: JSON.generate(annotations))
    end

    def notes(catalog: @catalog)
      Nabu::Query::SignNotes.new(catalog: catalog)
    end

    # -- the Translingual entry -------------------------------------------------

    def test_a_rune_gets_its_translingual_name_value_and_descent
      entry = notes.translingual("ᚠ").first
      assert_equal "ᚠ", entry.headword
      assert_equal ["*fehu (“cattle”)"], entry.names
      assert_equal ["/ɸ/ or /f/"], entry.values
      assert_match(/from the Etruscan 𐌅 \(v\), from the Phoenician character waw/, entry.descent)
      assert_match(/\AA letter of the Runic alphabet/, entry.definition)
      assert_equal "wiktionary-mul", entry.source
      assert_match(/\Aurn:nabu:/, entry.urn)
    end

    def test_a_sign_without_a_translingual_entry_has_none
      assert_empty notes.translingual("𐤀")
    end

    def test_no_catalog_or_no_shelf_is_silent
      assert_empty notes(catalog: nil).translingual("ᚠ")
      assert_empty Nabu::Query::SignNotes.new(catalog: Sequel.sqlite).translingual("ᚠ")
    end

    # -- the held texts about the script ------------------------------------------

    def test_a_rune_links_the_rune_poem_at_its_own_stanza
      text = notes.texts(glyph: "ᚠ", script_code: "Runr").first
      assert_equal RUNE_POEM, text.urn
      assert_equal "#{RUNE_POEM}:1", text.passage
      assert_match(/Rune Poem/, text.title)
    end

    def test_a_younger_futhark_rune_links_the_norwegian_poem_with_its_stanza_and_translation
      text = notes.texts(glyph: "ᚠ", script_code: "Runr").find { |link| link.urn == NORWEGIAN }
      refute_nil text, "the Norwegian Rune Poem is held"
      assert_equal "#{NORWEGIAN}:1", text.passage
      assert_equal "ᚠ Fé vældr frænda róge; / føðesk ulfr í skóge.", text.stanza
      assert_match(/\AWealth is a source of discord/, text.translation)
      lines = Nabu::Query::SignNotes.text_lines(translingual: [], texts: [text]).join("\n")
      assert_includes lines, "“ᚠ Fé vældr frænda róge; / føðesk ulfr í skóge.”"
      assert_includes lines, "translated: Wealth is a source of discord"
      refute(notes.texts(glyph: "ᚠ", script_code: "Runr").any? { |link| link.urn.end_with?(":icelandic") },
             "the Icelandic poem is not held here, so it is not linked")
    end

    def test_a_rune_the_poem_has_no_stanza_for_still_links_the_poem
      text = notes.texts(glyph: "ᛥ", script_code: "Runr").first
      assert_equal RUNE_POEM, text.urn
      assert_nil text.passage
    end

    def test_an_ogham_letter_links_in_lebor_ogaim
      text = notes.texts(glyph: "ᚁ", script_code: "Ogam").first
      assert_equal OGAM_TRACT, text.urn
      assert_match(/In Lebor Ogaim/, text.title)
    end

    def test_a_text_the_library_does_not_hold_is_not_linked
      bare = class_template_db(:bare) { |_db| nil }
      assert_empty notes(catalog: bare).texts(glyph: "ᚠ", script_code: "Runr")
      assert_empty notes.texts(glyph: "𐤀", script_code: "Phnx")
    end

    def test_every_configured_stanza_names_a_rune_and_a_line_of_the_poem
      config = Nabu::Query::SignNotes.texts_config
      runes = config.fetch("Runr").flat_map { |text| text.fetch("stanzas", {}).to_a }
      assert_equal 29 + 16 + 16, runes.size, "the Old English poem's twenty-nine stanzas and the Norse sixteen each"
      runes.each do |glyph, line|
        assert glyph.match?(/\A\p{Runic}\z/), "#{glyph} is a rune"
        assert_kind_of Integer, line
      end
    end

    # -- the text lines the command line prints --------------------------------------

    def test_text_lines_name_the_source
      lines = Nabu::Query::SignNotes.text_lines(translingual: notes.translingual("ᚠ"),
                                                texts: notes.texts(glyph: "ᚠ", script_code: "Runr"))
      joined = lines.join("\n")
      assert_match(/name: \*fehu \(“cattle”\)/, joined)
      assert_match(%r{value: /ɸ/ or /f/}, joined)
      assert_match(/descent: Probably from the Etruscan/, joined)
      assert_match(/English Wiktionary, Translingual/, joined)
      assert_match(/#{Regexp.escape(RUNE_POEM)}:1/, joined)
    end
  end
end
