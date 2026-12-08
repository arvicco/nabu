# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Søren Kierkegaards Skrifter: the Royal Danish Library's TEI release of the
# SKS edition (github.com/kb-dk/SKS_tei, data/v1.9), one document per
# directory's txt.xml — Kierkegaard's own text. The fixture
# (test/fixtures/sks/README.md names every grain) holds three real texts — a
# whole newspaper article (af, a published work), a trimmed journal (nb36:
# three entries, a marginal note, the critical apparatus) and a trimmed
# letters file (b70: one letter to and one from Kierkegaard) — beside one
# pinned specimen of every rejected grain: the editors' commentary, textual
# account and introduction, the directory manifest, the editors' register of
# biographical documents, the encoding documentation, and the title table
# the adapter reads for metadata. No network: fetch runs against a local git
# repository.
class SksTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("sks")
  ADAPTER = Nabu::Adapters::Sks
  URN = "urn:nabu:sks:"

  def conformance_adapter = ADAPTER.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "sks"

  def document(dir)
    adapter = ADAPTER.new
    ref = adapter.discover(FIXTURES).find { |r| r.id == "#{URN}#{dir}" }
    refute_nil ref, "no ref for #{dir}"
    adapter.parse(ref)
  end

  def passage(doc, tail)
    doc.find { |p| p.urn == "#{doc.urn}:#{tail}" } || flunk("no passage #{tail} in #{doc.urn}")
  end

  # --- manifest ----------------------------------------------------------------

  def test_manifest_states_the_cc0_dedication
    manifest = ADAPTER.manifest
    assert_equal "sks", manifest.id
    assert_equal "open", manifest.license_class
    assert_includes manifest.license, "CC0 1.0 Universal"
    assert_equal "https://github.com/kb-dk/SKS_tei", manifest.upstream_url
    assert_empty ADAPTER.materialized_paths
  end

  # --- discover: the text grain and the rejected grains ------------------------

  def test_discover_yields_one_document_per_kierkegaard_text
    assert_equal %w[af b70 nb36].map { |dir| "#{URN}#{dir}" }, ADAPTER.new.discover(FIXTURES).map(&:id)
  end

  def test_the_editorial_and_tooling_files_skip_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert skips.clean?
    assert_equal 7, skips.skipped_by_rule
    assert_equal [
      "data/v1.9/ATTIC/toc.xml: skipped by rule — the edition's title table (an HTML page): read for the " \
      "English titles, pseudonyms and dates, never a document",
      "data/v1.9/af/capabilities.xml: skipped by rule — the directory's file manifest, not a text",
      "data/v1.9/af/kom.xml: skipped by rule — the editors' commentary (Tekstkommentarer): modern " \
      "scholarship, not Kierkegaard's text",
      "data/v1.9/af/txr.xml: skipped by rule — the editors' textual account (Tekstredegørelse): modern " \
      "scholarship, not Kierkegaard's text",
      "data/v1.9/b1/int_1.xml: skipped by rule — an editors' introduction (Indledning): modern scholarship, " \
      "not Kierkegaard's text",
      "data/v1.9/dok/txt.xml: skipped by rule — the editors' register of the biographical documents " \
      "(descriptions and archive references; the documents are PDF facsimiles), not Kierkegaard's text",
      "data/v1.9/red/teidoc.xml: skipped by rule — the edition's encoding documentation, not a text"
    ], skips.notes
  end

  def test_an_unknown_xml_file_or_edition_directory_is_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "data"), dir)
      File.write(File.join(dir, "data", "v1.9", "af", "extra.xml"), "<x/>")
      FileUtils.mkdir_p(File.join(dir, "data", "v2.0"))
      File.write(File.join(dir, "data", "samplefile"), "Hello Bag!\n") # the bag's own placeholder: not walked
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal ["data/v1.9/af/extra.xml: unrecognized file", "data/v2.0: unrecognized edition directory"],
                   skips.notes.grep(/unrecognized/)
      assert_equal 2, skips.unrecognized
    end
  end

  def test_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty ADAPTER.new.discover(dir).to_a
      assert ADAPTER.new.discovery_skips(dir).clean?
    end
  end

  # --- parse: a published work ---------------------------------------------------

  def test_a_published_work_cites_the_sks_page
    doc = document("af")
    assert_equal "da", doc.language
    assert_equal "Søren Kierkegaard, I Anledning af et anonymt Forslag til mig i dette Blads Nr. 79", doc.title
    assert_equal(%w[185.1 185.2 185.3], doc.map { |p| p.urn.delete_prefix("#{doc.urn}:") })
    head = passage(doc, "185.1")
    assert_equal "I Anledning af et anonymt Forslag til mig i dette Blads Nr. 79", head.text,
                 "the leading SKS page break cites the head on its page; abbr and reg are the reading"
    assert_equal({ "type" => "head", "section" => "I Anledning af et anonymt Forslag til mig i dette Blads Nr. 79" },
                 head.annotations)
    assert_equal "D. 4de April 1855. | S. Kierkegaard.", passage(doc, "185.2").text
    assert passage(doc, "185.3").text.start_with?("At foreslaae mig at skrive en Fremstilling af det nye Testamentes")
  end

  def test_the_work_header_and_the_title_table_are_mined
    metadata = document("af").metadata
    assert_equal "af", metadata["sks_id"]
    assert_equal "AF", metadata["short_title"]
    assert_equal "14", metadata["sks_volume"]
    assert_equal "work", metadata["sks_group"]
    assert_equal "Søren Kierkegaard", metadata["author"]
    assert_equal "1855-04-07", metadata["first_published"]
    assert_equal "Fædrelandet, nr. 81 7. april 1855", metadata["published_in"]
    assert_equal "On the Occation of an Anonymous Proposal to Me in No. 79 of This Newspaper", metadata["title_en"]
    assert_equal ["Niels Jørgen Cappelørn", "Joakim Garff", "Anne Mette Hansen", "Johnny Kondrup"], metadata["editors"]
    assert_equal ["Førstetrykket, Fædrelandet, nr. 81, 7. april 1855"], metadata["witnesses"]
    assert_equal({ "not_before" => 1855, "not_after" => 1855, "raw" => "first published 1855-04-07" },
                 metadata["date"])
    refute metadata.key?("pseudonym"), "the title table names no pseudonym for AF"
  end

  # --- parse: a journal ------------------------------------------------------------

  def test_journal_entries_carry_their_number_date_and_papirer_reference
    doc = document("nb36")
    assert_equal "Søren Kierkegaard, Journalen NB36", doc.title
    assert_equal 11, doc.count
    label = passage(doc, "409.1")
    assert_equal "NB.36.", label.text, "the apparatus' witness detail is not the text"
    assert_equal({ "entry" => "1", "date" => "18540000", "pap" => "XI2A240" }, label.annotations)
    assert_equal "d. 13 Decemb. 1854.", passage(doc, "409.2").text
    assert_equal({ "entry" => "6", "date" => "18540000", "pap" => "XI2A245" }, passage(doc, "409.3").annotations)
    assert_equal "Sandheds-Vidnet", passage(doc, "409.3").text
  end

  def test_the_reading_text_takes_the_lemma_and_drops_struck_variants
    doc = document("nb36")
    assert_equal "Og naar saa et Sandheds-Vidne døer, saa siger han til Gud: tak, tak for alle Lidelserne, Du " \
                 "uendelige Kjerlighed. Og saa siger Gud igjen: tak min Ven, tak for hvad Brug jeg har havt af Dig.",
                 passage(doc, "409.4").text
    assert_equal "Nei, jeg er tjenende Gud, men uden Myndighed. Min Opgave er: at skaffe Plads at Gud kan komme til.",
                 passage(doc, "409.7").text, "a manuscript page break is no SKS page"
    assert_includes passage(doc, "409.8").text, "et enkelt Msk, item holdes", "the abbreviation as written"
  end

  def test_a_page_break_inside_a_paragraph_starts_the_next_page
    doc = document("nb36")
    assert passage(doc, "409.9").text.include?("et Par Batailloner – ja, mskligt talt")
    assert passage(doc, "417.1").text.start_with?("Min Opgave er at skaffe Plads – og Politie er jeg, om man saa " \
                                                  "vil. Men i denne Verden er det saaledes, at Politiet kommer")
  end

  def test_a_marginal_note_is_its_own_passage
    note = passage(document("nb36"), "417.2")
    assert_equal "Min Opgave er ikke: befalende at skaffe Plads, men lidende at skaffe Plads.", note.text,
                 "the editors' reference marker is not the text"
    assert_equal({ "entry" => "11", "date" => "18540000", "pap" => "XI2A250", "type" => "note",
                   "place" => "margin" }, note.annotations)
  end

  def test_a_journal_is_dated_by_its_entries
    metadata = document("nb36").metadata
    assert_equal "journal", metadata["sks_group"]
    assert_equal "26", metadata["sks_volume"]
    assert_equal({ "not_before" => 1854, "not_after" => 1854, "raw" => "entries 1854" }, metadata["date"])
    assert_equal "1854-12-13", metadata["toc_date"]
    assert_equal "Journal NB36", metadata["title_en"]
  end

  # --- parse: letters -----------------------------------------------------------------

  def test_letters_carry_sender_recipient_and_date
    doc = document("b70")
    assert_equal 8, doc.count
    first = passage(doc, "125.1")
    assert first.text.start_with?("Hermed 6 Extra-Aftryk af Fl. PostNo 82 & 83. At Forsinkelsen ikke er min Skyld")
    assert_equal({ "letter" => "70", "from" => "Heiberg, J.L.", "to" => "SK", "date" => "18360316",
                   "section" => "Heiberg og Th. Gyllembourg" }, first.annotations)
    assert_equal "16 Marts 1836. Ærbødigst JL Heiberg", passage(doc, "125.3").text
    assert_equal "closer", passage(doc, "125.3").annotations["type"]
    salute = passage(doc, "135.1")
    assert_equal "Høivelbaarne Hr Etatsraad!", salute.text
    assert_equal({ "letter" => "77", "from" => "SK", "to" => "Heiberg, J.L.", "date" => "18510800",
                   "section" => "Heiberg og Th. Gyllembourg", "type" => "opener" }, salute.annotations)
    assert_includes passage(doc, "135.3").text, "med en saadan Vedholdenhed har jeg"
    refute_includes passage(doc, "135.3").text, "Haardnakkethed"
    assert_equal "Deres Ærbødige.", doc.to_a.last.text
  end

  def test_a_letters_file_is_dated_by_its_letters
    metadata = document("b70").metadata
    assert_equal "letters", metadata["sks_group"]
    assert_equal({ "not_before" => 1836, "not_after" => 1851, "raw" => "letters 1836–1851" }, metadata["date"])
    refute metadata.key?("title_en"), "the title table lists no letters"
  end

  def test_the_date_reading
    assert_equal 1854, ADAPTER.life_year("18540000")
    assert_equal 1842, ADAPTER.life_year("1842-05")
    assert_nil ADAPTER.life_year("19390721"), "a year outside Kierkegaard's life is an upstream slip"
    assert_nil ADAPTER.life_year("18000000")
    assert_nil ADAPTER.life_year("")
  end

  def test_the_group_follows_the_directory
    assert_equal "journal", ADAPTER.group("jj")
    assert_equal "journal", ADAPTER.group("nb")
    assert_equal "notebook", ADAPTER.group("not13")
    assert_equal "papers", ADAPTER.group("p421")
    assert_equal "letters", ADAPTER.group("b241")
    assert_equal "dedications", ADAPTER.group("ded")
    assert_equal "work", ADAPTER.group("ee1")
    assert_equal "work", ADAPTER.group("bi")
  end

  def test_tails_are_stable_and_text_is_nfc
    first = document("b70").map(&:urn)
    assert_equal first, document("b70").map(&:urn)
    document("nb36").each { |p| assert_equal p.text.unicode_normalize(:nfc), p.text }
  end

  # --- fetch (local git, no network) -------------------------------------------------

  def test_fetch_clones_the_repository
    Dir.mktmpdir do |root|
      upstream = make_repo(File.join(root, "upstream"))
      workdir = File.join(root, "canonical")
      sks = ADAPTER.new
      sks.define_singleton_method(:repo_url) { upstream }
      report = sks.fetch(workdir)
      assert_equal git(upstream, "rev-parse", "HEAD"), report.sha
      assert_equal %w[af b70 nb36].map { |dir| "#{URN}#{dir}" }, sks.discover(workdir).map(&:id)
    end
  end

  # --- idempotency + registry ----------------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "sks", name: "Søren Kierkegaards Skrifter",
                                        adapter_class: "Nabu::Adapters::Sks", license_class: "open")
    first = Nabu::Store::Loader.new(db: catalog, source: source)
                               .load_from(conformance_adapter, workdir: FIXTURES, full: true)
    assert_equal 3, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    revisions = catalog[:documents].select_hash(:urn, :revision)
    Nabu::Store::Loader.new(db: catalog, source: source)
                       .load_from(conformance_adapter, workdir: FIXTURES, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  def test_registry_resolves_the_source_unwired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["sks"]
    refute_nil entry, "sks must be registered in config/sources/"
    assert_equal ADAPTER, entry.adapter_class
    refute entry.wired, "wired only after the first real sync is verified"
    assert_equal ["germanic"], entry.axes
    assert_equal ADAPTER.manifest, entry.manifest
  end

  private

  # A local upstream in the repository's layout: data/v1.9 only.
  def make_repo(dir)
    FileUtils.mkdir_p(dir)
    FileUtils.cp_r(File.join(FIXTURES, "data"), dir)
    git(dir, "init", "-q")
    git(dir, "add", ".")
    git(dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "data")
    dir
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
