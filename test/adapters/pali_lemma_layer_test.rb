# frozen_string_literal: true

require "test_helper"
require "json"

# Nabu::Adapters::PaliLemmaLayer — the read seam over the lemmatized Pāli canon,
# tested against trimmed real upstream files (test/fixtures/pali-canon-lemmas)
# joined onto the REAL held root files of the suttacentral fixtures (kp1,
# dhp21-32, sn1.45, sn35.24 — the same texts on both sides).
class PaliLemmaLayerTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("pali-canon-lemmas")
  HELD_ROOT = File.join(Nabu::TestSupport.fixtures("suttacentral"), "root", "pli", "ms")

  def layer = Nabu::Adapters::PaliLemmaLayer.new(FIXTURES)

  # { segment id => held text } over the suttacentral fixture roots.
  def held
    @held ||= Dir.glob(File.join(HELD_ROOT, "**", "*_root-pli-ms.json")).each_with_object({}) do |path, map|
      map.merge!(JSON.parse(File.read(path)))
    end
  end

  def segment(id) = layer.each_segment.find { |seg| seg.id == id } || flunk("no segment #{id}")

  def test_provenance_reads_the_run_stats
    provenance = layer.provenance
    assert_equal "2.5", provenance.lemmatizer_version
    assert_equal "v0.4.20261026", provenance.dpd_version
    assert_equal 2_847_446, provenance.total_words
    assert_equal 153_715, provenance.unique_words
  end

  def test_files_cover_all_three_container_shapes_and_skip_the_stats
    assert_equal %w[abhidhamma/dhatukatha.json kn/dhp.json kn/kp.json sn/sn1.json sn/sn35.json], layer.files
    ids = layer.each_segment.map(&:id)
    assert_includes ids, "dt1.1:0.1", "a whole-book container yields its segments by their own ids"
    assert_includes ids, "dhp21:1", "an items container (a range text) yields per-verse ids"
    assert_includes ids, "sn1.45:1.1", "a suttas container"
    assert_equal ids.uniq, ids, "segment ids are unique"
  end

  def test_align_keeps_the_held_surface_with_the_dpd_lemma
    result = layer.align(segment("sn1.45:0.1"), held.fetch("sn1.45:0.1"))
    assert_equal :aligned, result.status
    first = result.tokens.first
    assert_equal "Saṁyutta", first["form"], "the held form: its case and its ṁ, never upstream's ṃ"
    assert_equal "saṃyutta", first["lemma"], "the DPD headword verbatim"
    assert_equal "pp", first["pos"]
    assert_equal "√yuj", first["root"]
    assert_equal({ "form" => "Nikāya", "lemma" => "nikāya", "pos" => "masc", "root" => "√ci 1",
                   "alternatives" => ["nika"] }, result.tokens[1])
  end

  def test_gold_rides_its_token_as_a_list_beside_the_silver_lemma
    tokens = layer.align(segment("dhp21:1"), held.fetch("dhp21:1")).tokens
    assert_equal "appamāda", tokens[0]["lemma"]
    assert_equal ["appamāda"], tokens[0]["gold"]
    assert_equal ["amatapada"], tokens[1]["gold"]
    assert_equal 2, tokens.size
    sn = layer.align(segment("sn1.45:0.1"), held.fetch("sn1.45:0.1")).tokens
    assert(sn.none? { |token| token.key?("gold") }, "an unjudged token carries no gold key")
  end

  def test_a_sandhi_token_keeps_its_split_and_lemmatized_parts
    token = layer.align(segment("dhp28:5"), held.fetch("dhp28:5")).tokens.first
    assert_equal "Pabbataṭṭhova", token["form"]
    assert_nil token["lemma"], "upstream gives a sandhi word no lemma of its own"
    assert_equal %w[pabbataṭṭho iva], token["sandhi"]
    assert_equal(%w[pabbataṭṭha iva], token["components"].map { |part| part["lemma"] })
    assert_equal({ "lemma" => "pabbataṭṭha", "pos" => "adj" }, token["components"].first,
                 "a part keeps only what upstream gives it (here no word of its own)")
    assert_equal ["pabbataṭṭha"], token["gold"], "the editor judged the component (comp_idx 0)"
  end

  def test_a_word_order_disagreement_is_a_mismatch_never_forced
    text = held.fetch("sn1.45:0.1").split.reverse.join(" ")
    result = layer.align(segment("sn1.45:0.1"), text)
    assert_equal :mismatch, result.status
    assert_nil result.tokens
  end

  def test_a_blank_or_absent_held_segment_is_unheld
    assert_equal :unheld, layer.align(segment("sn35.24:1.5"), held["sn35.24:1.5"]).status
    assert_equal :unheld, layer.align(segment("dt1.1:0.1"), nil).status
  end

  def test_gold_census_skips_the_reasoned_lines_by_rule
    gold = layer.gold
    assert_equal 65, gold.lines
    assert_equal 63, gold.located
    assert_equal 2, gold.skipped_by_reason
    assert_empty gold.for("pli-tv-bu-vb-ss13:2.63"), "a reason-bearing line never lands"
  end

  def test_align_all_joins_every_held_segment_with_token_parity
    joined = {}
    census = layer.align_all(held) { |seg, tokens| joined[seg.id] = tokens }
    assert_equal 101, census.segments
    assert_equal 95, census.aligned, "every held segment of kp1, dhp21-32, sn1.45, sn35.24 joins"
    assert_equal 0, census.mismatched
    assert_equal 6, census.unheld, "sn35.24:1.5 (blank) + five dhātukathā segments not held in the fixture"
    assert_equal 282, census.tokens
    assert_equal 62, census.gold_attached, "every located gold line on a held segment lands"
    assert_equal census.aligned, joined.size
    assert(joined.values.flatten.all? { |token| token["form"] && !token["form"].empty? })
  end
end
