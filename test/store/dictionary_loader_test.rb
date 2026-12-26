# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Store::DictionaryLoader (P11-4): persists dictionary adapter output with the
# same idempotency / revision / withdrawal semantics as the passage Loader —
# upsert on (dictionary, entry_id), skip on identical sha, revise + bump on
# change, withdraw on full-load absence, journal transitions (provenance +
# durable ledger revisions). Runs against the real lexica fixtures.
class DictionaryLoaderTest < Minitest::Test
  include StoreTestDB
  include BusyCatalog

  def setup
    @db = store_test_db
    @ledger = ledger_test_db
    @adapter = Nabu::Adapters::Lexica.new
    @workdir = Nabu::TestSupport.fixtures("lexica")
    @source = Nabu::Store::Source.create(
      slug: "lexica", name: "Perseus Lexica", adapter_class: "Nabu::Adapters::Lexica",
      license: "CC BY-SA 4.0", license_class: "attribution",
      upstream_url: "https://github.com/PerseusDL/lexica", enabled: false
    )
  end

  def loader
    Nabu::Store::DictionaryLoader.new(db: @db, source: @source, ledger: @ledger)
  end

  def load!
    loader.load_from(@adapter, workdir: @workdir)
  end

  def test_first_load_creates_dictionaries_and_entries
    report = load!
    assert_equal 8, report.added # 4 LSJ entries (2 files) + 4 L&S entries
    assert_equal 0, report.errored
    assert_equal %w[lewis-short lsj], @db[:dictionaries].select_map(:slug).sort
    assert_equal 8, @db[:dictionary_entries].count
    menis = @db[:dictionary_entries].where(entry_id: "n67485").first
    assert_equal "μῆνις", menis[:headword]
    assert_equal "μηνισ", menis[:headword_folded]
    assert_equal "urn:nabu:dict:lsj:n67485", menis[:urn]
    assert_equal 1, menis[:revision]
  end

  def test_citations_are_persisted_in_entry_order
    load!
    menis_id = @db[:dictionary_entries].where(entry_id: "n67485").get(:id)
    citations = @db[:dictionary_citations].where(dictionary_entry_id: menis_id).order(:seq).all
    refute_empty citations
    iliad = citations.find { |row| row[:label] == "Il. 1.1" }
    assert_equal "urn:cts:greekLit:tlg0012.tlg001", iliad[:cts_work]
    assert_equal "1.1", iliad[:citation]
  end

  def test_senses_persist_in_entry_order_and_citations_name_their_sense
    load!
    logos_id = @db[:dictionary_entries].where(entry_id: "n63772").get(:id)
    senses = @db[:dictionary_senses].where(dictionary_entry_id: logos_id).order(:seq).all
    assert_equal ["I", "I", 2, "computation, reckoning"], senses.first.values_at(:label, :path, :level, :gloss)
    by_seq = senses.to_h { |row| [row[:seq], row[:path]] }
    sense_of = lambda do |label|
      by_seq[@db[:dictionary_citations].where(dictionary_entry_id: logos_id, label: label).get(:sense_seq)]
    end
    assert_equal "I.1", sense_of.call("Hdt. 3.142")
    assert_equal "VI.a", sense_of.call("Il. 15.393")
  end

  def test_revision_replaces_senses_wholesale
    load!
    loader.load([modified_document], full: false)
    entry_row_id = @db[:dictionary_entries].where(entry_id: "n67485").get(:id)
    assert_equal 0, @db[:dictionary_senses].where(dictionary_entry_id: entry_row_id).count
  end

  def test_loading_twice_is_idempotent
    load!
    before = snapshot
    report = load!
    assert_equal 0, report.added
    assert_equal 8, report.skipped
    assert_equal 0, report.updated
    assert_equal before, snapshot
  end

  def test_changed_entry_content_revises_and_journals
    load!
    # Same urn, different body: revision must bump and the transition must be
    # journaled (provenance + durable ledger).
    report = loader.load([modified_document], full: false)
    assert_equal 1, report.updated
    row = @db[:dictionary_entries].where(entry_id: "n67485").first
    assert_equal 2, row[:revision]
    assert_equal "changed body", row[:body]
    events = @db[:provenance].where(dictionary_entry_id: row[:id]).select_map(:event)
    assert_includes events, "revised"
    assert_includes @ledger[:revisions].where(urn: "urn:nabu:dict:lsj:n67485").select_map(:event), "revised"
  end

  def test_full_load_withdraws_entries_absent_from_the_batch_and_restores_them
    load!
    # A full load of ONE modified document (mhnis only) withdraws every other
    # entry; a fresh full fixture load then restores them.
    report = loader.load([modified_document], full: true)
    assert_equal 7, report.withdrawn
    assert_equal 7, @db[:dictionary_entries].where(withdrawn: true).count
    report = load!
    assert_equal 0, @db[:dictionary_entries].where(withdrawn: true).count
    assert_operator report.updated, :>=, 7 # the restores count as updates
  end

  def test_revision_replaces_citations_wholesale
    load!
    loader.load([modified_document], full: false)
    entry_row_id = @db[:dictionary_entries].where(entry_id: "n67485").get(:id)
    assert_equal 0, @db[:dictionary_citations].where(dictionary_entry_id: entry_row_id).count
  end

  def test_quarantined_file_counts_errored_and_batch_continues
    broken = Nabu::DocumentRef.new(source_id: "lexica", id: "lexica:lsj:broken.xml",
                                   path: File.join(@workdir, "README.md"), # not XML → ParseError
                                   metadata: { "dictionary" => "lsj" })
    real = @adapter
    wrapper = Nabu::Adapters::Lexica.new
    wrapper.define_singleton_method(:discover) do |workdir, &block|
      return enum_for(:discover, workdir) unless block

      block.call(broken)
      real.discover(workdir, &block)
    end
    report = Nabu::Store::DictionaryLoader.new(db: @db, source: @source, ledger: @ledger)
                                          .load_from(wrapper, workdir: @workdir)
    assert_equal 1, report.errored
    assert_equal 8, report.added, "the healthy files must still load"
  end

  # A genuine constraint violation is document-shaped: an entry urn already
  # held by another dictionary row trips the unique index, and exactly that
  # FILE rolls back and quarantines while its siblings load.
  def test_a_constraint_violating_file_quarantines_and_the_batch_continues
    squatter = Nabu::Store::Dictionary.create(slug: "squatter", source_id: @source.id, title: "S", language: "grc")
    @db[:dictionary_entries].insert(
      dictionary_id: squatter.id, urn: "urn:nabu:dict:lsj:n67485", entry_id: "x", key_raw: "x",
      headword: "x", headword_folded: "x", body: "x", content_sha256: "x", revision: 1, withdrawn: false
    )

    report = loader.load_from(@adapter, workdir: @workdir, full: false)

    assert_equal 1, report.errored
    assert_equal 6, report.added, "the LSJ file holding μῆνις rolls back alone (2 entries)"
    quarantined = @db[:provenance].where(event: "quarantined").all
    assert_equal 1, quarantined.size
    assert_match(/UNIQUE constraint failed/, JSON.parse(quarantined.first[:params_json]).fetch("error"))
  end

  # A HELD file whose revision trips a constraint rolls back as one unit; a
  # fresh full rebuild would hold none of its entries (the insert fails the
  # same way), so none may stay shielded by having been reached before the
  # failing entry — the full load's sweep withdraws them all, and the next
  # clean load restores them.
  def test_a_constraint_violating_held_file_leaves_none_of_its_entries_live
    load!
    parsed = @adapter.discover(@workdir).map { |ref| @adapter.parse(ref) }
    target = parsed.find { |doc| doc.entries.any? { |e| e.entry_id == "n67485" } }
    held_ids = target.entries.map(&:entry_id)
    squatter = Nabu::Store::Dictionary.create(slug: "squatter", source_id: @source.id, title: "S", language: "grc")
    @db[:dictionary_entries].insert(
      dictionary_id: squatter.id, urn: "urn:nabu:dict:lsj:zz-new", entry_id: "zz", key_raw: "x",
      headword: "x", headword_folded: "x", body: "x", content_sha256: "x", revision: 1, withdrawn: true
    )
    revised = Nabu::DictionaryDocument.new(slug: target.slug, language: target.language,
                                           title: target.title, canonical_path: target.canonical_path)
    target.entries.each { |entry| revised << entry }
    revised << Nabu::DictionaryEntry.new(entry_id: "zz-new", key_raw: "νέος", language: "grc", headword: "νέος",
                                         headword_folded: "νεοσ", gloss: "new", body: "νέος new", citations: [])

    report = loader.load(parsed.map { |doc| doc.equal?(target) ? revised : doc }, full: true)

    assert_equal 1, report.errored
    live = @db[:dictionary_entries].where(entry_id: held_ids, withdrawn: false).select_map(:entry_id)
    assert_empty live, "no entry of the rolled-back file stays served"
    assert_equal held_ids.size, report.withdrawn

    load!
    assert_equal held_ids.size, @db[:dictionary_entries].where(entry_id: held_ids, withdrawn: false).count
  end

  # Anything else is operational trouble: a busy catalog ABORTS the load
  # loudly — no file is quarantined, nothing is half-written.
  def test_a_busy_catalog_aborts_the_load_instead_of_quarantining
    busy_once!(@db, /INSERT INTO `dictionary_entries`/)

    error = assert_raises(Sequel::DatabaseError) { load! }

    assert_match(/database is locked/, error.message)
    assert_equal 0, @db[:provenance].where(event: "quarantined").count, "busy is not a quarantine"
    assert_equal 0, @db[:dictionary_entries].count, "the load stopped at the first file"
  end

  # --- reflexes (P14-1, the reconstruction crosswalk) -----------------------------

  def recon_document
    @recon_document ||= begin
      parser = Nabu::Adapters::WiktionaryJsonlParser.new(language: "sla-pro", reflexes: true)
      path = File.join(Nabu::TestSupport.fixtures("wiktionary-recon"),
                       "kaikki.org-dictionary-ProtoSlavic.jsonl")
      document = Nabu::DictionaryDocument.new(
        slug: "wiktionary-sla-pro", language: "sla-pro",
        title: "Wiktionary — Proto-Slavic", canonical_path: path
      )
      parser.entries(path).each { |entry| document << entry }
      document
    end
  end

  def bog_row
    @db[:dictionary_entries].where(entry_id: "bogъ:noun:2").first ||
      flunk("bogъ:noun:2 not loaded")
  end

  def test_reflexes_persist_in_depth_first_order_and_load_idempotently
    loader.load([recon_document], full: false)
    rows = @db[:dictionary_reflexes].where(dictionary_entry_id: bog_row[:id]).order(:seq).all
    assert_equal 39, rows.size
    assert_equal((0...39).to_a, rows.map { |r| r[:seq] })
    first = rows.first
    assert_equal %w[orv orv богъ bogŭ bogъ bogu],
                 first.values_at(:lang_code, :language, :word, :roman, :word_folded, :roman_folded),
                 "P27-2: word_folded is the cross-script orv skeleton; the pristine word stays Cyrillic"
    cu = rows.find { |r| r[:lang_code] == "cu" && r[:word] == "богъ" }
    assert_equal "chu", cu[:language]

    before = @db[:dictionary_reflexes].count
    report = loader.load([recon_document], full: false)
    assert_equal 0, report.updated
    assert_equal before, @db[:dictionary_reflexes].count, "skip writes nothing"
  end

  # P18-4: the derived language-name census — raw (dictionary, code, name)
  # counts over the batch's worded nodes, replaced wholesale per dictionary
  # like reflexes. Raw means raw: the fixture's real noise (a "Middle
  # Ukrainian" node misfiled under zle-ort, "Old Cyrillic script" wrappers
  # under cu) is stored; Nabu::Languages filters at read.
  def test_language_name_census_is_written_raw_and_reloads_idempotently
    loader.load([recon_document], full: false)
    dictionary_id = @db[:dictionaries].where(slug: "wiktionary-sla-pro").get(:id)
    rows = @db[:language_names].where(dictionary_id: dictionary_id).all
    refute_empty rows
    ort = rows.select { |row| row[:lang_code] == "zle-ort" }.to_h { |row| [row[:name], row[:occurrences]] }
    assert_operator ort.fetch("Old Ruthenian"), :>=, 1
    assert ort.key?("Middle Ukrainian"), "the raw census keeps upstream noise for the read side to weigh"
    cu_names = rows.select { |row| row[:lang_code] == "cu" }.map { |row| row[:name] }
    assert_includes cu_names, "Old Cyrillic script"

    before = census_snapshot(dictionary_id)
    loader.load([recon_document], full: false)
    assert_equal before, census_snapshot(dictionary_id), "reload replaces the census with identical rows"
  end

  def test_reflex_relation_and_attestation_persist
    document = Nabu::DictionaryDocument.new(slug: "wiktionary-cu", language: "chu", title: "OCS",
                                            canonical_path: "/x.jsonl")
    document << Nabu::DictionaryEntry.new(
      entry_id: "богъ:noun", key_raw: "богъ", language: "chu", headword: "богъ",
      headword_folded: "богъ", body: "god",
      reflexes: [Nabu::DictionaryReflex.new(lang_code: "sla-pro", language: "sla-pro", word: "*bogъ",
                                            word_folded: "bogъ", relation: "inherited"),
                 Nabu::DictionaryReflex.new(lang_code: "fr.", word: "lait", attested: "dp. 1220",
                                            attested_year: 1220)]
    )
    loader.load([document], full: false)
    rows = @db[:dictionary_reflexes].order(:seq).select_map(%i[relation attested attested_year])
    assert_equal [["inherited", nil, nil], [nil, "dp. 1220", 1220]], rows
  end

  def test_reflexless_shelves_write_no_census
    load!
    assert_equal 0, @db[:language_names].count, "the TEI lexica carry no descendants data"
  end

  def census_snapshot(dictionary_id)
    @db[:language_names].where(dictionary_id: dictionary_id)
                        .select_map(%i[lang_code name occurrences]).sort
  end

  def test_revision_replaces_reflexes_wholesale
    loader.load([recon_document], full: false)
    entry = recon_document.entries.find { |e| e.entry_id == "bogъ:noun:2" }
    document = Nabu::DictionaryDocument.new(
      slug: "wiktionary-sla-pro", language: "sla-pro",
      title: "Wiktionary — Proto-Slavic", canonical_path: recon_document.canonical_path
    )
    document << Nabu::DictionaryEntry.new(
      entry_id: entry.entry_id, key_raw: entry.key_raw, language: entry.language,
      headword: entry.headword, headword_folded: entry.headword_folded,
      gloss: entry.gloss, body: entry.body,
      reflexes: [entry.reflexes.first]
    )
    report = loader.load([document], full: false)
    assert_equal 1, report.updated, "a reflex change is a content revision"
    rows = @db[:dictionary_reflexes].where(dictionary_entry_id: bog_row[:id]).all
    assert_equal 1, rows.size
    assert_equal 2, bog_row[:revision]
  end

  # -- P18-5, redirected by P19-1: the language-notes accretion writes
  # dossier SECTIONS through the LanguageShelf gateway (own-section
  # supersession, byte-idempotent) and refreshes the derived records --------------

  def noted_document(body: "IE-CoR variety: Test (modern)")
    document = Nabu::DictionaryDocument.new(
      slug: "noted", language: "ine", title: "Noted", canonical_path: "/x/noted.csv"
    )
    document << Nabu::DictionaryEntry.new(
      entry_id: "1", key_raw: "*x-", language: "ine", headword: "*x-",
      headword_folded: "x-", body: "root"
    )
    document.add_language_note(
      Nabu::DictionaryLanguageNote.new(lang_code: "xx", kind: "iecor", body: body, source: "iecor")
    )
    document
  end

  # P71-2: the loader takes the RESOLVED shelf dir (the caller asks
  # Config#source_workdir); the rig resolves it once here.
  def shelf_dir(root) = File.join(root, Nabu::LanguageShelf::SLUG)

  def rooted_loader(root)
    Nabu::Store::DictionaryLoader.new(db: @db, source: @source, ledger: @ledger,
                                      language_shelf_dir: shelf_dir(root))
  end

  def test_language_notes_accrete_as_dossier_sections_idempotently
    Dir.mktmpdir do |root|
      shelf = Nabu::LanguageShelf.new(dir: shelf_dir(root))
      rooted_loader(root).load([noted_document], full: false)
      section = shelf.load("xx").section("iecor")
      assert_equal "iecor", section.source
      assert_equal "IE-CoR variety: Test (modern)", section.body
      assert_equal section.body,
                   @db[:language_records].where(lang_code: "xx", kind: "iecor").get(:body),
                   "the derived record refreshes at accretion time"

      before = File.read(shelf.path_for("xx"))
      rooted_loader(root).load([noted_document], full: false)
      assert_equal before, File.read(shelf.path_for("xx")), "an unchanged body writes nothing"

      rooted_loader(root).load([noted_document(body: "IE-CoR variety: Test (revised)")], full: false)
      assert_equal "IE-CoR variety: Test (revised)", shelf.load("xx").section("iecor").body,
                   "a changed body supersedes the writer's own section"
      assert_equal 1, @db[:language_records].where(lang_code: "xx").count
      assert_equal 0, @ledger[:language_notes].count,
                   "the retiring ledger table is never written by the redirect"
    end
  end

  def test_language_notes_accretion_degrades_without_a_shelf_dir
    loader = Nabu::Store::DictionaryLoader.new(db: @db, source: @source, ledger: @ledger)
    report = loader.load([noted_document], full: false)
    assert_equal 1, report.added, "no corpus root: entries load, notes silently accrete nowhere"
    assert_equal 0, @db[:language_records].count
  end

  # -- P123-1: entry→entry cross-references -------------------------------------
  # (These tests sat below the class's `private` marker, where Minitest
  # never collects them; the marker now sits after them.)

  def xref(target, kind: "see")
    Nabu::DictionaryCrossref.new(kind: kind, label: "v. #{target}", target: target, target_folded: target)
  end

  def xr_entry(id, folded, crossrefs: [])
    Nabu::DictionaryEntry.new(entry_id: id, key_raw: id, language: "grc", headword: folded,
                              headword_folded: folded, body: "body #{id}", crossrefs: crossrefs)
  end

  def xr_document(path, *entries)
    document = Nabu::DictionaryDocument.new(slug: "xr-test", language: "grc", title: "XR",
                                            canonical_path: path)
    entries.each { |entry| document << entry }
    document
  end

  def xr_row(entry_id, target)
    from = @db[:dictionary_entries].where(entry_id: entry_id).get(:id)
    @db[:dictionary_crossrefs].where(dictionary_entry_id: from, target: target).first
  end

  def entry_row_id(entry_id) = @db[:dictionary_entries].where(entry_id: entry_id).get(:id)

  def test_crossrefs_resolve_only_a_unique_live_target_of_the_same_dictionary
    first = xr_document("/x/a.xml",
                        xr_entry("a", "alpha", crossrefs: [xref("beta"), xref("gamma"), xref("zeta"), xref("alpha")]),
                        xr_entry("b", "beta"))
    # the target loads from a LATER file of the same batch — resolution
    # runs after the whole load, so it still resolves
    second = xr_document("/x/b.xml", xr_entry("g1", "gamma"), xr_entry("g2", "gamma"))
    loader.load([first, second], full: false)

    assert_equal entry_row_id("b"), xr_row("a", "beta")[:to_entry_id]
    assert_nil xr_row("a", "gamma")[:to_entry_id], "an ambiguous homograph pointer is never guessed"
    assert_nil xr_row("a", "zeta")[:to_entry_id], "an absent headword stays verbatim"
    assert_nil xr_row("a", "alpha")[:to_entry_id], "an entry never resolves onto itself"
    assert_equal ["v. beta", "v. gamma", "v. zeta", "v. alpha"],
                 @db[:dictionary_crossrefs].where(dictionary_entry_id: entry_row_id("a"))
                                           .order(:seq).select_map(:label)
  end

  def test_a_withdrawn_target_unresolves_and_a_restored_one_resolves_again
    full = [xr_document("/x/a.xml", xr_entry("a", "alpha", crossrefs: [xref("beta")]), xr_entry("b", "beta"))]
    loader.load(full, full: true)
    assert_equal entry_row_id("b"), xr_row("a", "beta")[:to_entry_id]

    loader.load([xr_document("/x/a.xml", xr_entry("a", "alpha", crossrefs: [xref("beta")]))], full: true)
    assert_nil xr_row("a", "beta")[:to_entry_id]

    loader.load(full, full: true)
    assert_equal entry_row_id("b"), xr_row("a", "beta")[:to_entry_id]
  end

  # P124-3: an id-keyed pointer (AED's <ref target="tla…">) resolves by the
  # target's upstream entry_id, never by headword.
  def id_xref(target_id, kind: "root")
    Nabu::DictionaryCrossref.new(kind: kind, label: "#{kind} #{target_id}", target: target_id,
                                 target_id: target_id)
  end

  def test_id_keyed_crossrefs_resolve_by_entry_id_within_the_dictionary
    docs = [xr_document("/x/a.xml",
                        xr_entry("t1", "nfr", crossrefs: [id_xref("t2"), id_xref("t9"), id_xref("t1")]),
                        xr_entry("t2", "nfr"), xr_entry("t3", "t2"))]
    loader.load(docs, full: false)

    assert_equal entry_row_id("t2"), xr_row("t1", "t2")[:to_entry_id],
                 "the entry_id names the target even across a homograph headword"
    assert_nil xr_row("t1", "t9")[:to_entry_id], "an unheld id stays verbatim"
    assert_nil xr_row("t1", "t1")[:to_entry_id], "never onto itself"
    assert_equal "t2", xr_row("t1", "t2")[:target_id]
    assert_nil xr_row("t1", "t2")[:target_folded]
  end

  # P124-3: a cross-dictionary pointer names its target dictionary by slug
  # and resolves there by entry_id; an unheld dictionary leaves it verbatim.
  def test_cross_dictionary_crossrefs_resolve_by_id_in_the_named_dictionary
    across = Nabu::DictionaryCrossref.new(kind: "bdb", label: "BDB t2", target: "t2", target_id: "t2",
                                          to_dictionary: "xr-other")
    unheld = Nabu::DictionaryCrossref.new(kind: "twot", label: "TWOT 7", target: "7", target_id: "7",
                                          to_dictionary: "twot")
    home = xr_document("/x/a.xml", xr_entry("t1", "alpha", crossrefs: [across, unheld]), xr_entry("t2", "beta"))
    other = Nabu::DictionaryDocument.new(slug: "xr-other", language: "grc", title: "Other",
                                         canonical_path: "/x/b.xml")
    other << xr_entry("t2", "beta")
    loader.load([home, other], full: false)

    other_id = @db[:dictionaries].where(slug: "xr-other").get(:id)
    target = @db[:dictionary_entries].where(entry_id: "t2", dictionary_id: other_id).get(:id)
    from = @db[:dictionary_entries].exclude(dictionary_id: other_id).where(entry_id: "t1").get(:id)
    rows = @db[:dictionary_crossrefs].where(dictionary_entry_id: from).order(:seq).all
    assert_equal [target, nil], rows.map { |row| row[:to_entry_id] },
                 "the named dictionary's t2 (never the home shelf's); an unheld dictionary stays verbatim"
    assert_equal(%w[xr-other twot], rows.map { |row| row[:to_dictionary] })
  end

  def test_crossrefs_load_idempotently_and_revision_replaces_them_wholesale
    docs = [xr_document("/x/a.xml", xr_entry("a", "alpha", crossrefs: [xref("beta"), xref("gamma")]),
                        xr_entry("b", "beta"))]
    loader.load(docs, full: false)
    before = @db[:dictionary_crossrefs].order(:id).all
    report = loader.load(docs, full: false)
    assert_equal 2, report.skipped
    assert_equal before, @db[:dictionary_crossrefs].order(:id).all

    report = loader.load([xr_document("/x/a.xml", xr_entry("a", "alpha", crossrefs: [xref("beta")]))],
                         full: false)
    assert_equal 1, report.updated, "a crossref change is a content revision"
    assert_equal ["beta"], @db[:dictionary_crossrefs].where(dictionary_entry_id: entry_row_id("a"))
                                                     .select_map(:target)
  end

  # The entry-facet seam: annotations persist as canonical JSON (NULL when
  # the entry carries none), load idempotently, and move with a revision.
  def test_annotations_persist_null_when_absent_and_revise_with_the_entry
    labeled = Nabu::DictionaryEntry.new(entry_id: "a", key_raw: "a", language: "grc", headword: "alpha",
                                        headword_folded: "alpha", body: "body a",
                                        annotations: { "field" => %w[law Buddhism] })
    docs = [xr_document("/x/a.xml", labeled, xr_entry("b", "beta"))]
    loader.load(docs, full: false)
    assert_equal '{"field":["law","Buddhism"]}',
                 @db[:dictionary_entries].where(entry_id: "a").get(:annotations_json)
    assert_nil @db[:dictionary_entries].where(entry_id: "b").get(:annotations_json)

    assert_equal 2, loader.load(docs, full: false).skipped

    relabeled = labeled.with(annotations: { "field" => ["law"] })
    report = loader.load([xr_document("/x/a.xml", relabeled)], full: false)
    assert_equal 1, report.updated, "an annotation change is a content revision"
    assert_equal '{"field":["law"]}', @db[:dictionary_entries].where(entry_id: "a").get(:annotations_json)
  end

  # --- the entry-grain parse breaker (the passage Loader's twin) -------------

  # The Lewis & Short file (4 held entries) stops parsing. Under the
  # production limits (min(50, max(10, 20% of 8 held)) = 10) four newly
  # failing entries are ordinary churn: the full load withdraws them and
  # names the count apart from the withdrawal total.
  def test_a_newly_quarantined_file_below_the_breaker_limit_withdraws_its_entries
    load!
    report = loader.load_from(failing_adapter("lexica:lewis-short:lat.ls.perseus-eng2.xml"), workdir: @workdir)

    assert_equal [1, 4, 4, 0], report.to_h.values_at(:errored, :withdrawn, :parse_withdrawn, :parse_held)
    refute report.parse_breaker_tripped?
    assert_equal 4, @db[:dictionary_entries].where(withdrawn: true).count
  end

  # Above the limit (shrunk here: floor 1 → limit 1.6 of 8 held) NOTHING
  # is withdrawn: every held entry stays served, the report carries the
  # kept count (so the rebuild leaves the source unstamped) and the loud
  # line names the accept command.
  def test_a_tripped_breaker_keeps_every_held_entry_and_says_so
    load!
    report = shrunk_loader.load_from(failing_adapter("lexica:lewis-short:lat.ls.perseus-eng2.xml"),
                                     workdir: @workdir)

    assert_equal [1, 0, 0, 4], report.to_h.values_at(:errored, :withdrawn, :parse_withdrawn, :parse_held)
    assert report.parse_breaker_tripped?
    assert_equal 0, @db[:dictionary_entries].where(withdrawn: true).count, "every held entry stays served"
    line = report.parse_withdrawal_messages("lexica", noun: "entr(ies)").find { |l| l.start_with?("PARSE BREAKER") }
    assert_match(/PARSE BREAKER: 4 held entr\(ies\) now fail to parse/, line)
    assert_includes line, "bin/nabu sync lexica --parse-only --force"
    kept = @db[:provenance].where(event: "quarantined").select_map(:params_json).map { |j| JSON.parse(j) }
    assert_equal(["parse-breaker"], kept.map { |params| params["kept"] })
  end

  # The operator's acceptance (sync --force) withdraws whatever the count.
  def test_accepting_parse_withdrawals_overrides_the_breaker
    load!
    accepting = Nabu::Store::DictionaryLoader.new(db: @db, source: @source, ledger: @ledger,
                                                  parse_breaker: tiny_breaker, accept_parse_withdrawals: true)
    report = accepting.load_from(failing_adapter("lexica:lewis-short:lat.ls.perseus-eng2.xml"), workdir: @workdir)

    assert_equal [4, 4, 0], report.to_h.values_at(:withdrawn, :parse_withdrawn, :parse_held)
  end

  # A clean pass (no file failed) is the upstream-gone sweep, never the
  # breaker's business: a full load of one document withdraws the other
  # seven even under the shrunk limits.
  def test_the_breaker_is_inert_when_no_file_failed
    load!
    report = shrunk_loader.load([modified_document], full: true)

    assert_equal [7, 0, 0], report.to_h.values_at(:withdrawn, :parse_withdrawn, :parse_held)
  end

  # --- rolled-back files count nothing ---------------------------------------

  # A held LSJ file gains a colliding entry AFTER its two unchanged ones:
  # the file rolls back as one unit, so its two reached entries never
  # committed a skip — only the other files' six entries count.
  def test_a_rolled_back_file_contributes_nothing_to_the_counts
    load!
    parsed = @adapter.discover(@workdir).map { |ref| @adapter.parse(ref) }
    target = parsed.find { |doc| doc.entries.any? { |e| e.entry_id == "n67485" } }
    squatter = Nabu::Store::Dictionary.create(slug: "squatter", source_id: @source.id, title: "S", language: "grc")
    @db[:dictionary_entries].insert(
      dictionary_id: squatter.id, urn: "urn:nabu:dict:lsj:zz-new", entry_id: "zz", key_raw: "x",
      headword: "x", headword_folded: "x", body: "x", content_sha256: "x", revision: 1, withdrawn: true
    )
    revised = Nabu::DictionaryDocument.new(slug: target.slug, language: target.language,
                                           title: target.title, canonical_path: target.canonical_path)
    target.entries.each { |entry| revised << entry }
    revised << Nabu::DictionaryEntry.new(entry_id: "zz-new", key_raw: "νέος", language: "grc", headword: "νέος",
                                         headword_folded: "νεοσ", gloss: "new", body: "νέος new", citations: [])

    report = loader.load(parsed.map { |doc| doc.equal?(target) ? revised : doc }, full: false)

    assert_equal [0, 0, 6, 1], report.to_h.values_at(:added, :updated, :skipped, :errored)
  end

  # A re-pinned dictionary atticks its whole previous tree, so every live
  # letter file has an attic twin and the loader asks provenance "already
  # journaled superseded?" for each. Those rows carry no document, passage or
  # entry id, so no index serves the probe: on the live catalogue every probe
  # was a scan of millions of rows. The loader now reads the source's
  # superseded journal ONCE per load (lazily, only when a twin turns up) and
  # answers every twin from that set — pinned by the number of provenance
  # reads, not by seconds.
  def test_superseded_twins_cost_one_provenance_read_per_load
    twins = %w[a b c d].map { |id| Nabu::DocumentRef.new(source_id: "lexica", id: "twin-#{id}", path: ".attic/#{id}.xml") }
    adapter = twin_adapter(twins)

    reads = capture_provenance_reads { loader.load_from(adapter, workdir: @workdir) }
    assert_equal 1, reads.size, "one read of the superseded journal, not one per twin: #{reads}"
    assert_equal 4, superseded_rows.count

    reads = capture_provenance_reads { loader.load_from(adapter, workdir: @workdir) }
    assert_equal 1, reads.size
    assert_equal 4, superseded_rows.count, "steady state journals nothing twice"
  end

  def test_no_twins_no_provenance_read
    reads = capture_provenance_reads { loader.load_from(twin_adapter([]), workdir: @workdir) }
    assert_empty reads
  end

  private

  def tiny_breaker = Nabu::Store::Loader::ParseBreaker.new(floor: 1, share: 0.2, cap: 50)

  def shrunk_loader
    Nabu::Store::DictionaryLoader.new(db: @db, source: @source, ledger: @ledger, parse_breaker: tiny_breaker)
  end

  # The real Lexica adapter with the named refs failing to parse — the
  # parser-regression shape the breaker guards.
  def failing_adapter(*ref_ids)
    adapter = Nabu::Adapters::Lexica.new
    real_parse = adapter.method(:parse)
    adapter.define_singleton_method(:parse) do |ref|
      raise Nabu::ParseError, "#{ref.id}: regressed" if ref_ids.include?(ref.id)

      real_parse.call(ref)
    end
    adapter
  end

  # The fixture μῆνις entry with its body replaced — a real model object, the
  # store-level testing seam (no fake TEI involved).
  def modified_document
    parsed = @adapter.discover(@workdir)
                     .map { |ref| @adapter.parse(ref) }
                     .find { |doc| doc.entries.any? { |e| e.entry_id == "n67485" } }
    entry = parsed.entries.find { |e| e.entry_id == "n67485" }
    document = Nabu::DictionaryDocument.new(slug: parsed.slug, language: parsed.language,
                                            title: parsed.title, canonical_path: parsed.canonical_path)
    document << Nabu::DictionaryEntry.new(
      entry_id: entry.entry_id, key_raw: entry.key_raw, language: entry.language,
      headword: entry.headword, headword_folded: entry.headword_folded,
      gloss: entry.gloss, body: "changed body", citations: []
    )
    document
  end

  def superseded_rows = @db[:provenance].where(event: "superseded", tool: "nabu-dictionary-loader")

  # The real Lexica adapter whose attic walk reports +twins+ as superseded.
  def twin_adapter(twins)
    adapter = Nabu::Adapters::Lexica.new
    real = adapter.method(:discover_with_attic)
    adapter.define_singleton_method(:discover_with_attic) do |workdir, on_superseded:|
      twins.each { |ref| on_superseded.call(ref) }
      real.call(workdir, on_superseded: on_superseded)
    end
    adapter
  end

  # The SELECT statements against provenance that +block+ issues.
  def capture_provenance_reads
    reads = []
    sink = Object.new
    sink.define_singleton_method(:info) do |message|
      sql = message.sub(/\A\([\d.]+s\)\s*/, "")
      reads << sql if sql.match?(/\ASELECT\b.*\bFROM `provenance`/m)
    end
    %i[debug warn error].each { |level| sink.define_singleton_method(level) { |_message| nil } }
    @db.loggers << sink
    yield
    reads
  ensure
    @db.loggers.delete(sink)
  end

  def snapshot
    [@db[:dictionary_entries].order(:id).select_map(%i[entry_id content_sha256 revision withdrawn]),
     @db[:dictionary_citations].count]
  end
end
