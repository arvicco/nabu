# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Ugaritic in `nabu search` and `nabu concord`: the consonants as typed
# (ḫlm is not hlm or ḥlm, tn is not ṯn), the fold on request or as the
# fallback, and a word typed in the Ugaritic alphabet read as the
# transliteration. The lines are the Copenhagen Ugarit Corpus's own
# (tf/0.4.0), with their urns.
class UgariticReaderCliTest < Minitest::Test
  LINES = [
    ["urn:nabu:cuc:ktu-1.100:I.73", "tn . nḥšm . y ḥr . tn . km"],
    ["urn:nabu:cuc:ktu-1.105:I.12", "l kṯr . ṯn šm ʿlm"],
    ["urn:nabu:cuc:ktu-1.16:II.46", "qdš . nny . ḥ[l]m . adr"],
    ["urn:nabu:cuc:ktu-1.179:I.35", "xxxnh . w ḫlm aṯt . iṯt . k yṯnyn . bn . ʿnm"],
    ["urn:nabu:cuc:ktu-1.2:IV.21", "bd bʿl . km . nšr b uṣbʿth . hlm . qdq"],
    ["urn:nabu:cuc:ktu-1.4:IV.41", "tḥmk . il . ḥkm . ḥkmt"],
    ["urn:nabu:cuc:ktu-1.6:III.10", "b ḥlm . lṭpn . il d pid"]
  ].freeze

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  def with_library
    Dir.mktmpdir("nabu-ugaritic") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed(catalog)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      fulltext.disconnect
      catalog.disconnect
      with_config(config) { yield root }
    end
  end

  def seed(catalog)
    source = catalog[:sources].insert(slug: "cuc", name: "Copenhagen Ugarit Corpus", adapter_class: "X",
                                      license_class: "nc")
    LINES.each_with_index do |(urn, text), index|
      document = catalog[:documents].insert(source_id: source, urn: urn.sub(/:[^:]+\z/, ""), title: urn,
                                            language: "uga", content_sha256: "x", revision: 1, withdrawn: false)
      catalog[:passages].insert(document_id: document, urn: urn, sequence: index, language: "uga", text: text,
                                text_normalized: Nabu::Normalize.passage_form(text, language: "uga", urn: urn),
                                annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
    end
  end

  def test_a_concordance_keeps_the_consonants_and_says_what_it_set_aside
    with_library do
      out, _err, status = run_cli(%w[concord ḫlm --source cuc])
      assert_nil status
      assert_match(/^1 line of 1 matching passage\b/, out)
      assert_includes out, "urn:nabu:cuc:ktu-1.179:I.35"
      refute_includes out, "urn:nabu:cuc:ktu-1.2:IV.21"
      refute_includes out, "urn:nabu:cuc:ktu-1.16:II.46", "ḥ[l]m is ḥlm, read across the bracket"
      assert_match(/3 passages .*\(ḥlm 2, hlm 1\) set aside — --fold includes them/, out)

      plain, = run_cli(%w[concord tn --source cuc])
      assert_match(/^1 line of 1 matching passage\b/, plain, "ṯn is not tn")
    end
  end

  def test_fold_brings_the_like_words_back
    with_library do
      out, _err, status = run_cli(%w[concord ḫlm --source cuc --fold])
      assert_nil status
      assert_match(/^4 lines of 4 matching passages\b/, out)
      refute_match(/set aside/, out)
    end
  end

  def test_search_keeps_the_consonants_and_falls_back_to_the_fold_when_none_stand
    with_library do
      out, _err, status = run_cli(%w[search ḫlm --lang uga])
      assert_nil status
      assert_equal ["urn:nabu:cuc:ktu-1.179:I.35"], out.scan(/^urn:\S+/)
      assert_match(/set aside — --fold includes them/, out)

      fallback, = run_cli(%w[search ḫkm --lang uga])
      assert_equal ["urn:nabu:cuc:ktu-1.4:IV.41"], fallback.scan(/^urn:\S+/)
      assert_match(/no passage read holds ḫkm with these consonants; shown under the fold/, fallback)
    end
  end

  def test_a_count_keeps_the_consonants_the_search_keeps
    with_library do
      out, _err, status = run_cli(%w[search ḫlm --lang uga --count])
      assert_nil status
      assert_match(/^1 passage matches\b/, out, "the count stands with the page: ḫlm alone")
      assert_match(/3 passages .*\(ḥlm 2, hlm 1\) set aside — --fold includes them/, out)

      whole, = run_cli(%w[search ḫlm --count])
      assert_match(/^1 passage matches\b/, whole, "a count over the whole library sets the like words aside too")
      assert_match(/set aside — --fold includes them/, whole)

      folded, = run_cli(%w[search ḫlm --lang uga --count --fold])
      assert_match(/^4 passages match\b/, folded)
      refute_match(/set aside/, folded)

      fallback, = run_cli(%w[search ḫkm --lang uga --count])
      assert_match(/^1 passage matches\b/, fallback, "none stand: the fold is counted, said so")
      assert_match(/no passage read holds ḫkm with these consonants; shown under the fold/, fallback)
    end
  end

  def test_a_word_in_the_ugaritic_alphabet_is_read_as_the_transliteration
    with_library do
      out, _err, status = run_cli(%w[search 𐎁𐎓𐎍])
      assert_nil status
      assert_match(/𐎁𐎓𐎍 read as bʿl \(typed in the Ugaritic alphabet/, out)
      assert_equal ["urn:nabu:cuc:ktu-1.2:IV.21"], out.scan(/^urn:\S+/)

      kwic, = run_cli(%w[concord 𐎁𐎓𐎍])
      assert_match(/read as bʿl/, kwic)
      assert_match(/bʿl . km . nšr.*urn:nabu:cuc:ktu-1.2:IV.21/, kwic)
    end
  end
end
