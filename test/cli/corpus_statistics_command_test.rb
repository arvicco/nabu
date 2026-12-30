# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# `nabu collocates` and `nabu keywords`: the two corpus-statistics desks,
# rendered from an on-disk catalog + fulltext pair (the real Indexer
# writes passage_lemmas and lemma_frequencies; Store::LemmaRollup the
# rollup and its denominators), so the commands run the path a reader's
# does.
class CorpusStatisticsCommandTest < Minitest::Test
  # -- collocates -------------------------------------------------------------

  def test_collocates_ranks_by_log_dice_and_says_what_together_means
    with_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[collocates λόγος --lang grc --min 1]) }
      assert_nil status
      assert_match(/^collocates of λόγος in (?:.+ \(grc\)|grc) — gold \+ silver lemmas, ranked by logDice$/, out)
      assert_match(/together = in the same passage .* not a window of words; a passage of more than 80 lemmas/, out)
      assert_match(/λόγος stands in 10 passages; all of them read/, out)
      assert_match(/lemma\s+together\s+its passages\s+logDice/, out)
      expected = format("%.2f", 14 + Math.log2(2.0 * 6 / (10 + 6)))
      assert_match(/^    θεός\s+6\s+6\s+#{Regexp.escape(expected)}$/, out)
      lines = out.lines.grep(/^    \S+\s+\d+\s+\d+\s+\d+\.\d\d$/).map { |line| line.split.first }
      assert_equal %w[θεός καί ἄρτος], lines, "ranked by the score, the node never its own collocate"
      assert_match(/open the lines of any row with --with LEMMA: nabu collocates λόγος --lang grc --with θεός/, out)
    end
  end

  def test_collocates_with_lists_the_passages_holding_both
    with_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[collocates λόγος --lang grc --with θεός --limit 2]) }
      assert_nil status
      assert_match(/^λόγος with θεός in .*: 6 passages hold both \(the first 2 shown\)$/, out)
      assert_match(/^  urn:t:grc:1 \[grc\] \(proiel\)$/, out)
      assert_match(/^    λόγος θεός καί$/, out)
    end
  end

  def test_collocates_wants_a_language_and_refuses_a_stage
    with_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[collocates λόγος]) }
      assert_equal 1, status
      assert_match(/name the language with --lang/, err)
      _out, err, status = with_config(config) { run_cli(%w[collocates λόγος --lang grc:koi]) }
      assert_equal 1, status
      assert_match(/collocates: /, err)
      _out, err, status = with_config(config) { run_cli(%w[collocates λόγος --lang grc --tier bronze]) }
      assert_equal 1, status
      assert_match(/--tier is gold or silver/, err)
    end
  end

  # -- keywords ---------------------------------------------------------------

  def test_keywords_of_one_century_against_another
    with_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[keywords --lang grc --century -4 --against 2 --min 1]) }
      assert_nil status
      assert_match(/^keywords of A against B — gold \+ silver lemmas, ranked by log-likelihood \(G²\)$/, out)
      assert_match(/^  A: (?:.+ \(grc\)|grc) · 4th c\. BCE — 25 running words compared$/, out)
      assert_match(/^  B: (?:.+ \(grc\)|grc) · 2nd c\. CE — 12 running words compared$/, out)
      assert_match(/counted in running words: every word/, out)
      rows = out.lines.grep(/^    \S+\s+\d+\s+\d+\s+\d+\.\d\s+-?\d+\.\d\d$/).map { |line| line.split.first }
      assert_equal %w[λόγος θεός], rows, "A's own words, ranked by G²; καί and ἄρτος are commoner in B"
      g2 = format("%.1f", Nabu::Query::Keywords.log_likelihood(10, 0, 25, 12))
      assert_match(/^    λόγος\s+10\s+0\s+#{Regexp.escape(g2)}\s+3\.26$/, out)
      assert_match(/log ratio = log2\(A's rate ÷ B's rate\)/, out)
      # Every reading rule is stated under the list.
      assert_match(/^  reading rules:$/, out)
      assert_match(/· compared whole: no lemmatizing source holds 10,000 words on both sides/, out)
      assert_match(/· kept: a log ratio of 1\.0 or more \(1 = twice as frequent in A; --min-ratio\)/, out)
      assert_match(/· closed-class words left out: one-letter lemmas \(letters, numerals\) by form; no part of speech/,
                   out)
      assert_match(/--all-words keeps them/, out)
    end
  end

  # Until the lemma index carries token counts the unit is the passage,
  # and the answer says so.
  def test_keywords_state_the_passage_unit_without_token_counts
    with_corpus do |config|
      db = Nabu::Store.connect(config.catalog_path)
      db[:lemma_rollup].update(tokens: nil)
      db[:lemma_denominators].update(tokens: nil)
      db.disconnect
      out, _err, status = with_config(config) { run_cli(%w[keywords --lang grc --century -4 --against 2]) }
      assert_nil status
      assert_match(/^  A: .*4th c\. BCE — 25 lemma attestations compared$/, out)
      assert_match(/counted per passage: one attestation = one lemma in one passage/, out)
      assert_match(/running-word counts arrive with the next full rebuild of the lemma index/, out)
      assert_match(/^    λόγος\s+10\s+0\s/, out)
    end
  end

  def test_keywords_needs_a_second_subcorpus_and_no_century_zero
    with_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[keywords --lang grc --century -4]) }
      assert_equal 1, status
      assert_match(/name subcorpus B with --against CENTURY, --against-lang CODE or --against-source SLUG/, err)
      _out, err, status = with_config(config) { run_cli(%w[keywords --lang grc --against 0]) }
      assert_equal 1, status
      assert_match(/there is no century 0/, err)
      _out, err, status = with_config(config) { run_cli(%w[keywords --lang grc --against-lang lat:med]) }
      assert_equal 1, status
      assert_match(/keywords: /, err)
    end
  end

  def test_keywords_on_an_unbuilt_rollup_names_the_refresh
    with_corpus(rollup: false) do |config|
      _out, err, status = with_config(config) { run_cli(%w[keywords --lang grc --century -4 --against 2]) }
      assert_equal 1, status
      assert_match(/the lemma rollup is not built yet — run `bundle exec rake builders:refresh`/, err)
    end
  end

  def test_both_commands_boot_without_the_adapter_tree
    assert Nabu::CLI.reader_command?(%w[collocates λόγος --lang grc])
    assert Nabu::CLI.reader_command?(%w[keywords --lang grc --against 2])
  end

  private

  # A 4th c. BCE Greek document: λόγος in ten passages, θεός beside it in
  # six, καί in eight of those; a 2nd c. CE document: καί and ἄρτος in six
  # passages.
  def with_corpus(rollup: true)
    Dir.mktmpdir("nabu-corpus-stats") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      seed(db)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::LemmaRollup.rebuild!(catalog: db, fulltext_path: config.fulltext_path) if rollup
      db.disconnect
      yield config
    end
  end

  def seed(db)
    source = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
    early = document(source, "urn:t:grc")
    db[:document_axes].insert(document_id: early.id, not_before: -399, not_after: -301, axis_source: "test")
    6.times { |i| passage(early, i + 1, %w[λόγος θεός καί]) }
    passage(early, 7, %w[λόγος καί])
    passage(early, 8, %w[λόγος καί])
    passage(early, 9, %w[λόγος ἄρτος])
    passage(early, 10, %w[λόγος])
    late = document(source, "urn:t:late")
    db[:document_axes].insert(document_id: late.id, not_before: 101, not_after: 200, axis_source: "test")
    6.times { |i| passage(late, i + 1, %w[καί ἄρτος]) }
  end

  def document(source, urn)
    Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "grc",
                                 content_sha256: "x", revision: 1)
  end

  def passage(doc, sequence, lemmas)
    tokens = lemmas.map { |lemma| { "lemma" => lemma, "form" => lemma } }
    Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence,
                                language: "grc", text: lemmas.join(" "),
                                text_normalized: Nabu::Normalize.search_form(lemmas.join(" "), language: "grc"),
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
