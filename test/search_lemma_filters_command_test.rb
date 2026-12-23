# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# `nabu search --lemma` under the document filters of text search, and
# `--sort date`: an on-disk catalog + fulltext pair (the real Indexer, the
# real lemma rollup), then the rendered output. The lemma/form pairs are
# the real UD Ancient Greek PROIEL ones (λέγω: εἶπας, λέγειν, εἰπεῖν).
class SearchLemmaFiltersCommandTest < Minitest::Test
  def test_a_date_window_composes_with_lemma
    with_dated_lemma_corpus do |config|
      out, err, status = with_config(config) { run_cli(%w[search --lemma λέγω --from -500 --to -300]) }
      assert_nil status, err
      assert_match(/^urn:t:old:1 \[grc\]  λέγω → εἶπας/, out)
      assert_match(/^urn:t:classic:1 \[grc\]/, out)
      refute_match(/urn:s:late|urn:t:undated/, out, "the 2nd-c. CE and the undated documents fall out")
      assert_match(/^3 hits \(exact lemma match/, out)
    end
  end

  def test_century_kind_and_date_basis_compose_with_lemma
    with_dated_lemma_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --century 2]) }
      assert_nil status
      assert_match(/^urn:s:late:1 \[grc\] \[silver\]/, out)
      assert_match(/^1 hit /, out)

      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --kind literary]) }
      assert_nil status
      assert_match(/^urn:t:classic:1 /, out)
      assert_match(/^1 hit /, out)

      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --date-basis composition]) }
      assert_nil status
      assert_match(/^2 hits /, out)
    end
  end

  def test_count_under_a_window
    with_dated_lemma_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --from -500 --to -300 --count]) }
      assert_nil status
      assert_match(/^3 passages attest λέγω \(every attestation counted under the filters\)/, out)
    end
  end

  def test_near_composes_with_a_date_window
    with_dated_lemma_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --near δὲ --to -1]) }
      assert_nil status
      assert_match(/^urn:t:old:1 \[grc\]/, out)
      assert_match(/^1 hit /, out)
    end
  end

  def test_sort_date_prints_each_hit_with_its_date_and_basis_oldest_first
    with_dated_lemma_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --sort date]) }
      assert_nil status
      lines = out.lines.grep(/^urn:/)
      assert_equal(%w[urn:t:old:1 urn:t:old:2 urn:t:classic:1 urn:s:late:1 urn:t:undated:1],
                   lines.map { |line| line.split.first })
      assert_match(/^urn:t:old:1 \[grc\]  · 450–400 BCE \(composition\)  λέγω → εἶπας/, out)
      assert_match(/^urn:s:late:1 \[grc\] \[silver\]  · 101–200 CE \(artifact\)/, out)
      assert_match(/^urn:t:undated:1 \[grc\]  · undated/, out)
      assert_match(/^sorted by date, oldest first/, out)
      assert_match(/^1 attesting passage sits in undated documents and sorts after every dated one$/, out)
      assert_match(/^caution: 1 of 5 rest on automatic \(silver\) lemmatization/, out)
    end
  end

  def test_sort_is_refused_outside_a_lemma_page
    with_dated_lemma_corpus do |config|
      [%w[search λέγειν --sort date], %w[search --lemma λέγω --near δὲ --sort date],
       %w[search --lemma λέγω --sort rank]].each do |argv|
        _out, err, status = with_config(config) { run_cli(argv) }
        assert_equal 1, status, argv.join(" ")
        assert_match(/--sort/, err)
      end
      _out, err, status = with_config(config) { run_cli(%w[search --lemma λέγω --sort date --count]) }
      assert_equal 1, status
      assert_match(/--count .* does not compose with --sort/, err)
    end
  end

  private

  #   old      gold, composition 450–400 BCE
  #   classic  gold, artifact 350–300 BCE, kind literary/poetry
  #   late     silver, artifact 101–200 CE
  #   undated  gold, no date
  def with_dated_lemma_corpus
    Dir.mktmpdir("nabu-lemma-filters") do |root|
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
      Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext, lemma_tiers: { "silvery" => "silver" })
      fulltext.disconnect
      Nabu::Store::LemmaRollup.rebuild!(catalog: db, fulltext_path: config.fulltext_path)
      db.disconnect
      yield config
    end
  end

  def seed(db)
    gold = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
    silver = Nabu::Store::Source.create(slug: "silvery", name: "S", adapter_class: "X", license_class: "open")
    passage(document(gold, "urn:t:undated"), 1, "λέγειν", [%w[λέγω λέγειν]])
    late = document(silver, "urn:s:late")
    axis(db, late, 101, 200)
    passage(late, 1, "εἰπεῖν", [%w[λέγω εἰπεῖν]])
    classic = document(gold, "urn:t:classic")
    axis(db, classic, -350, -300)
    db[:document_facets].insert(document_id: classic.id, facet: "kind", value: "literary/poetry")
    passage(classic, 1, "λέγειν ἢ εἰπεῖν", [%w[λέγω λέγειν], %w[λέγω εἰπεῖν]])
    old = document(gold, "urn:t:old")
    axis(db, old, -450, -400, date_class: "composition")
    passage(old, 1, "σὺ δὲ εἶπας.", [%w[σύ σὺ], %w[δέ δὲ], %w[λέγω εἶπας]])
    passage(old, 2, "λέγειν", [%w[λέγω λέγειν]])
  end

  def document(source, urn)
    Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "grc",
                                 content_sha256: "x", revision: 1)
  end

  def passage(doc, sequence, text, lemmas)
    tokens = lemmas.map { |lemma, form| { "lemma" => lemma, "form" => form } }
    Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence,
                                language: "grc", text: text,
                                text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
                                annotations_json: JSON.generate({ "tokens" => tokens }),
                                content_sha_raw: "x", revision: 1)
  end

  def axis(db, doc, not_before, not_after, date_class: "artifact")
    db[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                              date_class: date_class, axis_source: "test")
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
