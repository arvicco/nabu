# frozen_string_literal: true

require "test_helper"

# The meaning lane of the fulltext index (Store::MeaningIndex): one
# contentless FTS5 row per live dictionary entry over its gloss and
# leading senses, keyed by the catalog entry id — the candidate read behind
# `define --meaning`. Built from real fixtures (Abbott-Smith's English and
# Bailly's French Greek lexica) loaded through the real DictionaryLoader.
module Store
  class MeaningIndexTest < Minitest::Test
    include StoreTestDB

    Index = Nabu::Store::MeaningIndex
    Indexer = Nabu::Store::Indexer

    SOURCES = {
      "abbott-smith" => Nabu::Adapters::AbbottSmith,
      "bailly" => Nabu::Adapters::Bailly
    }.freeze

    def setup
      @catalog = class_template_db do |db|
        SOURCES.each do |slug, adapter|
          source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: adapter.name,
                                              license_class: "open")
          Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                       .load_from(adapter.new, workdir: Nabu::TestSupport.fixtures(slug))
        end
      end
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    end

    def teardown
      @fulltext.disconnect
    end

    def headwords(word, languages: nil)
      ids = Index.candidate_ids(@fulltext, Index.fold(word), languages: languages)
      @catalog[:dictionary_entries].where(id: ids).order(:id).select_map(:headword)
    end

    def live_entries(slug)
      @catalog[:dictionary_entries].join(:dictionaries, id: :dictionary_id)
                                   .join(:sources, id: :source_id)
                                   .where(Sequel[:sources][:slug] => slug,
                                          Sequel[:dictionary_entries][:withdrawn] => false)
                                   .count
    end

    def indexable(slug)
      @catalog[:dictionary_entries].join(:dictionaries, id: :dictionary_id).join(:sources, id: :source_id)
                                   .where(Sequel[:sources][:slug] => slug,
                                          Sequel[:dictionary_entries][:withdrawn] => false)
                                   .select_map([Sequel[:dictionary_entries][:gloss],
                                                Sequel[:dictionary_entries][:body]])
                                   .count { |gloss, body| !Index.senses_text(gloss, body).empty? }
    end

    def scope = @fulltext[Index::SCOPE_TABLE].order(:slug).select_map(%i[slug dictionaries entries])

    def test_one_row_per_live_entry_keyed_by_the_catalog_id
      totals = Index.rebuild!(catalog: @catalog, fulltext: @fulltext)

      assert_equal [["abbott-smith", 1, indexable("abbott-smith")], ["bailly", 1, indexable("bailly")]], scope
      assert_equal live_entries("abbott-smith"), indexable("abbott-smith"), "every Abbott-Smith entry has text"
      assert_equal({ entries: indexable("abbott-smith") + indexable("bailly"), dictionaries: 2, sources: 2 }, totals)
      assert_equal %w[ἀγαπάω ἀγάπη], headwords("love"), "rowid IS the entry id"
    end

    def test_whole_words_both_sides_folded
      Index.rebuild!(catalog: @catalog, fulltext: @fulltext)

      assert_equal %w[λόγχη λόγχιμος], headwords("lance").uniq, "‘I lance ou javeline’; ‘de lance’"
      assert_includes headwords("deplorable"), "αἰακτός", "déplorable folds to deplorable"
      assert_empty headwords("lov"), "whole words only"
      assert_empty headwords("%"), "no indexable character, no query"
    end

    def test_language_narrows_inside_the_match
      Index.rebuild!(catalog: @catalog, fulltext: @fulltext)

      assert_equal %w[ἀγαπάω ἀγάπη], headwords("love", languages: %w[grc])
      assert_empty headwords("love", languages: %w[lat])
    end

    def test_the_fold_is_the_generic_search_fold
      texts = @catalog[:dictionary_entries].select_map(%i[gloss body]).flatten.compact +
              ["aṃbhas n. water; N. of Śiva", "Æakos (Éaque), roi d’Égine", "μῆνις ἄλφα"]
      texts.each { |text| assert_equal Nabu::Normalize.search_form(text, language: nil), Index.fold(text), text }
    end

    def test_only_the_gloss_and_the_leading_lines_are_read
      text = Index.senses_text("Gloss", "one\n\ntwo\nthree\nfour\nfive\nsix\nseven\n#{'x' * 300} far")

      assert_equal "gloss\none\ntwo\nthree\nfour\nfive\nsix", text
      assert_equal "x" * Index::LINE_CHARS, Index.leading_lines("#{'x' * 300} far").first
    end

    def test_withdrawn_entries_are_not_indexed
      @catalog[:dictionary_entries].where(headword: "ἀγάπη").update(withdrawn: true)
      Index.rebuild!(catalog: @catalog, fulltext: @fulltext)

      assert_equal %w[ἀγαπάω], headwords("love")
    end

    def test_a_slice_refresh_rederives_one_source_and_leaves_the_others
      Index.rebuild!(catalog: @catalog, fulltext: @fulltext)
      lances = headwords("lance")
      @catalog[:dictionary_entries].where(headword: "ἀγάπη").update(withdrawn: true)

      2.times { Index.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "abbott-smith") }

      assert_equal %w[ἀγαπάω], headwords("love")
      assert_equal lances, headwords("lance"), "bailly's slice untouched"
      assert_equal indexable("abbott-smith"), @fulltext[Index::SCOPE_TABLE].where(slug: "abbott-smith").get(:entries)
    end

    def test_a_slice_refresh_is_hands_off_without_the_lane_or_a_dictionary
      assert_nil Index.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "abbott-smith")
      refute @fulltext.table_exists?(Index::TABLE), "a sync never bootstraps the lane"

      Index.rebuild!(catalog: @catalog, fulltext: @fulltext)
      Nabu::Store::Source.create(slug: "perseus", name: "P", adapter_class: "X", license_class: "open")
      assert_nil Index.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "perseus")
    end

    # -- the Indexer seams: reference rebuild, sync refresh, stage reconcile --

    def test_the_reference_rebuild_builds_and_stamps_the_lane
      Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

      assert_equal %w[ἀγαπάω ἀγάπη], headwords("love")
      assert_equal Indexer::STAGE_VERSIONS.fetch(Index::STAGE),
                   @fulltext[:stage_stamps].where(stage: Index::STAGE).get(:version)
    end

    def test_the_sync_refresh_carries_the_lane_slice
      Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @catalog[:dictionary_entries].where(headword: "ἀγάπη").update(withdrawn: true)

      Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "abbott-smith")

      assert_equal %w[ἀγαπάω], headwords("love")
    end

    def test_a_stale_stage_is_rederived_standalone_by_the_reconcile
      Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @fulltext.drop_table(Index::TABLE)
      @fulltext[:stage_stamps].where(stage: Index::STAGE).update(version: "v0")

      redone, refusal, = Indexer.reconcile_stages!(catalog: @catalog, fulltext: @fulltext)

      assert_nil refusal
      assert_includes redone, Index::STAGE
      assert_equal %w[ἀγαπάω ἀγάπη], headwords("love")
    end
  end
end
