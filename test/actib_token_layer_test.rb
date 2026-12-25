# frozen_string_literal: true

require "test_helper"

# Nabu::ActibTokenLayer — ACTib's part-of-speech tags joined to the held
# Derge Kangyur through the published anchor map, with a lookup lemma per
# token. Fixture: real trims of the three held trees (ACTib pos volume 1,
# its anchor rows, the Classical Tibetan Corpus lookup tables) and the held
# text of the passages they anchor (test/fixtures/actib-layer/README.md).
class ActibTokenLayerTest < Minitest::Test
  FIXTURE = File.expand_path("fixtures/actib-layer", __dir__)
  URN = "urn:nabu:derge-kangyur:toh1-1:%s"

  def layer
    @layer ||= Nabu::ActibTokenLayer.load(
      actib_dir: File.join(FIXTURE, "actib"),
      anchors_dir: File.join(FIXTURE, "nabu-data", "xct", "actib-anchors", "anchors"),
      lexicon_dir: File.join(FIXTURE, "classical-tibetan")
    )
  end

  def passages
    @passages ||= File.readlines(File.join(FIXTURE, "passages.tsv"), chomp: true)
                      .to_h { |line| line.split("\t", 2) }
  end

  def resolve(ref)
    urn = format(URN, ref)
    layer.resolve(urn, passages.fetch(urn))
  end

  def test_every_exact_anchor_joins_with_token_parity
    results = passages.to_h { |urn, text| [urn, layer.resolve(urn, text)] }
    joined = results.reject { |_, resolution| resolution.failure }
    assert_equal 13, joined.size
    joined.each do |urn, resolution|
      assert_equal passages.fetch(urn).gsub(/\s+/, ""), spelled(resolution.tokens), urn
    end
    assert_equal({ joined: 13, parity: 1, mistagged_marker: 1 },
                 layer.stats.slice(:joined, :parity, :mistagged_marker))
  end

  # Upstream tags the line marker of toh2 11b.7 `ln7/numeral`: it is still
  # a line marker, so lines 6 and 7 each join on their own.
  def test_a_line_marker_with_a_wrong_tag_still_breaks_the_line
    six = format(URN.sub("toh1-1", "toh2"), "11b.6")
    seven = format(URN.sub("toh1-1", "toh2"), "11b.7")
    assert_nil layer.resolve(six, passages.fetch(six)).failure
    tokens = layer.resolve(seven, passages.fetch(seven)).tokens
    refute_nil tokens
    refute(tokens.any? { |form, _, _| form.start_with?("ln") })
  end

  def test_the_tokens_spell_the_held_passage_and_keep_actibs_tags
    tokens = resolve("1b.1").tokens
    assert_equal ["༄༅༅", nil, "punc"], tokens.first
    assert_includes tokens, ["རྒྱ་གར་", "རྒྱ་གར", "n.prop"]
    assert_includes tokens, ["སྐད་", "སྐད", "n.rel"]
  end

  def test_a_passage_whose_letters_differ_from_actib_lands_nothing
    resolution = resolve("2b.1") # the anchor map's own "near" row
    assert_nil resolution.tokens
    assert_equal :parity, resolution.failure
  end

  def test_a_urn_without_an_anchor_is_counted_not_guessed
    resolution = layer.resolve("urn:nabu:derge-kangyur:toh1-1:9a.1", "ཀ")
    assert_equal :no_anchor, resolution.failure
    assert_equal 1, layer.stats[:no_anchor]
  end

  def test_a_doubled_slash_token_is_read_without_the_extra_slash
    assert_equal ["བསྟུ", "n.prop", true], Nabu::ActibTokenLayer.split_token("བསྟུ//n.prop")
    assert_equal ["སྐད་", "n.rel", false], Nabu::ActibTokenLayer.split_token("སྐད་/n.rel")
    assert_includes resolve("1b.1").tokens, %w[བསྟུ བསྟུ n.prop]
  end

  # Upstream's rule: the non-verb table, then the verb table (every
  # listed lemma), then the form itself; a final tsheg dropped, the √
  # marked lemmas verbatim; punctuation gets none.
  def test_the_lemma_follows_upstreams_lookup_order
    assert_equal ["དུ་√case"], layer.lemmas("དུ", "case.term"), "non-verb table, kept verbatim"
    assert_equal ["གཅོད"], layer.lemmas("བཅད་", "v.past"), "verb table: the past stem's lemma, final tsheg dropped"
    assert_equal %w[འཇོམས གཞོམ་√1], layer.lemmas("བཅོམ་", "v.past"), "a verb homograph keeps every candidate"
    assert_equal ["སྐད"], layer.lemmas("སྐད་", "n.rel"), "absent from both tables: the form itself"
    assert_equal [], layer.lemmas("།", "punc")
  end

  def test_an_ambiguous_token_yields_one_triple_per_candidate
    tokens = resolve("1b.2").tokens
    assert_equal([%w[བཅོམ་ འཇོམས v.past], %w[བཅོམ་ གཞོམ་√1 v.past]],
                 tokens.select { |form, _, tag| form == "བཅོམ་" && tag == "v.past" })
    assert_includes tokens, ["།", nil, "punc"]
  end

  def test_no_lemma_ends_in_a_tsheg
    passages.each do |urn, text|
      tokens = layer.resolve(urn, text).tokens or next
      tokens.each { |_, lemma, _| refute lemma.to_s.end_with?("་"), "#{urn}: #{lemma}" }
    end
  end

  def test_missing_trees_refuse_with_the_sync_to_run
    error = assert_raises(Nabu::Error) do
      Nabu::ActibTokenLayer.load(actib_dir: File.join(FIXTURE, "absent"), anchors_dir: FIXTURE, lexicon_dir: FIXTURE)
    end
    assert_match(/sync actib/, error.message)
  end

  private

  # The token forms, one per token (an ambiguous token's candidate triples
  # share their form and are counted once).
  def spelled(tokens)
    tokens.slice_when { |a, b| !(a[0] == b[0] && a[2] == b[2] && a[1] != b[1]) }.map { |run| run.first[0] }.join
  end
end
