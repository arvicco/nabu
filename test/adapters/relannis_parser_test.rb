# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# RelannisParser — the relANNIS 3.3 table reader — against real trimmed
# corpora from the Referenzkorpus Altdeutsch 1.2 download
# (test/fixtures/rea/corpora/, every table cut to the kept documents
# with upstream's own node ids).
class RelannisParserTest < Minitest::Test
  CORPORA = File.expand_path("../fixtures/rea/corpora", __dir__)
  MURBACH = File.join(CORPORA, "DDD-AD-Murbacher_Hymnen")
  GLOSSES = File.join(CORPORA, "DDD-AD-Z-Notker-Psalmen-Glossen")

  def parser(dir = MURBACH) = Nabu::Adapters::RelannisParser.new(dir, label: "fixture")

  def test_recognizes_a_corpus_directory
    assert Nabu::Adapters::RelannisParser.corpus_dir?(MURBACH)
    refute Nabu::Adapters::RelannisParser.corpus_dir?(File.join(MURBACH, "ExtData"))
  end

  def test_reads_the_corpus_row_its_metadata_and_documents
    corpus = parser.corpus
    assert_equal "DDD-AD-Murbacher_Hymnen_1.2", corpus.name
    assert_equal "Murbacher Hymnen", corpus.metadata["text"]
    assert_equal "9.1", corpus.metadata["time"]
    assert_equal "alem.", corpus.metadata["dialect"]
    assert_equal ["MH_Murb.H.XI"], corpus.documents.map(&:name)
    assert_empty corpus.documents.first.metadata, "the Murbach hymns carry their metadata on the corpus row"
  end

  def test_document_metadata_rides_its_entry
    corpus = parser(File.join(CORPORA, "DDD-AD-Kleinere_Altsächsische_Denkmäler")).corpus
    coin = corpus.documents.find { |entry| entry.name == "MI_Muenzinschrift" }
    assert_equal "Altsächsische Münzinschrift", coin.metadata["text"]
    assert_equal "11.1", coin.metadata["time"]
  end

  def test_yields_a_graph_with_segmentations_spans_and_timeline
    graph = parser.each_graph.first
    assert_equal "MH_Murb.H.XI", graph.entry.name
    assert_equal 39, graph.timeline
    text = graph.segmentations.fetch("text")
    assert_equal 38, text.size
    assert_equal %w[kauuissa habente antreitida], text.first(3).map(&:value)
    assert_equal text.map(&:index).sort, text.map(&:index), "segments come in seg_index order"
    assert_equal 38, graph.segmentations.fetch("edition").size
    lemma = graph.spans.find { |span| span.left.zero? && span.annotations["lemma"] }
    assert_equal "giwissi", lemma.annotations["lemma"]
    verse = graph.spans.find { |span| span.annotations["verse"] == "2" && span.left == 3 }
    assert_equal 5, verse.right
  end

  def test_an_empty_document_yields_an_empty_graph
    graph = parser(GLOSSES).each_graph.find { |g| g.entry.name == "N_Ps_Glossen_32_99" }
    assert_empty graph.segmentations.fetch("text", [])
    assert_empty graph.spans
  end

  def test_only_restricts_the_graphs_built
    names = parser(GLOSSES).each_graph(only: ["N_Ps_Glossen_33_105"]).map { |g| g.entry.name }
    assert_equal ["N_Ps_Glossen_33_105"], names
  end

  def test_unescapes_the_relannis_backslash_escapes
    assert_equal "quod in 'quod si'", Nabu::Adapters::RelannisParser.unescape("quod in \\'quod si\\'")
    assert_equal "a\\b\tc\nd", Nabu::Adapters::RelannisParser.unescape("a\\\\b\\tc\\nd")
    assert_equal "\\x stays", Nabu::Adapters::RelannisParser.unescape("\\x stays")
    assert_nil Nabu::Adapters::RelannisParser.field("NULL")
  end

  def test_refuses_another_format_version
    with_copy do |dir|
      File.write(File.join(dir, "annis.version"), "3.2\n")
      error = assert_raises(Nabu::ParseError) { parser(dir).corpus }
      assert_match(/annis\.version is "3\.2"/, error.message)
    end
  end

  def test_a_short_node_row_is_a_parse_error
    with_copy do |dir|
      File.open(File.join(dir, "node.annis"), "a") { |io| io.write("1\t2\t3\n") }
      error = assert_raises(Nabu::ParseError) { parser(dir).each_graph.to_a }
      assert_match(/node\.annis row has 3 columns/, error.message)
    end
  end

  def test_invalid_utf8_is_a_parse_error
    with_copy do |dir|
      File.open(File.join(dir, "node_annotation.annis"), "ab") { |io| io.write("1\tdefault_ns\tlemma\t\xFF\n".b) }
      assert_raises(Nabu::ParseError) { parser(dir).each_graph.to_a }
    end
  end

  private

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r("#{MURBACH}/.", dir)
      yield dir
    end
  end
end
