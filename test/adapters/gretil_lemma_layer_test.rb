# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::GretilLemmaLayer — the read seam over Hellwig's GRETIL
  # lemma files, against REAL upstream files (test/fixtures/gretil-lemmas/
  # README.md): text lines paired with lemma lines, asserted by a reading
  # score, never forced.
  class GretilLemmaLayerTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("gretil-lemmas")
    Layer = Nabu::Adapters::GretilLemmaLayer

    def reader = Layer.new(FIXTURES)

    def test_stems_are_the_works_with_both_text_and_lemmas
      assert_equal %w[sa_antarvyAptisamarthana sa_bAdarAyaNa-brahmasUtra sa_maitreyavyAkaraNa-C], reader.stems
    end

    def test_an_equal_count_work_pairs_line_for_line
      work = reader.work("sa_bAdarAyaNa-brahmasUtra")
      assert_equal 545, work.units.size
      assert_equal [0, 0], [work.unpaired_text, work.unpaired_lemmas]
      assert(work.units.all?(&:confirmed))
      first = work.units.first
      assert_equal "athāto brahmajijñāsā // 1,1.1 //", first.text
      assert_equal %w[atha atas brahman jijñāsā], first.lemmas, "upstream order, no surface forms"
      assert_equal "Brahmasūtra", work.title
    end

    def test_lines_upstream_left_unlemmatized_stay_unpaired_and_counted
      # 187 content lines, 185 lemma lines: the two colophon lines at the end
      # ("antarvyāptisamarthanaṃ samāptamiti // 0 //", "kṛtiriyaṃ …") have none.
      work = reader.work("sa_antarvyAptisamarthana")
      assert_equal 185, work.units.size
      assert_equal 2, work.unpaired_text
      assert_equal 0, work.unpaired_lemmas
      assert_equal "om namo buddhāya /", work.units.first.text
      assert_equal %w[oṃ namas buddha], work.units.first.lemmas
      assert_match(/\Anahi mahānasasidvāyām/, work.units[19].text, "no drift: line 20 still reads its own lemmas")
    end

    # The brahmasūtra's real lines with one lemma line taken out mid-text
    # (as upstream leaves a line unlemmatized): the walk finds the shift,
    # counts the orphaned text line, and every other line keeps its own
    # lemmas — before and after the gap.
    def test_a_shift_is_found_and_the_stepped_over_line_counted
      texts = reader.send(:content_lines, "sa_bAdarAyaNa-brahmasUtra")
      lemmas = reader.work("sa_bAdarAyaNa-brahmasUtra").units.map(&:lemmas)
      dropped = lemmas.delete_at(200)
      units, unpaired_text, unpaired_lemmas = reader.send(:pair, texts, lemmas)
      assert_equal [1, 0], [unpaired_text, unpaired_lemmas]
      refute_includes units.map(&:lemmas), dropped
      kept = units.select(&:confirmed)
      assert_operator kept.size, :>=, 540
      truth = texts.zip(reader.work("sa_bAdarAyaNa-brahmasUtra").units.map(&:lemmas)).to_h
      assert(kept.all? { |unit| truth.fetch(unit.text) == unit.lemmas }, "no confirmed pair is shifted")
    end

    def test_the_score_reads_lemma_heads_in_order
      # Upstream's own pair (the Mitākṣarā's seventh line): sandhi hides "idam" in
      # "cāyam", so four of five heads read.
      assert_in_delta 0.8, Layer.score("tasya cāyam ādyaḥ ślokaḥ /", %w[tad ca idam ādya śloka])
      assert_operator Layer.score("tasya cāyam ādyaḥ ślokaḥ /", %w[krama yaugapadya kṣaṇika]), :<, 0.5
      assert_nil Layer.score("ca", %w[a])
    end

    def test_the_locate_fold_drops_citations_spacing_and_punctuation
      assert_equal "pāvakapratimaṃsākṣānmunimāṅgirasaṃdvijāḥ",
                   Layer.locate_fold("pāvakapratimaṃ sākṣān munimāṅgirasaṃ dvijāḥ / // Ang_1.1")
      assert_equal Layer.locate_fold("granthaprastāvanā śriyaṃ(1) /AP_1.001ab/"),
                   Layer.locate_fold("granthaprastāvanā śriyaṃ / 1.001ab /")
    end

    def test_a_malformed_lemma_file_raises_format_error
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, Layer::LEMMA_DIR))
        File.write(File.join(dir, Layer::TEXT_DIR, "sa_x.txt"), "a\n")
        File.write(File.join(dir, Layer::LEMMA_DIR, "sa_x.json"), "{")
        assert_raises(Layer::FormatError) { Layer.new(dir).work("sa_x") }
      end
    end
  end
end
