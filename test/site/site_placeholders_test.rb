# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Site
  # No placeholder reaches the public site (owner ruling 2026-12-26: a
  # half-made page fails the work instead of proceeding to the gate). The
  # scan reads the tracked sources — every page, include and data file —
  # so it needs no Jekyll build; `rake site:check` runs the same scan.
  class SitePlaceholdersTest < Minitest::Test
    SITE = File.join(Nabu::Config::PROJECT_ROOT, "site")

    def scan(dir) = Nabu::Ops::SitePlaceholders.new(site_dir: dir).findings

    def test_the_committed_site_carries_no_placeholder_and_no_absent_cell
      findings = scan(SITE)
      assert_empty findings, "placeholders or absent cells on the public site — fill them from what the " \
                             "library holds (dossiers, manifests, function: phrases), never allowlist an " \
                             "unfilled cell:\n  " +
                             findings.map { |f| "#{f.path}:#{f.line} #{f.reason} — #{f.text[0, 120]}" }.join("\n  ")
    end

    def test_the_scan_covers_pages_includes_and_data
      files = Nabu::Ops::SitePlaceholders.new(site_dir: SITE).files
      %w[sources.md _includes/sources_table.md _includes/modules_table.md _data/source_descriptions.yml
         _data/source_notes.yml _data/sources.yml axis/_fragments.yml llms.txt].each do |rel|
        assert_includes files, rel
      end
      refute_includes files, "MAINTENANCE.md", "the maintenance contract is not published"
    end

    def test_every_allowlist_entry_still_matches_a_line_and_carries_its_reason
      Nabu::Ops::SitePlaceholders::ALLOWLIST.each do |path, fragment, reason|
        assert_includes File.read(File.join(SITE, path)), fragment, "stale allowlist entry for #{path}"
        refute_empty reason.to_s.strip, "every allowlisted line carries its reason"
      end
    end

    def with_site(files)
      Dir.mktmpdir("site-placeholders") do |dir|
        files.each do |rel, body|
          path = File.join(dir, rel)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, body)
        end
        yield dir
      end
    end

    def test_stock_placeholder_words_are_found
      page = "# Page\n\nDescription pending.\nTODO write this.\nComing soon.\nfunction not declared\n" \
             "Lorem ipsum.\nnothing held yet\nNo content held\n"
      with_site("page.md" => page) do |dir|
        reasons = scan(dir).map(&:line)
        assert_equal (3..9).to_a, reasons.uniq.sort
      end
    end

    def test_absent_cells_and_name_echoes_in_tables_are_found_but_links_are_credits
      table = "| Source | What | Count |\n|---|---|---|\n| `a` | — | 3 |\n| `b` | | 4 |\n| `c` | n/a | 1 |\n" \
              "| `d` | unknown | 0 |\n| ZETA | Zeta | 2 |\n| HDIC | [HDIC](https://example.org) | 5 |\n" \
              "| `e` | Real words | 7 |\n"
      with_site("_includes/table.md" => table) do |dir|
        lines = scan(dir).map(&:line).uniq.sort
        assert_equal [3, 4, 5, 6, 7], lines
      end
    end

    def test_empty_prose_fields_in_data_files_are_found
      data = "a:\n  description: ''\n  holdings: \"—\"\n  name: Alpha\nb:\n  contents: Real text.\n"
      with_site("_data/x.yml" => data) do |dir|
        texts = scan(dir).map(&:text)
        assert_equal 2, texts.size
        assert(texts.any? { |t| t.start_with?("a.description") })
        assert(texts.any? { |t| t.start_with?("a.holdings") })
      end
    end
  end
end
