# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"

module Adapters
  # nivkh-corpus — the Nivkh corpus of Moscow State University
  # (corpora.rcc.msu.ru/nivkh; data release data-v3 of
  # github.com/lunadunkel/NivkhCorpus, MIT): 34 texts, one JSON array of
  # sentences per text, each sentence with its segmentation, interlinear
  # gloss, Russian translation and UD-tagged tokens. Grain: document = one
  # text, passage = one sentence. Fixture: three real texts (one whole, two
  # trimmed by sentence records) plus one-sentence specimens of the
  # release's Karaim and Khwarshi corpora (rejected grains).
  class NivkhCorpusTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("nivkh-corpus")

    def conformance_adapter = Nabu::Adapters::NivkhCorpus.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "nivkh-corpus"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(id) = documents.find { |d| d.urn == "urn:nabu:nivkh-corpus:#{id}" } || flunk("#{id} missing")

    def test_manifest_takes_the_repository_mit_licence_as_stated
      manifest = Nabu::Adapters::NivkhCorpus.manifest
      assert_equal "nivkh-corpus", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "MIT"
    end

    def test_discovers_the_nivkh_texts_only
      assert_equal %w[urn:nabu:nivkh-corpus:26_shrsh urn:nabu:nivkh-corpus:a488_sng urn:nabu:nivkh-corpus:nd_350],
                   conformance_adapter.discover(FIXTURES).map(&:id)
    end

    def test_the_other_languages_corpora_are_rejected_grains
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 2, skips.skipped_by_rule
      assert_match(%r{karaim/}, skips.notes.join)
      assert_match(%r{khwarshi/}, skips.notes.join)
    end

    def test_sentence_layers_ride_as_annotations
      d = doc("nd_350")
      assert_equal "niv", d.language
      second = d.passages.last
      assert_equal "#{d.urn}:s2", second.urn
      assert_equal "Ни эзмускир Помр̌вороӽ видь ӿуӈг чарлоӈ 9 куух яӈрла мероприятие ныдьғу".unicode_normalize(:nfc),
                   second.text
      assert_equal "2-3", second.annotations["sentence_id"]
      assert second.annotations["segmented_text"].start_with?("Ни э-зму-с-кир Помр̌-во-роӽ".unicode_normalize(:nfc))
      assert_match(/\Aя 3\.SG-любить-NMN:I-INST/, second.annotations["glossed_text"])
      assert_match(/\AС удовольствием побывала в селе Некрасовка/, second.annotations["russian_text"])
    end

    def test_tokens_take_the_treebank_shape
      token = doc("a488_sng").passages.first.annotations["tokens"][1]
      assert_equal({ "form" => "ӄой", "lemma" => "ӄой", "upos" => "NOUN", "feats" => "Case=Abs|Number[word]=Sing",
                     "segmentation" => "ӄой", "gloss" => "лиственница", "translation" => "лиственница" },
                   token)
    end

    def test_none_placeholders_mint_no_lemma_or_tag
      tokens = doc("26_shrsh").passages[1].annotations["tokens"]
      particle = tokens.find { |t| t["form"] == "ға" }
      refute_nil particle
      refute particle.key?("lemma"), "upstream's None is a null, not a lemma"
      refute particle.key?("upos")
      refute particle.key?("translation")
    end

    def test_repeated_sentence_ids_get_ordinal_urns_and_an_empty_sentence_is_skipped
      d = doc("26_shrsh")
      assert_equal(%w[75 74 75], d.passages.map { |p| p.annotations["sentence_id"] })
      assert_equal ["#{d.urn}:s1", "#{d.urn}:s2", "#{d.urn}:s3"], d.passages.map(&:urn)
    end

    def test_text_metadata_carries_genre_dialect_date_and_source
      d = doc("26_shrsh")
      assert_equal "Ығрыкы (Как нивхи раньше жили)", d.title
      meta = d.metadata
      assert_equal "Амурский", meta["dialect"]
      assert_equal "В.Е.Хейн", meta["author"]
      assert_equal "Г.Д. Лок, Т.деГрааф, Х. Шираиши", meta["interviewer"]
      assert_equal({ "not_before" => 2000, "not_after" => 2000, "raw" => "26.08.2000" }, meta["date"])
      assert_equal({ "value" => "Устный рассказ (фольклор)" }, meta.dig("facets", "genre"))
      assert_match(/\AShiraishi H\. Sound Materials of the Nivkh Language/, meta["source"])
    end

    def test_a_text_without_a_nivkh_title_takes_its_russian_one
      d = doc("a488_sng")
      assert_equal "О сотворении мира", d.title
      assert_equal({ "not_before" => 1989, "not_after" => 1989, "raw" => "01.01.1989" }, d.metadata["date"])
      assert_equal "Сахалинский", d.metadata["dialect"]
    end

    # The dialect rides as a facet too, so the niv-dialect rule of
    # config/lect_facet_rules.yml can put each text on its registry variety.
    def test_the_dialect_rides_as_a_facet_for_the_variety_rule
      assert_equal({ "value" => "Амурский" }, doc("26_shrsh").metadata.dig("facets", "dialect"))
      assert_equal({ "value" => "Сахалинский" }, doc("a488_sng").metadata.dig("facets", "dialect"))
      rule = YAML.safe_load_file(File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_facet_rules.yml"))
                 .fetch("rules").find { |r| r["id"] == "niv-dialect" }
      assert_equal ["nivkh-corpus"], rule["sources"]
      assert_equal({ "Амурский" => "niv/amur", "Сахалинский" => "niv/sakh", "Шмидтовский" => "niv/schm" },
                   rule["map"])
    end

    # --- fetch (WebMock only) ----------------------------------------------------------------

    # A zip shaped like the release: the three language dirs at its root.
    def zip_body
      Dir.mktmpdir do |dir|
        %w[nivkh karaim khwarshi].each { |sub| FileUtils.cp_r(File.join(FIXTURES, sub), dir) }
        zip = File.join(dir, "data.zip")
        Dir.chdir(dir) { Nabu::Shell.run("zip", "-q", "-r", zip, "nivkh", "karaim", "khwarshi") }
        File.binread(zip)
      end
    end

    def test_fetch_refuses_a_release_that_misses_the_pin_and_lands_one_that_matches
      body = zip_body
      stub_request(:get, Nabu::Adapters::NivkhCorpus::RELEASE_URL).to_return(status: 200, body: body)
      Dir.mktmpdir do |workdir|
        error = assert_raises(Nabu::FetchError) { Nabu::Adapters::NivkhCorpus.new.fetch(workdir) }
        assert_match(/misses the pin/, error.message)
        assert_empty(Dir.children(workdir).reject { |child| child.start_with?(".") })
      end
      Dir.mktmpdir do |workdir|
        adapter = Nabu::Adapters::NivkhCorpus.new(pin: Digest::SHA256.hexdigest(body))
        adapter.fetch(workdir)
        assert_equal 3, adapter.discover(workdir).count
        assert_equal 2, adapter.discovery_skips(workdir).skipped_by_rule
      end
    end
  end
end
