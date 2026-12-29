# frozen_string_literal: true

require "test_helper"
require "yaml"
require "tmpdir"
require "json"
require "cgi"
require "uri"
require "nabu/ops/acquisition_probe"

module Site
  # The site-data drift guard (P58 rider, owner commission — "no more
  # chasing stale info every phase-end"): site/_data/desks.yml is a pure
  # projection of the registries, so this test regenerates it in memory
  # and FAILS THE SUITE the day the committed copy goes stale — minting a
  # new research desk turns the suite red until `rake site:data` runs.
  # census.yml is dated live data: its SHAPE is pinned here, its values
  # are free to move with the corpus.
  class SiteDataTest < Minitest::Test
    ROOT = Nabu::Config::PROJECT_ROOT
    DATA_DIR = File.join(ROOT, "site", "_data")

    def registry
      @registry ||= Nabu::SourceRegistry.load(File.join(ROOT, "config", "sources"))
    end

    def test_committed_desks_data_matches_the_registry_projection
      committed = YAML.safe_load_file(File.join(DATA_DIR, "desks.yml"))
      fresh = Nabu::Ops::SiteData.new(registry: registry, data_dir: DATA_DIR).desks
      assert_equal fresh, committed,
                   "site/_data/desks.yml is stale against config/axes.yml + config/sources/ — " \
                   "run `rake site:data` (a new desk is invisible on the home page until you do)"
    end

    def test_census_data_carries_every_key_the_site_prose_cites
      census = YAML.safe_load_file(File.join(DATA_DIR, "census.yml"))
      %w[as_of documents documents_display passages passages_display language_codes
         registry_rows corpus_sources live_sources local_shelves feature_modules
         top_languages dictionary_entries dictionary_entries_display dictionary_shelves
         dictionary_lects dictionary_unresolved_codes
         etym_codes
         gold_lemmas gold_lemmas_display gold_lemmas_m gold_languages
         silver_lemmas silver_lemmas_display silver_lemmas_m silver_languages
         desks kind_class_count kind_documents kind_documents_display
         kind_coverage_pct redistributable_pct
         core_documents core_documents_display core_passages core_passages_display
         print_documents print_documents_display print_passages print_passages_display tiers].each do |key|
        assert census.key?(key), "census.yml lost the #{key} key the site prose cites"
      end
      %w[core print].each do |tier|
        row = census.fetch("tiers").fetch(tier)
        %w[label sources documents documents_display passages passages_display slugs].each do |key|
          assert row.key?(key), "census.yml tiers.#{tier} lost #{key}"
        end
      end
      assert_operator census.fetch("print_passages"), :>, 0, "the live library holds print-tier text"
      assert_operator census.fetch("core_passages"), :>, census.fetch("print_passages"),
                      "the core is the larger tier on the live library"
      assert_operator census.fetch("kind_class_count"), :>, 0,
                      "the live catalog carries kind classes — a zero means the census read a " \
                      "catalog without kind_stats"
      assert_operator census.fetch("dictionary_lects"), :>, 0,
                      "the live catalog groups dictionaries by lect node (P106-3) — a zero means " \
                      "the census read a catalog whose dictionary_stats was never derived"
      assert_includes 0..100, census.fetch("kind_coverage_pct")
      assert_includes 1..100, census.fetch("redistributable_pct"),
                      "the open+attribution share the licensing prose cites (P118-R5)"
      assert_match(/\A\d{1,2} \w+ \d{4}\z/, census.fetch("as_of"), "as_of must be a dated stamp")
      assert_operator census.fetch("top_languages").size, :>=, 10,
                      "the headline languages table (languages.md) reads up to 16 rows from the SSOT"
      first = census.fetch("top_languages").first
      %w[code passages millions].each { |k| assert first.key?(k), "each top_languages row needs #{k}" }
    end

    # P105 (owner defect 2026-09-26: the /languages/ table rendered
    # "ko | ko" and "cmn | cmn"): the table's Language column reads the
    # hand-curated language_notes.yml with a bare-code Liquid fallback,
    # so a growth wave that reshuffles census.top_languages silently
    # exposes uncovered codes as their own names. The notes file's own
    # header states the covenant ("cover every code that can enter
    # top_languages") — this is its guard: coverage is total, and every
    # note is a real "Name — gloss" line, never a placeholder.
    def test_every_headline_language_carries_a_curated_note
      census = YAML.safe_load_file(File.join(DATA_DIR, "census.yml"))
      notes = YAML.safe_load_file(File.join(DATA_DIR, "language_notes.yml"))
      census.fetch("top_languages").each do |row|
        code = row.fetch("code")
        note = notes[code].to_s
        refute note.strip.empty?,
               "language_notes.yml lacks #{code} — the /languages/ table would render " \
               "\"#{code} | #{code}\" (the silent Liquid fallback)"
        assert_includes note, " — ", "#{code}'s note must be a 'Name — gloss' line, got: #{note.inspect}"
        refute_equal code, note.split(" — ").first.strip.downcase,
                     "#{code}'s note must NAME the language, not echo the code"
      end
    end

    def test_generated_files_carry_the_do_not_hand_edit_marker
      %w[desks.yml census.yml dates.yml kinds.yml sources.yml mcp.yml].each do |name|
        first_line = File.open(File.join(DATA_DIR, name), &:readline)
        assert_match(/GENERATED by `rake site:data`/, first_line)
      end
    end

    # -- llms.txt (the agent entry file) ---------------------------------------

    # site/llms.txt is a pure projection of the committed census + desks
    # SSOT: regenerate it in memory and fail the day the committed copy
    # was hand-edited or left stale by a census refresh that skipped it.
    def test_committed_llms_txt_matches_the_census_projection
      committed = File.read(File.join(ROOT, "site", Nabu::Ops::LlmsTxt::FILE))
      fresh = Nabu::Ops::LlmsTxt.from_site(File.join(ROOT, "site"))
      assert_equal fresh, committed,
                   "site/llms.txt is stale or hand-edited against site/_data/census.yml + desks.yml — " \
                   "run `rake site:data` (it regenerates llms.txt from the SSOT); never edit it by hand"
    end

    def test_llms_txt_states_the_census_headline_figures
      census = YAML.safe_load_file(File.join(DATA_DIR, "census.yml"))
      summary = File.read(File.join(ROOT, "site", "llms.txt"))[/^> .*$/]
      refute_nil summary, "llms.txt opens with a blockquote census summary"
      %w[documents_display passages_display language_codes live_sources dictionary_entries_display
         gold_lemmas_m desks as_of].each do |key|
        assert_includes summary, census.fetch(key).to_s, "the llms.txt summary cites census.#{key}"
      end
    end

    # -- the dates page (P81-1, C-6) -------------------------------------------

    def test_dates_data_carries_every_key_the_dates_page_cites
      dates = YAML.safe_load_file(File.join(DATA_DIR, "dates.yml"))
      %w[as_of dated_documents dated_documents_display total_documents_display
         coverage_percent multi_century_display centuries].each do |key|
        assert dates.key?(key), "dates.yml lost the #{key} key the dates page cites"
      end
      refute_empty dates.fetch("centuries")
      first = dates.fetch("centuries").first
      %w[label documents documents_display sources].each do |key|
        assert first.key?(key), "each century row needs #{key}"
      end
    end

    def test_dates_projection_shape_from_a_seeded_catalog
      Dir.mktmpdir do |dir|
        path = File.join(dir, "catalog.sqlite3")
        catalog = Nabu::Store.connect("sqlite://#{path}")
        Nabu::Store.migrate!(catalog)
        source = catalog[:sources].insert(slug: "cdli", name: "CDLI", adapter_class: "X",
                                          license_class: "open")
        doc = catalog[:documents].insert(source_id: source, urn: "u1", content_sha256: "x")
        catalog[:documents].insert(source_id: source, urn: "u2", content_sha256: "x")
        catalog[:document_axes].insert(document_id: doc, not_before: -2100, not_after: -2001,
                                       axis_source: "cdli")
        catalog.disconnect

        dates = Nabu::Ops::SiteData.new(registry: registry, data_dir: dir,
                                        catalog_path: path).dates
        assert_equal 1, dates["dated_documents"]
        assert_equal 2, dates["total_documents"]
        assert_equal 50, dates["coverage_percent"]
        assert_equal [{ "label" => "21st c. BCE", "documents" => 1,
                        "documents_display" => "1", "sources" => "cdli 1" }],
                     dates["centuries"]
      end
    end

    def test_the_layers_page_reads_the_dates_data_through_liquid
      page = File.read(File.join(ROOT, "site", "layers.md"))
      assert_includes page, "site.data.dates",
                      "the Layers page's dates section must loop over site.data.dates " \
                      "(dates.md is a redirect stub since P101)"
    end

    # -- the kinds page (P100-6) -----------------------------------------------

    def test_kinds_data_carries_every_key_the_kinds_page_cites
      kinds = YAML.safe_load_file(File.join(DATA_DIR, "kinds.yml"))
      %w[as_of classes unknown_documents unknown_documents_display
         unmapped_documents unmapped_documents_display
         unclassified_documents unclassified_documents_display
         unclassified_sources].each do |key|
        assert kinds.key?(key), "kinds.yml lost the #{key} key the kinds page cites"
      end
      refute_empty kinds.fetch("classes")
      first = kinds.fetch("classes").first
      %w[head documents documents_display sources].each do |key|
        assert first.key?(key), "each class row needs #{key}"
      end
    end

    def test_kinds_projection_shape_from_a_seeded_catalog
      Dir.mktmpdir do |dir|
        path = File.join(dir, "catalog.sqlite3")
        catalog = Nabu::Store.connect("sqlite://#{path}")
        Nabu::Store.migrate!(catalog)
        cdli = catalog[:sources].insert(slug: "cdli", name: "CDLI", adapter_class: "X",
                                        license_class: "open")
        bare = catalog[:sources].insert(slug: "bare", name: "Bare", adapter_class: "X",
                                        license_class: "open")
        [[cdli, 5], [bare, 2]].each do |source_id, live|
          catalog[:source_stats].insert(source_id: source_id, live_documents: live,
                                        updated_at: Time.now, note: "seeded")
        end
        catalog[:kind_stats].insert(source_id: cdli, head: "funerary", documents: 3)
        catalog[:kind_stats].insert(source_id: cdli, head: "unmapped", documents: 1)
        catalog[:kind_stats].insert(source_id: cdli, head: nil, documents: 4)
        catalog.disconnect

        kinds = Nabu::Ops::SiteData.new(registry: registry, data_dir: dir,
                                        catalog_path: path).kinds
        assert_equal [{ "head" => "funerary", "documents" => 3,
                        "documents_display" => "3", "sources" => 1 }],
                     kinds["classes"]
        assert_equal 1, kinds["unmapped_documents"]
        assert_equal 0, kinds["unknown_documents"]
        assert_equal 3, kinds["unclassified_documents"] # 7 live - 4 classified
        assert_equal 1, kinds["unclassified_sources"]   # bare carries no kind rows
      end
    end

    # A catalog predating migration 032 (no kind_stats) yields the honest
    # empty board, never a crash — the KindCensus nil path.
    def test_kinds_projection_degrades_without_kind_stats
      Dir.mktmpdir do |dir|
        path = File.join(dir, "catalog.sqlite3")
        catalog = Nabu::Store.connect("sqlite://#{path}")
        Nabu::Store.migrate!(catalog)
        catalog.drop_table(:kind_stats)
        catalog.disconnect

        kinds = Nabu::Ops::SiteData.new(registry: registry, data_dir: dir,
                                        catalog_path: path).kinds
        assert_empty kinds["classes"]
        assert_equal 0, kinds["unclassified_documents"]
        assert_equal 0, kinds["unclassified_sources"]
      end
    end

    def test_the_layers_page_reads_the_kinds_data_through_liquid
      page = File.read(File.join(ROOT, "site", "layers.md"))
      assert_includes page, "site.data.kinds",
                      "the Layers page's kinds section must loop over site.data.kinds " \
                      "(kinds.md is a redirect stub since P101)"
      assert_includes page, "census.kind", "the headline kind figures come from the census SSOT"
    end

    # The home page must READ the data, not carry a hand list — the exact
    # regression this rider exists to prevent (the Tibetologist was missing
    # from a hand-maintained desk list while the page claimed the full count).
    def test_the_home_page_reads_desks_and_census_through_liquid
      index = File.read(File.join(ROOT, "site", "index.md"))
      assert_includes index, "site.data.desks", "the desk list must loop over site.data.desks"
      assert_includes index, "site.data.census", "the holdings numbers must come from site.data.census"
      refute_match(/^- \*\*\[The Classicist\]/, index,
                   "no hand-maintained desk list may return to index.md")
    end

    # -- the licensing share + the public source count (P118-R5) ---------------

    # The licensing prose ("roughly N% of documents are public-domain or
    # attribution-class") rotted from 99% to 96% as nc-class growth landed
    # (OKHC, OpenITI) — it now reads the census. The effective class is the
    # per-document override where one exists, else the source's class; only
    # live documents count.
    def test_redistributable_share_reads_effective_classes_of_live_documents
      Dir.mktmpdir do |dir|
        path = File.join(dir, "catalog.sqlite3")
        catalog = Nabu::Store.connect("sqlite://#{path}")
        Nabu::Store.migrate!(catalog)
        open = catalog[:sources].insert(slug: "o", name: "O", adapter_class: "X", license_class: "open")
        nc = catalog[:sources].insert(slug: "n", name: "N", adapter_class: "X", license_class: "nc")
        catalog[:documents].insert(source_id: open, urn: "u1", content_sha256: "x")
        catalog[:documents].insert(source_id: open, urn: "u2", content_sha256: "x",
                                   license_override: "restricted")
        catalog[:documents].insert(source_id: nc, urn: "u3", content_sha256: "x",
                                   license_override: "attribution")
        catalog[:documents].insert(source_id: nc, urn: "u4", content_sha256: "x")
        catalog[:documents].insert(source_id: open, urn: "u5", content_sha256: "x", withdrawn: true)

        assert_equal 50, Nabu::Ops::SiteData.redistributable_pct(catalog) # 2 of 4 live
      ensure
        catalog&.disconnect
      end
    end

    # The gold headline counts a sentence held in more than one source once:
    # the copies the same-sentence link discounts leave the total.
    def test_gold_total_counts_a_sentence_held_in_more_than_one_source_once
      catalog = Nabu::Store.connect("sqlite::memory:")
      Nabu::Store.migrate!(catalog)
      src = catalog[:sources].insert(slug: "s", name: "S", adapter_class: "X", license_class: "open")
      [[1, true, 9], [2, false, 9], [3, false, 7], [4, true, 3]].each do |id, counted, lemmas|
        catalog[:same_sentence_links].insert(passage_id: id, source_id: src, language: "grc", group_key: "k#{id}",
                                             words: 9, gold_lemmas: lemmas, linked: true, counted: counted)
      end
      assert_equal [84, 16], Nabu::Ops::SiteData.gold_counted_once(100, catalog)
      assert_match(/more than one source once/, Nabu::Ops::SiteData::GOLD_NOTE)
    ensure
      catalog&.disconnect
    end

    def test_redistributable_share_of_an_empty_catalog_is_zero
      catalog = Nabu::Store.connect("sqlite::memory:")
      Nabu::Store.migrate!(catalog)
      assert_equal 0, Nabu::Ops::SiteData.redistributable_pct(catalog)
    ensure
      catalog&.disconnect
    end

    # Grant-gated private holdings (availability: blocked) are never
    # advertised and "public census surfaces never count it" (the
    # SourceRegistry contract, owner ruling 2026-07-24): the live-source
    # figure the site prints must leave them out, so the Sources page's
    # "all N sources below" matches the rows it may publicly list.
    def test_live_sources_leave_out_the_blocked_holdings
      entries = registry.each_source.to_a
      blocked = entries.select { |entry| entry.source? && entry.wired && entry.blocked? }
      refute_empty blocked, "the registry carries grant-gated blocked sources (titus-*)"
      breakdown = Nabu::Ops::SiteData.new(registry: registry, data_dir: DATA_DIR).registry_breakdown
      assert_equal entries.count { |entry| entry.source? && entry.wired && entry.public? },
                   breakdown[:live_sources]
      assert_equal entries.count(&:source?), breakdown[:sources],
                   "the registry SHAPE (rows by kind) still counts every row"
    end

    # -- the per-source grain (sources.yml) -------------------------------------

    # A stand-in for the du-backed Disk probe: canned kilobyte figures per
    # canonical child, so the projection is testable without shelling out.
    class FakeDisk
      def initialize(kilobytes)
        @kb = kilobytes
      end

      def tree_kb(dir) = @kb.transform_keys { |name| File.join(dir, name) }
    end

    def seed_sources_catalog(dir)
      path = File.join(dir, "catalog.sqlite3")
      catalog = Nabu::Store.connect("sqlite://#{path}")
      Nabu::Store.migrate!(catalog)
      ids = {}
      { "cdli" => "attribution", "oracc" => "open", "titus-avestan" => "nc",
        "lexica" => "attribution" }.each do |slug, license|
        ids[slug] = catalog[:sources].insert(slug: slug, name: "#{slug.upcase} — the shelf",
                                             adapter_class: "X", license_class: license)
      end
      { "cdli" => [1_234, 56_789], "oracc" => [10, 200], "titus-avestan" => [5, 50] }.each do |slug, (docs, pas)|
        catalog[:source_stats].insert(source_id: ids[slug], live_documents: docs, live_passages: pas,
                                      updated_at: Time.now, note: "seeded")
      end
      dict = catalog[:dictionaries].insert(source_id: ids["lexica"], slug: "lsj", title: "LSJ", language: "grc")
      3.times do |i|
        catalog[:dictionary_entries].insert(dictionary_id: dict, urn: "urn:d:#{i}", entry_id: "e#{i}",
                                            key_raw: "k", headword: "h", headword_folded: "h", body: "b",
                                            content_sha256: "x", withdrawn: i == 2)
      end
      catalog.disconnect
      File.write(File.join(dir, "shelf_members.yml"), { "cuneiform" => %w[oracc cdli] }.to_yaml)
      path
    end

    def seeded_sources(dir, disk: nil, print_source: false)
      path = seed_sources_catalog(dir)
      seed_print_source(path) if print_source
      canonical = disk && File.join(dir, "canonical")
      Nabu::Ops::SiteData.new(registry: registry, data_dir: dir, catalog_path: path,
                              canonical_dir: canonical, disk: disk, as_of: Date.new(2026, 11, 3)).sources
    end

    def test_sources_projection_rows_carry_live_figures_per_public_source
      Dir.mktmpdir do |dir|
        data = seeded_sources(dir)
        assert_equal "3 November 2026", data["as_of"]
        row = data["sources"].fetch("cdli")
        assert_equal({ "name" => "CDLI — the shelf", "license_class" => "attribution",
                       "documents" => 1_234, "documents_display" => "1,234",
                       "passages" => 56_789, "passages_display" => "56,789",
                       "entries" => 0, "entries_display" => "0",
                       "holdings" => "1,234 documents / 56,789 passages", "tier" => "core" }, row)
        lexica = data["sources"].fetch("lexica")
        assert_equal 2, lexica["entries"], "withdrawn entries never count"
        assert_equal "2 entries", lexica["holdings"]
        refute data["sources"].key?("titus-avestan"),
               "grant-gated blocked holdings are never advertised on a public census surface"
        live = registry.each_source.select { |e| e.source? && e.wired && e.public? }.map(&:slug).sort
        assert_equal live, data["sources"].keys, "one row per live public source, slug-ordered"
        unsynced = data["sources"].fetch("perseus-greek")
        assert_equal "—", unsynced["holdings"], "a source the catalog holds nothing of reads as a dash"
      end
    end

    # The index tiers on the census (architecture §5, "Index tiers"): each
    # tier's live public sources summed from source_stats, by the tier the
    # registry declares — the same rows sources.yml lists, so a tier figure
    # and the per-source table never disagree; blocked holdings stay out.
    def test_tier_census_sums_the_live_public_sources_by_declared_tier
      Dir.mktmpdir do |dir|
        path = seed_sources_catalog(dir)
        seed_print_source(path)
        tiers = Nabu::Ops::SiteData.new(registry: registry, data_dir: dir, catalog_path: path).tier_census
        print_slugs = registry.tier_slugs("print").select { |slug| live_public?(slug) }.sort
        assert_equal({ "label" => Nabu::SourceRegistry::TIER_LABELS.fetch("print"),
                       "sources" => print_slugs.size,
                       "documents" => 7, "documents_display" => "7",
                       "passages" => 900, "passages_display" => "900",
                       "slugs" => print_slugs }, tiers.fetch("print"))
        core = tiers.fetch("core")
        assert_equal 1_244, core["documents"], "cdli + oracc; the blocked titus-avestan never counts"
        assert_equal 56_989, core["passages"]
        assert_equal "56,989", core["passages_display"]
        assert_empty core["slugs"], "the core is everything else: the census never lists its hundreds of sources"
      end
    end

    def test_sources_rows_carry_the_declared_tier
      Dir.mktmpdir do |dir|
        data = seeded_sources(dir, print_source: true)
        assert_equal "core", data["sources"].fetch("cdli")["tier"]
        assert_equal "print", data["sources"].fetch("eebo-tcp")["tier"]
        assert_equal "7 documents / 900 passages · print tier", data["sources"].fetch("eebo-tcp")["holdings"],
                     "the Sources page's holdings cell names a print source's tier"
        refute_includes data["sources"].fetch("cdli")["holdings"], "tier"
      end
    end

    def seed_print_source(path)
      assert_equal "print", registry["eebo-tcp"].tier, "the fixture's print source"
      catalog = Nabu::Store.connect("sqlite://#{path}")
      eebo = catalog[:sources].insert(slug: "eebo-tcp", name: "EEBO-TCP", adapter_class: "X", license_class: "open")
      catalog[:source_stats].insert(source_id: eebo, live_documents: 7, live_passages: 900,
                                    updated_at: Time.now, note: "seeded")
    ensure
      catalog&.disconnect
    end

    def live_public?(slug)
      entry = registry[slug]
      entry.source? && entry.wired && entry.public?
    end

    def test_sources_projection_sums_each_shelf_from_the_shelf_map
      Dir.mktmpdir do |dir|
        shelf = seeded_sources(dir)["shelves"].fetch("cuneiform")
        assert_equal({ "sources" => %w[oracc cdli], "documents" => 1_244, "documents_display" => "1,244",
                       "passages" => 56_989, "passages_display" => "56,989",
                       "size_display" => "1,244 / 56,989" }, shelf)
      end
    end

    def test_sources_projection_measures_canonical_sizes_when_a_tree_is_given
      Dir.mktmpdir do |dir|
        disk = FakeDisk.new("cdli" => 4_900_000, "oracc" => 16_493_284, "lexica" => 490_828,
                            "proiel" => 177_016, "iswoc" => 30_584, "sblgnt" => 11_392,
                            "titus-avestan" => 1_048_576)
        data = seeded_sources(dir, disk: disk)
        assert_equal "16 GB", data["sources"].dig("oracc", "canonical_display")
        assert_equal "4.7 GB", data["sources"].dig("cdli", "canonical_display")
        refute data["sources"]["perseus-greek"].key?("canonical_display"), "no tree, no size claim"
        totals = data.fetch("disk")
        assert_equal "22 GB", totals["canonical_display"], "the whole tree, blocked holdings' bytes included"
        assert_equal "693 MB", totals["starter_display"], "the quickstart-tagged starter set"
        # The freshly migrated, empty catalog itself: it crossed 1 MB when the
        # works tables and the required date class joined the schema.
        assert_equal "1 MB", totals["derived_display"], "the catalog's own sqlite files beside it"
      end
    end

    # The desks index's size line (the newcomer review: "disk and time per
    # desk"): per desk, its live public members summed — documents,
    # passages, dictionary entries and, with a tree, the canonical bytes.
    def test_sources_projection_sums_each_desk
      Dir.mktmpdir do |dir|
        disk = FakeDisk.new("cdli" => 4_900_000, "oracc" => 16_493_284, "titus-avestan" => 1_048_576)
        data = seeded_sources(dir, disk: disk)
        cuneiform = data.fetch("desks").fetch("cuneiform")
        members = registry.public_axis_members("cuneiform").select { |slug| live_public?(slug) }
        assert_equal members.size, cuneiform["sources"]
        assert_includes members, "cdli"
        assert_equal 1_244, cuneiform["documents"], "cdli + oracc"
        assert_equal "56,989", cuneiform["passages_display"]
        assert_equal "20 GB", cuneiform["canonical_display"], "the members' canonical trees summed"
        assert_equal registry.axes.each_axis.map(&:name).sort, data["desks"].keys.sort, "one row per desk"
        iranian = data["desks"].fetch("iranian")
        assert_includes registry.blocked_axis_members("iranian"), "titus-avestan"
        assert_equal "20 GB", iranian["canonical_display"],
                     "cdli + oracc only: a blocked member's bytes are never advertised"
      end
    end

    # The desk's measured sync time: per member, the longest fetch and the
    # longest load the ledger records for a sync, summed over the desk — the
    # time this library's machine took, never an estimate.
    def test_sources_projection_states_each_desks_measured_sync_time
      Dir.mktmpdir do |dir|
        path = seed_sources_catalog(dir)
        ledger_path = File.join(dir, "history.sqlite3")
        ledger = Nabu::Store::Ledger.connect("sqlite://#{ledger_path}")
        Nabu::Store::Ledger.migrate!(ledger)
        [["cdli", "fetch", 600], ["cdli", "fetch", 3_000], ["cdli", "load", 1_200], ["oracc", "load", 300],
         ["oracc", "index_slice", 9_999]].each do |scope, stage, seconds|
          ledger[:stage_timings].insert(kind: "sync", scope: scope, stage: stage, seconds: seconds,
                                        finished_at: Time.now)
        end
        ledger[:stage_timings].insert(kind: "rebuild", scope: "cdli", stage: "load", seconds: 99_999,
                                      finished_at: Time.now)
        ledger.disconnect
        data = Nabu::Ops::SiteData.new(registry: registry, data_dir: dir, catalog_path: path,
                                       ledger_path: ledger_path).sources
        assert_equal "1 h 15 min", data.dig("desks", "cuneiform", "sync_display"),
                     "cdli 3,000 + 1,200 s and oracc 300 s; other stages and rebuilds never count"
        refute data.dig("desks", "classical").key?("sync_display"), "no recorded sync, no time claim"
        Dir.mktmpdir { |other| assert_nil seeded_sources(other).dig("desks", "cuneiform", "sync_display"), "no ledger" }
      end
    end

    def test_sync_time_display
      { 30 => "under a minute", 59 => "under a minute", 60 => "1 min", 3_599 => "1 h",
        3_600 => "1 h", 4_500 => "1 h 15 min", 90_000 => "25 h" }.each do |seconds, text|
        assert_equal text, Nabu::Ops::SiteData.duration_display(seconds), seconds.to_s
      end
    end

    def test_sources_projection_without_a_tree_makes_no_disk_claims
      Dir.mktmpdir do |dir|
        assert_equal({}, seeded_sources(dir)["disk"])
      end
    end

    def test_disk_display_formatting
      assert_equal "11 MB", Nabu::Ops::SiteData.disk_display(11_392)
      assert_equal "173 MB", Nabu::Ops::SiteData.disk_display(177_016)
      assert_equal "6.4 GB", Nabu::Ops::SiteData.disk_display(6_709_576)
      assert_equal "143 GB", Nabu::Ops::SiteData.disk_display(150_243_732)
      assert_equal "<1 MB", Nabu::Ops::SiteData.disk_display(12)
    end

    # The language census folds by the registry's code: a language stored
    # under two codes (English as en and eng, Danish as da and dan) is one
    # row carrying the sum and every stored code it sums.
    def test_language_census_folds_stored_codes_by_the_registry_code
      rows = [{ language: "en", passages: 29_099_544 }, { language: "eng", passages: 3_279_051 },
              { language: "da", passages: 834_704 }, { language: "dan", passages: 5_484 },
              { language: "lat", passages: 10_516_282 }, { language: "gkm", passages: 12 }]
      folded = Nabu::Ops::SiteData.fold_languages(rows)
      assert_equal(%w[en lat da gkm], folded.map { |row| row["code"] })
      assert_equal({ "code" => "en", "passages" => 32_378_595, "millions" => "32.4", "stored" => %w[en eng] },
                   folded.first)
      assert_equal %w[da dan], folded[2]["stored"]
      assert_equal %w[gkm], folded.last["stored"], "a stage claim is its own row"
    end

    # The census's passage headline and the gate's held-vs-searchable probe
    # count the same thing: the fulltext indexer's membership predicate (a
    # live passage of a live document). A still-flagged-live passage of a
    # withdrawn document is not held, and a live document without a
    # language code still is.
    def test_census_passages_count_the_held_vs_searchable_predicate
      catalog = Nabu::Store.connect("sqlite::memory:")
      Nabu::Store.migrate!(catalog)
      src = catalog[:sources].insert(slug: "s", name: "S", adapter_class: "X", license_class: "open")
      lat = catalog[:documents].insert(source_id: src, urn: "u1", content_sha256: "x", language: "lat")
      bare = catalog[:documents].insert(source_id: src, urn: "u2", content_sha256: "x")
      gone = catalog[:documents].insert(source_id: src, urn: "u3", content_sha256: "x", language: "lat",
                                        withdrawn: true)
      seq = 0
      [[lat, false], [lat, false], [lat, true], [bare, false], [gone, false], [gone, false]].each do |doc, out|
        seq += 1
        catalog[:passages].insert(document_id: doc, urn: "p#{seq}", sequence: seq, language: "lat", text: "t",
                                  text_normalized: "t", revision: 1, withdrawn: out, annotations_json: "{}",
                                  content_sha_raw: "x")
      end
      by_code, live = Nabu::Ops::SiteData.passage_census(catalog)
      assert_equal 3, live, "two live passages of a live document + one of a code-less document"
      assert_equal [{ language: "lat", passages: 2 }], by_code
      Nabu::Store::SourceAggregates.backfill!(catalog: catalog)
      assert_equal Nabu::Ops::AcquisitionProbe.held_counts(catalog)[:live], live
    ensure
      catalog&.disconnect
    end

    def test_sources_data_carries_every_key_the_pages_cite
      data = YAML.safe_load_file(File.join(DATA_DIR, "sources.yml"))
      %w[as_of sources shelves disk].each { |key| assert data.key?(key), "sources.yml lost #{key}" }
      assert_match(/\A\d{1,2} \w+ \d{4}\z/, data.fetch("as_of"))
      %w[name license_class documents_display passages_display holdings].each do |key|
        assert data["sources"].values.all? { |row| row.key?(key) }, "every source row needs #{key}"
      end
      %w[canonical_display derived_display starter_display].each do |key|
        assert data["disk"].key?(key), "sources.yml disk lost #{key} (quickstart cites it)"
      end
    end

    # The Windows section of /quickstart/ quotes download sizes from the
    # hand-kept windows_install.yml (downloads, not holdings — so not in the
    # generated sources.yml): every key the page cites must exist and be
    # filled, or the page renders a blank where a size should be.
    def test_windows_install_data_carries_every_key_quickstart_cites
      data = YAML.safe_load_file(File.join(DATA_DIR, "windows_install.yml"))
      page = File.read(File.join(ROOT, "site", "quickstart.md"))
      cited = page.scan(/\{\{\s*win\.(\w+)/).flatten.uniq
      refute_empty cited, "quickstart's Windows section reads its sizes from windows_install.yml"
      cited.each do |key|
        refute_empty data[key].to_s.strip, "windows_install.yml lacks #{key}, which quickstart.md cites"
      end
      assert_match(/\A\d{1,2} \w+ \d{4}\z/, data.fetch("as_of"))
    end

    # The shelf map is curated, the totals generated — so the map must
    # place every live source that holds documents exactly once, and name
    # only live public sources (an unplaced source silently drops out of
    # the library table; a stale slug sums to nothing).
    def test_the_shelf_map_places_every_live_source_exactly_once
      sources = YAML.safe_load_file(File.join(DATA_DIR, "sources.yml")).fetch("sources")
      members = YAML.safe_load_file(File.join(DATA_DIR, "shelf_members.yml"))
      placed = members.values.flatten
      dupes = placed.tally.select { |_, n| n > 1 }.keys
      assert_empty dupes, "shelf_members.yml places these sources on two shelves: #{dupes.join(', ')}"
      unknown = placed - sources.keys
      assert_empty unknown, "shelf_members.yml names sources that are not live and public: #{unknown.join(', ')}"
      unplaced = sources.select { |_, row| row["documents"].to_i.positive? }.keys - placed
      assert_empty unplaced, "live sources holding documents but on no /library/ shelf: #{unplaced.join(', ')} " \
                             "— add each to site/_data/shelf_members.yml"
    end

    # -- the formatting helpers ------------------------------------------------

    def test_persona_splits_at_the_em_dash
      name, blurb = Nabu::Ops::SiteData.split_persona(
        "The Classicist — Greek and Latin letters read whole, Homer to the late grammarians."
      )
      assert_equal "The Classicist", name
      assert_equal "Greek and Latin letters read whole, Homer to the late grammarians", blurb
    end

    def test_number_formatting
      assert_equal "975,074", Nabu::Ops::SiteData.commas(975_074)
      assert_equal "68,408,109", Nabu::Ops::SiteData.commas(68_408_109)
      assert_equal "512", Nabu::Ops::SiteData.commas(512)
      assert_equal "33.3", Nabu::Ops::SiteData.millions(33_294_700)
      assert_equal "3.0", Nabu::Ops::SiteData.millions(3_042_208)
    end

    # -- the MCP page (site/mcp.md) ---------------------------------------------

    # site/_data/mcp.yml is a PURE projection — the server's own tool
    # registry (Nabu::MCP::Tools::TOOLS), server.json's released demo tag,
    # and the demo slice's plan (Nabu::DemoBuild) with each source's
    # manifest license — so the page never carries a hand-counted tool list,
    # a bare `:latest`, or a license table that drifts from what was baked.
    def test_committed_mcp_data_matches_the_server_registry_projection
      committed = YAML.safe_load_file(File.join(DATA_DIR, "mcp.yml"))
      fresh = Nabu::Ops::SiteData.new(registry: registry, data_dir: DATA_DIR).mcp
      assert_equal fresh, committed,
                   "site/_data/mcp.yml is stale against the MCP tool registry / server.json / the demo plan — " \
                   "run `rake site:data`"
    end

    def test_mcp_data_lists_exactly_the_tools_the_server_serves
      mcp = Nabu::Ops::SiteData.new(registry: registry, data_dir: DATA_DIR).mcp
      tools = Nabu::MCP::Tools::TOOLS
      assert_equal(tools.keys, mcp.fetch("tools").map { |tool| tool.fetch("name") })
      assert_equal tools.size, mcp.fetch("tool_count")
      mcp.fetch("tools").each do |tool|
        assert_equal tools.fetch(tool["name"]).fetch(:title), tool.fetch("title"),
                     "each row's one-liner is the title the server itself serves"
      end
    end

    def test_mcp_data_pins_the_released_demo_tag_from_server_json
      mcp = Nabu::Ops::SiteData.new(registry: registry, data_dir: DATA_DIR).mcp
      version = Nabu::Ops::DemoPublish.version(root: ROOT, nabu_version: nil)
      assert_equal version, mcp.fetch("version")
      assert_equal "#{Nabu::Ops::DemoPublish::IMAGE}:#{version}", mcp.fetch("image")
      assert_equal Nabu::MCP::Server::PROTOCOL_VERSION, mcp.fetch("protocol_version")
      refute_includes mcp.values.grep(String).join("\n"), ":latest", "no deploy surface rides a moving tag"
    end

    def test_mcp_install_links_decode_to_the_client_config
      mcp = Nabu::Ops::SiteData.new(registry: registry, data_dir: DATA_DIR).mcp
      launch = { "command" => "docker", "args" => ["run", "-i", "--rm", mcp.fetch("image")] }
      assert_equal({ "mcpServers" => { "nabu" => launch } }, JSON.parse(mcp.fetch("client_config")))
      vscode = mcp.fetch("vscode_install_url")
      assert_equal({ "name" => "nabu" }.merge(launch),
                   JSON.parse(CGI.unescape(vscode.delete_prefix("vscode:mcp/install?"))))
      cursor = URI.decode_www_form(URI(mcp.fetch("cursor_install_url")).query).to_h
      assert_equal launch, JSON.parse(cursor.fetch("config").unpack1("m0"))
      redirect = URI.decode_www_form(URI(mcp.fetch("vscode_redirect_url")).query).to_h
      assert_equal launch, JSON.parse(redirect.fetch("config"))
      assert_includes mcp.fetch("koyeb_deploy_url"), "image=#{mcp.fetch('image')}&"
    end

    def test_mcp_demo_license_table_covers_the_whole_servable_plan
      mcp = Nabu::Ops::SiteData.new(registry: registry, data_dir: DATA_DIR).mcp
      plan = Nabu::DemoBuild.new(registry: registry, out_dir: Dir.tmpdir, work_dir: Dir.tmpdir).plan
      rows = mcp.fetch("demo_sources")
      assert_equal plan.sort, rows.map { |row| row.fetch("slug") }.sort
      rows.each do |row|
        assert_includes Nabu::DemoBuild::SERVABLE_LICENSE_CLASSES, row.fetch("license_class")
        %w[name license upstream_url].each { |key| refute_empty row.fetch(key).to_s, "#{row['slug']} lacks #{key}" }
      end
    end

    # The hand-number guard: the MCP page and the Tools page READ the tool
    # list; a spelled or digit tool count in their prose is the drift this
    # data file exists to kill ("fourteen tools" outlived two tool mints).
    # Registry-scale counts only (ten and up): "two or three tools" is
    # prose about composing calls, not a census.
    def test_the_mcp_and_tools_pages_render_the_tool_list_from_data
      mcp_page = File.read(File.join(ROOT, "site", "mcp.md"))
      tools_page = File.read(File.join(ROOT, "site", "tools.md"))
      assert mcp_page.include?("site.data.mcp.tools"), "the MCP page loops over site.data.mcp.tools"
      assert tools_page.include?("site.data.mcp.tool"), "the Tools page reads the tool list from data"
      count_words = %w[ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen
                       twenty thirty].join("|")
      hand_count = /\b(?:#{count_words}|\d{2,})(?:-\w+)?\s+(?:MCP\s+)?tools\b/i
      { "mcp.md" => mcp_page, "tools.md" => tools_page }.each do |name, text|
        refute hand_count.match?(text), "site/#{name} states a hand-written tool count (#{text[hand_count]}) — " \
                                        "render site.data.mcp.tool_count"
      end
      # llms-install.md is read by agents installing the released image; a
      # count written there outlived the 1.9.0 image ("14 tools") into a
      # tree whose server serves more. It names tools, never a count.
      install = File.read(File.join(ROOT, "llms-install.md"))
      refute hand_count.match?(install.gsub(/\*\*/, "")),
             "llms-install.md states a hand-written tool count (#{install.gsub(/\*\*/, '')[hand_count]})"
      assert hand_count.match?("exposing fourteen tools"), "the guard must catch the retired phrasing"
      refute hand_count.match?("usually two or three tools"), "composition prose must pass"
      refute mcp_page.include?("ghcr.io/arvicco/nabu-ancient-corpora"),
             "every image reference on the MCP page renders site.data.mcp (the pinned tag)"
    end

    # The deploy surfaces outside the site pin the same released tag, and
    # Docker's catalog lists the same tools the server serves.
    def test_deploy_surfaces_pin_the_released_tag
      image = Nabu::Ops::SiteData.new(registry: registry, data_dir: DATA_DIR).mcp.fetch("image")
      render = YAML.safe_load_file(File.join(ROOT, "render.yaml"))
      service = render.fetch("services").first
      assert_equal image, service.dig("image", "url")
      assert_equal "image", service.fetch("runtime"), "Render pulls the prebuilt image, never builds the repo"
      assert_equal "off", service.fetch("autoDeployTrigger"),
                   "button deploys must not redeploy on every push (Render's Deploy-button advice)"
      catalog = YAML.safe_load_file(File.join(ROOT, "site", "docker-mcp-catalog.yaml"))
      entry = catalog.dig("registry", "nabu")
      assert_equal image, entry.fetch("image")
      assert_equal(Nabu::MCP::Tools::TOOLS.keys, entry.fetch("tools").map { |tool| tool.fetch("name") })
    end

    # The README's install + deploy block (and the framework snippets in
    # docs/mcp.md) are hand-written Markdown outside the Liquid site, so
    # they are the surfaces most likely to drift: every image reference
    # carries the released tag, and each one-click link is byte-identical
    # to the projection the MCP page renders.
    def test_readme_install_block_pins_the_released_tag
      mcp = Nabu::Ops::SiteData.new(registry: registry, data_dir: DATA_DIR).mcp
      image = mcp.fetch("image")
      readme = File.read(File.join(ROOT, "README.md"))
      { "README.md" => readme, "docs/mcp.md" => File.read(File.join(ROOT, "docs", "mcp.md")),
        "llms-install.md" => File.read(File.join(ROOT, "llms-install.md")) }.each do |name, text|
        refs = text.scan(%r{ghcr\.io/arvicco/nabu-ancient-(?:corpora|texts)(?::[\w.]+)?})
        refute_empty refs, "#{name} names the demo image"
        refs.each { |ref| assert_equal image, ref, "#{name} references the demo image off the released tag" }
      end
      ["docker run -i --rm #{image}", "claude mcp add nabu -- docker run -i --rm #{image}",
       "docker mcp catalog import https://arvicco.github.io/nabu/docker-mcp-catalog.yaml",
       "(#{mcp.fetch('vscode_redirect_url')})", "(#{mcp.fetch('cursor_redirect_url')})",
       "(#{mcp.fetch('koyeb_deploy_url')})",
       "(https://render.com/deploy?repo=https://github.com/arvicco/nabu)"].each do |needle|
        assert_includes readme, needle
      end
    end
  end
end
