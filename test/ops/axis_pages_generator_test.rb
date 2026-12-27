# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

module Ops
  # Nabu::Ops::AxisPages, the generator itself (P48-r3 slice): the desk
  # pages' "Languages on this desk" line — the same live-derived,
  # doc-or-entry-counted, holdings-descending, capped list the `nabu axis`
  # card prints, dated like the holdings cells. Honesty degradations: a
  # catalog-less checkout says "not built in this checkout" (the
  # holdings-cell precedent); a desk holding nothing says so. The committed
  # site/axis pages stay guarded by test/site/axis_pages_test.rb — this
  # file tests the generator against its own throwaway registry + catalog.
  class AxisPagesGeneratorTest < Minitest::Test
    AS_OF = Date.new(2026, 7, 28)

    def with_generator_env(build_catalog: true, fragments: nil)
      Dir.mktmpdir("axis-pages-gen") do |root|
        File.write(File.join(root, "_fragments.yml"), fragments) if fragments
        examples_dir = File.join(root, "_includes", "desk_examples")
        FileUtils.mkdir_p(examples_dir)
        File.write(File.join(examples_dir, "alpha.md"), "### For the Alphaist\n\nA walk-through.\n")
        File.write(File.join(root, "axes.yml"), <<~YAML)
          alpha:
            persona: "The Alphaist — first letters, read whole."
            desc: "The alpha lane."
          empty:
            persona: "The Emptyist — a desk with nothing yet."
            desc: "The empty lane."
        YAML
        sources_path = File.join(root, "sources.yml")
        File.write(sources_path, <<~YAML)
          pack:
            adapter: TestAdapter
            wired: true
            sync_policy: manual
            axes: [alpha]
          poly:
            adapter: TestAdapter
            wired: true
            sync_policy: manual
            multilingual: true
            axes: [alpha]
          local-notes:
            adapter: Nabu::Adapters::LocalNotes
            wired: true
            sync_policy: manual
            axes: [alpha]
          local-lemmas:
            adapter: Nabu::Adapters::LocalLemmas
            wired: true
            sync_policy: manual
            axes: [alpha]
          bare:
            adapter: TestAdapter
            wired: false
            sync_policy: manual
            axes: [empty]
          hollow:
            adapter: TestAdapter
            wired: true
            sync_policy: manual
            axes: [alpha]
          signs:
            adapter: TestAdapter
            kind: module
            function: "sign list behind the sign card"
            wired: true
            sync_policy: manual
            axes: [alpha]
        YAML
        catalog_path = File.join(root, "catalog.sqlite3")
        seed_catalog(catalog_path) if build_catalog
        registry = Nabu::SourceRegistry.load(sources_path)
        generator = Nabu::Ops::AxisPages.new(
          registry: registry, fragments_path: File.join(root, "_fragments.yml"),
          output_dir: File.join(root, "out"), catalog_path: catalog_path,
          fulltext_path: File.join(root, "fulltext.sqlite3"), as_of: AS_OF,
          examples_dir: examples_dir,
          module_functions: Nabu::Ops::ModuleFunctions.load(sources_path)
        )
        generator.generate!
        yield File.join(root, "out")
      end
    end

    # The pack source: "big" 3 docs, l01..l11 one each — 12 codes, so the
    # capped line (ten codes) carries an honest "… and 2 more" tail.
    def seed_catalog(path)
      catalog = Nabu::Store.connect(path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      src = catalog[:sources].insert(slug: "pack", name: "Pack", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      codes = (["big"] * 3) + (1..11).map { |i| format("l%02d", i) }
      codes.each_with_index do |code, i|
        catalog[:documents].insert(
          source_id: src, urn: "urn:nabu:pack:#{code}:#{i}", title: code, language: code,
          content_sha256: "x", revision: 1, withdrawn: false
        )
      end
      seed_pack(catalog)
      seed_empty_rows(catalog)
      seed_local_shelves(catalog, path)
      Nabu::Store::SourceStats.derive!(catalog, note: "test seed")
      catalog.disconnect
    end

    # The multilingual pack (`multilingual: true`, whole-source member):
    # five zho documents — more than any desk-proper code holds, the
    # Celtic-desk shape — plus one l01 document, a code the desk's own
    # shelf also holds.
    def seed_pack(catalog)
      src = catalog[:sources].insert(slug: "poly", name: "Poly", adapter_class: "TestAdapter",
                                     license_class: "open", enabled: true)
      ((["zho"] * 5) + ["l01"]).each_with_index do |code, i|
        catalog[:documents].insert(
          source_id: src, urn: "urn:nabu:poly:#{code}:#{i}", title: code, language: code,
          content_sha256: "x", revision: 1, withdrawn: false
        )
      end
    end

    # A synced corpus that holds nothing and a feature module: both carry
    # a sources row and no documents — the live shape of every module.
    def seed_empty_rows(catalog)
      %w[hollow signs].each do |slug|
        catalog[:sources].insert(slug: slug, name: slug.capitalize, adapter_class: "TestAdapter",
                                 license_class: "open", enabled: true)
      end
    end

    # P105-5a: the owner-notes and lemma shelves hold their content
    # outside documents — urn_notes rows and tier-silver fulltext rows.
    def seed_local_shelves(catalog, catalog_path)
      catalog[:sources].insert(slug: "local-notes", name: "Notes",
                               adapter_class: "Nabu::Adapters::LocalNotes",
                               license_class: "open", enabled: true)
      catalog[:sources].insert(slug: "local-lemmas", name: "Lemmas",
                               adapter_class: "Nabu::Adapters::LocalLemmas",
                               license_class: "open", enabled: true)
      2.times do |i|
        catalog[:urn_notes].insert(urn: "urn:nabu:pack:big:#{i}", note: "n#{i}",
                                   topic: "reading", added: "2026-07-28", provenance: "owner")
      end
      fulltext = Nabu::Store.connect_fulltext(File.join(File.dirname(catalog_path), "fulltext.sqlite3"))
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
      3.times do |i|
        fulltext[:passage_lemmas].insert(passage_id: i,
                                         language: "got", lemma_raw: "w#{i}", lemma_folded: "w#{i}",
                                         surface_forms: "w#{i}", tier: i.zero? ? "gold" : "silver")
      end
      # Seeded directly, so the write-time frequency rollup is re-derived
      # (the shelf cell reads it, as every silver-writing path keeps it).
      Nabu::Store::LemmaFrequencies.rebuild!(fulltext)
      fulltext.disconnect
    end

    def test_holdings_cells_census_the_notes_and_lemma_shelves
      with_generator_env do |out|
        page = File.read(File.join(out, "alpha.md"))
        notes_row = page.lines.find { |l| l.start_with?("| `local-notes` |") }
        refute_nil notes_row, "the notes shelf rides the alpha desk table"
        assert_includes notes_row, "2 notes", "live owner notes must never read as nothing held"
        lemma_row = page.lines.find { |l| l.start_with?("| `local-lemmas` |") }
        refute_nil lemma_row
        assert_includes lemma_row, "2 lemma rows", "tier-silver rows are the shelf's holdings"
      end
    end

    # A feature module holds no documents by design: its holdings cell
    # states what the module DOES (the registry's function: phrase), never
    # "nothing held yet"; a genuine corpus with nothing loaded keeps the
    # honest empty cell.
    def test_a_module_holdings_cell_states_its_function
      with_generator_env do |out|
        page = File.read(File.join(out, "alpha.md"))
        module_row = page.lines.find { |l| l.start_with?("| `signs` |") }
        refute_nil module_row
        assert_includes module_row, "| feature module |"
        assert_match(/\| sign list behind the sign card \|$/, module_row.chomp)
        refute_includes module_row, "nothing held"
        hollow_row = page.lines.find { |l| l.start_with?("| `hollow` |") }
        assert_match(/\| not yet synchronized \|$/, hollow_row.chomp, "an empty corpus states its sync status")
        refute_match(/nothing held/, page)
      end
    end

    # Every row names what the source IS beside its slug (the manifest's
    # own short name), so no row reads as a bare id or an absence.
    def test_every_shelf_row_names_its_source
      with_generator_env do |out|
        page = File.read(File.join(out, "alpha.md"))
        assert_includes page, "| Source | Name | Holds | License | Holdings "
        row = page.lines.find { |l| l.start_with?("| `pack` |") }
        assert_match(/\A\| `pack` \| Conformance Test Adapter \| texts \|/, row)
      end
    end

    # The Name cell never re-cases the slug: a short name that only echoes
    # it gives way to the manifest's full name; a manifest whose full name
    # is the slug fails the generation by name.
    NamedManifest = Data.define(:name)
    NamedEntry = Data.define(:manifest)

    def name_cell(slug, name)
      generator = Nabu::Ops::AxisPages.allocate
      generator.send(:row_name, slug, NamedEntry.new(NamedManifest.new(name)))
    end

    def test_a_name_that_only_echoes_the_slug_gives_way_to_the_full_name
      assert_equal "LANGAS — Lenguas Andinas", name_cell("langas", "LANGAS — Lenguas Andinas")
      assert_equal "Ticha: a digital text explorer", name_cell("ticha", "Ticha: a digital text explorer")
      assert_equal "Perseus Latin — canonical Latin literature",
                   name_cell("perseus-latin", "Perseus Latin — canonical Latin literature")
      assert_equal "Coptic Scriptorium", name_cell("scriptorium", "Coptic Scriptorium (Sahidic corpora)")
      error = assert_raises(Nabu::Error) { name_cell("diccas", "DICCAS") }
      assert_includes error.message, "diccas"
    end

    def test_a_module_states_its_function_without_a_catalog
      with_generator_env(build_catalog: false) do |out|
        row = File.read(File.join(out, "alpha.md")).lines.find { |l| l.start_with?("| `signs` |") }
        assert_match(/\| sign list behind the sign card \|$/, row.chomp)
      end
    end

    def test_languages_line_is_dated_counted_descending_and_capped
      with_generator_env do |out|
        page = File.read(File.join(out, "alpha.md"))
        line = page[/^\*\*Languages on this desk\*\* (.+)$/, 1]
        refute_nil line, "the alpha page must carry the languages line"
        assert_includes line, "as of 28 July 2026", "the list is dated (the holdings-cell rule)"
        assert line.include?("`big` 3 · `l01` 2 · `l02` 1"),
               "holdings descending, ties by code, a shared code merging both members — got: #{line}"
        assert_match(/… and 2 more \(`nabu axis alpha` lists all\)/, line)
        refute_includes line, "l11", "codes past the cap elide"
        # The line sits inside the shelves section, which closes the page.
        assert_operator page.index("**Languages on this desk**"), :>, page.index("## The shelves")
        assert_operator page.index("**Languages on this desk**"), :<, page.index("One of the ")
      end
    end

    # The Celtic-desk lesson (November 2026 site review): whole-source
    # membership let a multilingual pack's languages outrank the desk's
    # own ("`zho` 327,296 · `cy` 89,386"). Desk-proper codes — held by a
    # non-pack member — lead; codes reachable ONLY through a pack ride a
    # separate, labelled tail naming the packs, still counted.
    def test_pack_spillover_rides_a_labelled_tail_after_the_desk_proper_languages
      with_generator_env do |out|
        page = File.read(File.join(out, "alpha.md"))
        line = page[/^\*\*Languages on this desk\*\* (.+)$/, 1]
        refute_includes line, "zho", "a pack-only code never ranks among the desk's own languages"
        assert_includes line, "`l01` 2", "a code the desk's own shelf holds stays desk-proper, pack docs merged"
        tail = page[/^\*\*Carried in by multilingual packs\*\* (.+)$/, 1]
        refute_nil tail, "pack-only languages render as a labelled tail"
        assert_includes tail, "`poly`", "the tail names the whole-source packs it comes from"
        assert_includes tail, "`zho` 5", "spillover stays counted — honest, just not leading"
        refute_includes tail, "l01", "a desk-proper code is never repeated in the tail"
        assert_operator page.index("**Carried in by"), :>, page.index("**Languages on this desk**")
        assert_operator page.index("**Carried in by"), :<, page.index("One of the ")
      end
    end

    # The desk page leads with what the field can do (the newcomer review,
    # December 2026): the desk's walk-throughs (a hand-written include per
    # desk under site/_includes/desk_examples/, pulled in by the page and
    # never written by the generator), the instruments and the commands come
    # first; the table of sources follows.
    def test_the_page_leads_with_the_desks_examples_then_instruments_then_the_shelves
      with_generator_env do |out|
        page = File.read(File.join(out, "alpha.md"))
        assert_includes page, "## Examples\n\n{% include desk_examples/alpha.md %}\n"
        order = ["## Examples", "## The desk's instruments", "## Working the alpha desk", "## The shelves"]
        positions = order.map { |heading| page.index(heading) }
        refute_includes positions, nil
        assert_equal positions.sort, positions, "examples, instruments and commands come before the shelves"
      end
    end

    def test_a_desk_without_walk_throughs_carries_no_examples_heading
      with_generator_env do |out|
        page = File.read(File.join(out, "empty.md"))
        refute_includes page, "## Examples"
        refute_includes page, "desk_examples"
      end
    end

    # The sources table drops the "wired · manual" status column: every
    # member listed is wired, and the sync policy is an operator's concern.
    def test_the_shelves_table_carries_no_status_column
      with_generator_env do |out|
        page = File.read(File.join(out, "alpha.md"))
        header = page.lines.find { |line| line.start_with?("| Source |") }
        refute_nil header
        refute_includes header, "Status"
        assert_equal 5, header.count("|") - 1, "Source, Name, Holds, License, Holdings"
        refute_includes page, "wired · "
        row = page.lines.find { |line| line.start_with?("| `pack` |") }
        assert_equal 5, row.count("|") - 1
      end
    end

    # The lead names the desk's main holdings, largest first, by the
    # source's own name, dated like every live count; a catalog-less
    # checkout leaves the line out rather than guess.
    def test_the_lead_names_the_main_holdings_by_name
      with_generator_env do |out|
        page = File.read(File.join(out, "alpha.md"))
        line = page[/^\*\*Main holdings\*\* (.+)$/, 1]
        refute_nil line, "the alpha lead carries the main-holdings line"
        assert_operator page.index("**Main holdings**"), :<, page.index("## "), "it stands in the lead"
        assert_includes line, "as of 28 July 2026"
        assert_includes line, "Conformance Test Adapter (`pack`)"
        refute_includes line, "`poly`", "a multilingual pack is counted whole, so it never ranks as a desk's holding"
        refute_includes line, "`signs`", "a feature module is machinery, not a holding"
        refute_includes line, "`hollow`", "an empty shelf is not a main holding"
      end
    end

    def test_the_main_holdings_line_is_left_out_without_a_catalog
      with_generator_env(build_catalog: false) do |out|
        refute_includes File.read(File.join(out, "alpha.md")), "**Main holdings**"
      end
    end

    # Where size misleads (a desk whose largest shelves are uncorrected
    # machine-read print), the desk's fragment names its main holdings by
    # hand; the curated list is printed in its own order, undated.
    def test_a_curated_holdings_list_overrides_the_size_ranking
      with_generator_env(fragments: "empty:\n  holdings: [bare]\n") do |out|
        line = File.read(File.join(out, "empty.md"))[/^\*\*Main holdings\*\*(.+)$/, 1]
        refute_nil line
        assert_equal ": Conformance Test Adapter (`bare`). The full table of sources is [below](#the-shelves).", line
      end
    end

    def test_sources_sharing_a_name_share_one_holdings_entry
      with_generator_env(fragments: "alpha:\n  holdings: [pack, hollow]\n") do |out|
        line = File.read(File.join(out, "alpha.md"))[/^\*\*Main holdings\*\*(.+)$/, 1]
        assert_includes line, ": Conformance Test Adapter (`pack`, `hollow`)."
      end
    end

    # A long manifest name keeps only the part before its dash: the lead
    # names the holding, the table below carries the detail.
    def test_a_holding_is_named_by_the_head_of_its_manifest_name
      assert_equal "ERAB", Nabu::Ops::AxisPages.short_name("ERAB — Eesti regilaulude andmebaas (the database)")
      assert_equal "GLAUx", Nabu::Ops::AxisPages.short_name("GLAUx")
    end

    # The parenthesis and the subtitle after a colon are detail too (the
    # Tibetan and Buddhist desks led with names three lines long), and a
    # dash inside a parenthesis never leaves half of it behind.
    def test_a_holding_name_drops_its_parenthesis_and_subtitle
      short = ->(name) { Nabu::Ops::AxisPages.short_name(name) }
      assert_equal "Digital Derge Tengyur",
                   short.call("Digital Derge Tengyur (Esukhia/Barom Theksum Choling faithful copy of the " \
                              "Derge edition)")
      assert_equal "rKTs Kanjur e-texts",
                   short.call("rKTs Kanjur e-texts: the Lhasa and Lithang Kanjur (Resources for Kanjur and Tanjur " \
                              "Studies, Vienna)")
      assert_equal "Local library", short.call("Local library (PDFs, scans, articles — local shelf)")
      assert_equal "Dillmann, Lexicon linguae aethiopicae",
                   short.call("Dillmann, Lexicon linguae aethiopicae (TraCES/Beta maṣāḥǝft digitization)")
      assert_equal "Guaman Poma, Nueva corónica y buen gobierno",
                   short.call("Guaman Poma, Nueva corónica y buen gobierno (Royal Danish Library digital edition)")
    end

    def test_a_desk_without_packs_carries_no_spillover_tail
      with_generator_env do |out|
        refute_includes File.read(File.join(out, "empty.md")), "Carried in by"
      end
    end

    # The /axis/ index opens its desk list with a jump line: one in-page
    # anchor per desk, in registry order, matching kramdown's ids for the
    # `### <name>` headings below it.
    def test_index_opens_the_desk_list_with_a_jump_line
      with_generator_env do |out|
        index = File.read(File.join(out, "index.md"))
        jump = index[/^Jump to a desk: (.+)$/, 1]
        refute_nil jump, "the /axis/ index must carry a jump line"
        assert_equal ["[alpha](#alpha)", "[empty](#empty)"], jump.split(" · ")
        assert_operator index.index("Jump to a desk:"), :>, index.index("## The two desks")
        assert_operator index.index("Jump to a desk:"), :<, index.index("### alpha")
      end
    end

    # One reader-facing name (owner front-door ruling, 2026-11-03): the
    # pages say "desk"; the CLI's own word "axis" survives only in commands,
    # URLs and one parenthetical on the index.
    def test_reader_facing_prose_names_the_concept_desk
      with_generator_env do |out|
        index = File.read(File.join(out, "index.md"))
        assert_includes index, "title: Research desks"
        assert_includes index, "(the CLI calls them axes)"
        assert_includes index, "A desk is **not a folder**"
        refute_includes index, "research axes"
        page = File.read(File.join(out, "alpha.md"))
        assert_includes page, "The generic desk surfaces"
        refute_match(/generic axis surfaces|axis-specific/, page)
      end
    end

    def test_languages_line_says_nothing_held_for_an_empty_desk
      with_generator_env do |out|
        page = File.read(File.join(out, "empty.md"))
        assert_includes page, "**Languages on this desk** — no source on this desk is synchronized yet."
      end
    end

    def test_languages_line_stays_honest_without_a_catalog
      with_generator_env(build_catalog: false) do |out|
        page = File.read(File.join(out, "alpha.md"))
        assert_includes page, "**Languages on this desk** — not built in this checkout."
      end
    end

    # The committed-page drift guard parses the shelves table by its `| `slug` |`
    # rows — the languages paragraph must never read as a table row.
    def test_languages_line_is_not_a_table_row
      with_generator_env do |out|
        line = File.read(File.join(out, "alpha.md")).lines.find { |l| l.start_with?("**Languages") }
        refute_nil line
        refute line.start_with?("|"), "the languages line must not collide with the table parser"
      end
    end
  end
end
