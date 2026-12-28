# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Arkiv for Dansk Litteratur: the public ADL text repository, one document per
# volume file, ONLY the volumes the library's copyright overview marks FRI. The
# fixture (test/fixtures/adl/README.md names every grain) holds three real FRI
# volumes with text — a Munch-Petersen poem (verse, no page breaks), Wessel's
# comedy (drama) and Fibiger's letters (prose, a nested text, an anchored
# note), the last two trimmed — one FRI facsimile-only skeleton, one DSL and
# one SATS volume, the schemas.xml locating-rules file, and a trimmed real
# snapshot of the overview page as fetch materializes it. No network: fetch
# runs against a local git repo and WebMock answers the overview.
class AdlTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("adl")
  ADAPTER = Nabu::Adapters::Adl
  URN = "urn:nabu:adl:"
  FREE = %w[fibiger02val fibiger05tom munp3 wessel-lykken].freeze

  def conformance_adapter = ADAPTER.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "adl"

  def document(stem)
    adapter = ADAPTER.new
    ref = adapter.discover(FIXTURES).find { |r| r.id == "#{URN}#{stem}" }
    refute_nil ref, "no ref for #{stem}"
    adapter.parse(ref)
  end

  def passage(doc, tail)
    doc.find { |p| p.urn == "#{doc.urn}:#{tail}" } || flunk("no passage #{tail} in #{doc.urn}")
  end

  # --- manifest ----------------------------------------------------------------

  def test_manifest_states_the_per_volume_grant
    manifest = ADAPTER.manifest
    assert_equal "adl", manifest.id
    assert_equal "open", manifest.license_class
    assert_includes manifest.license, "the Royal Danish Library, by e-mail, 2026-12-03: the works marked FRI " \
                                      "on the ADL copyright list"
    assert_equal "https://github.com/kb-dk/public-adl-text-sources", manifest.upstream_url
    assert_equal ["adl-copyright.html"], ADAPTER.materialized_paths
  end

  # --- discover: the rights cut and the grains ------------------------------------

  def test_discover_yields_only_the_fri_volumes
    assert_equal FREE.map { |stem| "#{URN}#{stem}" }, ADAPTER.new.discover(FIXTURES).map(&:id)
  end

  def test_dsl_sats_and_the_schemas_file_skip_by_rule_with_their_class
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule
    assert skips.clean?
    assert_equal [
      "texts/knud08tom.xml: skipped by rule — SATS m.v. (typesetting protection and related rights: " \
      "Det Danske Sprog- og Litteraturselskab) on the ADL copyright list",
      "texts/schemas.xml: skipped by rule — the editors' schema locating-rules file (not TEI) — not a volume",
      "texts/tycho08tom.xml: skipped by rule — DSL (copyright: Det Danske Sprog- og Litteraturselskab) " \
      "on the ADL copyright list"
    ], skips.notes
  end

  def test_a_volume_missing_from_the_list_skips_as_unmatched
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "texts"), dir)
      FileUtils.cp(File.join(FIXTURES, "adl-copyright.html"), dir)
      FileUtils.cp(File.join(FIXTURES, "texts", "munp3.xml"), File.join(dir, "texts", "munp9.xml"))
      File.write(File.join(dir, "texts", "notes.txt"), "x")
      skips = ADAPTER.new.discovery_skips(dir)
      assert_includes skips.notes, "texts/munp9.xml: skipped by rule — unmatched: the file is not on the ADL " \
                                   "copyright list, so its rights are unknown"
      assert_equal 4, skips.skipped_by_rule
      assert_equal ["texts/notes.txt: unrecognized file in texts/"], skips.notes.grep(/unrecognized/)
      refute_includes ADAPTER.new.discover(dir).map(&:id), "#{URN}munp9", "never loaded on a guess"
    end
  end

  def test_a_workdir_without_the_list_yields_nothing_and_says_why
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "texts"), dir)
      assert_empty ADAPTER.new.discover(dir).to_a
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_match(/adl-copyright\.html absent/, skips.notes.first)
    end
  end

  def test_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty ADAPTER.new.discover(dir).to_a
      assert ADAPTER.new.discovery_skips(dir).clean?
    end
  end

  def test_the_list_rows_ride_the_ref
    ref = ADAPTER.new.discover(FIXTURES).find { |r| r.id == "#{URN}wessel-lykken" }
    assert_equal({ "adl_id" => "wessel-lykken", "copyright" => "FRI", "list_author" => "Wessel, Johan Herman.",
                   "author_born" => "1742", "author_died" => "1785",
                   "list_title" => "Lykken bedre end Forstanden. Et Lystspil i 5 Optog. [S.l.], [s.a.].",
                   "upstream_url" => "https://tekster.kb.dk/text/adl-texts-wessel-lykken-root" }, ref.metadata)
  end

  def test_the_overview_rows_parse_with_their_marks
    rows = ADAPTER.copyright_rows(File.read(File.join(FIXTURES, "adl-copyright.html")))
    assert_equal 7, rows.size, "the header rows (counts, legend) are not volume rows"
    assert_equal "SATS m.v.", rows.fetch("knud08tom.xml").mark
    assert_equal "FRI", rows.fetch("ingemann03val.xml").mark, "a listed volume the repository lacks is harmless"
    assert_equal "1 DSL + 5 FRI + 1 SATS m.v.", ADAPTER.marks_note(File.read(File.join(FIXTURES, "adl-copyright.html")))
  end

  # --- parse: a facsimile-only skeleton --------------------------------------------

  def test_a_facsimile_only_fri_volume_is_skipped_never_quarantined
    adapter = ADAPTER.new
    ref = adapter.discover(FIXTURES).find { |r| r.id == "#{URN}fibiger05tom" }
    error = assert_raises(Nabu::DocumentSkipped) { adapter.parse(ref) }
    assert_equal "facsimile-only skeleton", error.reason
  end

  # --- parse: verse, drama, prose ---------------------------------------------------

  def test_a_poem_without_page_breaks_cites_page_zero
    doc = document("munp3")
    assert_equal "da", doc.language
    assert_equal "Gustaf Munch-Petersen, Upubliceret. et indiskret svar paa et diskret spørgsmaal", doc.title
    assert_equal 50, doc.count
    assert_equal({ "work" => "workid54091", "type" => "head" }, passage(doc, "0.1").annotations)
    assert_equal "et indiskret svar paa et diskret spørgsmaal upubliceret, 1931", passage(doc, "0.2").text
    assert_equal "du siger", passage(doc, "0.3").text
    assert_equal({ "work" => "workid54091" }, passage(doc, "0.3").annotations)
    assert_equal "langt borte fra dig", doc.to_a.last.text
  end

  def test_drama_lines_carry_their_speaker_and_the_title_page_is_furniture
    doc = document("wessel-lykken")
    assert_equal 28, doc.count
    assert_equal "#{URN}wessel-lykken:2.1", doc.first.urn, "the front's title page mints nothing"
    assert_equal({ "work" => "workid54107", "type" => "head" }, doc.first.annotations)
    assert_equal({ "work" => "workid54107", "type" => "item" }, passage(doc, "2.2").annotations)
    assert_equal({ "work" => "workid54107", "type" => "stage" }, passage(doc, "3.3").annotations)
    erast = passage(doc, "3.4")
    assert_equal "Erast.", erast.annotations["speaker"]
    assert erast.text.start_with?("Jeg forfølges af Creditorer! Jeg trues med at skilles fra den,")
  end

  def test_a_page_break_inside_a_speech_starts_the_next_page
    doc = document("wessel-lykken")
    assert passage(doc, "3.5").text.end_with?("saa god som det beste Pant; men de erindrede just i det samme, at de " \
                                              "ingen Penge havde i Cassen.")
    assert_equal "Og min Creditor? intet Middel til at faae ham til at bie?", passage(doc, "4.1").text
  end

  def test_an_inline_stage_direction_stays_in_its_line
    orgon = passage(document("wessel-lykken"), "112.4")
    assert_equal "Orgon,", orgon.annotations["speaker"]
    assert orgon.text.start_with?("(sagte.) Jeg troer, der vil blive noget at vinde ved ham. (høit.) For Deres")
  end

  def test_an_anchored_note_leaves_its_paragraph_and_follows_it
    doc = document("fibiger02val")
    host = passage(doc, "24.2")
    refute_includes host.text, "See »nogle Blade"
    assert_includes host.text, "selv her genere de sig for at sige: Jeg forstaaer det ikke."
    note = passage(doc, "24.3")
    assert_equal "*) See »nogle Blade til Clara Raphael fra Cecilie«.", note.text
    assert_equal({ "work" => "workid54099", "type" => "note" }, note.annotations)
    assert_equal "Mathilde.", passage(doc, "25.1").text
  end

  def test_a_nested_text_verse_and_prose_mix
    doc = document("fibiger02val")
    assert_equal 16, doc.count
    assert_equal "»Dens Bittterhed er sød,", passage(doc, "2.2").text
    assert_equal({ "work" => "workid54099", "type" => "head" }, passage(doc, "21.1").annotations)
  end

  def test_tails_are_stable_and_text_is_nfc
    first = document("fibiger02val").map(&:urn)
    assert_equal first, document("fibiger02val").map(&:urn)
    document("fibiger02val").each { |p| assert_equal p.text.unicode_normalize(:nfc), p.text }
  end

  # --- the mined axes ---------------------------------------------------------------

  def test_the_header_and_the_list_are_mined
    metadata = document("fibiger02val").metadata
    assert_equal "Fibiger, Mathilde", metadata["author"]
    assert_equal "\"Et Besøg\"", metadata["volume_title"]
    assert_equal "»Et Besøg.« Nye Breve", metadata["edition"]
    assert_equal "København", metadata["pub_place"]
    assert_equal "1851", metadata["edition_date"]
    assert_equal "001913359:02", metadata["catalogue_id"]
    assert_equal({ "workid54099" => "Et Besøg" }, metadata["works"])
    assert_equal ["Henrik Andersson"], document("wessel-lykken").metadata["editors"]
  end

  # Capped by an edition printed in the author's life, the envelope bounds
  # the work's composition; uncapped it is the author's lifetime.
  def test_the_author_life_dates_composition_capped_by_a_lifetime_edition
    assert_equal({ "not_before" => 1830, "not_after" => 1851, "class" => "composition",
                   "raw" => "author 1830–1872; edition 1851" }, document("fibiger02val").metadata["date"])
    assert_equal({ "not_before" => 1742, "not_after" => 1785, "class" => "lifetime",
                   "raw" => "author 1742–1785; edition [s.a.]" }, document("wessel-lykken").metadata["date"])
    assert_equal [1912, 1938], document("munp3").metadata["date"].values_at("not_before", "not_after")
  end

  def test_the_date_table
    assert_equal [1866, 1919], ADAPTER.date(born: "1866", died: "1930", edition: "1918-19")
                                      .values_at("not_before", "not_after")
    assert_equal [1789, 1862], ADAPTER.date(born: "1789", died: "1862", edition: "1945")
                                      .values_at("not_before", "not_after"), "a posthumous edition: the death"
    assert_equal({ "not_before" => 1904, "not_after" => 1909, "class" => "edition", "raw" => "edition 1904-1909" },
                 ADAPTER.date(born: "", died: "", edition: "1904-1909"))
    assert_equal [1968, 1994], ADAPTER.edition_years("[1968]-1994")
    assert_nil ADAPTER.date(born: "", died: "", edition: "[s.a.]")
  end

  def test_the_form_is_the_largest_character_share
    assert_equal "drama", document("wessel-lykken").metadata["form"]
    assert_equal "prose", document("fibiger02val").metadata["form"]
    assert_equal({ "verse" => 100.0 }, document("munp3").metadata["form_shares"])
    refute document("fibiger02val").metadata.key?("form_also"), "1.9 % verse is no second form"
  end

  # --- fetch (local git + WebMock, no network) ---------------------------------------

  def test_fetch_clones_the_repository_and_lands_the_overview
    Dir.mktmpdir do |root|
      upstream = make_repo(File.join(root, "upstream"))
      workdir = File.join(root, "canonical")
      stub_overview
      adl = adapter_for(upstream)
      report = adl.fetch(workdir)
      assert_equal git(upstream, "rev-parse", "HEAD"), report.sha
      assert_equal File.binread(File.join(FIXTURES, "adl-copyright.html")),
                   File.binread(File.join(workdir, "adl-copyright.html"))
      assert_match(/copyright list: 1 DSL \+ 5 FRI \+ 1 SATS m\.v\. \(adl-copyright\.html updated\)/, report.notes)
      assert_equal FREE.map { |stem| "#{URN}#{stem}" }, adl.discover(workdir).map(&:id)
      assert_match(/adl-copyright\.html unchanged/, adl.fetch(workdir).notes)
    end
  end

  def test_fetch_keeps_the_held_overview_when_the_site_is_down
    Dir.mktmpdir do |root|
      upstream = make_repo(File.join(root, "upstream"))
      workdir = File.join(root, "canonical")
      stub_overview
      adl = adapter_for(upstream)
      adl.fetch(workdir)
      WebMock.reset!
      stub_request(:get, ADAPTER::COPYRIGHT_URL).to_return(status: 503)
      assert_match(/held adl-copyright\.html kept/, adl.fetch(workdir).notes)
      assert_equal 4, adl.discover(workdir).count
    end
  end

  def test_fetch_without_any_overview_fails_before_cloning
    Dir.mktmpdir do |root|
      upstream = make_repo(File.join(root, "upstream"))
      workdir = File.join(root, "canonical")
      stub_request(:get, ADAPTER::COPYRIGHT_URL).to_return(status: 503)
      assert_raises(Nabu::FetchError) { adapter_for(upstream).fetch(workdir) }
      refute File.exist?(workdir)
    end
  end

  def test_fetch_refuses_a_page_without_fri_rows
    Dir.mktmpdir do |root|
      upstream = make_repo(File.join(root, "upstream"))
      stub_request(:get, ADAPTER::COPYRIGHT_URL).to_return(status: 200, body: "<html><body>moved</body></html>")
      error = assert_raises(Nabu::FetchError) { adapter_for(upstream).fetch(File.join(root, "canonical")) }
      assert_match(/lists no FRI volume/, error.message)
    end
  end

  # --- idempotency + registry ----------------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "adl", name: "Arkiv for Dansk Litteratur",
                                        adapter_class: "Nabu::Adapters::Adl", license_class: "open")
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

  def test_registry_resolves_the_source_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["adl"]
    refute_nil entry, "adl must be registered in config/sources/"
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-07"
    assert_equal ADAPTER.manifest, entry.manifest
  end

  private

  def adapter_for(upstream)
    adapter = ADAPTER.new
    adapter.define_singleton_method(:repo_url) { upstream }
    adapter
  end

  def stub_overview
    stub_request(:get, ADAPTER::COPYRIGHT_URL)
      .to_return(status: 200, body: File.binread(File.join(FIXTURES, "adl-copyright.html")),
                 headers: { "Content-Type" => "text/html; charset=utf-8" })
  end

  # A local upstream in the repository's layout: texts/ only.
  def make_repo(dir)
    FileUtils.mkdir_p(dir)
    FileUtils.cp_r(File.join(FIXTURES, "texts"), dir)
    git(dir, "init", "-q")
    git(dir, "add", ".")
    git(dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "texts")
    dir
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
