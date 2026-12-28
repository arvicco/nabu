# frozen_string_literal: true

require "test_helper"

module Query
  # Query::LemmaProfile's relative frequency: the lemma's attestations per
  # million lemmatized words of the same language, century (or stage) and
  # grade, the denominators read from the precompiled lemma_denominators
  # (migration 067) — never summed off the rollup at question time.
  class LemmaProfileTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(slug: "perseus", name: "p", adapter_class: "X", license_class: "open")
    end

    def rollup(century:, occurrences:, grade: "gold", stage: nil, basis: "composition", tokens: nil,
               lemma: Nabu::Normalize.search_form("λόγος", language: "grc"))
      @catalog[:lemma_rollup].insert(lemma: lemma, language: "grc", century: century, basis: basis, stage: stage,
                                     grade: grade, source_id: @source.id, occurrences: occurrences, documents: 1,
                                     tokens: tokens)
    end

    def words(century:, attestations:, grade: "gold", stage: nil, basis: "composition", language: "grc",
              tokens: nil)
      @catalog[:lemma_denominators].insert(language: language, century: century, basis: basis, stage: stage,
                                           grade: grade, source_id: @source.id, attestations: attestations,
                                           tokens: tokens)
    end

    # A big 2nd c. CE holding and a small 4th c. BCE one: the raw counts
    # say the later century, the rates say the earlier.
    def seed
      rollup(century: -4, occurrences: 80, stage: "grc:cla")
      rollup(century: 2, occurrences: 220, stage: "grc:koi")
      rollup(century: 2, occurrences: 30, grade: "silver", stage: "grc:koi")
      rollup(century: nil, occurrences: 10, basis: nil)
      words(century: -4, attestations: 40_000, stage: "grc:cla")
      words(century: 2, attestations: 400_000, stage: "grc:koi")
      words(century: 2, attestations: 100_000, stage: "grc:koi", basis: "artifact")
      words(century: 2, attestations: 60_000, grade: "silver", stage: "grc:koi")
      words(century: nil, attestations: 20_000, basis: nil)
      words(century: -4, attestations: 999_999, language: "lat")
    end

    def profile(language: "grc")
      Nabu::Query::LemmaProfile.new(catalog: @catalog).run("λόγος", language: language)
    end

    def test_each_century_carries_its_denominator_and_rate
      seed
      result = profile
      assert_equal :ok, result.denominators
      bce = result.curve.find { |point| point.century == -4 }
      ce = result.curve.find { |point| point.century == 2 }
      assert_equal({ gold: 40_000, silver: 0 }, bce.words)
      assert_equal({ gold: 500_000, silver: 60_000 }, ce.words, "every basis and source of the century, one language")
      assert_in_delta 2000.0, bce.per_million(:gold)
      assert_in_delta 440.0, ce.per_million(:gold)
      assert_in_delta 500.0, ce.per_million(:silver)
      assert_nil bce.per_million(:silver), "no lemmatized silver words that century: no rate"
      assert_in_delta 250.0 / 560_000 * 1_000_000, ce.per_million(:all)
    end

    # Acceptance: rate × denominator reproduces the count.
    def test_rate_times_denominator_reproduces_the_count
      seed
      profile.curve.each do |point|
        %i[gold silver].each do |grade|
          rate = point.per_million(grade) or next
          assert_equal point.public_send(grade)[:occurrences],
                       (rate * point.words.fetch(grade) / 1_000_000).round, "#{point.label} #{grade}"
        end
      end
    end

    def test_stages_carry_their_own_counts_denominators_and_rates
      seed
      stages = profile.stages
      assert_equal ["grc:cla", "grc:koi", nil], stages.map(&:stage), "dated stages in time order, unstaged last"
      koi = stages.find { |point| point.stage == "grc:koi" }
      assert_equal 220, koi.gold[:occurrences]
      assert_equal({ gold: 500_000, silver: 60_000 }, koi.words)
      assert_in_delta 440.0, koi.per_million(:gold)
      unstaged = stages.last
      assert_equal "unstaged", unstaged.label
      assert_equal 20_000, unstaged.words[:gold]
    end

    def test_the_dated_share_of_the_lemmatized_words_is_stated
      seed
      assert_in_delta 540_000.0 / 560_000, profile.dated_share(:gold), 0.001, "the Latin cell is out of scope"
    end

    def test_without_a_language_the_denominators_are_the_lemmas_own_languages
      seed
      result = profile(language: nil)
      assert_equal 40_000, result.curve.find { |point| point.century == -4 }.words[:gold],
                   "the Latin words never dilute a Greek-only lemma"
    end

    # The running-word unit: where every row in scope carries its token
    # count, the rate divides the lemma's tokens (a repeat inside a passage
    # counted each time) by the running words of the cell.
    def test_with_token_counts_the_rate_is_tokens_per_million_running_words
      rollup(century: 1, occurrences: 500, tokens: 900, stage: "grc:koi")
      rollup(century: 1, occurrences: 50, tokens: 60, grade: "silver", stage: "grc:koi")
      words(century: 1, attestations: 9_000, tokens: 13_800, stage: "grc:koi")
      words(century: 1, attestations: 1_000, tokens: 1_200, grade: "silver", stage: "grc:koi")
      result = profile
      assert_equal :tokens, result.unit
      point = result.curve.first
      assert_equal :tokens, point.unit
      assert_equal({ gold: 13_800, silver: 1_200 }, point.words)
      assert_equal 900, point.gold[:tokens]
      assert_equal 500, point.gold[:occurrences], "the passage count stays readable beside the tokens"
      assert_in_delta 900 * 1_000_000.0 / 13_800, point.per_million(:gold)
      assert_in_delta 960 * 1_000_000.0 / 15_000, point.per_million(:all)
      assert_in_delta 900 * 1_000_000.0 / 13_800, result.stages.first.per_million(:gold)
      assert_equal({ gold: 13_800, silver: 1_200 }, result.total_words)
    end

    # One row of the scope without its count keeps the whole card on the
    # passage unit — never tokens over attestations.
    def test_a_scope_missing_any_token_count_keeps_the_passage_unit
      rollup(century: 1, occurrences: 500, tokens: 900)
      words(century: 1, attestations: 9_000, tokens: 13_800)
      words(century: nil, attestations: 1_000, basis: nil)
      result = profile
      assert_equal :attestations, result.unit
      assert_in_delta 500 * 1_000_000.0 / 9_000, result.curve.first.per_million(:gold)
    end

    def test_unbuilt_denominators_leave_the_counts_and_say_so
      rollup(century: 2, occurrences: 5)
      result = profile
      assert_equal :ok, result.status
      assert_equal :unbuilt, result.denominators
      assert_nil result.curve.first.per_million(:gold)
    end

    def test_a_catalog_without_the_denominator_table_is_absent_not_a_scan
      rollup(century: 2, occurrences: 5)
      @catalog.drop_table(:lemma_denominators)
      assert_equal :absent, profile.denominators
    end

    # A lemma layer's cells (lemma_rollup.layer_source_id, migration 069) are
    # credited to the layer that asserted them, never to the source whose
    # passages they lie on.
    def test_a_layer_cell_is_credited_to_the_asserting_source
      layer = Nabu::Store::Source.create(slug: "layer", name: "l", adapter_class: "X", license_class: "nc")
      rollup(century: 2, occurrences: 5)
      @catalog[:lemma_rollup].insert(lemma: Nabu::Normalize.search_form("λόγος", language: "grc"), language: "grc",
                                     century: 2, basis: "composition", grade: "silver", source_id: @source.id,
                                     layer_source_id: layer.id, occurrences: 7, documents: 1)
      shares = profile.sources.to_h { |share| [share.slug, [share.gold, share.silver]] }
      assert_equal({ "perseus" => [5, 0], "layer" => [0, 7] }, shares)
    end

    # A Tibetan-script lemma folds (through the EWTS transcode its index
    # used) to the same Latin letters a Latin "Chos" folds to: the card of
    # the Tibetan word keeps to the Tibetan rows; the romanized form typed
    # in Latin letters still reaches both.
    def test_a_tibetan_script_lemma_keeps_to_tibetan
      chos = Nabu::Normalize.search_form("ཆོས", language: "xct")
      assert_equal "chos", chos, "the premise: the Tibetan index key is the EWTS romanization"
      insert = lambda do |language, occurrences|
        @catalog[:lemma_rollup].insert(lemma: chos, language: language, century: nil, basis: nil, grade: "silver",
                                       source_id: @source.id, occurrences: occurrences, documents: 1)
      end
      insert.call("xct", 80)
      insert.call("lat", 1)
      tibetan = Nabu::Query::LemmaProfile.new(catalog: @catalog).run("ཆོས")
      assert_equal %w[xct], tibetan.languages
      assert_equal(80, tibetan.curve.sum { |point| point.silver[:occurrences] })
      latin = Nabu::Query::LemmaProfile.new(catalog: @catalog).run("chos")
      assert_equal %w[lat xct], latin.languages, "typed in Latin letters, the key is no script claim"
      asked = Nabu::Query::LemmaProfile.new(catalog: @catalog).run("ཆོས", language: "lat")
      assert_equal :unattested, asked.status, "an explicit --lang still decides"
    end

    # The card's dictionary line shows a gloss cut inside its entry's
    # leading note (Query::GlossMend) as the first sense after the note.
    def test_the_dictionary_line_mends_a_gloss_cut_inside_its_note
      rollup(century: 2, occurrences: 5)
      dict = @catalog[:dictionaries].insert(source_id: @source.id, slug: "lsj", title: "LSJ", language: "grc")
      @catalog[:dictionary_entries].insert(
        dictionary_id: dict, urn: "urn:nabu:dict:lsj:logos", entry_id: "logos", key_raw: "λόγος",
        headword: "λόγος", headword_folded: Nabu::Normalize.search_form("λόγος", language: "grc"),
        gloss: "(verbal noun of λέγω; cf", body: "(verbal noun of λέγω; cf. λέξις) computation, reckoning\nII.",
        content_sha256: "x", revision: 1, withdrawn: false
      )
      assert_equal ["computation, reckoning"], profile.dictionary.map(&:gloss)
    end

    # The shelf list names every dictionary that holds the form, one row
    # each with its entry count, past the card's five-entry line: three
    # entries in one shelf never crowd out a fourth shelf.
    def test_the_shelf_list_names_every_dictionary_once_with_its_entry_count
      key = Nabu::Normalize.search_form("λόγος", language: "grc")
      %w[aa-lex bb-lex cc-lex dd-lex].each_with_index do |slug, i|
        dict = @catalog[:dictionaries].insert(source_id: @source.id, slug: slug, title: slug.upcase, language: "grc")
        (i.zero? ? 3 : 1).times do |n|
          @catalog[:dictionary_entries].insert(
            dictionary_id: dict, urn: "urn:nabu:dict:#{slug}:#{n}", entry_id: "e#{n}", key_raw: "λόγος",
            headword: "λόγος", headword_folded: key, gloss: "word #{n}", body: "λόγος, word",
            content_sha256: "x", revision: 1, withdrawn: false
          )
        end
      end
      shelves = Nabu::Query::LemmaProfile.new(catalog: @catalog).shelves("λόγος", language: "grc")
      assert_equal %w[aa-lex bb-lex cc-lex dd-lex], shelves.map(&:slug)
      assert_equal [3, 1, 1, 1], shelves.map(&:entries)
      assert_equal ["AA-LEX", "word 0", "open"], [shelves.first.title, shelves.first.gloss, shelves.first.license_class]
    end

    # The dated Tibetan rows come from a layer whose stored lemma keeps its
    # closing tsheg (ཆོས་ — key "chos " in the live rollup, the transcode of
    # the tsheg a trailing space), the undated Kangyur's without it: the
    # card reads both, typed with or without the tsheg, and still keeps to
    # Tibetan.
    def test_a_tibetan_lemma_reaches_its_rows_keyed_with_the_closing_tsheg
      closed = Nabu::Normalize.search_form("ཆོས་", language: "xct")
      assert_equal "chos ", closed, "the premise: the tsheg-closed key carries the transcoded tsheg"
      insert = lambda do |lemma, language, century, occurrences|
        @catalog[:lemma_rollup].insert(lemma: lemma, language: language, century: century, basis: "composition",
                                       grade: "silver", source_id: @source.id, occurrences: occurrences,
                                       documents: 1)
      end
      insert.call("chos", "xct", nil, 80)
      insert.call(closed, "xct", 14, 5)
      insert.call(closed, "lat", 14, 3)
      %w[ཆོས ཆོས་].each do |typed|
        result = Nabu::Query::LemmaProfile.new(catalog: @catalog).run(typed)
        assert_equal %w[xct], result.languages, "#{typed}: Tibetan rows only"
        assert_equal 14, result.first&.century, "#{typed}: the dated attestation is found"
        assert_equal(85, result.curve.sum { |point| point.silver[:occurrences] })
      end
    end
  end
end
