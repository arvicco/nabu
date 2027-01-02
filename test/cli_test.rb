# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "stringio"
require "zlib"

# A TestAdapter whose #fetch succeeds WITHOUT any network: the quickstart rig
# (P18-2). The canonical dir already holds the fixture files, so fetch is a
# no-op that returns a pinned sha, and the rest of the sync path (load, index,
# ledger pin) runs for real.
class QuickstartFetchAdapter < TestAdapter
  def fetch(_workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
    Nabu::FetchReport.new(sha: "deadbeefcafe", fetched_at: Time.now)
  end
end

# The re-acquisition rig (P44-i1 --redownload): fetch MATERIALIZES the two
# fixture docs — so a wiped canonical tree round-trips through a real
# re-download exactly as a live fetcher would.
class RedownloadFetchAdapter < TestAdapter
  def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
    FileUtils.mkdir_p(workdir)
    slug = File.basename(workdir)
    # The same two files the quickstart env pre-places, byte-identical: a
    # re-download of an unchanged upstream re-materializes the same tree.
    File.write(File.join(workdir, "#{slug}-one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
    File.write(File.join(workdir, "#{slug}-two.txt"), "Odyssey\nἄνδρα\n")
    Nabu::FetchReport.new(sha: "deadbeefcafe", fetched_at: Time.now)
  end
end

# The partial-failure rig: fetch always raises, as an unreachable upstream
# would (Nabu::FetchError aborts THIS source's sync, never the batch).
class QuickstartFailingAdapter < TestAdapter
  def fetch(_workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
    raise Nabu::FetchError, "upstream unreachable (rigged)"
  end
end

class CLITest < Minitest::Test
  include ClassTemplateFiles

  # Run the Thor CLI in-process (never shell out to bin/nabu). Returns the
  # captured [stdout, stderr, exit_status]. exit_status is nil when the CLI
  # returned normally without calling exit.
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

  def test_version_prints_version_to_stdout
    out, _err, status = run_cli(["version"])
    assert_equal "#{Nabu::VERSION}\n", out
    assert_nil status, "version should not signal failure"
  end

  def test_reconstruct_verify_against_rejects_a_foreign_manifest_schema
    Dir.mktmpdir do |dir|
      path = File.join(dir, "manifest.yml")
      File.write(path, "schema: 2\nsources: {}\n")
      _out, err, status = run_cli(["reconstruct", "verify", "--against", path])
      assert_equal 1, status
      assert_match(/--against: .*manifest schema 2 — reconstruct verify expects schema 1/, err)
    end
  end

  def test_dash_dash_help_after_a_command_shows_its_help_not_execution
    # Owner report 2026-07-18: `nabu search --help` reached FTS5 as the
    # literal query (raw backtrace). A help flag right after a command name
    # must route to that command's help, for every command.
    out, _err, status = run_cli(%w[search --help])
    assert_match(/Usage:/, out)
    assert_match(/search/, out)
    assert_nil status

    out, = run_cli(%w[show -h])
    assert_match(/Usage:/, out)
  end

  def test_help_lists_all_commands
    out, _err, _status = run_cli(["help"])
    %w[version quickstart sync status rebuild verify search show export define etym].each do |command|
      assert_match(/\b#{command}\b/, out, "help output should list #{command}")
    end
  end

  # migrate-local is a one-time P71 instance migration: off the help
  # listing (every `nabu --help` read paid a line for it), still callable —
  # the legacy-config refusals still name it as the fix.
  def test_help_hides_the_internal_migrate_local_command
    out, _err, _status = run_cli(["help"])
    refute_match(/migrate-local/, out)
    assert Nabu::CLI.all_commands.key?("migrate_local"), "hidden, not removed"
  end

  def test_migrate_local_moves_the_vectors_store_and_says_so_in_one_line
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p([File.join(root, "config"), File.join(root, "db")])
      File.write(File.join(root, "db", "vectors.sqlite3"), "vectors")
      Nabu::VectorsHome.holders = ->(_paths) { [] }
      saved = ENV.to_h.slice("NABU_ROOT", "NABU_CONFIG")
      ENV["NABU_ROOT"] = root
      ENV["NABU_CONFIG"] = File.join(root, "config", "nabu.yml")
      out, _err, status = run_cli(["migrate-local"])
      assert_nil status
      assert_equal "moved   db/vectors.sqlite3 -> local/vectors.sqlite3\n", out
      assert_path_exists File.join(root, "local", "vectors.sqlite3")
    ensure
      %w[NABU_ROOT NABU_CONFIG].each { |key| saved&.key?(key) ? ENV[key] = saved[key] : ENV.delete(key) }
      Nabu::VectorsHome.holders = nil
    end
  end

  def test_exit_on_failure_is_enabled
    assert Nabu::CLI.exit_on_failure?
  end

  # -- inline subcommand help (owner UX) -----------------------------------
  # `nabu help <command>` must teach the command, not just name it: query
  # syntax, real urn shapes, worked examples. Anchors only — prose may move.

  def test_help_search_documents_syntax_filters_and_examples
    out, _err, _status = run_cli(%w[help search])
    assert_match(/implicit AND/, out, "must state the multi-term semantics")
    assert_match(/μῆνιν/, out, "must show the diacritic-folding promise")
    assert_match(/prefix/, out, "must document the * prefix form")
    assert_match(%r{OR/NOT are not supported}i, out, "must be honest about booleans")
    assert_match(/Examples:/, out)
    assert_match(/--lang/, out)
    assert_match(/--exact/, out, "must document the glyph-literal escape hatch")
    assert_match(/学 finds 學|弁 finds 辨/, out, "must state the reform-fold default it opts out of")
  end

  def test_help_show_documents_urn_shapes_and_full_urn
    out, _err, _status = run_cli(%w[help show])
    assert_match(/provenance/, out, "must explain the passage view")
    assert_match(/:suffixes/, out, "must explain the document listing form")
    assert_match(/--full-urn/, out)
    assert_match(/urn:cts:greekLit:/, out, "must show a real CTS urn shape")
    assert_match(/restart block/, out, "must explain papyri :b<k> segments")
    assert_match(/Examples:/, out)
  end

  def test_help_show_documents_parallel_with_an_example
    out, _err, _status = run_cli(%w[help show])
    assert_match(/STATED PARALLELS/, out, "must explain the parallels a source states")
    assert_match(/sn56\.11:2\.1 --parallel xct/, out, "must show the stated-parallel example")
    assert_match(/--parallel/, out)
    assert_match(/citation suffix/, out, "must explain the alignment rule")
    assert_match(/--parallel\b.*\n?.*eng/, out, "must show a worked --parallel example")
    assert_match(/one-sided|only in/i, out, "must be honest about unmatched suffixes")
  end

  def test_help_show_documents_range_syntax_with_a_papyri_example
    out, _err, _status = run_cli(%w[help show])
    assert_match(/RANGE|range/, out, "must document the range syntax")
    assert_match(/1\.1-1\.10/, out, "must show a CTS range example")
    assert_match(/:1-b2:2|:b2:/, out, "must show a papyri cross-block range example")
    assert_match(/inclusive/i, out, "must state the endpoints are inclusive")
  end

  # The command line shows every licence class; the assistant tools
  # withhold the private-research and restricted ones unless a call asks
  # for them explicitly, and the front end can never ask (architecture
  # §9, §9a). The
  # help says so in plain words, so the difference reads as intended.
  def test_help_search_says_the_command_line_shows_every_licence_class
    out, _err, _status = run_cli(%w[help search])
    assert_match(/Every licence class prints here/, out)
    assert_match(/assistant tools withhold those two classes unless a\s+call asks for them explicitly/, out)
    assert_match(/Nabu Server never\s+shows them/, out)
  end

  def test_help_search_mentions_translations
    out, _err, _status = run_cli(%w[help search])
    assert_match(/translation/i, out, "must say eng translations are searchable when ingested")
    assert_match(/--lang eng/, out)
  end

  def test_help_search_documents_lemma_search_with_a_real_example
    out, _err, _status = run_cli(%w[help search])
    assert_match(/--lemma/, out)
    assert_match(/treebank/i, out, "must scope --lemma to the gold treebanks")
    assert_match(/--lemma λέγω/, out, "must show a worked Greek example")
    assert_match(/εἶπας/, out, "must show the suppletive payoff — forms no text query reaches")
    assert_match(/replaces the text query/i, out, "must be honest that --lemma and a query don't combine")
  end

  # P11-4 (+P12-3): `nabu define` help must teach the shelf, the folding
  # promise, the citation-resolution behavior, and worked examples in all
  # three languages — including the OE ASCII-folding promise (aethele finds
  # æðele).
  def test_help_define_documents_the_dictionary_shelf
    out, _err, _status = run_cli(%w[help define])
    assert_match(/LSJ/, out)
    assert_match(/Lewis & Short/, out)
    assert_match(/Bosworth-Toller/, out)
    assert_match(/Wiktionary/, out, "must document the OCS shelf (P13-10)")
    assert_match(/μηνις finds μῆνις/, out, "must show the diacritic-folding promise")
    assert_match(/aethele finds æðele/, out, "must show the OE ASCII-folding promise")
    assert_match(/nabu show <urn>/, out, "must teach the resolved-citation handoff")
    assert_match(/Monier-Williams/, out, "must document the Sanskrit shelf (P17-4)")
    assert_match(/--lang grc\|lat\|ang\|san\|chu/, out)
    assert_match(/nabu define virtus/, out, "must show a Latin example")
    assert_match(/nabu define amsa/, out, "must show the SLP1-transcode Sanskrit example")
  end

  # P14-1: `nabu etym` help must teach the walk (attested → proto →
  # cognates), the asterisk convention, the romanization bridge, and worked
  # examples on the demo chains.
  def test_help_etym_documents_the_reconstruction_walk
    out, _err, _status = run_cli(%w[help etym])
    assert_match(/Proto-Slavic/, out)
    assert_match(/Proto-Indo-European/, out)
    assert_match(/Proto-Germanic/, out)
    assert_match(/attestation count/i, out, "must promise corpus counts")
    assert_match(/\*bogъ/, out, "must show the asterisk convention")
    assert_match(/guþ/, out, "must show the romanization bridge example")
    assert_match(/nabu etym богъ/, out, "must show the OCS worked example")
    assert_match(/bhewgh/, out, "P14-10: must teach the ASCII bare-form fallback")
    assert_match(/'\*kaisaraz'/, out, "P14-10: shell star examples must be quoted")
    assert_match(/no reconstruction\s+path in the crosswalk/, out,
                 "P24-2: must teach the dictionary-shelf fallback")
  end

  def test_help_define_documents_the_reconstruction_shelves
    out, _err, _status = run_cli(%w[help define])
    assert_match(/sla-pro\|ine-pro\|gem-pro/, out, "the widened --lang gate")
    assert_match(/define '\*bogъ'/, out, "must show the quoted asterisk example (zsh globs bare *)")
  end

  # -- P14-11: --long expands the truncated reflex/cognate lists ------------
  # The truncations in the define/etym renderers are print_reflexes' "other
  # reflexes (not attested here)" cap (first 10 inline + "… and N more") and
  # print_resolved_citations' cap (P34-4, tested with the TLS shelf below). The
  # *zima fixture entry names 26 non-attested reflexes, so the cap fires by
  # default and --long must expand every one, grouped by language. The
  # attested list is already unbounded, so it needs no flag.

  # P47-r1 (owner report off live elephantine: "--random --parallel …
  # doesn't work at all"): the flags now COMPOSE — draw originals until one
  # carries a parallel sibling, render the paired view. Translations never
  # appear on the left (the sampler excludes them); a scope with no
  # siblings says so honestly instead of silently dropping --parallel.
  def test_show_random_parallel_draws_an_original_and_renders_the_pairing
    with_sibling_corpus do |config|
      out, err, status = with_config(config) { run_cli(%w[show --random --source elephantine --parallel]) }
      assert_nil status, "stderr: #{err}"
      assert_match(/parallel: urn:nabu:elephantine:d1-en/, out,
                   "the drawn original renders WITH its English sibling")
      assert_match(/paired/, out)
      refute_match(/^urn:nabu:elephantine:d1-en:/, out.lines.first.to_s,
                   "the left side is always the original, never the translation")
    end
  end

  def test_show_random_parallel_without_siblings_reports_honestly
    with_sibling_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show --random --source lone --parallel]) }
      assert_nil status
      assert_match(/no parallel-bearing draw/, out,
                   "a scope with no siblings says so — never a silent plain draw")
    end
  end

  # P123-1: define renders cross-references — a resolved pointer names its
  # target entry (one `nabu show` away), an unresolved one stays text.
  def test_define_renders_resolved_and_verbatim_cross_references
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define *gudą]) }
      assert_nil status
      assert_match(/^cross-references:$/, out)
      assert_match(/^ {2}related gudjô \(related\) → gudjô urn:nabu:dict:wiktionary-gem-pro:gudjô:noun$/, out)
      assert_match(/^ {2}\S.* \((related|synonym|antonym)\)$/, out, "an unresolved pointer renders as plain text")
    end
  end

  # P124-3: a cross-DICTIONARY pointer renders with the other shelf's urn
  # (hebrew-lexicon -> bdb); an unheld dictionary's (TWOT) stays text.
  def test_define_renders_cross_dictionary_pointers
    with_hebrew_lexicon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define ברא]) }
      assert_nil status
      assert_match(/^ {2}BDB b\.cw\.aa \(bdb\) → \S+ urn:nabu:dict:bdb:b\.cw\.aa$/, out)
      assert_match(/^ {2}TWOT 278 \(twot\)$/, out)
    end
  end

  # The define → reference-scan bridge on the card: the BDB print page
  # resolves through config/scan_anchors.yml to the held scan's leaf
  # passage; the `show` card of the same entry urn prints the same line.
  def test_define_card_anchors_bdb_pages_to_the_held_scan
    with_hebrew_lexicon_shelf do |config|
      write_bdb_scan_anchors(config)
      shelve_bdb_scan(config, leaves: [151])
      out, _err, status = with_config(config) { run_cli(%w[define ברא]) }
      assert_nil status
      assert_match(/^reference scans \(nabu show <urn>\):$/, out)
      assert_match(/^ {2}BDB p\. 135 → urn:nabu:local-library:dictionaries:bdb-1906:p151 \(scan leaf 151\)$/, out)

      shown, _err, status = with_config(config) { run_cli(%w[show urn:nabu:dict:bdb:b.cw.aa]) }
      assert_nil status
      assert_match(/^ {2}BDB p\. 135 → urn:nabu:local-library:dictionaries:bdb-1906:p151 \(scan leaf 151\)$/, shown)
    end
  end

  # Desk law: an absent scan is a hint line, never an error or a scan.
  def test_define_card_hints_when_the_scan_is_not_held
    with_hebrew_lexicon_shelf do |config|
      write_bdb_scan_anchors(config)
      out, _err, status = with_config(config) { run_cli(%w[define ברא]) }
      assert_nil status
      assert_match(
        /^ {2}BDB p\. 135 → scan not held — urn:nabu:local-library:dictionaries:bdb-1906 is not in this catalog/, out
      )
    end
  end

  # No table in the config dir: the lane is off, the card unchanged.
  def test_define_card_without_scan_anchors_prints_no_scan_section
    with_hebrew_lexicon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define ברא]) }
      assert_nil status
      refute_match(/reference scans/, out)
    end
  end

  def write_bdb_scan_anchors(config)
    FileUtils.mkdir_p(config.config_dir)
    File.write(File.join(config.config_dir, "scan_anchors.yml"), <<~YAML)
      works:
        bdb:
          title: BDB
          pattern: '\\ABDB p\\. (?<page>\\d+)\\z'
          item: urn:nabu:local-library:dictionaries:bdb-1906
          leaf_offset: 16
    YAML
  end

  def shelve_bdb_scan(config, leaves:)
    db = Nabu::Store.connect(config.catalog_path)
    Nabu::Store.setup!(db)
    library = Nabu::Store::Source.create(slug: "local-library", name: "Library",
                                         adapter_class: "Nabu::Adapters::LocalLibrary",
                                         license_class: "research_private")
    doc = Nabu::Store::Document.create(source_id: library.id, urn: "urn:nabu:local-library:dictionaries:bdb-1906",
                                       title: "BDB 1906", language: "eng", content_sha256: "x", revision: 1,
                                       withdrawn: false)
    leaves.each do |leaf|
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:p#{leaf}", sequence: leaf, language: "eng",
                                  text: "p", text_normalized: "p", content_sha_raw: "x", revision: 1)
    end
    db.disconnect
  end

  # define --facet NAME=PATTERN: the dictionary-entry facet surface narrows
  # the lookup (JMdict's domain labels, projected under the shipped config).
  def test_define_facet_narrows_to_tagged_entries
    with_edrdg_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define プロ --facet domain=medicine]) }
      assert_nil status
      assert_match(/urn:nabu:dict:jmdict:2860641/, out)

      out, _err, status = with_config(config) { run_cli(%w[define プロ --facet domain=law]) }
      assert_nil status
      refute_match(/urn:nabu:dict:jmdict:2860641/, out, "a non-matching domain filters the entry out")
      assert_match(/domain=law/, out, "the miss names the active facet filter")
    end
  end

  # The card prints the entry's OWN facets (one compact line, the search
  # card's "facets:" idiom) — read through the entry_id index.
  def test_define_card_prints_the_entry_s_facets
    with_edrdg_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define プロ]) }
      assert_nil status
      assert_match(/^ {2}facets: (?:\S.* · )?domain=medicine(?: · .*)?$/, out)
    end
  end

  # Desk-commands rule: a catalog without the entry_id index (migration 049
  # not yet applied — read surfaces never migrate) hints honestly instead of
  # scanning the pair table.
  def test_define_card_hints_when_the_entry_facet_index_is_missing
    with_edrdg_shelf do |config|
      db = Nabu::Store.connect(config.catalog_path)
      db.alter_table(:entry_facets) { drop_index :entry_id }
      db.disconnect
      out, _err, status = with_config(config) { run_cli(%w[define プロ]) }
      assert_nil status
      assert_match(/^ {2}facets: not indexed in this catalog yet — the next sync or rebuild migrates it$/, out)
    end
  end

  def test_define_malformed_facet_exits_one
    _out, err, status = run_cli(%w[define プロ --facet domain])
    assert_equal 1, status
    assert_match(/--facet takes NAME=PATTERN/, err)
  end

  def with_edrdg_shelf
    Dir.mktmpdir("nabu-cli-edrdg") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.create(slug: "edrdg", name: "EDRDG", adapter_class: "Nabu::Adapters::Edrdg",
                                          license_class: "attribution")
      Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                   .load_from(Nabu::Adapters::Edrdg.new,
                                              workdir: Nabu::TestSupport.fixtures("edrdg"))
      map = Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
      Nabu::Store::EntryFacetBuilder.rebuild!(catalog: db, facet_map: map)
      db.disconnect
      yield config
    end
  end

  def with_hebrew_lexicon_shelf
    Dir.mktmpdir("nabu-cli-hebrew") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.create(
        slug: "hebrew-lexicon", name: "OSHB Hebrew Lexicon",
        adapter_class: "Nabu::Adapters::HebrewLexicon", license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                   .load_from(Nabu::Adapters::HebrewLexicon.new,
                                              workdir: Nabu::TestSupport.fixtures("hebrew-lexicon"))
      db.disconnect
      yield config
    end
  end

  def test_show_resolves_the_urn_define_prints
    with_recon_shelf do |config|
      out, = with_config(config) { run_cli(%w[define *zima]) }
      urn = out[/urn:nabu:dict:\S+/]
      refute_nil urn, "define prints the entry urn"
      shown, _err, status = with_config(config) { run_cli(["show", urn]) }
      assert_nil status
      assert_match(/zima/, shown, "show renders the entry define invited (owner repro 2026-07-15)")
      assert_match(/#{Regexp.escape(urn)}/, shown)
    end
  end

  # P46-r6 (owner report 2026-07-26, off a WOLD hit: "definition carries no
  # language code(s). It should"): the define header names the entry's
  # language, the etym-entry style — obvious for LSJ, load-bearing for the
  # multi-language shelves (WOLD's 41 vocabularies, the recon shelves).
  def test_define_header_carries_the_entry_language_code
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define *zima]) }
      assert_nil status
      assert_match(/\*zima \[sla-pro\] — /, out,
                   "the headword line names the entry's language before the shelf title")
    end
  end

  # The etymon line: an entry's typed UP edges (inherited / derived /
  # borrowed — the kaikki etymology templates) read as one compact ascent
  # under the headword, each arrow labeled with its relation.
  def test_define_prints_the_etymon_ascent_compactly
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define *suka]) }
      assert_nil status
      assert_match(/^ {2}etymon: ←\(inherited\) \*śaukāˀ \[ine-bsl-pro\] ←\(inherited\) \*ḱowk-eh₂ \[ine-pro\] /, out)
      assert_match(/←\(derived\) \*sewH- \[ine-pro\]$/, out)

      out, = with_config(config) { run_cli(%w[define *zima]) }
      refute_match(/etymon:/, out, "an entry stating no etymology prints no line")
    end
  end

  def test_define_long_lists_the_ascent_one_step_per_line_with_held_urns
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(["define", "*bogъ", "--long"]) }
      assert_nil status
      assert_match(/^etymon \(stated ascent\):$/, out)
      assert_match(/^ {2}←\(derived\) \*bʰeh₂g- \[ine-pro · .+\] {2}urn:nabu:dict:wiktionary-ine-pro:bʰeh₂g-:root$/,
                   out, "a held etymon names its entry — one nabu show away")
    end
  end

  # --dictionary keeps one shelf: the Proto-Slavic entry answers from its
  # own dictionary, and a shelf that does not hold the headword misses.
  def test_define_dictionary_keeps_one_shelf
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(["define", "*bogъ", "--dictionary", "wiktionary-sla-pro"]) }
      assert_nil status
      assert_match(/urn:nabu:dict:wiktionary-sla-pro:/, out)
      out, = with_config(config) { run_cli(["define", "*bogъ", "--dictionary", "wiktionary-ine-pro"]) }
      refute_match(/urn:nabu:dict:wiktionary-sla-pro:/, out)
      assert_match(/searched dictionary wiktionary-ine-pro only/, out, "the miss names the scope it searched")
      refute_match(/the shelf holds/, out, "a scoped miss does not list the whole shelf's languages")
    end
  end

  # --dictionary takes the name in any case, and an unknown name is refused
  # with its nearest names — never an empty "no entry" that hides the typo.
  def test_define_dictionary_resolves_names_and_refuses_unknown_ones_with_the_nearest
    with_recon_shelf do |config|
      out, err, status = with_config(config) { run_cli(["define", "*bogъ", "--dictionary", "Wiktionary-SLA-Pro"]) }
      assert_nil status, err
      assert_match(/urn:nabu:dict:wiktionary-sla-pro:/, out)

      _out, err, status = with_config(config) { run_cli(["define", "*bogъ", "--dictionary", "wiktionary-sla"]) }
      assert_equal 1, status
      assert_match(/\Adefine: unknown dictionary "wiktionary-sla" — nearest: wiktionary-sla-pro/, err)
    end
  end

  def test_etym_prints_the_etymon_ascent_under_each_entry
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym *suka]) }
      assert_nil status
      assert_match(/^ {2}etymon: ←\(inherited\) \*śaukāˀ \[ine-bsl-pro\] /, out)
    end
  end

  def test_define_reflexes_are_capped_by_default
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define *zima]) }
      assert_nil status
      assert_match(/other reflexes \(not attested here\): /, out)
      assert_match(/… and 16 more/, out, "the 16-past-10 tail is summarised, not listed")
      refute_match(/grouped by language/, out, "compact is the default (house rule)")
      refute_match(/\[dsb\]/, out, "a tail language must not appear in the capped form")
    end
  end

  def test_define_long_expands_every_reflex_grouped_by_language
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define *zima --long]) }
      assert_nil status
      assert_match(/other reflexes \(not attested here\) — all 26, grouped by language:/, out)
      refute_match(/ more$/, out, "nothing is elided under --long")
      # A language from the truncated tail is now present, on its own group
      # line — named inline from the derived census (P18-4).
      assert_match(/^ {2}\[dsb · Lower Sorbian\] zyma$/, out, "the capped-away Lower Sorbian reflex now shows, named")
      # Multiple forms of one language collapse onto that language's line.
      assert_match(/^ {2}\[cu · Old Church Slavonic\] .*,.*$/, out, "Old Church Slavonic's two forms share one line")
    end
  end

  def test_etym_cognates_are_capped_by_default
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym *zima]) }
      assert_nil status
      assert_match(/… and 16 more/, out, "the direct-lookup cognate list caps like define")
      refute_match(/grouped by language/, out)
    end
  end

  def test_etym_long_expands_every_cognate_grouped_by_language
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym *zima --long]) }
      assert_nil status
      assert_match(/other reflexes \(not attested here\) — all 26, grouped by language:/, out)
      assert_match(/^ {2}\[dsb · Lower Sorbian\] zyma$/, out, "grouped headers name the code inline (P18-4)")
      refute_match(/ and \d+ more$/, out)
    end
  end

  # -- P34-4: TLS attestation citations on the define render ------------------
  # The fixture 棄 carries 7 attestation citations; with 論語 held (page
  # 005:22a as a passage) and 孟子 held document-only, 5 resolve — one at
  # page grain, four at document grain (the Define fallback) — and the two
  # CH-text rows stay honestly unresolved (absent from the resolved list).

  def test_define_resolves_tls_attestations_at_page_and_document_grain
    with_tls_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define 棄]) }
      assert_nil status
      assert_match(/resolved citations \(in this corpus — nabu show <urn>\):/, out)
      assert_match(/論語 005-22a\.4 「棄而違之。」 · sense uuid-5e2b1efe.* → urn:nabu:kanripo:KR1h0004:005:22a/,
                   out, "the page probe hits the held 論語 passage")
      assert_match(/孟子 001-6a\.7 「棄甲曳兵而走。」 · sense uuid-8f745d61.* → urn:nabu:kanripo:KR1h0001$/,
                   out, "孟子 is held document-only — the fallback resolves to the text")
      refute_match(/說苑.*→/, out, "the CH-text attestations resolve to nothing — never invented")
    end
  end

  # P34-r2 (gate find, 2026-07-20): with the CJK shelves live, a Han headword
  # matches 6+ dictionaries and DEFAULT_LIMIT=5 silently hid the rest —
  # `define 棄` never showed tls-words (slug-alphabetical order, truncated
  # without a word). The cap must announce itself, and --long must lift it.
  def test_define_shelf_cap_announces_truncation_and_long_lifts_it
    with_tls_shelf do |config|
      db = Nabu::Store.connect(config.catalog_path)
      filler = Nabu::Store::Source.create(
        slug: "filler", name: "Filler", adapter_class: "X", license_class: "attribution"
      )
      5.times do |n|
        dict_id = db[:dictionaries].insert(
          source_id: filler.id, slug: format("aaa-%<n>d", n: n), title: format("Filler %<n>d", n: n),
          language: "lzh"
        )
        db[:dictionary_entries].insert(
          dictionary_id: dict_id, entry_id: format("f%<n>d", n: n), urn: format("urn:nabu:dict:aaa-%<n>d:f%<n>d", n: n),
          key_raw: "棄", headword: "棄", headword_folded: "棄", gloss: "filler", body: "filler",
          content_sha256: "x", withdrawn: false
        )
      end
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[define 棄]) }
      assert_nil status
      refute_match(/urn:nabu:dict:tls-words:/, out, "the entry cap truncates tls-words' body out")
      assert_match(/^ {4}\d\. .* · tls-words$/, out, "the overview still names every dictionary holding the headword")
      assert_match(/… 1 more entry matches \(--long shows all; --limit raises the cap\)/, out,
                   "silent truncation is the defect under test")

      long_out, _err2, long_status = with_config(config) { run_cli(%w[define 棄 --long]) }
      assert_nil long_status
      assert_match(/urn:nabu:dict:tls-words:/, long_out, "--long lifts the shelf cap")
      refute_match(/more entry matches|more entries match/, long_out)
    end
  end

  # The declared ranking on the card (scenario 42's shape): an overview
  # line per dictionary before the bodies, the standard dictionary first,
  # Du Cange's homographs capped and counted, a supplement under its main.
  def with_ranked_shelf
    Dir.mktmpdir("nabu-cli-rank") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.create(slug: "shelf", name: "Shelf", adapter_class: "X",
                                          license_class: "attribution")
      rows = [["ducange", "lat", "AQUA", "AQUA%d", "sense %d", 1..5], ["lewis-short", "lat", "ăqua", "n3259", nil, [1]],
              ["bosworth-toller", "ang", "cyning", "7147", "a king, ruler, emperor", [1]],
              ["bosworth-toller", "ang", "cyning", "42433", "Add: , cynig (-eg)", [1]]]
      rows.each do |slug, language, headword, id_pattern, gloss_pattern, range|
        dict = db[:dictionaries].where(slug: slug).get(:id) ||
               db[:dictionaries].insert(source_id: source.id, slug: slug, title: slug, language: language)
        range.each do |n|
          entry_id = format(id_pattern, n)
          db[:dictionary_entries].insert(
            dictionary_id: dict, entry_id: entry_id, urn: "urn:nabu:dict:#{slug}:#{entry_id}", key_raw: headword,
            headword: headword, headword_folded: Nabu::Normalize.search_form(headword, language: language),
            gloss: gloss_pattern && format(gloss_pattern, n), body: "body of #{entry_id}",
            content_sha256: "x", withdrawn: false
          )
        end
      end
      db.disconnect
      yield config
    end
  end

  def test_define_prints_an_overview_ranks_and_caps_homographs
    with_ranked_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define aqua --lang lat --limit 8]) }
      assert_nil status
      # The grouped overview leads: the count in words, your word, its
      # language, the senses — the standard dictionary's first (Lewis &
      # Short holds no short gloss here, so its entry's opening words
      # stand), each with the headword it matched; the rest counted.
      overview = "6 entries in 2 dictionaries: your word aqua in lat (6 entries).\n\n" \
                 "Your word: aqua\n  lat [lat] — 6 entries, 2 dictionaries\n    " \
                 "1. (from the entry) body of n3259 — ăqua · lewis-short\n    " \
                 "2. sense 1 — AQUA · ducange\n    3. sense 2 — AQUA · ducange\n    " \
                 "4. sense 3 — AQUA · ducange\n    … 2 more senses (--long prints them)\n\n"
      assert out.start_with?(overview), "the overview leads, standard dictionary first:\n#{out}"
      urns = out.scan(/urn:nabu:dict:[\w-]+:\w+/)
      assert_equal(%w[lewis-short:n3259 ducange:AQUA1 ducange:AQUA2 ducange:AQUA3],
                   urns.map { |urn| urn.delete_prefix("urn:nabu:dict:") })
      assert_match(/… 2 more entries match/, out)
      assert_match(/homographs capped at 3 per dictionary: ducange \+2/, out)

      # --limit bounds the overview as it bounds the entries: the first
      # row in rank order, the rest counted with the way to see them.
      one, = with_config(config) { run_cli(%w[define aqua --lang lat --limit 1]) }
      overview_part = one.split("\n\năqua [lat]").first
      assert_match(/body of n3259 — ăqua · lewis-short/, overview_part)
      refute_match(/AQUA/, overview_part, "Du Cange's rows are past the limit")
      assert_match(/^… 5 more entries are not in this overview \(raise --limit, or leave it out, to group them all\)$/,
                   overview_part)

      long, = with_config(config) { run_cli(%w[define aqua --lang lat --long]) }
      assert_match(/^ {4}6\. sense 5 — AQUA · ducange$/, long, "--long prints every sense")
      refute_match(/more senses/, long)

      whole, = with_config(config) { run_cli(%w[define aqua --lang lat --dictionary ducange]) }
      assert_match(/urn:nabu:dict:ducange:AQUA5/, whole, "--dictionary lifts the homograph cap")
    end
  end

  def test_define_prints_a_supplement_under_its_main_entry
    with_ranked_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define cyning --lang ang]) }
      assert_nil status
      assert_match(/\Acyning \[ang\] — bosworth-toller \[attribution\]  urn:nabu:dict:bosworth-toller:7147\n/, out,
                   "one main entry: no overview, the supplement is not a homograph")
      assert_match(/body of 7147\n\nsupplement — urn:nabu:dict:bosworth-toller:42433\nbody of 42433/, out)
    end
  end

  # The attestations of ONE sense: an entry whose dictionary numbers its
  # senses prints them sense by sense — numeral, opening words, and under
  # each the held passages its citations resolve to, before the next
  # numeral; a sense's list is capped and --long lifts the cap.
  def test_define_prints_held_citations_under_their_own_sense
    with_lexica_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define λόγος --lang grc]) }
      assert_nil status
      assert_match(/^attestations by sense \(held passages — nabu show <urn>\):$/, out)
      assert_match(/computation, reckoning(?:(?!\n\s*(?:II|III|IV|V|VI)\b[ .])[\s\S])*?tlg0016\.tlg001[\w.-]*:3\.142\b/,
                   out)
      assert_match(/verbal expression(?:(?!\n\s*(?:VII|VIII|IX|X)\b[ .])[\s\S])*?tlg0012\.tlg001[\w.-]*:15\.393\b/,
                   out)
      assert_match(/^ {2}I\. computation, reckoning$/, out)
      assert_match(/^ {4}1\. account of money handled$/, out)
      assert_match(/^ {6}· Hdt\. 3\.142 → urn:cts:greekLit:tlg0016\.tlg001\.perseus-grc2:3\.142$/, out)
      refute_match(/^resolved citations/, out, "a sense-numbered entry is not listed flat")
      assert_match(/^ {6}· … and 1 more \(--long shows all\)$/, out, "4 held citations of I.1, 3 shown")

      long_out, _err2, long_status = with_config(config) { run_cli(%w[define λόγος --lang grc --long]) }
      assert_nil long_status
      assert_match(/^ {6}· Ev\.Matt\. 18\.23 → urn:cts:greekLit:tlg0031\.tlg001\.perseus-grc2:18\.23$/, long_out)
      refute_match(/… and \d+ more \(--long shows all\)$/, long_out)
    end
  end

  def test_define_resolved_citations_are_capped_by_default_and_long_expands
    with_tls_shelf do |config|
      db = Nabu::Store.connect(config.catalog_path)
      qi = db[:dictionary_entries].where(entry_id: "uuid-fbba1aa8-49bc-49be-ba1a-a849bc59bed5").first
      10.times do |n|
        db[:dictionary_citations].insert(
          dictionary_entry_id: qi[:id], seq: 100 + n, urn_raw: "(seeded)",
          cts_work: "urn:nabu:kanripo:KR1h0004", citation: nil, label: format("extra-%02d", n + 1)
        )
      end
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[define 棄]) }
      assert_nil status
      assert_match(/… and 3 more \(--long shows all\)/, out, "15 resolved, 12 shown")
      refute_match(/extra-10/, out, "the tail is summarised, not listed")

      long_out, _err2, long_status = with_config(config) { run_cli(%w[define 棄 --long]) }
      assert_nil long_status
      assert_match(/extra-10/, long_out, "--long expands every resolved citation")
      refute_match(/more \(--long shows all\)/, long_out)
    end
  end

  # -- P26-0: the lemma tier on the define/etym render ------------------------
  # attested_count keeps gold-only semantics; silver (automatic lemmatization)
  # counts are ALWAYS labeled — "1 passage (+2 silver)" beside a gold count,
  # "silver 3 passages" for a silver-only reflex. NEVER a bare number that
  # could read as gold: that is the rule under test, stated as refutations.

  def test_define_renders_silver_counts_labeled_beside_gold
    with_tiered_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define *zima]) }
      assert_nil status
      assert_match(/^ {2}\[chu\] зима \(zima\) — 1 passage \(\+2 silver\)$/, out,
                   "the gold count keeps its meaning; silver rides beside it, labeled")
      refute_match(/\[chu\] зима \(zima\) — 3 passage/, out,
                   "gold and silver must never sum into one number")
    end
  end

  def test_define_renders_silver_only_reflexes_labeled_never_a_bare_number
    with_tiered_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define *zima]) }
      assert_nil status
      assert_match(/silver-only \(automatic lemmatization/, out)
      assert_match(/^ {2}\[orv\] зима \(zima\) — silver 3 passages$/, out)
      refute_match(/\[orv\] зима \(zima\) — 3 passages/, out,
                   "a silver-only count must never render as a bare (gold-readable) number")
      refute_match(/attested in this corpus.*\n.*\[orv\]/, out,
                   "silver-only reflexes must not sit in the gold-attested section")
    end
  end

  def test_etym_renders_the_same_tier_labels
    with_tiered_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym зима --lang chu]) }
      assert_nil status
      assert_match(/^ {2}\[chu\] зима \(zima\) — 1 passage \(\+2 silver\)$/, out,
                   "etym rides the same print_reflexes — same labels")
      assert_match(/^ {2}\[orv\] зима \(zima\) — silver 3 passages$/, out)
    end
  end

  def test_search_lemma_labels_silver_hits_and_gold_only_excludes_them
    with_tiered_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma зима --lang chu]) }
      assert_nil status
      assert_match(/urn:nabu:test:auto:chu:1 \[chu\] \[silver\]/, out, "the silver hit says so")
      refute_match(/urn:nabu:test:treebank:chu:1 \[chu\] \[silver\]/, out, "gold hits stay unlabeled")
      assert_match(/2 silver \(automatic lemmatization/, out, "the footer totals the silver hits")

      gold, _err2, status2 = with_config(config) { run_cli(%w[search --lemma зима --lang chu --gold-only]) }
      assert_nil status2
      assert_match(/urn:nabu:test:treebank:chu:1/, gold)
      refute_match(/urn:nabu:test:auto/, gold, "--gold-only excludes the silver tier")
    end
  end

  # -- P26-4: the tier on the concord and vocab renders ------------------------

  def test_concord_lemma_mode_tags_silver_rows_and_totals_them
    with_tiered_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[concord --lemma зима --lang chu]) }
      assert_nil status
      assert_match(/urn:nabu:test:auto:chu:1 \[chu\] \[silver\]$/, out, "silver rows say so")
      refute_match(/urn:nabu:test:treebank:chu:1 \[chu\] \[silver\]/, out, "gold rows stay untagged")
      assert_match(/— 2 silver \(automatic lemmatization\)$/, out, "the footer totals the silver share")
    end
  end

  def test_vocab_labels_a_silver_document_never_as_gold
    with_tiered_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[vocab urn:nabu:test:auto:chu]) }
      assert_nil status
      assert_match(/silver lemmas: 2 tokens/, out, "the count line itself says silver")
      assert_match(/lemma tier: silver \(automatic lemmatization/, out)
      refute_match(/gold lemmas:/, out, "a silver profile must never render under the gold name")
    end
  end

  # A layer profile (lemmas an automatic layer lays on unannotated passages)
  # says its unit and its comparison corpus, and never reads as tokens.
  def test_vocab_renders_a_layer_profile_by_passage
    entry = Nabu::Query::Vocab::Entry.new(lemma: "བདེན་པ", doc_count: 3, corpus_freq: 3, score: 2.5)
    profile = Nabu::Query::Vocab::Profile.new(
      urn: "urn:x:bo", kind: :document, title: "Sermon", language: "xct", passages: 5, annotated_passages: 4,
      total_tokens: 8, distinct_lemmas: 3, distinctive: [entry], hapax: ["ཆོས"], hapax_count: 1,
      gold_languages: nil, lemma_tier: "silver", unit: :passage, reference: %w[xct silver]
    )
    out, = capture_io { Nabu::CLI.new([], { limit: 20 }).print_vocab(profile) }

    assert_match(/automatic lemmas from a lemma layer: 3 distinct lemmas · 8 lemma-passage pairs/, out)
    assert_match(/\(4 of 5 passages lemmatized\)/, out)
    assert_match(/counted once per passage/, out)
    assert_match(/not checked by hand/, out)
    assert_match(/compared with: xct passages/, out)
    assert_match(/བདེན་པ\s+in 3 passages here · 3 in the library/, out)
    assert_match(/in one passage only \(1\): ཆོས/, out)
    refute_match(/tokens|not linguistically annotated/, out)
  end

  def test_vocab_keeps_the_pre_tier_render_for_gold_documents
    with_tiered_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[vocab urn:nabu:test:treebank:chu]) }
      assert_nil status
      assert_match(/gold lemmas: 1 token/, out)
      refute_match(/lemma tier:/, out, "gold renders exactly as before — no label noise")
    end
  end

  # -- P34-3: the equivalence tier on the search/concord/reflex renders --------
  # Latin keys minted from scholar-curated Classical-Latin equivalents on
  # non-Latin passages (CEIPoM). Every render labels them "equivalence" —
  # never a bare number, never mistakable for attestation, never "silver".

  def test_search_lemma_labels_equivalence_hits_and_gold_only_excludes_them
    with_equivalence_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma quinque]) }
      assert_nil status
      assert_match(/urn:nabu:test:cle:osc:1 \[osc\] \[equivalence\]/, out,
                   "the hit is an Oscan passage under a Latin key — it says so")
      assert_match(/2 equivalence \(scholar-curated Classical-Latin equivalents; --gold-only excludes\)/,
                   out, "the footer totals the equivalence hits and names their nature")

      gold, _err2, status2 = with_config(config) { run_cli(%w[search --lemma quinque --gold-only]) }
      assert_nil status2
      assert_match(/no matches/, gold, "--gold-only excludes the equivalence tier wholesale")

      mixed, _err3, status3 = with_config(config) { run_cli(%w[search --lemma hiems --gold-only]) }
      assert_nil status3
      assert_match(/urn:nabu:test:treebank:lat:1/, mixed)
      refute_match(/urn:nabu:test:cle/, mixed, "--gold-only keeps only the attested Latin hit")
    end
  end

  def test_concord_lemma_mode_tags_equivalence_rows_and_totals_them
    with_equivalence_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[concord --lemma quinque]) }
      assert_nil status
      assert_match(/urn:nabu:test:cle:osc:1 \[osc\] \[equivalence\]$/, out, "equivalence rows say so")
      assert_match(/— 2 equivalence \(Classical-Latin equivalents\)$/, out,
                   "the footer totals the equivalence share")
    end
  end

  def test_define_renders_equivalence_counts_labeled_beside_gold
    with_equivalence_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define *zima]) }
      assert_nil status
      assert_match(/^ {2}\[lat\] hiems — 1 passage \(\+2 equivalence\)$/, out,
                   "the gold count keeps its meaning; equivalence rides beside it, labeled")
      refute_match(/\[lat\] hiems — 3 passage/, out,
                   "gold and equivalence must never sum into one number")
      assert_match(/equivalence-only \(scholar-curated Classical-Latin equivalents/, out)
      assert_match(/^ {2}\[lat\] quinque — equivalence 2 passages$/, out,
                   "an equivalence-only reflex renders labeled, never as a bare number")
      refute_match(/\[lat\] quinque — 2 passages/, out)
    end
  end

  # -- P24-2: define/etym coordination — etym must not miss what define finds --

  # THE incident (owner, 2026-07-16): `define сигать` finds the Vasmer
  # article (urn:nabu:dict:starling-vasmer:12561 — prose fields, no reflex
  # rows) while `etym сигать` returned a flat miss. On a crosswalk miss,
  # etym now falls back to the SAME Query::Define lookup and renders the
  # entries in the define house format (print_define_entry — zero renderer
  # divergence) under an honest header. The folded headword carries the
  # dictionary's verbatim trailing comma (сига́ть,) — the fold must reach it.
  # The list of languages the crosswalk covers is printed only on a total
  # miss, and reading it walks every reflex row: a fallback the dictionary
  # shelf answers must not read it (the card's cold first read cost seconds).
  def test_etym_fallback_answered_by_the_shelf_does_not_list_the_crosswalk_languages
    original = Nabu::Query::Etym.instance_method(:crosswalk_shelves)
    Nabu::Query::Etym.define_method(:crosswalk_shelves) { raise "the crosswalk's languages were read" }
    with_starling_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym сигать]) }
      assert_nil status
      assert_match(/the dictionary shelf holds:/, out)
    end
  ensure
    Nabu::Query::Etym.define_method(:crosswalk_shelves, original)
  end

  def test_etym_falls_back_to_the_dictionary_shelf_on_a_crosswalk_miss
    with_starling_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym сигать]) }
      assert_nil status
      assert_match(/no reconstruction path in the crosswalk for сигать — the dictionary shelf holds:/,
                   out)
      assert_match(/сига́ть,.*urn:nabu:dict:starling-vasmer:12561/, out,
                   "the define house format — headword (verbatim comma) + urn on the headline")
      assert_match(/Near etymology:/, out, "the entry body renders whole")
      refute_match(/no reconstruction names/, out,
                   "the fallback fired — the full miss text is unnecessary")
    end
  end

  def test_etym_crosswalk_hit_never_mixes_the_dictionary_fallback
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym прьстъ]) }
      assert_nil status
      assert_match(/\*pьrstъ/, out, "the walk itself is untouched")
      refute_match(/dictionary shelf holds/, out,
                   "etym's primary contract stays the walk — no fallback mixing on a hit")
    end
  end

  # The genuine total miss enumerates the crosswalk shelves DB-DRIVEN (the
  # P11/P18 hardcoded-list lesson): the starling fixture crosswalk holds
  # the live minting shelves (P46-6: kart joined; P104-3: the seven new
  # minting shelves joined; vasmer's rus and the mint-less tut-pro/
  # qfa-cka-pro must not appear); the stale Wiktionary proto-shelf roll
  # call is gone; the '*form' quoting hint stays.
  def test_etym_total_miss_enumerates_the_live_crosswalk_shelves
    with_starling_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym зззз]) }
      assert_nil status
      assert_match(/the crosswalk covers bat-pro, cau-lzg-pro, ccn-pro, ccs-pro, dra-pro, dra-sou-pro, /, out,
                   "db-derived enumeration — exactly the shelves with reflex rows")
      assert_match(/qfa-chk-pro, qfa-yen-pro, sit-kir-pro, sit-pro, trk-pro, tuw-pro, xgn-pro\b/, out,
                   "P104-3/P114: the new minting shelves joined; tut-pro/qfa-cka-pro mint none and must not appear")
      refute_match(%r{Proto-Slavic/PIE/Proto-Germanic}, out, "the hardcoded enumeration is gone")
      assert_match(/'\*form'/, out, "the quoting hint stays")
    end
  end

  # -- P18-4: nabu language — the code desk reference --------------------------

  def test_help_language_documents_the_desk_reference
    out, _err, _status = run_cli(%w[help language])
    assert_match(/zle-ort/, out, "must show the etymology-tail worked example")
    assert_match(/--list/, out)
    assert_match(/--export-dossiers/, out, "the one-shot canonical-memory migration")
    assert_match(/local-language/, out, "must name the dossier shelf the curation lives in")
    assert_match(/family-level/, out, "must explain the family fallback for the tail")
  end

  def test_language_card_for_a_held_shelf_language_merges_all_three_layers
    with_recon_shelf do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[language sla-pro])
        assert_nil status
        assert_match(/^sla-pro — Proto-Slavic$/, out, "curated name headline")
        assert_match(/family: Slavic < Balto-Slavic < Indo-European \(reconstructed\)/, out)
        assert_match(/reconstructed headwords/, out, "curated context renders")
        assert_match(/dictionary: Wiktionary — Proto-Slavic.*\(\d+ entries\)/, out)
        assert_match(/etymology: \d+ reflex edges/, out, "PIE/PBS descendants name sla-pro forms")
        refute_match(/corpus:/, out, "zero corpus holdings are suppressed (house rule)")
        refute_match(/no curated note/, out)
      end
    end
  end

  def test_language_card_for_a_tail_code_census_name_with_family_fallback
    with_recon_shelf do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[language zlw-osk])
        assert_nil status
        assert_match(/^zlw-osk — Old Slovak$/, out, "the name comes from the derived kaikki census")
        assert_match(/family: zlw-\* — West Slavic/, out)
        assert_match(/no curated note for this code — its zlw-\* family/, out)
        assert_match(/etymology: \d+ reflex edge/, out)
      end
    end
  end

  # P85-A4: the published curated overlay (nabu-data mul/language-dossiers)
  # fills the curated lanes a fresh install's local shelf lacks — here a code
  # with NO local curation renders its name/family/context from the overlay.
  def test_language_card_composes_the_published_dossier_overlay
    with_recon_shelf do |config|
      seed_dossier_overlay(config, [
                             %w[ovl-name ovl name] + ["Overlay Tongue"],
                             %w[ovl-family ovl family] + ["Some Family"],
                             %w[ovl-context ovl context] + ["A language known only through the overlay."],
                             %w[ovl-period ovl period] + ["3rd c."]
                           ])
      with_config(config) do
        out, _err, status = run_cli(%w[language ovl])
        assert_nil status
        assert_match(/^ovl — Overlay Tongue$/, out, "name from the overlay")
        assert_match(/family: Some Family/, out, "family from the overlay")
        assert_match(/A language known only through the overlay\./, out, "context from the overlay")
        assert_match(/period: 3rd c\./, out, "extra lanes from the overlay")
        refute_match(/no curated note/, out)
      end
    end
  end

  # P85-A (owner-ruled 2026-08-28): `nabu note <code> "…"` writes a PRIVATE language note
  # (urn:nabu:lang:<code>), and the language card composes it as the fourth
  # layer beneath the overlay. A note on a code the library does not know
  # refuses, like a note on a typo'd corpus URN.
  def test_language_note_writes_and_composes_as_the_private_layer
    with_recon_shelf do |config|
      with_config(config) do
        out, _err, status = run_cli(["note", "sla-pro", "check the accentual paradigm here"])
        assert_nil status
        assert_match(/noted\s+urn:nabu:lang:sla-pro/, out, "a bare code targets the language-note URN")

        card, _err, card_status = run_cli(%w[language sla-pro])
        assert_nil card_status
        assert_match(/notes \(private\):/, card)
        assert_match(/check the accentual paradigm here/, card)
      end
    end
  end

  def test_language_note_on_an_unknown_code_refuses
    with_recon_shelf do |config|
      with_config(config) do
        _out, err, status = run_cli(%w[note qqqqq nope])
        refute_nil status, "an unknown language code is not notable without --force"
        assert_match(/qqqqq/, err)
      end
    end
  end

  def seed_dossier_overlay(config, rows)
    path = File.join(config.canonical_dir, "nabu-data", "mul", "language-dossiers",
                     "language-dossiers.csv")
    FileUtils.mkdir_p(File.dirname(path))
    CSV.open(path, "w") do |csv|
      csv << %w[ID Language_ID Parameter_ID Value]
      rows.each { |row| csv << row }
    end
  end

  # P67-2 (owner ruling): the descent line — the registry's parent arc rendered on
  # the card, code → root, each ancestor named. The Slavic nabu-lects
  # package (2026-10-10) re-wired chu from the staged sla:pro onto the new
  # South Slavic family zls, so the walk now runs anchor → family → family
  # (the stage-edge crossing stays pinned in lects_test: lat → itc:pro).
  def test_language_card_descent_line_walks_the_registry_parent_arc
    with_recon_shelf_and_lects do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[language chu])
        assert_nil status
        assert_includes out,
                        "  descent (nabu-lects): chu ← zls (South Slavic) ← sla (Slavic) " \
                        "← ine-bsl (Balto-Slavic) ← ine (Indo-European)\n"
      end
    end
  end

  def test_language_card_renders_for_an_unheld_registry_anchor
    with_recon_shelf_and_lects do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[language jpa])
        assert_nil status, "a registered anchor is never an unknown code"
        assert_match(/^jpa — Jewish Palestinian Aramaic$/, out, "the registry names it")
        assert_match(/descent \(nabu-lects\): jpa ← arc \(Aramaic\)/, out,
                     "the owner-ruled Aramaic-fan parent arc is exactly what this line displays")
      end
    end
  end

  # The raw-code claim gloss (owner ruling 2026-10-12): a code held only
  # through a per-source override renders the collection's reading on its
  # card — a legacy code whose bare ISO assignment names a DIFFERENT
  # language (onw: Old Nubian to ISO, Old Norwegian in the one menota
  # file carrying it) must never stand unglossed on a count surface.
  # The shipped menota row retired 2026-11-02 (the adapter corrects the
  # raw code at parse), so the case is staged in the test's own copy of
  # the overrides file — the gloss is the feature under test. The row goes
  # in at the head of the sources: map, never at the file's end: the file
  # carries more than one top-level grain (shelves: follows sources:), so
  # an appended row would land in whichever map happens to come last.
  def test_language_card_glosses_a_per_source_override_reading
    with_lect_ladder_corpus do |config, db|
      db.disconnect
      overrides = File.read(config.lect_overrides_path)
      row = "  menota:\n    onw: { lect: \"no:old\", tier: certain }\n"
      staged = overrides.sub(/^sources:\n/) { "sources:\n#{row}" }
      refute_equal overrides, staged, "the overrides file opens a sources: map"
      File.write(config.lect_overrides_path, staged)
      with_config(config) do
        out, _err, status = run_cli(%w[language onw])
        assert_nil status, "an override-glossed code is never an unknown-code miss"
        assert_match(/collection override: menota reads onw as Old Norwegian \(no:old\)/, out)
        assert_match(/not the code's ISO assignment/, out)
      end
    end
  end

  def test_language_card_long_shows_the_upstream_code_split
    with_recon_shelf do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[language chu --long])
        assert_nil status
        assert_match(/^chu — Old Church Slavonic$/, out)
        assert_match(/edge codes: cu \d+/, out, "chu's edges arrive under Wiktionary's cu — said honestly")
      end
    end
  end

  def test_language_unknown_code_misses_honestly_with_a_family_hint
    with_recon_shelf do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[language zle-qqq])
        assert_nil status
        assert_match(/^zle-qqq — unknown here/, out)
        assert_match(/family hint: zle-\* — East Slavic/, out)
        assert_match(/nabu language --list/, out)

        out, _err, _status = run_cli(%w[language qqqq])
        assert_match(/^qqqq — unknown here/, out)
        refute_match(/family hint/, out, "no known prefix — no guessed hint")
      end
    end
  end

  def test_language_list_scopes_to_held_languages_and_names_the_tail
    with_recon_shelf do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[language --list])
        assert_nil status
        assert_match(/^held languages \(\d+ with corpus documents or passages, gold lemmas, or a shelf\):/, out)
        assert_match(/^ {2}sla-pro\s+Proto-Slavic — .*Wiktionary — Proto-Slavic/, out)
        refute_match(/^ {2}zle-ort/, out, "the etymology tail never floods the list")
        assert_match(/etymology tail: ~800 more codes.*nabu language CODE/, out)
      end
    end
  end

  # One language, one code: a folded row names the stored codes it sums.
  def test_language_list_names_the_stored_codes_a_row_folds
    held = [Nabu::Query::LanguageInfo::Held.new(code: "en", documents: 158_877, lemma_rows: 0, shelves: [],
                                                stored: %w[en eng]),
            Nabu::Query::LanguageInfo::Held.new(code: "grc", documents: 5, lemma_rows: 0, shelves: [])]
    info = Struct.new(:held).new(held)
    languages = Struct.new(:names) { def name(code) = names[code] }
                      .new({ "en" => "English (legacy tag)", "eng" => "English", "grc" => "Ancient Greek" })
    out, = capture_io { Nabu::CLI.new.send(:print_language_list, languages, info) }

    assert_match(/^ {2}en\s+English \(legacy tag\) \(stored as en, eng\) — 158,877 docs$/, out)
    assert_match(/^ {2}grc\s+Ancient Greek — 5 docs$/, out, "a row of one stored code names none")
  end

  # The automatic lemma rows show beside the gold ones, labelled: a language
  # lemmatized only by machine (Classical Syriac) no longer reads as having
  # no lemma layer at all.
  def test_language_list_shows_automatic_lemma_rows_beside_gold
    held = [Nabu::Query::LanguageInfo::Held.new(code: "grc", documents: 5, lemma_rows: 12, silver_lemma_rows: 40,
                                                shelves: []),
            Nabu::Query::LanguageInfo::Held.new(code: "syc", documents: 3, lemma_rows: 0, silver_lemma_rows: 97_046,
                                                shelves: [])]
    info = Struct.new(:held).new(held)
    languages = Struct.new(:names) { def name(code) = names[code] }
                      .new({ "grc" => "Ancient Greek", "syc" => "Classical Syriac" })
    out, = capture_io { Nabu::CLI.new.send(:print_language_list, languages, info) }

    assert_match(/^ {2}grc\s+Ancient Greek — 5 docs · 12 lemma rows · 40 automatic lemma rows$/, out)
    assert_match(/^ {2}syc\s+Classical Syriac — 3 docs · 97,046 automatic lemma rows$/, out)
  end

  # -- P90-5: the registry extension on --list + the info front door --

  def test_language_list_carries_the_registry_extension
    with_recon_shelf_and_lects do |config|
      out, _err, status = with_config(config) { run_cli(%w[language --list]) }
      assert_nil status
      assert_match(/^registry extension \(nabu-lects\)/, out)
      assert_match(/^ {2}grc\s+Ancient Greek — stages: hom cla koi/, out,
                   "every anchor with minted stages/varieties lists its lect-id tails")
      assert_match(/^held languages/, out, "the held section is untouched")
    end
  end

  def test_language_list_notes_an_absent_lects_module
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[language --list]) }
      assert_nil status
      assert_match(/registry extension: nabu-lects not synced \(nabu sync nabu-lects\)/, out)
      refute_match(/— stages:/, out)
    end
  end

  def test_info_renders_the_script_dossier_by_tag_and_by_name_alias
    with_recon_shelf_and_lects do |config|
      with_config(config) do
        by_tag, _err, status = run_cli(%w[info glag])
        assert_nil status
        assert_match(/^script Glagolitic \(glag\)/, by_tag)
        assert_match(/FIRST Slavic alphabet/, by_tag, "the curated context renders")

        by_name, _err, status = run_cli(%w[info Glagolitic])
        assert_nil status
        assert_equal by_tag, by_name, "the name alias renders the same card"
      end
    end
  end

  def test_info_dispatches_a_language_code_to_the_language_card_verbatim
    with_recon_shelf_and_lects do |config|
      with_config(config) do
        direct, _err, s1 = run_cli(%w[language sla-pro])
        via_info, _err, s2 = run_cli(%w[info sla-pro])
        assert_nil s1
        assert_nil s2
        assert_equal direct, via_info, "info is a front door, not a reimplementation"
      end
    end
  end

  def test_info_dispatches_a_single_grapheme_to_the_char_card_verbatim
    with_recon_shelf_and_lects do |config|
      with_config(config) do
        direct = run_cli(%w[char 棄])
        via_info = run_cli(%w[info 棄])
        assert_equal direct, via_info, "char dispatch is byte-identical, misses included"
      end
    end
  end

  def test_info_misses_honestly_naming_all_three_namespaces
    with_recon_shelf_and_lects do |config|
      _out, err, status = with_config(config) { run_cli(%w[info zzz-nope]) }
      assert_equal 1, status
      assert_match(%r{not a known character, language/lect code, or script}, err)
    end
  end

  # P19-1: THE canonical-memory migration — ledger notes export as dossier
  # files, idempotently; --dry-run touches nothing.
  def test_language_export_dossiers_is_idempotent_and_dry_run_touches_nothing
    with_recon_shelf do |config|
      ledger = Nabu::Store::Ledger.open!(config.history_path)
      ledger[:language_notes].insert(lang_code: "gkm", kind: "name", body: "Medieval Greek",
                                     source: "seed:config/languages.yml", created_at: Time.now)
      ledger.disconnect
      with_config(config) do
        shelf_dir = Nabu::LanguageShelf.dir(config)
        out, _err, status = run_cli(%w[language --export-dossiers --dry-run])
        assert_nil status
        assert_match(/dossiers: would write 1/, out)
        refute File.exist?(File.join(shelf_dir, "gkm.md")), "dry-run touches nothing"

        out, _err, status = run_cli(%w[language --export-dossiers])
        assert_nil status
        assert_match(/dossiers: wrote 1/, out)
        assert_match(%r{next: bin/nabu sync local-language}, out)
        assert File.file?(File.join(shelf_dir, "gkm.md"))

        out, _err, _status = run_cli(%w[language --export-dossiers])
        assert_match(/dossiers: wrote 0, 1 unchanged/, out, "re-exporting writes nothing")
      end
    end
  end

  # P48-r3: the language card's related-desks line — the axes whose member
  # sources hold this code (≥1 doc or a dictionary shelf), in ratified
  # (file) order, never holdings order.
  def test_language_card_axes_line_lists_desks_in_ratified_order
    with_axis_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[language sla-pro]) }
      assert_nil status
      assert_match(/^  axes: slavic, reference$/, out,
                   "the shelf's source rides both desks, file order")
      out, _err, _status = with_config(config) { run_cli(%w[language deu]) }
      assert_match(/^  axes: slavic$/, out, "a doc-held code names its holding source's desk")
      refute_match(/^  axes:.*classical/, out, "a desk holding none of this code stays off the line")
    end
  end

  # P49-r4: a multilingual pack's whole-grain axes never attribute through
  # the language card — a code the pack barely touches keeps only the desks
  # of its DEDICATED holders, and a pack-only code gets no axes line at all.
  # (The pack's holdings still show with counts on the axis card's
  # languages: line — the deliberate asymmetry.)
  def test_language_card_axes_line_excludes_multilingual_pack_holders
    with_axis_pack_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[language shared]) }
      assert_nil status
      assert_match(/^  axes: mono$/, out, "only the dedicated holder's desk attributes")
      refute_match(/^  axes:.*poly/, out, "the pack's desks must not ride in via its one shared doc")

      out, _err, _status = with_config(config) { run_cli(%w[language packish]) }
      refute_match(/^  axes:/, out, "a pack-only code gets no axes attribution")
    end
  end

  # A code held by no axis-tagged source prints no axes line (the house
  # zero-field rule) — here the registry defines no axes at all.
  # -- P57-4: the language card's stage ladder ---------------------------------

  def test_language_card_shows_the_stage_ladder_when_nabu_lects_is_synced
    with_lect_ladder_corpus do |config, db|
      texts = Nabu::Store::Source.create(slug: "texts", name: "Texts",
                                         adapter_class: "TestAdapter", license_class: "open")
      derom = Nabu::Store::Source.create(slug: "derom", name: "DÉRom",
                                         adapter_class: "TestAdapter", license_class: "nc")
      # Two documents under a bare "lat" code (unstaged), one la-med
      # document (resolves via the universal codemap to lat:med), and one
      # derom la-vul document (resolves via the REAL ratified override,
      # config/lect_overrides.yml, to roa:pro — a DIFFERENT anchor, so it
      # never enters lat's own ladder).
      2.times do |i|
        db[:documents].insert(source_id: texts.id, urn: "urn:nabu:test:lat:#{i}", title: "T",
                              language: "lat", content_sha256: "x", revision: 1, withdrawn: false)
      end
      db[:documents].insert(source_id: texts.id, urn: "urn:nabu:test:lamed:1", title: "T",
                            language: "la-med", content_sha256: "x", revision: 1, withdrawn: false)
      db[:documents].insert(source_id: derom.id, urn: "urn:nabu:test:lavul:1", title: "T",
                            language: "la-vul", content_sha256: "x", revision: 1, withdrawn: false)
      Nabu::Store::SourceStats.derive!(db, note: "test")
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[language lat]) }
      assert_nil status
      assert_match(/stages:/, out)
      assert_match(/med.*Medieval Latin.*1 document/, out, "la-med resolves to lat:med, one document")
      assert_match(/unstaged.*2 document/, out, "the two bare-lat documents group under unstaged")
      refute_match(/roa:pro|Proto-Romance/, out,
                   "derom's la-vul resolves to a DIFFERENT anchor (roa) via the ratified override — never lat's ladder")
    end
  end

  # P60 rider: the accreted dossier "stages" section (Nabu::LectDossiers →
  # language_records kind "stages") must NOT double-render on the card as a
  # wrapped extras line — the card owns the richer LIVE ladder (same facts
  # plus per-stage holdings). Other extra kinds keep rendering.
  def test_language_card_suppresses_the_accreted_stages_section_in_favor_of_the_live_ladder
    with_lect_ladder_corpus do |config, db|
      texts = Nabu::Store::Source.create(slug: "texts", name: "Texts",
                                         adapter_class: "TestAdapter", license_class: "open")
      db[:documents].insert(source_id: texts.id, urn: "urn:nabu:test:lamed:1", title: "T",
                            language: "la-med", content_sha256: "x", revision: 1, withdrawn: false)
      db[:language_records].insert(lang_code: "lat", kind: "stages",
                                   body: "- arch — Old Latin (700–75 BCE)", source: "nabu-lects")
      db[:language_records].insert(lang_code: "lat", kind: "period",
                                   body: "classical antiquity", source: "test")
      Nabu::Store::SourceStats.derive!(db, note: "test")
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[language lat]) }
      assert_nil status
      assert_equal 1, out.scan(/^\s*stages:/).size,
                   "exactly ONE stages surface — the live ladder, never the accreted section beside it"
      assert_match(/med.*Medieval Latin/, out, "the live ladder is the one that renders")
      assert_match(/period: classical antiquity/, out, "other extra kinds keep rendering")
    end
  end

  # P58-6: once the lect facet is materialized, the ladder reads IT — the
  # only source that sees per-document journal rulings. Same corpus as
  # above plus one bare-lat document hand-ruled into lat:cla.
  def test_language_card_ladder_reads_the_materialized_facet_and_journal_rulings
    with_lect_ladder_corpus do |config, db|
      texts = Nabu::Store::Source.create(slug: "texts", name: "Texts",
                                         adapter_class: "TestAdapter", license_class: "open")
      2.times do |i|
        db[:documents].insert(source_id: texts.id, urn: "urn:nabu:test:lat:#{i}", title: "T",
                              language: "lat", content_sha256: "x", revision: 1, withdrawn: false)
      end
      db[:documents].insert(source_id: texts.id, urn: "urn:nabu:test:lamed:1", title: "T",
                            language: "la-med", content_sha256: "x", revision: 1, withdrawn: false)
      Nabu::Store::SourceStats.derive!(db, note: "test")

      journal = Nabu::Store::LectJournal.open!(config.lects_journal_path)
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:nabu:test:lat:0", code: "lat",
                                                lect_id: "lat:cla", basis: "owner")
      journal.disconnect
      Nabu::Store::LectFacets.rebuild!(catalog: db, registry: Nabu::Lects.load_default(config: config))
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[language lat]) }
      assert_nil status
      assert_match(/cla\s+Classical Latin.*1 document/, out, "the journal ruling counts in its stage")
      assert_match(/med\s+Medieval Latin.*1 document/, out)
      assert_match(/unstaged.*1 document/, out, "only ONE bare-lat document remains unstaged")
    end
  end

  # A stage's own card counts what the library holds ON it: the documents
  # resolved onto it (date band, rule or ruling — the materialized facet)
  # with their passages and sources, never nothing while the ladder above
  # shows them.
  def test_a_stage_card_counts_the_documents_held_on_the_stage
    with_lect_ladder_corpus do |config, db|
      texts = Nabu::Store::Source.create(slug: "texts", name: "Texts",
                                         adapter_class: "TestAdapter", license_class: "open")
      2.times do |i|
        id = db[:documents].insert(source_id: texts.id, urn: "urn:nabu:test:lat:#{i}", title: "T",
                                   language: "lat", content_sha256: "x", revision: 1, withdrawn: false)
        3.times do |n|
          db[:passages].insert(document_id: id, urn: "urn:nabu:test:lat:#{i}:#{n}", sequence: n, language: "lat",
                               text: "t", text_normalized: "t", content_sha_raw: "x")
        end
      end
      Nabu::Store::SourceStats.derive!(db, note: "test")
      journal = Nabu::Store::LectJournal.open!(config.lects_journal_path)
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:nabu:test:lat:0", code: "lat",
                                                lect_id: "lat:cla", basis: "rule:date-band")
      journal.disconnect
      Nabu::Store::LectFacets.rebuild!(catalog: db, registry: Nabu::Lects.load_default(config: config))
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[language lat:cla --long]) }
      assert_nil status
      assert_match(/corpus: 1 document · 3 passages/, out)
      assert_match(/by source: texts 1/, out)
      out, = with_config(config) { run_cli(%w[language lat:med]) }
      refute_match(/corpus:/, out, "a stage nothing resolves to prints no corpus line")
    end
  end

  # P58 rider (the owner's zho probe): a stage-less VARIETY resolution is a
  # register line, never "unstaged" — lzh resolves via the universal
  # codemap to zho/lit, the wenyan register.
  def test_language_card_ladder_shows_registers_beside_stages
    with_lect_ladder_corpus do |config, db|
      kanripo = Nabu::Store::Source.create(slug: "kanripo", name: "Kanripo",
                                           adapter_class: "TestAdapter", license_class: "open")
      2.times do |i|
        db[:documents].insert(source_id: kanripo.id, urn: "urn:nabu:test:lzh:#{i}", title: "T",
                              language: "lzh", content_sha256: "x", revision: 1, withdrawn: false)
      end
      Nabu::Store::SourceStats.derive!(db, note: "test")
      Nabu::Store::LectFacets.rebuild!(catalog: db, registry: Nabu::Lects.load_default(config: config))
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[language zho]) }
      assert_nil status
      assert_match(/registers:/, out)
      assert_match(%r{/lit\s+Literary Chinese.*2 documents}, out,
                   "lzh resolves to zho/lit — the wenyan register, named, counted")
      refute_match(/unstaged/, out, "nothing is left unstaged once the register is named")
    end
  end

  # A register held only at the PASSAGE grain (the CAB corpus's four
  # Pazand blocks: passages stored paz inside Avestan documents, read as
  # pal/pazand by the collection's override) is held, not absent: the
  # document count stays honest at 0 and the line names the passages.
  def test_language_card_ladder_counts_a_register_held_only_in_passages
    with_lect_ladder_corpus do |config, db|
      cab = Nabu::Store::Source.create(slug: "cab-corpus", name: "CAB",
                                       adapter_class: "TestAdapter", license_class: "nc")
      pahlavi = db[:documents].insert(source_id: cab.id, urn: "urn:nabu:test:pal:0", title: "T",
                                      language: "pal", content_sha256: "x", revision: 1, withdrawn: false)
      avestan = db[:documents].insert(source_id: cab.id, urn: "urn:nabu:test:ave:0", title: "T",
                                      language: "ave", content_sha256: "x", revision: 1, withdrawn: false)
      db[:passages].insert(document_id: pahlavi, urn: "urn:nabu:test:pal:0:1", sequence: 1,
                           language: "pal", text: "t", text_normalized: "t", content_sha_raw: "x")
      3.times do |i|
        db[:passages].insert(document_id: avestan, urn: "urn:nabu:test:ave:0:#{i}", sequence: i,
                             language: "paz", text: "t", text_normalized: "t", content_sha_raw: "x")
      end
      Nabu::Store::SourceStats.derive!(db, note: "test")
      Nabu::Store::LectFacets.rebuild!(catalog: db, registry: Nabu::Lects.load_default(config: config))
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[language pal]) }
      assert_nil status
      assert_match(%r{/pazand\s+Pazand — 0 documents · 3 passages inside documents of other languages}, out)
      assert_match(%r{/man\s+Manichaean Middle Persian — 0 documents$}, out,
                   "a register with no passage holdings keeps the plain line")
    end
  end

  # P59-2 (the eBL akk/lit composition): a register composed ONTO a stage
  # counts on the register line too — the stage line keeps the document
  # (akk:na/lit folds under na, unchanged), and /lit reports EVERY document
  # carrying the register, staged or not. Before this, a composed register
  # showed "— 0 documents" while thousands carried it.
  def test_language_card_ladder_counts_composed_registers
    with_lect_ladder_corpus do |config, db|
      ebl = Nabu::Store::Source.create(slug: "ebl", name: "eBL",
                                       adapter_class: "TestAdapter", license_class: "open")
      2.times do |i|
        db[:documents].insert(source_id: ebl.id, urn: "urn:nabu:test:akk:#{i}", title: "T",
                              language: "akk", content_sha256: "x", revision: 1, withdrawn: false)
      end
      Nabu::Store::SourceStats.derive!(db, note: "test")
      journal = Nabu::Store::LectJournal.open!(config.lects_journal_path)
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:nabu:test:akk:0", code: "akk",
                                                lect_id: "akk:na", basis: "rule:akk-period")
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:nabu:test:akk:1", code: "akk",
                                                lect_id: "akk:na/lit", basis: "rule:akk-period")
      journal.disconnect
      Nabu::Store::LectFacets.rebuild!(catalog: db, registry: Nabu::Lects.load_default(config: config))
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[language akk]) }
      assert_nil status
      assert_match(/na\s+Neo-Assyrian.*2 documents/, out,
                   "the composed document still folds under its stage")
      assert_match(%r{/lit\s+Standard Babylonian.*1 document}, out,
                   "the register line counts composed (staged) carriers too")
    end
  end

  def test_language_card_reconstructed_stages_carry_a_leading_asterisk
    with_recon_shelf_and_lects do |config|
      db = Nabu::Store.connect(config.catalog_path)
      other = Nabu::Store::Source.create(slug: "some-other-source", name: "Other",
                                         adapter_class: "TestAdapter", license_class: "open")
      db[:documents].insert(source_id: other.id, urn: "urn:nabu:test:gmqpro:1", title: "T",
                            language: "gmq-pro", content_sha256: "x", revision: 1, withdrawn: false)
      Nabu::Store::SourceStats.derive!(db, note: "test")
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[language gmq]) }
      assert_nil status
      assert_match(/\*pro\s+Proto-Norse.*1 document/, out,
                   "the universal codemap default resolves gmq-pro to gmq:pro — reconstructed, asterisked")
      assert_match(/^ {4}run\s+Runic.*0 documents/, out, "gmq:run is attested — no asterisk, honestly zero")
      refute_match(/\*run\s+Runic/, out, "gmq:run is attested — never asterisked")
    end
  end

  def test_language_card_has_no_stage_ladder_without_nabu_lects_synced
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[language lat]) }
      assert_nil status
      refute_match(/stages:/, out, "absent the module the card is byte-identical to before")
    end
  end

  def test_language_card_has_no_stage_ladder_for_an_anchor_with_no_registered_stages
    with_recon_shelf_and_lects do |config|
      out, _err, status = with_config(config) { run_cli(%w[language roa-opt]) }
      assert_nil status
      refute_match(/stages:/, out, "roa-opt has no stages: entry in the registry")
    end
  end

  def test_language_card_axes_line_suppressed_without_axis_tagged_holders
    with_recon_shelf do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[language sla-pro])
        assert_nil status
        refute_match(/^  axes:/, out, "no axes registry — the line prints nothing")
      end
    end
  end

  def test_language_without_code_or_flag_errors
    with_recon_shelf do |config|
      _out, err, status = with_config(config) { run_cli(%w[language]) }
      assert_equal 1, status
      assert_match(/give a code/, err)
    end
  end

  # -- P18-5: the IE-CoR shelf — cognacy sets as etym/define surfaces, the
  # loan label, and the language card's accreted iecor note ---------------------

  def test_language_card_renders_the_iecor_accreted_note
    with_iecor_shelf do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[language chu])
        assert_nil status
        assert_match(/^chu — /, out)
        assert_match(/iecor: IE-CoR variety: Old Church Slavonic/, out, "the accreted note renders")
        assert_match(/Balto-Slavic/, out, "the clade travels")
        assert_match(/etymology: \d+ reflex edge/, out, "iecor reflexes count as edges")
      end
    end
  end

  def test_language_card_for_a_code_known_only_through_iecor
    with_iecor_shelf do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[language lit])
        assert_nil status
        assert_match(/^lit — Lithuanian$/, out, "the census name comes from IE-CoR's languages table")
        assert_match(/iecor: IE-CoR variety: Lithuanian/, out)
      end
    end
  end

  def test_etym_reaches_the_iecor_heart_set_from_the_attested_side
    with_iecor_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym срьдьцє --long]) }
      assert_nil status
      assert_match(/срьдьцє \[chu\] → \*k̑erd- \[ine\]/, out, "the upstream asterisk displays verbatim")
      assert_match(/IE-CoR/, out)
      assert_match(/\[got · Gothic\] 𐌷𐌰𐌹𐍂𐍄𐍉 \(hairto\)/, out,
                   "the Gothic witness rides word (roman), named by the iecor census")
      assert_match(/καρδία/, out)
      assert_match(/\[lat( · Latin)?\] cor/, out)
    end
  end

  def test_etym_labels_the_iecor_loan_event_edges
    with_iecor_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym кожа]) }
      assert_nil status
      assert_match(/кожа \[chu\] \(loan\) → \*kož- \[ine\]/, out,
                   "the loans.csv event ORs into the member edge and labels it")
    end
  end

  def test_define_finds_the_iecor_root_by_folded_headword
    with_iecor_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[define kerd-]) }
      assert_nil status
      assert_match(/^\*k̑erd- \[ine\] — IE-CoR/, out,
                   "the header carries the entry language (P46-r6 format)")
      assert_match(/cognate set 6458/, out)
      assert_match(/Proto-Indo-European/, out)
    end
  end

  def test_etym_footer_points_at_the_language_desk_reference
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym *zima]) }
      assert_nil status
      assert_match(/^codes: nabu language CODE/, out, "the compact render's way out of raw codes")
    end
  end

  # -- P17-3: the etym ancestor CHAIN renders indented, loans labeled ---------

  def test_etym_renders_the_multi_hop_chain_indented
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym прьстъ]) }
      assert_nil status
      assert_match(/\*pьrstъ \[sla-pro\]/, out)
      assert_match(/^ {2}← \*pírštan \[ine-bsl-pro\]/, out, "hop 1 indents once")
      assert_match(/^ {4}← \*per- \[ine-pro\]/, out, "hop 2 indents twice — the chain reads as a chain")
    end
  end

  def test_etym_labels_a_loan_edge_on_its_arrow
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym хлѣбъ]) }
      assert_nil status
      assert_match(/^ {2}←\(loan\) \*hlaibaz \[gem-pro\]/, out,
                   "the flagged gem→sla edge labels its own arrow")
      refute_match(/←\(loan\) \*pírštan/, out)
    end
  end

  # -- P57-4: etym display through the mapping -------------------------------

  def test_etym_bracket_shows_the_resolved_lect_and_name_when_nabu_lects_is_synced
    with_recon_shelf_and_lects do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym прьстъ]) }
      assert_nil status
      assert_match(/\*pьrstъ \[sla:pro · Proto-Slavic\]/, out,
                   "sla-pro resolves via the universal codemap default to sla:pro")
      assert_match(/прьстъ \[chu · Church Slavonic\]/, out, "the matched-via bracket resolves too")
      # The cognate LIST ("other reflexes…") is a separate render path
      # (print_reflexes) this packet's display mapping does not touch — the
      # entry's OWN bracket is what must resolve, not every code anywhere.
      refute_match(/\*pьrstъ \[sla-pro\]/, out, "the entry's own bracket no longer shows the bare code")
    end
  end

  def test_etym_bracket_stays_the_raw_code_without_nabu_lects_synced
    with_recon_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[etym прьстъ]) }
      assert_nil status
      assert_match(/\*pьrstъ \[sla-pro\]/, out, "absent the module the bracket is byte-identical to before")
    end
  end

  # docs/languages.md's own worked example ("[gkm · Medieval Greek]", the
  # P18-4 kaikki-census reading) — P57-4 prefers the RESOLVED lect id +
  # registry name when nabu-lects is synced: gkm -> grc:byz (the codemap
  # default), whose registry name is "Byzantine Greek", not the census's
  # "Medieval Greek".
  def test_etym_long_reflex_group_label_prefers_the_resolved_lect_when_synced
    with_recon_shelf_and_lects do |config|
      db = Nabu::Store.connect(config.catalog_path)
      entry_id = db[:dictionary_entries].where(urn: "urn:nabu:dict:wiktionary-sla-pro:bogъ:noun:2").get(:id)
      refute_nil entry_id, "fixture must hold the sla-pro *bogъ entry"
      db[:dictionary_reflexes].insert(dictionary_entry_id: entry_id, seq: 999, lang_code: "gkm",
                                      language: nil, word: "θεός", word_folded: "θεος")
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[etym богъ --long]) }
      assert_nil status
      assert_match(/\[grc:byz · Byzantine Greek\]/, out,
                   "gkm resolves via the universal codemap default to grc:byz")
      refute_match(/\[gkm\]/, out)
    end
  end

  def test_etym_long_reflex_group_label_falls_back_to_the_census_without_nabu_lects_synced
    with_recon_shelf do |config|
      db = Nabu::Store.connect(config.catalog_path)
      entry_id = db[:dictionary_entries].where(urn: "urn:nabu:dict:wiktionary-sla-pro:bogъ:noun:2").get(:id)
      dictionary_id = db[:dictionary_entries].where(id: entry_id).get(:dictionary_id)
      db[:dictionary_reflexes].insert(dictionary_entry_id: entry_id, seq: 999, lang_code: "gkm",
                                      language: nil, word: "θεός", word_folded: "θεος")
      db[:language_names].insert(dictionary_id: dictionary_id, lang_code: "gkm",
                                 name: "Medieval Greek", occurrences: 1)
      db.disconnect

      out, _err, status = with_config(config) { run_cli(%w[etym богъ --long]) }
      assert_nil status
      assert_match(/\[gkm · Medieval Greek\]/, out, "absent the module the label is byte-identical to before")
      refute_match(/grc:byz/, out)
    end
  end

  # -- P15-8: --long expands vocab's truncated hapax list (house rule) --------
  # vocab's ONE marked elision is print_vocab_hapax's "(+N more)" tail: the
  # Greek-PROIEL head-50 fixture holds 211 hapax, so --limit 3 fires the cap by
  # default and --long must list every hapax with no tail. The distinctive
  # table is a "top N" RANKING governed by --limit (no "(+N more)" marker), so
  # --long deliberately leaves it alone — the census verdict argued openly.
  VOCAB_URN = "urn:nabu:ud:greek-proiel:grc_proiel-ud-test-head50"

  def test_vocab_hapax_is_capped_by_default
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["vocab", VOCAB_URN, "--limit", "3"]) }
      assert_nil status
      assert_match(/hapax legomena \(211, once each\): .+ \(\+208 more\)/, out,
                   "the 208-past-3 tail is summarised, not listed")
      assert_match(/distinctive vocabulary \(log-odds vs corpus, top 3\)/, out)
    end
  end

  def test_vocab_long_lists_every_hapax_and_leaves_the_ranking_capped
    with_treebank_corpus do |config|
      out, _err, status =
        with_config(config) { run_cli(["vocab", VOCAB_URN, "--limit", "3", "--long"]) }
      assert_nil status
      assert_match(/hapax legomena \(211, once each\): /, out)
      refute_match(/\+\d+ more/, out, "nothing is elided under --long")
      # The distinctive ranking is a --limit knob, not a marked elision: --long
      # leaves "top 3" exactly as the compact default renders it.
      assert_match(/distinctive vocabulary \(log-odds vs corpus, top 3\)/, out,
                   "--long escapes elisions, not the distinctive ranking cap")
    end
  end

  def test_help_export_documents_formats_and_filters
    out, _err, _status = run_cli(%w[help export])
    assert_match(/jsonl/, out)
    assert_match(/annotations/, out, "must say what rides in jsonl lines")
    assert_match(/Examples:/, out)
  end

  # -- list (P22-1): the what-is-held view -----------------------------------

  def test_help_list_documents_the_modes_and_points_at_status
    out, _err, _status = run_cli(%w[help list])
    assert_match(/--documents/, out)
    assert_match(/--entries/, out)
    assert_match(/--collections/, out)
    assert_match(/--prefix/, out)
    assert_match(/nabu status/, out, "the sync-state sibling must be named for discoverability")
    assert_match(/Examples:/, out)
  end

  def test_help_status_points_at_list
    out, _err, _status = run_cli(%w[help status])
    assert_match(/nabu list/, out, "the contents-view sibling must be named for discoverability")
  end

  def test_list_census_one_line_per_source_with_counts_and_mix
    with_list_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["list"]) }
      assert_nil status, "the census exits 0"
      assert_match(/^shelf\s+docs=2 pass=3\s+langs=grc,lat\s+license=nc,open\s+withdrawn=1\s+retired=1/, out)
      assert_match(/^lex\s+dicts=1 entries=2\s+langs=sla-pro\s+license=attribution/, out)
      assert_match(/^library\s+docs=3/, out)
      assert_match(/3 sources/, out)
    end
  end

  # `list --by-date` reads the precompiled date_census rollup; until it is
  # built (migration 064 creates it empty) the census is tallied live and
  # the output says so in one line.
  def test_list_by_date_says_when_it_counts_live
    with_list_corpus do |config|
      live, _err, status = with_config(config) { run_cli(["list", "--by-date"]) }
      assert_nil status
      assert_match(/^\s+2nd c\. BCE\s+1\s+shelf 1$/, live)
      assert_match(/^counted live .*rollup is not built/, live)

      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store::DateCensus.rebuild!(catalog: catalog)
      catalog.disconnect
      read, = with_config(config) { run_cli(["list", "--by-date"]) }
      assert_equal live.lines.grep_v(/^counted live/).join, read, "the same census, read silently from the rollup"
    end
  end

  def test_list_census_without_catalog_hints_to_sync_or_rebuild
    with_empty_registry_env do |config|
      _out, err, status = with_config(config) { run_cli(["list"]) }
      assert_equal 1, status
      assert_match(/no catalog.*sync.*rebuild/i, err)
    end
  end

  def test_list_source_card_identity_counts_languages_and_credit
    with_list_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list shelf]) }
      assert_nil status
      assert_match(/^shelf — Shelf$/, out)
      assert_match(/adapter TestAdapter/, out)
      assert_match(/license nc,open · CC BY-NC 4\.0 \(compiled by Test\)/, out, "credit line rides the card")
      assert_match(/docs=2 pass=3 withdrawn=1 retired=1/, out)
      assert_match(/langs grc=2 lat=1/, out)
      assert_match(/dated 1 doc -113\.\.602/, out)
    end
  end

  def test_list_dictionary_source_card_lists_its_dictionaries
    with_list_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list lex]) }
      assert_nil status
      assert_match(/^  dicts=1 entries=2$/, out)
      assert_match(/dict sla-pro — Proto-Slavic \[sla-pro\] entries=2/, out)
    end
  end

  # P23-3b: the registry is authoritative for enablement — the card's header
  # shows the registry value even when the db row is stale (a sources.yml
  # flip reaches the db only at the source's next sync).
  def test_list_card_enabled_comes_from_the_registry_not_the_stale_db_row
    with_list_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      catalog[:sources].where(slug: "shelf").update(enabled: false) # stale row; registry says true
      catalog.disconnect
      out, _err, status = with_config(config) { run_cli(%w[list shelf]) }
      assert_nil status
      assert_match(/· sync manual · wired · enabled$/, out,
                   "registry wired: true must win over the stale db row; the card states enablement (P78-r7)")
    end
  end

  # P78-r7 (owner: "why doesn't it indicate if the source is enabled?"):
  # the card STATES the box-enablement fact — the hint's silence was not
  # legible. Un-enabled reads loud, with the on-ramp hint beneath.
  def test_list_card_states_not_enabled_when_the_profile_excludes_the_source
    with_list_corpus do |config|
      Nabu::Profile.new([]).save(config.profile_path)
      out, _err, status = with_config(config) { run_cli(%w[list shelf]) }
      assert_nil status
      assert_match(/· sync manual · wired · NOT ENABLED on this box \(nabu enable shelf\)$/, out,
                   "the card states the fact AND carries the on-ramp inline")
    end
  end

  # The P22-1 loud-orphan case must not regress: a catalog source with no
  # registry line reads NOT IN REGISTRY on its card.
  def test_list_card_of_an_unregistered_catalog_source_reads_loudly
    with_list_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      catalog[:sources].insert(slug: "orphan", name: "Orphan", adapter_class: "TestAdapter",
                               license_class: "open", enabled: true)
      catalog.disconnect
      out, _err, status = with_config(config) { run_cli(%w[list orphan]) }
      assert_nil status
      assert_match(/NOT IN REGISTRY/, out)
    end
  end

  def test_list_unknown_source_misses_honestly_naming_the_slugs
    with_list_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[list nope]) }
      assert_equal 1, status
      assert_match(/unknown source "nope" — nearest: /, err)
      assert_match(/shelf/, err, "the miss names the nearest valid slugs")
    end
  end

  # -- P24-0: the source-dossier consumers ----------------------------------

  def test_list_card_renders_the_dossier_description_under_the_header
    with_list_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      catalog[:source_records].insert(
        slug: "shelf", kind: "description", provenance: "dossier",
        body: "A deliberately long shelf description that carries enough words to force the card " \
              "renderer to wrap it onto a second indented line at the house measure."
      )
      catalog.disconnect
      out, _err, status = with_config(config) { run_cli(%w[list shelf]) }
      assert_nil status
      lines = out.lines
      header = lines.index { |line| line.start_with?("shelf — Shelf") }
      assert_match(/^  A deliberately long shelf description/, lines[header + 1],
                   "the description renders directly under the header")
      assert_match(/^  \S/, lines[header + 2], "long descriptions wrap onto further indented lines")
      assert_match(/house measure\.$/, lines[header + 2].chomp, "the prose tail survives the wrap whole")
    end
  end

  def test_list_census_long_adds_one_description_line_per_described_source
    with_list_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      catalog[:source_records].insert(slug: "lex", kind: "description",
                                      body: "The reference shelf.", provenance: "dossier")
      catalog.disconnect
      out, _err, status = with_config(config) { run_cli(%w[list --long]) }
      assert_nil status
      assert_match(/^\s+The reference shelf\.$/, out)
      description_lines = out.lines.count { |line| line.match?(/\A\s+\S/) }
      assert_equal 1, description_lines,
                   "only the described source gets a description line (zero fields suppressed)"
    end
  end

  def test_list_long_and_dry_run_flag_validations
    with_list_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[list shelf --long]) }
      assert_equal 1, status
      assert_match(/--long expands the bare census/, err)

      _out, err, status = with_config(config) { run_cli(%w[list --dry-run]) }
      assert_equal 1, status
      assert_match(/--dry-run composes with --export-source-dossiers/, err)

      _out, err, status = with_config(config) { run_cli(%w[list shelf --export-source-dossiers]) }
      assert_equal 1, status
      assert_match(/scaffolds ALL registered sources/, err)
    end
  end

  def test_list_export_source_dossiers_scaffolds_every_registered_source_idempotently
    with_list_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list --export-source-dossiers]) }
      assert_nil status
      assert_match(/scaffolded 3, 0 existing untouched/, out)
      assert_match(/honest stub/, out, "scratch sources carry no library.md prose — stubs, said so")
      shelf_dir = Nabu::SourceShelf.dir(config)
      assert File.file?(File.join(shelf_dir, "shelf.md"))
      assert File.file?(File.join(shelf_dir, "lex.md"))
      assert File.file?(File.join(shelf_dir, "library.md"))

      out, _err, status = with_config(config) { run_cli(%w[list --export-source-dossiers]) }
      assert_nil status
      assert_match(/scaffolded 0, 3 existing untouched/, out, "the export is idempotent")
    end
  end

  def test_list_documents_enumerates_with_flags_and_an_honest_tail
    with_list_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list shelf --documents]) }
      assert_nil status
      assert_match(/urn:nabu:shelf:alpha — Alpha \[grc\] open/, out)
      assert_match(/urn:nabu:shelf:beta — Beta \[lat\] nc \(retired upstream\)/, out)
      assert_match(/urn:nabu:shelf:gone — Gone \[grc\] nc \(withdrawn\)/, out)

      out, _err, status = with_config(config) { run_cli(%w[list shelf --documents --limit 1]) }
      assert_nil status
      assert_match(/… 2 more — raise --limit \(0 = all\)/, out)
    end
  end

  def test_list_documents_filters_compose
    with_list_corpus do |config|
      out, _err, _status = with_config(config) { run_cli(%w[list shelf --documents --lang lat]) }
      assert_match(/urn:nabu:shelf:beta/, out)
      refute_match(/urn:nabu:shelf:alpha/, out)

      out, _err, _status = with_config(config) { run_cli(%w[list shelf --documents --license open]) }
      assert_match(/urn:nabu:shelf:alpha/, out)
      refute_match(/urn:nabu:shelf:beta/, out)

      out, _err, _status = with_config(config) { run_cli(%w[list shelf --documents --withdrawn]) }
      assert_match(/urn:nabu:shelf:gone/, out)
      assert_match(/urn:nabu:shelf:beta/, out, "retired upstream is part of the stewardship lens")
      refute_match(/urn:nabu:shelf:alpha/, out)

      out, _err, _status = with_config(config) { run_cli(%w[list shelf --documents --century -2]) }
      assert_match(/urn:nabu:shelf:alpha/, out)
      refute_match(/urn:nabu:shelf:beta/, out)
    end
  end

  def test_list_entries_enumerates_headwords_with_prefix_folding
    with_list_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list lex --entries]) }
      assert_nil status
      assert_match(/bʰer- \[sla-pro\] — to carry/, out)
      assert_match(/bogъ \[sla-pro\] — god/, out)

      out, _err, _status = with_config(config) { run_cli(%w[list lex --entries --prefix bh]) }
      assert_match(/bʰer-/, out, "ASCII bh reaches the folded proto headword")
      refute_match(/bogъ/, out)
    end
  end

  # The name a reader types for a dictionary is the dictionary's own
  # (its urns read urn:nabu:dict:sla-pro:…), in any case: it reaches the
  # shelf holding it, narrowed to that dictionary, and the header names
  # where the catalog files it.
  def test_list_takes_a_dictionary_name_in_any_case
    with_list_corpus do |config|
      out, err, status = with_config(config) { run_cli(%w[list SLA-PRO --entries --prefix bh]) }
      assert_nil status, err
      refute_match(/unknown source/, out + err)
      assert_match(/\Asla-pro — Proto-Slavic, a dictionary of the lex shelf$/, out)
      assert_match(/bʰer- \[sla-pro\] — to carry/, out)

      out, _err, status = with_config(config) { run_cli(%w[list Lex --entries]) }
      assert_nil status
      assert_match(/\ALex → lex$/, out)
      assert_match(/bogъ \[sla-pro\]/, out)
    end
  end

  def test_list_entries_on_a_passage_shelf_misses_honestly_exit_zero
    with_list_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list shelf --entries]) }
      assert_nil status, "an honest miss is not a failure"
      assert_match(/no dictionary entries/, out)
      assert_match(/--documents/, out, "the miss points at the lens that works")
    end
  end

  def test_list_collections_census_and_honest_miss
    with_list_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list library --collections]) }
      assert_nil status
      assert_match(/slavistics\s+docs=2/, out)
      assert_match(/articles\s+docs=1/, out)

      out, _err, status = with_config(config) { run_cli(%w[list shelf --collections]) }
      assert_nil status, "an honest miss is not a failure"
      assert_match(/no collection segments/, out)
    end
  end

  # -- list --loans (P34-2): the loans census + the saturation enumeration ---

  def test_list_loans_census_and_honest_miss
    with_loans_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list cs --loans]) }
      assert_nil status
      assert_match(/grc\s+tokens=3\s+passages=2\s+docs=1/, out)
      assert_match(/Akkadian\s+tokens=1\s+passages=1\s+docs=1/, out, "verbatim codes census too")
      assert_match(/hbo\s+tokens=1\s+passages=1\s+docs=1/, out)

      out, _err, status = with_config(config) { run_cli(%w[list plain --loans]) }
      assert_nil status, "an honest miss is not a failure"
      assert_match(/no loan annotations/, out)
    end
  end

  def test_list_loans_code_ranks_documents_by_saturation
    with_loans_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list cs --loans grc]) }
      assert_nil status
      assert_match(/urn:nabu:cs:a — Alpha \[cop\] tokens=3 passages=2/, out)
      refute_match(/urn:nabu:cs:b/, out)

      out, _err, status = with_config(config) { run_cli(%w[list cs --loans xyz]) }
      assert_nil status, "an unattested code is an honest miss, exit 0"
      assert_match(/no documents carry/, out)
    end
  end

  # The help promised a "census (bare)" that `list --loans` alone refused:
  # the census is one SOURCE's, and the help and the refusal now say so.
  def test_list_loans_help_names_the_source_it_needs
    out, = capture_io { Nabu::CLI.command_help(Thor::Base.shell.new, "list") }
    flat = out.gsub(/\s+/, " ")

    assert_match(/--loans=\[CODE\]\] # With a SOURCE: the loan-origin census/, flat)
    refute_match(/The loan-origin census \(bare\)/, flat)
  end

  def test_list_loans_flag_guards
    with_loans_corpus do |config|
      with_config(config) do
        _out, err, status = run_cli(%w[list --loans])
        assert_equal 1, status
        assert_match(/give a SOURCE/, err)
        assert_match(/reads one source's loan annotations.*nabu list coptic-scriptorium --loans/, err)

        _out, err, status = run_cli(%w[list cs --loans grc --documents])
        assert_equal 1, status
        assert_match(/one of/, err)
      end
    end
  end

  def test_list_flag_guards_are_honest
    with_list_corpus do |config|
      with_config(config) do
        _out, err, status = run_cli(%w[list --documents])
        assert_equal 1, status
        assert_match(/give a SOURCE/, err)

        _out, err, status = run_cli(%w[list shelf --documents --entries])
        assert_equal 1, status
        assert_match(/one of/, err)

        _out, err, status = run_cli(%w[list lex --prefix bh])
        assert_equal 1, status
        assert_match(/--prefix.*--entries/, err)

        _out, err, status = run_cli(%w[list shelf --entries --license open])
        assert_equal 1, status
        assert_match(/--license.*--documents/, err)
      end
    end
  end

  # -- P44-r1: bare `list SOURCE --lang X` implies the natural mode ----------

  def test_list_bare_lang_on_a_dictionary_shelf_implies_entries
    with_list_corpus do |config|
      # lex owns dictionary rows (sla-pro) → the natural mode is --entries.
      out, _err, status = with_config(config) { run_cli(%w[list lex --lang sla-pro]) }
      assert_nil status, "the implied mode lists, it does not refuse"
      assert_match(/^entries \(implied by --lang sla-pro\) — lex is a dictionary shelf/, out,
                   "the header announces the implication so it stays legible")
      assert_match(/bʰer- \[sla-pro\] — to carry/, out, "the entries in that language list")
      assert_match(/bogъ \[sla-pro\] — god/, out)
    end
  end

  def test_list_bare_lang_on_a_text_shelf_implies_documents
    with_list_corpus do |config|
      # shelf owns passages, no dictionary rows → the natural mode is --documents.
      out, _err, status = with_config(config) { run_cli(%w[list shelf --lang grc]) }
      assert_nil status
      assert_match(/^documents \(implied by --lang grc\) — shelf is a text shelf/, out,
                   "the text-shelf header announces the documents implication")
      assert_match(/urn:nabu:shelf:alpha — Alpha \[grc\]/, out, "the grc documents list")
      refute_match(/urn:nabu:shelf:beta/, out, "the lat document is filtered out")
    end
  end

  def test_list_bare_lang_still_refuses_where_no_mode_can_be_implied
    with_list_corpus do |config|
      with_config(config) do
        # No SOURCE: the census spans the whole library — nothing to imply.
        _out, err, status = run_cli(%w[list --lang grc])
        assert_equal 1, status
        assert_match(/--lang needs a SOURCE/, err)
        assert_match(/nabu list SOURCE --lang CODE/, err, "the refusal names what works")

        # --collections is a census grain that does not filter by language.
        _out, err, status = run_cli(%w[list library --lang deu --collections])
        assert_equal 1, status
        assert_match(/--lang filters.*not --collections/, err)
        assert_match(%r{--documents/--entries}, err, "the refusal names the lenses that DO filter by language")

        # --loans has its own axis (loan-origin code), not language.
        _out, err, status = run_cli(%w[list shelf --lang grc --loans])
        assert_equal 1, status
        assert_match(/--lang filters.*not --loans/, err)
      end
    end
  end

  # -- P28-4: the grouped one-page source map (--sources) --------------------

  def seed_source_map(config)
    catalog = Nabu::Store.connect(config.catalog_path)
    { "grc" => "Hellenic < Indo-European", "lat" => "Italic < Indo-European",
      "sla-pro" => "Slavic < Balto-Slavic < Indo-European (reconstructed)" }.each do |code, body|
      catalog[:language_records].insert(lang_code: code, kind: "family", body: body, source: "dossier")
    end
    catalog[:source_records].insert(
      slug: "shelf", kind: "description", provenance: "dossier",
      body: "A fixture shelf of Greek and Latin editions assembled purely so the one-page map renderer " \
            "meets a first sentence overrunning the hundred-character measure. Second sentence never shows."
    )
    catalog.disconnect
  end

  def test_list_sources_renders_the_grouped_one_page_map
    with_list_corpus do |config|
      seed_source_map(config)
      out, _err, status = with_config(config) { run_cli(%w[list --sources]) }
      assert_nil status
      assert_operator out.index("Greek & Latin"), :<, out.index("Slavic"), "the curated header order is pinned"
      assert_operator out.index("Slavic"), :<, out.index("Other"), "the honest residue closes the map"
      shelf_line = out.lines.find { |line| line.include?("shelf — ") }
      assert_match(/\A  shelf — A fixture shelf of Greek and Latin editions/, shelf_line)
      assert_match(/…$/, shelf_line.chomp, "an overlong first sentence truncates with an honest ellipsis")
      refute_match(/Second sentence/, out, "only the FIRST sentence of the dossier description renders")
      assert_match(/^  lex — no description; nabu ingest --shelf source lex$/, out,
                   "an undescribed source renders the honest stub hint")
      assert_match(%r{nabu list SLUG for the full card · docs/library\.md for the survey}, out)
    end
  end

  def test_list_sources_off_tag_reads_from_the_registry
    with_list_corpus do |config|
      seed_source_map(config)
      File.write(config.sources_path, <<~YAML)
        shelf:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
        lex:
          adapter: TestAdapter
          wired: false
          sync_policy: frozen
        library:
          adapter: TestAdapter
          wired: true
          kind: shelf
      YAML
      out, _err, status = with_config(config) { run_cli(%w[list --sources]) }
      assert_nil status
      assert_match(/^  lex \(unwired\) — no description/, out, "an unwired source stays visible, tagged (unwired)")
      refute_match(/shelf \(off\)/, out)
    end
  end

  def test_list_sources_composes_with_nothing
    with_list_corpus do |config|
      with_config(config) do
        [%w[list shelf --sources], %w[list --sources --long], %w[list --sources --documents],
         %w[list --sources --export-source-dossiers]].each do |argv|
          _out, err, status = run_cli(argv)
          assert_equal 1, status, "#{argv.join(' ')} must be a named error"
          assert_match(/--sources/, err)
        end
      end
    end
  end

  def test_help_list_documents_the_sources_map
    out, _err, _status = run_cli(%w[help list])
    assert_match(/--sources/, out)
    assert_match(/grouped/, out, "the map's grouping promise must be taught")
  end

  # -- P35-1: list --axis (the research-axes grouped census) -----------------

  # Bare `--axis`: every axis in the ratified (file) order, each led by its
  # verbatim persona line, members carrying the SAME census fragments the flat
  # view uses, the tag-semantics note stated ONCE.
  def test_list_axis_groups_the_census_under_every_axis_with_persona_lines
    with_axis_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list --axis]) }
      assert_nil status, "the grouped census exits 0"
      # The tag-semantics note is stated exactly once, in the header area.
      assert_equal 1, out.lines.count { |line| line.include?("a source appears under every desk") },
                   "the tag semantics are stated once, not per axis"
      # Axis header = name + the persona rendered VERBATIM (P35-0 render data).
      assert_match(/^classical — The Classicist — Greek and Latin, Homer to the grammarians\.$/, out)
      assert_match(/^slavic — The Slavicist — Cyril and Methodius to the damaskini\.$/, out)
      assert_match(/^reference — The Lexicographer — the dictionary shelves\.$/, out)
      # Members render the same census line, indented under their axis.
      assert_match(/^  shelf\s+docs=2 pass=3\s+langs=grc,lat\s+license=nc,open/, out)
      assert_match(/^  lex\s+dicts=1 entries=2\s+langs=sla-pro\s+license=attribution/, out)
      # Ratified order: classical before slavic before reference (file order).
      assert_operator out.index("classical — "), :<, out.index("slavic — ")
      assert_operator out.index("slavic — "), :<, out.index("reference — ")
    end
  end

  # A source tagged with two axes appears under BOTH — dual-tagging is the
  # point (D35), not a bug to fold away.
  def test_list_axis_renders_a_source_under_each_of_its_axes
    with_axis_corpus do |config|
      out, _err, _status = with_config(config) { run_cli(%w[list --axis]) }
      slavic = out.index("slavic — ")
      reference = out.index("reference — ")
      lex_under_slavic = out.index("  lex", slavic)
      lex_under_reference = out.index("  lex", reference)
      assert_operator lex_under_slavic, :<, reference, "lex renders under slavic"
      assert_operator lex_under_reference, :>, reference, "lex ALSO renders under reference"
    end
  end

  # `--axis NAME`: exactly that one axis's group.
  def test_list_axis_names_a_single_axis
    with_axis_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list --axis slavic]) }
      assert_nil status
      assert_match(/^slavic — The Slavicist/, out)
      assert_match(/^  lex\b/, out)
      assert_match(/^  library\b/, out)
      refute_match(/^classical — /, out, "a single-axis request shows only that axis")
      refute_match(/^reference — /, out)
    end
  end

  # `--axis a,b`: several axes, in the order requested.
  def test_list_axis_selects_several_axes_in_the_requested_order
    with_axis_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list --axis reference,classical]) }
      assert_nil status
      assert_match(/^reference — /, out)
      assert_match(/^classical — /, out)
      refute_match(/^slavic — /, out)
      assert_operator out.index("reference — "), :<, out.index("classical — "),
                      "an explicit list renders in the order the owner asked for"
    end
  end

  # An unknown axis is a clean error naming the known set — the resolution
  # guarantee (never a silent empty group).
  # P77-r2 (owner report 2026-08-13): a scoped axis view's summary is the
  # DEDUPED UNION of the sources it displayed — never the whole-library
  # aggregate. `--axis slavic` shows 2 of the rig's 3 held sources, so the
  # footer says 2.
  def test_list_axis_footer_counts_only_the_union_of_shown_sources
    with_axis_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list --axis slavic]) }
      assert_nil status
      assert_match(/^2 sources · /, out, "the footer aggregates the scoped view, not the library")
    end
  end

  # The dependency survey's F6: enable names what it just pulled in — a
  # package manager prints the install plan — flagging each requirement's
  # nature (a module never rides `sync --all`; a manual drop needs a file).
  def test_enable_prints_the_delta_with_chain_pulled_requirements
    with_provenance_corpus do |config|
      Nabu::Profile.new(%w[solo]).save(config.profile_path)
      out, = with_config(config) { run_cli(%w[enable lex]) }
      assert_match(/^newly resolved: 2 sources — lex; pulls in \(required\): dep-mod \(module, for lex\)$/, out)

      out, = with_config(config) { run_cli(%w[enable lex]) }
      assert_match(/^newly resolved: nothing \(already covered\)$/, out)
    end
  end

  def test_enable_delta_flags_a_manual_drop_requirement
    entry = Nabu::SourceRegistry::Entry.new(slug: "trismegistos-geo", wired: true, sync_policy: "manual",
                                            adapter_class_name: "Nabu::Adapters::TrismegistosGeo")
    assert_equal "manual drop — nabu sync trismegistos-geo after the file lands",
                 Nabu::CLI.new.send(:requirement_nature, entry)
    plain = entry.with(adapter_class_name: "Nabu::Adapters::Perseus")
    assert_nil Nabu::CLI.new.send(:requirement_nature, plain)
  end

  # P77-r2: the enablement printout groups by PROVENANCE — core (enabled by
  # default, even with no profile entry) first, then each axis entry with
  # the members it pulls in, then the individually enabled remainder; every
  # source once, and the headline count is the deduped union.
  def test_enablement_printout_groups_by_provenance_with_a_union_count
    with_provenance_corpus do |config|
      out, = with_config(config) { run_cli(%w[enable lex]) }
      assert_match(/^enabled: lex/, out)
      assert_match(/^enabled \(3 entries → 4 distinct sources\):/, out,
                   "the union counts the chain-pulled requirement too")
      assert_match(/^  core \(enabled by default\): core-mod/, out,
                   "core shows under its own heading even with no profile entry")
      assert_match(/^  slavic \(axis\): lex/, out, "an axis entry lists the members it enables")
      assert_match(/^  sources: solo/, out, "the individual remainder — already-covered members excluded")
      refute_match(/^  sources: .*lex/, out, "lex appears once, under its covering axis")
      assert_match(/^  required: dep-mod \(by lex\)/, out,
                   "a chain-pulled requirement names its dependents — the package-manager provenance")
    end
  end

  def with_provenance_corpus
    Dir.mktmpdir("nabu-cli-provenance") do |root|
      File.write(File.join(root, "axes.yml"), <<~YAML)
        classical:
          persona: "The Classicist."
          desc: "test desk"
        slavic:
          persona: "The Slavicist."
          desc: "test desk"
      YAML
      sources = File.join(root, "sources.yml")
      File.write(sources, "core-mod:\n  adapter: TestAdapter\n  wired: false\n  sync_policy: manual\n  " \
                          "group: core\n  kind: module\n  axes: [classical]\n" \
                          "lex:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: manual\n  " \
                          "axes: [slavic]\n  requires: [dep-mod]\n" \
                          "dep-mod:\n  adapter: TestAdapter\n  wired: false\n  sync_policy: manual\n  " \
                          "kind: module\n  axes: [classical]\n" \
                          "solo:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: manual\n  " \
                          "axes: [classical]\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      Nabu::Profile.new(%w[slavic solo]).save(config.profile_path)
      yield config
    end
  end

  # P77 rider (owner ruling 2026-08-13): the functional sets — core, signs,
  # quickstart — resolve wherever --axis takes a name (an axis is a tag over
  # the source list; the sets are the same kind of tag, minus the persona).
  def test_list_axis_resolves_the_core_functional_set
    with_axis_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list --axis core]) }
      assert_nil status
      assert_match(/^core — The auto-enabled minimum/, out)
      refute_match(/^classical — /, out, "a set request shows only that set")
    end
  end

  def test_sync_axis_refuses_a_functional_set_naming_the_group_door
    with_axis_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[sync --axis core]) }
      assert_equal 1, status
      assert_match(/"core" is a functional set, not a desk axis/, err)
      assert_match(/nabu sync core/, err, "the refusal teaches the group sweep")
    end
  end

  # The auto-sync half of the ruling: core is the minimum set a new install
  # carries — the box's FIRST real sync request sweeps any never-synced core
  # member first; --parse-only never acquires; once synced, never re-rides.
  def test_first_real_sync_sweeps_the_missing_core_set_first_and_only_once
    with_auto_core_corpus do |config|
      out, _err, st = with_config(config) { run_cli(%w[sync corpus --parse-only]) }
      assert_nil st
      refute_match(/core set first/, out, "--parse-only never acquires — no auto sweep")

      out, _err, st = with_config(config) { run_cli(%w[sync corpus]) }
      assert_nil st
      assert_match(/core set first .*core-mod/, out)
      assert_match(/dependency chain first: .*gaz-mod \(for corpus\)/, out,
                   "the requested source's never-synced requirements sweep first — P77-r3")
      assert_match(/core-dep-mod \(for core-mod\)/, out,
                   "the CORE MEMBERS' own chains close too — the P77 survey's coverage fix")
      assert_match(/core-mod\s/, out, "the missing core member synced before the request")

      out, _err, st = with_config(config) { run_cli(%w[sync corpus]) }
      assert_nil st
      refute_match(/core set first/, out, "a synced core member never re-rides — " \
                                          "`nabu sync core` is the explicit re-run")
      refute_match(/dependency chain/, out, "a synced requirement never re-rides either")
    end
  end

  # The sentinel finding (P77 survey): a FAILED requirement attempt mints
  # a sources row but never last_sync_at — the sweep must RETRY it on the
  # next sync, not count it synced forever.
  def test_a_failed_requirement_retries_on_the_next_sync
    Dir.mktmpdir("nabu-cli-retry") do |root|
      %w[corpus flaky-mod].each do |slug|
        dir = File.join(root, "canonical", slug)
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "#{slug}.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      end
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: QuickstartFetchAdapter\n  wired: true\n  sync_policy: manual\n  " \
                          "requires: [flaky-mod]\n" \
                          "flaky-mod:\n  adapter: QuickstartFailingAdapter\n  wired: false\n  " \
                          "sync_policy: manual\n  kind: module\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      out, err, st = with_config(config) { run_cli(%w[sync corpus]) }
      assert_nil st, "a failed requirement is contained — the requested sync still runs"
      assert_match(/dependency chain first: .*flaky-mod/, out)
      assert_match(/prerequisite auto-sync: flaky-mod failed/, err)

      out, _err, _st = with_config(config) { run_cli(%w[sync corpus]) }
      assert_match(/dependency chain first: .*flaky-mod/, out,
                   "a row without last_sync_at is NOT synced — the sweep retries")
    end
  end

  # The disable finding (P77 survey): disabling a still-required source is
  # overridden by the closure — the printout must say so, never pretend.
  def test_disabling_a_still_required_source_says_it_stays_enabled
    with_provenance_corpus do |config|
      with_config(config) { run_cli(%w[enable lex]) }
      _out, err, _st = with_config(config) { run_cli(%w[disable dep-mod]) }
      assert_match(/dep-mod stays enabled — required by lex/, err,
                   "the closure re-adds it; silence would be a lie")
    end
  end

  def with_auto_core_corpus
    Dir.mktmpdir("nabu-cli-autocore") do |root|
      %w[corpus core-mod core-dep-mod gaz-mod].each do |slug|
        dir = File.join(root, "canonical", slug)
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "#{slug}.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      end
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: QuickstartFetchAdapter\n  wired: true\n  sync_policy: manual\n  " \
                          "requires: [gaz-mod]\n" \
                          "core-mod:\n  adapter: QuickstartFetchAdapter\n  wired: false\n  sync_policy: manual\n  " \
                          "group: core\n  kind: module\n  requires: [core-dep-mod]\n" \
                          "core-dep-mod:\n  adapter: QuickstartFetchAdapter\n  wired: false\n  " \
                          "sync_policy: manual\n  " \
                          "kind: module\n" \
                          "gaz-mod:\n  adapter: QuickstartFetchAdapter\n  wired: false\n  sync_policy: manual\n  " \
                          "kind: module\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      yield config
    end
  end

  def test_list_axis_unknown_names_the_known_set
    with_axis_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[list --axis nope]) }
      assert_equal 1, status
      assert_match(/unknown axis "nope"/, err)
      assert_match(/classical.*slavic.*reference/, err, "the miss names the known axes")
      assert_match(/functional sets: core, signs, quickstart/, err,
                   "the miss teaches the sets beside the desks (P77 rider)")
    end
  end

  # The owner ruling: bare `nabu list` stays FLAT and byte-unchanged — the
  # axis grouping is opt-in only.
  def test_list_without_axis_stays_flat_and_ungrouped
    with_axis_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[list]) }
      assert_nil status
      refute_match(/appears under every desk/, out, "the flat census carries no axis note")
      refute_match(/The Classicist/, out, "the flat census carries no persona lines")
      assert_match(/^shelf\s+docs=2 pass=3/, out, "the flat census line is unindented and unchanged")
    end
  end

  # -- focus profile (P40-f) -------------------------------------------------

  def write_profile(config, *entries)
    Nabu::Profile.new(entries).save(config.profile_path)
  end

  # The `focus` alias promised "one release" when enable/disable replaced
  # it and outlived that by several; it is gone. The word still answers —
  # with an error naming each replacement — so an old script fails loudly
  # and tells its reader what to type instead, and the profile is untouched.
  def test_focus_is_removed_with_an_error_naming_the_replacements
    with_axis_corpus do |config|
      write_profile(config, "slavic")
      [%w[focus], %w[focus only lex], %w[focus add lex], %w[focus drop slavic], %w[focus clear]].each do |argv|
        _out, err, status = with_config(config) { run_cli(argv) }
        assert_equal 1, status, "#{argv.join(' ')} fails"
        assert_match(/`nabu focus` was removed/, err)
        assert_match(/nabu enable/, err)
        assert_match(/nabu disable/, err)
        assert_equal %w[slavic], Nabu::Profile.load(config.profile_path).entries, "#{argv.join(' ')} changes nothing"
      end
    end
  end

  # Bare `enable` shows the enabled set (the one thing bare `focus` did that
  # no other command did); an absent config on a built library migrates to
  # every synced source, so the fixture's three sources show.
  def test_bare_enable_shows_the_enabled_set
    with_axis_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[enable]) }
      assert_nil status
      assert_match(/enabled \(3 entries → 3 distinct sources\)/, out)
      assert_match(/sources:.*lex.*library.*shelf/, out)
    end
  end

  def test_focus_is_not_listed_in_help
    out, = run_cli(%w[help])
    assert_match(/ enable \[AXIS/, out, "the help listing is the one read")
    refute_match(/ focus /, out)
  end

  def test_focus_drift_in_the_file_warns_and_is_ignored_never_crashes
    with_axis_corpus do |config|
      # A hand-edit left a name the registry no longer knows.
      write_profile(config, "slavic", "ghost")
      out, err, status = with_config(config) { run_cli(%w[status]) }
      assert_nil status, "drift never crashes the everyday view"
      assert_match(/ignoring ghost/, err)
      assert_match(/^library\s/, out, "the known part of the focus still scopes")
    end
  end

  def test_status_scopes_to_focus_with_shelves_always_and_an_exact_footer
    with_axis_corpus do |config|
      write_profile(config, "reference") # → lex ; library is a shelf (always)
      out, err, status = with_config(config) { run_cli(%w[status]) }
      assert_nil status
      assert_match(/^lex\s/, out, "the focused source shows")
      assert_match(/^library\s/, out, "the owner's shelf always shows")
      refute_match(/^shelf\s/, out, "a non-enabled source is hidden")
      assert_match(/enabled: 1 entry → 2 of 3 sources — not enabled: shelf \(--all shows it\)/, err,
                   "a small gap is named, never a guessing-game count (P44-i2); " \
                   "the entry→source arrow expands entries to resolved sources")
    end
  end

  def test_status_all_overrides_the_focus_profile
    with_axis_corpus do |config|
      write_profile(config, "reference")
      out, err, status = with_config(config) { run_cli(%w[status --all]) }
      assert_nil status
      assert_match(/^shelf\s/, out, "--all reveals the hidden source")
      refute_match(/focused on/, err, "--all is quiet — nothing hidden")
    end
  end

  # P46-r3 (owner: "we need nabu status/list --disabled in addition to
  # --all"): the browse-the-menu view — ONLY the rows enable would add.
  def test_status_disabled_shows_the_not_enabled_complement
    with_axis_corpus do |config|
      write_profile(config, "reference") # → lex enabled; `shelf` (a source) not
      out, err, status = with_config(config) { run_cli(%w[status --disabled]) }
      assert_nil status
      assert_match(/^shelf\s/, out, "the not-enabled source IS the view")
      refute_match(/^lex\s/, out, "an enabled source is hidden")
      refute_match(/^library\s/, out, "a shelf is always enabled — never in the complement")
      assert_match(/not enabled: 1 row — nabu enable/, err, "the on-ramp footer")
    end
  end

  def test_status_disabled_with_everything_enabled_says_so
    with_axis_corpus do |config|
      write_profile(config, "classical", "reference", "slavic")
      out, err, status = with_config(config) { run_cli(%w[status --disabled]) }
      assert_nil status
      refute_match(/^(shelf|lex|library)\s/, out, "nothing to show — the complement is empty")
      refute_match(/No sources registered/, out,
                   "the empty-registry banner never fires on an empty menu (stderr carries the state)")
      assert_match(/everything registered is enabled on this box/, err)
    end
  end

  def test_status_refuses_all_with_disabled
    with_axis_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[status --all --disabled]) }
      refute_nil status, "contradictory flags must refuse"
      assert_match(/--all and --disabled are exclusive/, err)
    end
  end

  # P46-r3 follow-up (owner report 2026-07-26: `list --disabled` printed
  # "nothing held yet — run nabu sync" while `status --disabled` showed the
  # row): the disabled MENU is registry-driven — a never-synced complement
  # row is the norm there, not an absence. Census fragments where the
  # catalog holds the slug; an honest per-row "nothing held yet" where not.
  def test_list_disabled_shows_the_not_enabled_complement
    with_axis_corpus do |config|
      File.write(config.sources_path, "#{File.read(config.sources_path)}ghost:\n  " \
                                      "adapter: TestAdapter\n  wired: false\n  " \
                                      "sync_policy: manual\n  axes: [classical]\n")
      write_profile(config, "reference")
      out, err, status = with_config(config) { run_cli(%w[list --disabled]) }
      assert_nil status
      assert_match(/^shelf\s+docs=/, out, "a synced not-enabled source shows its census row")
      assert_match(/^ghost\s+nothing held yet/, out,
                   "a NEVER-synced complement row still shows — the menu is registry-driven")
      refute_match(/^lex\s/, out, "an enabled source is hidden")
      refute_match(/nothing held yet — run nabu sync/, out,
                   "the empty-catalog banner never fires on the menu view")
      assert_match(/not enabled: 2 rows — nabu enable/, err)
    end
  end

  # P44-r3b: an ABSENT config on a box that already built a library MIGRATES
  # once — every synced source is written out and announced, so no visibility is
  # silently lost. After migration the enabled set is exactly the synced sources,
  # so `status` equals `status --all` on stdout (no modules here to differ).
  # P44-r3b merge review: the owner's real box carried an EMPTY focus-era
  # profile.yml (the P40-f scaffold, never used) — "no focus trim", not
  # "nothing enabled". A legacy empty file migrates exactly like an absent
  # one; an empty file saved under the NEW enablement header governs as
  # deliberately empty (disable-everything never re-migrates).
  def test_legacy_empty_profile_migrates_but_new_format_empty_governs
    with_axis_corpus do |config|
      FileUtils.mkdir_p(File.dirname(config.profile_path))
      File.write(config.profile_path, "# nabu focus profile — your personal research interest\nfocus: []\n")
      out, err, status = with_config(config) { run_cli(%w[status]) }
      assert_nil status
      assert_match(/enablement: wrote/, err, "a legacy empty scaffold migrates like an absent file")
      assert_match(/\blex\b/, out, "the migrated set shows the built library")

      Nabu::Profile.new([]).save(config.profile_path)
      out2, err2, status2 = with_config(config) { run_cli(%w[status]) }
      assert_nil status2
      refute_match(/enablement: wrote/, err2, "a new-format empty file never re-migrates")
      refute_match(/\blex\b/, out2, "deliberately-empty governs: the source rows hide")
    end
  end

  def test_status_without_a_profile_migrates_the_built_library_once
    with_axis_corpus do |config|
      refute Nabu::Profile.exist?(config.profile_path), "no config to start"
      migrated_out, err, = with_config(config) { run_cli(%w[status]) }
      assert_match(%r{wrote local/config/profile\.yml enabling your 3 synced sources}, err)
      assert_equal %w[lex library shelf], Nabu::Profile.load(config.profile_path).entries
      all_out, = with_config(config) { run_cli(%w[status --all]) }
      assert_equal all_out, migrated_out, "the migrated enabled set shows the whole built library"
    end
  end

  # A truly fresh box (no library, no config, no quickstart tags) enables
  # nothing by default — the honest empty-state, not "everything" (the inversion).
  def test_status_on_a_fresh_box_shows_the_empty_state
    Dir.mktmpdir("nabu-cli-fresh") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: auto\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      _out, err, status = with_config(config) { run_cli(%w[status]) }
      assert_nil status
      assert_match(/no sources enabled — nabu enable/, err)
      refute Nabu::Profile.exist?(config.profile_path), "the empty-state never writes a config"
    end
  end

  def test_status_source_detail_ignores_the_focus_profile
    with_axis_corpus do |config|
      write_profile(config, "reference") # hides `shelf`
      out, _err, status = with_config(config) { run_cli(%w[status shelf]) }
      assert_nil status
      assert_match(/^shelf {2}\(/, out, "an explicitly named source shows regardless of focus")
    end
  end

  def test_list_census_scopes_to_focus
    with_axis_corpus do |config|
      write_profile(config, "reference")
      out, err, status = with_config(config) { run_cli(%w[list]) }
      assert_nil status
      assert_match(/^lex\s/, out)
      assert_match(/^library\s/, out)
      refute_match(/^shelf\s/, out)
      assert_match(/enabled: 1 entry → 2 of 3 sources — not enabled: shelf \(--all shows it\)/, err,
                   "the census footer names a small gap too (P44-i2), " \
                   "with the entry→source arrow")
    end
  end

  def test_health_scopes_to_focus
    with_axis_corpus do |config|
      write_profile(config, "reference")
      out, _err, = with_config(config) { run_cli(%w[health]) }
      assert_match(/^lex\s/, out, "a focused source is checked")
      refute_match(/^shelf\s+ok/, out, "an unfocused source is not in the check")
    end
  end

  # -- enable / disable (P44-r3b) --------------------------------------------

  # A blocked (grant-gated private research) source, with its grant block, so
  # the enable-time grant flow and the axis skip line have something real.
  def blocked_grant_yaml(slug, axes: nil)
    axes_line = axes ? "  axes: [#{axes}]\n" : ""
    <<~YAML
      #{slug}:
        adapter: TestAdapter
        wired: true
        sync_policy: manual
        availability: blocked
      #{axes_line}  grant_required: true
        grant:
          terms: any use, per-base attribution required
          request_hint: contact the source (example.org) for a license grant
    YAML
  end

  def test_enable_disable_round_trip_axis_source_and_unknown_name
    with_axis_corpus do |config|
      out, = with_config(config) { run_cli(%w[enable reference]) }
      assert_match(/enabled: reference/, out)
      assert_includes Nabu::Profile.load(config.profile_path).entries, "reference"

      with_config(config) { run_cli(%w[enable shelf]) } # a source by slug
      assert_includes Nabu::Profile.load(config.profile_path).entries, "shelf"

      with_config(config) { run_cli(%w[disable reference]) }
      refute_includes Nabu::Profile.load(config.profile_path).entries, "reference"

      _o, err, status = with_config(config) { run_cli(%w[enable bogus]) }
      assert_equal 1, status
      assert_match(/enable: unknown name "bogus"/, err)
    end
  end

  # Owner feature (2026-10-13): `enable all` switches on everything the
  # box can sync unattended in one move — the access-gated rows (blocked,
  # grant-gated, credential-bound) are skipped with their reasons printed,
  # because each of those must be enabled by name to run its own flow.
  def test_enable_all_enables_every_ungated_source_and_names_the_gated_skips
    with_axis_corpus do |config|
      File.write(config.sources_path, File.read(config.sources_path) + <<~YAML)
        gated:
          adapter: TestAdapter
          wired: false
          sync_policy: manual
          availability: blocked
          grant_required: true
          grant: {terms: "local research use only", request_hint: "contact the member desk for a license grant"}
          axes: [classical]
      YAML
      out, err, status = with_config(config) { run_cli(%w[enable all]) }
      assert_nil status, err
      entries = Nabu::Profile.load(config.profile_path).entries
      assert_includes entries, "shelf"
      assert_includes entries, "lex"
      refute_includes entries, "gated", "access-gated sources never ride enable all"
      assert_match(/enable all → \d+ ungated sources/, out)
      assert_match(/skipped as access-gated/, out)
      assert_match(/gated \(blocked, grant-gated\)/, out)

      # Idempotent: a second run changes nothing and still succeeds.
      _out2, _err2, status2 = with_config(config) { run_cli(%w[enable all]) }
      assert_nil status2
      assert_equal entries.sort, Nabu::Profile.load(config.profile_path).entries.sort
    end
  end

  def test_enable_all_refuses_mixed_with_other_names
    with_axis_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[enable all shelf]) }
      assert_equal 1, status
      assert_match(/enable all: stands alone/, err)
    end
  end

  def test_enable_blocked_source_runs_the_grant_flow_records_then_skips_on_ack
    Dir.mktmpdir("nabu-cli-blocken") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, blocked_grant_yaml("secret"))
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      out, _err, status = with_config(config) do
        with_stdin("granted\n", tty: true) { run_cli(%w[enable secret]) }
      end
      assert_nil status
      assert_match(/fetch requires a GRANT/, out, "the terms show at enable time")
      assert_match(/type `granted`/, out)
      assert_match(/grant acknowledged — recorded, enabling/, out)
      assert_includes Nabu::Profile.load(config.profile_path).entries, "secret"
      assert_equal 1, grant_ack_count(config, "secret")

      out2, = with_config(config) do
        with_stdin("", tty: false) { run_cli(%w[enable secret]) }
      end
      assert_match(/grant already acknowledged — enabling/, out2, "a recorded ack skips the prompt honestly")
      refute_match(/type `granted`/, out2)
    end
  end

  def test_enable_blocked_source_refusal_adds_nothing
    Dir.mktmpdir("nabu-cli-blocken2") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, blocked_grant_yaml("secret"))
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      _o, err, status = with_config(config) do
        with_stdin("no\n", tty: true) { run_cli(%w[enable secret]) }
      end
      assert_equal 1, status
      assert_match(/contact the source \(example\.org\)/, err, "the request scaffold")
      assert_predicate Nabu::Profile.load(config.profile_path), :empty?, "a refused grant enables nothing"
      assert_equal 0, grant_ack_count(config, "secret")
    end
  end

  def test_enable_axis_skips_blocked_members_with_the_on_ramp_line
    Dir.mktmpdir("nabu-cli-axis-blocked") do |root|
      File.write(File.join(root, "axes.yml"), "iranian:\n  persona: \"The Iranist.\"\n  desc: \"Iranian.\"\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "peo:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: manual\n  " \
                          "axes: [iranian]\n#{blocked_grant_yaml('secret', axes: 'iranian')}")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      out, _err, status = with_config(config) { run_cli(%w[enable iranian]) }
      assert_nil status
      assert_match(/secret is grant-gated — enable it explicitly: nabu enable secret/, out)
      assert_includes Nabu::Profile.load(config.profile_path).entries, "iranian"
      assert_equal 0, grant_ack_count(config, "secret"), "an axis enable never acknowledges a blocked member"

      _o2, err2, = with_config(config) { run_cli(%w[status --all]) }
      # (status --all is the reveal; the default view hides the blocked member)
      out3, _e3, = with_config(config) { run_cli(%w[status]) }
      assert_match(/^peo\s/, out3, "the public axis member is enabled and shows")
      refute_match(/^secret\s/, out3, "the blocked member was never implicitly enabled")
      assert_empty err2.scan("no sources enabled"), "the axis enabled its public member"
    end
  end

  # -- P44-r1 addendum: scoped list/status suppress the whole-library footer -

  def test_list_axis_with_every_member_enabled_is_silent
    with_axis_corpus do |config|
      write_profile(config, "classical") # shelf is classical's only member
      _out, err, status = with_config(config) { run_cli(%w[list --axis classical]) }
      assert_nil status
      refute_match(/enabled: /, err, "no whole-library footer on a scoped request")
      refute_match(/not enabled/, err, "every requested member is enabled — zero-signal silence")
    end
  end

  def test_list_axis_with_gaps_hints_only_the_unenabled_members
    with_axis_corpus do |config|
      write_profile(config, "classical") # shelf enabled; slavic's lex is not
      _out, err, status = with_config(config) { run_cli(%w[list --axis slavic]) }
      assert_nil status
      refute_match(/enabled: /, err, "the whole-library footer is suppressed under --axis")
      assert_match(/1 member not enabled — nabu enable slavic \(lex\)/, err,
                   "the hint names just the gap + the axis on-ramp (library is a shelf, always shown)")
    end
  end

  def test_status_axis_with_gaps_hints_the_enable_on_ramp_not_the_full_footer
    with_axis_corpus do |config|
      write_profile(config, "classical")
      _out, err, status = with_config(config) { run_cli(%w[status --axis slavic]) }
      assert_nil status
      refute_match(/enabled: /, err)
      assert_match(/not enabled — nabu enable slavic \(lex\)/, err)
    end
  end

  def test_list_named_source_hints_enable_only_when_not_enabled
    with_axis_corpus do |config|
      write_profile(config, "reference") # lex enabled; shelf is not
      _out, err, status = with_config(config) { run_cli(%w[list shelf]) }
      assert_nil status
      assert_match(/1 member not enabled — nabu enable shelf/, err)

      _out, err, status = with_config(config) { run_cli(%w[list lex]) }
      assert_nil status
      refute_match(/not enabled/, err, "an enabled source is silent")
    end
  end

  # -- P77-r5: enabled-but-unsynced members must not vanish ------------------

  def test_list_axis_lists_an_enabled_but_unsynced_member_as_unsynced
    with_axis_corpus(unsynced: true) do |config|
      write_profile(config, "classical") # enables shelf AND newbie; newbie never synced
      out, err, status = with_config(config) { run_cli(%w[list --axis classical]) }
      assert_nil status
      assert_match(/^  shelf\s+docs=2/, out, "the synced member still renders its census row")
      assert_match(/1 member enabled, not yet synced — nabu sync newbie/, err,
                   "enabled-but-unsynced is a state, not an absence — it gets its own clause")
      refute_match(/not enabled/, err, "newbie is enabled — the enable hint stays silent")
    end
  end

  def test_list_named_enabled_but_unsynced_source_teaches_the_sync_on_ramp
    with_axis_corpus(unsynced: true) do |config|
      write_profile(config, "classical")
      _out, err, status = with_config(config) { run_cli(%w[list newbie]) }
      assert_equal 1, status
      assert_match(/newbie is registered and enabled but not yet synced — run nabu sync newbie/, err)
      refute_match(/unknown source/, err, "a registered source is never 'unknown'")
    end
  end

  def test_list_named_registered_but_unenabled_source_teaches_the_enable_on_ramp
    with_axis_corpus(unsynced: true) do |config|
      write_profile(config, "shelf") # newbie registered, NOT enabled, no catalog rows
      _out, err, status = with_config(config) { run_cli(%w[list newbie]) }
      assert_equal 1, status
      assert_match(/newbie is registered but not enabled — run nabu enable newbie, then nabu sync newbie/, err)
      refute_match(/unknown source/, err)
    end
  end

  def test_scoped_axis_hint_names_a_blocked_member_individually_with_its_grant_marker
    Dir.mktmpdir("nabu-cli-axis-hint-blocked") do |root|
      File.write(File.join(root, "axes.yml"), "iranian:\n  persona: \"The Iranist.\"\n  desc: \"Iranian.\"\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "peo:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: manual\n  " \
                          "axes: [iranian]\n#{blocked_grant_yaml('secret', axes: 'iranian')}")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      Nabu::Profile.new(%w[peo]).save(config.profile_path) # peo enabled; secret (blocked) is not
      _out, err, status = with_config(config) { run_cli(%w[status --axis iranian]) }
      assert_nil status
      assert_match(/1 member not enabled — secret · grant required \(nabu enable secret\)/, err,
                   "a blocked member is named with its grant marker, never folded into `enable iranian`")
      refute_match(/nabu enable iranian/, err, "the axis enable never carries the blocked member")
    end
  end

  # -- sync governance (P44-r3b) ---------------------------------------------

  # P62 rider (the owner's sync-vs-apply collision): a catalog another
  # process is writing fails the sync in a quarter second with ONE clean
  # sentence — never a BusyException stack minutes into a load.
  def test_sync_on_a_write_locked_catalog_fails_fast_with_one_clean_sentence
    Dir.mktmpdir("nabu-cli-busy") do |root|
      dir = File.join(root, "canonical", "a")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "a.txt"), "Iliad\nμῆνιν\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "a:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: auto\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      holder = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(holder)
      holder.run("BEGIN IMMEDIATE")
      begin
        _o, err, status = with_env("NABU_CATALOG_LOCK_WAIT" => "0") do
          with_config(config) { run_cli(%w[sync a --parse-only]) }
        end
        assert_equal 1, status
        assert_match(/locked by another process/, err)
        assert_match(/wait for it/i, err)
        refute_match(/waiting for the catalog lock/, err, "a 0 bound fails at once")
        refute_match(/BusyException|\.rb:\d+:in/, err, "no stack vomit — the whole point")
      ensure
        holder.run("ROLLBACK")
        holder.disconnect
      end
    end
  end

  # The bounded wait (a queued chain behind a long writer): off a terminal a
  # held catalog is waited out up to --lock-wait, one line naming the wait,
  # and a wait that runs out fails with the same one sentence.
  def test_sync_off_a_terminal_waits_its_bound_for_a_held_catalog
    with_locked_catalog do |config|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      _o, err, status = with_config(config) { run_cli(%w[sync a --parse-only --lock-wait 0.01]) }
      assert_equal 1, status
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :>=, 1, "it waited"
      assert_match(/^waiting for the catalog lock held by .* — up to 1s$/, err)
      assert_match(/locked by another process .*after waiting 1s/, err)
      refute_match(/BusyException|\.rb:\d+:in/, err)
    end
  end

  # `nabu ingest --shelf source` on a held catalog: the one lock sentence,
  # never a backtrace — and nothing lands on the shelf first.
  def test_ingest_shelf_source_on_a_held_catalog_prints_the_one_lock_line
    with_locked_catalog(local_source: true) do |config|
      _o, err, status = with_env("NABU_CATALOG_LOCK_WAIT" => "0") do
        with_config(config) { run_cli(%w[ingest --shelf source a --yes --description Texts.]) }
      end
      assert_equal 1, status
      assert_equal 1, err.lines.size, err
      assert_match(/locked by another process/, err)
      refute_match(/BusyException|\.rb:\d+:in/, err)
      refute_path_exists File.join(config.canonical_dir, "local-source", "a.md"), "nothing lands before the lock"
    end
  end

  def with_locked_catalog(local_source: false)
    Dir.mktmpdir("nabu-cli-busy") do |root|
      dir = File.join(root, "canonical", "a")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "a.txt"), "Iliad\nμῆνιν\n")
      sources = File.join(root, "sources.yml")
      yaml = +"a:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: auto\n"
      yaml << "local-source:\n  adapter: Nabu::Adapters::LocalSource\n  wired: true\n  kind: shelf\n" if local_source
      File.write(sources, yaml)
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      holder = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(holder)
      holder.run("BEGIN IMMEDIATE")
      begin
        yield config
      ensure
        holder.run("ROLLBACK")
        holder.disconnect
      end
    end
  end

  def test_sync_refuses_a_non_enabled_source_but_parse_only_is_the_repair_exception
    Dir.mktmpdir("nabu-cli-gate") do |root|
      %w[a b].each do |slug|
        dir = File.join(root, "canonical", slug)
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "#{slug}.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      end
      sources = File.join(root, "sources.yml")
      File.write(sources, "a:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: auto\n" \
                          "b:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: auto\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      Nabu::Profile.new(%w[a]).save(config.profile_path) # only a enabled

      _o, err, status = with_config(config) { run_cli(%w[sync b]) }
      assert_equal 1, status
      assert_match(/b is not enabled on this box — enable it first: nabu enable b/, err)

      out, _e, st = with_config(config) { run_cli(%w[sync b --parse-only]) }
      assert_nil st, "parse-only is the repair exception — re-derive without acquiring"
      assert_match(/b\s+parse-only/, out)
    end
  end

  def test_sync_all_names_the_enabled_scope_and_syncs_only_the_enabled_set
    Dir.mktmpdir("nabu-cli-allgate") do |root|
      %w[a b].each do |slug|
        dir = File.join(root, "canonical", slug)
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "#{slug}.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      end
      sources = File.join(root, "sources.yml")
      File.write(sources, "a:\n  adapter: QuickstartFetchAdapter\n  wired: true\n  sync_policy: auto\n" \
                          "b:\n  adapter: QuickstartFetchAdapter\n  wired: true\n  sync_policy: auto\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      Nabu::Profile.new(%w[a]).save(config.profile_path) # only a enabled
      out, _err, status = with_config(config) { run_cli(%w[sync --all]) }
      assert_nil status
      assert_match(/syncing 1 enabled source/, out, "the summary names the enabled scope")
      assert_match(/^\s*a\s/, out, "the enabled source syncs")
      refute_match(/^\s*b\s/, out, "a non-enabled source is not swept by --all")
    end
  end

  def test_status_all_reveals_blocked_sources_marked
    Dir.mktmpdir("nabu-cli-blocked-reveal") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "pub:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: manual\n" \
                          "#{blocked_grant_yaml('secret')}")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      out, _err, status = with_config(config) { run_cli(%w[status --all]) }
      assert_nil status
      assert_match(/^secret\s+blocked/, out, "the blocked source is marked in the status column")
      assert_match(/^pub\s/, out, "--all reveals the whole registry")
    end
  end

  # P44-i2 (owner report 2026-07-24: "it's either blocked and not in the list
  # OR unblocked and in the list"): once the grant is acknowledged on this box,
  # the source is NOT blocked here — the status column says `granted`, and
  # `blocked` remains only for the unacknowledged --all reveal (pinned above).
  def test_status_shows_granted_not_blocked_once_the_grant_is_acknowledged
    Dir.mktmpdir("nabu-cli-granted-status") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, blocked_grant_yaml("secret"))
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources,
                                config_path: File.join(File.dirname(sources), "config", "nabu.yml"))
      with_config(config) do
        with_stdin("granted\n", tty: true) { run_cli(%w[enable secret]) }
      end

      out, _err, status = with_config(config) { run_cli(%w[status]) }
      assert_nil status
      assert_match(/^secret\s+granted\s/, out, "an acknowledged grant source reads granted")
      refute_match(/^secret\s+blocked/, out, "'blocked' on a source available on this box is a contradiction")

      long_out, _err2, long_status = with_config(config) { run_cli(%w[status --long]) }
      assert_nil long_status
      assert_match(/^secret\s+granted\(m\)/, long_out, "the long table fuses granted with the cadence letter")
    end
  end

  # -- search/export --source (P22-1) ----------------------------------------

  def test_search_source_scopes_and_unknown_source_misses_honestly
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search μηνιν --source corpus]) }
      assert_nil status
      assert_match(/urn:nabu:test_adapter:one:1/, out)

      _out, err, status = with_config(config) { run_cli(%w[search μηνιν --source nope]) }
      assert_equal 1, status
      assert_match(/unknown source "nope"/, err)
      assert_match(/corpus/, err, "the miss lists the valid slugs")
    end
  end

  def test_export_source_scopes_the_stream
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[export --format plain --source corpus]) }
      assert_nil status
      assert_match(/μῆνιν/, out)

      _out, err, status = with_config(config) { run_cli(%w[export --format plain --source nope]) }
      assert_equal 1, status
      assert_match(/unknown source "nope"/, err)
    end
  end

  # -- search/export --axis membership filter (P37-8) ------------------------

  # `search --axis` expands to the desk's member slugs and filters passages by
  # source membership — the multi-source generalization of --source. alpha
  # holds red+green (synced); beta's gold source is outside it. The footer
  # names the desk.
  def test_search_axis_filters_to_members_and_names_the_desk
    with_axis_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search μηνιν --axis alpha]) }
      assert_nil status
      assert_match(/red-one/, out, "an alpha member is a hit")
      assert_match(/green-one/, out)
      refute_match(/gold-one/, out, "beta's source is outside the alpha desk")
      assert_match(/· axis: alpha/, out, "the footer names the desk")
    end
  end

  # The flat search footer (no --axis) names no axis — the surface is byte-
  # unchanged when the filter is absent (the pinned flat surface).
  def test_search_without_axis_names_no_axis_in_the_footer
    with_axis_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search μηνιν]) }
      assert_nil status
      refute_match(/axis:/, out, "the flat search footer carries no axis fragment")
    end
  end

  # An unknown axis is refused naming the known set — the P35-1 resolution
  # guarantee, applied to the search membership filter.
  def test_search_axis_unknown_names_the_known_set
    with_axis_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[search μηνιν --axis nope]) }
      assert_equal 1, status
      assert_match(/unknown axis "nope"/, err)
      assert_match(/alpha.*beta/, err, "the miss names the known axes")
    end
  end

  # `export --axis` scopes the stream to the desk's members (the same
  # expansion as search); beta = gold only, alpha's sources absent.
  def test_export_axis_scopes_the_stream_to_members
    with_axis_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[export --format jsonl --axis beta]) }
      assert_nil status
      assert_match(/gold-one/, out, "beta's member is in the stream")
      refute_match(/red-one/, out, "an alpha member is outside the beta desk")
      refute_match(/green-one/, out)

      _out, err, bad = with_config(config) { run_cli(%w[export --format plain --axis nope]) }
      assert_equal 1, bad
      assert_match(/unknown axis "nope"/, err)
    end
  end

  # -- nabu axis desk card (P37-8) -------------------------------------------

  # `nabu axis NAME`: the desk card in the `nabu language` mold — persona
  # verbatim, desc, members with enablement + holdings (a disabled, unsynced
  # member says it holds nothing), gold coverage, and the shipped affordances.
  def test_axis_card_renders_persona_desc_members_holdings_gold_and_commands
    with_axis_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[axis alpha]) }
      assert_nil status
      assert_match(/^alpha — The Alphaist — first letters, read whole\.$/, out, "persona verbatim")
      assert_match(/The alpha lane\./, out, "the membership rationale (desc)")
      assert_match(/members \(4\):/, out, "every member the desk tags")
      assert_match(/red\s+wired\s+docs=/, out, "a wired, held member shows its counts")
      assert_match(/green\s+wired\s+docs=/, out)
      assert_match(/blue\s+unwired\s+nothing held yet/, out, "a disabled, unheld member says so")
      # P46-r1 (owner report off the live hebrew card: "why is bridging
      # suddenly 'unwired'?") + the 2026-08-18 semantics ruling: a module
      # wears its KIND on the card, never a wired/unwired label — wired is
      # the channel-verification fact and says nothing about module nature.
      assert_match(/meter\s+module\s+nothing held yet/, out,
                   "a feature module wears its kind, not the unwired label")
      refute_match(/meter\s+unwired/, out)
      assert_match(/gold lemmas:/, out, "the aggregate gold-lemma coverage line")
      assert_match(/commands: nabu list --axis alpha · nabu sync alpha/, out, "the shipped affordances")
    end
  end

  # Bare `nabu axis`: one persona line per desk, in ratified (file) order.
  def test_axis_bare_lists_every_desk_with_its_persona
    with_axis_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[axis]) }
      assert_nil status
      assert_match(/research axes — the library's desks \(2\):/, out)
      assert_match(/^  alpha\s+The Alphaist — first letters, read whole\.$/, out)
      assert_match(/^  beta\s+The Betaist — second letters, read whole\.$/, out)
      assert_operator out.index("alpha"), :<, out.index("beta"), "ratified file order"
      assert_match(/nabu axis NAME for the full desk card/, out)
    end
  end

  # P48-r3: the desk card's languages line — the codes the member sources
  # hold with one merged doc-or-entry count each, holdings descending. The
  # counts are the honesty mechanism: a shelf's 2 entries read as 2 beside
  # a 3-document lane, never hidden behind a bare code list.
  def test_axis_card_languages_line_merges_counts_descending
    with_axis_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[axis slavic]) }
      assert_nil status
      assert_match(/^  languages: deu 3 · sla-pro 2$/, out,
                   "doc counts and shelf entry counts merge, holdings descending")
      out, _err, _status = with_config(config) { run_cli(%w[axis classical]) }
      assert_match(/^  languages: grc 1 · lat 1$/, out, "ties break by code")
    end
  end

  # The house render-cap rule (cap at render, announce truncation): the
  # compact languages line shows ten codes and an honest "… and N more"
  # tail; --long lifts the cap.
  def test_axis_card_languages_line_caps_at_ten_with_an_honest_tail
    with_axis_polyglot_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[axis poly]) }
      assert_nil status
      line = out[/^  languages: (.+)$/, 1]
      refute_nil line, "the poly desk must print a languages line"
      assert line.start_with?("big 3 · l01 1"), "holdings descending, ties by code — got: #{line}"
      assert_match(/… and 2 more \(--long lists all\)/, line)
      refute_includes line, "l11", "codes past the cap elide"

      out, _err, _status = with_config(config) { run_cli(%w[axis poly --long]) }
      assert_includes out, "l11 1", "--long lifts the cap"
      refute_match(/and \d+ more/, out)
    end
  end

  # P49-r4: the desk's gold-lemma language set excludes languages ONLY
  # reachable via multilingual members — the pack's packish/shared gold
  # stays off the poly line, the dedicated deskmate's anchor stays on.
  def test_axis_card_gold_line_excludes_pack_only_languages
    with_axis_pack_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[axis poly]) }
      assert_nil status
      assert_match(/^  gold lemmas: 2 rows across anchor \(nabu search --lemma\)$/, out,
                   "only the dedicated member's language carries the desk's gold claim")
      refute_match(/gold lemmas:.*(packish|shared)/, out,
                   "pack-only languages stay off the gold line")

      out, _err, _status = with_config(config) { run_cli(%w[axis mono]) }
      assert_match(/^  gold lemmas: 3 rows across shared /, out,
                   "a dedicated holder keeps its language's full gold claim")
    end
  end

  # The desk-proper split (the site's desk pages shipped it first): the
  # languages: line leads with codes some dedicated member holds, and a
  # whole-source pack's other languages ride a separate labelled tail
  # naming the pack — a multilingual member no longer floods the desk's
  # headline (the Celticist's desk led with zho 327,296 before the split).
  def test_axis_card_splits_desk_proper_languages_from_pack_spillover
    with_axis_pack_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[axis poly]) }
      assert_nil status
      assert_match(/^  languages: anchor 1$/, out,
                   "the headline carries only desk-proper codes")
      assert_match(/^  pack spillover \(pack\): packish 2 · shared 1$/, out,
                   "pack-only codes ride the labelled tail, counts kept")

      out, _err, _status = with_config(config) { run_cli(%w[axis mono]) }
      assert_match(/^  languages: shared 2$/, out, "a packless desk is unchanged")
      refute_match(/pack spillover/, out, "no packs, no tail")
    end
  end

  # An unknown axis card is refused naming the known set.
  def test_axis_card_unknown_names_the_known_set
    with_axis_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[axis nope]) }
      assert_equal 1, status
      assert_match(/unknown axis "nope"/, err)
      assert_match(/alpha.*beta/, err)
    end
  end

  # No corpus is not an error: the persona and membership still print, holdings
  # degrade to an honest "no database" (the with_axis_sync_env env, unsynced).
  def test_axis_card_without_a_corpus_still_prints_the_desk
    with_axis_sync_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[axis alpha]) }
      assert_nil status
      assert_match(/^alpha — The Alphaist/, out)
      assert_match(/no database \(run nabu sync\)/, out, "holdings degrade honestly with no catalog")
    end
  end

  # status is implemented (P1-6). Against an empty registry with no catalog db,
  # it reports "no sources" and exits cleanly (0). (The shipped sources.yml now
  # registers perseus-greek, so this behaviour is tested against an isolated
  # empty registry rather than the real config.)
  def test_status_reports_no_sources_and_succeeds
    with_empty_registry_env do |config|
      out, _err, status = with_config(config) { run_cli(["status"]) }
      assert_nil status, "status should not signal failure with an empty registry"
      assert_match(/no sources registered/i, out)
    end
  end

  # rebuild against an empty registry: nothing to replay, clean exit (0).
  def test_rebuild_empty_registry_says_nothing_to_rebuild
    with_empty_registry_env do |config|
      out, _err, status = with_config(config) { run_cli(["rebuild"]) }
      assert_nil status, "rebuild should not signal failure with an empty registry"
      assert_match(/nothing to rebuild/i, out)
    end
  end

  def test_rebuild_dry_run_lists_plan_and_changes_nothing
    with_rebuild_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[rebuild --dry-run]) }

      assert_nil status
      assert_match(/dry run/i, out)
      assert_match(/replay\s+corpus/, out)
      refute File.exist?(config.catalog_path), "dry run must not build the db"
    end
  end

  def test_rebuild_runs_and_reports_counts
    with_rebuild_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[rebuild]) }

      assert_nil status
      assert_match(/Dropped catalog db/, out)
      assert_match(/corpus.*\+2 added/, out)
      assert_match(/TOTAL.*\+2 added/, out)
      assert_match(/indexed 3 passages/, out) # μῆνιν, ἄειδε, ἄνδρα
      assert File.exist?(config.fulltext_path), "a real run builds the fulltext index"
      assert File.exist?(config.catalog_path), "a real run builds the db"
    end
  end

  # The links stage's verdict line (LinkStamps): every rebuild says how the
  # links were derived — and --full-links forces the self-check.
  def test_rebuild_prints_the_links_line_and_full_links_forces_the_self_check
    with_rebuild_env do |config|
      out, = with_config(config) { run_cli(%w[rebuild]) }
      assert_match(/links: mined 0 scope\(s\) — nothing carried/, out)

      out, _err, status = with_config(config) { run_cli(%w[rebuild --full-links]) }
      assert_nil status
      assert_match(/links: mined 0 scope\(s\)/, out, "nothing stamped yet: a forced run is a plain full mine")
    end
  end

  def test_rebuild_incremental_full_links_runs_the_links_stage_on_a_clean_catalog
    with_rebuild_env do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      out, = with_config(config) { run_cli(%w[rebuild --incremental]) }
      refute_match(/links:/, out, "a clean incremental runs no links stage")

      out, _err, status = with_config(config) { run_cli(%w[rebuild --incremental --full-links]) }
      assert_nil status
      assert_match(/links: mined 0 scope\(s\)/, out)
    end
  end

  def test_rebuild_accepts_a_parse_worker_count
    with_rebuild_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[rebuild --parse-workers 2]) }

      assert_nil status
      assert_match(/TOTAL.*\+2 added/, out)
    end
  end

  def test_rebuild_refuses_a_parse_worker_count_below_one
    with_rebuild_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[rebuild --parse-workers 0]) }

      refute_nil status
      assert_match(/--parse-workers must be at least 1/, err)
      refute File.exist?(config.catalog_path), "refused before anything was dropped or built"
    end
  end

  # rebuild --profile prints the per-source/per-stage timing table (P36-0).
  def test_rebuild_profile_prints_the_stage_timing_table
    with_rebuild_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[rebuild --profile]) }

      assert_nil status
      # The normal result still prints…
      assert_match(/Dropped catalog db/, out)
      # …then the profile table with its header, the source row, corpus stages,
      # the share column, and the stage-share summary.
      assert_match(/Rebuild profile — wall time by stage/, out)
      assert_match(/^\s+corpus\s+[\d.]+s\s+[\d.]+%/, out)
      assert_match(/fts\+lemma reindex/, out)
      assert_match(/trigram/, out)
      assert_match(/GRAND TOTAL/, out)
      assert_match(/parse.*of load/, out)
    end
  end

  # Without --profile the table is absent (opt-in report; stage lines still ride
  # on stderr progress, untouched here).
  def test_rebuild_without_profile_prints_no_table
    with_rebuild_env do |config|
      out, _err, = with_config(config) { run_cli(%w[rebuild]) }

      refute_match(/Rebuild profile/, out)
      refute_match(/GRAND TOTAL/, out)
    end
  end

  # --profile on a dry run adds nothing (there is no run to time).
  def test_rebuild_dry_run_with_profile_prints_no_table
    with_rebuild_env do |config|
      out, _err, = with_config(config) { run_cli(%w[rebuild --dry-run --profile]) }

      assert_match(/dry run/i, out)
      refute_match(/Rebuild profile/, out)
    end
  end

  # The full rebuild's preflight (Ops::RebuildPreflight): the dry run
  # announces the priced stage plan, the drop-first disk arithmetic and the
  # writers verdict — and writes no run log.
  def test_rebuild_dry_run_announces_the_preflight
    with_rebuild_env do |config|
      logs_before = Dir[File.join(ENV.fetch("NABU_LOG_DIR"), "rebuild-*.log")]
      out, _err, status = with_config(config) { run_cli(%w[rebuild --dry-run]) }

      assert_nil status
      assert_match(/rebuild preflight — read before anything is dropped/, out)
      assert_match(/price: ~0s summed over 0 of \d+ stages .* UNPRICED/, out, "a fresh box prices nothing, honestly")
      assert_match(/load corpus\s+unpriced/, out)
      assert_match(%r{disk: no database here — nothing to drop; the build is estimated at ≈ .* \(canonical/ here × },
                   out, "a fresh box estimates from its canonical/, never 'need ≈ 0 B'")
      refute_match(/need ≈ 0 B/, out)
      assert_match(/available \d/, out, "free space is read off the nearest existing dir (no db/ yet)")
      assert_match(/verdict: CLEAR/, out)
      assert_equal logs_before, Dir[File.join(ENV.fetch("NABU_LOG_DIR"), "rebuild-*.log")], "a dry run logs nothing"
    end
  end

  # A received whole-library copy: no db/ yet, and the carried record
  # beside it names the reference box's databases — the need is that
  # figure, and a disk short of it is refused before anything runs.
  def test_rebuild_dry_run_on_a_received_copy_takes_the_need_from_the_record
    with_rebuild_env do |config|
      record = File.join(File.dirname(config.db_dir), "reconstruction-manifest.yml")
      File.write(record, "schema: 1\ndb: {bytes: #{2**50}}\ntrees: []\n")
      out, _err, status = with_config(config) { run_cli(%w[rebuild --dry-run]) }

      assert_nil status
      assert_match(/the build is estimated at ≈ 1024\.0 TB \(the carried record: the reference box's databases\)/, out)
      assert_match(/verdict: BLOCKED — disk: the fresh build needs/, out)
    end
  end

  # The CLI rebuild tests never read the box's real process table: the
  # suite injects a fixed, empty one through Nabu::CLI.rebuild_preflight_seams
  # (test/support/cli_rebuild_preflight_seams.rb), so a real `nabu sync`
  # running on the box cannot block a full rebuild inside the suite.
  FAKE_RUNNING_SYNC = "4242 ruby bin/nabu sync perseus\n"

  def with_real_process_table(text)
    original = Nabu::Ops::GitHooks.method(:ps_output)
    Nabu::Ops::GitHooks.define_singleton_method(:ps_output) { text }
    yield
  ensure
    Nabu::Ops::GitHooks.define_singleton_method(:ps_output, original)
  end

  def with_preflight_seams(seams)
    original = Nabu::CLI.rebuild_preflight_seams
    Nabu::CLI.rebuild_preflight_seams = seams
    yield
  ensure
    Nabu::CLI.rebuild_preflight_seams = original
  end

  def test_a_running_sync_in_the_real_process_table_does_not_reach_the_cli_rebuild
    with_real_process_table(FAKE_RUNNING_SYNC) do
      with_rebuild_env do |config|
        dry, = with_config(config) { run_cli(%w[rebuild --dry-run]) }
        assert_match(/verdict: CLEAR/, dry)
        refute_match(/pid 4242/, dry)

        out, err, status = with_config(config) { run_cli(%w[rebuild]) }
        assert_nil status, "the full rebuild ran:\n#{err}"
        refute_match(/REFUSED/, out + err)
      end
    end
  end

  # The fake above sits where the real lister is read: with the injection
  # lifted, the same fake sync blocks the preflight — the proof is live.
  def test_without_the_injection_the_faked_sync_blocks_the_preflight
    with_real_process_table(FAKE_RUNNING_SYNC) do
      with_preflight_seams({}) do
        with_rebuild_env do |config|
          dry, = with_config(config) { run_cli(%w[rebuild --dry-run]) }
          assert_match(/verdict: BLOCKED/, dry)
          assert_match(/pid 4242/, dry)
        end
      end
    end
  end

  # The owner's whole sequence on a real (fixture-scale) library: census →
  # `nabu rebuild` → verify. The verify's unit tests hand-build their
  # catalogs; this is the one proof that what a REAL rebuild leaves behind —
  # aggregates, index membership, stamps, the slim stored forms — is what
  # the verify expects, so a clean rebuild can never read FAIL.
  def test_a_real_rebuild_passes_its_own_verify_against_the_census_taken_before
    require "nabu/ops/rebuild_census"
    require "nabu/ops/rebuild_verify"
    with_rebuild_env do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      census_catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
      census_ledger = Nabu::Store.connect(config.history_path, readonly: true)
      Nabu::Ops::RebuildCensus.capture!(catalog: census_catalog, db_dir: config.db_dir,
                                        local_dir: config.local_dir, ledger: census_ledger, now: Time.now - 60)
      [census_catalog, census_ledger].each(&:disconnect)
      with_config(config) { run_cli(%w[rebuild]) }

      registry = Nabu::SourceRegistry.load(config.sources_path)
      catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
      ledger = Nabu::Store.connect(config.history_path, readonly: true)
      out = StringIO.new
      report = Nabu::Ops::RebuildVerify.new(
        catalog: catalog, fulltext: fulltext, ledger: ledger, db_dir: config.db_dir, local_dir: config.local_dir,
        cjk_slugs: registry.cjk_slugs, fuzzy_slugs: registry.fuzzy_slugs,
        stamps_plan: -> { Nabu::IncrementalRebuild.new(config: config, registry: registry).plan },
        deleted_holders: -> { [] }, out: out
      ).run!
      [catalog, fulltext, ledger].each(&:disconnect)

      failed = report.checks.select { |check| check.status == :fail }.map(&:name)
      assert_empty failed, "a clean rebuild failed its own verify:\n#{out.string}"
      skipped = report.checks.select { |check| check.status == :skip }.map(&:name)
      assert_empty skipped, "with a census in hand nothing is skipped:\n#{out.string}"
      assert_equal 32_768, Nabu::Store.connect(config.catalog_path, readonly: true).then { |db|
        db.fetch("PRAGMA page_size").single_value.tap { db.disconnect }
      }, "the fresh catalog carries the catalog page size"
    end
  end

  # The real run opens its own flushed log first and tees every stage into it;
  # the last line says it completed, verified, with nothing left to run.
  def test_rebuild_writes_a_run_log_with_its_stages
    with_rebuild_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[rebuild]) }

      assert_nil status
      path = out[/rebuild log → (\S+)/, 1]
      refute_nil path, "the log path is printed before any work"
      log = File.read(path)
      assert_match(/Z  rebuild preflight — read before anything is dropped/, log)
      assert_match(/Z  stage corpus — first run — no estimate/, log)
      assert_match(/Z  done  corpus in /, log)
      assert_match(/Z  stage fulltext index/, log)
      assert_match(/Z  stage verify/, log)
      assert_match(/Z  stage backup/, log)
      assert_match(/Z  rebuild COMPLETED — 1 source\(s\) replayed.*, verified: \d+ pass, .* — nothing is left/, log)
      assert log.end_with?("nothing is left to run\n"), "the completion is the log's last line"

      out, = with_config(config) { run_cli(%w[rebuild]) }
      log = File.read(out[/rebuild log → (\S+)/, 1])
      assert_match(/load corpus\s+~\d/, log, "the second run is priced from the first run's ledger rows")
    end
  end

  # The rebuild takes its own census at its start (before anything is
  # dropped), so `rake rebuild:verify` compares against the library as it
  # was just before — on 2026-12-21 the newest census was a month old. A
  # box with no catalog yet has nothing to census, and says so.
  def test_rebuild_takes_its_own_census_before_the_drop
    require "nabu/ops/rebuild_census"
    with_rebuild_env do |config|
      out, = with_config(config) { run_cli(%w[rebuild]) }
      log = File.read(out[/rebuild log → (\S+)/, 1])
      assert_match(/Z  census: skipped — no catalog to census yet \(a first build\)/, log)

      out, = with_config(config) { run_cli(%w[rebuild]) }
      log = File.read(out[/rebuild log → (\S+)/, 1])
      log = log[log.rindex("rebuild preflight — read before")..] # two runs in one second share a log file
      path = log[/Z  census → (\S+\.json)/, 1]
      refute_nil path, "the second run censused the library it was about to drop:\n#{log}"
      assert_match(/SUMMARY rebuild:census — 1 passage sources/, log)
      ledger = Nabu::Store.connect(config.history_path, readonly: true)
      run = ledger[Nabu::Store::RebuildRuns::TABLE].order(Sequel.desc(:id)).first
      ledger.disconnect
      found, = Nabu::Ops::RebuildCensus.latest_before(config.local_dir, Time.iso8601(run[:started_at].to_s))
      assert_equal path, found, "the verify's census lookup finds the run's own census"
      assert_operator log.index("Z  census →"), :<, log.index("Z  stage corpus —"),
                      "census first, then the drop and replay:\n#{log}"
    end
  end

  # The fulltext stage opens with its total and its source count
  # (Ops::FulltextNarration — the per-source lines follow the passage ticks).
  def test_rebuild_log_names_the_fulltext_stage_total_and_sources
    with_rebuild_env do |config|
      out, = with_config(config) { run_cli(%w[rebuild]) }
      log = File.read(out[/rebuild log → (\S+)/, 1])
      assert_match(/Z  stage fulltext index — \d+ passages from 1 source, source by source/, log)
    end
  end

  # A writer holding the catalog write window refuses the run BEFORE the drop,
  # naming the holder; nothing is dropped or built.
  def test_rebuild_refuses_while_a_writer_holds_the_catalog_write_window
    with_rebuild_env do |config|
      handle = Nabu::CatalogWriteLock.acquire(db_dir: config.db_dir, slug: "pap", announce: ->(_) {})
      out, err, status = with_config(config) { run_cli(%w[rebuild]) }

      refute_nil status
      assert_match(/verdict: BLOCKED — catalog write window: held by pap/, out)
      assert_match(/rebuild REFUSED before anything was dropped — catalog write window: held by pap/, err)
      refute File.exist?(config.catalog_path), "nothing dropped, nothing built"
      log = File.read(out[/rebuild log → (\S+)/, 1])
      assert_match(/REFUSED before anything was dropped/, log)
      refute_match(/did NOT complete/, log, "a refusal is not a crash")
      refute File.exist?(Nabu::Ops::RunCards.dir(config.local_dir)), "a refused rebuild writes no run card"
    ensure
      handle&.release
    end
  end

  # The full rebuild keeps a run card (local/runs/, kind "rebuild"): its
  # run log, the preflight's price once a stage is priced, finished exit 0
  # with the outcome line.
  def test_rebuild_writes_a_run_card_from_start_to_finish
    with_rebuild_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[rebuild]) }
      assert_nil status
      cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir)).all
      assert_equal 1, cards.size
      card = cards.first
      assert_equal ["rebuild", "corpus", Process.pid, "finished", 0, "owner"],
                   [card.kind, card.scope, card.pid, card.state, card.exit_status, card.started_by]
      assert_equal out[/rebuild log → (\S+)/, 1], card.log
      assert_nil card.price_seconds, "a first rebuild has no priced stage"
      assert_match(/\Arebuild COMPLETED/, card.result)

      with_config(config) { run_cli(%w[rebuild]) }
      second = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir)).all.find { |c| c.id != card.id }
      refute_nil second.price_seconds, "the second run carries the preflight's summed price"
      assert_match(/\Apreflight: summed over \d+ of \d+ stages\z/, second.price_note)
    end
  end

  # An unwritable card directory never fails the rebuild: one warning line.
  def test_an_unwritable_run_card_directory_never_fails_the_rebuild
    with_rebuild_env do |config|
      FileUtils.mkdir_p(config.local_dir)
      File.write(Nabu::Ops::RunCards.dir(config.local_dir), "a file where the card directory should be")
      out, err, status = with_config(config) { run_cli(%w[rebuild]) }

      assert_nil status, err
      assert_match(/indexed 3 passages/, out)
      assert_equal 1, err.scan("run card: could not write").size
    end
  end

  def test_rebuild_incremental_writes_an_unpriced_run_card
    with_rebuild_env do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      with_config(config) { run_cli(%w[rebuild --incremental --dry-run]) }
      cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir))
      first = cards.all
      assert_equal 1, first.size, "a dry run writes no card"

      _out, err, status = with_config(config) { run_cli(%w[rebuild --incremental]) }
      assert_nil status, err
      assert_equal 2, cards.all.size
      card = cards.all.find { |c| c.id != first.first.id }
      assert_equal ["rebuild", "finished", 0], [card.kind, card.state, card.exit_status]
      assert_nil card.price_seconds
    end
  end

  # -- rebuild --incremental (P36-1) ---------------------------------------

  def test_rebuild_incremental_dry_run_reports_verdicts_and_changes_nothing
    with_rebuild_env do |config|
      with_config(config) { run_cli(%w[rebuild]) } # full build writes the stamps
      File.write(File.join(config.canonical_dir, "corpus", "one.txt"), "Iliad\nμῆνιν\nἄειδε\nνέος\n")
      bytes = File.binread(config.catalog_path)

      out, _err, status = with_config(config) { run_cli(%w[rebuild --incremental --dry-run]) }

      assert_nil status
      assert_match(/dry run/i, out)
      assert_match(/dirty\s+corpus \(canonical\)/, out)
      assert_equal bytes, File.binread(config.catalog_path), "dry run must write nothing"
    end
  end

  def test_rebuild_incremental_dry_run_names_every_drifted_component
    with_rebuild_env do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      db = Nabu::Store.connect(config.catalog_path)
      db[:derivation_stamps].where(slug: "corpus").update(parser_digest: "0" * 64, fingerprint: "0" * 64)
      db.disconnect
      File.write(File.join(config.canonical_dir, "corpus", "one.txt"), "Iliad\nμῆνιν\nἄειδε\nνέος\n")

      out, _err, status = with_config(config) { run_cli(%w[rebuild --incremental --dry-run]) }

      assert_nil status
      assert_match(/dirty\s+corpus \(canonical \+ parser\)/, out)
    end
  end

  def test_rebuild_incremental_skips_clean_sources_on_their_stamp
    with_rebuild_env do |config|
      with_config(config) { run_cli(%w[rebuild]) }

      out, _err, status = with_config(config) { run_cli(%w[rebuild --incremental]) }

      assert_nil status
      assert_match(/corpus clean \(stamp \h{12}\)/, out)
      assert_match(/re-derived 0, clean 1, skipped 0/, out)
    end
  end

  # Owner UX rule 2026-10-07: the warm pass and verdict sweep announce on
  # stderr before the first replay — header with ETA, one closed line per
  # fingerprinted tree, the tally — on the real run and the dry run alike.
  def test_rebuild_incremental_announces_the_verdict_sweep_on_stderr
    with_rebuild_env do |config|
      with_config(config) { run_cli(%w[rebuild]) }

      [%w[rebuild --incremental --dry-run], %w[rebuild --incremental]].each do |argv|
        _out, err, status = with_config(config) { run_cli(argv) }

        assert_nil status
        assert_match(/^  pinning code identities \(1 sources\)… /, err)
        assert_match(/^  verdict sweep: fingerprinting 1 canonical trees — first run — no estimate$/, err)
        assert_match(%r{^  verdict corpus \(1/1\)… }, err)
        # The tally closes with the identity memos' per-sweep counts (the
        # fixture tree may sit in the racy window, so tree counts vary).
        memo = /memo: trees \d+ hit \d+ miss, repos 0 hit 0 miss/
        assert_match(/^  verdicts: 1 clean · 0 dirty · 0 skipped \(\d+s\) · #{memo}$/, err)
      end
      _out, err, = with_config(config) { run_cli(%w[rebuild --incremental]) }
      assert_match(/^  verdict sweep: fingerprinting 1 canonical trees — ~\d+s \(last run \d+s over 1 rows\)$/,
                   err, "the recorded sweep timing speaks on the next run")
    end
  end

  def test_rebuild_incremental_without_catalog_fails_loudly
    with_rebuild_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[rebuild --incremental]) }

      assert_equal 1, status
      assert_match(/full rebuild required/, err)
    end
  end

  # -- backup (P7-2) -------------------------------------------------------

  def test_backup_runs_to_a_local_target_and_reports_ok
    with_backup_env do |config, target|
      out, _err, status = with_config(config) { run_cli(["backup", "--to", target, "--allow-unmounted"]) }

      assert_nil status, "a clean backup exits 0"
      assert_match(/Backup → #{Regexp.escape(target)}  generation \d{8}T\d{6}Z/, out)
      assert_match(/canonical\s+ok .*✓ verified/, out)
      assert_match(/instance homes carried: the history ledger/, out)
      assert_match(/verified, OK\b/, out)
      assert_match(/^backup: last verified \d{4}-\d{2}-\d{2} \(today\) → #{Regexp.escape(target)}/, out)
      assert_equal 1, Dir.glob(File.join(target, "generations", "*", "canonical", "corpus", "one.txt")).size
      assert_equal 1, Dir.glob(File.join(target, "generations", "*", "config", "sources.yml")).size
    end
  end

  # The record a run leaves is what --status reads: the ledger rows, the
  # generations on the target, and each copy's verdict — exit 1 while a
  # copy is overdue (here the second copy: no whole-library export yet).
  def test_backup_status_reads_the_record_and_fails_while_a_copy_is_overdue
    with_backup_env do |config, target|
      with_config(config) { run_cli(["backup", "--to", target, "--allow-unmounted"]) }
      out, err, status = with_config(config) { run_cli(["backup", "--status", "--to", target]) }

      assert_match(/backup runs \(newest first\):\n  \d{4}-\d{2}-\d{2}  volume\s+succeeded .*verified → /, out)
      assert_match(/generations at .*generations:\n  \d{8}T\d{6}Z  verified/, out)
      assert_match(/^backup: last verified .*\(today\)/, out)
      assert_match(/^⚠ second copy: no verified second copy on record/, out)
      assert_equal 1, status
      assert_match(/second copy overdue/, err)
    end
  end

  def test_backup_status_without_any_record_fails_loudly
    with_backup_env do |config, target|
      out, _err, status = with_config(config) { run_cli(["backup", "--status", "--to", target]) }
      assert_match(/no backup on record/, out)
      assert_equal 1, status
    end
  end

  def test_backup_dry_run_prints_plan_and_changes_nothing
    with_backup_env do |config, target|
      out, _err, status = with_config(config) { run_cli(["backup", "--to", target, "--allow-unmounted", "--dry-run"]) }

      assert_nil status
      assert_match(/dry run/i, out)
      assert_match(/space: the new generation needs ≈ /, out)
      refute File.exist?(target), "dry-run writes nothing"
    end
  end

  # The mount-point guard: a same-device target without --allow-unmounted
  # is refused loudly (exit 1), and nothing is written. The device layout is
  # PINNED (every path on one boot device, through Backup's stat seam) — the
  # real File.stat would make the verdict hinge on whether the runner's
  # $TMPDIR sits on its own device.
  def test_backup_refuses_an_unmounted_target
    with_backup_env do |config, target|
      _out, err, status = with_config(config) do
        with_backup_device_layout(->(_path) { Struct.new(:dev).new(1) }) { run_cli(["backup", "--to", target]) }
      end

      assert_equal 1, status
      assert_match(/volume not mounted/i, err)
      refute File.exist?(File.join(target, "generations"))
    end
  end

  def test_help_backup_documents_the_set_guard_and_examples
    out, _err, _status = run_cli(%w[help backup])
    assert_match(/mount-point guard/i, out)
    assert_match(/\.attic/, out, "must explain why the attic rides along")
    refute_match(/skip-derived/, out,
                 "the derived convenience tier is gone (owner ruling 2026-08-16) — db/ is never backed up")
    assert_match(/NEVER backed up/i, out, "the help states the db/ exclusion plainly")
    assert_match(%r{local/vectors\.sqlite3}, out, "the help names the vectors the copy carries")
    assert_match(/GENERATION/, out)
    assert_match(/--status/, out)
    assert_match(/Examples:/, out)
  end

  # -- verify (P4-4) -------------------------------------------------------

  def test_verify_clean_corpus_reports_ok_and_exits_zero
    with_rebuild_env do |config|
      with_config(config) { run_cli(%w[rebuild]) } # build the catalog first
      out, _err, status = with_config(config) { run_cli(%w[verify]) }

      assert_nil status, "a clean verify exits 0"
      assert_match(/OK\s+corpus\s+\(2 documents verified\)/, out)
      assert_match(/All canonical documents verified/, out)
    end
  end

  def test_verify_corrupted_file_reports_mismatch_and_exits_one
    with_rebuild_env do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      # Change a word in one canonical file (filename unchanged ⇒ same urn).
      File.write(File.join(config.canonical_dir, "corpus", "one.txt"), "Iliad\nμῆνιν\nΧΧΧ\n")

      out, err, status = with_config(config) { run_cli(%w[verify]) }

      assert_equal 1, status
      assert_match(/FAILED\s+corpus/, out)
      assert_match(/MISMATCH\s+urn:nabu:test_adapter:one/, out)
      assert_match(/Integrity check FAILED/, out)
      assert_match(/failed the integrity check/, err)
    end
  end

  def test_verify_without_catalog_hints_to_sync_or_rebuild
    with_rebuild_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[verify]) }
      assert_equal 1, status
      assert_match(/no catalog/i, err)
    end
  end

  # -- sync (P2-4) ---------------------------------------------------------

  def test_sync_without_slug_or_all_fails
    with_empty_registry_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[sync]) }
      assert_equal 1, status
      assert_match(/slug or --all/i, err)
    end
  end

  def test_sync_unknown_slug_fails
    with_empty_registry_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[sync nope]) }
      assert_equal 1, status
      assert_match(/unknown source/i, err)
    end
  end

  # -- P90-3: variadic sync ------------------------------------------

  def test_sync_two_sources_runs_in_argument_order_with_a_summary
    with_two_source_sync_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[sync corpus-b corpus-a --parse-only]) }
      assert_nil status
      assert_match(/corpus-b\s+parse-only/, out)
      assert_match(/corpus-a\s+parse-only/, out)
      assert_operator out.index("corpus-b  "), :<, out.index("corpus-a  "),
                      "members sync in ARGUMENT order, not registry order"
      assert_match(/synced 2/, out)
      refute_match(/failed/, out, "an all-green batch reports no failure count")
    end
  end

  def test_sync_multi_one_failure_contains_and_the_batch_exits_nonzero
    with_two_source_sync_env do |config|
      out, err, status = with_config(config) { run_cli(%w[sync corpus-a nope corpus-b --parse-only]) }
      assert_equal 1, status, "any failed member fails the batch exit"
      assert_match(/corpus-a\s+parse-only/, out)
      assert_match(/corpus-b\s+parse-only/, out, "a later member still runs after an earlier failure")
      assert_match(/unknown source/i, err)
      assert_match(/synced 2, failed 1 \(nope\)/, err, "the summary names the failures")
    end
  end

  def test_sync_multi_refuses_all_and_axis_with_an_explicit_list
    with_two_source_sync_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[sync corpus-a corpus-b --all]) }
      assert_equal 1, status
      assert_match(/--all.*explicit list|explicit list.*--all/i, err)

      _out, err, status = with_config(config) { run_cli(%w[sync corpus-a corpus-b --axis etym]) }
      assert_equal 1, status
      assert_match(/--axis.*explicit list|explicit list.*--axis/i, err)
    end
  end

  # -- P90-3: variadic status ----------------------------------------

  def test_status_two_sources_renders_detail_blocks_in_argument_order
    with_two_source_sync_env do |config|
      with_config(config) do
        run_cli(%w[sync corpus-a corpus-b --parse-only])
        out, _err, status = run_cli(%w[status corpus-b corpus-a])
        assert_nil status
        assert_match(/^corpus-b {2}\(/, out)
        assert_match(/^corpus-a {2}\(/, out)
        assert_operator out.index(/^corpus-b {2}\(/), :<, out.index(/^corpus-a {2}\(/),
                        "detail blocks render in argument order"
      end
    end
  end

  def test_status_multi_unknown_slug_prints_known_blocks_then_exits_nonzero
    with_two_source_sync_env do |config|
      with_config(config) do
        run_cli(%w[sync corpus-a --parse-only])
        out, err, status = run_cli(%w[status corpus-a nope])
        assert_equal 1, status
        assert_match(/corpus-a/, out, "the known member's block prints before the batch fails")
        assert_match(/unknown source "nope"/i, err)
      end
    end
  end

  # --parse-only skips fetch, so TestAdapter (whose #fetch is unimplemented)
  # loads straight off the canonical dir and the counts are reported.
  def test_sync_parse_only_loads_and_reports_counts
    with_sync_env(wired: true) do |config|
      out, _err, status = with_config(config) { run_cli(%w[sync corpus --parse-only]) }
      assert_nil status
      assert_match(/corpus\s+parse-only/, out)
      assert_match(/\+2 added/, out)
      # P26-5: the sync line reports the SOURCE's own indexed rows, labeled —
      # never the corpus total.
      assert_match(/indexed 3 passages \(corpus\)/, out) # μῆνιν, ἄειδε, ἄνδρα
    end
  end

  # P19-1: the local shelf end to end — a REAL `nabu sync local-language`
  # (fetch = LocalFetch re-scan, per-file ledger pins, records derived), then
  # the card reads the merged view from the derived records. No network:
  # sync_policy local never touches one.
  def test_sync_local_language_scans_pins_and_derives_then_the_card_reads_it
    Dir.mktmpdir("nabu-cli-local") do |root|
      shelf = File.join(root, "canonical", "local-language")
      FileUtils.mkdir_p(File.dirname(shelf))
      FileUtils.cp_r(Nabu::TestSupport.fixtures("local-language"), shelf)
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        local-language:
          adapter: Nabu::Adapters::LocalLanguage
          wired: true
          kind: shelf
      YAML
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      with_config(config) do
        out, _err, status = run_cli(%w[sync local-language])
        assert_nil status
        assert_match(/added/, out)
        # P26-5 Part A: an index-inert shelf's sync does no index work, and
        # the line honestly omits the "indexed N passages" fragment.
        refute_match(/indexed \d+ passages/, out, "an inert shelf sync must not claim index work")

        ledger = Nabu::Store::Ledger.open!(config.history_path)
        pins = ledger[:pins].where(source_slug: "local-language").select_map(:repo_url)
        ledger.disconnect
        assert_includes pins, "local:chu.md", "one ledger pin per scanned file"

        out, _err, status = run_cli(%w[language sla-pro])
        assert_nil status
        assert_match(/^sla-pro — Proto-Slavic$/, out)
        assert_match(/family: Slavic < Balto-Slavic/, out)

        out, _err, _status = run_cli(%w[language ine-pro])
        assert_match(/witness \(liv\): LIV — Lexikon/, out, "dossier sections render as witness lanes")
        assert_match(/period: reconstructed/, out, "front-matter extras render as extra lanes")

        out, _err, _status = run_cli(%w[sync local-language])
        assert_match(/0 added/, out, "a re-scan of an unchanged shelf loads nothing")
      end
    end
  end

  # Explicit beats config: a disabled source named by slug still syncs, with a
  # printed note.
  def test_sync_disabled_source_by_slug_prints_note_and_runs
    with_sync_env(wired: false) do |config|
      out, _err, status = with_config(config) { run_cli(%w[sync corpus --parse-only]) }
      assert_nil status
      assert_match(/not wired yet.*syncing anyway/i, out)
      assert_match(/\+2 added/, out)
    end
  end

  # P52 (owner report off the live hypotactic sync: "How on earth is
  # hypotactic NOT wired yet?"): a module wears its kind on every
  # surface — wired is the channel-verification fact (2026-08-18
  # semantics ruling), and module rows are wired once their first
  # fetch lands, like any other channel.
  def test_sync_module_by_slug_prints_nature_not_unwired_verification
    with_axis_sync_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[sync meter --parse-only]) }
      assert_nil status
      assert_match(/feature module — refreshes canonical reference data/, out,
                   "the nature note names what a module sync does")
      refute_match(/not wired yet/i, out,
                   "a module never wears the verification-pending wording — wired stays false by design")
    end
  end

  # -- sync <axis> / --axis (P35-2): axis expansion as pure per-source fan-out -

  # Bare `sync <axis>` expands to the axis's ENABLED members (registration
  # order), syncs each through the ordinary per-source path, and reports the
  # disabled members by name on ONE skip line — never silently. `blue` is a
  # member of `alpha` but disabled, so it is skipped, not synced.
  def test_sync_bare_axis_expands_enabled_members_and_skips_disabled
    with_axis_sync_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[sync alpha --parse-only]) }
      assert_nil status
      assert_match(/^axis alpha — The Alphaist/, out, "the axis header names the hat, persona verbatim")
      assert_match(/^red\s+parse-only\s+\+2 added/, out, "enabled member red synced")
      assert_match(/^green\s+parse-only\s+\+2 added/, out, "enabled member green synced")
      assert_match(/^skipped \(unwired\): blue$/, out, "disabled member named on one skip line")
      assert_match(/^skipped \(module — sync directly\): meter$/, out,
                   "a module is skipped under its nature, never as unwired (P46-r1)")
      refute_match(/^blue\s+parse-only/, out, "a disabled axis member is never synced")
      refute_match(/^gold\s+parse-only/, out, "a member of another axis is not pulled in")
    end
  end

  # Slug-first resolution: a name that IS a source slug takes the explicit
  # per-source path (no axis header), unchanged — the axis machinery only
  # engages when the name is NOT a slug (the collision-free guarantee makes
  # this unambiguous).
  def test_sync_resolves_exact_slug_before_axis
    with_axis_sync_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[sync red --parse-only]) }
      assert_nil status
      assert_match(/^red\s+parse-only\s+\+2 added/, out)
      refute_match(/^axis /, out, "an exact slug is the explicit-request path, never axis-grouped")
      refute_match(/^green\s+parse-only/, out, "slug resolution syncs only that source")
    end
  end

  # The frozen contract: the per-source report line under an axis group is
  # BYTE-identical to the line a direct `sync <slug>` prints — grouping is
  # pure fan-out onto the existing per-source path.
  def test_sync_axis_per_source_line_is_byte_identical_to_direct_sync
    # Two independent envs (fresh db each) so both syncs load from scratch —
    # the comparison is the LINE FORMAT, not load-order idempotency.
    direct_line = with_axis_sync_env do |config|
      out, = with_config(config) { run_cli(%w[sync red --parse-only]) }
      out.lines.find { |l| l.start_with?("red ") }
    end
    grouped_line = with_axis_sync_env do |config|
      out, = with_config(config) { run_cli(%w[sync alpha --parse-only]) }
      out.lines.find { |l| l.start_with?("red ") }
    end
    refute_nil direct_line
    assert_equal direct_line, grouped_line, "the per-source line must be byte-unchanged by grouping"
  end

  # `--axis a,b` selects multiple axes and prints one group per axis, in the
  # order given, each expanding independently.
  def test_sync_multi_axis_selects_and_groups
    with_axis_sync_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[sync --axis alpha,beta --parse-only]) }
      assert_nil status
      alpha_at = out.index("axis alpha —")
      beta_at = out.index("axis beta —")
      refute_nil alpha_at
      refute_nil beta_at
      assert alpha_at < beta_at, "groups print in the requested order"
      assert_match(/^gold\s+parse-only\s+\+2 added/, out, "beta's member gold synced under its group")
      assert(out.index("gold ") > beta_at, "gold is grouped under beta, not alpha")
    end
  end

  # `sync --all` output stays FLAT: enabled+live sources, no axis headers.
  def test_sync_all_output_stays_flat_with_axes_registered
    with_axis_sync_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[sync --all --parse-only]) }
      assert_nil status
      refute_match(/^axis /, out, "--all is a flat batch, never axis-grouped")
      assert_match(/red\s+parse-only/, out)
      assert_match(/gold\s+parse-only/, out)
    end
  end

  # An unknown name is neither slug nor axis: the error names BOTH namespaces
  # so the user sees the axes too.
  def test_sync_unknown_name_error_names_axes
    with_axis_sync_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[sync nope --parse-only]) }
      assert_equal 1, status
      assert_match(/unknown source/i, err)
      assert_match(/axes/i, err, "the error grows to name the axis namespace too")
      assert_match(/alpha/, err, "and lists the known axes")
    end
  end

  # `--axis` with an unknown axis name errors, naming the known axes.
  def test_sync_axis_flag_unknown_axis_errors
    with_axis_sync_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[sync --axis nope --parse-only]) }
      assert_equal 1, status
      assert_match(/unknown axis/i, err)
      assert_match(/alpha/, err)
    end
  end

  # -- sync --review (P18-7): the optional post-sync hook --------------------

  # The hook gets the JSON brief on stdin (tool-agnostic stub: a shell
  # command), its output is relayed, exit 0 reported.
  def test_sync_review_pipes_the_brief_and_relays_the_hook_output
    with_sync_env(wired: true) do |config|
      sink = File.join(config.canonical_dir, "..", "brief.json")
      out, _err, status = with_config(config) do
        run_cli(["sync", "corpus", "--parse-only", "--review", "tee #{sink} >/dev/null && echo LGTM"])
      end
      assert_nil status, "the sync itself succeeded"
      assert_match(/review\| LGTM/, out)
      assert_match(/review hook: exit 0/, out)
      brief = JSON.parse(File.read(sink))
      assert_equal "nabu.sync-review/1", brief["schema"]
      assert_equal "corpus", brief["source"]
      assert_equal 2, brief.dig("counts", "added")
      assert_equal 2, brief["sample_urns"].size
    end
  end

  # NON-FATALITY: the hook's failure is reported and the sync still exits 0.
  def test_sync_review_hook_failure_never_fails_the_sync
    with_sync_env(wired: true) do |config|
      out, _err, status = with_config(config) do
        run_cli(["sync", "corpus", "--parse-only", "--review", "cat >/dev/null; echo no thanks >&2; exit 7"])
      end
      assert_nil status, "a failing review hook must never fail the sync"
      assert_match(/\+2 added/, out, "the sync report still prints")
      assert_match(/review\| no thanks/, out)
      assert_match(/review hook: exit 7 \(advisory — sync unaffected\)/, out)
    end
  end

  # Off by default: no --review, no hook, no review lines.
  def test_sync_without_review_runs_no_hook
    with_sync_env(wired: true) do |config|
      out, _err, status = with_config(config) { run_cli(%w[sync corpus --parse-only]) }
      assert_nil status
      refute_match(/review/, out)
    end
  end

  # -- the fetch-grant gate (P42-r1) ---------------------------------------

  # An explicit `sync <grant-slug>` shows the terms and demands a typed
  # `granted`; on acknowledgment it records durably and syncs, and every LATER
  # sync passes silently (the acknowledgment lives in the never-dropped ledger).
  def test_grant_typed_acknowledgment_records_syncs_and_second_sync_is_silent
    with_grant_sync_env do |config|
      out, _err, status = with_config(config) do
        with_stdin("granted\n", tty: true) { run_cli(%w[sync starling]) }
      end
      assert_nil status
      assert_match(/any use, per-base attribution required/, out, "terms shown before the prompt")
      assert_match(/type `granted`/, out, "the typed-word prompt")
      assert_match(/grant acknowledged — recorded/, out)
      assert_match(/\+2 added/, out, "acknowledgment lets the sync proceed")

      # Second sync: NO terms, NO prompt — the ledger record makes it silent
      # even with no TTY to prompt on.
      out2, _err2, status2 = with_config(config) do
        with_stdin("", tty: false) { run_cli(%w[sync starling]) }
      end
      assert_nil status2
      refute_match(/type `granted`/, out2, "an acknowledged source never re-prompts")
      refute_match(/fetch requires a GRANT/, out2)
    end
  end

  # A wrong word aborts with the request scaffold and records NOTHING — the
  # gate is an on-ramp, not a silent failure.
  def test_grant_refusal_aborts_with_the_scaffold_and_records_nothing
    with_grant_sync_env do |config|
      _out, err, status = with_config(config) do
        with_stdin("no thanks\n", tty: true) { run_cli(%w[sync starling]) }
      end
      assert_equal 1, status
      assert_match(/contact the source \(example\.org\)/, err, "the request scaffold pointer")
      assert_match(/Nothing was fetched/, err)
      assert_equal 0, grant_ack_count(config, "starling"), "a refusal records nothing"
    end
  end

  # No TTY to prompt on: abort honestly (with the scaffold), never hang.
  def test_grant_without_a_tty_aborts_with_the_scaffold
    with_grant_sync_env do |config|
      _out, err, status = with_config(config) do
        with_stdin("", tty: false) { run_cli(%w[sync starling]) }
      end
      assert_equal 1, status
      assert_match(/Nothing was fetched/, err)
      assert_match(/--grant-acknowledged/, err, "the scripted escape hatch is taught")
      assert_equal 0, grant_ack_count(config, "starling")
    end
  end

  # --grant-acknowledged: the scripted path — records (how: flag) and syncs
  # WITHOUT a prompt, even with no TTY (the owner's own box records this way).
  def test_grant_flag_records_and_syncs_without_a_prompt
    with_grant_sync_env do |config|
      out, _err, status = with_config(config) do
        with_stdin("", tty: false) { run_cli(%w[sync starling --grant-acknowledged]) }
      end
      assert_nil status
      refute_match(/type `granted`/, out, "the flag skips the prompt")
      assert_match(/grant acknowledged \(--grant-acknowledged\)/, out)
      assert_match(/\+2 added/, out)
      assert_equal 1, grant_ack_count(config, "starling")
      assert_equal "flag", grant_ack_how(config, "starling")
    end
  end

  # `sync --all`: a grant-blocked source is SKIPPED with one honest line, never
  # prompted mid-batch (and never fetched).
  def test_grant_sync_all_skips_with_the_honest_line
    with_grant_sync_env(policy: "auto") do |config|
      out, _err, status = with_config(config) do
        with_stdin("", tty: false) { run_cli(%w[sync --all]) }
      end
      assert_nil status
      assert_match(/skipped \(grant required\): starling — run `nabu sync starling` to review/, out)
      refute_match(/type `granted`/, out, "a batch never prompts")
      assert_equal 0, grant_ack_count(config, "starling")
    end
  end

  # An axis expansion skips a grant-blocked member (never prompts) while
  # syncing its non-gated siblings.
  def test_grant_axis_expansion_skips_the_gated_member
    with_grant_axis_env do |config|
      out, _err, status = with_config(config) do
        with_stdin("", tty: false) { run_cli(%w[sync etym]) }
      end
      assert_nil status
      assert_match(/skipped \(grant required\): starling/, out)
      refute_match(/type `granted`/, out, "an axis batch never prompts")
      assert_match(/^plain\s/, out, "the non-gated member syncs")
    end
  end

  # The grant is the right to FETCH: a parse-only sync (a load of text
  # already on this box — `runs start load`, a received copy) fetches
  # nothing, so the gate stays out of its way and records nothing.
  def test_a_parse_only_sync_of_an_unacknowledged_grant_source_loads_without_the_gate
    with_grant_sync_env do |config|
      out, err, status = with_config(config) do
        with_stdin("", tty: false) { run_cli(%w[sync starling --parse-only]) }
      end
      assert_nil status, err
      refute_match(/fetch requires a GRANT/, out + err)
      assert_match(/\+2 added/, out, "the held text loads")
      assert_equal 0, grant_ack_count(config, "starling"), "a load acknowledges nothing"
    end
  end

  def test_a_parse_only_axis_expansion_loads_the_unacknowledged_grant_member
    with_grant_axis_env do |config|
      out, _err, status = with_config(config) do
        with_stdin("", tty: false) { run_cli(%w[sync etym --parse-only]) }
      end
      assert_nil status
      refute_match(/skipped \(grant required\)/, out, "a load fetches nothing: no grant skip")
      assert_match(/starling\s+parse-only/, out)
      assert_match(/plain\s+parse-only/, out)
    end
  end

  # -- progress reporting (P2-6) -------------------------------------------

  # When $stderr is a tty, the loader's per-document ticks render a \r-updating
  # counter on $stderr — since P78-r3 labeled with the sync stage
  # ("parse+load: <slug>…", the eta beside it once history exists); the
  # final counts still land on $stdout.
  def test_sync_progress_hits_stderr_when_tty_stdout_counts_unchanged
    with_sync_env(wired: true) do |config|
      out, err = with_config(config) do
        capture_with_tty(stderr_tty: true) { Nabu::CLI.start(%w[sync corpus --parse-only]) }
      end
      assert_match(/parse\+load: corpus…/, err, "tty progress must write the counter to $stderr")
      assert_match(/first run — no estimate/, err, "the honest no-estimate note shows interactively")
      assert_match(/corpus\s+parse-only/, out, "final counts stay on $stdout")
      assert_match(/\+2 added/, out)
      refute_match(/parse\+load/, out, "progress must not leak into $stdout")
    end
  end

  # Non-tty (the default in the suite): a small corpus emits ONLY the stage
  # close line (counts + elapsed — the log record); the per-100-docs tick
  # never triggers for two documents, and "first run — no estimate" is
  # deliberately tty-only (P78-r3: noise in a log, honesty on a screen).
  def test_sync_non_tty_small_corpus_emits_only_the_stage_record
    with_sync_env(wired: true) do |config|
      _out, err = with_config(config) do
        capture_with_tty(stderr_tty: false) { Nabu::CLI.start(%w[sync corpus --parse-only]) }
      end
      lines = err.lines
      assert_equal 1, lines.size, "one close line, nothing else: #{err.inspect}"
      assert_match(/\A  parse\+load: corpus… 2 docs .*s\n\z/, lines.first)
    end
  end

  # -- quickstart (P18-2): the starter shelf --------------------------------

  # The starter list must stay wired to real registry entries: every slug in
  # STARTER_SOURCES is registered AND enabled in the shipped config/sources/
  # (a renamed/retired source would otherwise fail only at a live quickstart).
  def test_quickstart_starter_sources_are_registered_in_the_shipped_registry
    registry = Nabu::SourceRegistry.load(File.expand_path("../config/sources", __dir__))
    Nabu::CLI.starter_sources.each do |starter|
      entry = registry[starter.slug]
      refute_nil entry, "starter source #{starter.slug} must be registered in config/sources/"
      assert entry.wired, "starter source #{starter.slug} must be wired"
    end
  end

  # --dry-run (the house preview flag) prints the set (slugs, sizes, blurbs)
  # and touches nothing: no network (WebMock would trip), no catalog, no
  # ledger. The pre-rename --list stays a hidden alias.
  def test_quickstart_dry_run_prints_the_starter_set_without_syncing
    %w[--dry-run --list].each do |flag|
      with_empty_registry_env do |config|
        out, _err, status = with_config(config) { run_cli(["quickstart", flag]) }
        assert_nil status
        assert_match(/starter shelf/, out)
        %w[sblgnt proiel iswoc lexica].each do |slug|
          assert_match(/^  #{slug}\b/, out, "#{flag} must name #{slug}")
        end
        assert_match(/MB/, out, "#{flag} must carry the measured sizes")
        refute File.exist?(config.catalog_path), "#{flag} must not create the catalog"
        refute File.exist?(config.history_path), "#{flag} must not create the ledger"
      end
    end
  end

  def test_quickstart_help_offers_dry_run_and_hides_the_legacy_list_flag
    out, _err, _status = run_cli(%w[help quickstart])
    assert_match(/--dry-run/, out)
    refute_match(/--list/, out, "--list is a hidden alias now")
  end

  # The command syncs the starter list IN ORDER through the normal per-source
  # path (fetch → load → index) and ends with the "try these" epilogue naming
  # the three marvels and the growth pointer.
  def test_quickstart_syncs_the_starter_list_in_order_and_prints_the_epilogue
    with_quickstart_env("alpha" => "QuickstartFetchAdapter", "beta" => "QuickstartFetchAdapter") do |config|
      with_starter_sources(%w[alpha beta]) do
        out, _err, status = with_config(config) { run_cli(%w[quickstart]) }
        assert_nil status
        assert_match(/alpha\s+deadbeefcafe\s+\+2 added/, out)
        assert_match(/beta\s+deadbeefcafe\s+\+2 added/, out)
        assert_operator out.index("alpha "), :<, out.index("beta "), "starter order must be respected"
        assert_match(/try these:/, out)
        assert_match(/align "MARK 2\.3"/, out)
        assert_match(/search --lemma/, out)
        assert_match(/define λόγος/, out)
        assert_match(%r{grow the library: bin/nabu enable <slug> then sync <slug>}, out,
                     "the closing line must teach the enable step — a bare sync of a new source refuses")
      end
    end
  end

  # P44-i1 (owner ruling): --redownload wipes the canonical snapshot
  # (attic preserved) and re-acquires from scratch — the operator override
  # for any partial state the fetcher believes is resumable.
  def test_sync_redownload_wipes_except_attic_and_refetches
    with_quickstart_env("alpha" => "RedownloadFetchAdapter") do |config|
      with_starter_sources(%w[alpha]) do
        _out, _err, status = with_config(config) { run_cli(%w[sync alpha]) }
        assert_nil status
        dir = File.join(config.canonical_dir, "alpha")
        File.write(File.join(dir, "stale-partial-junk"), "wedged")
        FileUtils.mkdir_p(File.join(dir, ".attic"))
        File.write(File.join(dir, ".attic", "kept"), "history")

        out, err_dbg, status = with_config(config) { run_cli(%w[sync alpha --redownload]) }
        assert_nil status, "stderr was: #{err_dbg}"
        assert_match(%r{redownload: wiped canonical/alpha \(attic preserved\)}, out)
        refute File.exist?(File.join(dir, "stale-partial-junk")), "the snapshot was wiped"
        assert File.exist?(File.join(dir, ".attic", "kept")), "the attic survives — history, not snapshot"
        assert_match(/\+2 added|=2 skipped|~0 updated/, out, "the re-acquisition ran the normal sync path")
      end
    end
  end

  def test_sync_redownload_refuses_parse_only_and_all
    with_quickstart_env("alpha" => "QuickstartFetchAdapter") do |config|
      with_starter_sources(%w[alpha]) do
        _out, err, status = with_config(config) { run_cli(%w[sync alpha --redownload --parse-only]) }
        assert_equal 1, status
        assert_match(/contradicts --parse-only/, err)
        _out2, err2, status2 = with_config(config) { run_cli(%w[sync --all --redownload]) }
        assert_equal 1, status2
        assert_match(/per-source/, err2)
      end
    end
  end

  # Thor passes an unknown flag through as a positional, so a typo like
  # --fetch-onli (or --help after a slug) would otherwise fire the REAL
  # slugs under the wrong options and merely count the flag as a failed
  # source. Option-shaped slugs refuse loudly before anything syncs.
  def test_sync_refuses_option_shaped_slugs_before_syncing
    with_quickstart_env("alpha" => "QuickstartFetchAdapter") do |config|
      with_starter_sources(%w[alpha]) do
        _out, err, status = with_config(config) { run_cli(%w[sync alpha --fetch-onli]) }
        assert_equal 1, status
        assert_match(/not an option sync knows/, err)
        assert_match(/--fetch-onli/, err)

        _out2, err2, status2 = with_config(config) { run_cli(%w[sync alpha --help]) }
        assert_equal 1, status2
        assert_match(/nabu help sync/, err2)
      end
    end
  end

  # P44-r3c: quickstart ENABLES its set (additively, stderr-announced)
  # before syncing — a fresh box's profile is written explicitly.
  def test_quickstart_enables_the_starter_set_additively
    with_quickstart_env("alpha" => "QuickstartFetchAdapter", "beta" => "QuickstartFetchAdapter") do |config|
      with_starter_sources(%w[alpha beta]) do
        Nabu::Profile.new(["preexisting"]).save(config.profile_path)
        _out, err, status = with_config(config) { run_cli(%w[quickstart]) }
        assert_nil status
        assert_match(/enabled the starter shelf: alpha, beta/, err)
        assert_equal %w[alpha beta preexisting], Nabu::Profile.load(config.profile_path).entries,
                     "starter slugs merge additively; existing entries survive"
      end
    end
  end

  # Idempotent by construction: a re-run is an ordinary re-sync (same content
  # on disk → =N skipped, nothing re-added), and the epilogue still prints.
  def test_quickstart_rerun_is_an_ordinary_resync
    with_quickstart_env("alpha" => "QuickstartFetchAdapter") do |config|
      with_starter_sources(%w[alpha]) do
        with_config(config) { run_cli(%w[quickstart]) }
        out, _err, status = with_config(config) { run_cli(%w[quickstart]) }
        assert_nil status
        assert_match(/alpha\s+deadbeefcafe\s+\+0 added\s+~0 updated\s+=2 skipped/, out)
        assert_match(/try these:/, out)
      end
    end
  end

  # One source's failure never stops the rest: the failure is reported at the
  # end (stdout, before the epilogue), the batch exit status is 1, and the
  # later sources still sync. An unregistered starter slug fails the same way.
  def test_quickstart_one_failure_does_not_stop_the_rest_and_exits_one
    with_quickstart_env("alpha" => "QuickstartFailingAdapter", "beta" => "QuickstartFetchAdapter") do |config|
      with_starter_sources(%w[alpha beta ghost]) do
        out, err, status = with_config(config) { run_cli(%w[quickstart]) }
        assert_equal 1, status
        assert_match(/beta\s+deadbeefcafe\s+\+2 added/, out, "a failure must not stop later sources")
        assert_match(/alpha\s+FAILED — upstream unreachable/, out)
        assert_match(/ghost\s+FAILED — unknown source/, out)
        assert_match(/try these:/, out, "the epilogue still prints after failures")
        assert_match(/2 of 3 starter sources failed/, err)
      end
    end
  end

  # `nabu help quickstart` must teach the starter shelf: what it holds (with
  # sizes), the three marvels, --dry-run, and the idempotency promise.
  def test_help_quickstart_documents_the_starter_shelf
    out, _err, _status = run_cli(%w[help quickstart])
    %w[sblgnt proiel iswoc lexica].each { |slug| assert_match(/#{slug}/, out) }
    assert_match(/MB/, out, "must state the measured sizes")
    assert_match(/align "MARK 2\.3"/, out)
    assert_match(/--lemma/, out)
    assert_match(/define λόγος/, out)
    assert_match(/--dry-run/, out)
    assert_match(/idempotent/i, out)
    assert_match(/never stops the rest/i, out, "must state the partial-failure posture")
  end

  # -- ingest (P19-5): the canonical-memory intake front door ----------------

  # A scratch root with both local shelves registered (the real adapters —
  # sync_policy local means no network anywhere on this path).
  def with_ingest_env
    Dir.mktmpdir("nabu-cli-ingest") do |root|
      sources = <<~YAML
        local-library:
          adapter: Nabu::Adapters::LocalLibrary
          wired: true
          kind: shelf
        local-language:
          adapter: Nabu::Adapters::LocalLanguage
          wired: true
          kind: shelf
      YAML
      path = File.join(root, "sources.yml")
      File.write(path, sources)
      FileUtils.mkdir_p(File.join(root, "canonical"))
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: path,
        config_path: File.join(File.dirname(path), "config", "nabu.yml")
      )
      yield config, root
    end
  end

  def write_note(root, name = "reading-notes.txt")
    path = File.join(root, name)
    File.write(path, "Marginalia on the Marianus gospel codex.\n\nSecond paragraph on Jagić.\n")
    path
  end

  def test_ingest_yes_copies_appends_syncs_and_prints_minted_urns_with_the_try_epilogue
    with_ingest_env do |config, root|
      source = write_note(root)
      out, _err, status = with_config(config) do
        run_cli(["ingest", source, "--yes", "--collection", "notes",
                 "--languages", "eng", "--related", "urn:nabu:ccmh:mar:mt"])
      end
      assert_nil status
      assert_match(%r{added\s+reading-notes\.txt → notes/reading-notes\.txt}, out)
      assert_match(/local-library\s+\S+\s+\+1 added/, out, "the shelf's ordinary sync runs after the append")
      assert_match(/minted:\n  urn:nabu:local-library:notes:reading-notes/, out)
      assert_match(%r{try:\n  bin/nabu show urn:nabu:local-library:notes:reading-notes}, out)
      assert_match(%r{bin/nabu search Marginalia --license research_private}, out)
      assert_match(%r{bin/nabu links urn:nabu:local-library:notes:reading-notes}, out,
                   "related urns just became reference edges — point at them")
      assert_path_exists source, "ingest copies, never moves"
      copied = File.join(config.source_workdir("local-library"), "notes", "reading-notes.txt")
      assert_equal File.read(source), File.read(copied)
      manifest = Nabu::LibraryManifest.load(File.join(File.dirname(copied), "manifest.yml"))
      assert_equal ["reading-notes.txt"], manifest.entries.map(&:file)
      assert_equal ["eng"], manifest.entries.first.languages
    end
  end

  def test_ingest_reingesting_the_same_bytes_is_a_no_op_without_a_sync
    with_ingest_env do |config, root|
      source = write_note(root)
      with_config(config) { run_cli(["ingest", source, "--yes"]) }
      out, _err, status = with_config(config) { run_cli(["ingest", source, "--yes"]) }
      assert_nil status
      assert_match(/skipped\s+reading-notes\.txt — identical bytes already catalogued/, out)
      refute_match(/minted:/, out, "nothing landed, nothing minted, no sync")
    end
  end

  # P20-1 owner doctrine: a batch lands WHOLE or not at all — a defect
  # anywhere names itself, the valid files say aborted, canonical is
  # byte-identical, exit 1. (Replaces the old bad-file-named-rest-proceed
  # ladder, which let a typo'd batch half-land.)
  def test_ingest_names_the_bad_file_and_aborts_the_whole_batch
    with_ingest_env do |config, root|
      source = write_note(root)
      out, err, status = with_config(config) do
        run_cli(["ingest", File.join(root, "ghost.pdf"), source, "--yes"])
      end
      assert_equal 1, status
      assert_match(/FAILED\s+ghost\.pdf/, out)
      assert_match(/aborted\s+reading-notes\.txt — not ingested — batch aborted, canonical untouched/, out)
      refute_match(/minted:/, out, "nothing lands, nothing syncs")
      refute Dir.exist?(File.join(config.source_workdir("local-library"))), "canonical untouched"
      assert_match(/1 of 2 file\(s\) failed/, err)
    end
  end

  # P20-1 (the "chu (body ger)" incident): a bad --languages flag is one
  # named FAILED line from the PREPARE phase — no copy, no manifest entry,
  # canonical byte-identical; the manifest can never be poisoned.
  def test_ingest_yes_with_a_bad_languages_flag_fails_in_prepare_touching_nothing
    with_ingest_env do |config, root|
      source = write_note(root)
      out, err, status = with_config(config) do
        run_cli(["ingest", source, "--yes", "--languages", "chu (body ger)"])
      end
      assert_equal 1, status
      assert_match(/FAILED\s+reading-notes\.txt — .*"chu \(body ger\)" is not a language tag/, out)
      refute_match(/minted:/, out)
      assert_match(/1 of 1 file\(s\) failed/, err)
      refute Dir.exist?(File.join(config.source_workdir("local-library"))),
             "atomic: a failed ingest leaves canonical byte-identical — no stray copy, no manifest"
    end
  end

  def test_ingest_refuses_an_executable_file_with_an_honest_line
    with_ingest_env do |config, root|
      rogue = File.join(root, "nabu")
      File.write(rogue, "#!/usr/bin/env ruby\n")
      File.chmod(0o755, rogue)
      out, _err, status = with_config(config) { run_cli(["ingest", rogue, "--yes"]) }
      assert_equal 1, status
      assert_match(/FAILED\s+nabu — nabu is executable \(mode \+x\) — refusing; shelf material never runs/,
                   out)
      refute Dir.exist?(File.join(config.source_workdir("local-library")))
    end
  end

  def test_ingest_url_end_to_end_downloads_ingests_and_records_the_original_url
    url = "https://archive.org/download/handbuch/handbuch-notes.txt"
    mirror = "https://ia601500.us.archive.org/5/items/handbuch/handbuch-notes.txt"
    stub_request(:get, url).to_return(status: 302, headers: { "Location" => mirror })
    stub_request(:get, mirror).to_return(status: 200, body: "Altbulgarische Marginalien.\n\nZweiter Absatz.\n")
    with_ingest_env do |config, _root|
      out, _err, status = with_config(config) { run_cli(["ingest", url, "--yes"]) }
      assert_nil status
      assert_match(%r{added\s+handbuch-notes\.txt → inbox/handbuch-notes\.txt}, out)
      assert_match(/minted:\n  urn:nabu:local-library:inbox:handbuch-notes/, out)
      copied = File.join(config.source_workdir("local-library"), "inbox", "handbuch-notes.txt")
      assert_equal "Altbulgarische Marginalien.\n\nZweiter Absatz.\n", File.read(copied),
                   "the mirror body landed through the ordinary intake"
      entry = Nabu::LibraryManifest.load(File.join(File.dirname(copied), "manifest.yml")).entries.first
      assert_equal url, entry.source_url, "the manifest records the url the owner gave, not the mirror"
    end
  end

  # The 2026-07-14 incident, exactly: interactive mode, a bad argument —
  # the categorize header must NOT print before validation/download settles.
  def test_ingest_url_failure_is_one_honest_line_without_a_categorize_header
    url = "https://archive.org/download/ghost/ghost.pdf"
    stub_request(:get, url).to_return(status: 404)
    with_ingest_env do |config, _root|
      out, err, status = with_config(config) do
        with_tty_stdin { run_cli(["ingest", url]) }
      end
      assert_equal 1, status
      refute_match(/categorize/, out, "no interactive header before the download settles")
      assert_match(/FAILED\s+ghost\.pdf — .*HTTP 404/, out)
      assert_match(/1 of 1 file\(s\) failed/, err)
    end
  end

  def test_ingest_missing_local_file_prints_no_categorize_header_either
    with_ingest_env do |config, root|
      out, _err, status = with_config(config) do
        with_tty_stdin { run_cli(["ingest", File.join(root, "ghost.pdf")]) }
      end
      assert_equal 1, status
      refute_match(/categorize/, out, "existence is validated before any interactive furniture")
      assert_match(/FAILED\s+ghost\.pdf/, out)
    end
  end

  # A stdin double that CLAIMS a TTY (so the interactive resolver is chosen)
  # without ever being read — for asserting what must NOT prompt.
  def with_tty_stdin
    original = $stdin
    fake = Object.new
    def fake.tty? = true
    $stdin = fake
    yield
  ensure
    $stdin = original
  end

  def test_ingest_without_a_tty_and_without_yes_refuses_honestly
    with_ingest_env do |config, root|
      source = write_note(root)
      _out, err, status = with_config(config) { run_cli(["ingest", source]) }
      assert_equal 1, status
      assert_match(/needs a TTY — pass --yes/, err)
      refute_path_exists File.join(config.source_workdir("local-library"), "inbox", "reading-notes.txt"),
                         "nothing is copied before the mode question is settled"
    end
  end

  def test_ingest_shelf_language_scaffolds_a_dossier_and_syncs_the_dossier_shelf
    with_ingest_env do |config, _root|
      out, _err, status = with_config(config) do
        run_cli(["ingest", "--shelf", "language", "zle-ort", "--yes",
                 "--name", "Old Ruthenian", "--context", "Chancery language of the GDL."])
      end
      assert_nil status
      assert_match(/added\s+zle-ort dossier scaffolded/, out)
      # The dossier loader counts derived RECORDS (name/family/context lanes),
      # not files — three lanes scaffolded → +3 added.
      assert_match(/local-language\s+\S+\s+\+3 added/, out)
      assert_match(%r{try: bin/nabu language zle-ort}, out)
      dossier = File.join(config.source_workdir("local-language"), "zle-ort.md")
      assert_path_exists dossier
      assert_match(/name: Old Ruthenian/, File.read(dossier))
      assert_match(/family: zle/, File.read(dossier), "the family candidate derives from the code prefix")
    end
  end

  def test_ingest_shelf_language_is_a_no_op_on_an_existing_dossier
    with_ingest_env do |config, _root|
      FileUtils.mkdir_p(File.join(config.source_workdir("local-language")))
      File.write(File.join(config.source_workdir("local-language"), "chu.md"),
                 "---\ncode: chu\nname: Old Church Slavonic\n---\n")
      out, _err, status = with_config(config) { run_cli(%w[ingest --shelf language chu --yes]) }
      assert_nil status
      assert_match(/skipped\s+chu — dossier exists — edit/, out)
    end
  end

  def test_ingest_flag_guards_are_honest
    with_ingest_env do |config, root|
      source = write_note(root)
      _out, err, status = with_config(config) { run_cli(["ingest", source, "--yes", "--name", "X"]) }
      assert_equal 1, status
      assert_match(/--name only applies with --shelf language/, err)
      _out, err, status = with_config(config) { run_cli(%w[ingest --shelf attic x --yes]) }
      assert_equal 1, status
      assert_match(/unknown shelf/, err)
      _out, err, status = with_config(config) do
        run_cli(["ingest", "--shelf", "language", "chu", "--yes", "--title", "X"])
      end
      assert_equal 1, status
      assert_match(/--title is a library-shelf field/, err)
    end
  end

  # -- nabu note (P24-1): the owner-annotation lane ---------------------------

  ILIAD_DOC = "urn:nabu:test_adapter:one"

  # A corpus catalog (TestAdapter, rebuilt) + the local-notes shelf
  # registered: what `nabu note` needs to resolve urns and run the shelf
  # sync after an append.
  def with_note_env
    Dir.mktmpdir("nabu-cli-note") do |root|
      sources = <<~YAML
        corpus:
          adapter: TestAdapter
          wired: true
        local-notes:
          adapter: Nabu::Adapters::LocalNotes
          wired: true
          kind: shelf
      YAML
      path = File.join(root, "sources.yml")
      File.write(path, sources)
      canonical = File.join(root, "canonical")
      FileUtils.mkdir_p(File.join(canonical, "corpus"))
      File.write(File.join(canonical, "corpus", "one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      config = Nabu::Config.new(canonical_dir: canonical, db_dir: File.join(root, "db"),
                                sources_path: path,
                                config_path: File.join(File.dirname(path), "config", "nabu.yml"))
      capture_io { Nabu::Rebuild.new(config: config, registry: Nabu::SourceRegistry.load(path)).run }
      yield config, root
    end
  end

  def test_note_scripted_append_is_surgical_fast_and_renders_on_show
    with_note_env do |config, _root|
      out, _err, status = with_config(config) do
        run_cli(["note", ILIAD_DOC, "Collate against Jagić 1883.", "--tags", "collation,ocs"])
      end
      assert_nil status
      assert_match(/noted\s+#{Regexp.escape(ILIAD_DOC)}/, out)
      # The 2026-07-18 owner defect: the append ran the shelf's FULL sync
      # (LocalFetch discovery + the corpus indexer — minutes for one line).
      # The fast path replaces one topic's derived rows surgically: no sync
      # furniture may ever appear here again.
      refute_match(/loading…|indexed \d+ passages|discovery:/, out,
                   "a note append must never run the sync pipeline")
      assert_match(%r{try: bin/nabu show #{Regexp.escape(ILIAD_DOC)}}, out)
      notes = Nabu::NoteFile.load(File.join(config.source_workdir("local-notes"), "notes.yml"))
      assert_equal [ILIAD_DOC], notes.records.map(&:urn)
      assert_equal %w[collation ocs], notes.records.first.tags

      shown, = with_config(config) { run_cli(["show", ILIAD_DOC]) }
      assert_match(/owner note \(notes, \d{4}-\d{2}-\d{2}\): Collate against Jagić 1883\.  \[collation, ocs\]/,
                   shown, "the show footer carries the note")
    end
  end

  def test_note_on_a_passage_counts_as_a_child_on_the_document_and_renders_on_the_passage
    with_note_env do |config, _root|
      with_config(config) { run_cli(["note", "#{ILIAD_DOC}:1", "The invocation line."]) }
      doc_view, = with_config(config) { run_cli(["show", ILIAD_DOC]) }
      assert_match(/passage notes: 1/, doc_view, "a document counts its passage-note children")
      refute_match(/owner note .*invocation/, doc_view, "the child note renders on the child, not the parent")
      passage_view, = with_config(config) { run_cli(["show", "#{ILIAD_DOC}:1"]) }
      assert_match(/owner note \(notes, .*\): The invocation line\./, passage_view)
    end
  end

  def test_note_typod_urn_is_an_error_naming_the_miss_and_writes_nothing
    with_note_env do |config, _root|
      _out, err, status = with_config(config) { run_cli(["note", "urn:nabu:test_adapter:eno", "typo"]) }
      assert_equal 1, status
      assert_match(/urn:nabu:test_adapter:eno does not resolve/, err)
      assert_match(/--force/, err, "the planned-material escape hatch is taught")
      refute Dir.exist?(File.join(config.source_workdir("local-notes"))), "a refusal writes nothing"
    end
  end

  def test_note_force_records_a_dangling_note_and_list_flags_it
    with_note_env do |config, _root|
      out, _err, status = with_config(config) do
        run_cli(["note", "urn:nabu:planned:vaillant", "Order the reprint.", "--force", "--topic", "acquisitions"])
      end
      assert_nil status
      assert_match(/reads \(dangling\)/, out, "the append says the urn is not held yet")
      listed, _err, list_status = with_config(config) { run_cli(%w[note --list]) }
      assert_nil list_status
      pattern = /urn:nabu:planned:vaillant \(dangling\) — \[\h{8}\] \(acquisitions, \d{4}-\d{2}-\d{2}\)/
      assert_match(pattern,
                   listed)
    end
  end

  def test_note_without_text_shows_existing_notes_a_read_not_a_write
    with_note_env do |config, _root|
      with_config(config) { run_cli(["note", ILIAD_DOC, "First thought."]) }
      out, _err, status = with_config(config) { run_cli(["note", ILIAD_DOC]) }
      assert_nil status
      assert_match(/notes on #{Regexp.escape(ILIAD_DOC)} \(1\):/, out)
      assert_match(/\(notes, \d{4}-\d{2}-\d{2}\) First thought\./, out)
      assert_match(/add another/, out)
      assert_equal 1, Nabu::NoteFile.load(File.join(config.source_workdir("local-notes"), "notes.yml"))
                                    .records.size, "showing is a read — nothing appended"
    end
  end

  def test_note_without_text_without_a_tty_refuses_before_any_write
    with_note_env do |config, _root|
      _out, err, status = with_config(config) { run_cli(["note", ILIAD_DOC]) }
      assert_equal 1, status
      assert_match(/no TTY to prompt/, err)
      assert_match(/nothing was written/, err)
      refute Dir.exist?(File.join(config.source_workdir("local-notes")))
    end
  end

  def test_note_interactive_prompts_on_a_tty_and_appends
    with_note_env do |config, _root|
      out, _err, status = with_config(config) do
        with_stdin_lines("Prompted marginal note.\n") { run_cli(["note", ILIAD_DOC]) }
      end
      assert_nil status
      assert_match(/note for #{Regexp.escape(ILIAD_DOC)}/, out, "the ingest prompt furniture")
      assert_match(/noted\s+#{Regexp.escape(ILIAD_DOC)}/, out)
      notes = Nabu::NoteFile.load(File.join(config.source_workdir("local-notes"), "notes.yml"))
      assert_equal ["Prompted marginal note."], notes.records.map(&:note)
    end
  end

  def test_note_list_shows_stable_computed_ids
    with_note_env do |config, _root|
      with_config(config) { run_cli(["note", ILIAD_DOC, "First."]) }
      out, = with_config(config) { run_cli(%w[note --list]) }
      id = out[/\[([0-9a-f]{8})\]/, 1]
      refute_nil id, "--list shows the 8-hex computed id"
      again, = with_config(config) { run_cli(%w[note --list]) }
      assert_includes again, "[#{id}]", "ids are content-derived — stable across reads"
    end
  end

  def test_note_rm_removes_one_note_and_its_derived_row
    with_note_env do |config, _root|
      with_config(config) { run_cli(["note", ILIAD_DOC, "Keep me."]) }
      with_config(config) { run_cli(["note", ILIAD_DOC, "Remove me."]) }
      out, = with_config(config) { run_cli(%w[note --list]) }
      id = out[/\[([0-9a-f]{8})\] \(notes, [^)]+\) Remove me\./, 1]
      refute_nil id
      removed, _err, status = with_config(config) { run_cli(["note", "--rm", id]) }
      assert_nil status
      assert_match(/removed\s+\[#{id}\]/, removed)
      refute_match(/loading…|indexed \d+ passages/, removed, "removal stays surgical")
      listing, = with_config(config) { run_cli(%w[note --list]) }
      assert_includes listing, "Keep me."
      refute_includes listing, "Remove me."
      notes = Nabu::NoteFile.load(File.join(config.source_workdir("local-notes"), "notes.yml"))
      assert_equal ["Keep me."], notes.records.map(&:note)
    end
  end

  def test_note_rm_last_note_deletes_the_topic_file_and_rows
    with_note_env do |config, _root|
      with_config(config) { run_cli(["note", ILIAD_DOC, "Only one.", "--topic", "solo"]) }
      out, = with_config(config) { run_cli(%w[note --list --topic solo]) }
      id = out[/\[([0-9a-f]{8})\]/, 1]
      _rm, _err, status = with_config(config) { run_cli(["note", "--rm", id, "--topic", "solo"]) }
      assert_nil status
      refute_path_exists File.join(config.source_workdir("local-notes"), "solo.yml"),
                         "an empty notes file is furniture, not content"
      listing, = with_config(config) { run_cli(%w[note --list --topic solo]) }
      assert_match(/no notes yet/, listing)
    end
  end

  def test_note_rm_unknown_id_is_an_honest_miss
    with_note_env do |config, _root|
      with_config(config) { run_cli(["note", ILIAD_DOC, "Something."]) }
      _out, err, status = with_config(config) { run_cli(%w[note --rm deadbeef]) }
      assert_equal 1, status
      assert_match(/no note with id deadbeef/, err)
    end
  end

  def test_note_list_is_bounded_and_topic_narrowed
    with_note_env do |config, _root|
      with_config(config) { run_cli(["note", ILIAD_DOC, "General note."]) }
      with_config(config) { run_cli(["note", "#{ILIAD_DOC}:1", "Logged.", "--topic", "reading-log"]) }
      out, = with_config(config) { run_cli(%w[note --list --limit 1]) }
      assert_match(/— \[\h{8}\] \(notes, .*\) General note\./, out)
      assert_match(/… and 1 more \(--limit lifts/, out, "the honest total survives the bound")
      narrowed, = with_config(config) { run_cli(%w[note --list --topic reading-log]) }
      assert_match(/Logged\./, narrowed)
      refute_match(/General note/, narrowed)
    end
  end

  def test_note_on_a_dictionary_entry_urn_renders_after_the_define_body
    with_note_env do |config, _root|
      folded = Nabu::Normalize.search_form("λόγος", language: "grc")
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.first(slug: "corpus")
      dictionary = Nabu::Store::Dictionary.create(source_id: source.id, slug: "lsj", title: "LSJ",
                                                  language: "grc")
      Nabu::Store::DictionaryEntry.create(dictionary_id: dictionary.id, urn: "urn:nabu:dict:lsj:logos",
                                          entry_id: "logos", key_raw: "λόγος", headword: "λόγος",
                                          headword_folded: folded, body: "the word, the account",
                                          content_sha256: "x")
      db.disconnect
      with_config(config) { run_cli(["note", "urn:nabu:dict:lsj:logos", "Anchor for John 1.1."]) }

      defined, _err, status = with_config(config) { run_cli(%w[define λόγος]) }
      assert_nil status
      assert_match(/owner note \(notes, .*\): Anchor for John 1\.1\./, defined,
                   "entry notes render after the define body")
      shown, = with_config(config) { run_cli(%w[show urn:nabu:dict:lsj:logos]) }
      assert_match(/owner note \(notes, .*\): Anchor for John 1\.1\./, shown,
                   "show on the minted dict urn carries the same footer")
    end
  end

  def test_links_shows_an_owner_notes_lane
    with_parallels_corpus do |config|
      with_config(config) { run_cli(%w[parallels --batch urn:h:od]) }
      db = Nabu::Store.connect(config.catalog_path)
      db[:urn_notes].insert(urn: "urn:h:od:1.1", note: "The anchor verse of the survey.", topic: "notes",
                            added: "2026-07-16", provenance: "local-notes/notes.yml")
      db.disconnect
      out, _err, status = with_config(config) { run_cli(%w[links urn:h:od:1.1]) }
      assert_nil status
      assert_match(/owner notes \(1\):\n  \[\h{8}\] \(notes, 2026-07-16\) The anchor verse of the survey\./, out,
                   "notes are a lane beside the mined edges")
    end
  end

  # A stdin double that claims a TTY AND yields scripted lines — the
  # interactive-note rig (Thor's ask reads $stdin.gets).
  def with_stdin_lines(script)
    original = $stdin
    fake = StringIO.new(script)
    def fake.tty? = true
    $stdin = fake
    yield
  ensure
    $stdin = original
  end

  def test_help_note_documents_the_modes_the_resolution_rule_and_force
    out, _err, _status = run_cli(%w[help note])
    assert_match(%r{canonical/local-notes}, out, "canonical memory is stated")
    assert_match(/RESOLVE/, out, "the resolution rule is taught")
    assert_match(/--force/, out)
    assert_match(/dangling/, out)
    assert_match(/--list/, out)
    assert_match(/Examples:/, out)
    assert_match(/LANGUAGE CODE/, out, "the private per-language note target is documented")
  end

  # `nabu help ingest` must teach the front door: the three modes, the
  # license default, the copy-never-move promise, and the language scaffold.
  def test_help_ingest_documents_the_three_modes_and_the_license_default
    out, _err, _status = run_cli(%w[help ingest])
    assert_match(/never move/, out)
    assert_match(/interactive/, out)
    assert_match(/--assist CMD/, out)
    assert_match(/--yes/, out)
    assert_match(/research_private/, out, "the shelf's license default is stated")
    assert_match(/--shelf language CODE/, out)
    assert_match(/ingest-assist-claude/, out, "the bundled example hook is named")
    assert_match(/Examples:/, out)
    assert_match(%r{https?://}, out, "the url form is taught")
    assert_match(/source_url/, out, "the provenance lane is named")
  end

  # -- the history ledger at the CLI seam (P7-1) ----------------------------

  # Fresh bootstrap: no ledger file exists; status degrades honestly, the
  # first sync creates it, and the recorded run shows up in status.
  def test_first_sync_creates_the_ledger_and_status_reads_it
    with_sync_env(wired: true) do |config|
      refute File.exist?(config.history_path), "no ledger before the first sync"

      with_config(config) { run_cli(%w[sync corpus --parse-only]) }

      assert File.exist?(config.history_path), "the first sync creates the ledger"
      out, _err, status = with_config(config) { run_cli(["status"]) }
      assert_nil status
      # P40-s compact v2: enabled auto → bare `a`; UNPROBED (synced, no probe);
      # fused humanized holdings 2/3; MM-DD HH:MM stamp + zero-suppressed +2.
      assert_match(%r{corpus\s+a\s+UNPROBED\s+2/3}, out)
      assert_match(/\d{2}-\d{2} \d{2}:\d{2} \+2\b/, out)
      # The holdings in words under the table, from the precompiled sums.
      assert_match(/^library: 2 documents · 3 passages · 0 dictionary entries · \d+ sources?$/, out)
    end
  end

  # A catalog built without any run history (e.g. restored derived dbs, no
  # ledger): status stays functional and says so instead of inventing history.
  def test_status_without_ledger_reports_no_run_history
    with_rebuild_env do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      File.delete(config.history_path) # simulate a ledger-less derived set

      out, _err, status = with_config(config) { run_cli(["status"]) }
      assert_nil status
      assert_match(%r{corpus.*2/3.*no run history}, out)
    end
  end

  # P35-1: `status --axis` rides the same grouping over the status table —
  # each axis's persona header, its member rows beneath (a source under each
  # axis it serves), the tag note once. The wide status line is unchanged.
  def test_status_axis_groups_the_status_table_under_the_axes
    with_axis_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[status --axis]) }
      assert_nil status
      assert_equal(1, out.lines.count { |line| line.include?("a source appears under every desk") })
      assert_match(/^slavic — The Slavicist — Cyril and Methodius to the damaskini\.$/, out)
      # The member row is the SAME compact v2 status line (col2, liveness,
      # holdings), merely indented under its axis; lex serves slavic AND
      # reference. Enabled frozen → bare `f`, frozen is silent, holdings 0/0.
      assert_match(%r{^  lex\s+f\s+0/0}, out)
      assert_operator out.index("  lex", out.index("slavic — ")), :<, out.index("reference — ")
      assert_operator out.index("  lex", out.index("reference — ")), :>, out.index("reference — ")
    end
  end

  def test_status_axis_unknown_names_the_known_set
    with_axis_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[status --axis nope]) }
      assert_equal 1, status
      assert_match(/unknown axis "nope"/, err)
    end
  end

  # -- health (P5-3 remote, P5-5 local) ------------------------------------

  # Bare `health` over a freshly synced, healthy corpus (P98-1 default view):
  # the ok row folds into the rollup line, golden queries all skipped (the
  # TestAdapter corpus holds none of the golden urns), exit 0; `--all`
  # restores the per-source row.
  # -- kind (P99-3 — owner-ruled 2026-09-13): the fourth axis' CLI surfaces -------------------

  # Seed kind rows the way KindBuilder writes them, straight into the
  # synced catalog — the census, the search filter, and the card line
  # all read the same derived facet rows.
  def seed_kind_rows(config)
    db = Sequel.sqlite(config.catalog_path)
    doc_ids = db[:documents].order(:id).select_map(:id)
    db[:document_facets].insert(document_id: doc_ids[0], facet: "kind",
                                value: "funerary/epitaph", raw: "sepulcralis")
    db[:document_facets].insert(document_id: doc_ids[0], facet: "kind",
                                value: "literary/poetry", raw: "sepulcralis, carmen")
    db[:document_facets].insert(document_id: doc_ids[1], facet: "kind",
                                value: "unmapped", raw: "cetera")
    # The precompiled census the board reads (KindBuilder's shape).
    source_id = db[:documents].where(id: doc_ids[0]).get(:source_id)
    db[:kind_stats].multi_insert([
                                   { source_id: source_id, head: "funerary", documents: 1 },
                                   { source_id: source_id, head: "literary", documents: 1 },
                                   { source_id: source_id, head: "unmapped", documents: 1 },
                                   { source_id: source_id, head: nil, documents: 2 }
                                 ])
    db.disconnect
  end

  def test_kind_census_board_buckets_and_summary
    with_indexed_corpus do |config|
      seed_kind_rows(config)
      out, _err, status = with_config(config) { run_cli(%w[kind census]) }
      assert_nil status
      assert_match(/funerary\s+1 docs · 1 source/, out)
      assert_match(/literary\s+1 docs/, out)
      assert_match(/unmapped\s+1 docs/, out, "the bucket renders apart from the classes")
      assert_match(/no classification:/, out)
      assert_match(/kind census: 2 class families · 2 classified docs .*\(\d/, out,
                   "one summary line with elapsed")
    end
  end

  def test_kind_census_unmapped_is_the_curation_worklist
    with_indexed_corpus do |config|
      seed_kind_rows(config)
      out, _err, status = with_config(config) { run_cli(%w[kind census --unmapped]) }
      assert_nil status
      assert_match(/upstream value with no fold rule/, out,
                   "the worklist LEADS with what the list is (P101)")
      assert_match(/"cetera"\s+×1/, out)
      assert_match(%r{candidate config/kind_map\.yml entry}, out)
    end
  end

  # The open-vocabulary census (vocabulary: open): uncovered values mint
  # no kind row, so the board counts them on their own line, and
  # `--uncovered` lists them capped with the full count announced.
  def seed_uncovered_rows(config)
    db = Sequel.sqlite(config.catalog_path)
    source_id = db[:documents].order(:id).get(:source_id)
    db[:kind_stats].multi_insert([
                                   { source_id: source_id, head: "uncovered:Plague.", documents: 2 },
                                   { source_id: source_id, head: "uncovered:Ireland -- History.", documents: 1 },
                                   { source_id: source_id, head: "uncovered:", documents: 2 }
                                 ])
    db.disconnect
  end

  def test_kind_census_board_counts_open_vocabulary_uncovered_values
    with_indexed_corpus do |config|
      seed_kind_rows(config)
      seed_uncovered_rows(config)
      out, _err, status = with_config(config) { run_cli(%w[kind census]) }
      assert_nil status
      assert_match(/uncovered: 2 values · 2 docs in 1 source/, out,
                   "the open-vocabulary misses are counted on the board, never silent")
      assert_match(/kind census: 2 class families/, out, "an uncovered row is never a class family")
    end
  end

  def test_kind_census_uncovered_lists_the_open_vocabulary_worklist_capped
    with_indexed_corpus do |config|
      seed_kind_rows(config)
      seed_uncovered_rows(config)
      out, _err, status = with_config(config) { run_cli(%w[kind census --uncovered --limit 1]) }
      assert_nil status
      assert_match(/"Plague\."\s+×2/, out)
      refute_match(/Ireland/, out, "the cap holds")
      assert_match(/showing 1 of 2 uncovered values/, out, "a truncated list announces itself")
    end
  end

  def test_kind_census_class_lists_the_sources_holding_it
    with_indexed_corpus do |config|
      seed_kind_rows(config)
      out, _err, status = with_config(config) { run_cli(%w[kind census --class funerary]) }
      assert_nil status
      assert_match(/funerary: 1 docs in 1 source/, out)
      assert_match(/^  \S+\s+1 docs$/, out)
    end
  end

  # The deliberate: section (P101): reviewed not-genre values render
  # as their own labelled block with reasons, apart from the TODO tail.
  def test_kind_census_unmapped_renders_the_deliberate_section
    with_indexed_corpus do |config|
      seed_kind_rows(config)
      FileUtils.mkdir_p(config.config_dir)
      File.write(File.join(config.config_dir, "kind_classes.yml"),
                 "classes:\n  funerary:\n    desc: x\n")
      File.write(File.join(config.config_dir, "kind_map.yml"),
                 "sources:\n  edr:\n    facet: genre\n    map:\n      " \
                 "\"sepulcralis\": funerary\n    deliberate:\n      " \
                 "\"vertical format\": \"physical layout, not a genre\"\n")
      out, _err, status = with_config(config) { run_cli(%w[kind census --unmapped]) }
      assert_nil status
      assert_match(/declared not-genre .*deliberate/, out)
      assert_match(/"vertical format" — physical layout, not a genre/, out)
    end
  end

  def test_show_renders_the_kind_line_multi_label_with_upstream
    with_indexed_corpus do |config|
      seed_kind_rows(config)
      db = Sequel.sqlite(config.catalog_path)
      urn = db[:documents].order(:id).get(:urn)
      db.disconnect
      out, _err, status = with_config(config) { run_cli(["show", urn]) }
      assert_nil status
      assert_match(
        %r{kind: funerary/epitaph \+ literary/poetry — upstream: "sepulcralis", "sepulcralis, carmen"},
        out
      )
    end
  end

  def test_health_local_healthy_corpus_exits_zero
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[health]) }
      assert_nil status, "a healthy corpus is exit 0"
      assert_match(/1 ok · 0 warning · 0 anomaly/, out, "ok rows fold into the rollup")
      refute_match(/corpus\s+ok/, out, "the default view prints findings only")
      assert_match(/golden replay:/, out)
      assert_match(/health: OK \(/, out, "one verdict line, with elapsed")
      assert_match(/health --remote/, out, "bare health hints at the upstream probe")

      all_out, _err, all_status = with_config(config) { run_cli(%w[health --all]) }
      assert_nil all_status
      assert_match(/corpus\s+ok/, all_out, "--all restores the full board rows")
    end
  end

  # A seeded quarantine spike in the run history is a loud finding: exit 1.
  def test_health_local_seeded_spike_exits_one
    with_indexed_corpus do |config|
      seed_spike_runs(config)
      out, err, status = with_config(config) { run_cli(%w[health]) }
      assert_equal 1, status, "a quarantine spike fails health"
      assert_match(/ANOMALY/, out)
      assert_match(/quarantine spike/i, out)
      assert_match(/anomaly finding/i, err)
      refute_match(/anomaly finding/i, out, "ONE summary line — the loud verdict rides stderr only")
    end
  end

  # P18-7 last-run honesty end-to-end: a FAILED most-recent run is a loud
  # ANOMALY naming the error, exit 1 — the failed-Coptic-sync gap closed.
  def test_health_local_failed_last_run_exits_one_with_the_error
    with_indexed_corpus do |config|
      seed_failed_run(config, notes: "fetch exploded: connection reset")
      out, _err, status = with_config(config) { run_cli(%w[health]) }
      assert_equal 1, status
      assert_match(/ANOMALY last sync run FAILED/, out)
      assert_match(/fetch exploded/, out)
      assert_match(/re-run/, out)
    end
  end

  # No catalog on disk: an informational "no corpus" note, exit 0.
  def test_health_local_no_corpus_notes_and_exits_zero
    with_empty_registry_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[health]) }
      assert_nil status
      assert_match(/no corpus/i, out)
      assert_match(/health: OK/, out)
    end
  end

  # --remote, every upstream alive → the table lands on stdout and exit is 0.
  # TestAdapter's upstream is non-github, so the license check stays unchecked
  # (no HTTP), and with no catalog built drift reads never-synced.
  def test_health_remote_all_alive_exits_zero
    with_sync_env(wired: true) do |config|
      write_profile(config, "corpus") # P44-r3b: health scopes to the enabled set
      out, _err, status = with_config(config) do
        with_stubbed_shell(->(*_argv) { "sha_head\tHEAD\n" }) { run_cli(%w[health --remote]) }
      end
      assert_nil status, "all-alive is exit 0"
      assert_match(/corpus\s+alive/, out)
      assert_match(/1 source, 1 alive/, out)
      # An unchecked license verdict carries no signal — the row says nothing
      # rather than "license: unchecked" (owner rule: suppress zero fields),
      # and suppression leaves no trailing whitespace behind.
      refute_match(/unchecked/, out)
      out.each_line { |line| assert_equal line.chomp, line.chomp.rstrip }
    end
  end

  # --remote, a gone upstream → GONE in the table (stdout) and exit 1.
  def test_health_remote_gone_upstream_exits_one
    with_sync_env(wired: true) do |config|
      write_profile(config, "corpus") # P44-r3b: health scopes to the enabled set
      dead = ->(*_argv) { raise Nabu::Shell::Error.new("x", status: 128, stderr: "remote: Repository not found.") }
      out, err, status = with_config(config) do
        with_stubbed_shell(dead) { run_cli(%w[health --remote]) }
      end
      assert_equal 1, status
      assert_match(/corpus\s+GONE/, out)
      assert_match(/upstream.*gone/i, err)
    end
  end

  # P15-7: `health --backfill-pins` records a ledger pin from the local git
  # clone (no network, read-only on canonical/) and is idempotent — a second
  # run finds nothing to do.
  def test_health_backfill_pins_from_local_clone_and_idempotent
    Dir.mktmpdir("nabu-cli-backfill") do |root|
      corpus = File.join(root, "canonical", "corpus")
      FileUtils.mkdir_p(corpus)
      File.write(File.join(corpus, "one.txt"), "Iliad\n")
      Nabu::Shell.run("git", "-C", corpus, "init", "-q")
      Nabu::Shell.run("git", "-C", corpus, "add", ".")
      Nabu::Shell.run("git", "-C", corpus, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: manual\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )

      out, _err, status = with_config(config) { run_cli(%w[health --backfill-pins]) }
      assert_nil status
      assert_match(/corpus\s+pinned/, out)
      assert_match(/backfilled-from-local-clone/, out)
      assert_match(/recorded 1 pin/, out)

      again, = with_config(config) { run_cli(%w[health --backfill-pins]) }
      assert_match(/nothing to backfill/, again)
    end
  end

  # P43-0 (D42-c): `health --accept-creep SLUG` books the source's CURRENT
  # baseline as owner-accepted, prints exactly what it recorded, and the next
  # bare `health` downgrades the creep ANOMALY to an info-grade note (exit 0)
  # — quiet, never silent.
  def test_health_accept_creep_records_prints_and_quiets_the_alarm
    with_indexed_corpus do |config|
      seed_creep_baseline(config, errored: 1_000) # sync anchored 0; this drifts the baseline to 1000

      _out, err, status = with_config(config) { run_cli(%w[health]) }
      assert_equal 1, status, "unaccepted creep is a loud finding"
      assert_match(/anomaly finding/i, err)

      out, _err, status = with_config(config) { run_cli(%w[health --accept-creep corpus --note reviewed]) }
      assert_nil status
      assert_match(/accepted quarantine baseline 1000 for corpus — the creep alarm re-arms past 1000/, out)
      refute_match(/no active creep anomaly/, out, "a live anomaly was quieted, not pre-accepted")

      ledger = Nabu::Store::Ledger.open!(config.history_path)
      acceptance = Nabu::Health::QuarantineBaseline.latest_acceptance(ledger, "corpus")
      assert_equal 1_000, acceptance[:accepted_baseline]
      assert_equal "reviewed", acceptance[:note]
      ledger.disconnect

      out, _err, status = with_config(config) { run_cli(%w[health]) }
      assert_nil status, "an accepted creep no longer fails health"
      assert_match(/note quarantine creep accepted at 1000 \(owner, \d{4}-\d{2}-\d{2}\)/, out)
      assert_match(/health: OK/, out)
    end
  end

  # Accepting a source with no active creep anomaly still records (the owner
  # may pre-accept) but says so honestly.
  def test_health_accept_creep_without_an_active_anomaly_records_and_says_so
    with_indexed_corpus do |config|
      # The parse-only sync recorded baseline 0 / anchor 0 — no creep to quiet.
      out, _err, status = with_config(config) { run_cli(%w[health --accept-creep corpus]) }
      assert_nil status
      assert_match(/accepted quarantine baseline 0 for corpus/, out)
      assert_match(/no active creep anomaly/, out)
    end
  end

  # P102-1: `health --accept-shed SLUG` books the source's CURRENT
  # withdrawal-shed count as owner-accepted — the anomaly quiets to an
  # info note, and GROWTH past the accepted level re-arms it.
  def test_health_accept_shed_records_quiets_and_re_arms_on_growth
    with_indexed_corpus do |config|
      db = Sequel.sqlite(config.catalog_path)
      doc_ids = db[:documents].order(:id).select_map(:id)
      source_id = db[:documents].where(id: doc_ids.first).get(:source_id)
      db[:documents].where(id: doc_ids.first).update(withdrawn: true)
      # Keep the derived stats consistent (the loader maintains them; a
      # raw seed must too, or the stats-drift invariant fires instead).
      doc1_passages = db[:passages].where(document_id: doc_ids.first).count
      db[:source_stats].where(source_id: source_id)
                       .update(live_documents: Sequel[:live_documents] - 1,
                               live_passages: Sequel[:live_passages] - doc1_passages,
                               withdrawn_documents: Sequel[:withdrawn_documents] + 1)
      db.disconnect

      _out, err, status = with_config(config) { run_cli(%w[health]) }
      assert_equal 1, status, "an unaccepted shed over the loud threshold fails health"
      assert_match(/anomaly finding/i, err)

      out, _err, status = with_config(config) do
        run_cli(%w[health --accept-shed corpus --note upstream-cleanup])
      end
      assert_nil status
      assert_match(%r{accepted withdrawal shed 1/\d+ for corpus — the creep alarm re-arms past 1}, out)
      refute_match(/no active shed anomaly/, out)

      out, _err, status = with_config(config) { run_cli(%w[health]) }
      assert_nil status, "an accepted shed no longer fails health"
      assert_match(/withdrawal shed accepted at 1 \(owner, \d{4}-\d{2}-\d{2}\)/, out)
      assert_match(/health: OK/, out)

      db = Sequel.sqlite(config.catalog_path)
      db[:documents].where(id: doc_ids[1]).update(retired_upstream: true)
      doc2_passages = db[:passages].where(document_id: doc_ids[1]).count
      db[:source_stats].where(source_id: source_id)
                       .update(live_documents: Sequel[:live_documents] - 1,
                               live_passages: Sequel[:live_passages] - doc2_passages,
                               retired_documents: Sequel[:retired_documents] + 1)
      db.disconnect
      out, err, status = with_config(config) { run_cli(%w[health]) }
      assert_equal 1, status, "growth past the accepted level re-arms the alarm"
      assert_match(/withdrawal creep/, err + out.to_s)
    end
  end

  def test_health_accept_shed_unknown_slug_is_a_named_error
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[health --accept-shed nope]) }
      assert_equal 1, status
      assert_match(/unknown source 'nope'/, err)
    end
  end

  def test_health_accept_creep_unknown_slug_is_a_named_error
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[health --accept-creep nope]) }
      assert_equal 1, status
      assert_match(/unknown source 'nope'/, err)
    end
  end

  # A registered source that has never recorded a baseline (no ok sync since
  # ledger migration 005) has nothing to accept: a clean named error.
  def test_health_accept_creep_without_a_baseline_is_a_named_error
    with_sync_env(wired: true) do |config|
      _out, err, status = with_config(config) { run_cli(%w[health --accept-creep corpus]) }
      assert_equal 1, status
      assert_match(/no quarantine baseline recorded for 'corpus'/, err)
    end
  end

  # P14-12: `status --remote` runs the upstream probe inline (the SAME stubbed
  # ls-remote path as `health --remote`), persists the verdict, then renders the
  # up= column from that fresh cache — the one-command informed-update flow.
  def test_status_remote_probes_inline_persists_and_renders_up_column
    with_sync_env(wired: true) do |config|
      with_config(config) { run_cli(%w[sync corpus --parse-only]) }

      # Bare compact status before any probe: never probed → the UNPROBED mark.
      # The detail view (status corpus) keeps the last-contact age — up=?(0d).
      before, = with_config(config) { run_cli(%w[status]) }
      assert_match(/corpus.*UNPROBED/, before)
      before_detail, = with_config(config) { run_cli(%w[status corpus]) }
      assert_match(/liveness:\s+up=\?\(0d\)/, before_detail)

      # --remote probes inline and writes the cache.
      _out, _err, status = with_config(config) do
        with_stubbed_shell(->(*_argv) { "sha_head\tHEAD\n" }) { run_cli(%w[status --remote]) }
      end
      assert_nil status

      # The verdict persists: a subsequent status detail reads it from the
      # cache — a freshly probed verdict at age 0d.
      after_detail, = with_config(config) { run_cli(%w[status corpus]) }
      assert_match(/liveness:\s+up=\S*\(0d\)/, after_detail, "a freshly probed verdict (age 0d)")
    end
  end

  # -- search (P4-2) -------------------------------------------------------

  # Build the store (catalog + fulltext index) via a real parse-only sync, then
  # search. The unaccented query "μηνιν" must find the accented passage μῆνιν —
  # proving query and index share the diacritic fold.
  def test_search_finds_greek_passage_via_unaccented_query
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search μηνιν]) }
      assert_nil status, "a successful search exits 0"
      assert_match(/urn:nabu:test_adapter:one:1 \[grc\]/, out)
      assert_match(/⟪μῆνιν⟫/, out, "the match is highlighted in the STORED (accented) spelling (P39-r3)")
      assert_match(/1 hit\b/, out)
    end
  end

  # The terminal renders the record's ⟪marks⟫: painting in colour, every
  # script's match is the reverse-video highlight and no mark glyph remains.
  def test_a_left_to_right_snippet_highlights_in_reverse_video_when_color_is_on
    with_indexed_corpus do |config|
      out, _err, status = with_env("NABU_COLOR" => "1") { with_config(config) { run_cli(%w[search μηνιν]) } }
      assert_nil status
      assert_match(/\e\[7mμῆνιν\e\[27m/, out, "the match rides between on/off attributes")
      refute_match(/[⟪⟫]/, out, "no mark glyphs remain in a coloured snippet")
    end
  end

  # --betacode: a deliberate input flag (never auto-detected) — the typed
  # Beta Code term is transliterated to Greek before matching, and the
  # decoded form is echoed so the reader sees what was searched.
  def test_search_betacode_flag_transliterates_the_query_before_matching
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search mh=nin --betacode]) }
      assert_nil status
      assert_match(/beta code: mh=nin → μῆνιν/, out, "the decoded term is echoed")
      assert_match(/urn:nabu:test_adapter:one:1 \[grc\]/, out)

      plain, = with_config(config) { run_cli(%w[search mh=nin]) }
      refute_match(/test_adapter:one:1/, plain, "without the flag the Latin letters are searched as typed")
    end
  end

  def test_search_betacode_decodes_the_near_term_too
    with_indexed_corpus do |config|
      out, = with_config(config) { run_cli(%w[search MH=NIN --near a)/eide --betacode]) }
      assert_match(/beta code: MH=NIN → μῆνιν/, out, "case-blind: TLG upper-case input")
      assert_match(%r{beta code: a\)/eide → ἄειδε}, out)
    end
  end

  def test_search_betacode_needs_a_term_to_decode
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[search --betacode --century 2]) }
      refute_nil status
      assert_match(/--betacode decodes a typed Greek term/, err)
    end
  end

  def test_search_zero_hits_says_no_matches_and_succeeds
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search zzzznotfound]) }
      assert_nil status, "zero hits is not a failure"
      assert_match(/no matches/i, out)
      refute_match(/note:/, out, "an ordinary miss carries no script hint — zero-signal silence")
    end
  end

  # -- search --exact (P38-r1): the glyph-literal escape hatch ---------------

  def test_search_exact_matches_the_glyph_literal_form
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search μῆνιν --exact]) }
      assert_nil status, "a successful --exact search exits 0"
      assert_match(/urn:nabu:test_adapter:one:1 \[grc\]/, out)
      assert_match(/glyph-exact; snippet shows the text as stored/, out,
                   "the footer names the glyph-exact mode and the stored-text snippet")
    end
  end

  # P39-r3 Defect 2: the snippet renders the STORED glyph, never the folded
  # skeleton (学 was showing as 學, the fold canonical). Also pins the plain
  # (non-exact) footer wording, which no longer claims folded highlights.
  def test_search_snippet_shows_stored_cjk_glyph_and_footer_wording
    with_config_jpn_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search 学問 --lang jpn]) }
      assert_nil status
      assert_match(/⟪学問⟫/, out, "the snippet shows the stored shinjitai glyphs")
      refute_match(/學/, out, "the traditional fold skeleton is never shown to the user")
      assert_match(/snippet shows the text as stored; matching is fold-aware/, out,
                   "the footer states what is true, not the old diacritic-folded claim")
    end
  end

  # Empty-under-filter honesty (P35): the accented passage is a fold CANDIDATE
  # for the unaccented query, but --exact drops it (no literal μηνιν in μῆνιν);
  # the no-matches message must own that it applied the glyph-literal filter.
  def test_search_exact_empty_result_explains_the_filter
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search μηνιν --exact]) }
      assert_nil status
      assert_match(/no matches/i, out)
      assert_match(/--exact matched glyph-literally/, out, "the empty page names the --exact filter")
    end
  end

  def test_search_exact_does_not_compose_with_lemma
    _out, err, status = run_cli(%w[search --exact --lemma λέγω μηνιν])
    assert_equal 1, status
    assert_match(/--exact.*does not combine/i, err)
  end

  # -- search --word (P40-w): whole-word matching ---------------------------

  def test_search_help_documents_the_word_flag_with_the_hemar_example
    out, _err, _status = run_cli(%w[help search])
    assert_match(/--word/, out, "the whole-word flag is documented")
    assert_match(/ἦμαρ/, out, "the help gives the ἦ/ἦμαρ boundary example")
  end

  # A whole-word hit renders the stored snippet and a footer naming the fold-
  # aware whole-word mode (the corpus stores μῆνιν as its own passage/word).
  def test_search_word_matches_a_whole_word
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search μηνιν --word]) }
      assert_nil status, "a successful --word search exits 0"
      assert_match(/⟪μῆνιν⟫/, out, "the whole word is bracketed in its stored spelling")
      assert_match(/whole-word, fold-aware; snippet shows the text as stored/, out,
                   "the footer names the whole-word, fold-aware, stored-text path")
    end
  end

  # Spaceless CJK/kana have no word boundaries — --word refuses loudly, before
  # any DB work, and points at --exact.
  def test_search_word_refuses_spaceless_cjk
    _out, err, status = run_cli(%w[search 学問 --word])
    assert_equal 1, status, "a refused --word query is an error exit"
    assert_match(/word boundaries are not defined for spaceless CJK text/, err)
    assert_match(/use --exact for glyph-literal matching/, err)
  end

  def test_search_word_does_not_compose_with_near
    _out, err, status = run_cli(%w[search λόγος --near θεός --word])
    assert_equal 1, status
    assert_match(/--word.*composes only with --exact/i, err)
  end

  # Empty-under-filter honesty (P35): a --word miss names the whole-word filter.
  def test_search_word_empty_result_explains_the_filter
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search 한국어 --word]) }
      assert_nil status
      assert_match(/no matches/i, out)
      assert_match(/--word required a whole-word match/, out, "the empty page names the --word filter")
    end
  end

  # -- the no-silent-script-miss hints (P27-2) -------------------------------

  def test_search_glagolitic_zero_hit_prints_the_cross_script_hint
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search ⰲⱏⱄⱅⰰ]) }
      assert_nil status
      assert_match(/no matches/i, out)
      assert_match(/Glagolitic/, out, "the hint names the unregistered script")
      assert_match(/въста or vъsta/, out, "the hint names what to try")
    end
  end

  def test_search_gothic_script_zero_hit_hints_the_romanization
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search 𐌲𐌿𐌸]) }
      assert_nil status
      assert_match(/Gothic corpora are romanized/, out)
      assert_match(/guþ/, out)
    end
  end

  def test_search_zero_hit_in_a_neutralized_script_stays_silent
    # Devanagari and Cyrillic have registered fold neutralizations — a miss
    # there is a real miss, never a script hint.
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search धधधनही]) }
      assert_nil status
      assert_match(/no matches/i, out)
      refute_match(/note:/, out)
    end
  end

  def test_search_bad_license_exits_one
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[search μηνιν --license bogus]) }
      assert_equal 1, status
      assert_match(/unknown license/i, err)
    end
  end

  def test_search_without_index_hints_to_sync_or_rebuild
    with_empty_registry_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[search anything]) }
      assert_equal 1, status
      assert_match(/no index.*sync.*rebuild/i, err)
    end
  end

  # -- search timeline (P15-2) --------------------------------------

  def test_search_from_to_filters_by_date
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --from -300 --to -30]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)  # 113 BCE
      assert_match("urn:nabu:ddbdp:c:1", out)  # 30 BCE
      refute_match("urn:nabu:ddbdp:b:1", out)  # 591 CE, out of window
    end
  end

  def test_search_century_shorthand_scopes_one_century
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --century 6]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:b:1", out) # 6th c. CE
      refute_match("urn:nabu:ddbdp:a:1", out)
    end
  end

  def test_search_place_filters_by_provenance
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --place oxyrhynch%]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out) # Arsinoites
    end
  end

  # P75 C-2: --script cuts by the ~script lect axis / artifact-script axis;
  # it also legalizes a term-less browse (a content-narrowing filter).
  def test_search_script_filters_and_browses
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:a")
      catalog[:document_facets].insert(document_id: doc[:id], facet: "lect", value: "grc~latn")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --script latn]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out)

      out, _err, status = with_config(config) { run_cli(%w[search --script latn]) }
      assert_nil status, "--script is content-narrowing — a term-less browse is legal"
      assert_match("urn:nabu:ddbdp:a:1", out)

      _out, err, status = with_config(config) { run_cli(%w[search στρατηγος --script latin]) }
      assert_equal 1, status
      assert_match(/ISO 15924/, err, "a malformed tag is refused with the expected shape")
    end
  end

  # P75 C-10 (owner-ruled from the live Girsu report): --scan is the
  # filter-first MODE — deterministic corpus-order walk of the filtered
  # set; needs a term and a filter; never composes with another mode.
  def test_search_scan_is_the_filter_first_mode
    with_dated_corpus do |config|
      out, _err, status = with_config(config) do
        run_cli(%w[search στρατηγος --place Arsinoites --scan])
      end
      assert_nil status
      assert_match("urn:nabu:ddbdp:b:1", out)
      refute_match("urn:nabu:ddbdp:a:1", out)
      assert_match(/corpus-order scan of the filtered set/, out, "the mode labels its page")

      again, = with_config(config) { run_cli(%w[search στρατηγος --place Arsinoites --scan]) }
      assert_equal out, again, "deterministic: two runs, one page"

      _out, err, status = with_config(config) { run_cli(%w[search --place Arsinoites --scan]) }
      assert_equal 1, status
      assert_match(/needs a query term/, err)

      _out, err, status = with_config(config) { run_cli(%w[search στρατηγος --scan]) }
      assert_equal 1, status
      assert_match(/give a filter/, err)

      _out, err, status = with_config(config) { run_cli(%w[search στρατηγος --scan --fuzzy]) }
      assert_equal 1, status
      assert_match(/does not compose/, err)
    end
  end

  # --count: the exact total under the filters, one line instead of a page;
  # refused (by name) with the modes it does not total.
  def test_search_count_totals_the_matches_under_the_filters
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --count]) }
      assert_nil status
      assert_match(/^3 passages match \(every match counted under the filters\)$/, out)
      refute_match(/urn:nabu:ddbdp/, out, "a count prints no page")

      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --place Oxyrhynchus --count]) }
      assert_nil status
      assert_match(/^2 passages match/, out)

      out, = with_config(config) { run_cli(%w[search στρατηγος --place Arsinoites --from 1 --to 700 --count]) }
      assert_match(/^1 passage matches/, out)

      _out, err, status = with_config(config) { run_cli(%w[search στρατηγος --count --fuzzy]) }
      assert_equal 1, status
      assert_match(/--count .* does not compose with --fuzzy/, err)

      _out, err, status = with_config(config) { run_cli(%w[search --place Arsinoites --count]) }
      assert_equal 1, status
      assert_match(/--count needs a query term or --lemma/, err)
    end
  end

  # P75 C-9 (owner ruling): --within LAT,LON,KM cuts by the coordinates lane and
  # legalizes a term-less browse; a malformed spec is refused with the shape.
  def test_search_within_filters_by_radius
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:a")
      catalog[:document_axes].where(document_id: doc[:id])
                             .update(place_lat: 59.62, place_lon: 17.72)
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --within 59.86,17.64,50]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out, "coordinate-less documents fall out")

      out, _err, status = with_config(config) { run_cli(%w[search --within 59.86,17.64,50]) }
      assert_nil status, "--within is content-narrowing — a term-less browse is legal"
      assert_match("within: 59.86,17.64,50", out, "the footer names the filter")

      _out, err, status = with_config(config) { run_cli(%w[search στρατηγος --within oslo]) }
      assert_equal 1, status
      assert_match(/LAT,LON,KM/, err)
    end
  end

  # P75 C-4: search --sign expands a cuneiform sign's OSL reading values
  # into an FTS OR — the inverse of `nabu signs` — and the sign card
  # advertises the follow-up.
  def test_search_by_sign_expands_reading_values
    with_sign_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --sign AK]) }
      assert_nil status
      assert_match(/sign: 𒀝  AK — \d+ reading values: a₅ ag/, out, "the header names the expansion")
      assert_match("urn:c:a:1", out, "an `ag` text answers for the sign")
      refute_match("urn:c:b:1", out)

      out, _err, status = with_config(config) { run_cli(%w[search --sign 𒀝]) }
      assert_nil status, "the glyph form resolves too"
      assert_match("urn:c:a:1", out)

      _out, err, status = with_config(config) { run_cli(%w[search lugal --sign AK]) }
      assert_equal 1, status
      assert_match(/--sign is itself the query/, err)

      _out, err, status = with_config(config) { run_cli(%w[search --sign nosuchsign]) }
      assert_equal 1, status
      assert_match(/no OSL sign resolves/, err)

      out, _err, status = with_config(config) { run_cli(%w[char AK]) }
      assert_nil status
      assert_match("search: nabu search --sign '𒀝'", out, "the card advertises the inverse")
    end
  end

  # The OSL 00etc concordance block on the cuneiform sign card: read from
  # the precompiled sign_concordances rows, rendered beside the @list
  # concordances; a sign no asset joins prints no block at all.
  def test_char_card_renders_the_osl_concordance_block
    with_sign_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[char AK]) }
      assert_nil status
      assert_match(/^concordances \(OSL 00etc\): Labat 097  ·  AKS 70  ·  PGSL 045$/, out)
      assert_match(/^  more lists \(Wikidata\): ABZ 97  ·  ABZL 052  ·  ELLES 053/, out)
      assert_match(/^  MZL↔KWU: 127↔073$/, out)
      assert_match(/^  eBL name: AK$/, out)
      assert_match(/^  Wikidata: Q87555054$/, out)
      assert_match(/^  value maps: short forms ak→a₅, ag→a₅$/, out)
      assert_operator out.index("sign lists:"), :<, out.index("concordances (OSL 00etc)"),
                      "the block rides beside the @list line"

      out, _err, status = with_config(config) { run_cli(%w[char MIN]) }
      assert_nil status
      assert_match(/^  MZL↔KWU: 825↔\(KWU unnumbered\)$/, out)

      out, _err, status = with_config(config) { run_cli(["char", "|A×AN|"]) }
      assert_nil status
      refute_match(/concordances/, out, "no joined row → no block, never an empty frame")

      out, _err, status = with_config(config) { run_cli(%w[char AK --json]) }
      assert_nil status
      assert_equal ["097"], JSON.parse(out).dig("card", "concordances", "lists", "Labat")
    end
  end

  # P75 C-1: a namespaced --place is the identity lane — the ref matches in
  # any spelling, and the note names the lane on the page.
  def test_search_place_mint_filters_by_identity_and_notes_the_lane
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:a")
      catalog[:document_axes].where(document_id: doc[:id])
                             .update(place_ref: "https://www.trismegistos.org/place/2810")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --place tm:2810]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out)
      assert_match("note: place: tm:2810 (identity refs)", out)
    end
  end

  def test_search_year_zero_is_rejected
    _out, err, status = run_cli(%w[search foo --from 0])
    assert_equal 1, status
    assert_match(/no year 0/i, err)
  end

  def test_search_from_after_to_is_rejected
    _out, err, status = run_cli(%w[search foo --from -30 --to -300])
    assert_equal 1, status
    assert_match(/--from -30 is after --to -300/, err)
  end

  # -- search --date-basis (P122-1) -----------------------------------------

  # The dated corpus with doc c's row re-classed as author-era composition
  # dating: a and b keep the NULL (artifact) class.
  def with_classed_corpus
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc_id = catalog[:documents].where(urn: "urn:nabu:ddbdp:c").get(:id)
      catalog[:document_axes].where(document_id: doc_id).update(date_class: "composition")
      catalog.disconnect
      yield config
    end
  end

  def test_search_date_basis_keeps_the_named_class
    with_classed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --date-basis composition]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:c:1", out)
      refute_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out)
    end
  end

  def test_search_date_basis_takes_a_comma_list_and_composes_with_the_window
    with_classed_corpus do |config|
      out, _err, status = with_config(config) do
        run_cli(%w[search στρατηγος --date-basis artifact,composition --from -300 --to -30])
      end
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      assert_match("urn:nabu:ddbdp:c:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out)
    end
  end

  def test_search_date_basis_alone_is_a_legal_browse
    with_classed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --date-basis artifact]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      assert_match("urn:nabu:ddbdp:b:1", out)
      refute_match("urn:nabu:ddbdp:c:1", out)
    end
  end

  def test_search_unknown_date_basis_exits_one_naming_the_known_set
    _out, err, status = run_cli(%w[search foo --date-basis bogus])
    assert_equal 1, status
    assert_match(/unknown date basis "bogus"/, err)
    assert_match(/artifact, attributed, composition, edition/, err)
  end

  # -- search facets (P17-2, document_facets) -------------------------------

  def test_search_type_filters_by_genre_facet_and_names_the_filter
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --type epitaph]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out) # votive
      refute_match("urn:nabu:ddbdp:c:1", out) # unfaceted — honest absence
      assert_match(/facets: genre=epitaph/, out, "the active facet filter is named in the footer")
    end
  end

  def test_search_type_matches_the_raw_code_certainty_included
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --type titsep?]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out)
    end
  end

  def test_search_province_composes_with_century
    with_dated_corpus do |config|
      out, _err, status = with_config(config) do
        run_cli(["search", "στρατηγος", "--province", "pannonia%", "--century", "-2"])
      end
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out) # 113 BCE, Pannonia inferior
      refute_match("urn:nabu:ddbdp:b:1", out)

      out2, _err2, = with_config(config) do
        run_cli(["search", "στρατηγος", "--province", "pannonia%", "--century", "6"])
      end
      assert_match(/no matches/i, out2, "right province, wrong century")
    end
  end

  def test_search_fuzzy_composes_with_facet_filters
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --fuzzy ρατηγ --type votive%]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:b:1", out)
      refute_match("urn:nabu:ddbdp:a:1", out)
      assert_match(/facets: genre=votive%/, out)
    end
  end

  # --facet NAME=PATTERN: the generic facet filter — any facet name, at
  # either grain (document facet rows or passage facet pairs).
  def tag_dated_passage(config, urn, facet, value)
    catalog = Nabu::Store.connect(config.catalog_path)
    passage = catalog[:passages].where(urn: urn).first
    source_id = catalog[:documents].where(id: passage[:document_id]).get(:source_id)
    value_id = catalog[:passage_facet_values].insert(source_id: source_id, facet: facet, value: value)
    catalog[:passage_facets].insert(value_id: value_id, passage_id: passage[:id])
  ensure
    catalog&.disconnect
  end

  def test_search_facet_filters_by_a_passage_facet_and_names_it
    with_dated_corpus do |config|
      tag_dated_passage(config, "urn:nabu:ddbdp:c:1", "subject", "인물(人物)")
      out, _err, status = with_config(config) { run_cli(%w[search στρατηγος --facet subject=인물%]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:c:1", out)
      refute_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out)
      assert_match(/facets: subject=인물%/, out)
    end
  end

  def test_search_facet_reaches_document_facets_and_repeats
    with_dated_corpus do |config|
      out, _err, status = with_config(config) do
        run_cli(%w[search στρατηγος --facet province=pannonia% --facet genre=epitaph])
      end
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out)
      refute_match("urn:nabu:ddbdp:c:1", out)
    end
  end

  def test_search_facet_alone_is_a_legal_browse
    with_dated_corpus do |config|
      tag_dated_passage(config, "urn:nabu:ddbdp:b:1", "subject", "인물(人物)")
      out, _err, status = with_config(config) { run_cli(%w[search --facet subject=인물(人物)]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:b:1", out)
      refute_match("urn:nabu:ddbdp:a:1", out)
    end
  end

  def test_search_malformed_facet_exits_one
    _out, err, status = run_cli(%w[search foo --facet subject])
    assert_equal 1, status
    assert_match(/--facet takes NAME=PATTERN/, err)
  end

  def test_search_facets_against_a_pre_facet_catalog_hint_to_rebuild
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      catalog.drop_table?(:document_facets)
      catalog.disconnect
      _out, err, status = with_config(config) { run_cli(%w[search στρατηγος --type epitaph]) }
      assert_equal 1, status
      assert_match(/no facet table.*rebuild/i, err)
    end
  end

  # -- search --loans (P34-2, the P17-1 promise: the facet reads the stored
  # per-passage loan-code counts, no reparse) --------------------------------

  def test_search_loans_filters_and_names_the_filter
    with_loans_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search ⲡⲛⲟⲩⲧⲉ --loans grc]) }
      assert_nil status
      assert_match("urn:nabu:cs:a:1", out)
      assert_match("urn:nabu:cs:a:2", out)
      refute_match("urn:nabu:cs:b:1", out) # hbo/Akkadian loans only
      refute_match("urn:nabu:cs:c:1", out) # loan-free — honest absence
      assert_match(/loans: grc/, out, "the active loans filter is named in the footer")
    end
  end

  def test_search_loans_composes_with_fuzzy_and_lang
    with_loans_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --fuzzy ⲛⲟⲩⲧ --loans hbo]) }
      assert_nil status
      assert_match("urn:nabu:cs:b:1", out)
      refute_match("urn:nabu:cs:a:1", out)
      assert_match(/loans: hbo/, out)

      out2, _err2, status2 = with_config(config) { run_cli(%w[search ⲡⲛⲟⲩⲧⲉ --loans grc --lang eng]) }
      assert_nil status2
      assert_match(/no matches/i, out2, "the loans corpus is Coptic — --lang eng empties it honestly")
    end
  end

  def test_search_loans_verbatim_code_matches_case_insensitively
    with_loans_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search ⲡⲛⲟⲩⲧⲉ --loans akkadian]) }
      assert_nil status
      assert_match("urn:nabu:cs:b:1", out, "the verbatim upstream code (Akkadian) matches case-folded")
    end
  end

  # -- term-less filtered browse (P42-6) -------------------------------------
  # The legality rule: a term-less `search` is legal iff a CONTENT-NARROWING
  # filter is present (date window, --place, a genre facet, or --loans). The
  # shelf-selectors (--lang/--license/--source/--axis) are NOT sufficient
  # alone. Legal browses list the corpus in corpus order with the browse footer.

  def test_browse_by_date_window_lists_the_corpus_in_corpus_order
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --from -300 --to 100]) }
      assert_nil status, "a term-less browse under a date window succeeds"
      assert_match("urn:nabu:ddbdp:a:1", out) # 113 BCE, in window
      assert_match("urn:nabu:ddbdp:c:1", out) # 30 BCE, in window
      refute_match("urn:nabu:ddbdp:b:1", out) # 591 CE, out of window
      assert_match(/filtered browse — corpus order, no ranking/, out, "the footer names the mode")
      assert_match(/dates: -300\.\.100/, out, "the footer names the active date window")
    end
  end

  def test_browse_by_century_alone_is_legal
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --century 6]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:b:1", out) # 6th c. CE
      refute_match("urn:nabu:ddbdp:a:1", out)
      assert_match(/filtered browse/, out)
    end
  end

  def test_browse_by_place_alone_is_legal_and_names_the_place
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --place oxyrhynch%]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out) # Arsinoites
      assert_match(/place: oxyrhynch%/, out, "the footer names the active place filter")
    end
  end

  def test_browse_by_genre_facet_alone_is_legal
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --type epitaph]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out)
      refute_match("urn:nabu:ddbdp:b:1", out) # votive
      assert_match(/facets: genre=epitaph/, out, "the browse footer still names the facet")
      assert_match(/filtered browse/, out)
    end
  end

  # A term-less --loans browse reads every passage's stored annotations: no
  # precompiled loans index serves it, and across the whole library that
  # walk ran past two minutes without a line (2026-12-21). It is served on
  # one shelf (--source), and refused — fast, with the reason and the forms
  # that answer — without one.
  def test_browse_by_loans_with_a_source_lists_the_shelf
    with_loans_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --loans grc --source cs]) }
      assert_nil status
      assert_match("urn:nabu:cs:a:1", out)
      refute_match("urn:nabu:cs:b:1", out) # hbo/Akkadian only
      assert_match(/loans: grc/, out)
      assert_match(/filtered browse/, out)
    end
  end

  def test_browse_by_loans_without_a_source_is_refused_with_the_forms_that_answer
    with_loans_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[search --loans grc --limit 3]) }
      assert_equal 1, status
      assert_match(/no precompiled loans index/, err, "the reason")
      assert_match(/search --loans grc --source SOURCE/, err, "the scoped browse that answers")
      assert_match(/nabu list SOURCE --loans grc/, err, "the per-source census that answers")
      assert_match(/a query term composes with --loans/i, err, "an anchored search still composes")

      _out, err, status = with_config(config) { run_cli(%w[search --loans grc --century 3]) }
      assert_equal 1, status, "another content filter does not bound the walk either"
      assert_match(/no precompiled loans index/, err)
      assert_match(/the next `nabu rebuild` builds it/, err, "the refusal says what lifts it")
    end
  end

  # Once the loans posting is built (Store::LoanIndex — a rebuild stage),
  # the library-wide browse reads it: the scenario's `search --loans grc
  # --limit 3` answers instead of refusing.
  def test_browse_by_loans_without_a_source_reads_the_built_posting
    with_loans_corpus do |config|
      post_loans(config)
      out, err, status = with_config(config) { run_cli(%w[search --loans grc --limit 3]) }
      assert_nil status, err
      assert_match("urn:nabu:cs:a:1", out)
      assert_match("urn:nabu:cs:a:2", out)
      refute_match("urn:nabu:cs:b:1", out) # hbo/Akkadian only
      refute_match(/needs --source/, out + err)
      assert_match(/loans: grc/, out)
      assert_match(/filtered browse/, out)

      out, _err, status = with_config(config) { run_cli(%w[search --loans akkadian]) }
      assert_nil status
      assert_match("urn:nabu:cs:b:1", out, "verbatim codes match case-folded off the posting too")
    end
  end

  def test_browse_composes_a_shelf_selector_with_a_content_filter
    with_dated_corpus do |config|
      # --source (a shelf selector) is legal BECAUSE --century is present.
      out, _err, status = with_config(config) { run_cli(%w[search --century -2 --source p]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:a:1", out) # 113 BCE
      assert_match(/filtered browse/, out)
    end
  end

  def test_browse_honors_the_limit
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --from -300 --to 700 --limit 1]) }
      assert_nil status
      assert_match(/^1 hit /, out, "--limit caps the browse page")
    end
  end

  # -- the legality refusals: a shelf-selector alone is NOT a browse ----------

  def test_bare_search_still_refuses_with_the_extended_message
    _out, err, status = run_cli(%w[search])
    assert_equal 1, status
    assert_match(/give a query/, err)
    assert_match(/content-narrowing filter/, err, "the refusal now says what WOULD make a browse legal")
    assert_match(%r{--from/--to/--century}, err)
    assert_match(/cannot stand alone/, err)
  end

  def test_lang_alone_is_refused_as_a_shelf_dump
    _out, err, status = run_cli(%w[search --lang grc])
    assert_equal 1, status
    assert_match(/dump the shelf, not browse it/, err, "--lang selects a whole shelf — not a content filter")
  end

  def test_license_alone_is_refused_as_a_shelf_dump
    _out, err, status = run_cli(%w[search --license open])
    assert_equal 1, status
    assert_match(/cannot stand alone/, err)
  end

  def test_source_alone_is_refused_as_a_shelf_dump
    _out, err, status = run_cli(%w[search --source p])
    assert_equal 1, status
    assert_match(/cannot stand alone/, err)
  end

  def test_axis_alone_is_refused_as_a_shelf_dump
    _out, err, status = run_cli(%w[search --axis epigraphy])
    assert_equal 1, status
    assert_match(/cannot stand alone/, err)
  end

  # -- search --meter (P45-5): the meter facet over the P44-6/7 enrichments --

  def test_search_meter_filters_hits_and_names_its_source
    with_meter_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search arma --meter H]) }
      assert_nil status
      assert_match("urn:nabu:vg:a:1", out, "the scanned hexameter line survives the filter")
      refute_match("urn:nabu:vg:b:1", out, "the unscanned passage is filtered out")
      assert_match(/note: meter: pedecerto enrichments/, out,
                   "an active meter filter names its source layer")
    end
  end

  def test_search_meter_pattern_composes
    with_meter_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search arma --meter h --meter-pattern dsds]) }
      assert_nil status, "codes and patterns match case-insensitively"
      assert_match("urn:nabu:vg:a:1", out)
    end
  end

  def test_browse_by_meter_alone_is_legal
    with_meter_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --meter H]) }
      assert_nil status, "the meter facet narrows content — a legal term-less browse"
      assert_match("urn:nabu:vg:a:1", out)
      refute_match("urn:nabu:vg:b:1", out)
      assert_match(/filtered browse/, out)
      assert_match(/meter: H/, out, "the browse footer names the active meter filter")
    end
  end

  def test_search_meter_with_no_meter_data_explains_itself
    with_meter_corpus(scanned: false) do |config|
      out, _err, status = with_config(config) { run_cli(%w[search arma --meter H]) }
      assert_nil status
      assert_match(/no matches/, out)
      assert_match(/holds no meter enrichments/, out, "an empty meter layer explains itself")
      assert_match(%r{pedecerto/hypotactic syncs}, out, "the note names the producing syncs")
    end
  end

  def test_search_meter_refuses_lemma_near_and_fuzzy
    _out, err, status = run_cli(%w[search --lemma arma --meter H])
    assert_equal 1, status
    assert_match(/--meter/, err, "the lemma path does not carry the meter filter — refused, not ignored")

    _out2, err2, status2 = run_cli(%w[search --fuzzy arma --meter H])
    assert_equal 1, status2
    assert_match(/--meter/, err2)
  end

  # -- P57-4: search --lect ------------------------------------------------------

  def test_search_lect_filters_hits_to_the_resolved_lect
    with_lect_search_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search arma --lect lat]) }
      assert_nil status
      assert_match("urn:nabu:test:lamed:1", out, "la-med resolves under the lat anchor")
    end
  end

  def test_browse_by_lect_alone_is_legal
    with_lect_search_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lect lat]) }
      assert_nil status, "the lect filter narrows content — a legal term-less browse"
      assert_match("urn:nabu:test:lamed:1", out)
      refute_match("urn:nabu:test:grc:1", out, "grc resolves under a different anchor")
      assert_match(/filtered browse/, out)
    end
  end

  def test_search_lect_without_nabu_lects_synced_errors_naming_the_module
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[search μηνιν --lect lat]) }
      assert_equal 1, status
      assert_match(/nabu-lects module not synced/, err)
    end
  end

  # --lect composes with --lemma and --near (the lemma lane reads the same
  # CatalogJoin conjunct); the fuzzy lane still does not carry it.
  def test_search_lect_refuses_fuzzy
    _out, err, status = run_cli(%w[search --fuzzy arma --lect lat])
    assert_equal 1, status
    assert_match(/--lect/, err)
  end

  def test_term_less_browse_refuses_exact_and_word
    _out, err, status = run_cli(%w[search --century 2 --exact])
    assert_equal 1, status
    assert_match(/cannot run a term-less browse/, err, "--exact needs a query term")

    _out2, err2, status2 = run_cli(%w[search --century 2 --word])
    assert_equal 1, status2
    assert_match(/cannot run a term-less browse/, err2)
  end

  # -- search --charset (P72-1, the graded-reading lane) ---------------------

  def test_charset_refuses_word_grain_combos_and_lone_max_foreign
    _out, err, status = run_cli(%w[search --charset 子曰 --lemma dico])
    assert_equal 1, status
    assert_match(/coverage filter/, err)

    _out2, err2, status2 = run_cli(%w[search q --max-foreign 2])
    assert_equal 1, status2
    assert_match(/only accompanies --charset/, err2)
  end

  # --signset alone is the whole query: it was refused as a composition
  # even with no other option (the absent term reads as an empty string).
  def test_signset_alone_reaches_its_lane_and_a_term_beside_it_is_refused
    _out, err, = run_cli(["search", "--signset", "AN,LUGAL"])
    refute_match(/composes with/, err, "a lone --signset is not a composition")

    _out2, err2, status2 = run_cli(["search", "lugal", "--signset", "AN,LUGAL"])
    assert_equal 1, status2
    assert_match(/composes with/, err2, "a text term beside it still is")
  end

  # -- search --fuzzy (P16-4) ------------------------------------------------

  # The papyrologist's fragment, brackets and all: an infix hit on the
  # documentary shelf, folded snippet with the fragment bracketed, and the
  # honest scope footer.
  def test_search_fuzzy_matches_bracketed_fragment_and_names_its_scope
    with_fuzzy_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["search", "--fuzzy", "]μηνιν αει["]) }
      assert_nil status, "a successful fuzzy search exits 0"
      assert_match(/urn:nabu:pap:a:1 \[grc\]/, out)
      assert_match(/⟪μηνιν αει⟫/, out, "the fragment is bracketed in the folded snippet")
      assert_match(/1 hit .*fuzzy substring/, out)
      assert_match(/fuzzy index covers: pap/, out, "every fuzzy render names the indexed scope")
      refute_match(/urn:nabu:lit/, out, "the literary shelf is not trigram-indexed")
    end
  end

  def test_search_fuzzy_mid_word_fragment_hits
    with_fuzzy_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --fuzzy ηληιαδ]) }
      assert_nil status
      assert_match(/urn:nabu:pap:a:1/, out, "mid-word matching is the point: ηληιαδ inside Πηληϊάδεω")
    end
  end

  # --long lifts the snippet window (house rule): the full folded passage.
  def test_search_fuzzy_long_prints_the_full_folded_passage
    with_fuzzy_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --fuzzy ηληιαδ --long]) }
      assert_nil status
      assert_match(/μηνιν αειδε θεα π⟪ηληιαδ⟫εω αχιληοσ/, out, "--long shows the whole folded line")
    end
  end

  # A fragment living only on a non-indexed (literary) shelf: honest empty
  # result PLUS the one-line hint naming what is indexed.
  def test_search_fuzzy_literary_only_fragment_misses_with_scope_hint
    with_fuzzy_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --fuzzy ολομπι]) }
      assert_nil status
      assert_match(/no matches/i, out)
      assert_match(/fuzzy index covers: pap/, out, "the miss explains itself — the scope line names the shelves")
    end
  end

  # Suffix/infix patterns (Query::Pattern): word search refuses them in
  # plain words naming what works — no DB work, so no corpus needed — and
  # never rewrites *λογια into the whole word λογια.
  def test_search_suffix_pattern_is_refused_in_plain_words
    [%w[search *λογία --lang grc], %w[search *λογ* --count], %w[search λ?γος --scan],
     %w[search θεός --near *λογία]].each do |argv|
      _out, err, status = run_cli(argv)
      assert_equal 1, status, "#{argv.join(' ')} must refuse"
      assert_match(/search: ".+" is a/, err)
      assert_match(/trailing \*/, err, "the refusal names what word search supports")
    end
  end

  def test_search_fuzzy_suffix_pattern_anchors_and_says_so
    with_fuzzy_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --fuzzy *ηληιαδεω]) }
      assert_nil status
      assert_match(/urn:nabu:pap:a:1/, out, "Πηληϊάδεω ends in ηληιαδεω")
      assert_match(/^pattern "\*ηληιαδεω": the fragment "ηληιαδεω" at the end of a word$/, out)

      out2, _err2, status2 = with_config(config) { run_cli(%w[search --fuzzy *ηληιαδ]) }
      assert_nil status2
      assert_match(/no matches/, out2, "ηληιαδ is inside the word, not at its end")
      assert_match(/at the end of a word/, out2, "an empty page still says how the pattern was read")

      _out3, err3, status3 = with_config(config) { run_cli(%w[search --fuzzy λ?γος]) }
      assert_equal 1, status3
      assert_match(/single-character wildcard/, err3)
    end
  end

  def test_search_fuzzy_short_fragment_gets_the_trigram_floor_message
    with_fuzzy_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[search --fuzzy αε]) }
      assert_equal 1, status
      assert_match(/at least 3 characters/, err)
      assert_match(/trigram floor/, err)
    end
  end

  def test_search_fuzzy_composes_with_date_filters
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --fuzzy ρατηγ --century 6]) }
      assert_nil status
      assert_match("urn:nabu:ddbdp:b:1", out) # 6th c. CE
      refute_match("urn:nabu:ddbdp:a:1", out) # 113 BCE, out of window
    end
  end

  # -- nabu index doctor (P112-3) --------------------------------------

  def test_index_doctor_reports_gauges_and_freshness
    with_fuzzy_corpus do |config|
      # A refresh mints a freshness stamp for the doctor to report.
      catalog = Nabu::Store.connect(config.catalog_path)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.refresh_source!(catalog: catalog, fulltext: fulltext, slug: "pap",
                                           fuzzy_slugs: ["pap"])
      fulltext.disconnect
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[index doctor]) }

      assert_nil status
      assert_match(/passages_fts: \d+ segments/, out)
      assert_match(/hard cap 2000/, out)
      assert_match(/pap: 1 rows @ .* · fresh/, out)
      assert_match(/^  meaning: 0 sources · 0 dictionaries · 0 entries in the built scope$/, out)
    end
  end

  def test_index_doctor_reports_the_meaning_lane_absent_and_a_dictionary_source_outside_it
    with_fuzzy_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      source = catalog[:sources].insert(slug: "lexicon", name: "L", adapter_class: "X", license_class: "open")
      catalog[:dictionaries].insert(source_id: source, slug: "lexicon", title: "L", language: "grc")
      fulltext.disconnect

      out, = with_config(config) { run_cli(%w[index doctor]) }
      assert_match(/^  meaning: 0 sources .*\n  ⚠ meaning: 1 dictionary source\(s\) not in the built scope \(lexicon\)/,
                   out)

      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      fulltext.drop_table(Nabu::Store::MeaningIndex::TABLE)
      fulltext.disconnect
      catalog.disconnect
      out, = with_config(config) { run_cli(%w[index doctor]) }
      assert_match(/^  meaning: absent — define --meaning needs --lang until it is built/, out)
    end
  end

  def test_index_doctor_consolidate_runs_the_merge_loop
    with_fuzzy_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[index doctor --consolidate]) }

      assert_nil status
      assert_match(/consolidated: \d+ merge chunks, WAL truncated/, out)
    end
  end

  # The freshness verdict compares each stamp with RECORDED state — the
  # write-time live-passage count (source_aggregates) and the index-only
  # newest live passage id — instead of counting every passage of every
  # stamped source (75 s of the doctor's 57-118 s on the live library);
  # a catalog without the aggregates still counts live.
  def test_index_doctor_reads_slice_freshness_from_recorded_state
    with_fuzzy_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.refresh_source!(catalog: catalog, fulltext: fulltext, slug: "pap",
                                           fuzzy_slugs: ["pap"])
      fulltext.disconnect
      Nabu::Store::SourceStats.derive!(catalog, note: "test seed")
      source_id = catalog[:sources].where(slug: "pap").get(:id)
      assert_equal 1, catalog[:source_aggregates].where(source_id: source_id).update(passages_count: 99)
      catalog.disconnect

      out, = with_config(config) { run_cli(%w[index doctor]) }
      assert_match(/pap: 1 rows @ .*STALE \(catalog holds 99\)/, out, "the recorded count, not a recount")

      catalog = Nabu::Store.connect(config.catalog_path)
      catalog.drop_table(:source_aggregates)
      catalog.disconnect
      out, = with_config(config) { run_cli(%w[index doctor]) }
      assert_match(/pap: 1 rows @ .* · fresh/, out, "without the aggregates the doctor counts live")
    end
  end

  # -- nabu index refresh (P168) + the deferred-source doctor lines ----------
  # index_policy: deferred sources (paced-crawl citizens) skip the index at
  # sync time; `index refresh <slug>` runs the slice refresh explicitly.

  # A passages-grain stand-in the registry can resolve for "pap" — the
  # refresh reads only the adapter's content kind (never fetches/parses).
  class IndexRefreshAdapter < Nabu::Adapter
    MANIFEST = Nabu::SourceManifest.new(
      id: "pap", name: "Papyri", license: "CC0 1.0", license_class: "open",
      upstream_url: "https://example.invalid/pap", parser_family: "plaintext"
    )
    def self.manifest = MANIFEST
  end

  # with_fuzzy_corpus, with "pap" registered as a deferred source and a
  # second pap passage landed in the catalog after the index was built
  # (the deferred wave's state: the slice is behind).
  def with_deferred_wave
    with_fuzzy_corpus do |config|
      File.write(config.sources_path, <<~YAML)
        pap:
          adapter: CLITest::IndexRefreshAdapter
          index_policy: deferred
      YAML
      catalog = Nabu::Store.connect(config.catalog_path)
      pap = catalog[:sources].where(slug: "pap").get(:id)
      seed_fuzzy_passage(catalog, pap, "urn:nabu:pap:b", "ἄνδρα μοι ἔννεπε μοῦσα")
      catalog.disconnect
      yield config
    end
  end

  def test_index_refresh_runs_the_slice_refresh_and_reports_the_live_count
    with_deferred_wave do |config|
      out, err, status = with_config(config) { run_cli(%w[index refresh pap]) }

      assert_nil status, err
      assert_match(/index refresh: pap — indexed 2 passages/, out)
      assert_match(/index slice: pap \(fts \+ lemma rows\)/, err, "the sync path's stage announcements ride along")
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      begin
        assert_equal 3, fulltext[:passages_fts].count, "pap's two rows + lit's untouched one"
      ensure
        fulltext.disconnect
      end
      card = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir)).all.first
      assert_equal ["index", "pap", "finished", 0, Process.pid],
                   [card.kind, card.scope, card.state, card.exit_status, card.pid], "the refresh writes its run card"
      assert_match(/\Aindex refresh: pap — indexed 2 passages/, card.result)
    end
  end

  # A live load card (a catalog writer) queues an index refresh on the
  # write window — admitted, never refused (the detached load's own
  # deferred refresh runs beside its card).
  def test_index_refresh_is_admitted_beside_a_live_load_card
    with_deferred_wave do |config|
      cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir))
      load = cards.start!(kind: "load", scope: "pap", pid: Process.pid, started_by: "owner")
      out, err, status = with_config(config) { run_cli(%w[index refresh pap]) }

      assert_nil status, err
      assert_match(/index refresh: pap — indexed 2 passages/, out)
      assert_equal "running", cards.find(load).state
    end
  end

  # The wave: several deferred sources refreshed in ONE command — one
  # preflight, one supervised writer, and (over budget) one shadow pass
  # (Store::Indexer.refresh_sources!). Here both pap and lit have a
  # landed-but-unindexed passage.
  def with_two_source_wave
    with_deferred_wave do |config|
      File.write(config.sources_path, <<~YAML)
        pap:
          adapter: CLITest::IndexRefreshAdapter
          index_policy: deferred
        lit:
          adapter: CLITest::IndexRefreshAdapter
          index_policy: deferred
      YAML
      catalog = Nabu::Store.connect(config.catalog_path)
      lit = catalog[:sources].where(slug: "lit").get(:id)
      seed_fuzzy_passage(catalog, lit, "urn:nabu:lit:b", "ἄνδρα πολύτροπον")
      catalog.disconnect
      yield config
    end
  end

  def test_index_refresh_takes_several_slugs_as_one_wave
    with_two_source_wave do |config|
      out, err, status = with_config(config) { run_cli(%w[index refresh pap lit --deadline 30]) }

      assert_nil status, err
      assert_match(/index refresh: pap — indexed 2 passages/, out)
      assert_match(/index refresh: lit — indexed 2 passages/, out)
      assert_match(/index refresh: wave of 2 sources \(pap, lit\) — indexed 4 passages/, out)
      assert_equal 1, err.scan("index watcher: armed").size, "one supervised writer for the whole wave"
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      begin
        assert_equal 4, fulltext[:passages_fts].count, "both members' new rows landed"
      ensure
        fulltext.disconnect
      end
    end
  end

  def test_an_index_refresh_wave_validates_every_slug_before_any_write
    with_two_source_wave do |config|
      before = File.mtime(config.fulltext_path)
      _out, err, status = with_config(config) { run_cli(%w[index refresh pap nope]) }

      assert_equal 1, status
      assert_match(/index refresh: unknown source "nope" — known sources: pap, lit/, err)
      assert_equal before, File.mtime(config.fulltext_path), "the refused wave never opened the index"
    end
  end

  def test_an_index_refresh_wave_preflights_every_member
    with_two_source_wave do |config|
      plant_long_index_history(config, slug: "lit")
      _out, err, status = with_config(config) { run_cli(%w[index refresh pap lit]) }

      assert_equal 1, status
      assert_match(/index preflight: lit — predicted inline index work ~40m/, err)
      # The rated append pace is any scope's (a row costs what a row
      # costs), so both members price at it; the first refusal stops the wave.
      assert_match(/predicted inline index work \(~40m00s\) exceeds the 15m00s inline budget/, err,
                   "the wave refuses before any write")
    end
  end

  # Index writers supervise themselves (Nabu::IndexWatcher): the refresh
  # runs under a forked watcher, armed by --deadline here — the flag named
  # as the wall clock's basis, the stall kill beside it — and the
  # heartbeat file it feeds is gone when the command ends.
  def test_index_refresh_runs_under_the_index_watcher
    with_deferred_wave do |config|
      _out, err, status = with_config(config) { run_cli(%w[index refresh pap --deadline 30]) }

      assert_nil status, err
      assert_match(/index watcher: armed — kills the writer at 30m00s wall clock \(--deadline\), or after 30m00s/, err)
      assert_match(/with NO progress/, err)
      assert_empty Dir.glob(File.join(config.db_dir, ".index-writer-*.heartbeat")), "the heartbeat is cleaned up"
    end
  end

  # The refresh works the catalog-vs-sidecar diff (the deferred wave's one
  # new row appends); --whole-slice rewrites the slice as before.
  def test_index_refresh_diffs_and_whole_slice_rewrites
    with_deferred_wave do |config|
      _out, err, status = with_config(config) { run_cli(%w[index refresh pap --deadline 30]) }
      assert_nil status, err
      assert_match(%r{index diff \(catalog vs the row-sha sidecar\): pap — 1 changed / 0 removed rows}, err)
      assert_match(/fts write path: pap — append \(1 written, 0 deleted/, err)

      _out, err, status = with_config(config) { run_cli(%w[index refresh pap --whole-slice --deadline 30]) }
      assert_nil status, err
      refute_match(/index diff/, err)
      assert_match(/fts write path: pap — rewrite \(2 written, 2 deleted/, err)
    end
  end

  # --document re-derives the named documents' rows in every lane (an
  # exact delta over their passages), whatever the sidecar says: the
  # repair for a lane written before it learned a change the main index
  # already holds. One source only, never with --whole-slice.
  def test_index_refresh_re_derives_named_documents
    with_deferred_wave do |config|
      out, err, status = with_config(config) do
        run_cli(%w[index refresh pap --document urn:nabu:pap:a --deadline 30])
      end
      assert_nil status, err
      assert_match(%r{index delta: pap — 1 changed / 0 removed rows}, err)
      assert_match(/fts write path: pap — rewrite \(1 written, 1 deleted/, err)
      assert_match(/index refresh: pap — indexed 2 passages/, out)

      _out, err, status = with_config(config) { run_cli(%w[index refresh pap --document urn:nabu:lit:a]) }
      assert_equal 1, status
      assert_match(/index refresh: urn:nabu:lit:a is not a document of this source/, err)

      _out, err, status = with_config(config) { run_cli(%w[index refresh pap lit --document urn:nabu:pap:a]) }
      assert_equal 1, status
      assert_match(/--document names the documents of ONE source/, err)

      _out, err, status = with_config(config) do
        run_cli(%w[index refresh pap --whole-slice --document urn:nabu:pap:a])
      end
      assert_equal 1, status
      assert_match(/--document and --whole-slice/, err)
    end
  end

  def test_index_refresh_refuses_an_unknown_slug_naming_the_valid_set
    with_deferred_wave do |config|
      _out, err, status = with_config(config) { run_cli(%w[index refresh nope]) }

      assert_equal 1, status
      assert_match(/index refresh: unknown source "nope" — known sources: pap/, err)
    end
  end

  # The preflight gate (the proportionality law, tool side): the stage plan
  # with ledger times prints BEFORE the db is touched, and a predicted
  # inline run past the budget refuses unless --accept-long. A sync (its
  # load not yet parsed) plans the slice stage's last run; an `index
  # refresh` prices its write unit by the rows it will write — here a
  # rated append pace of 40 minutes a row, over the one row the deferred
  # wave added.
  def plant_long_index_history(config, slug: "pap")
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: slug, stage: "index_slice", seconds: 40 * 60)
    Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: slug, stage: "fts_append", seconds: 40 * 60,
                                              rows: 1)
  ensure
    ledger&.disconnect
  end

  def test_index_refresh_refuses_a_predicted_long_run_before_touching_the_index
    with_deferred_wave do |config|
      plant_long_index_history(config)
      before = File.mtime(config.fulltext_path)
      _out, err, status = with_config(config) { run_cli(%w[index refresh pap]) }

      assert_equal 1, status
      assert_match(/index preflight: pap — predicted inline index work ~40m/, err)
      assert_match(/fts_append \(pap\): 40m00s — ledger: .*scaled for 1 rows/, err,
                   "the unit priced by the rows this run writes")
      assert_match(/--accept-long/, err)
      assert_equal before, File.mtime(config.fulltext_path), "the refused run never opened the index"
    end
  end

  def test_index_refresh_runs_a_long_plan_with_accept_long
    with_deferred_wave do |config|
      plant_long_index_history(config)
      out, err, status = with_config(config) { run_cli(%w[index refresh pap --accept-long --deadline 0]) }

      assert_nil status, err
      assert_match(/index preflight: pap — predicted inline index work ~40m/, err)
      assert_match(/index refresh: pap — indexed 2 passages/, out)
    end
  end

  # The full-rebuild fallback (IndexPreflight's fallback note): a fulltext
  # missing one of the refresh's tables sends the refresh into
  # Indexer.rebuild! — the whole index. The preflight prices it from the
  # rebuild's measured corpus index stages before the writer opens.
  def break_incremental_readiness(config)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    fulltext.drop_table(Nabu::Store::ReflexRootsIndexer::STATS_TABLE)
  ensure
    fulltext&.disconnect
  end

  def plant_rebuild_index_history(config, seconds: 15_180)
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    Nabu::Store::StageTimings.record!(ledger, kind: "rebuild", scope: "corpus", stage: "fts_lemma", seconds: seconds)
  ensure
    ledger&.disconnect
  end

  def test_index_refresh_refuses_a_priced_rebuild_fallback_before_touching_the_index
    with_deferred_wave do |config|
      break_incremental_readiness(config)
      plant_rebuild_index_history(config)
      before = File.mtime(config.fulltext_path)
      _out, err, status = with_config(config) { run_cli(%w[index refresh pap]) }

      assert_equal 1, status
      assert_match(/predicted index_rebuild \(corpus\) — the fulltext index is not incremental-ready/, err)
      assert_match(/FULL index rebuild/, err)
      assert_match(/Proceed with --accept-long — or schedule it as an owner-fired rebuild/, err)
      refute_match(/--deadline/, err, "no refusal suggests a wall-clock kill")
      assert_equal before, File.mtime(config.fulltext_path), "the refused run never opened the index"
    end
  end

  # The priced fallback is the run's estimate — its card's price and the
  # watcher's OVERRUN basis — but never a kill: the default kills only a
  # stalled writer.
  def test_index_refresh_prices_the_rebuild_fallback_into_the_watcher_estimate
    with_deferred_wave do |config|
      break_incremental_readiness(config)
      plant_rebuild_index_history(config)
      out, err, status = with_config(config) { run_cli(%w[index refresh pap --accept-long]) }

      assert_nil status, err
      refute_match(/kills the writer at/, err, "no wall-clock kill without --deadline")
      card = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir)).all.first
      assert_in_delta 15_180, card.price_seconds, 1, "253m of measured rebuild index stages price the run"
      assert_match(/FULL index rebuild/, err, "the run announces the fallback stage itself")
      assert_match(/index refresh: pap — indexed 2 passages/, out)
    end
  end

  # The predicted shadow build (IndexPreflight's shadow note): the
  # refresh's slices price ~12m, but the wave's passages_fts shadow — the
  # whole index — took an hour last time. The fixture is far under the
  # real 1M-row rewrite ceiling, so the forecast is pinned (the forecast itself
  # is tested against real runs in the indexer suite).
  def with_forecast_shadow(rows: 95_000_000)
    real = Nabu::Store::Indexer.method(:fts_forecasts)
    seen = []
    Nabu::Store::Indexer.define_singleton_method(:fts_forecasts) do |slugs:, **|
      seen << slugs
      Nabu::Store::Indexer::FtsForecast.new(
        shadows: [Nabu::Store::Indexer::ShadowForecast.new(scope: "corpus", slugs: slugs, rows: rows)], writes: {}
      )
    end
    yield seen
  ensure
    Nabu::Store::Indexer.define_singleton_method(:fts_forecasts, real)
  end

  def plant_wave_history(config, shadow_seconds: 3_600)
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    %w[pap lit].each do |slug|
      Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: slug, stage: "index_slice", seconds: 6 * 60)
    end
    if shadow_seconds
      Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "corpus", stage: "fts_shadow",
                                                seconds: shadow_seconds)
    end
  ensure
    ledger&.disconnect
  end

  def test_index_refresh_prices_the_forecast_shadow_into_the_watcher_estimate
    with_two_source_wave do |config|
      plant_wave_history(config)
      with_forecast_shadow do |seen|
        out, err, status = with_config(config) { run_cli(%w[index refresh pap lit --accept-long]) }

        assert_nil status, err
        assert_equal [%w[pap lit]], seen, "the forecast reads the wave's members"
        assert_match(/predicted fts_shadow \(corpus — pap \+ lit\)/, err)
        # 12m of slices + the 60m shadow — never the slices' 12m alone —
        # and no wall-clock kill armed from it.
        refute_match(/kills the writer at/, err)
        card = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir)).all.first
        assert_in_delta 72 * 60, card.price_seconds, 1
        assert_match(/wave of 2 sources/, out)
      end
    end
  end

  def test_index_refresh_refuses_a_forecast_shadow_past_the_budget_before_touching_the_index
    with_two_source_wave do |config|
      plant_wave_history(config)
      before = File.mtime(config.fulltext_path)
      with_forecast_shadow do
        _out, err, status = with_config(config) { run_cli(%w[index refresh pap lit]) }

        assert_equal 1, status
        assert_match(/index refresh: index preflight: this refresh will run the passages_fts shadow build/, err)
        assert_match(/stage fts_shadow \(corpus — pap \+ lit\)/, err)
        assert_match(/Proceed with --accept-long$/, err)
        refute_match(/--deadline/, err, "no refusal suggests a wall-clock kill")
      end
      assert_equal before, File.mtime(config.fulltext_path), "the refused run never opened the index"
    end
  end

  def test_index_refresh_refuses_a_deadline_that_cannot_cover_the_forecast_shadow
    with_two_source_wave do |config|
      plant_wave_history(config)
      with_forecast_shadow do
        _out, err, status = with_config(config) { run_cli(%w[index refresh pap lit --accept-long --deadline 60]) }

        assert_equal 1, status
        assert_match(/--deadline 60 cannot cover it/, err)
      end
    end
  end

  # The incident's third kill: 75m against a 73m33s run. Against this
  # 72m priced total a 75m deadline is above the estimate but under the
  # 1.25x cover margin (90m), so it refuses; 90m proceeds.
  def test_index_refresh_refuses_a_deadline_just_above_the_forecast_total
    with_two_source_wave do |config|
      plant_wave_history(config)
      with_forecast_shadow do
        _out, err, status = with_config(config) { run_cli(%w[index refresh pap lit --accept-long --deadline 75]) }

        assert_equal 1, status
        assert_match(/--deadline 75 cannot cover it \(under the 90-minute minimum/, err)
        _out, err, status = with_config(config) { run_cli(%w[index refresh pap lit --accept-long --deadline 90]) }

        assert_nil status, err
        assert_match(/index watcher: armed — kills the writer at 90m00s wall clock \(--deadline\)/, err)
      end
    end
  end

  # An unpriced shadow is said so, and is no refusal of its own: its
  # conservative floor (2M rows at 15k/s ~2m13s) plus the 6m slice stays
  # inside the budget, so the run proceeds.
  def test_index_refresh_names_an_unpriced_forecast_shadow_and_proceeds
    with_deferred_wave do |config|
      plant_wave_history(config, shadow_seconds: nil)
      with_forecast_shadow(rows: 2_000_000) do
        out, err, status = with_config(config) { run_cli(%w[index refresh pap]) }

        assert_nil status, err
        assert_match(/UNPRICED — no fts_shadow row in the ledger/, err)
        refute_match(/no ledger row prices it yet/, err)
        assert_match(/index refresh: pap — indexed/, out)
      end
    end
  end

  # A person at a terminal is not refused for length: the price prints,
  # one line says it is running past the budget, and it runs. The same
  # command off a terminal (the suite's default) refuses as before.
  def test_index_refresh_typed_at_a_terminal_runs_past_the_budget
    with_deferred_wave do |config|
      plant_long_index_history(config)
      real = Nabu::IndexPreflight.method(:attended?)
      Nabu::IndexPreflight.define_singleton_method(:attended?) { |**| true }
      begin
        out, err, status = with_config(config) { run_cli(%w[index refresh pap]) }
      ensure
        Nabu::IndexPreflight.define_singleton_method(:attended?, real)
      end

      assert_nil status, err
      assert_match(/index preflight: pap — predicted inline index work ~40m/, err)
      assert_match(%r{longer than the 15m00s inline budget — running; Ctrl-C stops it and `bin/nabu index refresh pap`},
                   err)
      assert_match(/index refresh: pap — indexed 2 passages/, out)
    end
  end

  def test_sync_refuses_a_predicted_long_index_run
    with_deferred_wave do |config|
      File.write(config.sources_path, <<~YAML)
        pap:
          adapter: CLITest::IndexRefreshAdapter
      YAML
      plant_long_index_history(config)
      _out, err, status = with_config(config) { run_cli(%w[sync pap --parse-only]) }

      assert_equal 1, status
      # A sync's rows are the parse's: the unit is priced over the rows its last run wrote.
      assert_match(/index preflight: pap — inline index work priced before the parse .* ~40m00s in all:/, err)
      assert_match(/fts_append \(pap\): 40m00s — ~40m00s for the 1 rows its last run wrote/, err)
      assert_match(/pap's inline index work priced from the rows its last runs wrote/, err)
      assert_match(/--accept-long/, err)
    end
  end

  # A dead index step's failure line names `bin/nabu index refresh SLUG`
  # — no flags. Over a pending slice that command runs as typed even when
  # the preflight prices it past the inline budget: a heal is never
  # refused for length (it still prints its price).
  def mark_pap_pending(config)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    Nabu::Store::Indexer.mark_slice_pending!(fulltext, "pap")
  ensure
    fulltext&.disconnect
  end

  def test_index_refresh_over_a_pending_slice_heals_without_flags
    with_deferred_wave do |config|
      plant_long_index_history(config)
      mark_pap_pending(config)
      out, err, status = with_config(config) { run_cli(%w[index refresh pap]) }

      assert_nil status, err
      assert_match(/index preflight: pap — predicted inline index work ~40m/, err, "the price still prints")
      assert_match(/index preflight: heal — pap pending .* never refused for length/, err)
      assert_match(/index refresh: pap — indexed 2 passages/, out)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
      refute Nabu::Store::Indexer.slice_pending?(fulltext, "pap"), "the heal cleared the marker"
      fulltext.disconnect
    end
  end

  def test_index_doctor_names_the_heal_command_for_a_pending_slice
    with_deferred_wave do |config|
      mark_pap_pending(config)
      out, _err, status = with_config(config) { run_cli(%w[index doctor]) }

      assert_nil status
      assert_match(%r{pap: PENDING since .* \(killed or crashed refresh — heal: bin/nabu index refresh pap\)}, out)
      refute_match(/next sync heals/, out)
    end
  end

  # The sync's arming line names the basis of its kill truthfully: a
  # --deadline the operator typed is the flag, never "the ledger's
  # estimate" (the estimate is named only as the OVERRUN line's basis).
  def test_sync_arming_line_names_a_typed_deadline_as_its_basis
    with_sync_env(wired: true) do |config|
      FileUtils.mkdir_p(File.dirname(config.history_path))
      ledger = Nabu::Store::Ledger.open!(config.history_path)
      Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "corpus", stage: "index_slice", seconds: 60)
      ledger.disconnect
      _out, err, status = with_config(config) { run_cli(%w[sync corpus --parse-only --deadline 30]) }

      assert_nil status, err
      assert_match(/index watcher: armed — kills the writer at 30m00s wall clock \(--deadline\)/, err)
      refute_match(/the ledger's/, err)
    end
  end

  # The maintenance rail: one command owns corpus-scale index work —
  # stale-aggregate recomputes, merge consolidation, WAL truncation —
  # under the index watcher, and the doctor lists the stale flags it owes.
  def test_index_maintain_recomputes_stale_aggregates_under_the_watcher
    with_deferred_wave do |config|
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::StaleAggregates.mark!(fulltext, aggregate: "char_postings", scope: "pap", reason: "planted")
      fulltext.disconnect

      out, = with_config(config) { run_cli(%w[index doctor]) }
      assert_match(/stale aggregates \(nabu index maintain recomputes\):/, out)
      assert_match(/char_postings \(pap\) since/, out)

      out, err, status = with_config(config) { run_cli(%w[index maintain --deadline 30]) }

      assert_nil status, err
      assert_match(/index watcher: armed — kills the writer at 30m00s/, err)
      assert_match(/index maintain: recomputed char_postings \(pap\)/, out)
      assert_match(/merge chunks/, out)
      out, = with_config(config) { run_cli(%w[index doctor]) }
      assert_match(/stale aggregates: none/, out)
    end
  end

  def test_index_doctor_flags_a_deferred_source_whose_slice_is_behind
    with_deferred_wave do |config|
      out, _err, status = with_config(config) { run_cli(%w[index doctor]) }

      assert_nil status
      assert_match(/deferred-index sources \(index_policy: deferred\):/, out)
      assert_match(%r{pap: BEHIND the catalog — run bin/nabu index refresh pap}, out)

      with_config(config) { run_cli(%w[index refresh pap]) }
      out, = with_config(config) { run_cli(%w[index doctor]) }
      assert_match(/pap: current/, out)
    end
  end

  # The lane-coverage check: with_deferred_wave's registry no longer
  # flags pap for the fuzzy lane, yet the built trigram scope holds it.
  def test_index_doctor_reports_lane_coverage_findings_loudly
    with_deferred_wave do |config|
      out, _err, status = with_config(config) { run_cli(%w[index doctor]) }

      assert_nil status
      assert_match(/lane coverage \(config flags vs built scope vs rows\):/, out)
      assert_match(/⚠ trigram: pap is in the built scope but no longer flagged/, out)
    end
  end

  # -- rebuild runs + dead run rows surface on status and the doctor -------

  def dead_pid
    pid = Process.spawn("true")
    Process.wait(pid)
    pid
  end

  def seed_dead_rebuild_and_sync(config)
    ledger = Nabu::Store::Ledger.open!(config.history_path)
    Nabu::Store::RebuildRuns.start!(ledger, mode: "incremental", planned_stages: %w[index], git_sha: "abc",
                                            pid: dead_pid, at: Time.utc(2026, 11, 9, 22, 37))
    Nabu::Store::Run.create(source_slug: "pap", started_at: Time.utc(2026, 11, 10), status: "running",
                            pid: dead_pid)
  ensure
    ledger&.disconnect
  end

  def test_index_doctor_flags_an_unfinished_rebuild_and_closes_dead_run_rows
    with_fuzzy_corpus do |config|
      seed_dead_rebuild_and_sync(config)
      out, _err, status = with_config(config) { run_cli(%w[index doctor]) }

      assert_nil status
      assert_match(/⚠ rebuild \(incremental\) started 2026-11-09 22:37:00 UTC, never completed/, out)
      assert_match(/never completed — the index may be partial/, out)
      assert_match(/closed 1 dead run row\(s\) "abandoned"/, out)
      ledger = Nabu::Store::Ledger.open!(config.history_path)
      assert_equal "abandoned", Nabu::Store::Run.where(source_slug: "pap").get(:status)
      ledger.disconnect
    end
  end

  def test_status_flags_an_unfinished_rebuild
    with_fuzzy_corpus do |config|
      seed_dead_rebuild_and_sync(config)
      out, _err, status = with_config(config) { run_cli(%w[status]) }

      assert_nil status
      assert_match(/⚠ rebuild \(incremental\) started 2026-11-09 22:37:00 UTC, never completed/, out)
    end
  end

  # The backup alarm rides the same surfaces: a box with a backup on
  # record prints each copy's age, ⚠ past the threshold.
  def test_status_and_doctor_print_the_backup_age_and_the_space_forecast
    with_fuzzy_corpus do |config|
      ledger = Nabu::Store::Ledger.open!(config.history_path)
      at = Time.now - (9 * 86_400)
      id = Nabu::Store::BackupRuns.start!(ledger, kind: "volume", target: "/Volumes/B/nabu", at: at)
      Nabu::Store::BackupRuns.finish!(ledger, id, status: "succeeded", verified: true, at: at)
      ledger.disconnect

      out, _err, status = with_config(config) { run_cli(%w[status]) }
      assert_nil status
      assert_match(%r{^⚠ backup: the last verified backup is 9 days old .* past the 7-day threshold; run: bin/nabu},
                   out)
      assert_match(/^⚠ second copy: no verified second copy on record/, out)

      out, _err, status = with_config(config) { run_cli(%w[index doctor]) }
      assert_nil status
      assert_match(/^⚠ backup: the last verified backup is 9 days old/, out)
      assert_match(/^disk: .* free; the largest pass, the whole-index shadow, needs ≈ /, out)
    end
  end

  # The forecast check: an index write that printed a forecast ledgers it
  # beside its measured time; the doctor flags a miss past 5x either way.
  def test_index_doctor_flags_an_index_forecast_that_missed_by_more_than_five_times
    with_fuzzy_corpus do |config|
      ledger = Nabu::Store::Ledger.open!(config.history_path)
      Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "perseus-latin", stage: "fts_rewrite",
                                                seconds: 99.2, rows: 7_697, forecast: 55_140.0)
      ledger.disconnect

      out, _err, status = with_config(config) { run_cli(%w[index doctor]) }
      assert_nil status
      assert_match(/^index forecasts: 1 recorded, 1 missed by more than 5x:$/, out)
      assert_match(/^  ⚠ perseus-latin fts_rewrite \(7,697 rows\) .*: forecast 919m00s, measured 1m39s — 556x over$/,
                   out)
    end
  end

  def test_index_doctor_without_an_index_says_so
    with_empty_registry_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[index doctor]) }

      assert_nil status
      assert_match(/no fulltext index/, out)
    end
  end

  def test_search_fuzzy_against_a_pre_trigram_index_hints_to_reindex
    with_fuzzy_corpus do |config|
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      fulltext.drop_table?(Nabu::Store::Indexer::TRIGRAM_TABLE)
      fulltext.drop_table?(Nabu::Store::Indexer::TRIGRAM_SCOPE_TABLE)
      fulltext.disconnect
      _out, err, status = with_config(config) { run_cli(%w[search --fuzzy μηνιν]) }
      assert_equal 1, status
      assert_match(/no fuzzy index.*sync.*rebuild/i, err)
    end
  end

  def test_search_fuzzy_does_not_compose_with_lemma
    _out, err, status = run_cli(%w[search --fuzzy --lemma λέγω μηνιν])
    assert_equal 1, status
    assert_match(/--fuzzy.*does not combine/i, err)
  end

  def test_search_fuzzy_needs_a_fragment
    _out, err, status = run_cli(%w[search --fuzzy])
    assert_equal 1, status
    assert_match(/--fuzzy needs a fragment/, err)
  end

  def test_help_search_documents_fuzzy_with_the_papyrological_example
    out, _err, _status = run_cli(%w[help search])
    assert_match(/--fuzzy/, out)
    assert_match(/\]μηνιν αει\[/, out, "must show the damaged-scrap example, brackets and all")
    assert_match(/papyri-ddbdp, oracc/, out, "must name the documentary scope")
    assert_match(/parallels/, out, "must give the honest literary answer")
  end

  def test_show_prints_the_facets_line_compactly
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:a]) }
      assert_nil status
      assert_match(/facets: genre=epitaph \(titsep\?\) · province=Pannonia inferior \(PaI\)/, out)

      # An unfaceted document prints NO facets line (zero-signal silence).
      out_c, _err_c, = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:c]) }
      refute_match(/facets:/, out_c)
    end
  end

  # P81 U-5: the materialized lect renders with its provenance basis — a
  # ruling that STATES a below-certain tier glosses through Certainty's
  # :lect_tier carrier; certain bases (an owner ruling) stay provenance-only.
  def test_show_glosses_the_lect_tier_from_the_facet_basis
    with_dated_corpus do |config|
      FileUtils.mkdir_p(config.config_dir)
      File.write(File.join(config.config_dir, "lect_facet_rules.yml"), <<~YAML)
        rules:
          - id: pap-stage
            tier: approximation
            sources: [p]
            code: grc
            facet: period
            map: { "Ptolemaic": "grc:koi" }
      YAML
      catalog = Nabu::Store.connect(config.catalog_path)
      %w[a b].zip(["rule:pap-stage", "owner"]).each do |slug, basis|
        doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:#{slug}")
        catalog[:document_facets].insert(document_id: doc[:id], facet: "lect",
                                         value: "grc:koi", raw: basis)
      end
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:a:1]) }
      assert_nil status
      assert_match(/lect: grc:koi \(probable — rule pap-stage\)$/, out)

      out_doc, _err_d, = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:a]) }
      assert_match(/facets: genre=epitaph \(titsep\?\) · lect=grc:koi \(probable — rule pap-stage\)/,
                   out_doc, "the document facets line glosses the lect facet the same way")

      out_b, _err_b, = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:b:1]) }
      assert_match(/lect: grc:koi \(owner\)/, out_b,
                   "an owner ruling is certain — bare provenance, no doubt ink")
    end
  end

  # P76 U-2: the doubt word routes through Certainty — the house tier plus
  # the upstream word verbatim (was the bare "(low)" before the doctrine).
  def test_show_prints_the_timeline_line
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:a]) }
      assert_nil status
      assert_match(/date: 113 BCE \(uncertain — hgv "low"\) · Oxyrhynchus/, out)
    end
  end

  # A date its source gives as approximate (the timeline's "circa": a
  # manuscript page's "Around 1362") reads "ca." with the source's own
  # words — never another family's vocabulary (the papyri's HGV grade).
  def test_show_prints_a_circa_date_in_the_sources_own_words
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:a")
      catalog[:document_axes].where(document_id: doc[:id]).delete
      catalog[:document_axes].insert(document_id: doc[:id], not_before: 1362, not_after: 1362,
                                     precision: "circa", date_raw: "Around 1362", axis_source: "middle-turkic")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:a]) }
      assert_nil status
      assert_match(/date: ca\. 1362 CE \(the source's "Around 1362"\)$/, out)
      refute_match(/hgv/, out)
    end
  end

  # A role place (a letter's destination) prints with its role: never as
  # the place the text was written or found.
  def test_show_labels_a_role_place_with_its_role
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:b")
      catalog[:document_axes].where(document_id: doc[:id]).delete
      catalog[:document_axes].insert(document_id: doc[:id], place_name: "Jerusalem",
                                     axis_source: "pgp-geniza-destination")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:b]) }
      assert_nil status
      assert_match(/^  place \(destination\): Jerusalem$/, out)
    end
  end

  # P76 U-7: the upstream script_uncertain metadata flag glosses on the
  # show card — flag-only documents get their own honest line.
  def test_show_glosses_the_script_uncertain_flag
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      catalog[:documents].where(urn: "urn:nabu:ddbdp:a")
                         .update(metadata_json: JSON.generate({ "script_uncertain" => true }))
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:a]) }
      assert_nil status
      assert_match("script: (script uncertain — upstream flag)", out)
    end
  end

  # P76 U-2: width words keep their plain informative note (no doubt), and
  # the cataloguer's trailing "?" on a place glosses as probable.
  def test_show_timeline_width_words_stay_plain_and_the_query_glosses
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:b")
      catalog[:document_axes].where(document_id: doc[:id])
                             .update(precision: "period", place_name: "Alexandrou Nesos ?")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:b]) }
      assert_nil status
      assert_match(/date: 591–602 CE \(period\) · Alexandrou Nesos \? \(probable — cataloguer's "\?"\)/, out)
    end
  end

  # A missing precision prints nothing — never an empty "()" — and a
  # composition date beside an edition year is the one the card shows,
  # labeled with its class.
  def test_show_timeline_without_precision_prints_no_empty_parentheses
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:b")
      catalog[:document_axes].where(document_id: doc[:id]).update(precision: nil, place_name: nil)
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:b]) }
      assert_nil status
      assert_match(/date: 591–602 CE$/, out)
      refute_match(/\(\)/, out)
    end
  end

  def test_show_prefers_and_labels_the_composition_date_over_the_edition_year
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:b")
      catalog[:document_axes].where(document_id: doc[:id])
                             .update(not_before: 1881, not_after: 1881, precision: nil, place_name: nil,
                                     date_class: "edition", axis_source: "perseus-latin")
      catalog[:document_axes].insert(document_id: doc[:id], not_before: -70, not_after: -19,
                                     date_class: "composition", axis_source: "phi-concordance",
                                     date_raw: "dated by the mqdq concordance (VERG): 70 - 19 a.")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:b]) }
      assert_nil status
      assert_match(/date: 70–19 BCE \[composition — dated by the mqdq concordance \(VERG\): 70 - 19 a\.\]$/, out)
      refute_match(/1881/, out)
    end
  end

  def test_show_labels_an_edition_year_that_dates_alone
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:b")
      catalog[:document_axes].where(document_id: doc[:id])
                             .update(not_before: 1881, not_after: 1881, precision: nil, place_name: nil,
                                     date_class: "edition", date_raw: "1881")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:b]) }
      assert_nil status
      assert_match(/date: 1881 CE \[edition — the print, not the text\]$/, out)
    end
  end

  # A reference work's date of the manuscript is labeled as attributed,
  # its source named — never shown as the holding source's own date.
  def test_show_labels_an_attributed_date_with_its_reference
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc = catalog[:documents].first(urn: "urn:nabu:ddbdp:b")
      catalog[:document_axes].where(document_id: doc[:id])
                             .update(not_before: 901, not_after: 1000, precision: "century", place_name: nil,
                                     date_class: "attributed",
                                     date_raw: "GA 1739: 10th — Wikipedia, List of New Testament minuscules")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:ddbdp:b]) }
      assert_nil status
      assert_includes out, "date: 901–1000 CE (century) " \
                           "[attributed — GA 1739: 10th — Wikipedia, List of New Testament minuscules]\n"
    end
  end

  def test_vocab_by_century_buckets_the_dated_corpus
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[vocab --by-century]) }
      assert_nil status
      assert_match(/2nd c\. BCE\s+1 document/, out)
      assert_match(/6th c\. CE\s+1 document/, out)
      assert_match(/3 dated documents \(a range counts in its earliest century; 2 span two centuries\)/, out)
      refute_match(/not placed/, out)
    end
  end

  # A papyrus dated over six centuries closes the table in a row of its
  # own, counted in the total, never in its first century.
  def test_vocab_by_century_gives_the_documents_placed_in_no_century_their_own_row
    with_dated_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      src = catalog[:sources].first(slug: "p")[:id]
      seed_dated_passage(catalog, src, "urn:nabu:ddbdp:wide", "στρατηγος μακρος", 1, 600, "Oxyrhynchus")
      catalog.disconnect
      out, _err, status = with_config(config) { run_cli(%w[vocab --by-century]) }
      assert_nil status
      refute_match(/1st c\. CE/, out)
      assert_match(/6th c\. CE\s+1 document\n\s+not placed in a century\s+1 document\n/, out)
      assert_match(/4 dated documents/, out)
      assert_match(/not placed in a century: a range over two centuries/, out)
    end
  end

  def test_vocab_by_century_plots_a_word
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[vocab --by-century κακος]) }
      assert_nil status
      assert_match(/diachrony of "κακος"/, out)
      assert_match(/6th c\. CE\s+1 document/, out) # only urn:b carries κακος
    end
  end

  # Per million words: a prefix counts every word it begins; the rate
  # divides by every word of the century's dated documents.
  def test_vocab_by_century_gives_words_per_million
    with_dated_corpus(century_words: true) do |config|
      out, _err, status = with_config(config) { run_cli(["vocab", "--by-century", "στρατηγ*", "--lang", "grc"]) }
      assert_nil status
      assert_match(/with words per million/, out)
      assert_match(/^  2nd c\. BCE\s+1 document\s+1 word\s+500,000\.0 per million$/, out)
      assert_match(/^  6th c\. CE\s+1 document\s+1 word\s+500,000\.0 per million$/, out)
      assert_match(/per million = the words beginning with στρατηγ in those documents ÷ every word of the dated /, out)
      assert_match(/dated (?:.+ \(grc\)|grc) documents of the same century × 1,000,000/, out)
    end
  end

  def test_vocab_by_century_says_when_word_counts_are_not_built
    with_dated_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["vocab", "--by-century", "στρατηγ*", "--lang", "grc"]) }
      assert_nil status
      assert_match(/2nd c\. BCE\s+1 document$/, out)
      assert_match(/per million: not shown — the word counts per century are not built in this library yet/, out)
    end
  end

  def test_vocab_by_century_names_the_whole_word_rule
    with_dated_corpus(century_words: true) do |config|
      out, _err, status = with_config(config) { run_cli(%w[vocab --by-century στρατηγ --lang grc]) }
      assert_nil status
      assert_match(/στρατηγ counts that whole word only; στρατηγ\* counts every word beginning with it/, out)
    end
  end

  # -- search --lemma (P7-5) -------------------------------------------------

  # Real UD Ancient Greek PROIEL fixture synced through the real pipeline:
  # --lemma λέγω must surface the suppletive aorist εἶπας (sentence 64498) —
  # an attestation no λεγ- text query can reach.
  def test_search_lemma_finds_inflected_attestations
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --lang grc]) }
      assert_nil status, "a successful lemma search exits 0"
      assert_match(/urn:nabu:ud:greek-proiel:grc_proiel-ud-test-head50:64498 \[grc\]/, out)
      assert_match(/λέγω → εἶπας/, out, "the hit names the matched surface form")
      assert_match(/λέγειν, εἰπεῖν/, out, "multiple forms in one passage aggregate on one hit")
      assert_match(/exact lemma match/, out, "the footer labels the match kind")
    end
  end

  # Morphology with no lemma walks one language: every dative plural of the
  # treebank, whatever its lemma; it needs a scope, and a text query beside
  # it stays a usage error.
  def test_search_morph_without_lemma_walks_one_language
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --morph case=dat,number=pl --lang grc --limit 3]) }
      assert_nil status
      assert_equal 3, out.scan(/^urn:nabu:ud:greek-proiel:\S+ \[grc\]/).size
      assert_match(/case=dat/, out, "each hit shows its decoded evidence")
      count, = with_config(config) { run_cli(%w[search --morph case=dat,number=pl --lang grc --count]) }
      assert_match(/\A\d+ passages? hold/, count)
      _out, err, status = with_config(config) { run_cli(%w[search --morph case=dat]) }
      assert_equal 1, status
      assert_match(/needs --lang or --source/, err)
      _out, err, status = with_config(config) { run_cli(%w[search λόγος --morph case=dat]) }
      assert_equal 1, status
      assert_match(/--morph goes with --lemma/, err)
    end
  end

  GOTHIC_TREEBANK = { "gothic-proiel" => "got_proiel-ud-test-head50.conllu" }.freeze

  # The token query on the UD Gothic fixture: a preposition followed by a
  # dative plural, one KWIC line per match with the matched words marked
  # and their analyses; the total; the usage errors in a sentence.
  def test_search_tokens_lists_matches_and_counts_them
    with_treebank_corpus(GOTHIC_TREEBANK) do |config|
      pattern = '[pos="ADP"] [case="dat" & number="pl"]'
      out, _err, status = with_config(config) do
        run_cli(["search", "--tokens", pattern, "--lang", "got", "--limit", "2"])
      end
      assert_nil status
      lines = out.lines.grep(/urn:nabu:ud:/)
      assert_equal 2, lines.size
      assert_match(/⟪faura liugnapraufetum⟫.*  MATT_7\.15  urn:nabu:ud:\S+:46931 \[got\]/, lines.first,
                   "the line names the treebank's reference")
      assert_match(/liugnapraufetum: liugnapraufetus NOUN \S*case=dat/, out, "each matched word's analysis")
      assert_match(/^2 lines \(token pattern/, out)

      count, = with_config(config) do
        run_cli(["search", "--tokens", '[case="dat" & number="pl"]', "--lang", "got", "--count"])
      end
      assert_match(/\A15 matches in 10 passages \(every annotated passage of the scope read\)/, count)
      json, = with_config(config) { run_cli(["search", "--tokens", pattern, "--lang", "got", "--json"]) }
      first = JSON.parse(json).fetch("matches").first
      assert_includes first.fetch("snippet"), "⟪faura liugnapraufetum⟫"
      assert_equal "MATT_7.15", first.fetch("ref")
      assert_equal(%w[ADP NOUN], first.fetch("words").map { |word| word.fetch("pos") })

      _out, err, status = with_config(config) { run_cli(["search", "--tokens", '[case="dat"]']) }
      assert_equal 1, status
      assert_match(/needs --lang or --source/, err)
      _out, err, status = with_config(config) { run_cli(["search", "--tokens", '[kase="dat"]', "--lang", "got"]) }
      assert_equal 1, status
      assert_match(/unknown attribute "kase".*\bcase\b/, err)
      _out, err, status = with_config(config) do
        run_cli(["search", "--tokens", '[case="dat"]', "--lang", "got", "--from", "300"])
      end
      assert_equal 1, status
      assert_match(/not --from/, err)
    end
  end

  # Fold both sides at the CLI seam: the unaccented spelling still hits.
  def test_search_lemma_unaccented_query_matches
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma λεγω]) }
      assert_nil status
      assert_match(/:64498 \[grc\]/, out)
    end
  end

  # --scan composes with --lemma (every attestation walked through the
  # filters, no ceiling) and needs a filter; --count totals the lemma.
  def test_search_lemma_composes_with_scan_and_count
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --source ud --scan]) }
      assert_nil status
      assert_match(/:64498 \[grc\]  λέγω → εἶπας/, out, "the walked page renders like any lemma page")

      _out, err, status = with_config(config) { run_cli(%w[search --lemma λέγω --scan]) }
      assert_equal 1, status
      assert_match(/--lemma --scan is the filter-first walk — give a filter/, err)

      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --source ud --count]) }
      assert_nil status
      assert_match(/^\d+ passages? attests? λέγω \(every attestation counted under the filters\)$/, out)
      refute_match(/64498/, out, "a count prints no page")
    end
  end

  def test_search_lemma_zero_hits_says_no_matches
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma τίθημι]) }
      assert_nil status, "zero hits is not a failure"
      assert_match(/no matches/i, out)
    end
  end

  def test_search_lemma_zero_hit_in_an_unregistered_script_hints_too
    # The owner incident was a --lemma paste; the hint covers that path.
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma ⰳⰾⰰⰳⱁⰾⱏ]) }
      assert_nil status
      assert_match(/no matches/i, out)
      assert_match(/Glagolitic/, out)
    end
  end

  def test_search_lemma_with_a_text_query_errors
    with_treebank_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[search μηνιν --lemma λέγω]) }
      assert_equal 1, status
      assert_match(/--lemma replaces the text query/, err)
    end
  end

  # A fulltext file built before P7-5 has no lemma table: honest hint, exit 1.
  def test_search_lemma_against_a_pre_lemma_index_hints_to_reindex
    with_treebank_corpus do |config|
      ft = Nabu::Store.connect_fulltext(config.fulltext_path)
      ft.drop_table(Nabu::Store::Indexer::LEMMA_TABLE)
      ft.disconnect
      _out, err, status = with_config(config) { run_cli(%w[search --lemma λέγω]) }
      assert_equal 1, status
      assert_match(/no lemma index.*sync.*rebuild/i, err)
    end
  end

  # -- search --near (P14-8 proximity) -------------------------------------

  # Real UD grc sentence 64498: … ὁ κῆρυξ(7) καὶ(8) εἶπας(9) … — κῆρυξ and
  # εἶπας sit a word apart. --window 1 admits them, both terms bracketed in the
  # STORED (accented) spelling (P40-w: proximity left the folded FTS snippet).
  def test_search_near_within_window_hits_with_both_terms_highlighted
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search κῆρυξ --near εἶπας --window 1]) }
      assert_nil status, "a successful proximity search exits 0"
      assert_match(/:64498 \[grc\]/, out)
      assert_match(/⟪κῆρυξ⟫/, out, "the anchor term is highlighted as stored")
      assert_match(/⟪εἶπας⟫/, out, "the near term is highlighted too, as stored")
      assert_match(/both terms marked; snippet shows the text as stored/, out,
                   "the footer names the stored two-term snippet")
    end
  end

  def test_search_near_window_zero_requires_adjacency
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search κῆρυξ --near εἶπας --window 0]) }
      assert_nil status, "zero hits is not a failure"
      assert_match(/no matches/i, out, "window 0 needs adjacency — κῆρυξ and εἶπας are a word apart")
    end
  end

  # The lemma anchor expands to attested surface forms before the NEAR: the
  # suppletive aorist εἶπας is a form of λέγω, so it sits near the rare κῆρυξ.
  def test_search_near_expands_a_lemma_anchor
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --near κῆρυξ --window 1]) }
      assert_nil status
      assert_match(/:64498 \[grc\]/, out, "εἶπας (a form of λέγω) is one word from κῆρυξ")
    end
  end

  # Token glosses (conventions §6.1): achemenet's real fixture, synced. Every
  # lemma hit shows upstream's token gloss in ‘quotes’; --gloss keeps only
  # the attestations whose gloss contains the word — ša "of" vs ša "that".
  def test_search_lemma_shows_token_glosses_and_gloss_filters
    with_glossed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma eqlu]) }
      assert_nil status
      assert_match(/eqlu → A-ŠA₃.*  ‘field’/, out)

      that, _err2, status2 = with_config(config) { run_cli(%w[search --lemma ša --gloss that]) }
      assert_nil status2
      assert_match(/ša → ša₂  ‘that’/, that)
      refute_match(/‘of’/, that, "the evidence names only the matching tokens' glosses")
    end
  end

  def test_search_gloss_requires_lemma_and_a_word
    with_glossed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[search ša --gloss that]) }
      assert_equal 1, status
      assert_match(/--gloss WORD .* requires --lemma/, err)
      _out2, err2, status2 = with_config(config) { run_cli(["search", "--lemma", "ša", "--gloss", " "]) }
      assert_equal 1, status2
      assert_match(/needs a word/, err2)
    end
  end

  def test_search_near_with_morph_errors
    with_treebank_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[search --lemma λέγω --near κύριος --morph case=nom]) }
      assert_equal 1, status
      assert_match(/--morph does not compose with --near/, err)
    end
  end

  def test_search_near_without_an_anchor_errors
    with_treebank_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[search --near θεα]) }
      assert_equal 1, status
      assert_match(/--near needs an anchor/, err)
    end
  end

  # -- concord (P8-3) ------------------------------------------------------

  def test_concord_prints_kwic_lines_with_the_keyword_located
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[concord μηνιν --width 10]) }
      assert_nil status, "a successful concord exits 0"
      assert_match(/μῆνιν/, out, "the pristine accented keyword appears in the KWIC line")
      assert_match(/urn:nabu:test_adapter:one:1 \[grc\]/, out, "the urn + language tag per row")
      assert_match(/1 line\b/, out, "the footer counts KWIC lines")
    end
  end

  # Alignment: the keyword column is identical across rows of varying keyword
  # length. Two passages, different words matched by one prefix query; the
  # keyword's left edge sits at the same character offset on both lines.
  def test_concord_aligns_the_keyword_column
    with_kwic_corpus do |config|
      out, _err, _status = with_config(config) { run_cli(%w[concord μηνι* --width 8]) }
      lines = out.split("\n").select { |line| line.include?("test_adapter:kwic:") }
      assert_equal 2, lines.size, "two hits with different-length keywords"
      # Each line begins with an 8-char left context; the keyword's left edge
      # (the μ of μῆνιν / μηνιτισι) therefore sits at column 8 on both rows.
      assert lines.all? { |line| line.chars[8] == "μ" }, "keyword column aligned at width"
    end
  end

  def test_concord_zero_hits_says_no_matches
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[concord zzzznotfound]) }
      assert_nil status
      assert_match(/no matches/i, out)
    end
  end

  def test_concord_lemma_mode_finds_inflected_forms_in_context
    with_treebank_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[concord --lemma λέγω --lang grc]) }
      assert_nil status
      assert_match(/:64498 \[grc\]/, out)
      assert_match(/εἶπας/, out, "the located surface form is the inflected attestation")
    end
  end

  def test_concord_bad_license_exits_one
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[concord μηνιν --license bogus]) }
      assert_equal 1, status
      assert_match(/unknown license/i, err)
    end
  end

  def test_concord_without_index_hints_to_sync_or_rebuild
    with_empty_registry_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[concord anything]) }
      assert_equal 1, status
      assert_match(/no index.*sync.*rebuild/i, err)
    end
  end

  def test_concord_lemma_with_a_text_query_errors
    with_treebank_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[concord μηνιν --lemma λέγω]) }
      assert_equal 1, status
      assert_match(/--lemma replaces the text query/, err)
    end
  end

  def test_help_concord_documents_kwic_lemma_and_examples
    out, _err, _status = run_cli(%w[help concord])
    assert_match(/KWIC|keyword-in-context/i, out)
    assert_match(/--width/, out)
    assert_match(/corpus order/i, out, "must say rows are corpus-ordered, not ranked")
    assert_match(/nabu concord μῆνιν/, out, "a worked grc example")
    assert_match(/--lemma λέγω/, out, "a worked lemma example")
    assert_match(/Examples:/, out)
  end

  # -- parallels (P15-1 intertext) -----------------------------------------

  def test_parallels_finds_the_quotation_with_evidence
    with_parallels_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[parallels urn:h:od:1.1]) }
      assert_nil status, "a successful parallels exits 0"
      assert_match(/parallels of urn:h:od:1\.1/, out)
      assert_match(/urn:q:full:1 \[grc\]/, out, "the verbatim quoter is a hit")
      assert_match(/score \d/, out)
      assert_match(/ανδρα μοι εννεπε μουσα/, out, "the shared phrase is the folded evidence")
      assert_match(/parallels? from \d+ grams/, out)
    end
  end

  # The owner house rule (2026-07-12): --long expands any truncated list. The
  # full quoter shares FOUR separated phrase spans; compact shows three with a
  # "… and N more (--long)" tail, --long shows all four and no tail.
  def test_parallels_long_expands_the_truncated_evidence_spans
    with_parallels_corpus do |config|
      compact, = with_config(config) { run_cli(%w[parallels urn:h:od:1.1]) }
      long, = with_config(config) { run_cli(%w[parallels urn:h:od:1.1 --long]) }

      assert_match(/… and 1 more \(--long\)/, compact, "compact elides beyond three spans")
      refute_match(/π4a π4b π4c π4d/, compact, "the fourth span is hidden in compact")
      refute_match(/and 1 more/, long, "--long drops the elision tail")
      assert_match(/π4a π4b π4c π4d/, long, "--long shows the fourth span in full")
    end
  end

  def test_parallels_unknown_urn_exits_one_with_a_hint
    with_parallels_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[parallels urn:no:such:thing]) }
      assert_equal 1, status
      assert_match(/no live passage/i, err)
    end
  end

  def test_parallels_bad_license_exits_one
    with_parallels_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[parallels urn:h:od:1.1 --license bogus]) }
      assert_equal 1, status
      assert_match(/unknown license/i, err)
    end
  end

  # CLI parity for the MCP explain surface (nabu_parallels explain: true):
  # the same engine observed, each hit's score decomposed into its shared
  # grams; the zero rows counted, listed with --long.
  def test_parallels_explain_decomposes_each_hit_score
    with_parallels_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[parallels urn:h:od:1.1 --explain]) }
      assert_nil status
      assert_match(/explain \(gram · df · weight → contribution\):/, out)
      assert_match(/ανδρα μοι εννεπε μουσα · df \d+ · \d\.\d{4} → \d\.\d{4}/, out, "a shared gram's row")
      assert_match(/… \d+ zero row\(s\): .*not_shared \d+.* \(--long\)/, out, "the zero rows are counted")

      long, = with_config(config) { run_cli(%w[parallels urn:h:od:1.1 --explain --long]) }
      assert_match(/\(not_shared\)/, long, "--long lists the zero rows")
      refute_match(/zero row\(s\)/, long)

      plain, = with_config(config) { run_cli(%w[parallels urn:h:od:1.1]) }
      refute_match(/explain/, plain, "no flag = the plain page")
    end
  end

  def test_parallels_explain_refuses_batch
    with_parallels_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[parallels --batch h --explain]) }
      assert_equal 1, status
      assert_match(/--explain is interactive only/, err)
    end
  end

  # -- clarify (CLI parity for nabu_clarify) ---------------------------------

  def test_clarify_completes_a_misspelled_title_to_typed_candidates
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[clarify Illiad]) }
      assert_nil status
      assert_match(/clarify "Illiad"/, out)
      assert_match(/candidates \(\d+\):/, out)
      assert_match(/  Iliad  \[document · fuzzy\]  urn:\S+  corpus \[grc · /, out,
                   "title, [type · match], the key, the source, [language · license]")
    end
  end

  def test_clarify_resolves_a_passage_urn_with_its_citation_shape
    with_parallels_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[clarify urn:h:od:1.1]) }
      assert_nil status
      assert_match(/clarify "urn:h:od:1\.1" — a reference/, out)
      assert_match(/resolves to urn:h:od:1\.1 \(passage\)/, out)
      assert_match(/citation shape: 1 passage/, out)
    end
  end

  # The one box's decision, printed first: what the input was taken for and
  # the command that answers it, then the other readings.
  def test_clarify_prints_what_it_took_the_input_for_and_its_command
    with_parallels_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[clarify urn:h:od:1.1]) }
      assert_nil status
      assert_match(/^taken as a passage address.* → nabu show urn:h:od:1\.1$/, out)
      out, _err, status = with_config(config) { run_cli(%w[clarify zzyzx]) }
      assert_nil status
      assert_match(/^taken as a word → nabu search zzyzx --limit 20$/, out)
    end
  end

  def test_clarify_without_a_query_exits_one
    with_parallels_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[clarify]) }
      assert_equal 1, status
      assert_match(/give a title/, err)
    end
  end

  def test_help_parallels_documents_the_engine_and_long
    out, _err, _status = run_cli(%w[help parallels])
    assert_match(/quote|echo|intertext/i, out)
    assert_match(/--long/, out, "the truncation-expand flag is documented")
    assert_match(/Examples:/, out)
  end

  # -- formulas (P15-5 formula miner) --------------------------------------

  def test_formulas_mines_the_refrain_with_loci
    with_formulas_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[formulas aspr]) }
      assert_nil status, "a successful formulas exits 0"
      assert_match(%r{formulas in aspr — 4 passages / 24 tokens}, out)
      assert_match(/4×  saga hwaet ic hatte/, out, "the refrain is the top formula, count first")
      assert_match(/e\.g\. urn:nabu:aspr:riddle:0/, out, "compact shows a few example loci")
      assert_match(/rank = count × 4-gram length/, out, "the footer states the ranking")
    end
  end

  def test_formulas_long_lists_every_locus
    with_formulas_corpus do |config|
      compact, = with_config(config) { run_cli(%w[formulas aspr]) }
      long, = with_config(config) { run_cli(%w[formulas aspr --long]) }
      refute_match(/urn:nabu:aspr:riddle:3/, compact, "compact keeps only a few examples")
      assert_match(/urn:nabu:aspr:riddle:3/, long, "--long lists every locus")
      refute_match(/e\.g\./, long, "--long is the full list, not examples")
    end
  end

  def test_formulas_gram_size_and_min_count_compose
    with_formulas_corpus do |config|
      out, = with_config(config) { run_cli(%w[formulas aspr --gram-size 3 --min-count 4]) }
      assert_match(/4×  hwaet ic hatte/, out, "the 3-gram refrain at the raised floor")
    end
  end

  # The interactive miner counts a work once and names the editions it
  # left out of the count.
  def test_formulas_names_the_editions_it_left_out
    result = Nabu::Query::Formulas::Result.new(
      scope: "urn:cts:greekLit:tlg0012", lang: "grc", gram_size: 4, min_count: 3, passage_count: 3,
      token_count: 15, recurring_count: 0, formulas: [],
      copies_left_out: ["urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"]
    )
    out, = capture_io { Nabu::CLI.new.send(:print_formulas, result, long: false) }

    assert_match(/^  one edition per work: left out urn:cts:greekLit:tlg0012\.tlg001\.perseus-grc2 /, out)
  end

  def test_formulas_unknown_scope_reports_empty
    with_formulas_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[formulas urn:nabu:nope:x]) }
      assert_nil status
      assert_match(/no passages in scope/, out)
    end
  end

  def test_formulas_bad_gram_size_exits_one
    with_formulas_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[formulas aspr --gram-size 1]) }
      assert_equal 1, status
      assert_match(/gram size must be/i, err)
    end
  end

  def test_help_formulas_documents_scope_lang_and_ranking
    out, _err, _status = run_cli(%w[help formulas])
    assert_match(/formula/i, out)
    assert_match(/--lang/, out, "the language filter is documented")
    assert_match(/--long/, out)
    assert_match(/Examples:/, out)
  end

  # -- parallels --batch + links (P16-1 links journal) -----------------------

  def test_parallels_batch_persists_edges_and_names_its_thresholds
    with_parallels_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[parallels --batch urn:h:od]) }
      assert_nil status, "a successful batch exits 0"
      assert_match(/batch parallels over urn:h:od: 1 edge written · run 1/, out)
      assert_match(%r{1 anchor · kept top 5/anchor at score ≥ 0.05}, out,
                   "the summary names every pruning threshold — no silent caps")
      assert_match(/mined layer .*mined-links\.sqlite3: first mine of this layer/, out)
      # The cost law: parallels is HEAVY — a mined layer under local/,
      # never an edge in the rebuild's db/links.sqlite3.
      refute_path_exists config.links_path
      store = Nabu::Store::MinedLinks.open_readonly(config.mined_links_path)
      edge = store[:links].first
      assert_equal %w[urn:h:od:1.1 urn:q:full:1 parallel],
                   [edge[:from_urn], edge[:to_urn], edge[:kind]]
      layer = Nabu::Store::MinedLinks.layers(store).first
      assert_equal ["parallels", "urn:h:od", 1, "mine"], [layer.producer, layer.scope, layer.edges, layer.origin]
      store.disconnect
    end
  end

  def test_parallels_batch_rerun_reports_the_superseded_run
    with_parallels_corpus do |config|
      with_config(config) { run_cli(%w[parallels --batch urn:h:od]) }
      out, _err, status = with_config(config) { run_cli(%w[parallels --batch urn:h:od]) }
      assert_nil status
      assert_match(/superseded 1 prior run \(1 edge\)/, out)
      assert_match(/self-check: inputs unchanged, edges reproduced exactly/, out,
                   "a re-mine under unchanged inputs verifies itself against the layer it replaces")
      store = Nabu::Store::MinedLinks.open_readonly(config.mined_links_path)
      assert_equal [1, 1], [store[:links].count, store[:link_runs].count], "rerun is idempotent"
      store.disconnect
    end
  end

  def test_parallels_batch_db_override_writes_the_journal_elsewhere
    with_parallels_corpus do |config|
      scratch = File.join(config.db_dir, "scratch-links.sqlite3")
      _out, _err, status = with_config(config) { run_cli(["parallels", "--batch", "urn:h:od", "--db", scratch]) }
      assert_nil status
      assert_path_exists scratch
      refute_path_exists config.links_path, "the default journal path is untouched"
    end
  end

  def test_parallels_batch_flags_require_batch
    with_parallels_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[parallels urn:h:od:1.1 --min-score 0.1]) }
      assert_equal 1, status
      assert_match(/--min-score only applies with --batch/, err)
      assert_match(/never persisted/, err, "the no-caching stance is stated, not just enforced")
    end
  end

  # -- the postings engine: nabu reuse + parallels --engine postings ----------

  def test_reuse_build_then_postings_batch_mints_the_fts_edges
    with_parallels_corpus do |config|
      out, err, status = with_config(config) { run_cli(%w[reuse build urn:h:od --workers 1 --shards 2]) }
      assert_nil status, err
      assert_match(/reuse build urn:h:od: urn_h_od\.g4 in /, out)
      assert_match(/1 anchors · \d+ wanted grams attested \(\d+ under the cap 500\) · \d+ postings/, out)
      assert_path_exists File.join(config.local_dir, "reuse", "urn_h_od.g4", "manifest.sqlite3")

      out, err, status = with_config(config) { run_cli(%w[reuse status]) }
      assert_nil status, err
      assert_match(/urn_h_od\.g4: urn:h:od · 4-grams · built \d{4}-\d{2}-\d{2}/, out)
      assert_match(/CURRENT/, out)

      out, err, status = with_config(config) do
        run_cli(%w[parallels --batch urn:h:od --engine postings --workers 1])
      end
      assert_nil status, err
      assert_match(/batch parallels over urn:h:od: 1 edge written/, out)
      assert_match(/engine postings · 1 scoring worker · one committer/, out)
      store = Nabu::Store::MinedLinks.open_readonly(config.mined_links_path)
      assert_equal [%w[urn:h:od:1.1 urn:q:full:1]], store[:links].select_map(%i[from_urn to_urn])
      assert_equal "postings", JSON.parse(store[:link_runs].first[:params_json])["engine"]
      store.disconnect
      recorded = Nabu::LinkScopes.load(config.link_scopes_path).first
      assert_equal "postings", recorded.dig("params", "engine"), "the re-mine replays on the postings engine"
    end
  end

  def test_postings_batch_without_a_store_refuses_with_the_build_command
    with_parallels_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[parallels --batch urn:h:od --engine postings]) }
      assert_equal 1, status
      assert_match(/nabu reuse build urn:h:od --gram-size 4/, err)
    end
  end

  def test_engine_flags_are_checked
    with_parallels_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[parallels --batch urn:h:od --engine fast]) }
      assert_equal 1, status
      assert_match(/--engine must be fts or postings/, err)
      _out, err, status = with_config(config) { run_cli(%w[parallels --batch urn:h:od --workers 2]) }
      assert_equal 1, status
      assert_match(/--workers only applies with --engine postings/, err)
      _out, err, status = with_config(config) { run_cli(%w[parallels urn:h:od:1.1 --engine postings]) }
      assert_equal 1, status
      assert_match(/--engine only applies with --batch/, err)
    end
  end

  # -- parallels --batch: profiles + chunks (P122-2) ---------------------------

  def test_parallels_batch_profile_loads_and_flags_override_it
    with_parallels_corpus do |config|
      out, _err, status = with_config(config) do
        run_cli(%w[parallels --batch urn:h:od --profile latin --lang grc])
      end
      assert_nil status
      assert_match(/· run 1 · profile latin/, out, "the summary names the profile")
      assert_match(/score ≥ 0\.1 · 3-grams/, out, "the profile's floor and gram size are in force")
      store = Nabu::Store::MinedLinks.open_readonly(config.mined_links_path)
      params = JSON.parse(store[:link_runs].first[:params_json])
      store.disconnect
      assert_equal %w[latin grc], params.values_at("profile", "lang"), "--lang overrides the profile's lat"
      assert_includes params["stop_tokens"], "et", "every effective parameter is provenance"
      scopes = Nabu::LinkScopes.load(config.link_scopes_path)
      assert_equal({ "lang" => "grc", "profile" => "latin" }, scopes.first["params"],
                   "the replay record keeps the profile NAME and the explicit flags")
    end
  end

  def test_parallels_batch_chunk_size_prints_one_progress_line_per_chunk
    with_parallels_corpus do |config|
      out, err, status = with_config(config) { run_cli(%w[parallels --batch h --chunk-size 1]) }
      assert_nil status
      assert_match(%r{^  chunk 1/2 · 1 anchors · \d+ candidates · 1 edges minted · 0 refreshed · \S+ · run \S+$}, err)
      assert_match(%r{^  chunk 2/2 · 1 anchors · }, err)
      assert_match(/2 of 2 chunks mined this run/, out)
      assert_equal 1, Nabu::LinkScopes.load(config.link_scopes_path).first["params"]["chunk_size"]
    end
  end

  def test_parallels_batch_unknown_profile_names_the_declared_ones
    with_parallels_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[parallels --batch urn:h:od --profile greek]) }
      assert_equal 1, status
      assert_match(/unknown reuse profile "greek" — declared: chinese, latin/, err)
    end
  end

  def test_parallels_batch_only_flags_are_refused_interactively
    with_parallels_corpus do |config|
      %w[--profile=latin --chunk-size=5 --gram-size=3 --restart].each do |flag|
        _out, err, status = with_config(config) { run_cli(["parallels", "urn:h:od:1.1", flag]) }
        assert_equal 1, status, flag
        assert_match(/only applies with --batch/, err)
      end
    end
  end

  def test_links_reads_both_directions_with_resolution_and_provenance
    with_parallels_corpus do |config|
      with_config(config) { run_cli(%w[parallels --batch urn:h:od]) }
      out, _err, status = with_config(config) { run_cli(%w[links urn:q:full:1]) }
      assert_nil status
      assert_match(/links of urn:q:full:1 — urn:q:full/, out)
      assert_match(/parallel \(1\):/, out, "edges group by kind")
      assert_match(/← urn:h:od:1\.1 — urn:h:od \[grc\]  score \d/, out,
                   "the incoming edge resolves its counterpart to title\\/language")
      footer = "1 edge · mined layer run 1: parallels over urn:h:od " \
               "(min_score 0.05, per_anchor 5, gram_size 4, candidate_pool 300) · " \
               "mined #{Time.now.strftime('%Y-%m-%d')}"
      assert_includes out, footer, "the provenance footer cites the producer run, its EFFECTIVE params, " \
                                   "and the mined layer's date"

      anchor_side, = with_config(config) { run_cli(%w[links urn:h:od:1.1]) }
      assert_match(/→ urn:q:full:1/, anchor_side, "the same edge reads outgoing from its anchor")
    end
  end

  def test_links_long_lifts_the_per_kind_truncation
    with_parallels_corpus do |config|
      journal = Nabu::Store::LinksJournal.open!(config.links_path)
      run_id = Nabu::Store::LinksJournal.record_run!(
        journal, producer: "parallels", scope: "urn:h", params: {}, code_version: "t/1"
      )
      12.times do |i|
        Nabu::Store::LinksJournal.write_edge!(journal, from_urn: "urn:h:od:1.1", to_urn: "urn:z:#{i}",
                                                       kind: "parallel", score: 1.0, run_id: run_id)
      end
      journal.disconnect
      compact, _err, status = with_config(config) { run_cli(%w[links urn:h:od:1.1]) }
      assert_nil status
      assert_match(/… and 2 more \(--long lists all\)/, compact)
      assert_match(/\(not in catalog\)/, compact, "unresolvable counterparts are flagged, not hidden")
      long, = with_config(config) { run_cli(%w[links urn:h:od:1.1 --long]) }
      refute_match(/… and \d+ more/, long)
      assert_match(/urn:z:11/, long, "--long lists every edge")
    end
  end

  def test_links_unknown_urn_exits_one
    with_parallels_corpus do |config|
      with_config(config) { run_cli(%w[parallels --batch urn:h:od]) }
      _out, err, status = with_config(config) { run_cli(%w[links urn:no:such]) }
      assert_equal 1, status
      assert_match(/links: unknown urn urn:no:such/, err)
    end
  end

  def test_links_without_a_journal_is_a_state_not_an_error
    with_parallels_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[links urn:h:od:1.1]) }
      assert_nil status
      assert_match(/no links journal yet/, out)
      assert_match(/parallels --batch/, out, "the empty state teaches the producer")
    end
  end

  def test_help_links_documents_directions_provenance_and_long
    out, _err, _status = run_cli(%w[help links])
    assert_match(/BOTH directions/, out)
    assert_match(/provenance/, out)
    assert_match(/--long/, out)
    assert_match(/rebuild/, out, "the rebuild-survival promise is documented")
    assert_match(/Examples:/, out)
  end

  def test_show_footer_lists_linked_counts_only_when_edges_exist
    with_parallels_corpus do |config|
      before, = with_config(config) { run_cli(%w[show urn:h:od:1.1]) }
      refute_match(/linked:/, before, "no journal → zero-signal silence")

      with_config(config) { run_cli(%w[parallels --batch urn:h:od]) }
      after, _err, status = with_config(config) { run_cli(%w[show urn:h:od:1.1]) }
      assert_nil status
      assert_match(/^  linked: 1 parallel$/, after)

      unlinked, = with_config(config) { run_cli(%w[show urn:h:od]) }
      refute_match(/linked:/, unlinked, "a urn without edges stays silent even with a journal present")
    end
  end

  # -- the mined layers' verbs (the cost law) ----------------------------------

  def test_links_mine_re_mines_a_recorded_heavy_scope_into_the_store
    with_parallels_corpus do |config|
      with_config(config) { run_cli(%w[parallels --batch urn:h:od]) }
      out, _err, status = with_config(config) { run_cli(%w[links mine urn:h:od]) }
      assert_nil status
      assert_match(/links mine: parallels urn:h:od — 1 edges in .* · self-check: inputs unchanged, edges reproduced/,
                   out, "the mine command re-runs the recorded params and checks itself")
      refute_path_exists config.links_path, "a heavy mine never writes the rebuild's journal"
    end
  end

  # `links mine --stale` composes `links mine SCOPE`: the per-layer mine
  # (#mine_layer) is the seam stubbed here — only the selection is real.
  def with_stubbed_mine_layer
    mined = []
    original = Nabu::CLI.instance_method(:mine_layer)
    Nabu::CLI.send(:define_method, :mine_layer) { |scope, **| mined << scope["scope"] }
    yield mined
  ensure
    Nabu::CLI.send(:define_method, :mine_layer, original)
    Nabu::CLI.send(:private, :mine_layer)
  end

  def test_links_mine_stale_re_mines_only_the_stale_recorded_layers
    with_parallels_corpus do |config|
      with_config(config) { run_cli(%w[parallels --batch urn:h:od]) }
      with_stubbed_mine_layer do |mined|
        out, _err, status = with_config(config) { run_cli(%w[links mine --stale]) }
        assert_nil status
        assert_match(/links mine --stale: 0 of 1 recorded heavy layer\(s\) stale/, out)
        assert_match(/parallels urn:h:od — current, skipped/, out)
        assert_empty mined, "a current layer is never re-mined"

        catalog = Nabu::Store.connect(config.catalog_path)
        catalog[:sources].where(slug: "h").update(last_ingest_identity: "re-ingested")
        catalog[:passages].where(urn: "urn:h:od:1.1").update(revision: 2)
        catalog.disconnect
        out, _err, status = with_config(config) { run_cli(%w[links mine --stale]) }
        assert_nil status
        assert_match(/1 of 1 recorded heavy layer\(s\) stale/, out)
        assert_match(/parallels urn:h:od — stale \(member slice moved: h\), re-mine ≈ [\d.]+s, measured/, out)
        assert_match(%r{\[1/1\] re-mining parallels urn:h:od}, out)
        assert_equal %w[urn:h:od], mined
      end
    end
  end

  def test_links_mine_stale_skips_a_recorded_scope_never_mined
    with_parallels_corpus do |config|
      Nabu::LinkScopes.record!(config.link_scopes_path, producer: "parallels", scope: "urn:h:od", params: {})
      with_stubbed_mine_layer do |mined|
        out, _err, status = with_config(config) { run_cli(%w[links mine --stale]) }
        assert_nil status
        assert_match(/parallels urn:h:od — never mined, skipped \(`nabu links mine urn:h:od` mines it\)/, out)
        assert_empty mined
      end
    end
  end

  def test_links_mine_refuses_an_unrecorded_scope
    with_parallels_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[links mine nope]) }
      assert_equal 1, status
      assert_match(/no recorded heavy scope "nope"/, err)
    end
  end

  def test_links_migrate_mined_moves_heavy_runs_out_of_the_journal
    with_parallels_corpus do |config|
      # A pre-split journal: a parallels run sitting in db/links.sqlite3.
      with_config(config) { run_cli(["parallels", "--batch", "urn:h:od", "--db", config.links_path]) }
      dry, _err, status = with_config(config) { run_cli(%w[links migrate-mined --dry-run]) }
      assert_nil status
      assert_match(/dry run — nothing written\): 1 heavy run\(s\)/, dry)
      assert_match(/would move: parallels urn:h:od/, dry)
      refute_path_exists config.mined_links_path, "a dry run writes nothing"
      out, = with_config(config) { run_cli(%w[links migrate-mined]) }
      assert_match(/moved: parallels urn:h:od/, out)
      assert_match(/journal heavy edges 1 → 0 · mined store edges 0 → 1/, out, "counts before and after, both sides")
      again, = with_config(config) { run_cli(%w[links migrate-mined]) }
      assert_match(/: 0 heavy run\(s\)/, again, "idempotent: nothing left to move")
      linked, = with_config(config) { run_cli(%w[links urn:h:od:1.1]) }
      assert_match(/mined layer run 1: parallels/, linked, "readers see the moved layer")
    end
  end

  # -- formulas --batch + cognates --batch (P16-2 producers) ------------------

  def test_formulas_batch_persists_the_star_and_names_its_knobs
    with_formulas_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[formulas --batch aspr]) }
      assert_nil status, "a successful batch exits 0"
      assert_match(/batch formulas over aspr: 3 edges written · run 1/, out)
      assert_match(/1 formula persisted as stars \(top 200 by rank of 1 recurring ≥3× 4-grams\)/, out,
                   "the summary names every pruning knob — no silent caps")
      journal = Nabu::Store::LinksJournal.open_readonly(config.links_path)
      edges = journal[:links].order(:to_urn).all
      assert_equal %w[urn:nabu:aspr:riddle:0] * 3, edges.map { |e| e[:from_urn] },
                   "the star hub is the first locus in urn order"
      assert_equal ["saga hwaet ic hatte"], edges.map { |e| e[:detail] }.uniq
      assert_equal %w[formula], edges.map { |e| e[:kind] }.uniq
      journal.disconnect
    end
  end

  def test_formulas_batch_rerun_reports_the_superseded_run
    with_formulas_corpus do |config|
      with_config(config) { run_cli(%w[formulas --batch aspr]) }
      out, _err, status = with_config(config) { run_cli(%w[formulas --batch aspr]) }
      assert_nil status
      assert_match(/superseded 1 prior run \(3 edges\)/, out)
      journal = Nabu::Store::LinksJournal.open_readonly(config.links_path)
      assert_equal [3, 1], [journal[:links].count, journal[:link_runs].count], "rerun is idempotent"
      journal.disconnect
    end
  end

  def test_formulas_batch_db_override_writes_the_journal_elsewhere
    with_formulas_corpus do |config|
      scratch = File.join(config.db_dir, "scratch-links.sqlite3")
      _out, _err, status = with_config(config) { run_cli(["formulas", "--batch", "aspr", "--db", scratch]) }
      assert_nil status
      assert_path_exists scratch
      refute_path_exists config.links_path, "the default journal path is untouched"
    end
  end

  def test_formulas_batch_flags_require_batch
    with_formulas_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[formulas aspr --max-formulas 10]) }
      assert_equal 1, status
      assert_match(/--max-formulas only applies with --batch/, err)
      assert_match(/never persisted/, err, "the no-caching stance is stated — consistent with parallels")
    end
  end

  def test_cognates_batch_persists_the_meets_and_links_reads_them_back
    with_cognates_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[cognates --batch nt]) }
      assert_nil status, "a successful batch exits 0"
      assert_match(/batch cognates over nt: 3 edges written · run 1/, out)
      assert_match(/3 verse-root groups/, out)

      links, _err2, links_status = with_config(config) { run_cli(%w[links urn:nabu:test:grc-nt:1]) }
      assert_nil links_status
      assert_match(/cognate \(1\):/, links, "edges group under their kind")
      assert_match(/urn:nabu:test:marianus:1 — Codex Marianus \[chu\]  MARK 1\.1 · \*bʰeh₂g- \[ine-pro\]/,
                   links, "a cognate edge shows its meet: ref · root [shelf]")
      refute_match(/score/, links, "a cognate's score merely counts the roots its detail lists")
      assert_match(/run 1: cognates over nt/, links, "the provenance footer cites the producer")

      # P17-3: the loan verdict rides the persisted meet — the got×chu pair
      # at *hlaibaz names the flagged witness language per edge.
      loan_links, _err3, = with_config(config) { run_cli(%w[links urn:nabu:test:gothic:1]) }
      assert_match(/JOHN 13\.18 · \*hlaibaz \[gem-pro\] \(loan: chu\)/, loan_links,
                   "the batch detail states the loan, not just the shelf")
    end
  end

  def test_cognates_batch_langs_ride_the_run_params
    with_cognates_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[cognates --batch nt --langs grc,chu]) }
      assert_nil status
      assert_match(/batch cognates over nt \[grc×chu\]: 1 edge written/, out)
      journal = Nabu::Store::LinksJournal.open_readonly(config.links_path)
      assert_equal({ "kind" => "cognate", "langs" => %w[grc chu] },
                   JSON.parse(journal[:link_runs].first[:params_json]))
      journal.disconnect

      links, = with_config(config) { run_cli(%w[links urn:nabu:test:grc-nt:1]) }
      assert_match(/cognates over nt \(langs grc,chu\)/, links,
                   "array params render comma-joined in the provenance footer")
    end
  end

  def test_cognates_batch_takes_a_work_id_and_db_requires_batch
    with_cognates_corpus do |config|
      _out, err, status = with_config(config) { run_cli(["cognates", "--batch", "MARK 1.1"]) }
      assert_equal 1, status
      assert_match(/registered work id/, err)

      _out2, err2, status2 = with_config(config) { run_cli(["cognates", "nt", "--db", "/tmp/x.sqlite3"]) }
      assert_equal 1, status2
      assert_match(/--db only applies with --batch/, err2)
    end
  end

  def test_links_renders_a_formula_edge_with_its_gram_and_count
    with_formulas_corpus do |config|
      with_config(config) { run_cli(%w[formulas --batch aspr]) }
      out, _err, status = with_config(config) { run_cli(%w[links urn:nabu:aspr:riddle:2]) }
      assert_nil status
      assert_match(/formula \(1\):/, out)
      assert_match(/← urn:nabu:aspr:riddle:0 — Riddles \[ang\]  “saga hwaet ic hatte”  ×4/, out,
                   "a locus shows WHICH refrain ties it to the hub and how strongly — not a bare score")
      hub, = with_config(config) { run_cli(%w[links urn:nabu:aspr:riddle:0]) }
      assert_match(/formula \(3\):/, hub, "the hub fans out every other locus")
    end
  end

  def test_links_groups_mixed_kinds_and_show_footer_counts_them_with_zero_suppression
    with_formulas_corpus do |config|
      with_config(config) { run_cli(%w[formulas --batch aspr]) }
      journal = Nabu::Store::LinksJournal.open!(config.links_path)
      run_id = Nabu::Store::LinksJournal.record_run!(
        journal, producer: "parallels", scope: "aspr", params: {}, code_version: "t/1"
      )
      Nabu::Store::LinksJournal.write_edge!(journal, from_urn: "urn:nabu:aspr:riddle:1",
                                                     to_urn: "urn:z:1", kind: "parallel",
                                                     score: 0.4, run_id: run_id)
      journal.disconnect

      links, = with_config(config) { run_cli(%w[links urn:nabu:aspr:riddle:1]) }
      assert_match(/formula \(1\):.*parallel \(1\):/m, links, "kinds render as separate groups")
      assert_match(/score 0\.40/, links, "the parallel edge keeps its rarity score")

      mixed, = with_config(config) { run_cli(%w[show urn:nabu:aspr:riddle:1]) }
      assert_match(/^  linked: 1 formula, 1 parallel$/, mixed,
                   "the footer counts each kind present and suppresses absent kinds")
      single, = with_config(config) { run_cli(%w[show urn:nabu:aspr:riddle:2]) }
      assert_match(/^  linked: 1 formula$/, single)
    end
  end

  def test_help_formulas_and_cognates_document_batch
    formulas_help, = run_cli(%w[help formulas])
    assert_match(/--batch/, formulas_help)
    assert_match(/STAR/, formulas_help, "the edge-shape verdict is documented where the flag lives")
    cognates_help, = run_cli(%w[help cognates])
    assert_match(/--batch/, cognates_help)
    assert_match(/shelf rides every edge/, cognates_help, "the meet-provenance stance is documented")
  end

  # -- show (P4-3) ---------------------------------------------------------

  def test_show_passage_prints_text_document_and_provenance
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:test_adapter:one:1]) }
      assert_nil status, "a resolved urn exits 0"
      assert_match(/urn:nabu:test_adapter:one:1 \[grc\]/, out)
      assert_match(/μῆνιν/, out, "the pristine passage text is shown")
      assert_match(/document: urn:nabu:test_adapter:one/, out)
      assert_match(/provenance:/, out)
      assert_match(/loaded/, out, "the loader's provenance event is listed")
      assert_match(/^ {4}\d{4}-\d{2}-\d{2}  loaded/, out, "the provenance stamp is a date")
      refute_match(/ [+-]\d{4}\b|\d{2}:\d{2}:\d{2}/, out, "no clock time and no zone offset")
    end
  end

  def test_show_document_lists_passages_as_suffixes
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:test_adapter:one]) }
      assert_nil status
      assert_match(/passages \(2\):/, out)
      assert_match(/^ +:1  /, out, "passage lines carry only the suffix relative to the document urn")
      assert_match(/^ +:2  /, out)
      refute_match(/^ +urn:nabu:test_adapter:one:1\b/, out,
                   "the document urn is printed once in the header, not per line")
    end
  end

  def test_show_document_full_urn_flag_restores_absolute_urns
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:test_adapter:one --full-urn]) }
      assert_nil status
      assert_match(/^ +urn:nabu:test_adapter:one:1\b/, out)
      assert_match(/^ +urn:nabu:test_adapter:one:2\b/, out)
    end
  end

  def test_show_unknown_urn_exits_one
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[show urn:nabu:test_adapter:nope]) }
      assert_equal 1, status
      assert_match(/urn not found/i, err)
    end
  end

  # -- show --segmented (P54-2) ----------------------------------------------
  # Tibetan rows render word-broken through the Nabu::TibetanWords seam over
  # the synced nabu-data module: tokens verbatim (trailing tsheg kept), one
  # space at each word boundary — the original text with spaces inserted.
  # The expected split is the fixture's published gold of the buston opening.

  BUSTON_OPENING = "བདེ་བར་གཤེགས་པའི་"
  BUSTON_SEGMENTED = "བདེ་བ ར་ གཤེགས་པ འི་"

  def test_show_segmented_renders_word_boundaries_for_a_tibetan_passage
    with_tibetan_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:x:bu:1 --segmented]) }
      assert_nil status
      assert_includes out, BUSTON_SEGMENTED, "the passage text renders with word boundaries"
      refute_match(/segmentation:/, out, "an applicable row carries no note")
    end
  end

  def test_show_segmented_renders_document_grain_lines_too
    with_tibetan_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:x:bu --segmented]) }
      assert_nil status
      assert_includes out, BUSTON_SEGMENTED, "document listings segment each passage line"
    end
  end

  def test_show_without_the_flag_stays_byte_identical_plain_text
    with_tibetan_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:x:bu:1]) }
      assert_nil status
      assert_includes out, BUSTON_OPENING
      refute_includes out, BUSTON_SEGMENTED
      refute_match(/segmentation:/, out)
    end
  end

  def test_show_segmented_off_language_prints_plain_text_plus_one_honest_note
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:test_adapter:one:1 --segmented]) }
      assert_nil status
      assert_match(/μῆνιν/, out, "the plain output still serves")
      assert_includes out, "segmentation: only for Tibetan-language texts (this row: grc)"
    end
  end

  def test_show_segmented_without_the_dataset_prints_plain_text_plus_the_sync_hint
    with_tibetan_corpus(synced: false) do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:x:bu:1 --segmented]) }
      assert_nil status
      assert_includes out, BUSTON_OPENING, "the plain output still serves"
      assert_includes out, "segmentation: nabu-data module not synced — run: nabu sync nabu-data"
    end
  end

  # -- show --random (P11-9) -------------------------------------------------

  def test_show_random_prints_a_passage_in_the_standard_layout
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show --random]) }
      assert_nil status, "a random draw over a non-empty corpus exits 0"
      assert_match(/urn:nabu:test_adapter:\w+:\d+ \[grc\]/, out, "a passage urn + language header")
      assert_match(/document: urn:nabu:test_adapter:/, out, "the standard show layout, document line")
      assert_match(/provenance:/, out, "the full provenance trail, as `show <urn>` renders it")
    end
  end

  def test_show_random_count_bounds_the_number_of_passages
    with_indexed_corpus do |config|
      # The fixture corpus holds three live passages; --count 3 shows all three.
      out, _err, status = with_config(config) { run_cli(%w[show --random --count 3]) }
      assert_nil status
      headers = out.scan(/^urn:nabu:test_adapter:/).length
      assert_equal 3, headers, "three passages, three headers"
    end
  end

  def test_show_random_scopes_to_a_source
    with_indexed_corpus do |config|
      # The fixture source's slug is "corpus" (the sources.yml key); its adapter
      # mints urn:nabu:test_adapter:… passage urns.
      out, _err, status = with_config(config) { run_cli(%w[show --random --source corpus --count 3]) }
      assert_nil status
      headers = out.scan(/^urn:\S+/)
      refute_empty headers
      assert(headers.all? { |urn| urn.start_with?("urn:nabu:test_adapter") },
             "every drawn passage belongs to the scoped source")
    end
  end

  def test_show_random_unknown_source_exits_one
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[show --random --source nope]) }
      assert_equal 1, status
      assert_match(/unknown source "nope"/, err)
    end
  end

  def test_show_random_rejects_a_urn
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[show --random urn:nabu:test_adapter:one:1]) }
      assert_equal 1, status
      assert_match(/--random takes no urn/, err)
    end
  end

  def test_show_source_without_random_exits_one
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[show urn:nabu:test_adapter:one:1 --source test_adapter]) }
      assert_equal 1, status
      assert_match(/--source requires --random/, err)
    end
  end

  # -- P44-r1: --random --lang (the multi-lang eyeball) ----------------------

  def test_show_random_scopes_to_a_language
    with_list_corpus do |config|
      # shelf holds grc (alpha) and lat (beta) passages; --lang draws one only.
      out, _err, status = with_config(config) do
        run_cli(%w[show --random --source shelf --lang grc --count 5])
      end
      assert_nil status
      urns = out.scan(/^urn:\S+/)
      refute_empty urns, "grc has visible passages to draw"
      assert(urns.all? { |urn| urn.start_with?("urn:nabu:shelf:alpha") },
             "every draw is a grc passage (alpha), never the lat beta")
      assert_match(/\[grc\]/, out)
      refute_match(/\[lat\]/, out)
    end
  end

  def test_show_random_language_with_nothing_visible_is_an_honest_note
    with_list_corpus do |config|
      out, _err, status = with_config(config) do
        run_cli(%w[show --random --source shelf --lang cop])
      end
      assert_nil status, "an empty scope is an honest note, not an error"
      assert_match(/no passages to show in source shelf in cop/, out)
    end
  end

  def test_show_lang_without_random_exits_one
    with_list_corpus do |config|
      _out, err, status = with_config(config) do
        run_cli(%w[show urn:nabu:shelf:alpha:1 --lang grc])
      end
      assert_equal 1, status
      assert_match(/--lang restricts --random draws/, err)
    end
  end

  # -- show ranges (P7-6) ----------------------------------------------------

  def test_show_range_lists_the_slice_as_suffixes_with_an_honest_count
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:test_adapter:one:1-1]) }
      assert_nil status, "a resolved range exits 0"
      assert_match(/urn:nabu:test_adapter:one\b/, out, "the document header names the document urn")
      assert_match(/1 of 2 passages/, out, "the honest [N of M] note")
      assert_match(/^ +:1  /, out, "slice lines carry only the :suffix")
      refute_match(/^ +:2  /, out, "the slice excludes passages outside the range")
    end
  end

  def test_show_range_full_urn_restores_absolute_urns
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:test_adapter:one:1-2 --full-urn]) }
      assert_nil status
      assert_match(/^ +urn:nabu:test_adapter:one:1\b/, out)
      assert_match(/^ +urn:nabu:test_adapter:one:2\b/, out)
    end
  end

  def test_show_range_endpoint_not_found_exits_one_naming_the_endpoint
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[show urn:nabu:test_adapter:one:1-99]) }
      assert_equal 1, status
      assert_match(/range end not found/i, err)
      assert_match(/urn:nabu:test_adapter:one:99/, err)
    end
  end

  def test_show_reversed_range_exits_one
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[show urn:nabu:test_adapter:one:2-1]) }
      assert_equal 1, status
      assert_match(/reversed/i, err)
    end
  end

  def test_show_parallel_composes_with_a_range
    with_parallel_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["show", "#{GRC_URN}:1-2", "--parallel"]) }
      assert_nil status
      # eng :1 owns grc :1 and :2 as ONE block; :3 is outside the slice.
      assert_match(/0 paired, 1 block covering 2 lines, 0 grc only, 0 eng only/, out)
      assert_match(/grc {2}μῆνιν/, out)
      assert_match(/grc {2}ἄειδε/, out, "the whole span shows, not just the anchor line")
      assert_match(/eng \[:1 — covers :1–:2\]/, out, "the block is labeled by its coverage")
      assert_match(/Wrath/, out)
      refute_match(/θεά/, out, ":3 is outside the slice")
    end
  end

  # -- show --parallel cross-source (P48-r2, the Kangyur↔84000 folio pairing) --

  def test_show_parallel_pairs_cross_source_over_a_translation_edge
    with_buddhist_corpus do |config|
      out, _err, status =
        with_config(config) { run_cli(%w[show urn:nabu:derge-kangyur:toh846a:3b --parallel]) }
      assert_nil status, "the runbook shape works out of the gate — no new flag"
      assert_match(/parallel: urn:nabu:e84000:toh846a — The Threefold Ritual \[en\]/, out)
      assert_match(/xct {2}ཀ/, out, "the woodblock lines render first")
      assert_match(/en \[:1\.1–:1\.2 — covers :3b\.1–:3b\.6\]/, out,
                   "the covering chunks render once, coverage-labeled in the Degé numbering")
      assert_match(/Brahmā, great king Śakra\. Bali, the leader\./, out)
    end
  end

  def test_show_parallel_names_the_language_the_translation_edge_serves
    with_buddhist_corpus do |config|
      _out, err, status =
        with_config(config) { run_cli(%w[show urn:nabu:derge-kangyur:toh846a --parallel lat]) }
      assert_equal 1, status
      assert_match(/try --parallel en/, err, "the honest error names the language that would work")
    end
  end

  # -- show --parallel (P7-4, span-grouped P8-1b) ----------------------------

  # OSHB Gen 1:1 / TOROT zogr exactly as the parsers store them (P27-0
  # display pins, exercised end-to-end through the CLI; see display_test.rb).
  HBO_GEN_1_1 = "בְּרֵאשִׁ֖ית בָּרָ֣א אֱלֹהִ֑ים אֵ֥ת הַשָּׁמַ֖יִם וְאֵ֥ת הָאָֽרֶץ׃"
  HBO_GEN_1_1_NO_CANT = "בְּרֵאשִׁית בָּרָא אֱלֹהִים אֵת הַשָּׁמַיִם וְאֵת הָאָֽרֶץ׃"
  HBO_GEN_1_1_CONSONANTAL = "בראשית ברא אלהים את השמים ואת הארץ׃"
  CHU_ZOGR = "тъ васъ крьститъ дх҃омь ст҃ъꙇмь ꙇ огн҄емь·"

  # The corph token-language shape (P7-5 "tokens" contract): a Latin gloss
  # word inside an Old Irish sentence, one untagged token (P27-2 coloring).
  CORPH_TOKENS = {
    "tokens" => [
      { "form" => "amail", "lang" => "sga" },
      { "form" => "rongab" },
      { "form" => "grammatica", "lang" => "lat" }
    ]
  }.freeze
  CHU_ZOGR_NO_TITLA = "тъ васъ крьститъ дхомь стъꙇмь ꙇ огн҄емь·"
  RLI = "⁧"
  PDI = "⁩"

  GRC_URN = "urn:cts:greekLit:tg1.w1.perseus-grc2"
  ENG_URN = "urn:cts:greekLit:tg1.w1.perseus-eng2"
  POLYGLOTTA = "urn:nabu:polyglotta-tlb:v1175"

  # A verse-for-verse translation renders byte-identically to pre-P8-1b: every
  # anchor is a 1:1 pair, no blocks clause, the compact two-line pair form.
  def test_show_parallel_verse_output_is_byte_identical_to_the_pair_form
    with_verse_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["show", GRC_URN, "--parallel"]) }
      assert_nil status
      expected = <<~OUT
        #{GRC_URN} — Iliad [grc]
          parallel: #{ENG_URN} — Iliad [eng]
          aligned by citation: 3 paired, 0 grc only, 0 eng only
          :1
            grc  μῆνιν
            eng  Wrath
          :2
            grc  ἄειδε
            eng  sing
          :3
            grc  θεά
            eng  goddess
      OUT
      assert_equal expected, out
    end
  end

  # A card-cited coarse translation: the whole span of original lines, then the
  # translation block ONCE with its coverage label — no wall of dashes.
  def test_show_parallel_full_document_coarse_render
    with_card_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["show", GRC_URN, "--parallel"]) }
      assert_nil status
      assert_match(/aligned by citation: 0 paired, 2 blocks covering 8 lines, 0 grc only, 0 eng only/, out)
      assert_match(/eng \[:1\.1 — covers :1\.1–:1\.4\]\n {4}Block one/, out)
      assert_match(/eng \[:1\.5 — covers :1\.5–:1\.8\]\n {4}Block two/, out)
      assert_match(/^ +:1\.4\n {4}grc {2}grc4$/, out, "each owned original line is shown once, suffix-labeled")
      refute_match(/eng {2}—/, out, "no per-line dashes under a coarse block")
    end
  end

  def test_show_parallel_mid_card_range_clips_with_a_note
    with_card_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["show", "#{GRC_URN}:1.2-1.3", "--parallel"]) }
      assert_nil status
      assert_match(/0 paired, 1 block covering 2 lines/, out)
      assert_match(/eng \[:1\.1 — covers :1\.1–:1\.4; range shows :1\.2–:1\.3\]/, out)
      assert_match(/grc {2}grc2/, out)
      refute_match(/grc1|grc4/, out, "only the in-slice originals are listed")
    end
  end

  # The regression the owner hit: a range that STARTS inside a card — the
  # owning anchor lies outside the slice, yet the block still renders (it used
  # to dash every line).
  def test_show_parallel_range_starting_inside_a_card_still_shows_the_block
    with_card_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["show", "#{GRC_URN}:1.3-1.6", "--parallel"]) }
      assert_nil status
      assert_match(/eng \[:1\.1 — covers :1\.1–:1\.4; range shows :1\.3–:1\.4\]\n {4}Block one/, out,
                   "the card anchored at 1.1 (outside the slice) still renders its block")
      assert_match(/eng \[:1\.5 — covers :1\.5–:1\.8; range shows :1\.5–:1\.6\]\n {4}Block two/, out)
      refute_match(/eng {2}—/, out)
    end
  end

  def test_show_parallel_takes_an_explicit_language
    with_parallel_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["show", ENG_URN, "--parallel", "grc"]) }
      assert_nil status
      assert_match(/#{Regexp.escape(GRC_URN)}/, out)
      assert_match(/grc {2}ἄειδε/, out, "grc :2, absent from the eng original, stays one-sided")
    end
  end

  def test_show_parallel_passage_urn_scopes_to_the_owning_block
    with_parallel_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["show", "#{GRC_URN}:1", "--parallel"]) }
      assert_nil status
      assert_match(/grc {2}μῆνιν/, out)
      assert_match(/eng \[:1 — covers :1–:2; range shows :1–:1\]/, out, "the owning block, clipped to the line")
      assert_match(/Wrath/, out)
      refute_match(/ἄειδε/, out, "a passage urn shows only its own line of the block")
    end
  end

  def test_show_parallel_full_urn_restores_absolute_row_labels
    with_parallel_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["show", GRC_URN, "--parallel", "eng", "--full-urn"]) }
      assert_nil status
      assert_match(/^ +#{Regexp.escape("#{GRC_URN}:1")}$/, out)
    end
  end

  def test_show_parallel_without_a_sibling_exits_one_naming_the_language
    with_parallel_corpus do |config|
      _out, err, status = with_config(config) { run_cli(["show", GRC_URN, "--parallel", "lat"]) }
      assert_equal 1, status
      assert_match(/no lat parallel edition/i, err)
    end
  end

  def test_show_parallel_without_a_sibling_names_the_languages_held
    with_parallel_corpus do |config|
      _out, err, status = with_config(config) { run_cli(["show", GRC_URN, "--parallel", "lat"]) }
      assert_equal 1, status
      assert_match(/held in: eng/, err, "the error offers the language that is there")
    end
  end

  # An aligned multi-version text with no English (the Polyglotta's Heart
  # Sūtra): --parallel with no language named shows the first language the
  # work is held in and names the others, instead of asking for English.
  def test_show_parallel_with_no_language_named_falls_back_to_a_held_language
    with_polyglotta_corpus do |config|
      out, err, status = with_config(config) { run_cli(["show", "#{POLYGLOTTA}-lzh2:8", "--parallel"]) }
      assert_nil status, "stderr: #{err}"
      assert_match(/parallel: #{Regexp.escape("#{POLYGLOTTA}-san3")}/, out)
      assert_match(/rūpaṃ śūnyatā/, out)
      assert_match(/also held: xct-Latn; --parallel LANG shows one/, out)
    end
  end

  def test_show_parallel_unknown_urn_exits_one
    with_parallel_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[show urn:cts:greekLit:tg1.w1.nope --parallel]) }
      assert_equal 1, status
      assert_match(/urn not found/i, err)
    end
  end

  # -- align (P11-3) ---------------------------------------------------------

  def test_align_renders_a_verse_across_witnesses_with_license_labels
    with_aligned_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK", "2.3"]) }
      assert_nil status, "an attested ref exits 0"
      assert_match(/MARK 2\.3 — New Testament/, out)
      assert_match(/greek-nt — Greek NT \[grc\] {3}license: nc/, out)
      assert_match(/marianus — Codex Marianus \[chu\] {3}license: nc/, out)
      assert_match(/παραλυτικὸν/, out)
      assert_match(/носѧште/, out)
      assert(out.index("παραλυτικὸν") < out.index("носѧште"),
             "witnesses render in registry order")
      assert_match(/2 of 2 witnesses/, out)
    end
  end

  def test_align_shows_the_hebrew_witness_at_its_native_ref_with_a_numbering_label
    registry = <<~YAML
      psalms:
        title: "Psalms"
        witnesses:
          - label: LXX
            extractor: cts-verse
            documents:
              PSA: urn:cts:greekLit:tlg0527.tlg027.1st1K-grc1
          - label: WEB (English)
            extractor: cts-verse
            numbering:
              system: "Hebrew (Masoretic)"
              ranges:
                - { from: 11, to: 113, shift: -1 }
            documents:
              PSA: urn:nabu:eng-web:psa
    YAML
    with_psalms_corpus(registry) do |config|
      out, _err, status = with_config(config) { run_cli(["align", "PSA", "22.1"]) }
      assert_nil status, "an attested ref exits 0"
      assert_match(/PSA 22\.1 — Psalms/, out)
      assert_match(/ποιμαίνει/, out, "the Greek witness at the work ref")
      assert_match(/Hebrew \(Masoretic\) numbering/, out, "the WEB column is flagged as remapped")
      assert_match(/\[Hebrew \(Masoretic\): PSA 23\.1\]/, out, "and shows its native Hebrew ref")
      assert_match(/shepherd/, out)
    end
  end

  def test_align_normalizes_the_query_ref
    with_aligned_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["align", "mark", "2:3"]) }
      assert_nil status
      assert_match(/MARK 2\.3/, out)
    end
  end

  def test_align_pivots_from_a_passage_urn
    with_aligned_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[align urn:nabu:proiel:marianus:1]) }
      assert_nil status
      assert_match(/MARK 2\.3/, out)
      assert_match(/παραλυτικὸν/, out)
    end
  end

  def test_align_unattested_ref_reads_honestly_and_exits_zero
    with_aligned_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["align", "JOHN", "1.1"]) }
      assert_nil status, "an all-absent ref is a result, not an error"
      assert_match(/0 of 2 witnesses/, out)
      assert_match(/not attested/, out)
    end
  end

  # The per-witness miss blocks below render under --long: compact folds
  # them into the summary line (test_align_single_verse_folds_…).
  def test_align_unsynced_witness_reads_not_synced
    with_aligned_corpus(extra_witness: "urn:nabu:proiel:wscp") do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK", "2.3", "--long"]) }
      assert_nil status
      assert_match(/wscp — not synced/, out)
      assert_match(/2 of 3 witnesses/, out)
    end
  end

  # P11-5: a multi-document (cts-verse) witness that misses the ref heads its
  # column with the label alone — no arbitrary book title.
  def test_align_multi_document_witness_miss_renders_label_without_a_title
    registry = <<~YAML
      nt:
        witnesses:
          - document: urn:nabu:proiel:greek-nt
          - label: verses
            extractor: cts-verse
            documents:
              MARK: urn:nabu:proiel:marianus
              JOHN: urn:nabu:sblgnt:john
    YAML
    with_aligned_corpus(registry: registry) do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK", "2.3", "--long"]) }
      assert_nil status
      assert_match(/^verses \[chu\] {3}license: nc/, out)
      assert_match(/not attested/, out)
      assert_match(/1 of 2 witnesses/, out)
    end
  end

  # …and when the multi-document witness does not even map the queried ref's
  # book, the not-synced note phrases the miss neutrally (no unrelated urn).
  def test_align_not_synced_multi_document_witness_with_unmapped_book_reads_neutrally
    registry = <<~YAML
      nt:
        witnesses:
          - document: urn:nabu:proiel:greek-nt
          - document: urn:nabu:proiel:marianus
          - label: verses
            extractor: cts-verse
            documents:
              JOHN: urn:nabu:sblgnt:john
              ACTS: urn:nabu:sblgnt:acts
    YAML
    with_aligned_corpus(registry: registry) do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK", "2.3", "--long"]) }
      assert_nil status
      assert_match(/verses — not synced \(its registered documents are not in the catalog\)/, out)
      refute_match(/urn:nabu:sblgnt/, out, "no unrelated book urn is named")
    end
  end

  # The single-verse fold (the 189-manuscript nt hub, most witnesses absent
  # at any verse): witnesses with nothing to show collapse into the range
  # view's summary line — named and grouped by reason, never silently
  # dropped — so the attesting rows stay readable. --long restores the full
  # per-witness listing.
  FOLD_REGISTRY = <<~YAML
    nt:
      witnesses:
        - document: urn:nabu:proiel:greek-nt
        - label: verses
          extractor: cts-verse
          documents:
            MARK: urn:nabu:proiel:marianus
        - document: urn:nabu:proiel:wscp
  YAML

  def test_align_single_verse_folds_absent_witnesses_into_one_summary_line
    with_aligned_corpus(registry: FOLD_REGISTRY) do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK", "2.3"]) }
      assert_nil status
      assert_match(/^  1 of 3 witnesses attest this ref$/, out, "the count stays in the header")
      assert_match(/^  not attested at this ref: verses; not synced: wscp$/, out,
                   "absent witnesses are named once, grouped by reason")
      assert_equal 1, out.scan("verses").length, "a folded witness gets no block of its own"
      assert_equal 1, out.scan("wscp").length, "nor does a folded unsynced one"
      assert_match(/greek-nt — Greek NT \[grc\] {3}license: nc/, out, "attesting witnesses render as before")
      assert_match(/παραλυτικὸν/, out)
    end
  end

  def test_align_single_verse_long_lists_every_witness_in_full
    with_aligned_corpus(registry: FOLD_REGISTRY) do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK", "2.3", "--long"]) }
      assert_nil status
      refute_match(/not attested at this ref:/, out, "--long does not fold")
      assert_match(/^verses — Codex Marianus \[chu\] {3}license: nc\n  not attested/, out)
      assert_match(/wscp — not synced/, out)
    end
  end

  # The full library's nt hub registers ~375 witnesses: the summary line
  # names only the first few per reason, gives the count, and says how to
  # see every one — never a line of hundreds of names before the first verse.
  CROWDED_REGISTRY = <<~YAML.freeze
    nt:
      witnesses:
        - document: urn:nabu:proiel:greek-nt
    #{(1..15).map { |n| "    - document: urn:nabu:proiel:ghost#{n}" }.join("\n")}
  YAML

  def test_align_single_verse_caps_a_long_absent_list_and_says_how_to_see_all
    with_aligned_corpus(registry: CROWDED_REGISTRY) do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK", "2.3"]) }
      assert_nil status
      cap = Nabu::Query::Align::ABSENT_NAMED
      line = out.lines.find { |l| l.start_with?("  not synced") }
      refute_nil line, "the absent witnesses still get their summary line"
      assert_match(/^  not synced \(15\): ghost1, ghost2, .*ghost#{cap} and #{15 - cap} more/, line)
      refute_match(/ghost#{cap + 1}\b/, line, "names past the cap are counted, not listed")
      assert_match(/--long/, line, "the line says how to see every witness")
    end
  end

  def test_align_single_verse_long_still_lists_every_crowded_witness
    with_aligned_corpus(registry: CROWDED_REGISTRY) do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK", "2.3", "--long"]) }
      assert_nil status
      assert_match(/ghost15 — not synced/, out)
    end
  end

  def test_align_without_index_hints_to_sync_or_rebuild
    with_aligned_corpus(indexed: false) do |config|
      _out, err, status = with_config(config) { run_cli(["align", "MARK", "2.3"]) }
      assert_equal 1, status
      assert_match(/nabu sync or nabu rebuild/, err)
    end
  end

  def test_align_with_no_registry_exits_one_with_guidance
    with_aligned_corpus(registry: "") do |config|
      _out, err, status = with_config(config) { run_cli(["align", "MARK", "2.3"]) }
      assert_equal 1, status
      assert_match(/no alignment works registered/i, err)
    end
  end

  def test_align_unknown_work_exits_one_naming_the_registered
    with_aligned_corpus do |config|
      _out, err, status = with_config(config) { run_cli(["align", "MARK", "2.3", "--work", "iliad"]) }
      assert_equal 1, status
      assert_match(/iliad/, err)
      assert_match(/nt/, err)
    end
  end

  def test_align_without_a_ref_exits_one
    with_aligned_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[align]) }
      assert_equal 1, status
      assert_match(/give a citation/i, err)
    end
  end

  # -- align ranges / chapters (P11-8) ---------------------------------------

  def test_align_chapter_renders_every_ref_compactly_with_a_witness_legend
    with_range_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[align JON 1]) }
      assert_nil status
      assert_match(/JON 1 — /, out, "the query heads the block")
      assert_match(/witnesses:.*full.*partial/m, out, "a one-line legend, titles shown once")
      # Every attested verse in document order, verse 1 before verse 2 before 10.
      assert(out.index("JON 1.1") < out.index("JON 1.2"), "refs in document order")
      assert(out.index("JON 1.2") < out.index("JON 1.10"), "numeric, not lexical, order")
      assert_match(/full  greek verse 1/, out)
      assert_match(/partial — not attested/, out, "per-ref attestation honesty")
    end
  end

  # P15-8: --long is wired on align (the flag never errors, the owner's
  # complaint). Under the cap it renders identically to compact; the cap-lift
  # itself is proven at the query level (a 205-verse fixture there).
  def test_align_accepts_long_and_renders_every_ref_under_the_cap
    with_range_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[align JON 1 --long]) }
      assert_nil status
      assert_match(/JON 1 — /, out)
      assert_match(/full  greek verse 1/, out, "every attested ref still renders")
    end
  end

  def test_align_chapter_summarizes_all_absent_witnesses_once_in_the_header
    with_absent_range_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[align JON 1]) }
      assert_nil status
      assert_match(/not synced: ghost/, out, "an all-absent witness is summarized once in the header")
      assert_equal 1, out.scan("ghost").length, "ghost never repeats down the per-ref blocks"
      assert_match(/partial — not attested/, out, "a partially-attesting witness stays per-ref")
      assert_match(/full  greek verse 1/, out, "attesting witnesses render per ref as before")
    end
  end

  def test_align_verse_range_renders_the_inclusive_slice
    with_range_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["align", "JON 1.3-1.5"]) }
      assert_nil status
      assert_match(/JON 1\.3/, out)
      assert_match(/JON 1\.5/, out)
      refute_match(/JON 1\.6/, out, "the range is inclusive and bounded")
      refute_match(/JON 1\.2\b/, out)
    end
  end

  def test_align_reversed_range_exits_one
    with_range_corpus do |config|
      _out, err, status = with_config(config) { run_cli(["align", "JON 1.5-1.3"]) }
      assert_equal 1, status
      assert_match(/reversed range/, err)
    end
  end

  def test_help_align_documents_refs_work_and_examples
    out, _err, _status = run_cli(%w[help align])
    assert_match(/MARK 2\.3/, out, "a worked ref example")
    assert_match(/--work/, out)
    assert_match(%r{config/alignments\.yml}, out, "must point at the registry")
    assert_match(/Examples:/, out)
  end

  # -- cognates (P15-3) ------------------------------------------------------

  def test_cognates_renders_a_shared_root_verse_compactly
    with_cognates_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["cognates", "MARK", "1.1"]) }
      assert_nil status
      assert_match(/MARK 1\.1 — work nt/, out)
      assert_match(/1 hit · 1 verse · 1 root/, out)
      assert_match(/\*bʰeh₂g- \[ine-pro · attribution\]/, out)
      assert_match(/grc {2}ἔφᾰγον — attested as ἔφαγεν/, out)
      assert_match(/chu {2}богъ/, out)
      refute_match(/gloss:/, out, "gloss is --long detail")
      refute_match(/urn:nabu:test/, out, "document urns are --long detail")
    end
  end

  def test_cognates_long_expands_gloss_and_witness_documents
    with_cognates_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["cognates", "MARK", "1.1", "--long"]) }
      assert_nil status
      assert_match(/Wiktionary — Proto-Indo-European .* gloss: to divide/, out)
      assert_match(/urn:nabu:test:marianus — Codex Marianus \[nc\]/, out)
    end
  end

  def test_cognates_batches_a_work_and_labels_the_loan_shelf
    with_cognates_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[cognates nt]) }
      assert_nil status
      assert_match(/nt — work nt/, out)
      assert_match(/\*kaisaraz \[gem-pro · attribution\]/, out,
                   "цѣсар҄ь ~ cāsere meet at the GERMANIC shelf — the borrowing label")
      assert(out.index("MARK 1.1") < out.index("MARK 2.1"), "hits in citation order")
    end
  end

  def test_cognates_langs_restricts_and_reports_no_hits_honestly
    with_cognates_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[cognates nt --langs grc,ang]) }
      assert_nil status
      assert_match(/no hits/, out)
    end
  end

  # P17-3 acceptance render (the survey's JOHN 13.18 before/after): before,
  # the reader had to apply the taught meet-shelf reading to
  # "*hlaibaz [gem-pro]: chu хлѣбъ ~ got hlaifs"; after, the loan is STATED
  # per edge — the flagged OCS witness reads "(loan)", the Gothic side stays
  # an inheritance claim.
  def test_cognates_labels_the_flagged_loan_witness_per_edge
    with_cognates_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["cognates", "JOHN", "13.18"]) }
      assert_nil status
      assert_match(/\*hlaibaz \[gem-pro · attribution\]/, out)
      assert_match(/chu {2}хлѣбъ \(loan\)/, out, "the flagged witness edge says so itself")
      assert_match(/got {2}hlaifs(?! \(loan\))/, out, "the Gothic side carries no loan label")
    end
  end

  def test_cognates_langs_needs_two_languages
    with_cognates_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[cognates nt --langs chu]) }
      assert_equal 1, status
      assert_match(/at least two/, err)
    end
  end

  def test_cognates_unattested_ref_exits_one_with_guidance
    with_cognates_corpus do |config|
      _out, err, status = with_config(config) { run_cli(["cognates", "JOHN", "99.1"]) }
      assert_equal 1, status
      assert_match(/not attested/, err)
    end
  end

  def test_help_cognates_documents_the_join_and_the_borrowing_caveat
    out, _err, _status = run_cli(%w[help cognates])
    assert_match(/LUKE 14\.34/, out, "the salt-saying example")
    assert_match(/--langs/, out)
    assert_match(/BORROWING/, out, "must teach the meet-shelf reading")
    assert_match(/Examples:/, out)
  end

  # -- align --collate (P15-4) -------------------------------------------------

  # A chu corpus for collation: the Cyrillic PROIEL Marianus + two Helsinki-
  # ASCII CCMH codices (registry order), so a chu/Latin cell forms and the
  # Cyrillic witness is the cross-script aside.
  COLLATE_REGISTRY = <<~YAML
    nt:
      title: "New Testament (parallel witnesses)"
      witnesses:
        - document: urn:nabu:proiel:marianus
          label: marianus
        - document: urn:nabu:ccmh:assemanianus
          label: ccmh-assemanianus
        - document: urn:nabu:ccmh:marianus
          label: ccmh-marianus
  YAML

  COLLATE_CHU_WITNESSES = [["urn:nabu:proiel:marianus", "chu", "Ꙇ придѫ къ немоу носѧште ослабленъ жилами."],
                           ["urn:nabu:ccmh:assemanianus", "chu", "*/i pridO k$ nemu nosEqe /oslablena ZIlamI ."],
                           ["urn:nabu:ccmh:marianus", "chu", "*J pridO k& nemu nosESte oslablen& Zilami ."]].freeze

  # The Greek pair for the folded comparison: the accented PROIEL base and
  # the unaccented, lower-case CNTR transcription of Codex Alexandrinus
  # (real MARK 2.3 texts), which moves φέροντες.
  COLLATE_GREEK_REGISTRY = <<~YAML
    nt:
      title: "New Testament (parallel witnesses)"
      witnesses:
        - document: urn:nabu:proiel:greek-nt
          label: greek-nt
        - document: urn:nabu:cntr:02
          label: CNTR 02
  YAML
  COLLATE_GREEK_WITNESSES =
    [["urn:nabu:proiel:greek-nt", "grc", "καὶ ἔρχονται φέροντες πρὸς αὐτὸν παραλυτικὸν αἰρόμενον ὑπὸ τεσσάρων."],
     ["urn:nabu:cntr:02", "grc", "και ερχονται προσ αυτον παραλυτικον φεροντεσ αιρομενον υπο τεσσαρων"]].freeze

  def with_collation_corpus(registry: COLLATE_REGISTRY, witnesses: COLLATE_CHU_WITNESSES)
    Dir.mktmpdir("nabu-cli-collate") do |root|
      config = aligned_corpus_config(root, registry, nil)
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      source_id = catalog[:sources].insert(slug: "proiel", name: "PROIEL",
                                           adapter_class: "TestAdapter", license_class: "nc", enabled: true)
      witnesses.each do |urn, lang, text|
        doc_id = catalog[:documents].insert(source_id: source_id, urn: urn, title: urn.split(":").last,
                                            language: lang, content_sha256: "x", revision: 1, withdrawn: false)
        catalog[:passages].insert(
          document_id: doc_id, urn: "#{urn}:s", sequence: 0, language: lang, text: text,
          text_normalized: text, content_sha_raw: "x", revision: 1, withdrawn: false,
          annotations_json: JSON.generate("citation" => "MARK 2.3",
                                          "tokens" => [{ "citation_part" => "MARK 2.3", "form" => "x" }])
        )
      end
      index_aligned_corpus(config, catalog)
      catalog.disconnect
      yield config
    end
  end

  def test_align_collate_renders_an_apparatus_with_cross_script_honesty
    with_collation_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK 2.3", "--collate"]) }
      assert_nil status
      assert_match(/MARK 2\.3 — New Testament.*· collation/, out)
      assert_match(%r{\[chu/Latin\] 2 witnesses, base ccmh-assemanianus}, out)
      assert_match(/= ccmh-assemanianus/, out, "the base reading is printed in full")
      # The real substitution surfaces, markers kept raw.
      assert_match(/nosEqe.*→.*nosESte/, out)
      # The Cyrillic witness is set aside, honestly.
      assert_match(%r{\[chu/Cyrillic\] marianus.*different transcription system}, out)
      assert_match(/придѫ/, out, "the aside still shows its text")
    end
  end

  def test_align_collate_compares_after_the_fold_and_counts_the_variants
    with_collation_corpus(registry: COLLATE_GREEK_REGISTRY, witnesses: COLLATE_GREEK_WITNESSES) do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK 2.3", "--collate"]) }
      assert_nil status
      assert_match(%r{\[grc/Greek\] 2 witnesses, base greek-nt · compared after the search fold}, out)
      # The only real difference — the word order — printed in the witness's own spelling.
      assert_match(/CNTR 02  transp\. φεροντεσ \(after παραλυτικον\)  \[1 variant\]$/, out)
      refute_match(/ερχονται →|orth\./, out, "spelling-only differences stay hidden by default")
      assert_match(/spelling-only differences .* are hidden — --orthography lists them/, out)
    end
  end

  def test_align_collate_orthography_lists_the_spelling_only_differences
    with_collation_corpus(registry: COLLATE_GREEK_REGISTRY, witnesses: COLLATE_GREEK_WITNESSES) do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK 2.3", "--collate", "--orthography"]) }
      assert_nil status
      assert_match(/orth\. καὶ ἔρχονται ≈ και ερχονται/, out)
      assert_match(/\[1 variant\]/, out, "spelling differences are not counted as variants")
    end
  end

  def test_align_orthography_without_collate_exits_one
    with_collation_corpus do |config|
      _out, err, status = with_config(config) { run_cli(["align", "MARK 2.3", "--orthography"]) }
      assert_equal 1, status
      assert_match(/--orthography only applies with --collate/, err)
    end
  end

  def test_align_collate_states_a_verbatim_comparison
    with_collation_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK 2.3", "--collate"]) }
      assert_nil status
      assert_match(%r{\[chu/Latin\] 2 witnesses, base ccmh-assemanianus · compared verbatim}, out)
    end
  end

  def test_align_collate_base_flag_selects_the_base
    with_collation_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK 2.3", "--collate", "--base", "ccmh-marianus"]) }
      assert_nil status
      assert_match(/base ccmh-marianus/, out)
    end
  end

  def test_align_collate_long_prints_full_tokens_per_witness
    with_collation_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["align", "MARK 2.3", "--collate", "--long"]) }
      assert_nil status
      # Under --long the divergent witness prints its whole token line, not marks.
      assert_match(/ccmh-marianus  \*J pridO k& nemu nosESte/, out)
      refute_match(/→/, out, "--long shows tokens, not apparatus arrows")
    end
  end

  def test_align_base_without_collate_exits_one
    with_collation_corpus do |config|
      _out, err, status = with_config(config) { run_cli(["align", "MARK 2.3", "--base", "ccmh-marianus"]) }
      assert_equal 1, status
      assert_match(/--base only applies with --collate or --renderings/, err)
    end
  end

  def test_align_collate_base_miss_exits_one
    with_collation_corpus do |config|
      _out, err, status = with_config(config) { run_cli(["align", "MARK 2.3", "--collate", "--base", "nope"]) }
      assert_equal 1, status
      assert_match(/no witness matches the base/, err)
    end
  end

  def test_help_align_documents_collate
    out, _err, _status = run_cli(%w[help align])
    assert_match(/--collate/, out)
    assert_match(/--base/, out)
  end

  # -- export (P4-3) -------------------------------------------------------

  def test_export_plain_streams_one_line_per_passage
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[export --format plain]) }
      assert_nil status
      lines = out.split("\n")
      assert_equal 3, lines.size, "three live passages, one line each"
      assert_includes lines, "μῆνιν"
    end
  end

  def test_export_jsonl_emits_valid_json_objects
    with_indexed_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[export --format jsonl]) }
      assert_nil status
      records = out.split("\n").map { |line| JSON.parse(line) }
      assert_equal 3, records.size
      record = records.first
      assert_equal %w[annotations language text text_normalized urn].sort, record.keys.sort
      assert_kind_of Hash, record.fetch("annotations")
    end
  end

  def test_export_conllu_is_deferred
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[export --format conllu]) }
      assert_equal 1, status
      assert_match(/deferred until the enrichment phase/i, err)
    end
  end

  def test_export_bad_license_exits_one
    with_indexed_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[export --format plain --license bogus]) }
      assert_equal 1, status
      assert_match(/unknown license/i, err)
    end
  end

  # -- display policy (P27-0) ----------------------------------------------

  def test_show_default_display_strips_cantillation_and_hints_once
    with_hebrew_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:oshb:gen:1.1]) }
      assert_nil status
      assert_includes out, HBO_GEN_1_1_NO_CANT, "cantillation stripped, points kept"
      refute_includes out, HBO_GEN_1_1, "the marked bytes must not render in default mode"
      assert_equal 1, out.scan("display:").size, "the hint prints exactly once"
      assert_includes out, "display: cantillation stripped · rtl isolates (--display full shows all marks)"
    end
  end

  def test_show_display_full_is_byte_identical_and_hint_free
    with_hebrew_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:oshb:gen:1.1 --display full]) }
      assert_nil status
      assert_includes out, HBO_GEN_1_1, "full mode shows the stored bytes"
      refute_includes out, RLI, "full mode adds no isolates"
      refute_includes out, "display:", "nothing transformed → no hint (compact rule)"
    end
  end

  def test_show_display_plain_renders_consonantal_hebrew
    with_hebrew_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:oshb:gen:1.1 --display plain]) }
      assert_nil status
      assert_includes out, HBO_GEN_1_1_CONSONANTAL
      assert_includes out, "display:", "plain mode transforms → hint"
    end
  end

  def test_show_display_chu_titla_footer_matches_the_house_form
    with_hebrew_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:torot:zogr:1]) }
      assert_nil status
      assert_includes out, CHU_ZOGR_NO_TITLA
      assert_includes out, "display: titla stripped (--display full shows all marks)"
      refute_includes out, RLI, "chu has no isolates policy"
    end
  end

  def test_show_unknown_display_mode_is_a_named_error
    with_hebrew_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[show urn:nabu:oshb:gen:1.1 --display sideways]) }
      assert_equal 1, status
      assert_match(/sideways/, err)
      assert_match(/default/, err, "the error names the registered modes")
    end
  end

  def test_no_display_hint_when_language_has_no_policy
    with_parallel_corpus do |config|
      out, _err, status = with_config(config) { run_cli(["show", "#{GRC_URN}:1"]) }
      assert_nil status
      refute_includes out, "display:", "grc has no policy — silence, not a no-op hint"
    end
  end

  # The independence pin: --display changes RENDER only. The same query must
  # return the same hits under every mode, and matching/folding never see the
  # transforms.
  def test_search_hits_are_identical_under_every_display_mode
    with_hebrew_corpus do |config|
      outs = %w[default full plain reading diplomatic].to_h do |mode|
        out, _err, status = with_config(config) { run_cli(["search", "אלהים", "--display", mode]) }
        assert_nil status, "search must succeed under --display #{mode}"
        [mode, out]
      end
      urns = outs.transform_values { |out| out.lines.grep(/urn:/).map { |l| l[/urn:\S+/] } }
      assert_equal urns["full"], urns["default"]
      assert_equal urns["full"], urns["plain"]
      assert_equal urns["full"], urns["reading"], "edition transforms never change matching (P27-1)"
      assert_equal urns["full"], urns["diplomatic"]
      assert_includes urns["full"].join, "urn:nabu:oshb:gen:1.1"
      assert_includes outs["default"], RLI, "hbo snippets are isolate-wrapped in default mode"
      refute_includes outs["full"], RLI
    end
  end

  # P42-r4 (owner gate review, four strikes): every character-based RTL
  # highlight failed a different bidi failure mode on the owner's terminal
  # (mirrorless ]word[; out-of-isolate brackets swept anyway; symmetric ‖
  # stranded at passage-edge matches; invisible RLM glue ignored). The
  # ruling fix is an SGR cell attribute — reverse video rides the glyph
  # through any reordering. Colorless/piped output keeps the logical
  # ⟪marks⟫: no renderer, no bidi, the grep/MCP contract unchanged.
  def test_rtl_snippet_highlights_with_reverse_video_when_color_is_on
    with_hebrew_corpus do |config|
      out, _err, status = with_env("NABU_COLOR" => "1") do
        with_config(config) { run_cli(%w[search אלהים]) }
      end
      assert_nil status
      hit = out.lines.find { |line| line.include?("\e[7m") }
      refute_nil hit, "the RTL snippet highlights via SGR reverse video under color"
      assert_match(/\e\[7m[^\e]+\e\[27m/, hit, "the match rides between on/off attributes")
      refute_match(/[⟪⟫]/, hit.gsub(/\e\[[0-9;]*m/, ""),
                   "no mark glyphs remain in the colored RTL snippet")
      assert_includes hit, RLI, "the passage keeps its whole-line isolate"
    end
  end

  def test_rtl_snippet_keeps_logical_marks_when_piped_or_colorless
    with_hebrew_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search אלהים]) }
      assert_nil status
      refute_includes out, "\e[", "captured (non-tty) output carries no ANSI"
      hit = out.lines.find { |line| line.include?("⟪") && line.include?(RLI) }
      refute_nil hit, "the piped RTL snippet keeps its logical ⟪marks⟫ — the grep contract"
      assert_match(/⟪[^⟫]+⟫/, hit)
    end
  end

  # KWIC width pin: the keyword column must sit at exactly --width display
  # CELLS (P35-7) — isolates and ANSI excluded, combining marks (Hebrew
  # points) counted 0 within their grapheme cluster, and the stripped
  # (shorter) left context re-padded so columns line up. The char index of
  # the keyword exceeds the cell width here because the pointed consonants
  # carry combining marks — the cell column is the honest alignment measure.
  def test_concord_keyword_column_ignores_isolates_and_stripped_marks
    with_hebrew_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[concord אלהים]) }
      assert_nil status
      row = out.lines.find { |line| line.include?("urn:nabu:oshb:gen:1.1") }
      refute_nil row, "the Hebrew verse must appear as a KWIC row"
      visible = row.delete(RLI + PDI)
      prefix = visible[0...visible.index("אֱלֹהִים")]
      assert_equal Nabu::Query::Concord::DEFAULT_WIDTH, Nabu::Display.width(prefix),
                   "keyword column = width, counted over display cells (combining marks add 0)"
      assert_includes out, "display: cantillation stripped · rtl isolates (--display full shows all marks)"
    end
  end

  # -- edition-level display (P27-1) ---------------------------------------

  # SBLGNT 3John 1:4 exactly as SblgntParser stores it: the upstream ⸀
  # apparatus sigla ride the verse bytes verbatim.
  SBLGNT_3JOHN_1_4 = "μειζοτέραν τούτων οὐκ ἔχω ⸀χαράν, ἵνα ἀκούω τὰ ἐμὰ τέκνα ἐν ⸀τῇ ἀληθείᾳ περιπατοῦντα."

  def test_show_display_reading_substitutes_qere_and_hints_the_edition_footer
    with_edition_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:oshb:ruth:1.8 --display reading]) }
      assert_nil status
      body = out.delete(RLI + PDI)
      assert_includes body, "יַעַשׂ", "the qere reading, cantillation stripped by the hbo policy"
      refute_includes body, "יעשה", "the ketiv must not render under reading mode"
      assert_equal 1, out.scan("display:").size, "the hint prints exactly once"
      assert_includes out, "display: cantillation stripped · apparatus simplified: qere · " \
                           "rtl isolates (--display diplomatic shows the edition marks)"
    end
  end

  def test_show_display_diplomatic_is_byte_identical_and_hint_free
    with_edition_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:oshb:ruth:1.8 --display diplomatic]) }
      assert_nil status
      assert_includes out, "יעשה", "diplomatic shows the stored ketiv"
      refute_includes out, RLI, "diplomatic adds no isolates"
      refute_includes out, "display:", "nothing transformed → no hint (compact rule)"
    end
  end

  def test_show_display_reading_strips_sblgnt_sigla_with_the_edition_footer
    with_edition_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:sblgnt:3john:1.4 --display reading]) }
      assert_nil status
      refute_includes out, "⸀", "the apparatus sigla are simplified away"
      assert_includes out, "μειζοτέραν τούτων οὐκ ἔχω χαράν"
      assert_includes out, "display: apparatus simplified: sigla (--display diplomatic shows the edition marks)"
    end
  end

  def test_show_default_mode_keeps_the_sblgnt_sigla_silently
    with_edition_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:sblgnt:3john:1.4]) }
      assert_nil status
      assert_includes out, SBLGNT_3JOHN_1_4, "edition rules belong to reading mode only"
      refute_includes out, "display:", "grc has no language policy — silence"
    end
  end

  def test_show_reading_ladder_faithful_is_silent_placeholder_announced
    with_kanripo_gaiji_corpus do |config|
      out, _err, status =
        with_config(config) { run_cli(%w[show urn:nabu:kanripo:KR1h0004:001:1a --display reading]) }
      assert_nil status
      assert_includes out, "子曰𫠦學而⬚時習之", "KR0001 → its real glyph (silent), KR0809 → ⬚ placeholder"
      refute_includes out, "&KR", "no raw ref survives reading mode"
      # ladder: the faithful glyph needs no announcement; only the ⬚ box does.
      assert_includes out, "display: 1 unresolved gaiji (--display diplomatic shows the gaiji refs)"
      refute_includes out, "(1 resolved)", "faithful is silent under the ladder — no P37-3 resolved count"
    end
  end

  def test_show_reading_ladder_marks_a_substitute_and_counts_the_rung
    with_kanripo_gaiji_corpus(text: "子&KR4710;曰&KR0809;") do |config|
      out, _err, status =
        with_config(config) { run_cli(%w[show urn:nabu:kanripo:KR1h0004:001:1a --display reading]) }
      assert_nil status
      assert_includes out, "子⌈脊⌉曰⬚", "KR4710 → the marked substitute ⌈脊⌉; KR0809 → ⬚ placeholder"
      assert_includes out,
                      "display: 1 substituted, 1 unresolved gaiji (--display diplomatic shows the gaiji refs)"
    end
  end

  def test_show_diplomatic_keeps_kanripo_gaiji_refs_verbatim
    with_kanripo_gaiji_corpus do |config|
      out, _err, status =
        with_config(config) { run_cli(%w[show urn:nabu:kanripo:KR1h0004:001:1a --display diplomatic]) }
      assert_nil status
      assert_includes out, "子曰&KR0001;學而&KR0809;時習之", "the byte-honest view keeps the refs as stored"
      refute_includes out, "display:", "nothing transformed → no footer (compact rule)"
    end
  end

  def test_show_document_listing_substitutes_qere_under_reading
    with_edition_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:oshb:ruth --display reading]) }
      assert_nil status
      body = out.delete(RLI + PDI)
      assert_includes body, "יַעַשׂ", "the document listing renders lines through the same edition seam"
      refute_includes body, "יעשה"
    end
  end

  def test_align_layout_is_identical_apart_from_the_text_transforms
    with_hebrew_corpus do |config|
      default_out, _err, status = with_config(config) { run_cli(["align", "GEN", "1.1"]) }
      assert_nil status
      full_out, _err2, = with_config(config) { run_cli(["align", "GEN", "1.1", "--display", "full"]) }
      assert_includes default_out, "#{RLI}#{HBO_GEN_1_1_NO_CANT}#{PDI}"
      assert_includes full_out, HBO_GEN_1_1
      structural = ->(out) { out.lines.reject { |l| l.include?("אֱ") || l.include?("display:") } }
      assert_equal structural.call(full_out), structural.call(default_out),
                   "every non-Hebrew line (headers, labels, urns) must be unaffected by the transforms"
    end
  end

  # -- translit display + token coloring (P27-2) ---------------------------

  def test_show_display_translit_romanizes_hebrew_and_says_so
    with_hebrew_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:oshb:gen:1.1 --display translit]) }
      assert_nil status
      assert_includes out, "bəreʾshiyt baraʾ ʾelohiym ʾet hashamayim wəʾet haʾarets."
      refute_includes out, RLI, "romanized output is LTR — no isolates"
      assert_includes out, "display: transliterated (--display full shows all marks)"
    end
  end

  def test_show_display_translit_romanizes_cyrillic
    with_hebrew_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:torot:zogr:1 --display translit]) }
      assert_nil status
      assert_includes out, "tъ vasъ krьstitъ dx҃omь st҃ъimь i ogn҄emь·",
                      "scholarly Latin, marks preserved (stripping is default mode's business)"
    end
  end

  def test_show_colors_code_switched_tokens_when_forced_on
    with_hebrew_corpus do |config|
      out, _err, status = with_env("NABU_COLOR" => "1") do
        with_config(config) { run_cli(%w[show urn:nabu:corph:0001:1]) }
      end
      assert_nil status
      assert_includes out, "\e[36mgrammatica\e[0m", "the lat token is colored"
      refute_match(/\e\[\d+mamail/, out, "base-language tokens stay uncolored")
      refute_match(/\e\[\d+mrongab/, out, "untagged tokens stay uncolored")
      assert_includes out, "display: token colors: lat=cyan (--display full shows all marks)"
    end
  end

  def test_show_display_mono_disables_token_colors
    with_hebrew_corpus do |config|
      out, _err, status = with_env("NABU_COLOR" => "1") do
        with_config(config) { run_cli(%w[show urn:nabu:corph:0001:1 --display mono]) }
      end
      assert_nil status
      refute_includes out, "\e[", "--display mono renders without ANSI color"
      refute_includes out, "token colors"
    end
  end

  def test_show_stays_colorless_on_captured_output_by_default
    with_hebrew_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:nabu:corph:0001:1]) }
      assert_nil status
      refute_includes out, "\e[", "piped/captured output carries no ANSI unless NABU_COLOR forces it"
    end
  end

  # -- the exhausted-inner-window honesty hint (P35-6, dev-loop §6b) ---------
  # The P34 gate repro at the CLI: with_window_corpus (private helper below)
  # fills the limit×10 inner window with rows the catalog-side filter
  # rejects, so every search surface served a clean-looking empty page —
  # which had to announce itself. (P42-3: plain-search --lang left this
  # filter class — it rides in the MATCH now, pinned below — so these pins
  # starve on the still-catalog-side --license.) Plain search and --lemma
  # now complete the starved page by walking every match through the
  # filters, so their empty page is the truth, not a maybe.

  def test_search_filtered_page_is_walked_before_it_says_no_matches
    with_window_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search arma --license nc --limit 1]) }
      assert_nil status
      assert_match(/no matches/i, out, "no nc passage carries arma — the walk proved it")
      assert_match(/note: filters thinned the ranked window — it held every match of the term/, out)
      refute_match(/page may be incomplete/, out, "a whole walk leaves nothing to doubt")

      full, _err2, = with_config(config) { run_cli(%w[search arma --lang lat --limit 1]) }
      refute_match(/page may be incomplete/, full, "a full page carries no hint")
    end
  end

  # P42-3 at the surface: the very command that USED to starve (the P34 gate
  # repro, `--lang grc` against ten better-ranked lat homographs) now finds
  # its hit — the language filter rides inside the MATCH — with no hint.
  def test_search_lang_filter_no_longer_starves_at_the_cli
    with_window_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search arma --lang grc --limit 1]) }
      assert_nil status
      assert_includes out, "urn:w:grc:1", "the wrong-language wall no longer hides the hit"
      refute_match(/page may be incomplete/, out, "an in-MATCH lang filter cannot starve the window")
    end
  end

  # -- the ubiquitous-term guard footer (P42-2) ------------------------------
  # The threshold is census-scaled (~1M postings), so a fixture corpus can
  # never cross it honestly; the class-method seam is stubbed down to fire
  # the guard on with_window_corpus's 11 "arma" rows. (Hand-rolled stub:
  # minitest 6 no longer ships minitest/mock.)

  def with_ubiquity_threshold(value)
    original = Nabu::Query::Search.method(:ubiquity_threshold)
    Nabu::Query::Search.singleton_class.define_method(:ubiquity_threshold) { value }
    yield
  ensure
    Nabu::Query::Search.singleton_class.define_method(:ubiquity_threshold, original)
  end

  def test_search_ubiquitous_term_footer_names_the_corpus_order
    with_window_corpus do |config|
      out, _err, status = with_ubiquity_threshold(2) do
        with_config(config) { run_cli(%w[search arma --limit 3]) }
      end
      assert_nil status
      assert_match(/matching is fold-aware; term too common to rank — corpus-wide sample\)/, out,
                   "the hit-count parenthetical owns the skipped rank")

      ranked, _err2, = with_config(config) { run_cli(%w[search arma --limit 3]) }
      refute_match(/too common to rank/, ranked,
                   "below the real threshold the footer is byte-identical to before P42-2")
    end
  end

  # A guard-active page that comes back EMPTY under filters still announces
  # the sampled scan (alongside the P35-6 window hint) — never a
  # clean-looking silence over a degraded path. (--license: the catalog-side
  # starving filter since P42-3 moved --lang into the MATCH.)
  def test_search_ubiquitous_term_empty_page_still_notes_the_skipped_rank
    with_window_corpus do |config|
      out, _err, status = with_ubiquity_threshold(2) do
        with_config(config) { run_cli(%w[search arma --license nc --limit 1]) }
      end
      assert_nil status
      assert_match(/no matches/i, out)
      assert_match(/note: term too common to rank — corpus-wide sample/, out)
    end
  end

  # The completed walk (CatalogJoin#walked_page): the window the filter
  # thinned is read on, and a short page says these are all.
  def test_proximity_filtered_page_walks_past_the_window
    with_window_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search arma --near cano --lang grc --limit 1]) }
      assert_nil status
      assert_match(/^urn:w:grc:1 \[grc\]/, out, "the grc pair beyond the window is reached by the walk")
      refute_match(/page may be incomplete/, out)

      short, = with_config(config) { run_cli(%w[search arma --near cano --lang grc --limit 5]) }
      assert_match(/note: these are all: every match was read under the filters/, short)
    end
  end

  def test_lemma_search_filtered_page_walks_past_the_window
    with_window_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --lemma λέγω --license nc --limit 1]) }
      assert_nil status
      assert_match(/^urn:w:nc:1 \[grc\]  λέγω → εἶπας  · nc$/, out,
                   "the nc attestation beyond the window is reached by the filtered walk")
      refute_match(/page may be incomplete/, out)
    end
  end

  def test_fuzzy_filtered_page_walks_past_the_window
    with_window_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search --fuzzy arma --lang grc --limit 1]) }
      assert_nil status
      assert_match(/^urn:w:grc:1 \[grc\]/, out, "the grc row beyond the window is reached by the walk")
      refute_match(/page may be incomplete/, out)
    end
  end

  # -- show --tokens (P35-6, the journaled gate find): the honest raw view of
  # the stored token annotations — form plus EVERY key present, verbatim, no
  # invention; absences say so.

  def test_show_tokens_renders_every_stored_annotation_key_verbatim
    with_window_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:w:tok:1 --tokens]) }
      assert_nil status
      assert_match(/tokens \(1\):/, out)
      assert_match(/form=בָּרָא/, out)
      assert_match(/lemma=ברא/, out)
      assert_match(/gloss=create/, out)
      assert_match(/osm=HVqp3ms/, out)
      assert_match(/lang=hbo/, out, "every annotation key rides along — the raw view invents nothing")
    end
  end

  def test_show_tokens_on_an_unannotated_passage_says_so
    with_window_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:w:grc:1 --tokens]) }
      assert_nil status
      assert_match(/no token annotations stored for this passage/, out)
    end
  end

  def test_show_notes_unreadable_annotations_instead_of_silently_dropping
    with_window_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      catalog[:passages].where(urn: "urn:w:tok:1").update(annotations_json: "{broken")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[show urn:w:tok:1]) }
      assert_nil status
      assert_match(/note: stored annotations are unreadable \(invalid JSON\) — skipped/, out,
                   "H9: a corrupt annotation lane must announce itself, not pose as unannotated")

      tokens_out, _err2, = with_config(config) { run_cli(%w[show urn:w:tok:1 --tokens]) }
      assert_match(/stored annotations are unreadable/, tokens_out)

      doc_out, _err3, = with_config(config) { run_cli(%w[show urn:w:tok]) }
      assert_match(/1 passage carries unreadable stored annotations/, doc_out)
    end
  end

  def test_show_tokens_on_a_document_urn_names_the_grain
    with_window_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:w:lat --tokens]) }
      assert_nil status
      assert_match(/--tokens renders at passage grain — give a passage urn/, out)
    end
  end

  def test_export_is_pristine_under_translit_and_colors
    with_hebrew_corpus do |config|
      out, _err, status = with_env("NABU_COLOR" => "1") do
        with_config(config) { run_cli(%w[export --format jsonl]) }
      end
      assert_nil status
      assert_includes out, HBO_GEN_1_1, "export carries the stored bytes — display never touches it"
      refute_includes out, "\e["
    end
  end

  # -- place & findspot pins (P44-2/P44-3; un-hidden P54-r2: these sat
  # below `private` and never ran) ----------------------------------------

  def test_place_renders_the_card_and_holdings_for_an_exact_title
    with_place_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[place sparta]) }
      assert_nil status
      assert_match(/Sparta, Pleiades 570685 — settlement/, out, "the resolver card headline")
      assert_match(/37\.08, 22\.42/, out, "reprPoint as lat, lon")
      assert_match(/holdings: 2 isicily · 1 edh/, out, "id-matched counts grouped by source")
    end
  end

  # The axis lane's documents held through a role place (a letter's sender
  # place) are named with their role under the axis holdings line.
  def test_place_card_names_the_documents_held_in_another_role
    with_place_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doc_id = catalog[:documents].where(urn: "urn:t:edh:c").get(:id)
      catalog[:document_axes].insert(document_id: doc_id, place_ref: "pleiades:570685", axis_source: "oracc-sender")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[place 570685]) }
      assert_nil status
      assert_match(/axis holdings \(.*\): 1 edh$/, out)
      assert_match(/^    of these, placed here in another role: 1 edh \(the sender's place\)$/, out)
    end
  end

  def test_place_accepts_the_numeric_id_form
    with_place_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[place 570685]) }
      assert_nil status
      assert_match(/Sparta, Pleiades 570685/, out)
      assert_match(/holdings: 2 isicily · 1 edh/, out)
    end
  end

  # P76 U-4: the CIGS coordinate-accuracy grade renders verbatim on the
  # ref-card tail — a precision fact, never a certainty tier.
  def test_place_card_tail_renders_the_cigs_accuracy_grade
    with_place_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      girsu = Nabu::Pleiades::Place.new(id: "GIR", title: "Girsu", lat: 31.56, lon: 46.18,
                                        place_types: [], time_periods: [], accuracy: 3)
      Nabu::Store::PlaceIndex.derive!(catalog, places: [girsu], gazetteer: "cigs")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[place cigs:GIR]) }
      assert_nil status
      assert_match("coordinate accuracy 3/3 (CIGS grade)", out)
    end
  end

  # P75 C-3: the crosswalk line — derived equivalences render as "= ns:id"
  # under the card headline; absent rows, absent line.
  def test_place_card_renders_the_crosswalk_line
    with_place_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      catalog[:place_crosswalk].insert(source: "t", gazetteer_a: "pleiades", id_a: "570685",
                                       gazetteer_b: "tm", id_b: "2810")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[place 570685]) }
      assert_nil status
      assert_match(/^  = tm:2810$/, out)
    end
  end

  # P81 U-3 (survey A3): a gazetteer's own "?"-suffixed title glosses on
  # the card headline through Certainty — the Barrington less-certain
  # lineage, upstream mark kept verbatim in the title itself.
  def test_place_card_glosses_a_query_suffixed_title
    with_place_corpus do |config|
      catalog = Nabu::Store.connect(config.catalog_path)
      doubtful = Nabu::Pleiades::Place.new(id: "580101", title: "Limenas Chersonesou?",
                                           lat: 35.12, lon: 25.02, place_types: ["settlement"],
                                           time_periods: [])
      Nabu::Store::PlaceIndex.derive!(catalog, places: [doubtful], gazetteer: "pleiades")
      catalog.disconnect

      out, _err, status = with_config(config) { run_cli(%w[place 580101]) }
      assert_nil status
      assert_match(/Limenas Chersonesou\? \(probable — cataloguer's "\?"\), Pleiades 580101 — settlement/,
                   out)
    end
  end

  # P81 U-3 (the A1 dies-at-apply defect): a below-certain registry
  # decision renders on the apply report — name, rows, the upstream word
  # verbatim; high-certainty names stay one summary line.
  def test_place_apply_reports_low_certainty_decisions
    Dir.mktmpdir("nabu-cli-place-apply") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      dest = File.join(config.canonical_dir, "nabu-places")
      FileUtils.mkdir_p(dest)
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("nabu-places"), "names.yml"), dest)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      src = catalog[:sources].insert(slug: "cdli", name: "CDLI", adapter_class: "T",
                                     license_class: "open", enabled: true)
      { "urn:c:1" => "Nereb (mod. Neirab) ?", "urn:c:2" => "Girsu (mod. Tello)" }.each do |urn, name|
        doc = catalog[:documents].insert(source_id: src, urn: urn, title: urn, language: "sux",
                                         content_sha256: urn, revision: 1, withdrawn: false)
        catalog[:document_axes].insert(document_id: doc, axis_source: "cdli", place_name: name)
      end
      catalog.disconnect

      out, err, status = with_config(config) { run_cli(%w[place apply]) }
      assert_nil status
      assert_match(/cdli: 2 rows gained refs across 2 names/, out)
      assert_match(/Nereb \(mod\. Neirab\) \? — 1 row \(probable — registry "low"\)/, out)
      refute_match(/Girsu.*registry/, out, "high-certainty names add no per-name line")
      refute_includes err, Nabu::Ops::StageGuide.intro(:place_apply)

      # --verbose: the intro on stderr before the (now idempotent) apply.
      _out, err, status = with_config(config) { run_cli(%w[place apply --verbose]) }
      assert_nil status
      assert_equal 1, err.scan(Nabu::Ops::StageGuide.intro(:place_apply)).size
    end
  end

  def test_place_without_the_dump_still_counts_holdings_for_an_id
    with_place_corpus(dump: false) do |config|
      out, _err, status = with_config(config) { run_cli(%w[place 570685]) }
      assert_nil status
      assert_match(/Pleiades 570685 — gazetteer dump not synced/, out)
      assert_match(/nabu sync pleiades/, out)
      assert_match(/holdings: 2 isicily · 1 edh/, out)
    end
  end

  def test_place_without_the_dump_refuses_a_title_lookup_clearly
    with_place_corpus(dump: false) do |config|
      _out, err, status = with_config(config) { run_cli(%w[place Sparta]) }
      assert_equal 1, status
      assert_match(/nabu sync pleiades/, err)
    end
  end

  def test_place_unknown_title_is_a_clean_error
    with_place_corpus do |config|
      _out, err, status = with_config(config) { run_cli(%w[place Atlantis]) }
      assert_equal 1, status
      assert_match(/no place titled/, err)
    end
  end

  def test_show_renders_the_findspot_line_when_the_dump_is_on_disk
    with_place_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:t:isicily:a]) }
      assert_nil status
      assert_match(/findspot: Sparta — Pleiades 570685 \(settlement/, out)
    end
  end

  def test_show_without_the_dump_is_byte_identical_no_findspot_line
    with_place_corpus(dump: false) do |config|
      out, _err, status = with_config(config) { run_cli(%w[show urn:t:isicily:a]) }
      assert_nil status
      refute_match(/findspot/, out, "feature-detected: absent dump degrades silently (the LiLa precedent)")
    end
  end

  # -- nabu lect (P58-1): the assignment journal CLI --------------------------

  def test_lect_assign_writes_a_journaled_ruling_with_an_explicit_code
    with_lects_cli_env do |config|
      out, _err, status = with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:x:1", "grc:koi", "--code", "grc", "--note", "papyrus"])
      end
      assert_nil status
      assert_match(%r{inserted\s+urn:nabu:x:1\s+grc → grc:koi\s+\(owner · config/lect_rulings\.yml\)}, out)
      rows = read_lect_journal(config)
      assert_equal 1, rows.size
      assert_equal %w[grc grc:koi owner], rows.first.values_at(:code, :lect_id, :basis)
      assert_equal "papyrus", rows.first[:note]
    end
  end

  def test_lect_assign_refuses_a_lect_id_the_registry_does_not_define
    with_lects_cli_env do |config|
      _out, err, status = with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:x:1", "grc:zzz", "--code", "grc"])
      end
      assert_equal 1, status
      assert_match(/grc:zzz.*not defined/, err)
      assert_nil Nabu::Store::LectJournal.open_readonly(config.lects_journal_path),
                 "a refused ruling never creates the journal file"
    end
  end

  def test_lect_assign_infers_the_code_from_the_catalog_document
    with_lects_cli_env(with_document: "urn:nabu:fixture:doc1") do |config|
      out, _err, status = with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:fixture:doc1", "grc:koi"])
      end
      assert_nil status
      assert_match(/grc → grc:koi/, out)
      assert_equal "grc", read_lect_journal(config).first[:code]
    end
  end

  def test_lect_assign_without_code_or_catalog_row_demands_the_code
    with_lects_cli_env do |config|
      _out, err, status = with_config(config) { run_cli(["lect", "assign", "urn:nabu:x:1", "grc:koi"]) }
      assert_equal 1, status
      assert_match(/--code/, err)
    end
  end

  # P71-6 (the derivability law): a rule: basis naming no compiled rule
  # would silently VANISH at the next rebuild's re-derivation — refused
  # at assign time, naming the fix.
  def test_lect_assign_refuses_a_rule_basis_with_no_compiled_rule
    with_lects_cli_env do |config|
      _out, err, status = with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:x:1", "grc:koi", "--code", "grc", "--basis", "rule:no-such"])
      end
      assert_equal 1, status
      assert_match(/names no rule/, err)
      assert_match(/vanish/, err)
    end
  end

  def test_lect_assign_from_file_bulk_imports_a_ratified_batch
    with_lects_cli_env do |config|
      Dir.mktmpdir do |dir|
        tsv = File.join(dir, "batch.tsv")
        File.write(tsv, <<~TSV)
          # a ratified batch — comment and blank lines skip

          urn:nabu:x:1\tgrc\tgrc:koi
          urn:nabu:x:2\tgrc\tgrc:koi\trule:test-batch\tptolemaic record
        TSV
        out, _err, status = with_config(config) { run_cli(["lect", "assign", "--from-file", tsv]) }
        assert_nil status
        assert_match(/2 assignments \(2 inserted, 0 updated\)/, out)
        rows = read_lect_journal(config)
        assert_equal %w[owner rule:test-batch], rows.map { |row| row[:basis] },
                     "a 4th column overrides the default basis per line"
        assert_equal "ptolemaic record", rows.last[:note]
      end
    end
  end

  def test_lect_assign_from_file_names_the_offending_line
    with_lects_cli_env do |config|
      Dir.mktmpdir do |dir|
        tsv = File.join(dir, "batch.tsv")
        File.write(tsv, "urn:nabu:x:1\tgrc\tgrc:koi\nurn:nabu:x:2\tgrc\tgrc:zzz\n")
        _out, err, status = with_config(config) { run_cli(["lect", "assign", "--from-file", tsv]) }
        assert_equal 1, status
        assert_match(/"grc:zzz" \(batch\.tsv line 2\)/, err)
      end
    end
  end

  def test_lect_list_shows_rows_and_the_basis_census
    with_lects_cli_env do |config|
      with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:x:1", "grc:koi", "--code", "grc"])
        run_cli(["lect", "assign", "urn:nabu:x:2", "lat:med", "--code", "lat", "--basis", "rule:test"])
        out, _err, status = run_cli(%w[lect list])
        assert_nil status
        assert_match(/urn:nabu:x:1\s+grc\s+grc:koi\s+owner/, out)
        assert_match(/urn:nabu:x:2\s+lat\s+lat:med\s+rule:test/, out)
        assert_match(/2 assignments — owner 1, rule:test 1/, out)

        filtered, = run_cli(["lect", "list", "--basis", "rule:test"])
        refute_match(/urn:nabu:x:1/, filtered)
        assert_match(/urn:nabu:x:2/, filtered)
      end
    end
  end

  def test_lect_list_tsv_round_trips_through_from_file
    with_lects_cli_env do |config|
      with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:x:1", "grc:koi", "--code", "grc", "--note", "papyrus"])
        out, _err, = run_cli(["lect", "list", "--format", "tsv"])
        assert_equal "urn:nabu:x:1\tgrc\tgrc:koi\towner\tpapyrus", out.lines.first.chomp,
                     "the flat export IS the --from-file import shape (the backup path)"
      end
    end
  end

  def test_lect_list_without_a_journal_is_a_friendly_empty
    with_lects_cli_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[lect list]) }
      assert_nil status
      assert_match(/no lect assignments/, out)
    end
  end

  def test_lect_withdraw_removes_the_ruling
    with_lects_cli_env do |config|
      with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:x:1", "grc:koi", "--code", "grc"])
        out, _err, status = run_cli(["lect", "withdraw", "urn:nabu:x:1"])
        assert_nil status
        assert_match(/withdrew 1 assignment/, out)
        assert_empty read_lect_journal(config)
      end
    end
  end

  # P90-3 (CLI-consistency lane 4b): lect suggest points at the generalized front door.
  def test_lect_suggest_points_at_layer_suggest
    with_lects_cli_env(with_document: "urn:nabu:x:1") do |config|
      out, _err, status = with_config(config) { run_cli(%w[lect suggest fixture]) }
      assert_nil status
      assert_match(/layer suggest fixture/, out.lines.first(3).join,
                   "the pointer to the all-layers census leads the report")
    end
  end

  # P90-3 (CLI-consistency standing rule ①): --lang is the one language-filter spelling;
  # cognates' --langs stays as a quiet alias.
  def test_cognates_lang_is_an_alias_for_langs
    with_cognates_corpus do |config|
      canonical, _err, s1 = with_config(config) { run_cli(%w[cognates MARK 1.1 --langs grc,chu]) }
      aliased, _err, s2 = with_config(config) { run_cli(%w[cognates MARK 1.1 --lang grc,chu]) }
      assert_nil s1
      assert_nil s2
      assert_equal canonical, aliased, "--lang and --langs are the same filter"
    end
  end

  # P90-3 (CLI-consistency standing rule ①): ingest's --languages gains the --lang alias.
  def test_ingest_lang_is_an_alias_for_languages
    with_ingest_env do |config, root|
      source = write_note(root)
      out, _err, status = with_config(config) do
        run_cli(["ingest", source, "--yes", "--collection", "notes", "--lang", "eng"])
      end
      assert_nil status
      assert_match(/minted:\n  urn:nabu:local-library:notes:reading-notes/, out)
    end
  end

  # P90-3 (CLI-consistency lane 3): the one destructive command gains a preview — the
  # victim rows print, nothing is touched (journal AND rulings file).
  def test_lect_withdraw_dry_run_previews_the_victims_and_writes_nothing
    with_lects_cli_env do |config|
      with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:x:1", "grc:koi", "--code", "grc"])
        rulings_before = File.read(config.lect_rulings_path)
        out, _err, status = run_cli(["lect", "withdraw", "urn:nabu:x:1", "--dry-run"])
        assert_nil status
        assert_match(/would withdraw 1 assignment/, out)
        assert_match(/urn:nabu:x:1\s+grc\s+grc:koi/, out, "the victim rows are shown")
        assert_match(/dry run — nothing written/, out)
        assert_equal 1, read_lect_journal(config).size, "dry-run leaves the journal untouched"
        assert_equal rulings_before, File.read(config.lect_rulings_path),
                     "dry-run leaves the rulings config untouched"

        out, _err, status = run_cli(["lect", "withdraw", "urn:nabu:x:1"])
        assert_nil status
        assert_match(/withdrew 1 assignment/, out, "the real run is unchanged")
        assert_empty read_lect_journal(config)
      end
    end
  end

  def test_lect_apply_rules_dry_run_reports_the_census_and_writes_nothing
    with_lect_rules_cli_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[lect apply-rules --dry-run]) }
      assert_nil status
      assert_match(/rule test-akk \(certain; facet period, code akk, sources cdli\)/, out)
      assert_match(/Old Babylonian\s+→ akk:ob\s+2/, out)
      assert_match(/Middle Elamite\s+\(unmatched\) 1/, out)
      assert_match(/assignable: 2/, out)
      assert_match(/dry run — nothing written/, out)
      assert_nil Nabu::Store::LectJournal.open_readonly(config.lects_journal_path)
    end
  end

  def test_lect_apply_rules_compiles_into_the_journal
    with_lect_rules_cli_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[lect apply-rules]) }
      assert_nil status
      assert_match(/assigned 2/, out)
      rows = read_lect_journal(config)
      assert_equal 2, rows.size
      assert_equal ["rule:test-akk"], rows.map { |row| row[:basis] }.uniq
      assert_equal "Old Babylonian", rows.first[:note], "the verbatim normalized value is the evidence"
    end
  end

  def test_lect_apply_rules_refuses_an_unknown_rule_naming_the_known
    with_lect_rules_cli_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[lect apply-rules --rule nope]) }
      assert_equal 1, status
      assert_match(/unknown rule "nope".*test-akk/, err)
    end
  end

  def test_lect_infer_dates_dry_run_reports_and_writes_nothing
    with_lect_dates_cli_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[lect infer-dates --dry-run]) }
      assert_nil status
      assert_match(/edh\s+lat\s+→ lat:late\s+1/, out)
      assert_match(/spans bands: 1/, out)
      assert_match(/assignable: 1/, out)
      assert_match(/dry run — nothing written/, out)
      assert_nil Nabu::Store::LectJournal.open_readonly(config.lects_journal_path)
    end
  end

  def test_lect_infer_dates_compiles_and_check_dates_stays_clean
    with_lect_dates_cli_env do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[lect infer-dates])
        assert_nil status
        assert_match(/assigned 1/, out)
        rows = read_lect_journal(config)
        assert_equal([["urn:t:edh:late", "lat", "lat:late", "rule:date-band"]],
                     rows.map { |row| row.values_at(:urn, :code, :lect_id, :basis) })

        audit, _err2, audit_status = run_cli(%w[lect check-dates])
        assert_nil audit_status
        assert_match(/check-dates clean/, audit)
      end
    end
  end

  def test_lect_stage_dictionaries_dry_run_reports_and_writes_nothing
    with_lect_shelf_dates_cli_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[lect stage-dictionaries --dry-run]) }
      assert_nil status
      assert_match(/leme\s+en\s+→ en:early\s+1 shelf\s+3 entries/, out)
      assert_match(/leme\s+en\s+→ en:late\s+1 shelf\s+2 entries/, out)
      assert_match(/leme\s+en\s+bare \(spans bands\)\s+1 shelf\s+1 entries/, out)
      assert_match(/dry run — nothing written/, out)
      db = Nabu::Store.connect(config.catalog_path)
      assert_equal 0, db[:dictionary_stats].count, "dry-run leaves the census untouched"
      db.disconnect
    end
  end

  def test_lect_stage_dictionaries_restages_the_census_rows
    with_lect_shelf_dates_cli_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[lect stage-dictionaries]) }
      assert_nil status
      assert_match(/dictionary stats: 3 rows re-derived \(leme\)/, out)
      db = Nabu::Store.connect(config.catalog_path)
      rows = db[:dictionary_stats].order(:slug).select_map(%i[slug lect lect_basis])
      db.disconnect
      assert_equal [["leme-1604", "en:early", "rule:date-band"], ["leme-1700", "en", nil],
                    ["leme-1755", "en:late", "rule:date-band"]], rows
    end
  end

  # The forward half of the audit: a source whose dated documents the
  # inference would stage but that was never compiled is named, with the
  # command that compiles it; after infer-dates the line is gone.
  def test_lect_check_dates_names_sources_whose_inference_never_ran
    with_lect_dates_cli_env do |config|
      with_config(config) do
        out, _err, status = run_cli(%w[lect check-dates])
        assert_nil status
        assert_match(/edh\s+1 document datable onto lat:late, never compiled/, out)
        assert_match(/nabu lect infer-dates --source edh/, out)

        run_cli(%w[lect infer-dates])
        audit, = run_cli(%w[lect check-dates])
        refute_match(/never compiled/, audit)
        assert_match(/check-dates clean/, audit)
      end
    end
  end

  def test_lect_check_dates_flags_a_contradicted_ruling
    with_lect_dates_cli_env do |config|
      with_config(config) do
        run_cli(["lect", "assign", "urn:t:edh:late", "lat:arch", "--code", "lat"])
        out, _err, status = run_cli(%w[lect check-dates])
        assert_nil status
        assert_match(/urn:t:edh:late\s+lat:arch\s+dated 250\.\.450 outside band \[-700, -75\]/, out)
        assert_match(/1 finding/, out)
      end
    end
  end

  def test_lect_assign_refreshes_the_materialized_facet_and_withdraw_clears_it
    with_lects_cli_env(with_document: "urn:nabu:fixture:doc1") do |config|
      with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:fixture:doc1", "grc:koi"])
        db = Nabu::Store.connect(config.catalog_path)
        assert_equal ["grc:koi"],
                     db[:document_facets].where(facet: "lect").select_map(:value),
                     "a hand ruling refreshes the document's facet row in the same command"
        db.disconnect

        run_cli(["lect", "withdraw", "urn:nabu:fixture:doc1"])
        db = Nabu::Store.connect(config.catalog_path)
        assert_empty db[:document_facets].where(facet: "lect").all,
                     "withdrawing the ruling returns the document to identity — no row"
        db.disconnect
      end
    end
  end

  def test_lect_apply_rules_materializes_after_compiling
    with_lect_rules_cli_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[lect apply-rules]) }
      assert_nil status
      assert_match(/lect facet: 2 rows materialized/, out)
      db = Nabu::Store.connect(config.catalog_path)
      assert_equal %w[akk:ob akk:ob], db[:document_facets].where(facet: "lect").select_map(:value).sort
      db.disconnect
    end
  end

  # --verbose on the lect facet commands: the command's intro, then the
  # facet rewrite's two stage explanations, each once, on stderr; the
  # plain run carries none of it.
  def test_lect_materialize_verbose_explains_the_command_and_its_stages
    guide = Nabu::Ops::StageGuide
    with_lect_rules_cli_env do |config|
      out, err, status = with_config(config) { run_cli(%w[lect materialize --verbose]) }
      assert_nil status
      assert_equal 1, err.scan(guide.intro(:lect_materialize)).size
      %i[lect_facet_rewrite lect_facet_stats].each do |key|
        assert_equal 1, err.scan(guide.fetch(key).text).size, "#{key} explains once"
      end
      refute_includes out, guide.intro(:lect_materialize)

      _out, err, = with_config(config) { run_cli(%w[lect materialize]) }
      refute_includes err, guide.intro(:lect_materialize)
      refute_includes err, guide.fetch(:lect_facet_rewrite).text
    end
  end

  def test_lect_apply_rules_and_infer_dates_verbose_print_their_intros
    guide = Nabu::Ops::StageGuide
    with_lect_rules_cli_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[lect apply-rules --verbose]) }
      assert_nil status
      assert_equal 1, err.scan(guide.intro(:lect_apply_rules)).size
      assert_equal 1, err.scan(guide.fetch(:lect_facet_stats).text).size
    end
    with_lect_dates_cli_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[lect infer-dates --verbose]) }
      assert_nil status
      assert_equal 1, err.scan(guide.intro(:lect_infer_dates)).size
    end
  end

  def test_lect_materialize_recomputes_on_demand
    with_lect_rules_cli_env do |config|
      out, _err, status = with_config(config) { run_cli(%w[lect materialize]) }
      assert_nil status
      assert_match(/lect facet: 0 rows materialized/, out,
                   "no journal, no overrides under this root — every resolution is identity")
    end
  end

  # P58-6: the materialized lect rides show's standard facets line — the
  # resolution is visible wherever facets are, with no special-casing.
  def test_show_renders_the_materialized_lect_facet
    with_lects_cli_env(with_document: "urn:nabu:fixture:doc1") do |config|
      with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:fixture:doc1", "grc:koi"])
        out, _err, status = run_cli(%w[show urn:nabu:fixture:doc1])
        assert_nil status
        assert_match(/facets: .*lect=grc:koi/, out)
      end
    end
  end

  # Thor 1.5 ships a built-in `tree` command that every subclass inherits;
  # without an explicit namespace a subcommand class renders it under its
  # auto-namespace ("nabu lect_c_l_i tree") — listed in help yet not
  # invocable. The namespace pins keep the banner truthful AND the command
  # runnable at every level.
  def test_subcommand_help_carries_no_phantom_auto_namespace_entries
    %w[lect data].each do |sub|
      out, _err, status = run_cli(["help", sub])
      assert_nil status
      refute_match(/_c_l_i/, out, "#{sub}'s help must not leak the class auto-namespace")
      assert_match(/ #{sub} tree\s/, out, "the inherited tree command lists under the real namespace")
    end
  end

  def test_subcommand_tree_is_invocable
    out, _err, status = run_cli(%w[lect tree])
    assert_nil status
    assert_match(/assign/, out)
    assert_match(/withdraw/, out)
  end

  def test_lect_commands_require_the_module
    Dir.mktmpdir do |root|
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: File.join(root, "sources.yml"),
                                config_path: File.join(root, "config", "nabu.yml"))
      _out, err, status = with_config(config) do
        run_cli(["lect", "assign", "urn:nabu:x:1", "grc:koi", "--code", "grc"])
      end
      assert_equal 1, status
      assert_match(/nabu-lects module/, err)
    end
  end

  # P97 rider (owner ask 2026-09-11: "there needs to be a way to list
  # wired/unwired, enabled/disabled, locked/unlocked sources"): the six
  # STATE WORDS filter the registry — no catalog needed, so the view
  # works on a fresh box before any sync.
  def test_list_wired_and_unwired_filter_the_registry
    with_states_registry do |config|
      out, _err, status = with_config(config) { run_cli(%w[list wired]) }
      assert_nil status
      assert_includes out, "alpha"
      assert_includes out, "gated"
      refute_match(/^\s*beta\b/, out, "unwired sources stay out of the wired view")

      out, = with_config(config) { run_cli(%w[list unwired]) }
      assert_match(/^\s*beta\b/, out)
      refute_match(/^\s*alpha\b/, out)
    end
  end

  def test_list_enabled_and_disabled_read_the_box_profile
    with_states_registry do |config|
      out, = with_config(config) { run_cli(%w[list enabled]) }
      assert_match(/^\s*alpha\b/, out)
      refute_match(/^\s*beta\b/, out, "beta is not in the profile")

      out, = with_config(config) { run_cli(%w[list disabled]) }
      assert_match(/^\s*beta\b/, out)
      refute_match(/^\s*alpha\b/, out)
      assert_includes out, "nabu enable", "the disabled view carries its on-ramp"
    end
  end

  def test_list_locked_and_unlocked_read_the_availability_posture
    with_states_registry do |config|
      out, = with_config(config) { run_cli(%w[list locked]) }
      assert_match(/^\s*gated\b/, out)
      assert_includes out, "grant", "a locked row says why (grant-gated)"
      refute_match(/^\s*alpha\b/, out)

      out, = with_config(config) { run_cli(%w[list unlocked]) }
      assert_match(/^\s*alpha\b/, out)
      refute_match(/^\s*gated\b/, out)
    end
  end

  def test_list_state_views_need_no_catalog
    with_states_registry do |config|
      refute File.exist?(config.catalog_path)
      _out, _err, status = with_config(config) { run_cli(%w[list wired]) }
      assert_nil status, "state views read registry + profile only — a fresh box answers"
    end
  end

  private

  def with_env(pairs)
    saved = pairs.keys.to_h { |key| [key, ENV.fetch(key, nil)] }
    pairs.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    saved.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  # A config whose db/ has been fully built (catalog + fulltext index) by a real
  # parse-only sync of the two-document TestAdapter corpus. Yields the config.
  def with_indexed_corpus
    with_sync_env(wired: true) do |config|
      with_config(config) do
        capture_io { Nabu::CLI.start(%w[sync corpus --parse-only]) }
      end
      yield config
    end
  end

  # -- place: the Pleiades desk card (P44-2) ---------------------------------

  # An epigraphic corpus whose documents carry the parse-captured
  # place.pleiades id (metadata_json), plus — when +dump+ — the two-place
  # fixture gazetteer landed as canonical/pleiades/pleiades-places.json.gz,
  # exactly where `nabu sync pleiades` puts the real one.
  def with_place_corpus(dump: true)
    Dir.mktmpdir("nabu-cli-place") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      if dump
        dir = File.join(config.canonical_dir, "pleiades")
        FileUtils.mkdir_p(dir)
        File.binwrite(File.join(dir, "pleiades-places.json.gz"),
                      gzip_bytes(File.read(File.join(Nabu::TestSupport.fixtures("pleiades"), "dump.json"))))
      end
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_place_documents(catalog)
      catalog.disconnect
      yield config
    end
  end

  # A one-document Classical Tibetan corpus (P54-2): an xct passage whose
  # text is composed from the nabu-data fixture's own published vocabulary,
  # plus — when +synced+ — the fixture dataset landed under
  # canonical/nabu-data/, exactly where `nabu sync nabu-data` puts it.
  def with_tibetan_corpus(synced: true)
    Dir.mktmpdir("nabu-cli-xct") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      if synced
        dest = File.join(config.canonical_dir, "nabu-data")
        FileUtils.mkdir_p(dest)
        FileUtils.cp_r(Dir[File.join(Nabu::TestSupport.fixtures("nabu-data"), "*")], dest)
      end
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_tibetan_document(catalog)
      catalog.disconnect
      yield config
    end
  end

  def seed_tibetan_document(catalog)
    src = catalog[:sources].insert(slug: "kangyur", name: "Kangyur", adapter_class: "TestAdapter",
                                   license_class: "open", enabled: true)
    doc_id = catalog[:documents].insert(
      source_id: src, urn: "urn:x:bu", title: "Buston", language: "xct",
      content_sha256: "x", revision: 1, withdrawn: false
    )
    catalog[:passages].insert(
      document_id: doc_id, urn: "urn:x:bu:1", sequence: 0, language: "xct",
      text: BUSTON_OPENING, text_normalized: Nabu::Normalize.search_form(BUSTON_OPENING, language: "xct"),
      content_sha_raw: "x", revision: 1, withdrawn: false, annotations_json: "{}"
    )
  end

  def gzip_bytes(text)
    io = StringIO.new
    gz = Zlib::GzipWriter.new(io)
    gz.write(text)
    gz.close
    io.string
  end

  def seed_place_documents(catalog)
    { "isicily" => %w[a b], "edh" => %w[c] }.each do |slug, docs|
      src = catalog[:sources].insert(slug: slug, name: slug, adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      docs.each do |doc|
        doc_id = catalog[:documents].insert(
          source_id: src, urn: "urn:t:#{slug}:#{doc}", title: "Stone #{doc}", language: "grc",
          content_sha256: "x", revision: 1, withdrawn: false,
          metadata_json: JSON.generate({ "place" => { "ancient" => "Sparta", "pleiades" => "570685" } })
        )
        catalog[:passages].insert(
          document_id: doc_id, urn: "urn:t:#{slug}:#{doc}:1", sequence: 0, language: "grc",
          text: "χαῖρε", text_normalized: "χαιρε",
          content_sha_raw: "x", revision: 1, withdrawn: false, annotations_json: "{}"
        )
      end
    end
  end

  # A parallels (P15-1) corpus: an anchor line and a verbatim quoter that shares
  # FOUR non-contiguous phrase spans (the fillers ξξ*/ζζ break continuity), so
  # the quoter's evidence has four spans — compact elides the fourth, --long
  # expands it. Built and indexed through the real Indexer (no alignments).
  def with_parallels_corpus
    anchor = "ἄνδρα μοι ἔννεπε μοῦσα ξξ1 ξξ2 ξξ3 π2a π2b π2c π2d ξξ4 ξξ5 ξξ6 " \
             "π3a π3b π3c π3d ξξ7 ξξ8 ξξ9 π4a π4b π4c π4d"
    quoter = "λεγει ἄνδρα μοι ἔννεπε μοῦσα ζζ π2a π2b π2c π2d ζζ π3a π3b π3c π3d ζζ π4a π4b π4c π4d"
    Dir.mktmpdir("nabu-cli-parallels") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      src = catalog[:sources].insert(slug: "h", name: "Homer", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      seed_parallels_passage(catalog, src, "urn:h:od", "urn:h:od:1.1", anchor)
      seed_parallels_passage(catalog, src, "urn:q:full", "urn:q:full:1", quoter)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      fulltext.disconnect
      catalog.disconnect
      yield config
    end
  end

  # A one-passage Japanese corpus (P39-r3): "学問。天下" — the shinjitai 学 folds
  # to the traditional skeleton 學 in the index, so the pre-P39-r3 folded snippet
  # showed 學 the passage never held. Built and indexed through the real Indexer.
  def with_config_jpn_corpus
    Dir.mktmpdir("nabu-cli-jpn") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      src = catalog[:sources].insert(slug: "jp", name: "Kanbun", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      doc_id = catalog[:documents].insert(
        source_id: src, urn: "urn:jp:d", title: "Rongo", language: "jpn",
        content_sha256: "x", revision: 1, withdrawn: false
      )
      catalog[:passages].insert(
        document_id: doc_id, urn: "urn:jp:d:1", sequence: 0, language: "jpn",
        text: "学問。天下", text_normalized: Nabu::Normalize.search_form("学問。天下", language: "jpn"),
        content_sha_raw: "x", revision: 1, withdrawn: false, annotations_json: "{}"
      )
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      fulltext.disconnect
      catalog.disconnect
      yield config
    end
  end

  # A formula-miner (P15-5) corpus: one ASPR document whose refrain "saga hwaet
  # ic hatte" recurs across four riddle lines, each with unique tail words. Only
  # the catalog is needed (the miner reads text_normalized directly, no index).
  def with_formulas_corpus
    Dir.mktmpdir("nabu-cli-formulas") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      src = catalog[:sources].insert(slug: "aspr", name: "ASPR", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      doc_id = catalog[:documents].insert(
        source_id: src, urn: "urn:nabu:aspr:riddle", title: "Riddles", language: "ang",
        content_sha256: "x", revision: 1, withdrawn: false
      )
      ["foo bar", "baz qux", "alpha beta", "gamma delta"].each_with_index do |tail, i|
        text = "saga hwaet ic hatte #{tail}"
        catalog[:passages].insert(
          document_id: doc_id, urn: "urn:nabu:aspr:riddle:#{i}", sequence: i, language: "ang",
          text: text, text_normalized: Nabu::Normalize.search_form(text, language: "ang"),
          content_sha_raw: "x", revision: 1, withdrawn: false, annotations_json: "{}"
        )
      end
      catalog.disconnect
      yield config
    end
  end

  # A list (P22-1) corpus: a passage shelf with live/withdrawn/retired
  # documents, a mixed license story and one dated document; a dictionary
  # shelf; and a manifest-collection shelf — everything `nabu list` renders,
  # seeded directly (no fulltext index needed: list reads only the catalog).

  def with_states_registry
    Dir.mktmpdir("nabu-cli-states") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        alpha:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
        beta:
          adapter: TestAdapter
          wired: false
          sync_policy: manual
        gated:
          adapter: TestAdapter
          wired: true
          availability: blocked
          sync_policy: manual
      YAML
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      Nabu::Profile.new(%w[alpha gated]).save(config.profile_path)
      yield config
    end
  end

  def with_list_corpus
    Dir.mktmpdir("nabu-cli-list") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        shelf:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
        lex:
          adapter: TestAdapter
          wired: true
          sync_policy: frozen
        library:
          adapter: TestAdapter
          wired: true
          kind: shelf
      YAML
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_list_shelf(catalog)
      seed_list_lex(catalog)
      seed_list_library(catalog)
      # Seeded directly (bypassing the loader) - re-derive the write-time census (P42-0).
      Nabu::Store::SourceStats.derive!(catalog, note: "test seed")
      catalog.disconnect
      yield config
    end
  end

  # The list-corpus rig plus a research-axes registry (config/axes.yml beside
  # sources.yml) and an `axes:` membership on every source (P35-1). shelf is
  # the classicist's; lex is dual-tagged slavic AND reference (D35 dual-tagging);
  # library is the slavicist's. Personas are custom so tests can pin verbatim.
  # P47-r1: a minimal corpus for `show --random --parallel` — one source
  # declaring the -en sibling family, one translated document (matching
  # suffixes), one untranslated, the -en sibling marked kind=translation.
  # (Named distinctly: an older with_parallel_corpus rig exists below.)
  def with_sibling_corpus
    Dir.mktmpdir("nabu-cli-siblings") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        elephantine:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
          siblings: ["-en"]
        lone:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
      YAML
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      # The slug is a SHIPPED one on purpose: SiblingFamilies.default reads
      # the installation's own sources.yml (a global grammar fact, never the
      # test config) — elephantine's siblings: ["-en"] declaration is what
      # this rig exercises end-to-end.
      src = catalog[:sources].insert(slug: "elephantine", name: "Elephantine", adapter_class: "TestAdapter",
                                     license_class: "attribution", enabled: true)
      seed = lambda do |urn, language, metadata, texts|
        doc = catalog[:documents].insert(
          source_id: src, urn: urn, title: urn.split(":").last, language: language,
          content_sha256: "x", revision: 1, metadata_json: JSON.generate(metadata)
        )
        texts.each_with_index do |(suffix, text), index|
          catalog[:passages].insert(
            document_id: doc, urn: "#{urn}:#{suffix}", sequence: index, language: language,
            text: text, text_normalized: text, content_sha_raw: "x", revision: 1
          )
        end
      end
      seed.call("urn:nabu:elephantine:d1", "grc", {}, [%w[1 μῆνιν], %w[2 ἄειδε]])
      seed.call("urn:nabu:elephantine:d1-en", "eng", { "kind" => "translation" },
                [%w[1 Wrath], %w[2 sing]])
      seed.call("urn:nabu:elephantine:d2", "grc", {}, [%w[1 ἄνδρα]])
      lone = catalog[:sources].insert(slug: "lone", name: "Lone", adapter_class: "TestAdapter",
                                      license_class: "attribution", enabled: true)
      doc = catalog[:documents].insert(
        source_id: lone, urn: "urn:nabu:lone:solo", title: "solo", language: "grc",
        content_sha256: "x", revision: 1
      )
      catalog[:passages].insert(
        document_id: doc, urn: "urn:nabu:lone:solo:1", sequence: 0, language: "grc",
        text: "t", text_normalized: "t", content_sha_raw: "x", revision: 1
      )
      Nabu::Store::SourceStats.derive!(catalog, note: "test seed")
      catalog.disconnect
      yield config
    end
  end

  def with_axis_corpus(unsynced: false)
    Dir.mktmpdir("nabu-cli-axis") do |root|
      File.write(File.join(root, "axes.yml"), <<~YAML)
        classical:
          persona: "The Classicist — Greek and Latin, Homer to the grammarians."
          desc: "The Greco-Roman literary lane."
        slavic:
          persona: "The Slavicist — Cyril and Methodius to the damaskini."
          desc: "Old Church Slavonic and its daughters."
        reference:
          persona: "The Lexicographer — the dictionary shelves."
          desc: "The reference works."
      YAML
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        shelf:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
          axes: [classical]
        lex:
          adapter: TestAdapter
          wired: true
          sync_policy: frozen
          axes: [slavic, reference]
        library:
          adapter: TestAdapter
          wired: true
          kind: shelf
          axes: [slavic]
      YAML
      # P77-r5: a REGISTERED member with no catalog rows yet (the state
      # between `nabu enable` and the first `nabu sync`) — opt-in so the
      # base-rig tests keep their all-synced world.
      if unsynced
        File.write(sources, "#{File.read(sources)}newbie:\n  adapter: TestAdapter\n  " \
                            "wired: false\n  sync_policy: manual\n  axes: [classical]\n")
      end
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_list_shelf(catalog)
      seed_list_lex(catalog)
      seed_list_library(catalog)
      # Seeded directly (bypassing the loader) - re-derive the write-time census (P42-0).
      Nabu::Store::SourceStats.derive!(catalog, note: "test seed")
      catalog.disconnect
      yield config
    end
  end

  # P48-r3: one desk (poly), one member (pack) holding MANY languages —
  # "big" with 3 docs, l01..l11 with one each — the axis card's languages
  # render-cap rig (compact shows ten + "… and 2 more"; --long lifts).
  def with_axis_polyglot_corpus
    Dir.mktmpdir("nabu-cli-poly") do |root|
      File.write(File.join(root, "axes.yml"), <<~YAML)
        poly:
          persona: "The Polyglot — every language at one desk."
          desc: "The multilingual pack lane."
      YAML
      sources = File.join(root, "sources.yml")
      # A dedicated (non-pack) member: the cap test pins the render cap on
      # the desk-proper headline. (It used to double as the old asymmetry
      # proof via multilingual: true — the desk-proper split retired that:
      # a pack's codes now ride the labelled spillover tail instead.)
      File.write(sources, <<~YAML)
        pack:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
          axes: [poly]
      YAML
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      src = catalog[:sources].insert(slug: "pack", name: "Pack", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      3.times { |i| seed_list_document(catalog, src, "urn:nabu:pack:big#{i}", "Big #{i}", "big") }
      (1..11).each do |i|
        code = format("l%02d", i)
        seed_list_document(catalog, src, "urn:nabu:pack:#{code}", code, code)
      end
      Nabu::Store::SourceStats.derive!(catalog, note: "test seed")
      catalog.disconnect
      yield config
    end
  end

  # P49-r4: the pack-vs-dedicated attribution rig. Desk poly holds pack
  # (multilingual: true — the structurally-unbounded language pack) and
  # deskmate (a dedicated source, language anchor); desk mono holds
  # dedicated, whose language shared the pack ALSO touches with one doc.
  # Gold lemma rows ride the real Indexer so the desk gold line has
  # something to sum: anchor 2 rows (deskmate), packish 2 + shared 1
  # (pack — from the poly desk, reachable only via the pack) and shared 2
  # more (dedicated).
  def with_axis_pack_corpus
    Dir.mktmpdir("nabu-cli-pack") do |root|
      File.write(File.join(root, "axes.yml"), <<~YAML)
        poly:
          persona: "The Polyglot — every language at one desk."
          desc: "The multilingual pack lane."
        mono:
          persona: "The Monoglot — one language, read deep."
          desc: "The dedicated lane."
      YAML
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        pack:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
          axes: [poly]
          multilingual: true
        deskmate:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
          axes: [poly]
        dedicated:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
          axes: [mono]
      YAML
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      pack = catalog[:sources].insert(slug: "pack", name: "Pack", adapter_class: "TestAdapter",
                                      license_class: "open", enabled: true)
      seed_lemma_document(catalog, pack, "urn:nabu:pack:shared", "shared", lemmas: %w[s1])
      seed_lemma_document(catalog, pack, "urn:nabu:pack:pk1", "packish", lemmas: %w[p1])
      seed_lemma_document(catalog, pack, "urn:nabu:pack:pk2", "packish", lemmas: %w[p2])
      mate = catalog[:sources].insert(slug: "deskmate", name: "Deskmate", adapter_class: "TestAdapter",
                                      license_class: "open", enabled: true)
      seed_lemma_document(catalog, mate, "urn:nabu:deskmate:a1", "anchor", lemmas: %w[a1 a2])
      dedicated = catalog[:sources].insert(slug: "dedicated", name: "Dedicated",
                                           adapter_class: "TestAdapter",
                                           license_class: "open", enabled: true)
      seed_lemma_document(catalog, dedicated, "urn:nabu:dedicated:s1", "shared", lemmas: %w[d1])
      seed_lemma_document(catalog, dedicated, "urn:nabu:dedicated:s2", "shared", lemmas: %w[d2])
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::SourceStats.derive!(catalog, note: "test seed")
      catalog.disconnect
      yield config
    end
  end

  # One document with one passage per lemma, each passage carrying one
  # gold-lemmatized token (the Indexer mints the passage_lemmas rows).
  def seed_lemma_document(catalog, source_id, urn, language, lemmas:)
    doc = catalog[:documents].insert(
      source_id: source_id, urn: urn, title: urn.split(":").last, language: language,
      content_sha256: "x", revision: 1, withdrawn: false
    )
    lemmas.each_with_index do |lemma, i|
      catalog[:passages].insert(
        document_id: doc, urn: "#{urn}:#{i + 1}", sequence: i, language: language,
        text: lemma, text_normalized: lemma, content_sha_raw: "x", revision: 1, withdrawn: false,
        annotations_json: JSON.generate({ "tokens" => [{ "lemma" => lemma, "form" => lemma }] })
      )
    end
  end

  def seed_list_shelf(catalog)
    src = catalog[:sources].insert(slug: "shelf", name: "Shelf", adapter_class: "TestAdapter",
                                   license: "CC BY-NC 4.0 (compiled by Test)",
                                   license_class: "nc", enabled: true)
    alpha = seed_list_document(catalog, src, "urn:nabu:shelf:alpha", "Alpha", "grc", override: "open")
    seed_list_passage(catalog, alpha, "urn:nabu:shelf:alpha:1", 0, "grc")
    seed_list_passage(catalog, alpha, "urn:nabu:shelf:alpha:2", 1, "grc")
    catalog[:document_axes].insert(document_id: alpha, not_before: -113, not_after: 602, axis_source: "hgv")
    beta = seed_list_document(catalog, src, "urn:nabu:shelf:beta", "Beta", "lat", retired: true)
    seed_list_passage(catalog, beta, "urn:nabu:shelf:beta:1", 0, "lat")
    gone = seed_list_document(catalog, src, "urn:nabu:shelf:gone", "Gone", "grc", withdrawn: true)
    seed_list_passage(catalog, gone, "urn:nabu:shelf:gone:1", 0, "grc")
  end

  def seed_list_lex(catalog)
    src = catalog[:sources].insert(slug: "lex", name: "Lexica", adapter_class: "TestAdapter",
                                   license_class: "attribution", enabled: true)
    dict = catalog[:dictionaries].insert(source_id: src, slug: "sla-pro", title: "Proto-Slavic",
                                         language: "sla-pro")
    [["n1", "bʰer-", "bher-", "to carry"], ["n2", "bogъ", "bogъ", "god"]].each do |id, head, folded, gloss|
      catalog[:dictionary_entries].insert(
        dictionary_id: dict, urn: "urn:nabu:dict:sla-pro:#{id}", entry_id: id, key_raw: head,
        headword: head, headword_folded: folded, gloss: gloss, body: "#{head} body",
        content_sha256: "x", revision: 1, withdrawn: false
      )
    end
  end

  def seed_list_library(catalog)
    src = catalog[:sources].insert(slug: "library", name: "Library", adapter_class: "TestAdapter",
                                   license_class: "research_private", enabled: true)
    %w[slavistics:leskien slavistics:jagic articles:vaillant].each do |tail|
      seed_list_document(catalog, src, "urn:nabu:library:#{tail}", tail, "deu")
    end
  end

  def seed_list_document(catalog, source_id, urn, title, language, override: nil, withdrawn: false, retired: false)
    catalog[:documents].insert(
      source_id: source_id, urn: urn, title: title, language: language,
      license_override: override, content_sha256: "x", revision: 1,
      withdrawn: withdrawn, retired_upstream: retired
    )
  end

  def seed_list_passage(catalog, doc_id, urn, sequence, language)
    catalog[:passages].insert(
      document_id: doc_id, urn: urn, sequence: sequence, language: language,
      text: "text #{sequence}", text_normalized: "text #{sequence}",
      content_sha_raw: "x", revision: 1, withdrawn: false, annotations_json: "{}"
    )
  end

  def seed_parallels_passage(catalog, source_id, doc_urn, passage_urn, text)
    doc_id = catalog[:documents].insert(
      source_id: source_id, urn: doc_urn, title: doc_urn, language: "grc",
      content_sha256: "x", revision: 1, withdrawn: false
    )
    catalog[:passages].insert(
      document_id: doc_id, urn: passage_urn, sequence: 0, language: "grc",
      text: text, text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
      content_sha_raw: "x", revision: 1, withdrawn: false, annotations_json: "{}"
    )
  end

  # -- the exhausted-inner-window honesty hint (P35-6, dev-loop §6b) ---------
  # The P34 gate repro at the CLI: a corpus where the limit×10 inner window
  # fills with rows the catalog-side filter rejects, so every search surface
  # serves a clean-looking empty page — which must now announce itself.

  # Ten short open/lat rows dominate the bm25 (and urn-ordered lemma) inner
  # window; the one row the filters WANT sits beyond it: a grc passage for
  # --lang (--near / --fuzzy — plain text search finds it in-MATCH since
  # P42-3), an nc λέγω attestation for --lemma --license nc. Fuzzy scope
  # covers the whole corpus.
  def with_window_corpus
    Dir.mktmpdir("nabu-cli-window") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_window_corpus(catalog)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, fuzzy_slugs: %w[open nc])
      fulltext.disconnect
      catalog.disconnect
      yield config
    end
  end

  def seed_window_corpus(catalog)
    open_id = catalog[:sources].insert(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                       license_class: "open", enabled: true)
    nc_id = catalog[:sources].insert(slug: "nc", name: "NC", adapter_class: "TestAdapter",
                                     license_class: "nc", enabled: true)
    lat_doc = window_document(catalog, open_id, "urn:w:lat", "lat")
    10.times do |i|
      window_passage(catalog, lat_doc, "urn:w:lat:#{i}", "arma virumque cano", i, "lat",
                     lemmas: [%w[λέγω λέγειν]])
    end
    grc_doc = window_document(catalog, open_id, "urn:w:grc", "grc")
    window_passage(catalog, grc_doc, "urn:w:grc:1",
                   "arma sits before cano yet far down the rank because this passage carries many more words",
                   0, "grc")
    nc_doc = window_document(catalog, nc_id, "urn:w:nc", "grc")
    window_passage(catalog, nc_doc, "urn:w:nc:1", "εἶπας", 0, "grc", lemmas: [%w[λέγω εἶπας]])
    tok_doc = window_document(catalog, open_id, "urn:w:tok", "hbo")
    window_passage(catalog, tok_doc, "urn:w:tok:1", "בָּרָא", 0, "hbo",
                   raw_tokens: [{ "form" => "בָּרָא", "lemma" => "ברא", "gloss" => "create",
                                  "osm" => "HVqp3ms", "lang" => "hbo" }])
  end

  def window_document(catalog, source_id, urn, language)
    catalog[:documents].insert(
      source_id: source_id, urn: urn, title: urn, language: language,
      content_sha256: "x", revision: 1, withdrawn: false
    )
  end

  def window_passage(catalog, doc_id, urn, text, sequence, language, lemmas: [], raw_tokens: [])
    tokens = lemmas.map { |lemma, form| { "lemma" => lemma, "form" => form } } + raw_tokens
    catalog[:passages].insert(
      document_id: doc_id, urn: urn, sequence: sequence, language: language,
      text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
      content_sha_raw: "x", revision: 1, withdrawn: false,
      annotations_json: JSON.generate({ "tokens" => tokens })
    )
  end

  # A dated corpus (P15-2): three papyri with document_axes rows spanning BCE→CE,
  # indexed through the real Indexer, for the CLI date/place surfaces.
  def with_dated_corpus(century_words: false)
    Dir.mktmpdir("nabu-cli-dated") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      src = catalog[:sources].insert(slug: "p", name: "Papyri", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      seed_dated_passage(catalog, src, "urn:nabu:ddbdp:a", "στρατηγος αγαθος", -113, -113, "Oxyrhynchus")
      seed_dated_passage(catalog, src, "urn:nabu:ddbdp:b", "στρατηγος κακος", 591, 602, "Arsinoites")
      seed_dated_passage(catalog, src, "urn:nabu:ddbdp:c", "στρατηγος μεγας", -30, 14, "Oxyrhynchus")
      # Facet rows (P17-2): a/b faceted, c honestly unfaceted — the dated
      # corpus doubles as the facet-composition fixture.
      seed_facet(catalog, "urn:nabu:ddbdp:a", "genre", "epitaph", "titsep?")
      seed_facet(catalog, "urn:nabu:ddbdp:a", "province", "Pannonia inferior", "PaI")
      seed_facet(catalog, "urn:nabu:ddbdp:b", "genre", "votive inscription", "titsac")
      seed_facet(catalog, "urn:nabu:ddbdp:b", "province", "Britannia", "Bri")
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      # fuzzy_slugs (P16-4): the dated corpus doubles as the fuzzy+date
      # composition fixture — the "p" shelf is documentary by construction.
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil, fuzzy_slugs: ["p"])
      fulltext.disconnect
      Nabu::Store::CenturyWords.rebuild!(catalog: catalog, fulltext_path: config.fulltext_path) if century_words
      catalog.disconnect
      yield config
    end
  end

  # A tiny Sumerian corpus + the OSL fixture landed under canonical/osl/,
  # exactly where `nabu sync osl` puts the real one (P75 C-4): doc a reads
  # `ag` (a value of AK 𒀝), doc b reads none of AK's values.
  def with_sign_corpus
    Dir.mktmpdir("nabu-cli-sign") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      osl_dir = File.join(config.canonical_dir, "osl", "00lib")
      FileUtils.mkdir_p(osl_dir)
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"),
                   File.join(osl_dir, "osl.asl"))
      FileUtils.cp_r(File.join(Nabu::TestSupport.fixtures("osl"), "00etc"), File.join(config.canonical_dir, "osl"))
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      Nabu::Store::SignConcordances.rebuild!(catalog: catalog, canonical_dir: config.canonical_dir)
      src = catalog[:sources].insert(slug: "cdli", name: "CDLI", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      { "urn:c:a" => "lugal ag dumu", "urn:c:b" => "nu banda" }.each do |urn, text|
        doc_id = catalog[:documents].insert(source_id: src, urn: urn, title: urn, language: "sux",
                                            content_sha256: "x", revision: 1, withdrawn: false)
        catalog[:passages].insert(
          document_id: doc_id, urn: "#{urn}:1", sequence: 0, language: "sux", text: text,
          text_normalized: Nabu::Normalize.search_form(text, language: "sux"),
          content_sha_raw: "x", revision: 1, withdrawn: false
        )
      end
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
      fulltext.disconnect
      catalog.disconnect
      yield config
    end
  end

  # A loans (P34-2) corpus: one Coptic-shaped source ("cs") whose passages
  # carry the P17-1 loans annotation ({code => token count}, the loader's own
  # canonical_json), one loan-free source ("plain") — trigram-indexed so the
  # fuzzy composition is testable.
  def with_loans_corpus
    Dir.mktmpdir("nabu-cli-loans") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      cs = catalog[:sources].insert(slug: "cs", name: "Coptic", adapter_class: "TestAdapter",
                                    license_class: "open", enabled: true)
      plain = catalog[:sources].insert(slug: "plain", name: "Plain", adapter_class: "TestAdapter",
                                       license_class: "open", enabled: true)
      seed_loan_document(catalog, cs, "urn:nabu:cs:a", "Alpha",
                         [["ⲡⲛⲟⲩⲧⲉ ⲛⲁⲅⲁⲑⲟⲥ", { "grc" => 2 }], ["ⲡⲛⲟⲩⲧⲉ ⲡⲉ", { "grc" => 1 }]])
      seed_loan_document(catalog, cs, "urn:nabu:cs:b", "Beta",
                         [["ⲡⲛⲟⲩⲧⲉ ⲥⲁⲃⲃⲁⲧⲟⲛ", { "hbo" => 1, "Akkadian" => 1 }]])
      seed_loan_document(catalog, cs, "urn:nabu:cs:c", "Gamma", [["ⲡⲛⲟⲩⲧⲉ ⲟⲩⲟⲉⲓⲛ", nil]])
      seed_loan_document(catalog, plain, "urn:nabu:plain:a", "Plain", [["ⲡⲛⲟⲩⲧⲉ", nil]])
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil,
                                    fuzzy_slugs: %w[cs plain])
      fulltext.disconnect
      catalog.disconnect
      yield config
    end
  end

  # Build the loans posting over the loans corpus's "cs" shelf (the
  # rebuild stage's projection, roster named for the test slug).
  def post_loans(config)
    catalog = Nabu::Store.connect(config.catalog_path)
    Nabu::Store::LoanIndex.rebuild!(catalog: catalog, sources: %w[cs])
  ensure
    catalog&.disconnect
  end

  def seed_loan_document(catalog, source_id, doc_urn, title, passages)
    doc_id = catalog[:documents].insert(
      source_id: source_id, urn: doc_urn, title: title, language: "cop",
      content_sha256: doc_urn, revision: 1, withdrawn: false
    )
    passages.each_with_index do |(text, loans), seq|
      annotations = { "tokens" => [] }
      annotations["loans"] = loans if loans
      catalog[:passages].insert(
        document_id: doc_id, urn: "#{doc_urn}:#{seq + 1}", sequence: seq, language: "cop",
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: "cop"),
        annotations_json: Nabu::Store::ContentHash.canonical_json(annotations),
        content_sha_raw: "#{doc_urn}p#{seq}", revision: 1, withdrawn: false
      )
    end
  end

  # A fuzzy (P16-4) corpus: one documentary source ("pap", trigram-indexed)
  # and one literary source ("lit", word-index only) sharing a damaged-text
  # fragment, built through the real Indexer with the documentary scope.
  def with_fuzzy_corpus
    Dir.mktmpdir("nabu-cli-fuzzy") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      pap = catalog[:sources].insert(slug: "pap", name: "Papyri", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      lit = catalog[:sources].insert(slug: "lit", name: "Literary", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      seed_fuzzy_passage(catalog, pap, "urn:nabu:pap:a", "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος")
      seed_fuzzy_passage(catalog, lit, "urn:nabu:lit:a", "μῆνιν ἄειδε θεὰ καὶ ὀλόμπιος ἀοιδός")
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil, fuzzy_slugs: ["pap"])
      fulltext.disconnect
      catalog.disconnect
      yield config
    end
  end

  def seed_fuzzy_passage(catalog, source_id, doc_urn, text)
    doc_id = catalog[:documents].insert(
      source_id: source_id, urn: doc_urn, title: doc_urn, language: "grc",
      content_sha256: doc_urn, revision: 1, withdrawn: false
    )
    catalog[:passages].insert(
      document_id: doc_id, urn: "#{doc_urn}:1", sequence: 0, language: "grc",
      text: text, text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
      content_sha_raw: "#{doc_urn}p", revision: 1, withdrawn: false, annotations_json: "{}"
    )
  end

  def seed_facet(catalog, doc_urn, facet, value, raw)
    doc_id = catalog[:documents].where(urn: doc_urn).get(:id)
    catalog[:document_facets].insert(document_id: doc_id, facet: facet, value: value, raw: raw)
  end

  # A meter (P45-5) corpus: one Latin source, one SCANNED passage (a P44-7
  # pedecerto-model meter enrichment, kind="meter") + one unscanned passage
  # sharing the search term. scanned: false leaves the meter layer empty (the
  # explains-itself case).
  def with_meter_corpus(scanned: true)
    Dir.mktmpdir("nabu-cli-meter") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      src = catalog[:sources].insert(slug: "vg", name: "Vergil", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      scanned_id = seed_plain_passage(catalog, src, "urn:nabu:vg:a", "arma uirumque cano")
      seed_plain_passage(catalog, src, "urn:nabu:vg:b", "arma alia linea")
      if scanned
        Nabu::Store::Enrichment.write!(catalog, passage_id: scanned_id, kind: "meter",
                                                model: "pedecerto", model_version: "test",
                                                payload: { "meter" => "H", "pattern" => "DSDS" })
      end
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      fulltext.disconnect
      catalog.disconnect
      yield config
    end
  end

  def seed_plain_passage(catalog, source_id, doc_urn, text, language: "lat")
    doc_id = catalog[:documents].insert(
      source_id: source_id, urn: doc_urn, title: doc_urn, language: language,
      content_sha256: doc_urn, revision: 1, withdrawn: false
    )
    catalog[:passages].insert(
      document_id: doc_id, urn: "#{doc_urn}:1", sequence: 0, language: language,
      text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
      content_sha_raw: "#{doc_urn}p", revision: 1, withdrawn: false, annotations_json: "{}"
    )
  end

  # A tiny indexed corpus for `search --lect` (P57-4): the nabu-lects
  # fixture registry + the REAL config/lect_overrides.yml (so the ratified
  # derom override actually engages), one la-med passage under "texts"
  # (resolves via the universal codemap to lat:med) and one Greek passage
  # (an unrelated anchor — proves the filter actually excludes).
  def with_lect_search_corpus
    Dir.mktmpdir("nabu-cli-lect-search") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources, config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      FileUtils.mkdir_p(File.join(root, "config"))
      FileUtils.cp(File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml"),
                   File.join(root, "config", "lect_overrides.yml"))
      dest = File.join(config.canonical_dir, "nabu-lects")
      FileUtils.mkdir_p(dest)
      FileUtils.cp_r(Dir[File.join(Nabu::TestSupport.fixtures("nabu-lects"), "*")], dest)

      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      texts = catalog[:sources].insert(slug: "texts", name: "Texts", adapter_class: "TestAdapter",
                                       license_class: "open", enabled: true)
      seed_plain_passage(catalog, texts, "urn:nabu:test:lamed", "arma uirumque cano", language: "la-med")
      seed_plain_passage(catalog, texts, "urn:nabu:test:grc", "μηνιν αειδε", language: "grc")
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      fulltext.disconnect
      catalog.disconnect
      yield config
    end
  end

  def seed_dated_passage(catalog, source_id, doc_urn, text, not_before, not_after, place)
    doc_id = catalog[:documents].insert(
      source_id: source_id, urn: doc_urn, title: doc_urn, language: "grc",
      content_sha256: doc_urn, revision: 1, withdrawn: false
    )
    catalog[:passages].insert(
      document_id: doc_id, urn: "#{doc_urn}:1", sequence: 0, language: "grc",
      text: text, text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
      content_sha_raw: "#{doc_urn}p", revision: 1, withdrawn: false, annotations_json: "{}"
    )
    catalog[:document_axes].insert(
      document_id: doc_id, not_before: not_before, not_after: not_after,
      precision: "low", place_name: place, axis_source: "hgv"
    )
  end

  # An on-disk two-witness alignment corpus (P11-3): a registry file, a
  # catalog with the greek-nt/marianus MARK 2.3 sentences (real live-catalog
  # snippets, sentence-id urns, verse identity in the token citation_parts),
  # and — unless indexed: false — the fulltext db with alignment_refs built.
  def with_aligned_corpus(registry: nil, extra_witness: nil, indexed: true)
    Dir.mktmpdir("nabu-cli-align") do |root|
      config = aligned_corpus_config(root, registry, extra_witness)
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_aligned_witnesses(catalog)
      index_aligned_corpus(config, catalog) if indexed
      catalog.disconnect
      yield config
    end
  end

  # A two-witness Psalms corpus (P13-5): the LXX shepherd verse at Greek 22.1
  # and the WEB shepherd verse at Hebrew 23.1, so the numbering remap is
  # exercised end to end through the CLI render.
  def with_psalms_corpus(registry)
    Dir.mktmpdir("nabu-cli-psalms") do |root|
      alignments = File.join(root, "alignments.yml")
      File.write(alignments, registry)
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources, alignments_path: alignments,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_psalms_witnesses(catalog)
      index_aligned_corpus(config, catalog)
      catalog.disconnect
      yield config
    end
  end

  def seed_psalms_witnesses(catalog)
    source_id = catalog[:sources].insert(
      slug: "bible", name: "Bible", adapter_class: "TestAdapter", license_class: "attribution",
      enabled: true
    )
    [["urn:cts:greekLit:tlg0527.tlg027.1st1K-grc1", "Psalmi", "grc", "22.1", "Κύριος ποιμαίνει με"],
     ["urn:nabu:eng-web:psa", "Psalms", "eng", "23.1",
      "Yahweh is my shepherd: I shall lack nothing."]].each do |doc_urn, title, lang, tail, text|
      doc_id = catalog[:documents].insert(
        source_id: source_id, urn: doc_urn, title: title, language: lang,
        content_sha256: "x", revision: 1, withdrawn: false
      )
      catalog[:passages].insert(
        document_id: doc_id, urn: "#{doc_urn}:#{tail}", sequence: 0, language: lang,
        text: text, text_normalized: text, content_sha_raw: "x", revision: 1, withdrawn: false,
        annotations_json: "{}"
      )
    end
  end

  def aligned_corpus_config(root, registry, extra_witness)
    yaml = registry || <<~YAML
      nt:
        title: "New Testament (parallel witnesses)"
        witnesses:
          - document: urn:nabu:proiel:greek-nt
          - document: urn:nabu:proiel:marianus
    YAML
    yaml += "    - document: #{extra_witness}\n" if extra_witness
    alignments = File.join(root, "alignments.yml")
    File.write(alignments, yaml)
    sources = File.join(root, "sources.yml")
    File.write(sources, "# none\n")
    Nabu::Config.new(
      canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
      sources_path: sources, alignments_path: alignments,
      config_path: File.join(File.dirname(sources), "config", "nabu.yml")
    )
  end

  def seed_aligned_witnesses(catalog)
    source_id = catalog[:sources].insert(
      slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter", license_class: "nc",
      enabled: true
    )
    [["greek-nt", "Greek NT", "grc",
      "καὶ ἔρχονται φέροντες πρὸς αὐτὸν παραλυτικὸν αἰρόμενον ὑπὸ τεσσάρων."],
     ["marianus", "Codex Marianus", "chu",
      "Ꙇ придѫ къ немоу носѧште ослабленъ жилами. носимъ четꙑрьми."]].each do |tail, title, lang, text|
      doc_id = catalog[:documents].insert(
        source_id: source_id, urn: "urn:nabu:proiel:#{tail}", title: title, language: lang,
        content_sha256: "x", revision: 1, withdrawn: false
      )
      catalog[:passages].insert(
        document_id: doc_id, urn: "urn:nabu:proiel:#{tail}:1", sequence: 0, language: lang,
        text: text, text_normalized: text, content_sha_raw: "x", revision: 1, withdrawn: false,
        annotations_json: JSON.generate(
          "citation" => "MARK 2.3",
          "tokens" => [{ "citation_part" => "MARK 2.3", "form" => "x" }]
        )
      )
    end
  end

  # A synced+indexed corpus for range/chapter align tests: two cts-verse
  # witnesses over Jonah 1 — "full" attests vv. 1..10, "partial" only 1 and 3.
  def range_registry_yaml
    <<~YAML
      ot:
        witnesses:
          - label: full
            extractor: cts-verse
            documents:
              JON: urn:nabu:src-a:jon
          - label: partial
            extractor: cts-verse
            documents:
              JON: urn:nabu:src-b:jon
    YAML
  end

  def with_range_corpus
    Dir.mktmpdir("nabu-cli-range") do |root|
      config = aligned_corpus_config(root, range_registry_yaml, nil)
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_range_witnesses(catalog)
      index_aligned_corpus(config, catalog)
      catalog.disconnect
      yield config
    end
  end

  # Jonah 1 with a THIRD witness (ghost) whose document is never seeded — it is
  # not_synced across the whole range, so P11-9 lifts it to the header summary
  # and drops it from every per-ref block. full/partial seed as usual.
  def with_absent_range_corpus
    yaml = <<~YAML
      ot:
        witnesses:
          - label: full
            extractor: cts-verse
            documents:
              JON: urn:nabu:src-a:jon
          - label: partial
            extractor: cts-verse
            documents:
              JON: urn:nabu:src-b:jon
          - label: ghost
            extractor: cts-verse
            documents:
              JON: urn:nabu:src-z:jon
    YAML
    Dir.mktmpdir("nabu-cli-absent") do |root|
      config = aligned_corpus_config(root, yaml, nil)
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_range_witnesses(catalog) # src-a + src-b only; src-z stays unsynced
      index_aligned_corpus(config, catalog)
      catalog.disconnect
      yield config
    end
  end

  def seed_range_witnesses(catalog)
    source_id = catalog[:sources].insert(
      slug: "bible", name: "Bible", adapter_class: "TestAdapter", license_class: "open", enabled: true
    )
    seed_verse_book(catalog, source_id, "urn:nabu:src-a:jon", "ΙΩΝΑΣ", "grc",
                    (1..10).map { |v| ["1.#{v}", "greek verse #{v}"] })
    seed_verse_book(catalog, source_id, "urn:nabu:src-b:jon", "Jonas", "lat",
                    [["1.1", "latin one"], ["1.3", "latin three"]])
  end

  def seed_verse_book(catalog, source_id, urn, title, lang, verses)
    doc_id = catalog[:documents].insert(
      source_id: source_id, urn: urn, title: title, language: lang,
      content_sha256: "x", revision: 1, withdrawn: false
    )
    verses.each_with_index do |(tail, text), sequence|
      catalog[:passages].insert(
        document_id: doc_id, urn: "#{urn}:#{tail}", sequence: sequence, language: lang,
        text: text, text_normalized: text, content_sha_raw: "x", revision: 1,
        withdrawn: false, annotations_json: "{}"
      )
    end
  end

  def index_aligned_corpus(config, catalog)
    FileUtils.mkdir_p(File.dirname(config.fulltext_path))
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
    Nabu::Store::Indexer.rebuild!(
      catalog: catalog, fulltext: fulltext,
      alignments: Nabu::AlignmentRegistry.load(config.alignments_path)
    )
    fulltext.disconnect
  end

  # A synced-and-indexed corpus with one document whose two passages carry the
  # keyword in different-length words (μῆνιν vs μηνιτισι), matched by one
  # prefix query — the KWIC alignment rig. Same parse-only sync pipeline.
  def with_kwic_corpus
    Dir.mktmpdir("nabu-cli-kwic") do |root|
      corpus = File.join(root, "canonical", "corpus")
      FileUtils.mkdir_p(corpus)
      File.write(File.join(corpus, "kwic.txt"),
                 "KWIC\nalpha μῆνιν beta gamma\ndelta μηνιτισι epsilon\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: auto\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      with_config(config) { capture_io { Nabu::CLI.start(%w[sync corpus --parse-only]) } }
      yield config
    end
  end

  # A synced-and-indexed corpus of ONE real treebank fixture (UD Ancient Greek
  # PROIEL), for the --lemma path: the lemma index only has rows when
  # annotations carry token lemmas, which TestAdapter's plaintext corpus never
  # does. Same parse-only sync pipeline as with_indexed_corpus.
  def with_treebank_corpus(treebanks = { "greek-proiel" => "grc_proiel-ud-test-head50.conllu" })
    Dir.mktmpdir("nabu-cli-lemma") do |root|
      treebanks.each do |name, file|
        treebank = File.join(root, "canonical", "ud", name)
        FileUtils.mkdir_p(treebank)
        FileUtils.cp(File.expand_path("fixtures/ud/#{name}/#{file}", __dir__), treebank)
      end
      sources = File.join(root, "sources.yml")
      File.write(sources, "ud:\n  adapter: Nabu::Adapters::UniversalDependencies\n  " \
                          "wired: true\n  sync_policy: auto\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      with_config(config) do
        capture_io { Nabu::CLI.start(%w[sync ud --parse-only]) }
      end
      yield config
    end
  end

  # The achemenet fixture (English token glosses under "eng"), synced
  # parse-only under its real slug — the gloss registry keys on it.
  def with_glossed_corpus
    Dir.mktmpdir("nabu-cli-gloss") do |root|
      FileUtils.mkdir_p(File.join(root, "canonical"))
      FileUtils.cp_r(File.expand_path("fixtures/achemenet", __dir__), File.join(root, "canonical", "achemenet"))
      sources = File.join(root, "sources.yml")
      File.write(sources, "achemenet:\n  adapter: Nabu::Adapters::Achemenet\n  " \
                          "wired: true\n  sync_policy: auto\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      with_config(config) do
        capture_io { Nabu::CLI.start(%w[sync achemenet --parse-only]) }
      end
      yield config
    end
  end

  # Append three succeeded runs for the just-synced "corpus" source so the
  # latest errored count (90) towers over the recent norm — a quarantine spike.
  # Runs live in the history ledger (P7-1), slug-keyed; writes through its own
  # connection, then hands back so the CLI opens it fresh.
  def seed_failed_run(config, notes:)
    db = Nabu::Store::Ledger.open!(config.history_path)
    now = Time.now
    Nabu::Store::Run.create(source_slug: "corpus", kind: "sync", started_at: now, finished_at: now,
                            status: "failed", notes: notes)
  ensure
    db&.disconnect
  end

  # Drift the just-synced "corpus" source's quarantine baseline upward: the
  # parse-only sync recorded baseline 0 / anchor 0, so one record! at +errored+
  # leaves baseline=errored over the low-water anchor 0 — an unaccepted creep.
  def seed_creep_baseline(config, errored:)
    db = Nabu::Store::Ledger.open!(config.history_path)
    Nabu::Health::QuarantineBaseline.record!(db, "corpus", errored: errored)
  ensure
    db&.disconnect
  end

  def seed_spike_runs(config)
    db = Nabu::Store::Ledger.open!(config.history_path)
    now = Time.now
    [2, 3, 90].each do |errored|
      Nabu::Store::Run.create(source_slug: "corpus", kind: "sync", started_at: now, finished_at: now,
                              added: 1, updated: 0, errored: errored, status: "succeeded")
    end
  ensure
    db&.disconnect
  end

  # capture_io, but with tty? forced on the swapped StringIO streams so the
  # tty-gated progress paths can be exercised (Minitest 6 has no Mock; this is
  # the house swap-singleton pattern). Returns [stdout_string, stderr_string].
  def capture_with_tty(stderr_tty:)
    out = StringIO.new
    err = StringIO.new
    out.define_singleton_method(:tty?) { false }
    err.define_singleton_method(:tty?) { stderr_tty }
    old_out = $stdout
    old_err = $stderr
    $stdout = out
    $stderr = err
    yield
    [out.string, err.string]
  ensure
    $stdout = old_out
    $stderr = old_err
  end

  # A built catalog holding two sibling CTS editions of one work (grc + eng,
  # aligned suffixes :1/:3, grc-only :2) for the show --parallel surface.
  def with_parallel_corpus
    Dir.mktmpdir("nabu-cli-parallel") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.create(
        slug: "src", name: "Source", adapter_class: "TestAdapter", license_class: "attribution"
      )
      loader = Nabu::Store::Loader.new(db: db, source: source)
      loader.load([parallel_document(GRC_URN, "grc", [%w[1 μῆνιν], %w[2 ἄειδε], %w[3 θεά]]),
                   parallel_document(ENG_URN, "eng", [%w[1 Wrath], %w[3 goddess]])], full: false)
      db.disconnect
      yield config
    end
  end

  # The Polyglotta shape: one text in Sanskrit, Chinese and Tibetan columns
  # sharing sentence numbers, no English.
  def with_polyglotta_corpus
    Dir.mktmpdir("nabu-cli-polyglotta") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.create(
        slug: "polyglotta-tlb", name: "Polyglotta", adapter_class: "TestAdapter", license_class: "attribution"
      )
      Nabu::Store::Loader.new(db: db, source: source).load(
        [parallel_document("#{POLYGLOTTA}-san3", "san-Latn", [["8", "rūpaṃ śūnyatā, śūnyataiva rūpam"]]),
         parallel_document("#{POLYGLOTTA}-lzh2", "lzh", [%w[8 色即是空。空即是色。]]),
         parallel_document("#{POLYGLOTTA}-xct2", "xct-Latn", [["8", "gzugs stong pa’o"]])], full: false
      )
      db.disconnect
      yield config
    end
  end

  def parallel_document(urn, language, passages)
    document = Nabu::Document.new(
      urn: urn, language: language, title: "Iliad", canonical_path: "/canonical/src/#{language}.xml"
    )
    passages.each_with_index do |(suffix, text), index|
      document << Nabu::Passage.new(urn: "#{urn}:#{suffix}", language: language, text: text, sequence: index)
    end
    document
  end

  # The P48-r2 cross-source pair: a Derge page of woodblock lines, its 84000
  # English publication with the parser's folio annotations, and the P48-6
  # kind=translation edge in the links journal — the surface the owner's
  # post-sync runbook exercises.
  def with_buddhist_corpus
    Dir.mktmpdir("nabu-cli-buddhist") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      load_buddhist_documents(db)
      db.disconnect
      seed_buddhist_edge(config)
      yield config
    end
  end

  def load_buddhist_documents(db)
    derge = Nabu::Store::Source.create(
      slug: "derge-kangyur", name: "Derge", adapter_class: "TestAdapter", license_class: "open"
    )
    tibetan = Nabu::Document.new(urn: "urn:nabu:derge-kangyur:toh846a", language: "xct",
                                 title: "Toh 846a", canonical_path: "/canonical/derge-kangyur/100.txt")
    %w[ཀ ཁ ག ང ཅ ཆ].each_with_index do |text, index|
      tibetan << Nabu::Passage.new(urn: "urn:nabu:derge-kangyur:toh846a:3b.#{index + 1}",
                                   language: "xct", text: text, sequence: index)
    end
    Nabu::Store::Loader.new(db: db, source: derge).load([tibetan], full: false)

    e84000 = Nabu::Store::Source.create(
      slug: "e84000", name: "84000", adapter_class: "TestAdapter", license_class: "nc"
    )
    english = Nabu::Document.new(urn: "urn:nabu:e84000:toh846a", language: "en",
                                 title: "The Threefold Ritual",
                                 canonical_path: "/canonical/e84000/toh846a.xml")
    [["s.1", "Summary.", {}],
     ["1.1", "Brahmā, great king Śakra.", { "folios" => ["3b"] }],
     ["1.2", "Bali, the leader.", { "folios" => ["3b"] }]].each_with_index do |(suffix, text, ann), index|
      english << Nabu::Passage.new(urn: "urn:nabu:e84000:toh846a:#{suffix}", language: "en",
                                   text: text, annotations: ann, sequence: index)
    end
    Nabu::Store::Loader.new(db: db, source: e84000).load([english], full: false)
  end

  def seed_buddhist_edge(config)
    journal = Nabu::Store::LinksJournal.open!(config.links_path)
    run_id = Nabu::Store::LinksJournal.record_run!(
      journal, producer: "e84000", scope: "e84000", params: { kind: "translation" }, code_version: "t/1"
    )
    Nabu::Store::LinksJournal.write_edge!(
      journal, from_urn: "urn:nabu:e84000:toh846a", to_urn: "urn:nabu:derge-kangyur:toh846a",
               kind: "translation", score: nil, run_id: run_id, detail: "translates toh846a"
    )
    journal.disconnect
  end

  # A verse-for-verse corpus (grc :1/:2/:3 ↔ eng :1/:2/:3, all 1:1) for the
  # byte-identical pair-form regression pin.
  def with_verse_corpus(&)
    build_parallel_corpus(
      parallel_document(GRC_URN, "grc", [%w[1 μῆνιν], %w[2 ἄειδε], %w[3 θεά]]),
      parallel_document(ENG_URN, "eng", [%w[1 Wrath], %w[2 sing], %w[3 goddess]]), &
    )
  end

  # A card-cited corpus: grc lines 1.1..1.8, eng cards anchored at 1.1 (owns
  # 1.1–1.4) and 1.5 (owns 1.5–1.8) — the coarse span-grouped case.
  def with_card_corpus(&)
    build_parallel_corpus(
      parallel_document(GRC_URN, "grc", (1..8).map { |n| ["1.#{n}", "grc#{n}"] }),
      parallel_document(ENG_URN, "eng", [["1.1", "Block one"], ["1.5", "Block two"]]), &
    )
  end

  def build_parallel_corpus(*documents)
    Dir.mktmpdir("nabu-cli-parallel") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.create(
        slug: "src", name: "Source", adapter_class: "TestAdapter", license_class: "attribution"
      )
      Nabu::Store::Loader.new(db: db, source: source).load(documents, full: false)
      db.disconnect
      yield config
    end
  end

  # A built catalog holding the real wiktionary-recon reconstruction shelves
  # (the query-layer fixtures) for the define/etym --long surface. No fulltext
  # db is built, so every reflex counts as "not attested here" — exactly the
  # list the P14-11 flag expands. The caller stubs Config.load with the config.
  # P34-4: the TLS shelf loaded from fixtures (notes/ attestations included)
  # plus a seeded kanripo side — 論語 with its 005:22a PAGE as a held
  # passage, 孟子 as a document only — so `define 棄` exercises every
  # resolution grain: page hit, document-grain fallback, and the honest
  # unresolved CH-text rows.
  # The Perseus lexica fixtures (LSJ λόγος among them) with the passages
  # some of λόγος's citations resolve to held.
  def with_lexica_shelf
    Dir.mktmpdir("nabu-cli-lexica") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.create(
        slug: "lexica", name: "Perseus Lexica", adapter_class: "Nabu::Adapters::Lexica", license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                   .load_from(Nabu::Adapters::Lexica.new, workdir: Nabu::TestSupport.fixtures("lexica"))
      texts = Nabu::Store::Source.create(
        slug: "perseus", name: "Perseus", adapter_class: "Nabu::Adapters::Perseus", license_class: "attribution"
      )
      { "tlg0016.tlg001" => %w[3.142 143 8.100 3.99], "tlg0540.tlg024" => %w[26],
        "tlg0012.tlg001" => %w[15.393], "tlg0031.tlg001" => %w[18.23] }.each do |work, citations|
        document = Nabu::Store::Document.create(
          source_id: texts.id, urn: "urn:cts:greekLit:#{work}.perseus-grc2", title: work, language: "grc",
          content_sha256: "x", revision: 1, withdrawn: false
        )
        citations.each_with_index do |citation, sequence|
          Nabu::Store::Passage.create(
            document_id: document.id, urn: "#{document.urn}:#{citation}", sequence: sequence,
            language: "grc", text: "λόγος", text_normalized: "λογοσ", content_sha_raw: "x", revision: 1
          )
        end
      end
      db.disconnect
      yield config
    end
  end

  def with_tls_shelf
    Dir.mktmpdir("nabu-cli-tls") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.create(
        slug: "tls", name: "TLS", adapter_class: "Nabu::Adapters::Tls", license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                   .load_from(Nabu::Adapters::Tls.new, workdir: Nabu::TestSupport.fixtures("tls"))
      kanripo = Nabu::Store::Source.create(
        slug: "kanripo", name: "Kanseki Repository", adapter_class: "Nabu::Adapters::Kanripo",
        license_class: "attribution"
      )
      lunyu = Nabu::Store::Document.create(
        source_id: kanripo.id, urn: "urn:nabu:kanripo:KR1h0004", title: "論語", language: "lzh",
        content_sha256: "x", revision: 1, withdrawn: false
      )
      Nabu::Store::Passage.create(
        document_id: lunyu.id, urn: "urn:nabu:kanripo:KR1h0004:005:22a", sequence: 0,
        language: "lzh", text: "棄而違之。", text_normalized: "棄而違之。", content_sha_raw: "x", revision: 1
      )
      Nabu::Store::Document.create(
        source_id: kanripo.id, urn: "urn:nabu:kanripo:KR1h0001", title: "孟子", language: "lzh",
        content_sha256: "x", revision: 1, withdrawn: false
      )
      db.disconnect
      yield config
    end
  end

  def with_recon_shelf
    Dir.mktmpdir("nabu-cli-recon") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      # The shelf load is identical for every caller: built once per class
      # into a template db dir, copied into this test's own db dir.
      class_template_files(:recon_shelf, into: config.db_dir) do |template_db_dir|
        db = Nabu::Store.connect(File.join(template_db_dir, File.basename(config.catalog_path)))
        Nabu::Store.migrate!(db)
        Nabu::Store.setup!(db)
        source = Nabu::Store::Source.create(
          slug: "wiktionary-recon", name: "Wiktionary reconstructions (kaikki.org)",
          adapter_class: "Nabu::Adapters::WiktionaryRecon", license_class: "attribution"
        )
        Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                     .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                                workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
        load_language_shelf(db)
        db.disconnect
      end
      # As after the per-test build: the models stay bound to THIS test's
      # catalog (callers create rows through them before reconnecting).
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.setup!(db)
      db.disconnect
      yield config
    end
  end

  # with_recon_shelf, plus the nabu-lects fixture registry landed at
  # canonical/nabu-lects — exactly where `nabu sync nabu-lects` puts it
  # (P57-4's etym display mapping).
  def with_recon_shelf_and_lects
    with_recon_shelf do |config|
      dest = File.join(config.canonical_dir, "nabu-lects")
      FileUtils.mkdir_p(dest)
      FileUtils.cp_r(Dir[File.join(Nabu::TestSupport.fixtures("nabu-lects"), "*")], dest)
      yield config
    end
  end

  # A real (not "(test)"-placeholder) config_path under config.lect_overrides_path,
  # carrying the REAL config/lect_overrides.yml — so the two ratified P57-3
  # overrides (derom la-vul -> roa:pro, rundata gmq-pro -> gmq:run) actually
  # engage, the way they do in the live library. Plus the nabu-lects
  # fixture registry, an empty migrated catalog, and its open db handle
  # (the caller seeds documents and disconnects). P57-4's stage-ladder tests.
  def with_lect_ladder_corpus
    Dir.mktmpdir("nabu-cli-lect-ladder") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      FileUtils.mkdir_p(File.join(root, "config"))
      FileUtils.cp(File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml"),
                   File.join(root, "config", "lect_overrides.yml"))
      dest = File.join(config.canonical_dir, "nabu-lects")
      FileUtils.mkdir_p(dest)
      FileUtils.cp_r(Dir[File.join(Nabu::TestSupport.fixtures("nabu-lects"), "*")], dest)

      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      yield config, db
    end
  end

  # P26-0: the recon shelf PLUS a tiered lemma index at config.fulltext_path —
  # chu зима attested 1× by a gold source and 2× by a silver (automatic)
  # source, orv зима 3× silver-only. The tier map is what the registry's
  # `lemma_tier: silver` line would thread through sync/rebuild.
  def with_tiered_recon_shelf
    with_recon_shelf do |config|
      db = Nabu::Store.connect(config.catalog_path)
      begin
        gold = Nabu::Store::Source.create(
          slug: "treebank", name: "Treebank", adapter_class: "TestAdapter", license_class: "open"
        )
        silver = Nabu::Store::Source.create(
          slug: "auto", name: "Auto", adapter_class: "TestAdapter", license_class: "open"
        )
        seed_tier_passages(source: gold, language: "chu", count: 1)
        seed_tier_passages(source: silver, language: "chu", count: 2)
        seed_tier_passages(source: silver, language: "orv", count: 3)
        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
        begin
          Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext,
                                        lemma_tiers: { "auto" => "silver" })
        ensure
          fulltext.disconnect
        end
      ensure
        db.disconnect
      end
      yield config
    end
  end

  # The P34-3 rig: a gold Latin attestation of hiems beside an equivalence
  # source (CEIPoM-shaped: no "lemma" key, the Classical-Latin equivalent
  # under latin_equivalent) whose Oscan passages key quinque ×2 and hiems ×2,
  # plus lat reflex rows on the fixture's *zima entry for the define render.
  def with_equivalence_recon_shelf
    with_recon_shelf do |config|
      db = Nabu::Store.connect(config.catalog_path)
      begin
        gold = Nabu::Store::Source.create(
          slug: "treebank", name: "Treebank", adapter_class: "TestAdapter", license_class: "open"
        )
        seed_gold_lat_passage(gold)
        equiv = Nabu::Store::Source.create(
          slug: "cle", name: "CLE", adapter_class: "TestAdapter", license_class: "attribution"
        )
        seed_equivalence_passages(equiv)
        seed_lat_reflexes(db, %w[hiems quinque])
        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
        begin
          Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext,
                                        lemma_tiers: { "cle" => "equivalence" })
        ensure
          fulltext.disconnect
        end
      ensure
        db.disconnect
      end
      yield config
    end
  end

  def seed_gold_lat_passage(source)
    document = Nabu::Store::Document.create(
      source_id: source.id, urn: "urn:nabu:test:treebank:lat", title: "T", language: "lat",
      content_sha256: "x", revision: 1, withdrawn: false
    )
    Nabu::Store::Passage.create(
      document_id: document.id, urn: "urn:nabu:test:treebank:lat:1", sequence: 0,
      language: "lat", text: "hiemps", text_normalized: "hiemps",
      annotations_json: JSON.generate({ "tokens" => [{ "lemma" => "hiems", "form" => "hiemps" }] }),
      content_sha_raw: "x", revision: 1
    )
  end

  def seed_equivalence_passages(source)
    document = Nabu::Store::Document.create(
      source_id: source.id, urn: "urn:nabu:test:cle:osc", title: "Tabula", language: "osc",
      content_sha256: "x", revision: 1, withdrawn: false
    )
    pairs = [%w[quinque pomtis], %w[quinque pumperias], %w[hiems heivam], %w[hiems heivas]]
    pairs.each_with_index do |(cle, form), i|
      Nabu::Store::Passage.create(
        document_id: document.id, urn: "urn:nabu:test:cle:osc:#{i + 1}", sequence: i,
        language: "osc", text: form, text_normalized: form,
        annotations_json: JSON.generate(
          { "tokens" => [{ "lemma_id" => "1a", "latin_equivalent" => cle, "form" => form }] }
        ),
        content_sha_raw: "x", revision: 1
      )
    end
  end

  def seed_lat_reflexes(db, words)
    entry_id = db[:dictionary_entries].where(urn: "urn:nabu:dict:wiktionary-sla-pro:zima:noun")
                                      .get(:id) ||
               flunk("*zima entry missing from the recon fixture")
    words.each_with_index do |word, i|
      db[:dictionary_reflexes].insert(
        dictionary_entry_id: entry_id, seq: 90 + i, lang_code: "lat", language: "lat",
        word: word, word_folded: Nabu::Normalize.search_form(word, language: "lat")
      )
    end
  end

  def seed_tier_passages(source:, language:, count:)
    urn_stem = "urn:nabu:test:#{source.slug}:#{language}"
    document = Nabu::Store::Document.create(
      source_id: source.id, urn: urn_stem, title: "T", language: language,
      content_sha256: "x", revision: 1, withdrawn: false
    )
    count.times do |i|
      Nabu::Store::Passage.create(
        document_id: document.id, urn: "#{urn_stem}:#{i + 1}", sequence: i,
        language: language, text: "зима", text_normalized: "зима",
        annotations_json: JSON.generate({ "tokens" => [{ "lemma" => "зима", "form" => "зима" }] }),
        content_sha_raw: "x", revision: 1
      )
    end
  end

  # P24-2: the starling shelves — a crosswalk WITH reflex rows (piet/
  # germet/baltet) alongside a prose-only etymological dictionary (vasmer,
  # rus — zero reflex rows), the exact define/etym coordination incident.
  def with_starling_shelf
    Dir.mktmpdir("nabu-cli-starling") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.create(
        slug: "starling", name: "StarLing IE",
        adapter_class: "Nabu::Adapters::Starling",
        license: Nabu::Adapters::Starling::MANIFEST.license, license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                   .load_from(Nabu::Adapters::Starling.new,
                                              workdir: Nabu::TestSupport.fixtures("starling"))
      db.disconnect
      yield config
    end
  end

  # P19-1: the curated layer of the language card — the local-language
  # dossier shelf loaded into the catalog's derived records (the production
  # read path; what `nabu sync local-language` derives on a live box).
  def load_language_shelf(db)
    source = Nabu::Store::Source.create(
      slug: "local-language", name: "Language dossiers (local shelf)",
      adapter_class: "Nabu::Adapters::LocalLanguage", license_class: "open"
    )
    Nabu::Store::LanguageDossierLoader.new(db: db, source: source)
                                      .load_from(Nabu::Adapters::LocalLanguage.new,
                                                 workdir: Nabu::TestSupport.fixtures("local-language"))
  end

  # P18-5: the IE-CoR cognacy shelf loaded from the fixture CLDF bundle,
  # WITH a real ledger so the language-notes rider accretes (the loader's
  # programmatic write path, end to end).
  def with_iecor_shelf
    Dir.mktmpdir("nabu-cli-iecor") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"),
        config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      ledger = Nabu::Store::Ledger.open!(config.history_path)
      source = Nabu::Store::Source.create(
        slug: "iecor", name: "IE-CoR", adapter_class: "Nabu::Adapters::Iecor",
        license: "CC BY 4.0", license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: db, source: source, ledger: ledger,
                                        language_shelf_dir: Nabu::LanguageShelf.dir(config))
                                   .load_from(Nabu::Adapters::Iecor.new,
                                              workdir: Nabu::TestSupport.fixtures("iecor"))
      db.disconnect
      ledger.disconnect
      yield config
    end
  end

  # One TestAdapter source "corpus" (two documents) with canonical data; the
  # caller stubs Config.load with the yielded config. +enabled+ seeds the row.
  def with_sync_env(wired:)
    Dir.mktmpdir("nabu-cli-sync") do |root|
      corpus = File.join(root, "canonical", "corpus")
      FileUtils.mkdir_p(corpus)
      File.write(File.join(corpus, "one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      File.write(File.join(corpus, "two.txt"), "Odyssey\nἄνδρα\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: TestAdapter\n  wired: #{wired}\n  sync_policy: auto\n")
      yield Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
    end
  end

  # P90-3: two wired sources for the variadic sync/status lanes.
  def with_two_source_sync_env
    Dir.mktmpdir("nabu-cli-multi") do |root|
      %w[corpus-a corpus-b].each do |slug|
        dir = File.join(root, "canonical", slug)
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "#{slug}-one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      end
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        corpus-a:
          adapter: TestAdapter
          wired: true
          sync_policy: auto
        corpus-b:
          adapter: TestAdapter
          wired: true
          sync_policy: auto
      YAML
      yield Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
    end
  end

  # P42-r1: a grant-required source (TestAdapter, canonical files on disk) so
  # `sync starling --parse-only` drives the fetch-grant gate end to end. The
  # ledger lives at config.history_path, so an acknowledgment persists across
  # run_cli calls (the silent-second-sync proof). +policy+ puts it on the auto
  # cadence for the `--all` skip test.
  def with_grant_sync_env(policy: "manual")
    Dir.mktmpdir("nabu-cli-grant") do |root|
      dir = File.join(root, "canonical", "starling")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      File.write(File.join(dir, "two.txt"), "Odyssey\nἄνδρα\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, grant_source_yaml("starling", policy: policy))
      yield Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
    end
  end

  # A grant-gated member inside an axis, beside a non-gated sibling, so the
  # axis-expansion skip path (P42-r1) has both to exercise.
  def with_grant_axis_env
    Dir.mktmpdir("nabu-cli-grant-axis") do |root|
      %w[starling plain].each do |slug|
        dir = File.join(root, "canonical", slug)
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "#{slug}-one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      end
      File.write(File.join(root, "axes.yml"), "etym:\n  persona: \"The Etymologist.\"\n  desc: \"The etym lane.\"\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "#{grant_source_yaml('starling', policy: 'manual', axes: 'etym')}" \
                          "plain:\n  adapter: QuickstartFetchAdapter\n  wired: true\n  " \
                          "sync_policy: manual\n  axes: [etym]\n")
      yield Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
    end
  end

  def grant_source_yaml(slug, policy:, axes: nil)
    axes_line = axes ? "  axes: [#{axes}]\n" : ""
    <<~YAML
      #{slug}:
        adapter: QuickstartFetchAdapter
        wired: true
        sync_policy: #{policy}
      #{axes_line}  grant_required: true
        grant:
          terms: any use, per-base attribution required
          request_hint: contact the source (example.org) for a license grant
    YAML
  end

  # A $stdin double that both claims/denies a TTY and feeds typed input (the
  # StringIO gives #gets; the singleton #tty? drives the gate's TTY branch).
  def with_stdin(text, tty:)
    original = $stdin
    fake = StringIO.new(text)
    fake.define_singleton_method(:tty?) { tty }
    $stdin = fake
    yield
  ensure
    $stdin = original
  end

  # Read the grant-acknowledgment ledger rows for +slug+ from the on-disk
  # history ledger the CLI wrote (config.history_path).
  def grant_ack_rows(config, slug)
    return [] unless File.exist?(config.history_path)

    db = Nabu::Store::Ledger.connect(config.history_path)
    return [] unless db.table_exists?(:grant_acknowledgments)

    db[:grant_acknowledgments].where(source_slug: slug).all
  ensure
    db&.disconnect
  end

  def grant_ack_count(config, slug) = grant_ack_rows(config, slug).size
  def grant_ack_how(config, slug) = grant_ack_rows(config, slug).first&.fetch(:how)

  # An axis env (P35-2): a real axes.yml beside a sources.yml whose rows carry
  # `axes:` membership, so SourceRegistry.load builds the AxisRegistry and the
  # `sync <axis>` / `--axis` resolution has something to resolve against. Two
  # axes (alpha, beta); alpha holds red+green (enabled) and blue (DISABLED, to
  # exercise the skip line); beta holds gold. Every source live+enabled-or-not
  # with its own distinct canonical files (TestAdapter mints urns from
  # filenames — no cross-source urn collisions). The caller stubs Config.load.
  def with_axis_sync_env
    Dir.mktmpdir("nabu-cli-axis") do |root|
      rows = {
        "red" => { axes: %w[alpha], wired: true },
        "green" => { axes: %w[alpha], wired: true },
        "blue" => { axes: %w[alpha], wired: false },
        "meter" => { axes: %w[alpha], wired: false, kind: "module" },
        "gold" => { axes: %w[beta], wired: true }
      }
      sources = +""
      rows.each do |slug, spec|
        dir = File.join(root, "canonical", slug)
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "#{slug}-one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
        File.write(File.join(dir, "#{slug}-two.txt"), "Odyssey\nἄνδρα\n")
        kind = spec[:kind] ? "  kind: #{spec[:kind]}\n" : ""
        sources << "#{slug}:\n  adapter: TestAdapter\n  wired: #{spec[:wired]}\n  " \
                   "sync_policy: auto\n  axes: [#{spec[:axes].join(', ')}]\n#{kind}"
      end
      File.write(File.join(root, "axes.yml"), <<~YAML)
        alpha:
          persona: "The Alphaist — first letters, read whole."
          desc: "The alpha lane."
        beta:
          persona: "The Betaist — second letters, read whole."
          desc: "The beta lane."
      YAML
      path = File.join(root, "sources.yml")
      File.write(path, sources)
      yield Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: path,
        config_path: File.join(File.dirname(path), "config", "nabu.yml")
      )
    end
  end

  # with_axis_sync_env, synced + indexed (P37-8): red+green (alpha, enabled)
  # and gold (beta, enabled) are parsed into the catalog and the FTS index;
  # blue (alpha, DISABLED) is deliberately left unsynced, so it holds nothing
  # — the axis card's "nothing held yet" member. Drives the search/export
  # --axis membership filter and the `nabu axis` desk card.
  def with_axis_indexed_corpus
    with_axis_sync_env do |config|
      with_config(config) do
        %w[red green gold].each { |slug| capture_io { Nabu::CLI.start(["sync", slug, "--parse-only"]) } }
      end
      yield config
    end
  end

  # A config whose canonical tree holds the nabu-lects FIXTURE module
  # (hermeticity doctrine: never the box's live registry). +with_document+
  # additionally builds a one-document catalog (language grc) so the --code
  # inference path has a row to read.
  def with_lects_cli_env(with_document: nil)
    Dir.mktmpdir("nabu-cli-lects") do |root|
      dest = File.join(root, "canonical", "nabu-lects")
      FileUtils.mkdir_p(dest)
      FileUtils.cp_r(Dir[File.join(Nabu::TestSupport.fixtures("nabu-lects"), "*")], dest)
      File.write(File.join(root, "sources.yml"), "# empty registry\n")
      # P70: config_path must be a REAL tmp path — lect assign writes
      # the rulings file relative to it (the "(test)" sentinel resolved
      # to the repo root and leaked a stray file). P71-6: the rigs' rule:
      # bases must name a COMPILED rule (unknown ids refuse at assign).
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config", "lect_facet_rules.yml"), <<~YAML)
        rules:
        - id: test-batch
          sources: [fixture]
          code: grc
          facet: period
          tier: certain
          map: {"Ptolemaic": "grc:koi"}
        - id: test
          sources: [fixture]
          code: lat
          facet: period
          tier: certain
          map: {"Medieval": "lat:med"}
      YAML
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: File.join(root, "sources.yml"),
                                config_path: File.join(root, "config", "nabu.yml"))
      if with_document
        FileUtils.mkdir_p(config.db_dir)
        db = Nabu::Store.connect(config.catalog_path)
        Nabu::Store.migrate!(db)
        source_id = db[:sources].insert(slug: "fixture", name: "Fixture", adapter_class: "TestAdapter",
                                        license_class: "open")
        db[:documents].insert(source_id: source_id, urn: with_document, language: "grc",
                              content_sha256: "cafe")
        db.disconnect
      end
      yield config
    end
  end

  # The apply-rules rig: fixture module + a real config dir (so the rules
  # path derives) + a catalog of three cdli akk docs — two Old Babylonian
  # (one ?-decorated), one unmatchable Middle Elamite.
  def with_lect_rules_cli_env
    Dir.mktmpdir("nabu-cli-lect-rules") do |root|
      dest = File.join(root, "canonical", "nabu-lects")
      FileUtils.mkdir_p(dest)
      FileUtils.cp_r(Dir[File.join(Nabu::TestSupport.fixtures("nabu-lects"), "*")], dest)
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config", "lect_facet_rules.yml"), <<~YAML)
        rules:
          - id: test-akk
            tier: certain
            sources: [cdli]
            code: akk
            facet: period
            map:
              "Old Babylonian": "akk:ob"
      YAML
      File.write(File.join(root, "sources.yml"), "# empty registry\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: File.join(root, "sources.yml"),
                                config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      cdli = db[:sources].insert(slug: "cdli", name: "CDLI", adapter_class: "X", license_class: "attribution")
      [["urn:t:cdli:a", "Old Babylonian (ca. 1900-1600 BC)"],
       ["urn:t:cdli:b", "Old Babylonian (ca. 1900-1600 BC) ?"],
       ["urn:t:cdli:c", "Middle Elamite (ca. 1300-1000 BC)"]].each do |urn, period|
        doc = db[:documents].insert(source_id: cdli, urn: urn, language: "akk", content_sha256: "x")
        db[:document_facets].insert(document_id: doc, facet: "period", value: period)
      end
      db.disconnect
      yield config
    end
  end

  # The infer-dates rig: fixture module + a catalog of two dated edh lat
  # docs — one inside lat:late alone (250..450), one spanning cla|late
  # (100..300).
  def with_lect_dates_cli_env
    Dir.mktmpdir("nabu-cli-lect-dates") do |root|
      dest = File.join(root, "canonical", "nabu-lects")
      FileUtils.mkdir_p(dest)
      FileUtils.cp_r(Dir[File.join(Nabu::TestSupport.fixtures("nabu-lects"), "*")], dest)
      File.write(File.join(root, "sources.yml"), "# empty registry\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: File.join(root, "sources.yml"),
                                config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      edh = db[:sources].insert(slug: "edh", name: "EDH", adapter_class: "X", license_class: "attribution")
      [["urn:t:edh:late", 250, 450], ["urn:t:edh:spans", 100, 300]].each do |urn, from, to|
        doc = db[:documents].insert(source_id: edh, urn: urn, language: "lat", content_sha256: "x")
        db[:document_axes].insert(document_id: doc, not_before: from, not_after: to, axis_source: "test")
      end
      db.disconnect
      yield config
    end
  end

  # The stage-dictionaries rig: fixture module + a config dir carrying one
  # dictionary_date_bands rule (leme, en, lexicon_year) + a catalog of
  # three leme English shelves dated 1604, 1755 and the shared 1700 edge.
  def with_lect_shelf_dates_cli_env
    Dir.mktmpdir("nabu-cli-lect-shelf-dates") do |root|
      dest = File.join(root, "canonical", "nabu-lects")
      FileUtils.mkdir_p(dest)
      FileUtils.cp_r(Dir[File.join(Nabu::TestSupport.fixtures("nabu-lects"), "*")], dest)
      File.write(File.join(root, "sources.yml"), "# empty registry\n")
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config", "lect_facet_rules.yml"), <<~YAML)
        dictionary_date_bands:
          - id: test-leme-year
            sources: [leme]
            codes: [en]
            field: lexicon_year
      YAML
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: File.join(root, "sources.yml"),
                                config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      leme = db[:sources].insert(slug: "leme", name: "LEME", adapter_class: "X", license_class: "attribution")
      [["leme-1604", "1604", 3], ["leme-1755", "1755", 2], ["leme-1700", "1700", 1]].each do |slug, year, count|
        id = db[:dictionaries].insert(source_id: leme, slug: slug, title: slug, language: "en")
        count.times do |n|
          db[:dictionary_entries].insert(dictionary_id: id, urn: "urn:nabu:dict:#{slug}:#{n}", entry_id: n.to_s,
                                         key_raw: "k", headword: "h", headword_folded: "h", body: "b",
                                         content_sha256: "x", annotations_json: JSON.generate("lexicon_year" => year))
        end
      end
      db.disconnect
      yield config
    end
  end

  def read_lect_journal(config)
    db = Nabu::Store::LectJournal.open_readonly(config.lects_journal_path)
    rows = db[:lect_assignments].order(:urn, :code).all
    db.disconnect
    rows
  end

  # A quickstart env (P18-2): one source per (slug => adapter class name),
  # each with its own canonical fixture files already on disk (distinct
  # filenames per slug — TestAdapter mints urns from filenames, and two
  # sources must never collide on a urn). The caller stubs Config.load.
  def with_quickstart_env(adapters)
    Dir.mktmpdir("nabu-cli-quickstart") do |root|
      sources = +""
      adapters.each do |slug, klass|
        dir = File.join(root, "canonical", slug)
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "#{slug}-one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
        File.write(File.join(dir, "#{slug}-two.txt"), "Odyssey\nἄνδρα\n")
        sources << "#{slug}:\n  adapter: #{klass}\n  wired: true\n  sync_policy: manual\n"
      end
      path = File.join(root, "sources.yml")
      File.write(path, sources)
      yield Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: path,
        config_path: File.join(File.dirname(path), "config", "nabu.yml")
      )
    end
  end

  # Pin the starter list to test slugs by swapping the class method (the
  # with_config / with_stubbed_shell house pattern), restoring after.
  def with_starter_sources(slugs)
    original = Nabu::CLI.method(:starter_sources)
    list = slugs.map { |slug| Nabu::CLI::StarterSource.new(slug: slug, size: "~1 MB", blurb: "test source") }
    Nabu::CLI.define_singleton_method(:starter_sources) { list }
    yield
  ensure
    Nabu::CLI.define_singleton_method(:starter_sources, original)
  end

  # Swap Nabu::Shell.run for +impl+ (a proc) so the health probe sees canned
  # ls-remote output/failures with no network, restoring the original after.
  def with_stubbed_shell(impl)
    original = Nabu::Shell.method(:run)
    Nabu::Shell.define_singleton_method(:run) { |*argv| impl.call(*argv) }
    yield
  ensure
    Nabu::Shell.define_singleton_method(:run, original)
  end

  # Minitest 6 dropped Minitest::Mock (and it is outside the dependency budget),
  # so pin Config.load to +config+ by swapping the singleton method, restoring
  # the original afterward.
  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  # Build a throwaway config with an empty (comments-only) registry and no
  # catalog db, and yield it.
  # An on-disk cognates corpus (P15-3): the real wiktionary-recon shelf, an
  # nt registry over grc/chu/ang witnesses whose sentences carry gold lemmas
  # in citation-bearing tokens, and the full index build (FTS + lemmas +
  # alignment refs + reflex_roots) — the production pipeline end to end.
  # MARK 1.1 meets grc ἔφᾰγον × chu богъ at PIE *bʰeh₂g-; MARK 2.1 meets
  # ang cāsere × chu цѣсар҄ь at gem-pro *kaisaraz (the loan shelf).
  def with_cognates_corpus
    Dir.mktmpdir("nabu-cli-cognates") do |root|
      registry_yaml = <<~YAML
        nt:
          title: "New Testament (test witnesses)"
          witnesses:
            - document: urn:nabu:test:grc-nt
            - document: urn:nabu:test:marianus
            - document: urn:nabu:test:oe-mark
            - document: urn:nabu:test:gothic
      YAML
      alignments = File.join(root, "alignments.yml")
      File.write(alignments, registry_yaml)
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources, alignments_path: alignments,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      # Seed + full index build are identical for every caller: built once
      # per class into a template db dir, copied into this test's own.
      class_template_files(:cognates_corpus, into: config.db_dir) do |template_db_dir|
        template = Nabu::Config.new(
          canonical_dir: config.canonical_dir, db_dir: template_db_dir,
          sources_path: sources, alignments_path: alignments, config_path: config.config_path
        )
        catalog = Nabu::Store.connect(template.catalog_path)
        Nabu::Store.migrate!(catalog)
        Nabu::Store.setup!(catalog)
        seed_cognates_corpus(catalog)
        index_aligned_corpus(template, catalog)
        catalog.disconnect
      end
      # As after the per-test build: the models stay bound to THIS test's catalog.
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.setup!(catalog)
      catalog.disconnect
      yield config
    end
  end

  def seed_cognates_corpus(catalog)
    recon = Nabu::Store::Source.create(
      slug: "wiktionary-recon", name: "Wiktionary reconstructions", license: "CC-BY-SA + GFDL",
      adapter_class: "Nabu::Adapters::WiktionaryRecon", license_class: "attribution"
    )
    Nabu::Store::DictionaryLoader.new(db: catalog, source: recon)
                                 .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                            workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
    texts = catalog[:sources].insert(slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter",
                                     license_class: "nc", enabled: true)
    [["grc-nt", "Greek NT", "grc", [["MARK 1.1", "ἔφᾰγον", "ἔφαγεν"]]],
     ["marianus", "Codex Marianus", "chu",
      [["MARK 1.1", "богъ", "ба"], ["MARK 2.1", "цѣсар҄ь", "цѣсар҄ь"],
       ["JOHN 13.18", "хлѣбъ", "хлѣбъ"]]], # the P17-3 loan-flag acceptance verse
     ["oe-mark", "OE Mark", "ang", [["MARK 2.1", "cāsere", "cāsere"]]],
     ["gothic", "Gothic NT", "got", [["JOHN 13.18", "hlaifs", "hlaifs"]]]].each do |tail, title, lang, rows|
      doc_id = catalog[:documents].insert(
        source_id: texts, urn: "urn:nabu:test:#{tail}", title: title, language: lang,
        content_sha256: "x", revision: 1, withdrawn: false
      )
      rows.each_with_index do |(ref, lemma, form), seq|
        catalog[:passages].insert(
          document_id: doc_id, urn: "urn:nabu:test:#{tail}:#{seq + 1}", sequence: seq,
          language: lang, text: form, text_normalized: form, content_sha_raw: "x", revision: 1,
          withdrawn: false,
          annotations_json: JSON.generate(
            "citation" => ref,
            "tokens" => [{ "citation_part" => ref, "lemma" => lemma, "form" => form }]
          )
        )
      end
    end
  end

  def with_empty_registry_env
    Dir.mktmpdir("nabu-cli-empty") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# no sources registered\n")
      yield Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
    end
  end

  # Every Nabu::Backup the CLI builds inside the block gets +stat+ as its
  # device prober (the constructor's own seam), so the mount-point guard
  # judges a pinned layout instead of the runner's filesystem.
  def with_backup_device_layout(stat)
    original = Nabu::Backup.method(:new)
    Nabu::Backup.define_singleton_method(:new) { |**kwargs| original.call(**kwargs, stat: stat) }
    yield
  ensure
    Nabu::Backup.singleton_class.send(:remove_method, :new)
  end

  # Build a throwaway config whose config_dir is a REAL tmp dir (so the backup's
  # config/ section never rsyncs the project root) plus a tiny canonical tree,
  # and yield [config, target].
  def with_backup_env
    Dir.mktmpdir("nabu-cli-backup") do |root|
      corpus = File.join(root, "canonical", "corpus")
      FileUtils.mkdir_p(corpus)
      File.write(File.join(corpus, "one.txt"), "Iliad\nμῆνιν\n")
      cfg = File.join(root, "config")
      FileUtils.mkdir_p(cfg)
      File.write(File.join(cfg, "sources.yml"), "corpus:\n  adapter: TestAdapter\n")
      File.write(File.join(cfg, "nabu.yml"), "# nabu config\n")
      target = File.join(root, "backup-target")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(cfg, "sources.yml"), config_path: File.join(cfg, "nabu.yml")
      )
      yield config, target
    end
  end

  # -- display policy rig (P27-0) ------------------------------------------

  # A built + indexed corpus of one hbo document (OSHB verses) and one eng
  # sibling, with the SHIPPED config/display.yml copied beside sources.yml
  # (Config's default display_path) and a two-witness alignment registry so
  # show/search/concord/align all run under real display policies.
  def with_hebrew_corpus
    Dir.mktmpdir("nabu-cli-display") do |root|
      registry_yaml = <<~YAML
        genesis:
          title: "Genesis"
          witnesses:
            - label: oshb
              extractor: cts-verse
              documents:
                GEN: urn:nabu:oshb:gen
            - label: web
              extractor: cts-verse
              documents:
                GEN: urn:nabu:eng-web:gen
      YAML
      alignments = File.join(root, "alignments.yml")
      File.write(alignments, registry_yaml)
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      FileUtils.cp(File.expand_path("../config/display.yml", __dir__), File.join(root, "display.yml"))
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources, alignments_path: alignments,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_hebrew_corpus(catalog)
      index_aligned_corpus(config, catalog)
      catalog.disconnect
      yield config
    end
  end

  def seed_hebrew_corpus(catalog)
    source_id = catalog[:sources].insert(
      slug: "oshb", name: "OSHB", adapter_class: "TestAdapter", license_class: "attribution",
      enabled: true
    )
    [["urn:nabu:oshb:gen", "Genesis", "hbo", [["1.1", HBO_GEN_1_1]]],
     ["urn:nabu:eng-web:gen", "Genesis (WEB)", "eng",
      [["1.1", "In the beginning, God created the heavens and the earth."]]],
     ["urn:nabu:torot:zogr", "Zographensis", "chu", [["1", CHU_ZOGR]]],
     ["urn:nabu:corph:0001", "Computus", "sga",
      [["1", "amail rongab grammatica", CORPH_TOKENS]]]].each do |doc_urn, title, lang, passages|
      doc_id = catalog[:documents].insert(
        source_id: source_id, urn: doc_urn, title: title, language: lang,
        content_sha256: "x", revision: 1, withdrawn: false
      )
      passages.each_with_index do |(tail, text, annotations), sequence|
        catalog[:passages].insert(
          document_id: doc_id, urn: "#{doc_urn}:#{tail}", sequence: sequence, language: lang,
          text: text, text_normalized: Nabu::Normalize.search_form(text, language: lang),
          content_sha_raw: "x", revision: 1, withdrawn: false,
          annotations_json: JSON.generate(annotations || {})
        )
      end
    end
  end

  # -- edition-level display rig (P27-1) -----------------------------------

  # A catalog carrying REAL edition-apparatus bytes under their registry
  # slugs: OSHB Ruth (parsed by the shipping adapter from the checked-in
  # fixture, so the 1:8 ketiv/qere annotations are the full real token
  # hashes) and the SBLGNT 3John sigla verse. The SHIPPED display.yml sits
  # beside sources.yml (Config's default display_path).
  def with_edition_corpus
    Dir.mktmpdir("nabu-cli-edition") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      FileUtils.cp(File.expand_path("../config/display.yml", __dir__), File.join(root, "display.yml"))
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed_edition_corpus(catalog)
      catalog.disconnect
      yield config
    end
  end

  # A one-passage kanripo corpus for the gaiji ladder: 論語 001:1a, default text
  # carrying one FAITHFUL ref (&KR0001; → 𫠦) and one IMAGE-ONLY ref (&KR0809;,
  # unresolvable). Copies BOTH the shipped display.yml (kanripo gaiji: ladder,
  # P38-2) and the shipped config/gaiji dir into root so reading mode reaches
  # the real three-lane tables through the stubbed Config. Pass +text:+ to
  # exercise a substitute-lane ref (e.g. &KR4710; → the marked ⌈脊⌉).
  def with_kanripo_gaiji_corpus(text: "子曰&KR0001;學而&KR0809;時習之")
    Dir.mktmpdir("nabu-cli-gaiji") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      FileUtils.cp(File.expand_path("../config/display.yml", __dir__), File.join(root, "display.yml"))
      FileUtils.cp_r(File.expand_path("../config/gaiji", __dir__), File.join(root, "gaiji"))
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      kanripo = Nabu::Store::Source.create(
        slug: "kanripo", name: "Kanseki Repository", adapter_class: "Nabu::Adapters::Kanripo",
        license_class: "attribution"
      )
      doc = Nabu::Store::Document.create(
        source_id: kanripo.id, urn: "urn:nabu:kanripo:KR1h0004", title: "論語", language: "lzh",
        content_sha256: "x", revision: 1, withdrawn: false
      )
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "urn:nabu:kanripo:KR1h0004:001:1a", sequence: 0,
        language: "lzh", text: text, text_normalized: text, content_sha_raw: "x", revision: 1
      )
      catalog.disconnect
      yield config
    end
  end

  def seed_edition_corpus(catalog)
    adapter = Nabu::Adapters::Oshb.new
    ref = adapter.discover(Nabu::TestSupport.fixtures("oshb")).find { |r| r.id == "urn:nabu:oshb:ruth" }
    ruth = adapter.parse(ref)
    seed_edition_document(catalog, slug: "oshb", urn: "urn:nabu:oshb:ruth", title: "Ruth",
                                   language: ruth.language,
                                   passages: ruth.passages.map do |p|
                                     [p.urn, p.language, p.text,
                                      Nabu::Store::ContentHash.canonical_json(p.annotations)]
                                   end)
    seed_edition_document(catalog, slug: "sblgnt", urn: "urn:nabu:sblgnt:3john", title: "ΙΩΑΝΝΟΥ Γ",
                                   language: "grc",
                                   passages: [["urn:nabu:sblgnt:3john:1.4", "grc", SBLGNT_3JOHN_1_4, "{}"]])
  end

  def seed_edition_document(catalog, slug:, urn:, title:, language:, passages:)
    source_id = catalog[:sources].insert(
      slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "attribution", enabled: true
    )
    doc_id = catalog[:documents].insert(
      source_id: source_id, urn: urn, title: title, language: language,
      content_sha256: "x", revision: 1, withdrawn: false
    )
    passages.each_with_index do |(passage_urn, lang, text, annotations_json), sequence|
      catalog[:passages].insert(
        document_id: doc_id, urn: passage_urn, sequence: sequence, language: lang,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: lang),
        content_sha_raw: "x", revision: 1, withdrawn: false, annotations_json: annotations_json
      )
    end
  end

  # Build a throwaway config with one replayable TestAdapter source ("corpus",
  # two documents) and yield it; the caller stubs Config.load with it.
  def with_rebuild_env
    Dir.mktmpdir("nabu-cli-rebuild") do |root|
      corpus = File.join(root, "canonical", "corpus")
      FileUtils.mkdir_p(corpus)
      File.write(File.join(corpus, "one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      File.write(File.join(corpus, "two.txt"), "Odyssey\nἄνδρα\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: TestAdapter\n  wired: true\n")
      yield Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources,
        config_path: File.join(File.dirname(sources), "config", "nabu.yml")
      )
    end
  end
end
