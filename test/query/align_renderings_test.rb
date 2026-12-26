# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::AlignRenderings (`nabu align --renderings LEMMA`): for a
  # lemma of the base witness, what every other lemmatized witness of the
  # work writes in the same verses — each lemma with the number of verses it
  # shares with the base lemma and its Dice score, read off the stored gold
  # tokens and the alignment index. The seeds are the stored PROIEL tokens
  # (form|lemma) of Mark 4.14, 4.33, John 6.60 (λόγος in the Greek) and
  # John 6.61 (no λόγος) in the Greek NT, Wulfila's Gothic and the Codex
  # Marianus, as the treebanks give them.
  class AlignRenderingsTest < Minitest::Test
    include StoreTestDB
    include AlignmentExportRig

    def setup = rig_setup
    def teardown = rig_teardown

    def run_query(lemma, **)
      Nabu::Query::AlignRenderings.new(catalog: @catalog, fulltext: @fulltext, registry: seed_logos).run(lemma, **)
    end

    def witness(result, label) = result.witnesses.find { |each| each.label == label }

    def test_each_witness_renders_the_base_lemma_with_its_verse_count_first
      result = run_query("λόγος", work: "nt")
      assert_equal "nt", result.work
      assert_equal "greek-nt", result.base
      assert_equal 3, result.verses, "λόγος stands in three Greek verses"
      gothic = witness(result, "gothic-nt")
      assert_equal :ok, gothic.status
      assert_equal 3, gothic.shared
      assert_equal "waurd", gothic.renderings.first.lemma
      assert_equal 3, gothic.renderings.first.verses
      assert_in_delta 1.0, gothic.renderings.first.dice
      sa = gothic.renderings.find { |rendering| rendering.lemma == "sa" }
      assert_in_delta 2.0 * 3 / (3 + 4), sa.dice, 1e-4, "sa stands in every Gothic verse, λόγος or not"
      assert_equal %w[слово], witness(result, "marianus").renderings.first(1).map(&:lemma)
      assert_equal 3, witness(result, "marianus").renderings.first.verses
    end

    def test_a_witness_without_lemmas_or_without_the_documents_says_so
      result = run_query("λόγος", work: "nt")
      assert_equal :no_lemmas, witness(result, "vulgate").status
      assert_empty witness(result, "vulgate").renderings
      assert_equal :not_synced, witness(result, "armenian-nt").status
      refute(result.witnesses.any? { |each| each.label == "greek-nt" }, "the base is not its own witness")
    end

    def test_the_lemma_matches_without_its_homograph_number_and_folds_accents
      assert_equal 1, run_query("εἰμί", work: "nt").verses
      assert_equal 3, run_query("λογος", work: "nt").verses
    end

    def test_another_base_the_limit_and_named_witnesses
      result = run_query("waurd", work: "nt", base: "gothic-nt", limit: 1)
      assert_equal "gothic-nt", result.base
      assert_equal %w[λόγος], witness(result, "greek-nt").renderings.map(&:lemma)
      named = run_query("λόγος", work: "nt", witnesses: %w[marianus gothic-nt])
      assert_equal %w[marianus gothic-nt], named.witnesses.map(&:label), "the witnesses named, in the order named"
    end

    def test_refusals_name_what_is_held
      error = assert_raises(Nabu::Query::AlignRenderings::Error) { run_query("ῥῆμα", work: "nt") }
      assert_match(/no token of greek-nt carries the lemma ῥῆμα/, error.message)
      error = assert_raises(Nabu::Query::AlignRenderings::Error) { run_query("λόγος", work: "ot") }
      assert_match(/unknown alignment work "ot".*nt/, error.message)
      error = assert_raises(Nabu::Query::AlignRenderings::Error) { run_query("λόγος", work: "nt", base: "nope") }
      assert_match(/no witness "nope".*greek-nt, gothic-nt/, error.message)
    end
  end
end
