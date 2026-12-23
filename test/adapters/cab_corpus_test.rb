# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "tmpdir"

module Adapters
  # The CAB Linguistic Corpus (Corpus Avesticum Berolinense, CC BY-NC-SA
  # 4.0 → class nc): one TEI file, grouped into books by the head of CAB's
  # stanza ids; one passage per <ab> block; the Geldner stanza each stanza
  # names rides "geldner" for the avesta alignment work. Trimmed-real
  # fixture (README).
  class CabCorpusTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("cab-corpus")
    URL = "https://cab.geschkult.fu-berlin.de/exist/apps/cab/modules/get_corpus_xml.xql"

    def conformance_adapter = Nabu::Adapters::CabCorpus.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "cab-corpus"

    def documents
      @documents ||= begin
        adapter = conformance_adapter
        adapter.discover(FIXTURES).map { |ref| adapter.parse(ref) }
      end
    end

    def doc(key) = documents.find { |d| d.urn == "urn:nabu:cab-corpus:#{key}" } || flunk("no book #{key}")

    def passage(key, tail)
      doc(key).passages.find { |p| p.urn == "urn:nabu:cab-corpus:#{key}:#{tail}" } || flunk("no #{key}:#{tail}")
    end

    def test_manifest_records_the_nc_notice_verbatim
      manifest = Nabu::Adapters::CabCorpus.manifest
      assert_equal "nc", manifest.license_class
      assert_includes manifest.license, "Corpus Avesticum Berolinense © 2018 by Alberto Cantera is licensed " \
                                        "under Creative Commons Attribution-NonCommercial-ShareAlike 4.0 " \
                                        "International"
      assert_equal URL, manifest.upstream_url
      assert_equal "cab-tei", manifest.parser_family
      assert_match(/Cantera/, manifest.credit)
    end

    def test_books_follow_the_stanza_id_heads_in_file_order
      assert_equal(%w[N H FO Y VrS VS NyXwarInd YtWan YtMihr Blocks ParagnaLL],
                   documents.map { |d| d.urn.delete_prefix("urn:nabu:cab-corpus:") })
      Dir.mktmpdir { |empty| assert_empty conformance_adapter.discover(empty).to_a }
    end

    def test_titles_name_the_text_or_its_geldner_book
      assert_equal "CAB Linguistic Corpus — Nērangestān (N)", doc("N").title
      assert_equal "CAB Linguistic Corpus — Yasna (Y)", doc("Y").title
      assert_equal "CAB Linguistic Corpus — Videvdad (VS)", doc("VS").title
      assert_equal "CAB Linguistic Corpus — Yašt 10 (YtMihr)", doc("YtMihr").title
      assert_equal "CAB Linguistic Corpus — Frahang ī Ōīm (FO)", doc("FO").title
    end

    def test_a_stanza_carries_its_geldner_numbering_and_cab_numbering
      block = passage("Y", "Y28.3a")
      assert_equal "ahiiā. yāsā. nəmaŋhā. ustānazastō. rafəδrahiiā.", block.text
      assert_equal "ave", block.language
      assert_equal ["Y 28.1"], block.annotations["geldner"]
      assert_equal "Y28.3", block.annotations["stanza"]
      assert_equal "Y28.14, Y29.12, Y30.12, Y31.23, Y32.17, Y33.15, Y34.16", block.annotations["same_as"]
      assert_equal ["V 1.1"], passage("VS", "VS1.2a").annotations["geldner"]
      assert_equal ["Vr 1.1"], passage("VrS", "VrS1.9a").annotations["geldner"]
      assert_equal "#GVr1.1 #CVrS1.1", passage("VrS", "VrS1.9a").annotations["stanza_corresp"]
      assert_equal ["Yt 10.1"], passage("YtMihr", "YtMihr2.1a").annotations["geldner"]
      assert_equal ["Ny 1.1"], passage("NyXwarInd", "NyXwarInd0.2a").annotations["geldner"]
    end

    def test_the_speaker_note_leaves_the_text_for_its_annotation
      block = passage("Y", "Y1.4a")
      assert_equal "zōt", block.annotations["speaker"]
      refute_includes block.text, "zōt"
      assert block.text.start_with?("ńiuuaēδaiiemi.")
    end

    def test_the_conjecture_mark_stays_against_its_word
      assert_includes passage("N", "N1.2a").text, "+ratufritiš."
    end

    def test_blocks_without_an_id_key_by_stanza_and_language
      h = doc("H")
      assert_equal "pal", h.language, "the Hērbedestān's Pahlavi outnumbers its Avestan"
      assert_equal "ave", passage("H", "H1.1.av").language
      assert_equal "pal", passage("H", "H1.1.pal").language
      assert passage("H", "H1.1.pal").text.start_with?("kē ō mehan pad āsrōīh")
    end

    def test_the_frahang_keeps_its_avestan_words_inside_the_pahlavi
      text = passage("FO", "FO3.pal").text
      assert_equal "pal", doc("FO").language
      refute_match(/[<>]/, text)
    end

    # Pazand keeps upstream's own code: ISO's paz is Pankararú, so no
    # universal codemap row can read it, and the collection's override
    # places it on the registry's Pazand variety of Middle Persian.
    def test_pazand_keeps_its_code_and_resolves_to_the_pazand_variety
      block = doc("YtWan").passages.first
      assert_equal "paz", block.language
      assert_nil block.annotations["upstream_language"], "the code itself carries the claim now"
      assert_includes block.text, "[aṇdar. vāc. gōiṇt̰.]"
      lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                               overrides_path: File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml"))
      assert_equal "pal/pazand", lects.resolve("paz", source: "cab-corpus")
      assert lects.lect("pal/pazand"), "the variety exists in the registry"
      assert_equal "pal", lects.resolve("pal", source: "cab-corpus"), "the Pahlavi blocks stay bare pal"
    end

    def test_a_recurring_block_id_disambiguates_by_occurrence
      first = passage("ParagnaLL", "HomastP2.6a")
      second = passage("ParagnaLL", "HomastP2.6a#2")
      assert_equal 2, second.annotations["repetition"]
      refute_equal first.text, second.text
    end

    def test_the_empty_formula_block_is_skipped_by_rule
      assert_equal(%w[MahAcc2 MahAcc3], doc("Blocks").passages.map { |p| p.annotations["block"] })
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 1, skips.skipped_by_rule
    end

    def test_facets_carry_genre_and_the_young_avestan_stage_outside_the_yasna
      assert_equal({ "genre" => { "value" => "Avestan liturgy" } }, doc("Y").metadata["facets"])
      assert_equal "young-avestan", doc("YtMihr").metadata.dig("facets", "avestan-stage", "value")
      assert_equal "glossary", doc("FO").metadata.dig("facets", "genre", "value")
      assert_equal "ritual treatise", doc("N").metadata.dig("facets", "genre", "value")
      assert_nil doc("N").metadata.dig("facets", "avestan-stage")
    end

    def test_fetch_takes_the_one_file_through_file_fetch
      body = File.binread(File.join(FIXTURES, "cab_linguistic_corpus.xml"))
      stub_request(:get, URL).to_return(status: 200, body: body)
      Dir.mktmpdir do |dir|
        report = conformance_adapter.fetch(dir)
        assert File.file?(File.join(dir, "cab_linguistic_corpus.xml"))
        refute_nil report.sha
        assert_equal 11, conformance_adapter.discover(dir).count
      end
    end

    # The avesta alignment work: TITUS's line keys and CAB's geldner lists
    # meet on one ref (the shipped registry lists both editions).
    def test_the_shipped_avesta_work_lists_both_editions
      registry = Nabu::AlignmentRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "alignments.yml"))
      titus, cab = registry.work("avesta").witnesses
      assert_equal 248, titus.document_urns.size
      assert_equal "urn:nabu:titus-avestan:avest001", titus.document_urns.first
      assert_includes cab.document_urns, "urn:nabu:cab-corpus:YtMihr"
      refute_includes cab.document_urns, "urn:nabu:cab-corpus:N", "a book naming no Geldner stanza is not a witness"
      assert_equal "VD 1.1", cab.normalize_ref("V 1.1")
    end
  end
end
