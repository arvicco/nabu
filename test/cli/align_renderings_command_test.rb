# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# `nabu align --renderings LEMMA --work ID` and the summary `nabu export
# align --renderings LEMMA` prints beside its files: how each witness of an
# aligned work renders one lemma of the base, read from an on-disk catalog
# and fulltext pair (the alignment index built by the real indexer) over
# the stored PROIEL tokens of four Gospel verses (AlignmentExportRig).
class AlignRenderingsCommandTest < Minitest::Test
  include AlignmentExportRig

  def test_align_renderings_prints_each_witness_lemmas_with_their_verses
    with_logos_corpus do |config|
      out, err, status = with_config(config) { run_cli(%w[align --renderings λόγος --work nt]) }
      assert_nil status, err
      assert_match(/^λόγος across nt — New Testament \(parallel witnesses\)$/, out)
      assert_match(/the base, greek-nt \(.*\[grc\]\), has λόγος in 3 verses$/, out)
      assert_match(/the alignment is by verse, no word is linked to a word/, out)
      assert_match(/^gothic-nt — .*\[got\]   license: nc   3 of the 3 verses attested$/, out)
      assert_match(/^    waurd\s+3\s+1\.00$/, out)
      assert_match(/^    слово\s+3\s+1\.00$/, out)
      gothic = out[/^gothic-nt.*?(?=^\S|\z)/m]
      assert_equal "waurd", gothic.lines[2].split.first, "the rendering heads its witness's rows"
      assert_match(/^no lemmas stored \(forms only\): 1 witness — vulgate$/, out)
      assert_match(/^not in the catalogue: 1 witness — armenian-nt$/, out)
    end
  end

  def test_named_witnesses_another_base_and_the_refusals
    with_logos_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[align --renderings λόγος --work nt --witness marianus]) }
      assert_nil status
      assert_match(/^marianus — /, out)
      refute_match(/^gothic-nt — /, out)
      out, _err, status = with_config(config) { run_cli(%w[align --renderings waurd --work nt --base gothic-nt]) }
      assert_nil status
      assert_match(/^    λόγος\s+3\s+1\.00$/, out)
      _out, err, status = with_config(config) { run_cli(["align", "MARK", "4.14", "--renderings", "λόγος"]) }
      assert_equal 1, status
      assert_match(/--renderings reads the whole work: give no REF/, err)
      _out, err, status = with_config(config) { run_cli(%w[align --renderings ῥῆμα --work nt]) }
      assert_equal 1, status
      assert_match(/no token of greek-nt carries the lemma ῥῆμα/, err)
      _out, err, status = with_config(config) { run_cli(%w[align MARK 4.14 --witness marianus]) }
      assert_equal 1, status
      assert_match(/--witness only applies with --renderings/, err)
    end
  end

  def test_export_align_prints_the_renderings_beside_its_files
    with_logos_corpus do |config|
      Dir.mktmpdir("nabu-export-out") do |out_dir|
        out, err, status = with_config(config) do
          run_cli(["export", "align", "--work", "nt", "--with-morph", "--renderings", "λόγος", "--out", out_dir])
        end
        assert_nil status, err
        assert_match(%r{^align: \d+ rows → #{Regexp.escape(out_dir)}/align\.jsonl}, out)
        assert_match(/^  manifest → /, out)
        assert_match(/^λόγος across nt/, out)
        assert_match(/^    waurd\s+3\s+1\.00$/, out)
        assert_match(/^    слово\s+3\s+1\.00$/, out)
        assert File.file?(File.join(out_dir, "align.jsonl"))
      end
    end
  end

  private

  def with_logos_corpus
    Dir.mktmpdir("nabu-cli-renderings") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), alignments_path: File.join(root, "alignments.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      File.write(config.sources_path, "# none\n")
      FileUtils.mkdir_p(config.db_dir)
      @catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(@catalog)
      Nabu::Store.setup!(@catalog)
      @fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      @sources = {}
      registry = seed_logos(path: config.alignments_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: registry)
      @fulltext.disconnect
      @catalog.disconnect
      yield config
    end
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
