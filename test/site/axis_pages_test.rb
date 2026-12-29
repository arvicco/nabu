# frozen_string_literal: true

require "test_helper"

# The registry-drift guard for the per-axis SITE pages (P37-9 — the site
# rendition of the research desks, one committed Jekyll page each at
# /axis/<name>/, plus the /axis/ index). These pages are GENERATED from the
# live registry by `rake site:axes` (Nabu::Ops::AxisPages), never
# hand-maintained: this test pins every rendered REGISTRY fact — persona,
# desc, and the member slug list — to Nabu::AxisRegistry / SourceRegistry, so
# a config change with no page regeneration fails the gate (the
# test/docs/axes_page_test.rb precedent, now over 18 files + the index).
#
# It does NOT pin the HOLDINGS counts: those are read live from the catalog
# and carry an as-of date, so they drift by design between regenerations and
# stay honest without a gate. What is pinned is the shape of the map, not the
# census numbers inside it.
class AxisPagesTest < Minitest::Test
  ROOT = Nabu::Config::PROJECT_ROOT
  AXIS_DIR = File.join(ROOT, "site", "axis")

  # The reverse-funnel pointer (P39-r2): one verbatim, identical line on every
  # desk page and the /axis/ index, sending a newcomer back to the Quickstart.
  QUICKSTART_POINTER =
    "New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) " \
    "sets up the library in minutes."

  def registry
    @registry ||= Nabu::SourceRegistry.load(File.join(ROOT, "config", "sources"))
  end

  def axes
    registry.axes
  end

  def page_path(name)
    File.join(AXIS_DIR, "#{name}.md")
  end

  # The body of one axis page below its YAML front matter.
  def body(name)
    md = File.read(page_path(name))
    md.sub(/\A---\n.*?\n---\n/m, "")
  end

  # The front-matter block of one axis page.
  def front_matter(name)
    File.read(page_path(name))[/\A---\n(.*?)\n---\n/m, 1]
  end

  # The member slugs backticked in the "## The shelves" table, in row order.
  # The section closes at the next heading or, where it is the page's last
  # section, at the footer's rule.
  def table_slugs(name)
    section = body(name)[/^## The shelves\n(.*?)(?=^## |^---\s*$)/m, 1]
    refute_nil section, "#{name}: expected a '## The shelves' section closed by a heading or the footer rule"
    section.lines.filter_map { |line| line[/^\|\s*`([^`]+)`\s*\|/, 1] }
  end

  def test_every_axis_has_a_page_with_the_right_permalink
    axes.each_axis do |axis|
      assert_path_exists page_path(axis.name), "expected site/axis/#{axis.name}.md — run `rake site:axes`"
      assert_includes front_matter(axis.name), "permalink: /axis/#{axis.name}/",
                      "#{axis.name}: the page must declare permalink /axis/#{axis.name}/"
    end
  end

  def test_each_page_pins_persona_and_desc_verbatim_to_the_registry
    axes.each_axis do |axis|
      body = body(axis.name)
      persona = body[/^> (.+)$/, 1]
      assert_equal axis.persona, persona&.strip,
                   "#{axis.name}: the persona blockquote must be VERBATIM from config/axes.yml (regenerate)"

      # The desc is the first content paragraph after the persona blockquote,
      # before the first '## ' section.
      lead = body[/\A(.*?)(?=^## )/m, 1]
      desc = lead.lines.map(&:chomp).reject { |l| l.strip.empty? || l.start_with?(">") }.first
      assert_equal axis.desc, desc,
                   "#{axis.name}: the membership-rationale paragraph must be VERBATIM from config/axes.yml"
    end
  end

  def test_each_page_pins_the_member_slug_list_to_the_registry
    axes.each_axis do |axis|
      assert_equal registry.public_axis_members(axis.name), table_slugs(axis.name),
                   "#{axis.name}: the shelves table's member slugs must equal " \
                   "SourceRegistry#public_axis_members — blocked grant-gated rows " \
                   "(availability: blocked) are not advertised publicly, in order " \
                   "(regenerate with `rake site:axes`)"
    end
  end

  # P44-r3a: an axis with a blocked (grant-gated private) member carries the
  # honesty footnote below the (public-only) shelves table; an axis with none
  # must NOT carry it. Pinned to the registry so a new blocked source without a
  # page regeneration fails the gate.
  FOOTNOTE = "Private research materials are not listed."

  def test_blocked_member_axes_carry_the_footnote_and_others_do_not
    axes.each_axis do |axis|
      has_blocked = !registry.blocked_axis_members(axis.name).empty?
      body = body(axis.name)
      if has_blocked
        assert_includes body, FOOTNOTE,
                        "#{axis.name}: has a blocked member — the page must carry the " \
                        "private-materials footnote (regenerate with `rake site:axes`)"
      else
        refute_includes body, FOOTNOTE,
                        "#{axis.name}: has no blocked member — the page must NOT carry the footnote"
      end
    end
  end

  # The excluded blocked slugs never appear in any public shelves table.
  def test_blocked_members_never_appear_in_a_shelves_table
    axes.each_axis do |axis|
      registry.blocked_axis_members(axis.name).each do |slug|
        refute_includes table_slugs(axis.name), slug,
                        "#{axis.name}: blocked source #{slug} must not be listed in the public shelves table"
      end
    end
  end

  # The index tiers on the desk pages: a print-tier member's row names its
  # tier (a reader sees why a plain search on the desk leaves it out); a
  # core member's row never does.
  def test_shelf_rows_name_the_print_tier
    seen = 0
    axes.each_axis do |axis|
      body(axis.name).lines.each do |line|
        slug = line[/^\|\s*`([^`]+)`\s*\|/, 1]
        next unless slug && registry[slug]&.source?

        if registry[slug].print_tier?
          seen += 1
          assert_includes line, "print tier", "#{axis.name}: #{slug}'s row names its tier"
        else
          refute_includes line, "print tier", "#{axis.name}: #{slug} is in the core"
        end
      end
    end
    assert_operator seen, :>, 0, "the desks list print-tier sources"
  end

  # No STALE pages: a site/axis/*.md file with no matching axis (a renamed or
  # removed desk left behind) fails until it is regenerated/removed.
  def test_no_orphan_axis_pages
    on_disk = Dir.glob(File.join(AXIS_DIR, "*.md")).map { |p| File.basename(p, ".md") } - %w[index]
    assert_equal axes.each_axis.map(&:name).sort, on_disk.sort,
                 "site/axis/*.md must be exactly the registry's axes plus index — run `rake site:axes`"
  end

  # The Quickstart pointer rides every desk page, ahead of the shelves table
  # (so it never displaces the registry-pinned desc line above it).
  def test_each_page_carries_the_quickstart_pointer_before_the_shelves
    axes.each_axis do |axis|
      body = body(axis.name)
      assert_includes body, QUICKSTART_POINTER,
                      "#{axis.name}: the page must carry the Quickstart pointer (regenerate with `rake site:axes`)"
      pointer_at = body.index(QUICKSTART_POINTER)
      shelves_at = body.index("## The shelves")
      assert pointer_at < shelves_at,
             "#{axis.name}: the Quickstart pointer must sit before the '## The shelves' heading"
    end
  end

  # A desk's hand-named main holdings (`holdings:` in the fragments file)
  # name only that desk's public members — a renamed or moved source fails
  # here instead of silently dropping out of the lead.
  def test_curated_main_holdings_name_the_desks_own_public_members
    fragments = YAML.safe_load_file(File.join(AXIS_DIR, "_fragments.yml"))
    axes.each_axis do |axis|
      curated = fragments.dig(axis.name, "holdings") or next
      assert_empty curated - registry.public_axis_members(axis.name),
                   "#{axis.name}: every curated main holding is a public member of the desk"
    end
  end

  # Each desk's hand-written walk-throughs (site/_includes/desk_examples/)
  # belong to a registered desk.
  def test_desk_walk_through_includes_belong_to_registered_desks
    dir = File.join(ROOT, "site", "_includes", "desk_examples")
    names = Dir.glob(File.join(dir, "*.md")).map { |path| File.basename(path, ".md") }
    assert_empty names - axes.each_axis.map(&:name), "a desk_examples include with no desk"
  end

  # ---- the /axis/ index (the site rendition of docs/axes.md) --------------

  def index_body
    File.read(File.join(AXIS_DIR, "index.md")).sub(/\A---\n.*?\n---\n/m, "")
  end

  # The index's desk-list heading, derived from the LIVE registry count via
  # the generator's own word-number rule ("## The twenty-one desks") — never
  # an era-bound literal, so minting an axis cannot silently stale this test.
  def desks_heading
    count = axes.size
    word = Nabu::Ops::AxisPages::WORD_NUMBERS.fetch(count) { count.to_s }
    "## The #{word} desks"
  end

  # [[name, block-body], …] split on the ### axis headings under the desk-list
  # heading.
  def index_blocks
    section = index_body[/^#{Regexp.escape(desks_heading)}\n(.*?)(?=^---\s*$)/m, 1]
    refute_nil section, "the /axis/ index must carry a '#{desks_heading}' section"
    section.scan(/^### (.+?)\n(.*?)(?=^### |\z)/m)
  end

  def test_index_headings_match_the_registry_names_in_order
    assert_path_exists File.join(AXIS_DIR, "index.md"), "expected site/axis/index.md — run `rake site:axes`"
    page_names = index_blocks.map { |name, _| name.strip }
    assert_equal axes.each_axis.map(&:name), page_names,
                 "the /axis/ index desk headings must be exactly the AxisRegistry names, in ratified order"
  end

  def test_index_carries_the_quickstart_pointer_before_the_desk_list
    body = index_body
    assert_includes body, QUICKSTART_POINTER,
                    "the /axis/ index must carry the Quickstart pointer (regenerate with `rake site:axes`)"
    assert body.index(QUICKSTART_POINTER) < body.index(desks_heading),
           "the /axis/ index pointer must sit before the '#{desks_heading}' heading"
  end

  def test_index_pins_each_persona_verbatim_and_links_the_page
    blocks = index_blocks.to_h { |name, block| [name.strip, block] }
    axes.each_axis do |axis|
      block = blocks.fetch(axis.name) { flunk "the /axis/ index has no '### #{axis.name}' block" }
      persona = block[/^> (.+)$/, 1]
      assert_equal axis.persona, persona&.strip,
                   "#{axis.name}: the index persona must be VERBATIM from config/axes.yml"
      assert_includes block, "/axis/#{axis.name}/",
                      "#{axis.name}: the index block must link to /axis/#{axis.name}/"
    end
  end

  # The field finder (the newcomer review): before the desk list, one row
  # per desk — the field, its languages, its main holdings and a command to
  # try, every command a real one, never a placeholder.
  def test_index_opens_with_a_field_finder_row_per_desk
    body = index_body
    finder = body[/^## Field finder\n(.*?)(?=^## )/m, 1]
    refute_nil finder, "the /axis/ index carries a '## Field finder' section"
    assert_operator body.index("## Field finder"), :<, body.index(desks_heading), "the finder precedes the desk list"
    rows = finder.lines.select { |line| line.start_with?("| [") }
    assert_equal axes.each_axis.map(&:name), rows.map { |row|
      row[%r{/axis/([\w-]+)/}, 1]
    }, "one row per desk, in order"
    commands = Nabu::CLI.all_commands.keys.map { |name| name.tr("_", "-") }
    rows.each do |row|
      cells = row.gsub(/\{\{.*?\}\}/, "URL").split(" | ")
      assert_equal 4, cells.size, "four cells: #{row}"
      command = row[/`nabu ([\w-]+)[^`]*`/, 1]
      assert_includes commands, command, "a real command to try: #{row}"
      refute_match(/\b(WORD|QUERY|LEMMA|URN|CODE|NAME)\b/, cells.last, "no placeholder in the command: #{row}")
    end
  end

  # The newcomer review's "disk and time per desk": each index block states
  # the desk's size and measured sync time, read from the generated
  # sources.yml desk rows through Liquid (never a typed figure).
  def test_index_states_each_desks_size_and_sync_time_from_data
    blocks = index_blocks.to_h { |name, block| [name.strip, block] }
    desks = YAML.safe_load_file(File.join(ROOT, "site", "_data", "sources.yml")).fetch("desks")
    axes.each_axis do |axis|
      block = blocks.fetch(axis.name)
      assert_includes block, %(site.data.sources.desks["#{axis.name}"]), "#{axis.name}: the size line reads the data"
      refute_match(/\d{1,3}(,\d{3})+/, block, "#{axis.name}: no typed figure in the index block")
      assert desks.key?(axis.name), "sources.yml carries the #{axis.name} desk row"
    end
  end

  # P44-4: every axis with curated MCP examples (site/axis/_mcp.yml — the one
  # hand-curated home, live-verified) renders an "## Ask your model" block
  # carrying each example's ask + call verbatim; an axis without curated
  # examples renders no such heading. The drift guard: edit _mcp.yml →
  # regenerate, or the gate fails.
  def test_mcp_examples_project_from_the_curated_home
    examples = YAML.safe_load_file(File.join(AXIS_DIR, "_mcp.yml"))
    axes.each_axis do |axis|
      entries = examples.dig(axis.name, "mcp")
      page = body(axis.name)
      if entries.nil? || entries.empty?
        refute_includes page, "## Ask your model", "#{axis.name}: no curated examples, no block"
      else
        assert_includes page, "## Ask your model", "#{axis.name}: curated examples must render"
        entries.each do |entry|
          assert_includes page, entry.fetch("ask"), "#{axis.name}: the ask renders verbatim"
          assert_includes page, entry.fetch("call"), "#{axis.name}: the call renders verbatim"
        end
      end
    end
  end
end
