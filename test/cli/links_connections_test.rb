# frozen_string_literal: true

require "test_helper"
require "json"

# `nabu links` prints what the read page's panel shows beside the links:
# the dictionary entries citing the passage and whether a link-mining run
# has read its source — read through Query::PassageConnections, the code
# path the links tool answers from.
class LinksConnectionsCliTest < Minitest::Test
  include StoreTestDB

  ILIAD = "urn:cts:greekLit:tlg0012.tlg001"
  GRC = "#{ILIAD}.perseus-grc2".freeze

  def setup
    @catalog = store_test_db
    @journal = Nabu::Store::LinksJournal.migrate!(Nabu::Store::LinksJournal.connect("sqlite::memory:"))
    @perseus = Nabu::Store::Source.create(slug: "perseus-greek", name: "P", adapter_class: "TestAdapter",
                                          license_class: "attribution", enabled: true)
    document = Nabu::Store::Document.create(source_id: @perseus.id, urn: GRC, title: "Iliad", language: "grc",
                                            content_sha256: "x", revision: 1)
    Nabu::Store::Passage.create(document_id: document.id, urn: "#{GRC}:1.1", sequence: 0, language: "grc",
                                text: "μῆνιν ἄειδε θεὰ", text_normalized: "μηνιν αειδε θεα",
                                annotations_json: "{}", content_sha_raw: "x", revision: 1)
  end

  def teardown
    @journal.disconnect
  end

  def cite!(headword)
    dictionary = @catalog[:dictionaries].insert(source_id: @perseus.id, slug: "lsj", title: "A Greek-English Lexicon",
                                                language: "grc")
    id = @catalog[:dictionary_entries].insert(dictionary_id: dictionary, urn: "urn:nabu:dict:lsj:#{headword}",
                                              entry_id: headword, key_raw: headword, headword: headword,
                                              headword_folded: headword, gloss: "wrath", body: headword,
                                              content_sha256: "x")
    @catalog[:dictionary_citations].insert(dictionary_entry_id: id, seq: 0, urn_raw: "#{ILIAD}:1.1",
                                           cts_work: ILIAD, citation: "1.1", label: "Il. 1.1")
  end

  def printed(urn = "#{GRC}:1.1", links_found: false)
    out, = capture_io do
      Nabu::CLI.new.send(:print_links_connections, @catalog, @journal, urn, long: false, links_found: links_found)
    end
    out
  end

  def test_the_citing_dictionary_entries_are_printed
    cite!("μῆνις")
    assert_includes printed, "cited in dictionaries (1):\n  μῆνις — A Greek-English Lexicon · cited as Il. 1.1\n"
  end

  def test_no_citing_entry_says_so
    assert_includes printed, "cited in dictionaries: none held cite this passage\n"
  end

  def test_a_source_no_mining_run_has_read_is_said
    assert_includes printed, "note: no link-mining run has read the texts of perseus-greek, so an empty list " \
                             "here does not mean this passage has no links\n"
  end

  def test_links_found_from_the_other_end_say_so
    assert_includes printed(links_found: true), "note: no link-mining run has read the texts of perseus-greek " \
                                                "itself; the links above were found from the passages they come from\n"
  end

  def test_a_source_a_mining_run_has_read_names_the_runs
    Nabu::Store::LinksJournal.record_run!(@journal, producer: "references", scope: "perseus-greek", params: {},
                                                    code_version: "t/1")
    assert_includes printed, "read for links by the runs over: perseus-greek\n"
  end
end
