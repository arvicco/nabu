# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::LilaFragmentsConlluParser: the LiLa-linked CoNLL-U dialect
# of CIRCSE's fragment corpora (github.com/CIRCSE/QuintusEnniusOperaOmnia) —
# the digilibLT header and LiLa column, but no `# sent_id` and no `# text`:
# the citation (MISC CitationHierarchy=<work>, Fr. NNN, V. NN) is the only
# address, and one passage is one fragment. Fixture bytes are real
# (test/fixtures/ennius/README.md).
class LilaFragmentsConlluParserTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("ennius")
  ANNALES = File.join(FIXTURES, "conllu_documents", "Annales.conllu")
  COMEDIES = File.join(FIXTURES, "conllu_documents", "Comoediarum_Fragmenta.conllu")
  SATURA = File.join(FIXTURES, "conllu_documents", "Satura.conllu")
  URN = "urn:nabu:ennius:test"

  def parse(path) = Nabu::Adapters::LilaFragmentsConlluParser.new.parse(path, urn: URN, language: "lat")

  def fragment(path, number) = parse(path).passages.find { _1.urn == "#{URN}:#{number}" } || flunk("no #{number}")

  # -- the passage is the fragment ------------------------------------------------

  def test_one_passage_per_fragment_under_its_number
    annales = parse(ANNALES)
    assert_equal 29, annales.passages.size, "33 sentence blocks in 29 fragments"
    assert_equal %w[001 002 003 004 006], annales.passages.first(5).map { _1.urn.split(":").last },
                 "the corpus's own numbering, gaps kept (005 is excluded upstream)"
    assert_equal (0...29).to_a, annales.passages.map(&:sequence)
  end

  def test_a_fragment_of_several_sentences_is_one_passage
    dream = fragment(ANNALES, "032")
    assert_equal 5, dream.annotations["sentences"]
    assert_equal "Liber 1, Fr. 032", dream.annotations["citation"]
    assert_equal "Liber 1", dream.annotations["work"]
    assert_equal "01–17", dream.annotations["verses"]
    assert dream.text.start_with?("Et cita quom tremulis anus attulit artubus lumen, talia tum memorat " \
                                  "lacrumans exterrita somno: \"Eurudica prognata, pater quam noster amavit, " \
                                  "vires vitaque corpus meum nunc deserit omne. Nam me visus homo pulcer"),
           dream.text
    assert dream.text.end_with?("Vix aegro tum corde meo me somnus reliquit\"."), dream.text
  end

  # The surface: SpaceAfter=No glues, a multiword token prints its own form
  # (lacrimansque) and its members do not.
  def test_the_surface_reads_space_after_and_multiword_tokens
    assert_equal "Quo nunc me ducis? Ubi molarum strepitum audibis maximum", fragment(COMEDIES, "648").text
    assert_equal "cum desubito me orat mulier lacrimansque ad genua accidit", fragment(COMEDIES, "650").text
  end

  def test_tokens_keep_lemma_upos_feats_the_lila_link_and_the_verse
    tokens = fragment(COMEDIES, "650").annotations["tokens"]
    range, lacrimans, que = tokens.values_at(5, 6, 7)
    assert_equal({ "id" => "6-7", "form" => "lacrimansque", "verse" => "01" }, range)
    assert_equal %w[lacrimans lacrimo VERB], lacrimans.values_at("form", "lemma", "upos")
    assert_equal ["http://lila-erc.eu/data/id/lemma/109675"], lacrimans["lila"]
    assert_equal "VerbForm=Part|Voice=Act|Tense=Pres|Case=Nom|Number=Sing|Gender=Fem", lacrimans["feats"]
    assert_equal %w[que que], que.values_at("form", "lemma")
    punct = fragment(COMEDIES, "648").annotations["tokens"].find { _1["upos"] == "PUNCT" }
    refute punct.key?("lemma"), "a punctuation mark is no dictionary form"
    refute punct.key?("lila")
  end

  def test_the_editions_brackets_stay_verbatim
    assert_equal "Quis est qui nostris foribus tam proterviter <facit iniuriam>?", fragment(COMEDIES, "649").text
    assert_equal "02", fragment(COMEDIES, "649").annotations["tokens"].last["verse"]
    assert_equal "01–02", fragment(COMEDIES, "649").annotations["verses"]
  end

  def test_a_citation_without_a_work_names_the_fragment_alone
    satura = parse(SATURA).passages.first
    assert_equal "#{URN}:700", satura.urn
    assert_equal "Fr. 700", satura.annotations["citation"]
    refute satura.annotations.key?("work")
  end

  # -- the header ---------------------------------------------------------------------

  def test_the_header_rides_as_metadata_and_titles_by_the_work
    document = parse(COMEDIES)
    assert_equal "Comoediarum Fragmenta", document.title, "an IRI author never enters the title"
    meta = document.metadata
    assert_equal "comoediarumFragmenta", meta["doc_id"]
    assert_equal "Comoediarum Fragmenta", meta["work"]
    assert_equal "http://lila-erc.eu/data/authors/id/a174", meta["author_uri"]
    refute meta.key?("author")
    assert_equal "Fragments from the following comedies: Caupuncula, Pancratiastes", meta["source_description"]
    assert_equal "Federica Iurescia, Giovanni Moretti, Paolo Ruffolo, Marco Passarotti", meta["contributor"]
    assert_equal "http://lila-erc.eu/data/corpora/QuintusEnniusOperaOmnia/id/corpus", meta["corpus_ref"]
  end

  # -- damage fails loudly -------------------------------------------------------------

  def test_a_block_without_a_fragment_citation_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.conllu")
      File.write(path, File.read(COMEDIES).sub("CitationHierarchy=Caupuncula, Fr. 647, V. 01", "_"))
      error = assert_raises(Nabu::ParseError) { parse(path) }
      assert_match(/no fragment citation/, error.message)
    end
  end

  def test_a_block_spanning_two_fragments_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.conllu")
      File.write(path, File.read(COMEDIES).sub("animus\tanimus\tNOUN\t_\tCase=Nom|Number=Sing|Gender=Masc\t_\t_\t_\t" \
                                               "CitationHierarchy=Caupuncula, Fr. 647",
                                               "animus\tanimus\tNOUN\t_\tCase=Nom|Number=Sing|Gender=Masc\t_\t_\t_\t" \
                                               "CitationHierarchy=Caupuncula, Fr. 646"))
      error = assert_raises(Nabu::ParseError) { parse(path) }
      assert_match(/spans fragments 647 and 646/, error.message)
    end
  end
end
