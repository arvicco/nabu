# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The date window on every reader command that takes one, over documents
# whose date has ONE bound: a patristic text "not after 325 CE" and a
# humanist print "not before 1500". The window rule (CatalogJoin
# .window_match) reads such a date at its known bound, so neither answers
# a window that does not reach it, and the footer counts the documents a
# window left out so. On an on-disk catalog and a built index (the real
# Indexer and lemma rollup); the lemma/form pairs are the real UD Ancient
# Greek PROIEL ones.
class DateWindowOpenBoundsCommandTest < Minitest::Test
  # The footer line, as the reader commands print it.
  LEFT_OUT = Regexp.new('^note: 1 document left out: dated only "not after" a year past the window\'s end ' \
                        'or "not before" a year ahead of its start \(a one-bound date answers only a window ' \
                        'that reaches it\)$')

  def test_text_search_leaves_out_a_date_whose_known_bound_lies_outside
    with_corpus do
      out, err, status = run_cli(%w[search λέγειν --from -500 --to -300])
      assert_nil status, err
      assert_equal %w[urn:t:classic:1], urns(out), "the text not after 325 CE is no 500–300 BCE text"
      assert_match LEFT_OUT, out
      out, _err, _status = run_cli(%w[search λέγειν --from 300 --to 400])
      assert_equal %w[urn:t:pg:1], urns(out), "the window reaches 325"
      refute_match(/left out/, out, "nothing left out, no note")
      out, _err, _status = run_cli(%w[search λέγειν --to -300])
      assert_equal %w[urn:t:classic:1], urns(out), "an open --from side still ends before 325"
      assert_match LEFT_OUT, out
    end
  end

  def test_the_upper_open_end_reads_the_same_way
    with_corpus do
      out, _err, _status = run_cli(%w[search λέγειν --from 1600])
      assert_empty urns(out), "not before 1500 is no text of a window from 1600"
      assert_match LEFT_OUT, out
      out, _err, _status = run_cli(%w[search λέγειν --from 1400 --to 1600])
      assert_equal %w[urn:t:hum:1], urns(out)
      out, _err, _status = run_cli(%w[search λέγειν --century 15])
      assert_equal %w[urn:t:hum:1], urns(out), "1500 is the 15th century's last year"
    end
  end

  def test_lemma_search_its_count_and_proximity
    with_corpus do
      out, err, status = run_cli(%w[search --lemma λέγω --from -500 --to -300])
      assert_nil status, err
      assert_equal %w[urn:t:classic:1], urns(out)
      assert_match LEFT_OUT, out
      out, _err, _status = run_cli(%w[search --lemma λέγω --from -500 --to -300 --count])
      assert_match(/^1 passage attests λέγω/, out)
      out, _err, _status = run_cli(%w[search --lemma λέγω --near δὲ --from -500 --to -300])
      assert_empty urns(out), "the only δὲ beside λέγω is in the late texts"
      out, _err, _status = run_cli(%w[search --lemma λέγω --near δὲ --from 300 --to 400])
      assert_equal %w[urn:t:pg:1], urns(out)
      out, _err, _status = run_cli(%w[search --lemma λέγω --sort date --from -500 --to -300])
      assert_equal %w[urn:t:classic:1], urns(out)
    end
  end

  def test_plain_count_browse_scan_and_fuzzy
    with_corpus do
      out, _err, _status = run_cli(%w[search λέγειν --from -500 --to -300 --count])
      assert_match(/^1 passage/, out)
      out, _err, _status = run_cli(%w[search --lang grc --from -500 --to -300])
      assert_equal %w[urn:t:classic:1], urns(out), "a term-less browse under the window"
      assert_match LEFT_OUT, out
      out, _err, _status = run_cli(%w[search λέγειν --scan --from -500 --to -300])
      assert_equal %w[urn:t:classic:1], urns(out)
      out, err, status = run_cli(%w[search λεγει --fuzzy --from -500 --to -300])
      assert_nil status, err
      assert_equal %w[urn:t:classic:1], urns(out)
      assert_match LEFT_OUT, out
    end
  end

  def test_concordance_text_and_lemma
    with_corpus do
      out, err, status = run_cli(%w[concord λεγειν --from -500 --to -300])
      assert_nil status, err
      assert_equal %w[urn:t:classic:1], urns(out)
      assert_match LEFT_OUT, out
      out, _err, _status = run_cli(%w[concord --lemma λέγω --from -500 --to -300])
      assert_equal %w[urn:t:classic:1], urns(out)
      assert_match LEFT_OUT, out
      out, _err, _status = run_cli(%w[concord --lemma λέγω --from 300 --to 400])
      assert_equal %w[urn:t:pg:1], urns(out)
      out, _err, _status = run_cli(%w[concord λεγειν --from -500 --to -300 --license nc])
      refute_match(/left out/, out, "the left-out count reads the page's licence too")
    end
  end

  def test_vocab_by_century_list_and_export
    with_corpus do |root|
      out, err, status = run_cli(%w[vocab --by-century --from -500 --to -300])
      assert_nil status, err
      assert_match(/4th c\. BCE\s+1 document/, out)
      refute_match(/4th c\. CE/, out)
      assert_match LEFT_OUT, out

      out, err, status = run_cli(%w[list proiel --documents --from -500 --to -300])
      assert_nil status, err
      assert_match(/urn:t:classic/, out)
      refute_match(/urn:t:pg|urn:t:hum/, out)
      assert_match LEFT_OUT, out

      out_dir = File.join(root, "exports")
      _out, err, status = run_cli(["export", "documents", "--from", "-500", "--to", "-300", "--out", out_dir])
      assert_nil status, err
      csv = File.read(File.join(out_dir, "documents.csv"))
      assert_match(/urn:t:classic/, csv)
      refute_match(/urn:t:pg|urn:t:hum/, csv)
      manifest = YAML.safe_load_file(File.join(out_dir, "documents.manifest.yml"))
      assert_equal 1, manifest.dig("notes", "window_left_out"), "the export records what the window left out"
      _out, _err, _status = run_cli(["export", "documents", "--out", out_dir])
      manifest = YAML.safe_load_file(File.join(out_dir, "documents.manifest.yml"))
      refute manifest.fetch("notes").key?("window_left_out"), "no window, no count"
    end
  end

  private

  def urns(out) = out.lines.grep(/\burn:t:/).map { |line| line[/urn:t:[^\s\]]+/] }.uniq

  #   classic  350–300 BCE
  #   pg       not after 325 CE (no lower bound)
  #   hum      not before 1500 (no upper bound)
  #   undated  no date
  def with_corpus
    Dir.mktmpdir("nabu-open-bounds") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      seed(db)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext, fuzzy_slugs: ["proiel"])
      fulltext.disconnect
      Nabu::Store::LemmaRollup.rebuild!(catalog: db, fulltext_path: config.fulltext_path)
      db.disconnect
      with_config(config) { yield root }
    end
  end

  def seed(db)
    source = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
    document(db, source, "urn:t:undated", nil, nil, "λέγειν", [%w[λέγω λέγειν]])
    document(db, source, "urn:t:classic", -350, -300, "λέγειν ἢ εἰπεῖν", [%w[λέγω λέγειν], %w[λέγω εἰπεῖν]])
    document(db, source, "urn:t:pg", nil, 325, "λέγειν δὲ", [%w[λέγω λέγειν], %w[δέ δὲ]])
    document(db, source, "urn:t:hum", 1500, nil, "λέγειν δὲ", [%w[λέγω λέγειν], %w[δέ δὲ]])
  end

  def document(db, source, urn, not_before, not_after, text, lemmas)
    doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "grc",
                                       content_sha256: "x", revision: 1)
    unless not_before.nil? && not_after.nil?
      db[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                date_class: "artifact", axis_source: "test")
    end
    tokens = lemmas.map { |lemma, form| { "lemma" => lemma, "form" => form } }
    Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:1", sequence: 1, language: "grc", text: text,
                                text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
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
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end
end
