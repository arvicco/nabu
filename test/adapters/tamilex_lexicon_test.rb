# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# TamilexLexicon adapter tests: the TAMILEX lexicon (lemmaindex.csv + the
# worked TEI articles of github.com/UHH-Tamilex/lexicon) as the tam-Latn
# dictionary shelf beside the held `tamilex` editions. Dictionary sources
# skip the passage conformance suite (the oncoj-lexicon precedent); the
# CSV fixture is a line-verbatim trim, the articles whole
# (test/fixtures/tamilex-lexicon/README.md).
class TamilexLexiconTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("tamilex-lexicon")

  def adapter
    Nabu::Adapters::TamilexLexicon.new
  end

  # --- manifest / capabilities ------------------------------------------------

  def test_manifest_quotes_the_zenodo_licence
    manifest = Nabu::Adapters::TamilexLexicon.manifest
    assert_equal "tamilex-lexicon", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "cc-by-4.0"
    assert_includes manifest.license, "10.5281/zenodo.15680637"
    assert_equal "tamilex-lexicon", manifest.parser_family
  end

  def test_content_kind_routes_to_the_dictionary_loader
    assert_equal :dictionary, Nabu::Adapters::TamilexLexicon.content_kind
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_yields_the_one_lemma_index
    refs = adapter.discover(FIXTURES).to_a
    assert_equal 1, refs.size
    assert_equal "tamilex-lexicon:lemmaindex.csv", refs.first.id
    assert_equal %w[k/kāṉal.xml m/maṭalai.xml m/muṟam.xml], refs.first.metadata["articles"]
  end

  def test_rejected_grains_and_malformed_rows_are_censused
    skips = adapter.discovery_skips(FIXTURES)
    notes = skips.notes.join("\n")
    assert_includes notes, "_src/article-template.xml"
    assert_includes notes, "new/example.xml"
    assert_includes notes, "kurīi"
    assert_includes notes, "tūkkaṇaṅ\": no lemma id"
    assert_includes notes, "iḻu[DEDR504]"
    # 2 off-letter articles + 6 bad head rows + 8 orphan forms in the trim.
    assert_equal 16, skips.skipped_by_rule
  end

  # --- parse ------------------------------------------------------------------

  def parsed
    @parsed ||= adapter.parse(adapter.discover(FIXTURES).first)
  end

  def entry(id)
    parsed.entries.find { |candidate| candidate.entry_id == id } || flunk("no entry #{id}")
  end

  def test_one_entry_per_head_row_with_a_lemma_id
    assert_equal "tamilex-lexicon", parsed.slug
    assert_equal "tam-Latn", parsed.language
    assert_equal 20, parsed.size, "26 head rows in the trim, 6 malformed"
  end

  def test_the_lemma_id_is_the_entry_id_and_its_dedr_number_an_annotation
    kanal = entry("kāṉal[DEDR1418]")
    assert_equal "kāṉal", kanal.headword
    assert_equal "seashore grove", kanal.gloss, "the leading note closes with a colon and two spaces"
    assert_equal [1418], kanal.annotations["dedr"]
    assert_equal "DEDR1418", kanal.annotations["reference"]
    assert_equal ["n."], kanal.annotations["grammar"]
    assert_equal Nabu::Normalize.search_form("kāṉal", language: "tam-Latn"), kanal.headword_folded
  end

  def test_forms_attach_by_lemma_id_with_their_grammar
    kanal = entry("kāṉal[DEDR1418]")
    forms = kanal.annotations["forms"]
    assert_equal 10, forms.size
    assert_includes forms, { "form" => "kāṉaliṉ", "grammar" => ["obl."] }
    assert_includes forms, { "form" => "kāṉalōṭ’", "grammar" => ["san.", "soc."] }
    assert_includes kanal.body, "forms: kāṉal (n.) · kāṉaliṉ (obl.)"
  end

  def test_homographs_and_multi_number_references
    assert_equal 2, entry("amai[DEDR162]2").annotations["homograph"]
    assert_equal "fitness, beauty", entry("amai[DEDR162]2").gloss
    assert_equal [3887, 4207], entry("paṉṉu[DEDR3887/4207]").annotations["dedr"]
    assert_equal "PNind.505-c1", entry("maṭalai[PNind.505-c1]").annotations["reference"]
    assert_nil entry("maṭalai[PNind.505-c1]").annotations["dedr"]
    assert_equal 2, entry("nākam2").annotations["homograph"]
    refute entry("tūṇ[DEDR]").annotations.key?("dedr"), "an unnumbered DEDR tag claims no number"
  end

  def test_a_form_row_carrying_a_gloss_keeps_it
    forms = entry("paṉṉu[DEDR3887/4207]").annotations["forms"]
    assert_includes forms, { "form" => "paṉṉal", "grammar" => ["v.n."], "gloss" => "toused cotton" }
  end

  def test_sanskrit_and_prakrit_loans_become_donor_reflexes
    vayiram = entry("vayiram")
    assert_equal "club", vayiram.gloss
    assert_equal true, vayiram.annotations["sanskrit"]
    assert_equal({ "from" => "Skt.", "form" => "vajra-" }, vayiram.annotations["loan"])
    reflex = vayiram.reflexes.first
    assert_equal ["san", "vajra-", "borrowed", true], [reflex.language, reflex.word, reflex.relation, reflex.borrowed]
    assert_equal Nabu::Normalize.search_form("vajra", language: "san"), reflex.word_folded

    assert_equal "elephant", entry("nākam2").gloss
    cunnam = entry("cuṇṇam")
    assert_equal "pra", cunnam.reflexes.first.language
    refute cunnam.annotations.key?("sanskrit")
    assert_empty entry("tūṇ[DEDR]").reflexes, "a Sanskrit word cited inside a note is no loan claim"
  end

  def test_the_article_merges_into_its_entry
    muram = entry("muṟam[DEDR5005]")
    assert_equal "winnow", muram.gloss, "the lemma index's gloss stays the short gloss"
    assert_equal "m/muṟam.xml", muram.annotations["article"]
    assert_equal "Eva Wilden", muram.annotations["editor"]
    assert_equal ["noun"], muram.annotations["article_grammar"]
    assert_includes muram.body, "sense 1: [type of?] winnowing fan"
    assert_includes muram.body, "elephant with ears [like] winnowing fans"
    assert_includes muram.body, "[urn:nabu:tamilex:NA376]", "an attestation names the held edition"
    assert_includes muram.body, "NA 376, line 1", "an empty abbreviation pointer reads as its key"
    assert_includes muram.body, "Tamil Lexicon (University of Madras)"
  end

  def test_uncertain_senses_and_nikantu_meanings_render
    kanal = entry("kāṉal[DEDR1418]")
    assert_includes kanal.body, "sense 3 (uncertain): fragrance · maṇam"
    assert_includes kanal.body, "nikantu-meanings: kāṉal · Tivākaram 5.50: kaḻi"
    assert_includes kanal.body, "[urn:nabu:tamilex:KT294]"
    assert_includes kanal.body, "Tivākaram 11.90: katir oḷi, kaṭal cārpiṉ cōlai, malaic cārpiṉ cōlai"
  end

  def test_abutting_elements_never_run_together
    muram = entry("muṟam[DEDR5005]")
    assert_includes muram.body, "lexicon: 1972 [1779] Tamil and English Dictionary (Fabricius) p. 814"
    assert_includes muram.body, "p. 1179 p. 1483 p. 1661"
    kanal = entry("kāṉal[DEDR1418]")
    assert_includes kanal.body, "ao longe. This entry preshadows"
    assert_includes kanal.body, "kāviṉum not convincing in context"
    assert_includes kanal.body, "something like reflection of the sun that appears from far away like water, which"
  end

  def test_headless_entries_keep_an_honest_body
    entry_a = entry("a-[DEDR1]")
    assert_equal "a-", entry_a.headword
    assert_equal "that- ()", entry_a.gloss
    assert_equal %w[dem.pron. proc.], entry_a.annotations["grammar"]
  end

  # --- fetch (local git only, no network) -------------------------------------

  def test_fetch_takes_the_lemma_index_and_the_articles_only
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_repo(upstream)
      workdir = File.join(root, "canonical")
      lexicon = adapter
      lexicon.define_singleton_method(:repo_url) { upstream }
      report = lexicon.fetch(workdir)
      assert File.file?(File.join(workdir, "lemmaindex.csv"))
      assert File.file?(File.join(workdir, "m", "muṟam.xml"))
      refute File.exist?(File.join(workdir, "wordindex.db")), "the generated word indexes stay out"
      refute File.exist?(File.join(workdir, "articles.html"))
      head = Nabu::Shell.run("git", "-C", upstream, "rev-parse", "HEAD").strip
      assert_equal head, report.sha
    end
  end

  private

  def make_repo(dir)
    run = ->(*argv) { Nabu::Shell.run("git", "-C", dir, *argv) }
    Nabu::Shell.run("git", "init", "--quiet", dir)
    run.call("config", "user.email", "test@example.invalid")
    run.call("config", "user.name", "Test")
    FileUtils.cp_r("#{FIXTURES}/.", dir)
    File.write(File.join(dir, "wordindex.db"), "SQLite format 3\u0000")
    File.write(File.join(dir, "articles.html"), "<html/>\n")
    run.call("add", ".")
    run.call("commit", "--quiet", "-m", "lexicon")
  end
end
