# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "support/adapter_conformance"

module Adapters
  # omagyar — the Old Hungarian Corpus's texts beyond the codices: minor
  # texts (document = text, passage = tsv sentence), the medieval letters
  # (document = letter, one passage), the Middle Hungarian New Testaments
  # (document = Bible book, passage = verse). Fixture: two minor texts
  # whole, the letters file cut to letters 1–3, Károli and Heltai cut at
  # sentence breaks.
  class OmagyarTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("omagyar")
    URN = "urn:nabu:omagyar"

    def conformance_adapter = Nabu::Adapters::Omagyar.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "omagyar"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(unit) = documents.find { |d| d.urn == "#{URN}:#{unit}" } || flunk("#{unit} missing")

    def test_discovers_minor_texts_letters_and_bible_books
      assert_equal %W[#{URN}:Cant #{URN}:HB #{URN}:Heltai.Lk #{URN}:Karoli.Bev #{URN}:Karoli.Mk
                      #{URN}:Karoli.Mt #{URN}:Level.1 #{URN}:Level.2 #{URN}:Level.3],
                   conformance_adapter.discover(FIXTURES).map(&:id).sort
    end

    def test_a_minor_text_is_sentences_with_their_locus_and_normalized_form
      d = doc("HB")
      assert_equal "Funeral Sermon and Prayer", d.title
      assert_equal "hu", d.language
      assert_equal 54, d.passages.size
      first = d.passages.first
      assert_equal "#{URN}:HB:1", first.urn
      assert_equal "Latiatuc feleym zumtuchel", first.text, "editor punctuation has no original form"
      assert_equal "látjátok feleim szemetekkel ,", first.annotations["normalized"]
      assert_equal({ "sor" => "1" }, first.annotations["locus"])
      assert_equal({ "versszak" => "1", "sor" => "1" }, doc("Cant").passages.first.annotations["locus"])
      assert_equal({ "not_before" => 1170, "not_after" => 1220, "raw" => "around 1195" }, d.metadata["date"])
      assert_equal "Miscellaneous Minor Texts", d.metadata["collection"]
    end

    def test_a_letter_is_one_passage_dated_and_placed_by_its_origin
      d = doc("Level.2")
      assert_equal 1, d.passages.size
      assert_equal "#{URN}:Level.2:1", d.passages.first.urn
      assert d.passages.first.text.start_with?("En Jo vram tugÿa thekegelmed")
      refute d.passages.first.annotations.key?("normalized"), "the letters carry no normalization"
      meta = d.metadata
      assert_equal "2. VÁRDAY ALADÁR LEVELE VÁRDAY MIKLÓSHOZ", d.title
      assert_equal 2, meta["letter_no"]
      assert_equal "Visegrád", meta["place"]
      assert_equal({ "not_before" => 1479, "not_after" => 1490, "raw" => "[Visegrád. 1479-1490.]" }, meta["date"])
      assert_equal "Hungarian Medieval Letters", meta["collection"]
      assert_equal "Varsány", doc("Level.1").metadata["place"]
      three = doc("Level.3").metadata
      assert_equal({ "not_after" => 1481, "raw" => "[1481 előtt]" }, three["date"])
      refute three.key?("place"), "a bracketed year names no place"
    end

    def test_letter_origin_forms
      adapter = conformance_adapter
      assert_equal [1529, 1529],
                   adapter.send(:letter_date, "Enying, 15[2]9. [július 30.]").values_at("not_before", "not_after")
      assert_equal [1480, 1530], adapter.send(:letter_date, "[1505 körül]").values_at("not_before", "not_after")
      assert_equal [1510, nil], adapter.send(:letter_date, "[1510 után]").values_at("not_before", "not_after")
      assert_equal [1499, 1533],
                   adapter.send(:letter_date, "[1499-XVI. sz. eleje]").values_at("not_before", "not_after")
      assert_nil adapter.send(:letter_date, "MAGYAR NYELVŰ SZÁMADÁSRÉSZLET")
      assert_equal "Jenő", adapter.send(:letter_place, "Jenő. 1493.január 1.")
      token = Nabu::Adapters::OmagyarTsvParser::Token.new(loci: ["30", "", "Erdőd, 1514. február 8."], orig: "x",
                                                          norm: "", interp: "", prefix: "", remark: "",
                                                          lemma: "", morph: "")
      assert_equal ["Erdőd, 1514. február 8.", ""], adapter.send(:letter_columns, token),
                   "letter 30's date sits in the title column"
    end

    def test_a_bible_book_is_verses_cited_chapter_dot_verse
      d = doc("Karoli.Mt")
      assert_equal "Károli, Gáspár: SZENT BIBLIA — Mt", d.title
      assert_equal "Mt", d.metadata["book"]
      assert_equal({ "not_before" => 1590, "not_after" => 1590, "raw" => "1590" }, d.metadata["date"])
      assert_equal %W[#{URN}:Karoli.Mt:1.s1 #{URN}:Karoli.Mt:1.s2 #{URN}:Karoli.Mt:1.1 #{URN}:Karoli.Mt:1.2
                      #{URN}:Karoli.Mt:1.3 #{URN}:Karoli.Mt:1.4], d.passages.map(&:urn)
      verse = d.passages[2]
      assert_equal "IESVS CHRI-@@ſtuſnac , Dá-@@uid és Abra-@@ham fiánac nemzetſégé@@roͤl való koͤ-@@nyw .", verse.text
      assert_equal "Jézus Krisztusnak , Dávid és Ábrahám fiának nemzetségéről való könyv .",
                   verse.annotations["normalized"]
      assert_equal "2r", verse.annotations["page"]
      assert_equal "#{URN}:Heltai.Lk:9.10", doc("Heltai.Lk").passages.first.urn
    end

    def test_fetch_lays_each_tsv_under_lib_and_sigle_and_wraps_failures
      hb = File.read(File.join(FIXTURES, "kisebbek/HB/rmkinput"))
      Nabu::Adapters::Omagyar::TEXTS.each_key do |sigle|
        stub_request(:get, Nabu::Adapters::Omagyar.tsv_url(sigle))
          .to_return(status: 200, body: hb, headers: { "Last-Modified" => "Tue, 10 Sep 2019 12:55:11 GMT" })
      end
      Dir.mktmpdir do |workdir|
        report = Nabu::Adapters::Omagyar.new.fetch(workdir)
        assert File.file?(File.join(workdir, "kisebbek/HB/rmkinput"))
        assert File.file?(File.join(workdir, "bibliak/Karoli/rmkinput"))
        assert_match(/30 of 30 tsv files fetched/, report.notes)
        assert_match(/\A\h{64}\z/, report.sha)
      end
      stub_request(:get, Nabu::Adapters::Omagyar.tsv_url("HB")).to_return(status: 500)
      Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { Nabu::Adapters::Omagyar.new.fetch(workdir) } }
    end

    # Plain-file fetches probe as files, one target per text, each against
    # the FileFetch state of the directory the fetch writes it into.
    def test_probe_declares_one_file_target_per_text
      klass = Nabu::Adapters::Omagyar
      targets = klass.http_probe_targets
      assert_equal :http_zip, klass.remote_probe_strategy
      assert_equal klass::TEXTS.size, targets.size
      hb = targets.find { |target| target.label == "HB/rmkinput" }
      assert_equal klass.tsv_url("HB"), hb.zip_url
      assert_equal "kisebbek/HB", hb.state_subdir
      assert_equal Nabu::FileFetch::STATE_FILE, hb.state_file
    end

    def test_verse_runs_split_headings_by_sentence_and_keep_urns_unique
      tok = lambda { |chapter, verse|
        Nabu::Adapters::OmagyarTsvParser::Token.new(loci: ["1r", chapter, verse], orig: "w", norm: "w", interp: "",
                                                    prefix: "", remark: "", lemma: "", morph: "")
      }
      runs = conformance_adapter.send(:runs, [[tok.call("Mt_1", "-"), true], [tok.call("Mt_1", "-"), true],
                                              [tok.call("Mt_1", "1"), true], [tok.call("Mt_1", "2"), false],
                                              [tok.call("Mt_1", "1"), false]])
      assert_equal %w[1.s1 1.s2 1.1 1.2 1.1-2], runs.map(&:first)
    end
  end
end
