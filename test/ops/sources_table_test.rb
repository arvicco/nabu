# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Ops
  # The /sources/ corpus table generator: membership is the registry's
  # live-public rule (the one SiteData's sources.yml uses), the per-row
  # prose a hand-curated keyed map the generator reads and never writes.
  class SourcesTableTest < Minitest::Test
    Manifest = Data.define(:name, :license_class, :upstream_url, :license)
    Entry = Struct.new(:slug, :kind, :wired, :blocked, :manifest) do
      def source? = kind == "source"
      def feature_module? = kind == "module"
      def public? = !blocked
    end
    FakeRegistry = Struct.new(:rows) do
      def each_source(&) = rows.each(&)
    end

    def entry(slug, kind: "source", wired: true, blocked: false, name: nil, url: "https://example.org/#{slug}",
              license_class: "open", license: "CC0 (stated upstream)")
      Entry.new(slug, kind, wired, blocked,
                Manifest.new(name || "#{slug.upcase} corpus", license_class, url, license))
    end

    def registry
      FakeRegistry.new([
                         entry("zeta"), entry("alpha"), entry("alpha-words"), entry("beta", license_class: "nc"),
                         entry("titus-x", blocked: true), entry("unwired", wired: false),
                         entry("local-notes", kind: "shelf"), entry("pleiades", kind: "module")
                       ])
    end

    def notes
      { "alpha" => { "with" => ["alpha-words"], "upstream" => "[Alpha](https://alpha.example)",
                     "contents" => "1,000 texts (synchronized 1 July 2026)", "license" => "CC BY 4.0" },
        "zeta" => { "upstream" => "[Zeta](https://zeta.example) (Z. Ed.)", "contents" => "Zeta things",
                    "license" => "CC0" } }
    end

    def functions
      Nabu::Ops::ModuleFunctions.new({ "pleiades" => "ancient-world gazetteer behind nabu place" })
    end

    def descriptions
      { "beta" => "Beta's texts, edited. A second sentence.", "odd" => "Odd | texts.", "bare" => "Bare texts." }
    end

    def table(notes: self.notes, registry: self.registry, module_functions: functions,
              descriptions: self.descriptions)
      Nabu::Ops::SourcesTable.new(registry: registry, notes: notes, module_functions: module_functions,
                                  descriptions: descriptions)
    end

    def test_noted_rows_render_their_prose_verbatim_with_live_holdings
      lines = table.render.lines
      assert_includes lines, '| <span id="src-zeta"></span>`zeta` | [Zeta](https://zeta.example) (Z. Ed.) | ' \
                             "Zeta things | {{ src[\"zeta\"].holdings }} | CC0 |\n"
    end

    def test_a_grouped_row_carries_every_member_anchor_and_holdings
      row = table.render.lines.grep(/src-alpha"/).first
      assert_equal '| <span id="src-alpha"></span><span id="src-alpha-words"></span>`alpha`, `alpha-words` | ' \
                   "[Alpha](https://alpha.example) | 1,000 texts (synchronized 1 July 2026) | " \
                   "{{ src[\"alpha\"].holdings }} · {{ src[\"alpha-words\"].holdings }} | CC BY 4.0 |\n", row
      assert_equal 1, table.render.scan('id="src-alpha-words"').size, "a grouped member never gets its own row"
    end

    # A source without a hand note is described from its dossier (the
    # projected site/_data/source_descriptions.yml) and credited from its
    # manifest — never "Description pending.".
    def test_a_note_less_live_source_is_described_from_its_dossier_projection
      row = table.render.lines.grep(/src-beta"/).first
      assert_equal '| <span id="src-beta"></span>`beta` | [BETA corpus](https://example.org/beta) | ' \
                   "Beta's texts, edited. A second sentence. | {{ src[\"beta\"].holdings }} | CC0 |\n", row
      assert_empty table.undescribed
      refute_match(/pending/i, table.render)
    end

    def test_a_live_source_with_neither_note_nor_description_fails_the_generation_by_name
      error = assert_raises(Nabu::Error) { table(descriptions: {}).render }
      assert_includes error.message, "beta"
      assert_equal ["beta"], table(descriptions: {}).undescribed, "folded group members are covered by their row"
    end

    def test_the_license_cell_names_a_license_label_or_the_class_in_words
      prose = FakeRegistry.new([entry("beta", license_class: "nc", license: "Site footer: non-commercial use"),
                                entry("priv", license_class: "research_private", license: "Research use on terms"),
                                entry("lead", license_class: "attribution", license: "CC BY 4.0. The record says so")])
      out = table(registry: prose, notes: {}, descriptions: { "beta" => "B.", "priv" => "P.", "lead" => "L." }).render
      assert_match(/src-beta".*\| non-commercial \|$/, out)
      assert_match(/src-priv".*\| private research only — never redistributed \|$/, out)
      assert_match(/src-lead".*\| CC BY 4\.0 \|$/, out)
    end

    def test_membership_is_exactly_the_live_public_sources_in_slug_order
      anchors = table.render.scan(/id="src-([^"]+)"/).flatten
      assert_equal %w[alpha alpha-words beta zeta], anchors
      assert_equal %w[alpha alpha-words beta zeta], table.slugs
    end

    def test_blocked_unwired_shelves_and_modules_never_render
      out = table.render
      %w[titus-x unwired local-notes pleiades].each { |slug| refute_includes out, "src-#{slug}\"" }
    end

    def test_prose_for_a_blocked_source_is_never_published_and_is_reported_orphaned
      noted = notes.merge("titus-x" => { "upstream" => "[T](https://t.example)", "contents" => "secret",
                                         "license" => "grant" })
      refute_includes table(notes: noted).render, "secret"
      assert_equal ["titus-x"], table(notes: noted).orphans
      assert_empty table.orphans
    end

    def test_a_blocked_group_member_drops_out_of_its_row_and_is_orphaned
      noted = notes.merge("zeta" => notes["zeta"].merge("with" => ["titus-x"]))
      row = table(notes: noted).render.lines.grep(/src-zeta"/).first
      refute_includes row, "titus-x"
      assert_equal ["titus-x"], table(notes: noted).orphans
    end

    def test_a_slug_noted_twice_is_an_error
      noted = notes.merge("alpha-words" => { "upstream" => "u", "contents" => "c", "license" => "l" })
      error = assert_raises(Nabu::Error) { table(notes: noted).render }
      assert_includes error.message, "alpha-words"
    end

    def test_a_note_missing_a_cell_is_an_error
      noted = notes.merge("beta" => { "upstream" => "[B](https://b.example)", "license" => "CC0" })
      error = assert_raises(Nabu::Error) { table(notes: noted).render }
      assert_includes error.message, "beta"
      assert_includes error.message, "contents"
    end

    def test_manifest_and_description_cells_escape_markdown_table_and_link_syntax
      odd = FakeRegistry.new([entry("odd", name: "A | B [draft]")])
      row = table(notes: {}, registry: odd).render.lines.grep(/src-odd"/).first
      assert_includes row, '[A \| B \[draft\]](https://example.org/odd)'
      assert_includes row, '| Odd \| texts. |'
    end

    def test_a_source_without_an_upstream_url_names_itself_unlinked
      bare = FakeRegistry.new([entry("bare", url: nil, name: "Bare corpus")])
      row = table(notes: {}, registry: bare).render.lines.grep(/src-bare"/).first
      assert_includes row, "| Bare corpus | Bare texts. |"
    end

    def test_the_rendered_include_is_marked_generated_and_binds_the_sources_data
      out = table.render
      assert_match(/\A\{% comment %\}GENERATED by `rake site:sources`/, out)
      assert_includes out, "{% assign src = site.data.sources.sources -%}"
      assert_includes out, "#{Nabu::Ops::SourcesTable::HEADER}\n|---|---|---|---|---|\n"
    end

    def test_a_note_linking_a_retired_upstream_host_is_an_error
      noted = notes.merge("zeta" => notes["zeta"].merge("upstream" => "[eBL](https://www.ebl.lmu.de/) Fragmentarium"))
      error = assert_raises(Nabu::Error) { table(notes: noted).render }
      assert_includes error.message, "zeta"
      assert_includes error.message, "ebl.badw.de"
    end

    # The feature-modules table: every public module of the registry, its
    # function: phrase linked to the upstream, the license's short label —
    # no hand-typed row, so no module can be missed and no figure go stale.
    def module_registry
      FakeRegistry.new([
                         entry("zeta"),
                         entry("pleiades", kind: "module", url: "https://pleiades.stoa.org/",
                                           license: "CC BY 3.0 (downloads page verbatim: \"cc-by\")",
                                           license_class: "attribution"),
                         entry("kr-gaiji", kind: "module", license: "Org-level grant verbatim: \"CC BY SA\"",
                                           license_class: "attribution"),
                         entry("lexica", kind: "module", license: "per lexicon on the records: A, B",
                                         license_class: "nc", url: nil),
                         entry("hidden", kind: "module", blocked: true),
                         entry("local-notes", kind: "shelf")
                       ])
    end

    def all_functions
      Nabu::Ops::ModuleFunctions.new({ "pleiades" => "ancient-world gazetteer behind nabu place",
                                       "kr-gaiji" => "Kanripo private-use glyph table",
                                       "lexica" => "lexicon bundle" })
    end

    def test_a_module_without_a_function_phrase_fails_the_generation_by_name
      error = assert_raises(Nabu::Error) { table(registry: module_registry).render_modules }
      assert_includes error.message, "kr-gaiji"
      refute_match(/not declared/, table(registry: module_registry, module_functions: all_functions).render_modules)
    end

    def test_the_modules_table_lists_every_public_module_in_slug_order
      out = table(registry: module_registry, module_functions: all_functions).render_modules
      assert_equal %w[kr-gaiji lexica pleiades], out.scan(/^\| `([^`]+)` \|/).flatten
      %w[zeta hidden local-notes].each { |slug| refute_includes out, "`#{slug}`" }
    end

    def test_a_module_row_carries_its_function_linked_and_the_license_lead
      out = table(registry: module_registry, module_functions: all_functions).render_modules
      row = out.lines.grep(/`pleiades`/).first
      assert_equal "| `pleiades` | [ancient-world gazetteer behind nabu place](https://pleiades.stoa.org/) | " \
                   "CC BY 3.0 |\n", row
    end

    def test_a_license_with_no_short_lead_falls_back_to_its_class
      out = table(registry: module_registry, module_functions: all_functions).render_modules
      gaiji = out.lines.grep(/`kr-gaiji`/).first
      assert_match(/\| attribution \|\n\z/, gaiji)
      lexica = out.lines.grep(/`lexica`/).first
      assert_match(/\| non-commercial \|\n\z/, lexica)
      refute_includes lexica, "](", "a module without an upstream URL is not linked"
    end

    def test_the_modules_include_is_marked_generated
      out = table(registry: module_registry, module_functions: all_functions).render_modules
      assert_match(/\A\{% comment %\}GENERATED by `rake site:sources`/, out)
      assert_includes out, "#{Nabu::Ops::SourcesTable::MODULES_HEADER}\n|---|---|---|\n"
    end

    def test_write_reads_the_notes_file_and_writes_the_include
      Dir.mktmpdir do |dir|
        notes_path = File.join(dir, "_data", "source_notes.yml")
        FileUtils.mkdir_p(File.dirname(notes_path))
        File.write(notes_path, "# hand-curated\n#{notes.to_yaml}")
        Nabu::Ops::SourceDescriptions.write!(dir, descriptions)
        path = Nabu::Ops::SourcesTable.load(registry: registry, site_dir: dir).write!
        assert_equal File.join(dir, "_includes", "sources_table.md"), path
        assert_equal table.render, File.read(path)
        modules = Nabu::Ops::SourcesTable.load(registry: registry, site_dir: dir,
                                               module_functions: functions).write_modules!
        assert_equal File.join(dir, "_includes", "modules_table.md"), modules
        assert_equal table.render_modules, File.read(modules)
      end
    end
  end
end
