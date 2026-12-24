# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Hachidaishu adapter tests: the eight imperial waka anthologies of the
# Hachidaishū vocabulary dataset (Yamamoto and Hodošček, v1.0.1), read from
# the hand-annotated token table hachidai.db. Fixtures are whole poems cut
# verbatim from the upstream table, plus one specimen of each rejected grain
# (test/fixtures/hachidaishu/README.md).
class HachidaishuTest < Minitest::Test
  include AdapterConformance

  FIXTURES = File.join(Nabu::TestSupport.fixtures("hachidaishu"), "tree")
  KLASS = Nabu::Adapters::Hachidaishu
  BASE = "urn:nabu:hachidaishu"
  ANTHOLOGIES = %w[kokinshu gosenshu shuishu goshuishu kinyoshu shikashu senzaishu shinkokinshu].freeze

  def conformance_adapter = KLASS.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "hachidaishu"
  def adapter = KLASS.new

  def document(stem)
    @documents ||= adapter.discover(FIXTURES).to_h { |ref| [ref.id, adapter.parse(ref)] }
    @documents.fetch("#{BASE}:#{stem}")
  end

  def poem(stem, number)
    document(stem).passages.find { |p| p.urn == "#{BASE}:#{stem}:#{number}" } || flunk("#{stem}:#{number} missing")
  end

  def test_manifest_is_attribution_and_credits_the_authors_and_the_doi
    manifest = KLASS.manifest
    assert_equal "attribution", manifest.license_class
    assert_match(/CC BY 4\.0/, manifest.license)
    assert_match(%r{10\.5281/zenodo\.14001396}, manifest.license)
    assert_match(/Yamamoto/, manifest.license)
    assert_match(/Hodošček/, manifest.license)
  end

  def test_one_document_per_anthology_in_upstreams_order
    assert_equal(ANTHOLOGIES.map { |stem| "#{BASE}:#{stem}" }, adapter.discover(FIXTURES).map(&:id))
  end

  def test_the_anthology_document_carries_its_names_and_language
    kokin = document("kokinshu")
    assert_equal "古今和歌集 (Kokinshū)", kokin.title
    assert_equal "jpn", kokin.language
    assert_equal({ "anthology" => "Kokinshu", "anthology_id" => "01", "anthology_title" => "古今和歌集" },
                 kokin.metadata.slice("anthology", "anthology_id", "anthology_title"))
    assert_equal "新古今和歌集 (Shinkokinshū)", document("shinkokinshu").title
  end

  # Each anthology dates by its compilation (config/work_eras.yml, keyed on
  # the anthology name the document carries), class composition.
  def test_every_anthology_has_its_compilation_era
    table = Nabu::WorkEras.default
    assert_equal "anthology", table.key_for("hachidaishu")
    bands = KLASS::ANTHOLOGIES.values.map { |(_stem, name)| table.lookup("hachidaishu", name)&.band }
    assert_equal [[905, 914], [951, 967], [1005, 1007], [1075, 1086], [1124, 1127], [1144, 1151],
                  [1183, 1188], [1201, 1210]], bands
    assert_equal :work_era, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("hachidaishu")
  end

  def test_the_derived_grains_are_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 4, skips.skipped_by_rule, skips.notes.inspect
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |note| note.start_with?("hachidaishu.xml: skipped by rule") })
    assert(skips.notes.any? { |note| note.start_with?("hachidaishu.jsonl: skipped by rule") })
  end

  # A poem is one passage, numbered as upstream numbers it (the Shinpen
  # kokka taikan numbering — Kokinshū 2 is the held kokubunken kokin:n2).
  # Its text is the surfaces of its tokens, one per serial id.
  def test_a_poem_is_a_passage_rebuilt_from_its_tokens
    first = poem("kokinshu", 1)
    assert_equal "年の内に春はきにけり一とせをこそとやいはんことしとやいはん", first.text
    assert_equal 1, first.annotations["poem"]
    assert_equal "袖ひちてむすひし水のこほれるを春たつけふの風やとくらん", poem("kokinshu", 2).text
    assert_equal "みよし野は山もかすみて白雪のふりにし里に春はきにけり", poem("shinkokinshu", 1).text
  end

  # Per token: the surface, the lemma in kanji and kana, the inflected form,
  # the IPAdic part of speech the ChaSen number names, and every
  # Bunruigoihyō class the token is given (A10/A20 rows add a class).
  def test_tokens_carry_lemma_pos_inflection_and_every_semantic_class
    tokens = poem("kokinshu", 1).annotations["tokens"]
    assert_equal 21, tokens.size
    assert_equal({ "form" => "年", "lemma" => "年", "lemma_reading" => "とし", "inflected" => "年",
                   "inflected_reading" => "とし", "pos" => "名詞-一般", "pos_id" => "02",
                   "semantic" => %w[BG-01-1630-01-0100 BG-01-1911-03-1800] }, tokens.first)
    ki = tokens[6]
    assert_equal %w[き 来 く 来 き 動詞-自立],
                 ki.values_at("form", "lemma", "lemma_reading", "inflected", "inflected_reading", "pos")
    assert_equal %w[BG-03-1200-02-0900 BG-09-0010-01-0101 BG-09-0010-03-0200], tokens[7]["semantic"]
  end

  # B rows are compounds; their C rows are the breakdown, kept inside the
  # compound token as its parts, never as running words.
  def test_a_compound_keeps_its_breakdown_as_parts
    compound = poem("kokinshu", 1).annotations["tokens"][9]
    assert_equal %w[一とせ 一年 ひととせ], compound.values_at("form", "lemma", "lemma_reading")
    assert_equal(%w[一 年], compound["parts"].map { |part| part["form"] })
    assert_equal %w[年 とし 名詞-一般], compound["parts"].last.values_at("lemma", "lemma_reading", "pos")
  end

  # Place names (the IPAdic 名詞-固有名詞-地域 parts of speech, single or D
  # compounds) ride as the passage's place mentions — inside the poem,
  # never a findspot.
  def test_place_names_ride_as_mentions
    assert_equal([{ "value" => "暗部山", "form" => "くらふ山" }], poem("kokinshu", 39).annotations["places"])
    assert_equal(%w[東路 岩田 小野], poem("kinyoshu", 252).annotations["places"].map { |p| p["value"] })
    assert_equal([{ "value" => "御吉野", "form" => "みよし野" }], poem("shinkokinshu", 1).annotations["places"])
    assert_nil poem("kokinshu", 1).annotations["places"]
  end

  # Upstream marks variant readings inline: a bare ＊ before the span that
  # varies, then the variant after the poem — "＊N" (N tokens) or a second
  # ＊, the reading, and イ (異本) or a source note. The text keeps the main
  # reading; the trailing variants ride verbatim as "variant".
  def test_variant_readings_leave_the_text_and_ride_beside_it
    yamabuki = poem("kokinshu", 123)
    assert_equal "山吹はあやなゝさきそ花みんとうへけん君かこよひこなくに", yamabuki.text
    assert_equal "＊４ うへけん人の イ", yamabuki.annotations["variant"]
    refute(yamabuki.annotations["tokens"].any? { |token| token["form"].start_with?("＊") || token["form"] == "イ" })
    two = poem("gosenshu", 450)
    assert_equal "秋はてゝ我身時雨にふりぬれはことのはさへにうつろひにけり", two.text
    assert_equal "＊４ ことのはさへそ イ ＊５ うつろひにける イ", two.annotations["variant"]
    gosen = poem("shuishu", 623)
    assert_equal "色ならはうつるはかりもそめてましおもふ心をしる人のなき", gosen.text
    assert_equal "＊ 後撰△ えやはみせける", gosen.annotations["variant"]
    assert_equal "＊イニナシ", poem("kinyoshu", 252).annotations["variant"]
  end

  # The bracket marks around a repeated phrase are dropped; the words stay.
  def test_bracket_marks_are_dropped_and_their_words_kept
    assert_equal "梅の花みにこそきつれ鴬のひとくひとくといとひしもをる", poem("kokinshu", 1011).text
  end

  # The one poem whose markup names no variant span (a lone ＊ and a final
  # イ): the text keeps every word, the marks dropped, and says so.
  def test_the_unresolved_variant_markup_is_flagged
    residue = poem("shinkokinshu", 1510)
    assert_equal "いかにして袖に光のやとる覧雲ゐの月はへたてゝし身を雲ゐの月は", residue.text
    assert_equal true, residue.annotations["variant_unresolved"]
    assert_nil poem("kokinshu", 123).annotations["variant_unresolved"]
  end

  def test_fetch_takes_only_the_token_table_and_readme_at_the_pinned_tag
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_repo(upstream)
      workdir = File.join(root, "canonical")
      a = adapter
      a.define_singleton_method(:repo_url) { upstream }
      a.fetch(workdir)
      assert File.file?(File.join(workdir, "hachidai.db"))
      assert File.file?(File.join(workdir, "README.md"))
      refute File.exist?(File.join(workdir, "hachidaishu.xml"))
    end
  end

  private

  def make_repo(dir)
    run = ->(*argv) { Nabu::Shell.run("git", "-C", dir, *argv) }
    Nabu::Shell.run("git", "init", "--quiet", dir)
    run.call("config", "user.email", "test@example.invalid")
    run.call("config", "user.name", "Test")
    %w[hachidai.db README.md hachidaishu.xml].each { |name| FileUtils.cp(File.join(FIXTURES, name), dir) }
    run.call("add", ".")
    run.call("commit", "--quiet", "-m", "init")
    run.call("tag", KLASS::RELEASE_TAG)
  end
end
