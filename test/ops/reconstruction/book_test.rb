# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "yaml"
require "nabu/ops/reconstruction/book"

# The Reconstruction Book guard. docs/reconstruction.md is GENERATED on the
# reference instance (`rake reconstruction:book` — it reads the instance's
# grants and canonical/ attic, which public clones lack), committed, and
# byte-refreshed at the gate like site/_data. This suite therefore guards
# its SHAPE and COVERAGE from TRACKED inputs only, never a byte diff and
# never local/ or canonical/: the public_stable class is the minimal
# command path (enable all + the desk-by-desk sync over the axis vocabulary), every
# exception-class source computable from tracked inputs appears exactly
# once (a new manual/rail/restricted source turns this red until the book
# is regenerated), no blocked holding is named, every section stands,
# every non-derived capability layer has its row, and no internal id
# leaks.
class ReconstructionBookTest < Minitest::Test
  Book = Nabu::Ops::Reconstruction::Book
  SourceClass = Nabu::Ops::Reconstruction::SourceClass
  ROOT = Nabu::Config::PROJECT_ROOT
  SOURCES_PATH = File.join(ROOT, "config", "sources")
  BOOK_PATH = File.join(ROOT, Book::OUTPUT_FILE)

  SECTIONS = [
    "## 1 · Prerequisites and tools",
    "## 2 · The sister repositories",
    "## 3 · The sources, by how they come back",
    "## 4 · Derivation",
    "## 5 · Enrichments",
    "## 6 · Verification",
    "## 7 · The combined path",
    "## 8 · Moving one source to the other box"
  ].freeze

  def registry
    @registry ||= Nabu::SourceRegistry.load(SOURCES_PATH)
  end

  def committed
    @committed ||= File.read(BOOK_PATH, encoding: Encoding::UTF_8)
  end

  def capabilities
    @capabilities ||= YAML.safe_load_file(File.join(ROOT, "config", "capabilities.yml"))
  end

  def section(text, heading)
    start = text.index(heading) or flunk "missing section #{heading.inspect}"
    rest = text[(start + heading.size)..]
    stop = rest.index(/^## /) || rest.size
    rest[0, stop]
  end

  # Section 3 up to the attic paragraph: the per-class source lists.
  def class_lists(text)
    sources = section(text, SECTIONS[2])
    sources[0, sources.index(Book::ATTIC_HEADING) || sources.size]
  end

  # Headings name the class key in code (`manual`); only list lines count.
  # The axis/group vocabulary of the public_stable command path is not a
  # slug list (axis names can never equal source slugs — the load-time
  # guarantee), so it is subtracted.
  def listed_slugs(text)
    vocabulary = Nabu::AxisRegistry.load(File.join(ROOT, "config", "axes.yml")).names + %w[core signs]
    class_lists(text).lines.reject { |line| line.start_with?("#") }.join
                     .scan(/`([a-z0-9][a-z0-9-]*)`/).flatten - vocabulary
  end

  # A public-clone render: no grants, no canonical/ — tracked inputs only.
  def rendered
    @rendered ||= Dir.mktmpdir("nabu-book") do |tmp|
      classifier = SourceClass.new(sources_path: SOURCES_PATH, manual_dir: File.join(ROOT, "docs", "manual"),
                                   grants_path: File.join(tmp, "grants.yml"),
                                   canonical_dir: File.join(tmp, "canonical"))
      Book.new(registry: registry, verdicts: classifier.verdicts, capabilities: capabilities,
               tool_tasks: [["tools:embed", "Install the embed stack"], ["tools:hooks", "Install the hooks"]],
               manual_dir: File.join(ROOT, "docs", "manual"),
               census: YAML.safe_load_file(File.join(ROOT, "site", "_data", "census.yml")),
               axes: Nabu::AxisRegistry.load(File.join(ROOT, "config", "axes.yml")).names).render
    end
  end

  # --- the committed book -------------------------------------------------

  def test_committed_book_carries_every_section_in_order
    positions = SECTIONS.map { |heading| committed.index(heading) }
    missing = SECTIONS.zip(positions).reject(&:last).map(&:first)
    assert positions.all?, "docs/reconstruction.md lacks a section: #{missing}"
    assert_equal positions.sort, positions, "sections out of order"
    assert_includes committed, Book::GENERATED_NOTE
  end

  # The public_stable class is the minimal COMMAND path (owner ruling
  # 2026-11-17: never a source inventory — `enable all` + the axis/group
  # expansion cover it); only the exception classes list slugs. So the
  # coverage guard is: every public source whose class is computable from
  # TRACKED inputs alone (manual / rail_paced / restricted — grants and
  # canonical/ are box-local) appears exactly once, nothing is listed
  # twice, and nothing listed is unregistered or non-public.
  def tracked_input_listed
    @tracked_input_listed ||= Dir.mktmpdir("nabu-book-classes") do |tmp|
      SourceClass.new(sources_path: SOURCES_PATH, manual_dir: File.join(ROOT, "docs", "manual"),
                      grants_path: File.join(tmp, "grants.yml"), canonical_dir: File.join(tmp, "canonical"))
                 .verdicts.select { |verdict| %i[manual rail_paced restricted].include?(verdict.klass) }
                          .map(&:slug).select { |slug| registry[slug].public? }.sort
    end
  end

  def test_committed_book_lists_every_exception_class_source_exactly_once
    listed = listed_slugs(committed)
    public = registry.each_source.select(&:public?).map(&:slug)
    dupes = listed.tally.select { |_slug, n| n > 1 }.keys
    assert_empty dupes, "sources listed more than once across the class sections: #{dupes}"
    missing = tracked_input_listed - listed
    assert_empty missing, "docs/reconstruction.md is stale — sources missing from the class sections " \
                          "(run `rake reconstruction:book` on the reference instance): #{missing}"
    assert_empty listed - public, "the class sections name a source that is not a public registered one"
  end

  def test_committed_book_gives_the_minimal_sync_path_not_an_inventory
    stable = class_lists(committed)[/### [^\n]*`public_stable`.*?(?=^### )/m]
    refute_nil stable, "the public_stable section is missing"
    assert_includes stable, "**One source**"
    assert_includes stable, "bin/nabu enable SLUG && bin/nabu sync SLUG"
    assert_includes stable, "**One desk**"
    assert_includes stable, "bin/nabu enable korean && bin/nabu sync korean"
    assert_includes stable, "**The whole library"
    assert_includes stable, "bin/nabu enable all"
    axes = Nabu::AxisRegistry.load(File.join(ROOT, "config", "axes.yml")).names
    refute_empty axes
    axes.each { |name| assert_includes stable, "[`#{name}`](axes.md##{name})" }
    slugs = stable.scan(/`([a-z0-9][a-z0-9-]*)`/).flatten - axes - %w[core signs public_stable]
    stray = slugs.select do |slug|
      registry[slug] && !(registry[slug].blocked? || registry[slug].grant_required? ||
                                             registry[slug].credentials)
    end
    assert_empty stray, "the public_stable section lists ungated sources instead of the command path: #{stray}"
  end

  # `sync --all` runs only the automatic-policy sources; manual- and
  # frozen-policy sources come back by name or by desk. Every wired source
  # belongs to a desk, so the whole-library route is the desks together.
  def test_the_whole_library_route_re_acquires_by_desk
    stable = class_lists(rendered)[/### [^\n]*`public_stable`.*?(?=^### )/m]
    axes = Nabu::AxisRegistry.load(File.join(ROOT, "config", "axes.yml")).names

    assert_includes stable, "bin/nabu sync --axis #{axes.join(',')}"
    refute_match(%r{^bin/nabu sync --all$}, stable, "sync --all is never the whole-library route")
    auto = registry.each_source.count { |e| e.source? && e.wired && e.sync_policy == "auto" }
    assert_includes stable, "`sync --all` runs only the #{auto} automatic-policy sources"
    orphans = registry.each_source.select { |e| e.source? && e.wired && e.axes.empty? }.map(&:slug)
    assert_empty orphans, "a wired source on no desk would be missed by the desk route"
  end

  def test_the_combined_path_carries_by_flag_and_restores_attics_after_the_first_sync
    combined = section(rendered, SECTIONS[6])

    assert_includes combined, "paced-crawl trees — every source whose adapter declares a crawl schedule, " \
                              "whatever its class"
    assert_includes combined, "manual-drop trees — every source with a manual recipe, whatever its class"
    assert_match(%r{`\.attic/` subtrees .*after .*first sync}m, combined)
    assert_includes combined, "it finds the export on the mounted drive and checks the drive's copy"
    assert_match(/pid files and stop flags/, combined)
    assert_match(/run cards .* approvals/m, combined)
  end

  def test_committed_book_names_no_blocked_holding
    blocked = registry.each_source.select(&:blocked?).map(&:slug)
    refute_empty blocked, "the registry carries grant-gated blocked sources"
    named = blocked.select { |slug| committed.match?(/(?<![a-z0-9-])#{Regexp.escape(slug)}(?![a-z0-9-])/) }
    assert_empty named, "blocked holdings never appear on a public surface"
    unlisted = committed.scan(/plus (\d+) not listed/).flatten.sum(&:to_i)
    assert_equal blocked.size, unlisted, "the class sections must count every blocked holding, unnamed"
  end

  def test_committed_book_has_a_row_for_every_non_derived_layer
    rows = section(committed, SECTIONS[4]).scan(/^\| `([a-z_]+)` \|/).flatten
    expected = capabilities.fetch("layers").reject { |_name, layer| layer["cost"] == "derived" }.keys
    assert_equal expected.sort, rows.sort, "the enrichments table and config/capabilities.yml disagree"
  end

  def test_committed_book_carries_the_attic_list
    attic = section(committed, SECTIONS[2])[/#{Regexp.escape(Book::ATTIC_HEADING)}.*\z/m]
    refute_nil attic, "the attic paragraph is missing"
    assert_match(/no re-fetch restores/, attic)
  end

  def test_committed_book_names_every_sister_repository
    sisters = section(committed, SECTIONS[1])
    Book.sister_entries(registry).each do |entry|
      assert_includes sisters, "`#{entry.slug}`"
      assert_includes sisters, entry.manifest.upstream_url
    end
  end

  def test_committed_book_carries_no_internal_ids
    [committed, rendered].each do |text|
      # The numero sign, spelled as its codepoint (this file is a tracked
      # surface too); the day-part and grant screens run over the committed
      # book in test/public_hygiene_test.rb.
      refute_match(/\u2116/, text, "internal register ids never appear")
      refute_match(/\b[QRT]-?\d+\b/, text, "internal queue/register/thread ids never appear")
      refute_match(/\bP\d{2,3}\b/, text, "phase narrative never appears")
    end
  end

  # --- the generator --------------------------------------------------------

  def test_every_sister_has_its_seam
    sisters = Book.sister_entries(registry).map(&:slug).sort
    assert_equal %w[edubba-overlay nabu-data nabu-lects nabu-places], sisters
    assert_equal sisters, Book::SISTER_SEAMS.keys.sort, "every sister repository needs its seam named"
  end

  def test_public_clone_render_covers_the_exception_classes_and_hides_blocked_ones
    listed = listed_slugs(rendered)
    assert_empty tracked_input_listed - listed
    assert_includes rendered, "plus 13 not listed"
  end

  def test_render_lists_tool_tasks_and_tool_recipes_but_no_source_recipe_as_a_tool
    tools = section(rendered, SECTIONS[0])
    assert_includes tools, "`rake tools:embed` — Install the embed stack"
    assert_includes tools, "manual/embed-venv.md"
    refute_includes tools, "manual/achemenet.md", "a source recipe is not a tool recipe"
    refute_includes tools, "manual/README.md"
    refute_match(/\(P\d/, tools, "recipe titles carry no phase tags")
  end

  def test_render_states_census_figures_from_the_census_file
    census = YAML.safe_load_file(File.join(ROOT, "site", "_data", "census.yml"))
    verification = section(rendered, SECTIONS[5])
    assert_includes verification, census.fetch("documents_display")
    assert_includes verification, census.fetch("as_of")
    assert_includes verification, "reconstruct verify", "the verification section names the probe card"
    assert_includes verification, "reconstruct plan", "and the plan card"
  end

  def test_combined_path_teaches_the_strategy_and_points_at_the_card
    combined = section(committed, SECTIONS[6])
    assert_includes combined, "reconstruct backupset"
    assert_includes combined, "`local/` whole"
    assert_includes combined, ".attic/"
    assert_includes combined, "--export /Volumes/Drive/nabu"
    assert_includes combined, "reconstruct check"
    assert_includes combined, "verify --against"
    assert_includes combined, "Restore order,"
    minutes = Nabu::Ops::Reconstruction::BackupSet::HUGE_SYNC_SECONDS / 60
    assert_includes combined, "at or past #{minutes} minutes", "the threshold prose tracks the constant"
    refute_match(/`[a-z0-9-]+-[a-z0-9-]+`,/, combined, "no source inventory creeps into the strategy section")
  end

  # The receiving half of a box transfer is one command, never a hand
  # sequence of copies and checks.
  def test_moving_one_source_receives_with_one_command
    [rendered, committed].each do |text|
      moving = section(text, SECTIONS[7])
      assert_includes moving, "bin/nabu reconstruct receive --scope SLUG"
      assert_includes moving, "bin/nabu reconstruct backupset --scope SLUG --export /Volumes/Drive/nabu"
      refute_match(/\bDEST\b/, moving, "no placeholder the operator must carry between boxes")
      refute_includes moving, "rsync", "no hand copy on the receiving box"
      refute_includes moving, "bin/nabu enable SLUG", "receive enables the source itself"
    end
  end

  # The whole library is received by one command too: the Book's restore
  # order for a `--whole` copy names it, never a hand rsync.
  def test_the_whole_library_restores_with_one_receive_command
    [rendered, committed].each do |text|
      combined = section(text, SECTIONS[6])
      whole = combined[/The whole library travels.*?(?=\n\n)/m]
      refute_nil whole, "the whole-library paragraph"
      assert_includes whole, "`bin/nabu reconstruct backupset --whole --export /Volumes/Drive/nabu`"
      assert_includes whole, "`bin/nabu reconstruct receive`, with no argument"
      refute_match(/\bDEST\b/, combined, "no placeholder the operator must carry between boxes")
      assert_includes whole, "`bundle exec rake tools:embed tools:hooks`"
      assert_includes whole, "`bin/nabu reconstruct verify --against reconstruction-manifest.yml --strict`"
      assert_includes whole, "working notes, `.docs/`, when present"
    end
  end

  def test_manual_class_links_each_recipe
    manual = rendered[/^### .*`manual`.*?(?=^### )/m]
    refute_nil manual
    assert_includes manual, "[`achemenet`](manual/achemenet.md)"
    assert_includes manual, "manual/ivdnt-corpora.md", "a multi-source acquisition recipe rides the manual class"
    refute_includes section(rendered, SECTIONS[0]), "manual/ivdnt-corpora.md"
  end
end
