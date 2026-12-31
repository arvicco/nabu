# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module CLI
  # From a form to its lemma on the command line: `nabu lemma tulit` and
  # `nabu search --lemma tulit` — when the typed word is not a lemma — name
  # the lemma(s) it is a form of, with counts and where the answer comes
  # from, read from the precompiled form index (Query::FormOf). An on-disk
  # catalog + fulltext pair built by the real Indexer and lemma rollup.
  class LemmaFormOfTest < Minitest::Test
    def test_lemma_on_an_inflected_form_names_its_lemma
      with_corpus do |config|
        out, err, status = with_config(config) { run_cli(%w[lemma tulit --lang lat]) }
        assert_nil status, err
        assert_match(/lemma tulit \[lat\]: not a lemma — tulit is a form of:/, out)
        assert_match(/^  fero\s+2 passages spelled tulit · the lemma: 4 attestations \[lat\] /, out)
        assert_match(/^  fero .* \(3 gold · 1 silver\) · from proiel, silvery$/, out)
        assert_match(/^  tollo\s+1 passage spelled tulit · the lemma: 1 attestation \[lat\] \(1 gold\) · from proiel/,
                     out)
        assert_match(/source: the lemma index of the lemmatized texts/, out)
        assert_match(/the lemma's card: nabu lemma fero --lang lat/, out)
        refute_match(/tulla/, out, "the Finnish-tagged lemma stays out of a Latin scope")
      end
    end

    # Without a language the lemmas the spelling belongs to are grouped
    # under the language attesting each.
    def test_lemma_on_a_form_without_a_language_groups_the_lemmas_by_language
      with_corpus do |config|
        out, err, status = with_config(config) { run_cli(%w[lemma tulit]) }
        assert_nil status, err
        lines = out.lines.map(&:rstrip)
        latin = lines.index("  lat:")
        finnish = lines.index("  fin:")
        assert latin && finnish, out
        assert_operator latin, :<, finnish
        assert_match(/^    fero\s+2 passages/, lines[latin + 1])
        assert_match(/^    tulla\s+1 passage/, lines[finnish + 1])
      end
    end

    def test_also_a_form_of_without_a_language_is_grouped_by_language
      with_corpus do |config|
        out, _err, status = with_config(config) { run_cli(%w[lemma fert]) }
        assert_nil status
        assert_match(/^  spelled fert, also a form of: lat: fero \(2 passages\)/, out)
      end
    end

    def test_lemma_on_a_form_nobody_carries_says_so
      with_corpus do |config|
        out, _err, status = with_config(config) { run_cli(%w[lemma nusquamque --lang lat]) }
        assert_nil status
        assert_match(/lemma nusquamque \[lat\]: not attested in the lemma rollup/, out)
        assert_match(/no lemma in the lemma index carries the spelling nusquamque either/, out)
      end
    end

    def test_lemma_on_a_lemma_keeps_the_profile
      with_corpus do |config|
        out, _err, status = with_config(config) { run_cli(%w[lemma fero --lang lat]) }
        assert_nil status
        assert_match(/lemma fero \[lat\] — /, out)
        refute_match(/is a form of/, out)
        refute_match(/also a form of/, out, "fero's own spelling belongs to no other lemma")
      end
    end

    # A spelling that is a lemma somewhere (an automatic lemmatizer filed
    # fert under itself) AND a form of another lemma: the profile, then
    # every other lemma the spelling belongs to.
    def test_lemma_on_a_lemma_that_is_also_a_form_lists_the_other_lemmas
      with_corpus do |config|
        out, _err, status = with_config(config) { run_cli(%w[lemma fert --lang lat]) }
        assert_nil status
        assert_match(/lemma fert \[lat\] — /, out)
        assert_match(/^  spelled fert, also a form of: fero \(2 passages\)/, out)
      end
    end

    def test_lemma_without_the_form_index_is_a_hint
      with_corpus(form_index: false) do |config|
        out, _err, status = with_config(config) { run_cli(%w[lemma tulit --lang lat]) }
        assert_nil status
        assert_match(/not attested in the lemma rollup/, out)
        assert_match(/rake index:lemma_form_index/, out)
      end
    end

    def test_search_lemma_miss_offers_the_lemma
      with_corpus do |config|
        out, _err, status = with_config(config) { run_cli(%w[search --lemma tulit --lang lat]) }
        assert_nil status
        assert_match(/^no matches/, out)
        assert_match(/tulit is not a lemma here — it is a form of fero \(2 passages\), tollo \(1\)/, out)
        assert_match(/nabu search --lemma fero --lang lat/, out)
      end
    end

    # A lemma the filters leave out is still a lemma: a miss under a filter
    # never calls the typed word "not a lemma here" when it is one (the
    # live fault: `search --lemma ꜥnḫ --lect egy:dem` answered "ꜥnḫ is not
    # a lemma here — it is a form of Ꜥnḫ.y", though 3,081 passages carry
    # the lemma ꜥnḫ).
    def test_search_lemma_miss_under_a_filter_keeps_a_lemma_a_lemma
      with_corpus do |config|
        out, _err, status = with_config(config) { run_cli(%w[search --lemma amor --lang lat --license nc]) }
        assert_nil status
        assert_match(/^no matches/, out)
        refute_match(/not a lemma here/, out)
        assert_match(/^note: amor is a lemma; no passage carrying it is left under the filters or the tier read — /,
                     out)
        assert_match(/spelled so it is also a form of amo \(1 passage\)$/, out)
        hits, = with_config(config) { run_cli(%w[search --lemma amor --lang lat]) }
        assert_match(/^urn:t:lat:4 /, hits, "unfiltered, the lemma answers")
      end
    end

    # ཆོས and a Latin "Chos" (and an Old High German kiosan spelled chos)
    # share the folded key "chos": the card of the Tibetan-script lemma
    # keeps to Tibetan, its also-a-form-of line and its earliest passages
    # too.
    def test_lemma_card_of_a_tibetan_script_lemma_keeps_to_tibetan
      with_corpus do |config|
        out, err, status = with_config(config) { run_cli(%w[lemma ཆོས]) }
        assert_nil status, err
        assert_match(/^lemma ཆོས \[xct\] — /, out)
        refute_match(/kiosan|Chos|lat/, out)
        earliest, err, status = with_config(config) { run_cli(%w[lemma ཆོས --earliest 5]) }
        assert_nil status, err
        assert_match(/urn:s:xct:1/, earliest)
        refute_match(/urn:t:chos|Choum/, earliest)
        latin, = with_config(config) { run_cli(%w[lemma chos]) }
        assert_match(/\[lat, xct\]/, latin, "typed in Latin letters the key is no script claim")
      end
    end

    # A lemma hit's snippet is a window of the stored text around the token
    # that carries the lemma, the token bracketed — not the passage's
    # opening, where the word may not stand at all.
    def test_search_lemma_snippet_shows_and_marks_the_token
      with_corpus do |config|
        out, err, status = with_config(config) { run_cli(%w[search --lemma ཆོས --lang xct]) }
        assert_nil status, err
        hit = out.lines.drop_while { |line| !line.start_with?("urn:s:xct:1") }
        assert_match(/⟪ཆོས་⟫དང་ལྡན་པ་/, hit[1], "the snippet line shows the token, marked")
        assert_operator hit[1].length, :<=, 110
      end
    end

    private

    def with_corpus(form_index: true)
      Dir.mktmpdir("nabu-form-of-cli") do |root|
        config = Nabu::Config.new(
          canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
          sources_path: File.join(root, "sources.yml"), config_path: File.join(root, "config", "nabu.yml")
        )
        FileUtils.mkdir_p(config.db_dir)
        db = Nabu::Store.connect(config.catalog_path)
        Nabu::Store.migrate!(db)
        Nabu::Store.setup!(db)
        seed
        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
        Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext, lemma_tiers: { "silvery" => "silver" })
        Nabu::Query::LemmaFormIndex.ensure!(fulltext) if form_index
        fulltext.disconnect
        Nabu::Store::LemmaRollup.rebuild!(catalog: db, fulltext_path: config.fulltext_path)
        db.disconnect
        yield config
      end
    end

    def seed
      gold = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
      silver = Nabu::Store::Source.create(slug: "silvery", name: "S", adapter_class: "X", license_class: "open")
      doc = document(gold, "urn:t:lat")
      passage(doc, 1, [%w[fero tulit]])
      passage(doc, 2, [%w[fero fert], %w[tollo tulit]])
      passage(doc, 3, [%w[fero fert]])
      passage(doc, 4, [%w[amor amor]])
      passage(doc, 5, [%w[amo amor]])
      passage(document(silver, "urn:s:lat"), 1, [%w[fero tulit]])
      passage(document(silver, "urn:s:lat2"), 1, [%w[fert fert]])
      passage(document(gold, "urn:t:fin", language: "fin"), 1, [%w[tulla tulit]], language: "fin")
      passage(document(silver, "urn:t:chos", language: "lat"), 1, [%w[Chos Choum]])
      passage(document(gold, "urn:t:goh", language: "goh"), 1, [%w[kiosan chos]], language: "goh")
      folio = "#{'བ་དང་། ' * 30}ཆོས་དང་ལྡན་པ་ #{'ཕྱི་དགྲ་དང་། ' * 10}"
      passage(document(silver, "urn:s:xct", language: "xct"), 1, [%w[ཆོས ཆོས་]], language: "xct", text: folio)
    end

    def document(source, urn, language: "lat")
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                   content_sha256: "x", revision: 1)
    end

    def passage(doc, sequence, pairs, language: "lat", text: pairs.map(&:last).join(" "))
      tokens = pairs.map { |lemma, form| { "lemma" => lemma, "form" => form } }
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence,
                                  language: language, text: text, text_normalized: text,
                                  annotations_json: JSON.generate({ "tokens" => tokens }),
                                  content_sha_raw: "x", revision: 1)
    end

    def with_config(config)
      original = Nabu::Config.method(:load)
      Nabu::Config.define_singleton_method(:load) { |*, **| config }
      yield
    ensure
      Nabu::Config.define_singleton_method(:load, original)
    end

    def run_cli(argv)
      status = nil
      out, err = capture_io do
        exc = begin
          Nabu::CLI.start(argv)
          nil
        rescue SystemExit => e
          e
        end
        status = exc&.status
      end
      [out, err, status]
    end
  end
end
