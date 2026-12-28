# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# `nabu lemma FORM` and `nabu language CODE --curve` / `language --mixing`
# (P121-2): the lemma attestation desks. An on-disk catalog + fulltext pair
# (the real Indexer builds passage_lemmas; Store::LemmaRollup builds the
# rollups the desks read), then the rendered output. The desk law is pinned
# from both sides: the commands answer from the rollups, and an absent or
# unbuilt rollup is an honest hint naming the refresh, never a scan.
class LemmaCommandTest < Minitest::Test
  # -- nabu lemma ---------------------------------------------------------------

  def test_lemma_profile_renders_span_curve_sparklines_sources_and_dictionary
    with_rollup_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[lemma hostis --lang lat]) }
      assert_nil status
      assert_match(/lemma hostis \[lat\] — first attested 2nd c\. BCE \(artifact\) · last 2nd c\. CE \(composition\)/,
                   out)
      assert_match(%r{2nd c\. BCE\s+2 / 1\s+—}, out, "gold attestations / documents per century")
      assert_match(%r{1st c\. BCE\s+—\s+1 / 1}, out, "silver kept in its own column")
      assert_match(%r{undated\s+1 / 1\s+—}, out, "undated attestations close the table")
      assert_match(/^  gold   █··▅  \(2nd c\. BCE → 2nd c\. CE, one cell per century\)/, out,
                   "gold sparkline on the shared scale; century 0 never gets a cell")
      assert_match(/^  silver ·▅··  /, out)
      assert_match(/top sources: proiel 4 gold · silvery 1 silver/, out)
      assert_match(/lewis-short: hostis — enemy/, out, "the dictionary hop")
      assert_match(/lemma: 5 attestations · 3 dated centuries \(\d/, out, "summary with elapsed")
    end
  end

  # The relative frequency: per century and per stage, the attestations
  # per million lemmatized words with the denominators beside them, and
  # the basis stated (what a word is, which words are dated). The BCE
  # text is staged lat:cla; its gold words are hostis ×2 + et.
  def test_lemma_profile_prints_rates_per_million_with_their_denominators
    with_rollup_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[lemma hostis --lang lat]) }
      assert_nil status
      assert_match(%r{century\s+gold tok/docs\s+silver tok/docs\s+per million gold · silver · all\s+words gold}, out,
                   "the counts are the running words the rates divide")
      assert_match(%r{2nd c\. BCE\s+2 / 1\s+—\s+666,666\.7 · — · 666,666\.7\s+3 / 0$}, out)
      assert_match(%r{1st c\. BCE\s+—\s+1 / 1\s+— · 1,000,000\.0 · 1,000,000\.0\s+0 / 1$}, out)
      assert_match(%r{2nd c\. CE\s+1 / 1\s+—\s+1,000,000\.0 · — · 1,000,000\.0\s+1 / 0$}, out)
      assert_match(%r{undated\s+1 / 1\s+—\s+333,333\.3 · — · 333,333\.3\s+3 / 0$}, out,
                   "the undated row: the undated text + the mixed document's two et")
      assert_match(/by stage \(the attesting document's lect stage/, out)
      assert_match(%r{lat:cla\s+2\s+—\s+666,666\.7 · — · 666,666\.7\s+3 / 0$}, out)
      assert_match(%r{unstaged\s+2\s+1\s+500,000\.0 · 1,000,000\.0 · 600,000\.0\s+4 / 1$}, out)
      assert_match(/stage\s+gold tok\s+silver tok/, out)
      assert_match(/per million = the lemma's tokens ÷ the running words × 1,000,000/, out)
      assert_match(/every token counts, a lemma repeated inside a passage each time; punctuation is not a word/,
                   out)
      assert_match(/57\.1% gold · 100\.0% silver of the lemmatized words sit in dated documents/, out)
    end
  end

  # A rollup built off a lemma index without the token counts keeps the
  # passage unit and says so — the header is the same, the footnote names
  # what is counted and how the running words arrive.
  def test_lemma_profile_states_the_passage_unit_while_the_token_counts_are_missing
    with_rollup_corpus do |config|
      db = Nabu::Store.connect(config.catalog_path)
      db[:lemma_rollup].update(tokens: nil)
      db[:lemma_denominators].update(tokens: nil)
      db.disconnect
      out, _err, status = with_config(config) { run_cli(%w[lemma hostis --lang lat]) }
      assert_nil status
      assert_match(%r{century\s+gold att/docs\s+silver att/docs\s+per million gold · silver · all}, out)
      assert_match(/per million = passage attestations ÷ lemmatized words × 1,000,000/, out)
      assert_match(/a lemma repeated inside a passage counts once/, out)
      assert_match(/the token counts arrive with the next full rebuild of the lemma index/, out)
    end
  end

  def test_lemma_profile_names_the_refresh_when_the_denominators_are_unbuilt
    with_rollup_corpus do |config|
      db = Nabu::Store.connect(config.catalog_path)
      db[:lemma_denominators].delete
      db.disconnect
      out, _err, status = with_config(config) { run_cli(%w[lemma hostis --lang lat]) }
      assert_nil status
      assert_match(/per million: the denominators are not built yet — run `bundle exec rake builders:refresh`/, out)
      assert_match(%r{2nd c\. BCE\s+2 / 1\s+—$}, out, "the counts stand alone")
    end
  end

  # --earliest N: the N earliest attesting passages, the curve's own
  # century order (300–30 BCE buckets as 2nd c. BCE, the silver stone of
  # 100–1 BCE as 1st c. BCE), each with its date and basis; the undated
  # attestation is counted and the silver one cautioned.
  def test_lemma_earliest_prints_the_oldest_passages_with_date_and_basis
    with_rollup_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[lemma hostis --lang lat --earliest 3]) }
      assert_nil status
      assert_match(/lemma hostis \[lat\] — first attested 2nd c\. BCE \(artifact\)/, out)
      assert_match(/earliest 3 attesting passages, oldest first:/, out)
      urns = out.lines.grep(/^  urn:/).map { |line| line.split.first }
      assert_equal %w[urn:t:bce:1 urn:t:bce:2 urn:s:stone:1], urns
      assert_match(/^  urn:t:bce:1 \[lat\]  300–30 BCE \(artifact\)  hostis → hostis/, out)
      assert_match(/^  urn:s:stone:1 \[lat\] \[silver\]  100–1 BCE \(artifact\)/, out)
      assert_match(/1 attesting passage sits in undated documents and sorts after every dated one/, out)
      assert_match(/caution: 1 of 3 rest on automatic \(silver\) lemmatization/, out)
      refute_match(/one cell per century/, out, "--earliest replaces the curve")
    end
  end

  def test_lemma_earliest_wants_a_positive_count
    with_rollup_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[lemma hostis --earliest 0]) }
      assert_equal 1, status
      assert_match(/--earliest takes a positive count/, err)
    end
  end

  def test_lemma_language_alias_and_unattested_form
    with_rollup_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[lemma nusquam --language lat]) }
      assert_nil status
      assert_match(/lemma nusquam \[lat\]: not attested in the lemma rollup/, out)
    end
  end

  def test_lemma_on_an_unbuilt_rollup_is_an_honest_hint
    with_rollup_corpus(build: false) do |config|
      _out, err, status = with_config(config) { run_cli(%w[lemma hostis --lang lat]) }
      assert_equal 1, status
      assert_match(/lemma: the rollup is not built yet — run `bundle exec rake builders:refresh`/, err)
    end
  end

  def test_lemma_on_a_pre_migration_catalog_names_the_rebuild
    with_rollup_corpus(build: false) do |config|
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store::LemmaRollup::TABLES.each { |table| db.drop_table(table) }
      db.disconnect
      _out, err, status = with_config(config) { run_cli(%w[lemma hostis]) }
      assert_equal 1, status
      assert_match(/predates the lemma rollups \(migration 038\)/, err)
    end
  end

  # The standalone silver projection moves passage_lemmas rows — the
  # rollup re-derives in the same command.
  def test_lemma_enrich_index_only_refreshes_the_rollup
    with_rollup_corpus do |config|
      shelf = Nabu::LemmaShelf.new(dir: Nabu::LemmaShelf.dir(config))
      shelf.append_batch!(language: "lat", records: [
                            Nabu::LemmaShelf::Record.new(
                              urn: "urn:t:plain:1", language: "lat", source: "proiel",
                              model: "stanza", model_version: "1.14.0", package: "la:ittb",
                              tokens: [%w[hostes hostis NOUN]],
                              generated_at: "2026-10-12T00:00:00Z"
                            )
                          ])
      out, _err, status = with_config(config) { run_cli(%w[lemma-enrich lat --index-only]) }
      assert_nil status
      assert_match(/lemma rollup re-derived: \d+ rows/, out)
      db = Nabu::Store.connect(config.catalog_path)
      silver = db[:lemma_rollup].where(lemma: "hostis", grade: "silver").sum(:occurrences)
      db.disconnect
      assert_equal 2, silver, "the shelf projection lands as a silver attestation"
    end
  end

  # A shelf holding another lane beside the named one: the projection is
  # scoped to the named lane (its own cache file, the other lane's records
  # untouched) and the rollup re-derives only for the sources the lane names.
  def test_lemma_enrich_index_only_scopes_to_the_named_lane_when_the_shelf_holds_others
    with_rollup_corpus do |config|
      shelf = Nabu::LemmaShelf.new(dir: Nabu::LemmaShelf.dir(config))
      shelf.append_batch!(language: "lat", records: [
                            Nabu::LemmaShelf::Record.new(
                              urn: "urn:t:plain:1", language: "lat", source: "proiel",
                              model: "stanza", model_version: "1.14.0", package: "la:ittb",
                              tokens: [%w[hostes hostis NOUN]], generated_at: "2026-10-12T00:00:00Z"
                            )
                          ])
      shelf.append_batch!(language: "syc", records: [
                            Nabu::LemmaShelf::Record.new(
                              urn: "urn:nabu:peshitta:am:4.5", language: "syc", source: "peshitta",
                              model: "sedra", model_version: "5.0", package: "syc:consonantal-exact-all",
                              tokens: [%w[ܡܢ ܡܢ X]], generated_at: "2026-12-24T00:00:00Z",
                              license_class: "nc"
                            )
                          ])
      out, _err, status = with_config(config) { run_cli(%w[lemma-enrich lat --index-only]) }
      assert_nil status
      assert_match(/lemma rollup re-derived for 1 source\(s\) \(proiel\): \d+ lemma rows/, out)
      assert_match(/indexed 1 passages/, out, "the syc lane's record is not part of the pass")
      cache = File.join(config.local_dir, "cache", "silver-lemmas-lat.sqlite3")
      assert_path_exists cache, "the scoped pass keeps its own cache file"
      db = Nabu::Store.connect(config.catalog_path)
      silver = db[:lemma_rollup].where(lemma: "hostis", grade: "silver").sum(:occurrences)
      db.disconnect
      assert_equal 2, silver
    end
  end

  # On a lemma table built before the asserting-source column (the live
  # file until the full rebuild) a licensed lane projects nothing, and the
  # command says why, that the rows already there stay, and what to re-run.
  def test_lemma_enrich_index_only_on_an_old_shape_table_names_the_rebuild_and_keeps_the_rows
    with_rollup_corpus do |config|
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      OldLemmaShape.downgrade!(fulltext)
      before = fulltext[Nabu::Store::Indexer::LEMMA_TABLE].count
      fulltext.disconnect
      shelf = Nabu::LemmaShelf.new(dir: Nabu::LemmaShelf.dir(config))
      shelf.append_batch!(language: "lat", records: [
                            Nabu::LemmaShelf::Record.new(
                              urn: "urn:t:plain:1", language: "lat", source: "proiel",
                              model: "sedra", model_version: "5.0", package: "lat:test",
                              tokens: [%w[hostes hostis NOUN]], generated_at: "2026-12-24T00:00:00Z",
                              license_class: "nc"
                            )
                          ])
      out, _err, status = with_config(config) { run_cli(%w[lemma-enrich lat --index-only]) }
      assert_nil status
      assert_match(/1 licensed with no source to name/, out)
      assert_match(/predates the asserting-source column.*rows already projected are kept/m, out)
      assert_match(/re-run `nabu lemma-enrich lat --index-only` after the full rebuild/, out)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      assert_equal before, fulltext[Nabu::Store::Indexer::LEMMA_TABLE].count
      fulltext.disconnect
    end
  end

  def test_lemma_enrich_index_only_refuses_a_lane_the_shelf_lacks
    with_rollup_corpus do |config|
      shelf = Nabu::LemmaShelf.new(dir: Nabu::LemmaShelf.dir(config))
      shelf.append_batch!(language: "lat", records: [
                            Nabu::LemmaShelf::Record.new(
                              urn: "urn:t:plain:1", language: "lat", source: "proiel",
                              model: "stanza", model_version: "1.14.0", package: "la:ittb",
                              tokens: [%w[hostes hostis NOUN]], generated_at: "2026-10-12T00:00:00Z"
                            )
                          ])
      _out, err, status = with_config(config) { run_cli(%w[lemma-enrich syc --index-only]) }
      assert_equal 1, status
      assert_match(/holds no syc lane/, err)
    end
  end

  # An author's life span dates its century as the author's lifetime on the
  # lemma card and the language curve, never as composition.
  def test_a_lifetime_basis_reads_as_the_authors_lifetime
    with_rollup_corpus(ce_class: "lifetime") do |config|
      out, = with_config(config) { run_cli(%w[lemma hostis --lang lat]) }
      assert_match(/last 2nd c\. CE \(author's lifetime\)/, out)
      out, = with_config(config) { run_cli(%w[lang lat --curve]) }
      assert_match(/2nd c\. CE\s+1 docs ·\s+1 passages  █+  \(author's lifetime\)/, out)
    end
  end

  # -- nabu language --curve / --mixing --------------------------------------------

  def test_lang_curve_draws_documents_and_passages_per_century
    with_rollup_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[lang lat --curve]) }
      assert_nil status, "`lang` resolves to the language command"
      assert_match(/lat — documents and passages per century/, out)
      assert_match(/2nd c\. BCE\s+1 docs ·\s+2 passages  █+  \(artifact\)/, out)
      assert_match(/2nd c\. CE\s+1 docs ·\s+1 passages  █+  \(composition\)/, out)
      assert_match(/undated\s+3 docs ·\s+4 passages  █+$/, out)
      assert_match(/curve: 6 docs · 8 passages over 3 dated centuries \(\d/, out)
    end
  end

  def test_lang_mixing_is_the_multilingualism_census
    with_rollup_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[lang --mixing]) }
      assert_nil status
      assert_match(/language mixing — 6 documents by passage-language inventory size/, out)
      assert_match(/1 language\s+5 docs \(83\.3%\)/, out)
      assert_match(/2 languages\s+1 docs \(16\.7%\)/, out)
      assert_match(/top mixed inventories:\n  grc,lat\s+1 docs/, out)
      assert_match(%r{proiel\s+1 mixed · 0 block / 1 interleaved · 3 switches}, out)
      assert_match(/mixing: 1 mixed of 6 documents \(16\.7%\) \(\d/, out)
    end
  end

  def test_lang_curve_on_an_unbuilt_rollup_is_an_honest_hint
    with_rollup_corpus(build: false) do |config|
      _out, err, status = with_config(config) { run_cli(%w[language lat --curve]) }
      assert_equal 1, status
      assert_match(/language --curve: the rollup is not built yet — run `bundle exec rake builders:refresh`/, err)
    end
  end

  private

  # The store test's dated corpus, plus a plain undated Latin passage with
  # no lemmas (the silver projection's target) and a Lewis-Short entry.
  def with_rollup_corpus(build: true, ce_class: "composition")
    Dir.mktmpdir("nabu-lemma-desk") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      seed(db, ce_class: ce_class)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext, lemma_tiers: { "silvery" => "silver" })
      fulltext.disconnect
      Nabu::Store::LemmaRollup.rebuild!(catalog: db, fulltext_path: config.fulltext_path) if build
      db.disconnect
      yield config
    end
  end

  def seed(db, ce_class: "composition")
    gold = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
    silver = Nabu::Store::Source.create(slug: "silvery", name: "S", adapter_class: "X", license_class: "open")
    bce = document(gold, "urn:t:bce")
    axis(db, bce, -300, -30)
    db[:document_facets].insert(document_id: bce.id, facet: "lect", value: "lat:cla", raw: "test")
    passage(bce, 1, %w[hostis et])
    passage(bce, 2, %w[hostis])
    ce = document(gold, "urn:t:ce")
    axis(db, ce, 101, 200, date_class: ce_class)
    passage(ce, 1, %w[hostis])
    passage(document(gold, "urn:t:undated"), 1, %w[hostis])
    stone = document(silver, "urn:s:stone")
    axis(db, stone, -100, -1)
    passage(stone, 1, %w[hostis])
    mixed = document(gold, "urn:t:mixed")
    passage(mixed, 1, %w[et])
    passage(mixed, 2, %w[καί], language: "grc")
    passage(mixed, 3, %w[et])
    passage(mixed, 4, %w[καί], language: "grc")
    passage(document(gold, "urn:t:plain"), 1, [])
    dict = db[:dictionaries].insert(source_id: gold.id, slug: "lewis-short", title: "LS", language: "lat")
    db[:dictionary_entries].insert(dictionary_id: dict, urn: "urn:nabu:lewis-short:hostis", entry_id: "hostis",
                                   key_raw: "hostis", headword: "hostis", headword_folded: "hostis",
                                   gloss: "enemy", body: "b", content_sha256: "x")
  end

  def document(source, urn)
    Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "lat",
                                 content_sha256: "x", revision: 1)
  end

  def passage(doc, sequence, lemmas, language: "lat")
    tokens = lemmas.map { |lemma| { "lemma" => lemma, "form" => lemma } }
    text = lemmas.empty? ? "hostes" : lemmas.join(" ")
    Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence,
                                language: language, text: text, text_normalized: text,
                                annotations_json: lemmas.empty? ? "{}" : JSON.generate({ "tokens" => tokens }),
                                content_sha_raw: "x", revision: 1)
  end

  def axis(db, doc, not_before, not_after, date_class: nil)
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
