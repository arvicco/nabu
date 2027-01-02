# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "csv"

# The counted copy of a shared sentence, chosen among the copies a
# published table may carry (DataBuild::PublishedCopies). The library
# counts John 1.1 once, under the PROIEL copy (the origin treebank); the
# published tables screen PROIEL out (non-commercial here), so under the
# library's rule the sentence vanished from them although open copies are
# held. For the published slice the open copy of the highest-ranked
# publishable source (ud's conversion) counts instead; GLAUx's copy stays
# discounted, now in favour of ud's. The rig is the same-sentence one:
# real catalogue rows, the real Indexer building passage_lemmas into an
# on-disk fulltext file, the real link and rollup builders.
class PublishedCopiesTest < Minitest::Test
  include StoreTestDB

  PRECEDENCE = %w[proiel ud glaux].freeze
  VERSE = "Ἐν ἀρχῇ ἦν ὁ λόγος, καὶ ὁ λόγος ἦν πρὸς τὸν θεόν."
  # The nine distinct lemmas of the verse, as passage_lemmas folds them.
  LEMMAS = 9

  def setup
    @dir = Dir.mktmpdir("nabu-published-copies")
    @fulltext_path = File.join(@dir, "fulltext.sqlite3")
    @catalog = store_test_db
    @proiel = source("proiel", "nc")
    @ud = source("ud", "open")
    @glaux = source("glaux", "attribution")
    @copies = [
      passage(document(@proiel, "urn:nabu:proiel:greek-nt"), 1, VERSE, id: 18_375),
      passage(document(@ud, "urn:nabu:ud:greek-proiel:grc_proiel-ud-train"), 1,
              "ἐν ἀρχῇ ἦν ὁ λόγος καὶ ὁ λόγος ἦν πρὸς τὸν θεόν", id: 18_375),
      passage(document(@glaux, "urn:nabu:glaux:0031-004"), 1, VERSE.delete(","), tier: "gold", id: 520_400)
    ]
    index!
    Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path, precedence: PRECEDENCE)
    @fulltext = Nabu::Store.connect_fulltext(@fulltext_path, readonly: true)
  end

  def teardown
    @fulltext&.disconnect
    @catalog.disconnect
    FileUtils.rm_rf(@dir)
  end

  def source(slug, license_class)
    Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: license_class)
  end

  def document(source, urn)
    Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "grc",
                                 content_sha256: "x", revision: 1, metadata_json: "{}")
  end

  def passage(doc, sequence, text, tier: nil, id: sequence)
    words = text.split.map { |word| word.gsub(/\p{P}/, "") }
    annotations = { "tokens" => words.map { |word| { "lemma" => word, "form" => word } } }
    annotations["lemma_tier"] = tier if tier
    Nabu::Store::Passage.create(
      document_id: doc.id, urn: "#{doc.urn}:#{id}", sequence: sequence, language: "grc",
      text: text, text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
      annotations_json: JSON.generate(annotations), content_sha_raw: "x", revision: 1
    )
  end

  def index!
    fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext, lemma_tiers: { "glaux" => "silver" })
  ensure
    fulltext&.disconnect
  end

  def restoration
    Nabu::DataBuild::PublishedCopies.restoration(catalog: @catalog, fulltext: -> { @fulltext },
                                                 precedence: PRECEDENCE)
  end

  def test_the_highest_ranked_publishable_copy_is_restored
    links = @catalog[:same_sentence_links].to_hash(:passage_id, :counted)
    assert_equal [true, false, false], @copies.map { |copy| links[copy.id] }, "the library counts proiel's copy"

    result = restoration
    assert_equal 1, result.passages, "ud's copy only — glaux's stays discounted in favour of ud's"
    assert_equal LEMMAS, result.cells.size
    assert(result.cells.keys.all? { |key| key[4] == "ud" && key[5] == "open" && key[0] == "grc" })
    assert(result.cells.values.all? { |counts| counts == [1, 1] })
    assert_equal({ "grc" => LEMMAS }, result.occurrences_by_language)
  end

  # Herodotus 1.170 in proiel and in both of ud's Greek treebanks: ud
  # holds one text twice, so the published ranking restores ONE ud copy,
  # never both.
  def test_one_text_in_two_treebanks_of_one_source_is_restored_once
    text = "Ἴωνες μέν νυν οὐκ ἐπείθοντο."
    passage(document(@proiel, "urn:nabu:proiel:hdt"), 1, text, id: 64_893)
    copies = [passage(document(@ud, "urn:nabu:ud:ancient-greek-perseus:grc_perseus-ud-train"), 1, text,
                      id: "tlg0016.tlg001.perseus-grc1.1.tb.xml@525"),
              passage(Nabu::Store::Document.first(urn: "urn:nabu:ud:greek-proiel:grc_proiel-ud-train"), 2,
                      text.delete("."), id: 64_893)]
    @fulltext.disconnect
    index!
    Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path, precedence: PRECEDENCE)
    @fulltext = Nabu::Store.connect_fulltext(@fulltext_path, readonly: true)

    counted = @catalog[:same_sentence_links].where(counted: true).select_map(:passage_id)
    assert_empty copies.map(&:id) & counted, "the library counts Herodotus 1.170 under proiel's copy alone"
    assert_equal 2, restoration.passages,
                 "the published slice restores John 1.1 and ONE ud copy of Herodotus 1.170"
  end

  def test_no_restoration_where_the_primary_copy_is_publishable
    @proiel.update(license_class: "open")
    assert_predicate restoration, :empty?
  end

  def test_the_lemma_table_publishes_the_restored_copy
    Dir.mktmpdir do |dir|
      result = Nabu::DataBuild::LemmaFrequenciesBuilder.new(registry: {}, fulltext: @fulltext)
                                                       .build(catalog: @catalog, out_dir: dir)
      rows = CSV.read(File.join(dir, "lemma-frequencies.csv"), headers: true)
      logos = rows.select { |row| row["Lemma"] == "λογοσ" }
      assert_equal [%w[ud 1 1]], logos.map { |row| row.values_at("Source", "Occurrences", "Documents") },
                   "the sentence publishes once, from the open copy; never from proiel or a second time from glaux"
      assert_equal({ "grc" => LEMMAS }, result.evaluation["same_sentence_occurrences_restored"])
      assert_equal({ "grc" => LEMMAS }, result.evaluation["same_sentence_occurrences_not_counted"],
                   "glaux's copy is still left out")
      assert_match(/highest-ranked copy it may publish/i, result.notes)
    end
  end

  def test_the_reflex_table_counts_the_restored_copy
    wikt = source("wiktionary-recon", "attribution")
    dictionary = @catalog[:dictionaries].insert(slug: "wikt-grc", title: "t", language: "grc", source_id: wikt.id)
    entry = @catalog[:dictionary_entries].insert(dictionary_id: dictionary, urn: "urn:nabu:dict:wikt-grc:logos",
                                                 entry_id: "logos", key_raw: "λόγος", headword: "λόγος",
                                                 headword_folded: "λογοσ", body: "λόγος", content_sha256: "x")
    @catalog[:dictionary_reflexes].insert(dictionary_entry_id: entry, seq: 1, lang_code: "grc", language: "grc",
                                          word: "λόγος", word_folded: "λογοσ")
    Dir.mktmpdir do |dir|
      result = Nabu::DataBuild::ReflexChainsBuilder.new(registry: {}, fulltext: @fulltext)
                                                   .build(catalog: @catalog, out_dir: dir)
      rows = CSV.parse(Zlib::GzipReader.open(File.join(dir, "reflex-chains.csv.gz"), &:read), headers: true)
      assert_equal "1", rows.first["Attested"], "the restored open copy attests the reflex"
      assert_equal({ "grc" => LEMMAS }, result.evaluation["same_sentence_occurrences_restored"])
    end
  end
end
