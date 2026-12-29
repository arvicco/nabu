# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "json"

# `nabu entity NAME` and `nabu show --entities`: the readers of the inline
# "entities" passage annotation. An on-disk catalog seeded with the live
# record shapes (Perseus EpiDoc: type/text/key; Coptic Scriptorium:
# type/text/identity), Store::EntityIndex built over it, then the rendered
# output. The desk law is pinned from both sides: the desk answers from
# the index, and an absent or unbuilt index is an honest hint, never a scan.
class EntityCommandTest < Minitest::Test
  HERODOTUS = "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2"

  # -- nabu entity -------------------------------------------------------------

  def test_entity_lists_matched_names_and_their_passages
    with_entity_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[entity κροισ]) }
      assert_nil status
      assert_match(/entity "κροισ": 2 names · 2 passages/, out)
      assert_match(/person\s+Κροῖσος\s+perseus-greek\s+1 passage/, out)
      assert_match(/#{Regexp.escape(HERODOTUS)}:1\s+person Κροῖσος/, out)
      assert_match(/Κροῖσος ἦν Λυδὸς μὲν γένος/, out, "the passage text rides under its urn")
      refute_match(/:2\b/, out, "the Sardis passage does not match")
    end
  end

  def test_entity_type_filter_and_key_lookup
    with_entity_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[entity κροισ --type place]) }
      assert_nil status
      assert_match(/entity "κροισ" \[place\]: no names match/, out)

      key_out, = with_config(config) { run_cli(%w[entity tgn,7002011]) }
      assert_match(/place\s+Σάρδις\s+\[key tgn,7002011 · subtype city\]\s+perseus-greek/, key_out)
    end
  end

  # A name no edition marks is not a name absent from the library: most
  # Greek and Latin editions mark no names at all (the Perseus Greek
  # Herodotus among them), so the empty answer says so and hands over the
  # plain-text search that does find the word.
  def test_no_match_says_most_editions_mark_no_names_and_points_to_search
    with_entity_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[entity Ἀλυάττης]) }
      assert_nil status
      assert_match(/entity "Ἀλυάττης": no names match/, out)
      assert_match(/most Greek and Latin editions mark no names/, out)
      assert_match(/nabu search Ἀλυάττης/, out, "the plain-text search, ready to paste")
    end
  end

  # The help must not promise what the held editions cannot deliver: it
  # states which editions mark names, how the lemma and form lanes reach
  # the rest, and what the answer cannot cover.
  def test_help_states_the_three_lanes_and_their_limits
    out, = run_cli(%w[help entity])
    assert_match(/most Greek and Latin editions mark no names/, out)
    assert_match(/Herodotus/, out, "the commonest case is named")
    assert_match(/LEMMA/, out)
    assert_match(/LISTED forms/, out)
    assert_match(/cannot cover/, out)
    assert_match(/--also croesus/, out, "another language is its own name, unioned on request")
  end

  # Scenario: every passage that names Croesus. The Greek Herodotus marks
  # no names and carries no lemma layer; it is found by the forms the
  # lemmatized Herodotus attests, and the answer counts exactly.
  def test_a_greek_name_answers_by_marked_lemma_and_form_with_an_exact_count
    with_entity_corpus(fulltext: true) do |config|
      out, _err, status = with_config(config) { run_cli(%w[entity Κροῖσος]) }
      assert_nil status
      refute_match(/no names match/, out)
      assert_match(/entity "Κροῖσος": 6 passages name it \(exact count, 2 documents\)/, out)
      # The marked lane reads every listed form, so the Κροίσου an edition
      # marks (passage 3) is found though it is no substring of κροισος;
      # the seed's unfolded text_normalized keeps 1 and 3 out of the form lane.
      assert_match(/marked by an edition\s+2 passages/, out)
      assert_match(/#{Regexp.escape(HERODOTUS)}:3\s+\[marked\]/, out)
      assert_match(/by lemma\s+3 passages in 1 lemmatized source, any form/, out)
      assert_match(/by listed form\s+4 passages/, out)
      assert_match(/forms searched \(\d+\):.*κροισε/, out, "the vocative the lemma layer attests is listed")
      assert_match(/cannot cover: an unlemmatized text using a form no lemma layer attests/, out)
      assert_match(/#{Regexp.escape(HERODOTUS)}:6\s+\[form\]/, out,
                   "the unmarked genitive of the unlemmatized edition, by an attested form")
      assert_match(/#{Regexp.escape(HERODOTUS)}:1\s+\[marked\]/, out)
      assert_match(/urn:nabu:glaux:0016-001:2\s+\[lemma · form\]/, out)
      assert_match(/\d\s+perseus-greek\s+#{Regexp.escape(HERODOTUS)}/, out, "the document tally names the edition")
    end
  end

  # With the copies folded, the table lists each text once under the
  # edition a reader cites — the Perseus Herodotus, though its passages
  # are the copies and GLAUx's the counted ones — and says so in its
  # heading; the counted-once line and the exact total stay.
  def test_folded_copies_list_each_text_once_under_the_edition_to_cite
    with_entity_corpus(fulltext: true, copies: true) do |config|
      out, _err, status = with_config(config) { run_cli(%w[entity Κροῖσος]) }
      assert_nil status
      assert_match(/6 passages name it \(exact count, 2 documents\)/, out)
      assert_match(/counted once: 3 passages in 1 document — 3 passages that copy a text held elsewhere/, out)
      assert_match(/^texts \(1 of 1, each once under the edition to cite, by that edition's passages\):$/, out)
      assert_match(/^\s+3\s+perseus-greek\s+#{Regexp.escape(HERODOTUS)}\s.*\(also in 1 other document\)$/, out)
      refute_match(/^\s+\d+\s+glaux\s+urn:nabu:glaux/, out, "GLAUx holds the same text: no row of its own")
    end
  end

  def test_also_unions_the_name_in_another_language
    with_entity_corpus(fulltext: true) do |config|
      out, _err, status = with_config(config) { run_cli(%w[entity Κροῖσος --also croesus]) }
      assert_nil status
      assert_match(/entity "Κροῖσος" \+ "croesus": 7 passages name it \(exact count, 3 documents\)/, out)
      assert_match(/urn:nabu:english:1\s+\[form\]/, out)
    end
  end

  def test_type_and_keys_stay_on_the_marked_names_with_a_fulltext_present
    with_entity_corpus(fulltext: true) do |config|
      out, = with_config(config) { run_cli(%w[entity κροισ --type place]) }
      assert_match(/entity "κροισ" \[place\]: no names match/, out)
      key_out, = with_config(config) { run_cli(%w[entity tgn,7002011]) }
      assert_match(/place\s+Σάρδις/, key_out)
    end
  end

  def test_entity_identity_shows_beside_the_surface
    with_entity_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["entity", "macarius of egypt"]) }
      assert_nil status
      assert_match(/person\s+ⲁⲡⲁ ⲙⲁⲕⲁⲣⲓⲟⲥ\s+\[identity Macarius of Egypt\]\s+coptic-scriptorium/, out)
    end
  end

  def test_entity_limit_announces_truncation
    with_entity_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[entity κροισ --limit 1]) }
      assert_nil status
      assert_match(/showing 1 of 2 passages — raise --limit/, out)
    end
  end

  def test_entity_census_without_a_name
    with_entity_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[entity]) }
      assert_nil status
      assert_match(/entity index:/, out)
      assert_match(/perseus-greek\s+person\s+2 names\s+2 passages/, out)
      assert_match(/coptic-scriptorium\s+person\s+1 name\s+1 passage/, out)
    end
  end

  def test_entity_on_an_unbuilt_index_is_an_honest_hint
    with_entity_corpus(build: false) do |config|
      _out, err, status = with_config(config) { run_cli(%w[entity κροισ]) }
      assert_equal 1, status
      assert_match(/entity: the entity index is not built yet — run `bundle exec rake builders:refresh`/, err)
    end
  end

  def test_entity_on_a_pre_migration_catalog_names_the_migration
    with_entity_corpus(build: false) do |config|
      db = Nabu::Store.connect(config.catalog_path)
      db.drop_table(:passage_entities)
      db.drop_table(:passage_entity_names)
      db.disconnect
      _out, err, status = with_config(config) { run_cli(%w[entity κροισ]) }
      assert_equal 1, status
      assert_match(/predates the entity index \(migration 050\)/, err)
    end
  end

  # -- nabu show --entities ----------------------------------------------------

  def test_show_entities_lists_a_passages_inline_names
    with_entity_corpus(build: false) do |config|
      out, _err, status = with_config(config) { run_cli(%W[show #{HERODOTUS}:1 --entities]) }
      assert_nil status
      assert_match(/entities \(2\):/, out)
      assert_match(/^  person\s+Κροῖσος$/, out)
      assert_match(/^  ethnic\s+Λυδὸς$/, out)
    end
  end

  def test_show_entities_carries_key_identity_and_subtype
    with_entity_corpus(build: false) do |config|
      out, = with_config(config) { run_cli(%W[show #{HERODOTUS}:2 --entities]) }
      assert_match(/^  place\s+Σάρδις\s+\[key tgn,7002011 · subtype city\]$/, out)
      coptic, = with_config(config) { run_cli(%w[show urn:nabu:coptic-scriptorium:ap.1:4 --entities]) }
      assert_match(/^  person\s+ⲁⲡⲁ ⲙⲁⲕⲁⲣⲓⲟⲥ\s+\[identity Macarius of Egypt\]$/, coptic)
    end
  end

  def test_show_entities_on_a_document_groups_by_passage
    with_entity_corpus(build: false) do |config|
      out, _err, status = with_config(config) { run_cli(%W[show #{HERODOTUS} --entities]) }
      assert_nil status
      assert_match(/entities \(4 in 3 passages\):/, out)
      assert_match(/^  :2\n    place\s+Σάρδις/, out)
    end
  end

  def test_show_entities_on_a_passage_without_them_says_so
    with_entity_corpus(build: false) do |config|
      out, = with_config(config) { run_cli(%w[show urn:nabu:coptic-scriptorium:ap.1:5 --entities]) }
      assert_match(/no inline entities stored for this passage/, out)
    end
  end

  # The token-grain name lane: an ORACC passage's qpn-tagged tokens (the
  # live stored shape) answer the desk and `show --entities` alike.
  def test_token_grain_names_answer_the_desk_and_show
    with_entity_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[entity idrimi --type RN]) }
      assert_nil status
      assert_match(/RN\s+\{m\}id-ri-mi\s+\[key Idrimi\]\s+oracc\s+1 passage/, out)
      shown, = with_config(config) { run_cli(%w[show urn:nabu:oracc:p1:1 --entities]) }
      assert_match(/entities \(2\):/, shown, "the preposition is no name")
      assert_match(/^  RN\s+\{m\}id-ri-mi\s+\[key Idrimi\]$/, shown)
      assert_match(/^  DN\s+\{d\}IM\s+\[key Addu\]$/, shown)
    end
  end

  def test_show_entities_does_not_compose_with_random
    with_entity_corpus(build: false) do |config|
      _out, err, status = with_config(config) { run_cli(%w[show --random --entities]) }
      assert_equal 1, status
      assert_match(%r{--entities does not compose with --random/--parallel}, err)
    end
  end

  private

  def with_entity_corpus(build: true, fulltext: false, copies: false)
    Dir.mktmpdir("nabu-entity-desk") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      seed
      seed_name_forms if fulltext
      Nabu::Store::EntityIndex.rebuild!(catalog: db, sources: %w[perseus-greek coptic-scriptorium oracc]) if build
      build_fulltext(db, config) if fulltext
      seed_copies(db) if copies
      db.disconnect
      yield config
    end
  end

  def seed
    perseus = source("perseus-greek")
    herodotus = document(perseus, HERODOTUS)
    passage(herodotus, 1, "Κροῖσος ἦν Λυδὸς μὲν γένος",
            [{ "type" => "person", "text" => "Κροῖσος" }, { "type" => "ethnic", "text" => "Λυδὸς" }])
    passage(herodotus, 2, "ἐς Σάρδις ἀπικνέεται",
            [{ "type" => "place", "text" => "Σάρδις", "key" => "tgn,7002011", "subtype" => "city" }])
    passage(herodotus, 3, "Κροίσου δὲ ἐπαίνεε", [{ "type" => "person", "text" => "Κροίσου" }])
    coptic = source("coptic-scriptorium")
    apophthegmata = document(coptic, "urn:nabu:coptic-scriptorium:ap.1")
    passage(apophthegmata, 4, "ⲁⲡⲁ ⲙⲁⲕⲁⲣⲓⲟⲥ ⲡⲉϫⲁϥ",
            [{ "head" => "#u3", "type" => "person", "text" => "ⲁⲡⲁ ⲙⲁⲕⲁⲣⲓⲟⲥ", "identity" => "Macarius of Egypt" }])
    passage(apophthegmata, 5, "ⲡⲉϫⲁϥ ⲛⲁϥ", nil)
    oracc = document(source("oracc"), "urn:nabu:oracc:p1")
    Nabu::Store::Passage.create(
      document_id: oracc.id, urn: "urn:nabu:oracc:p1:1", sequence: 1, language: "akk",
      text: "{m}id-ri-mi a-na {d}IM", text_normalized: "id ri mi a na im", content_sha_raw: "x", revision: 1,
      annotations_json: JSON.generate("tokens" => [
                                        { "form" => "{m}id-ri-mi", "lemma" => "Idrimi", "pos" => "RN" },
                                        { "form" => "a-na", "lemma" => "ana", "pos" => "PRP" },
                                        { "form" => "{d}IM", "lemma" => "Addu", "pos" => "DN" }
                                      ])
    )
  end

  # The lemma and form lanes: a lemmatized Herodotus (GLAUx shape, lemma
  # tokens), an unmarked genitive in the Perseus edition, an English line.
  def seed_name_forms
    herodotus = Nabu::Store::Document.first(urn: HERODOTUS)
    folded_passage(herodotus, 6, "πρὸ δὲ τῆς Κροίσου ἀρχῆς")
    folded_passage(herodotus, 7, "Κῦρος δὲ ἐστρατεύετο")
    glaux = document(source("glaux"), "urn:nabu:glaux:0016-001")
    folded_passage(glaux, 1, "Κροῖσον δὲ ἐπαίνεε", tokens: [%w[Κροῖσος Κροῖσον]])
    folded_passage(glaux, 2, "ὦ Κροῖσε", tokens: [%w[Κροῖσος Κροῖσε]])
    folded_passage(glaux, 3, "πρὸ δὲ τῆς Κροίσου ἀρχῆς", tokens: [%w[Κροῖσος Κροίσου]])
    english = document(source("english"), "urn:nabu:english")
    folded_passage(english, 1, "Croesus was a Lydian by birth", language: "en")
  end

  def folded_passage(document, sequence, text, tokens: [], language: "grc")
    Nabu::Store::Passage.create(
      document_id: document.id, urn: "#{document.urn}:#{sequence}", sequence: sequence, language: language,
      text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
      content_sha_raw: "x", revision: 1,
      annotations_json: JSON.generate("tokens" => tokens.map { |lemma, form| { "lemma" => lemma, "form" => form } })
    )
  end

  # The tables Store::SourceWords and the work registry write, filled by
  # hand: the Perseus and GLAUx Herodotus two editions of one work, the
  # Perseus passages the copies (GLAUx the fuller), every source current.
  def seed_copies(catalog)
    Nabu::Store::SourceAggregates.set_counts!(catalog, catalog[:sources].select_map(:id).to_h { |id| [id, [1, 1]] })
    Nabu::Store::SourceAggregates.index_rebuilt!(catalog)
    catalog[:source_aggregates].select_map(%i[source_id last_index_refresh_at fts_member_count]).each do |id, at, n|
      catalog[:source_word_stamps].insert(source_id: id, refreshed_at: at.to_s, members: n, high_water: 99)
    end
    perseus, glaux = %w[perseus-greek glaux].map { |slug| catalog[:sources].where(slug: slug).get(:id) }
    work = catalog[:works].insert(key: "cts:tlg0016.tlg001", title: "Historiae", language: "grc",
                                  identifiers: "[]", names: "", documents: 2)
    catalog[:documents].where(source_id: [perseus, glaux]).select_map(:id).each do |doc|
      catalog[:work_documents].insert(work_id: work, document_id: doc, role: "edition", basis: "cts")
    end
    ids = catalog[:passages].where(document_id: catalog[:documents].where(source_id: perseus).select(:id))
                            .order(:id).select_map(:id)
    catalog[:word_copy_runs].insert(lo: ids.first, hi: ids.last, source_id: perseus, primary_source_id: glaux,
                                    language: "grc", passages: ids.size, words: 10)
  end

  def build_fulltext(catalog, config)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
    fulltext.disconnect
  end

  def source(slug)
    Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "X", license_class: "open")
  end

  def document(source, urn)
    Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "grc",
                                 content_sha256: urn, revision: 1)
  end

  def passage(document, sequence, text, entities)
    Nabu::Store::Passage.create(
      document_id: document.id, urn: "#{document.urn}:#{sequence}", sequence: sequence, language: "grc",
      text: text, text_normalized: text, content_sha_raw: "x", revision: 1,
      annotations_json: JSON.generate(entities ? { "entities" => entities } : {})
    )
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
