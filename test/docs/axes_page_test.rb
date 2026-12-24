# frozen_string_literal: true

require "test_helper"

# The registry-drift guard for docs/axes.md (P35-3, D35-e — the PUBLIC atlas
# of the research axes). docs/axes.md is written FROM the live registry, never
# hand-duplicated: this test parses the page's "## The desks" section and pins
# every rendered fact to Nabu::AxisRegistry / SourceRegistry, so the page can
# never silently drift from config/axes.yml + config/sources/.
#
# What it parses (the deterministic page format the page commits to):
#   ### <axis-name>        — one H3 heading per desk, in ratified file order
#   > <persona>            — the persona blockquote, VERBATIM
#   <desc>                 — the membership-rationale paragraph, VERBATIM
#   **Members** (N): `a`, `b`, …   — the backticked member slugs, in order
#
# What it pins: the axis heading list == AxisRegistry names in order; each
# persona and desc == the registry definition verbatim; each member-slug list
# and its count == SourceRegistry#public_axis_members (P44-r3a: the PUBLIC atlas
# excludes grant-gated private-research rows — availability: blocked — the same
# way the site axis pages do). It reads the SHIPPED config
# (Nabu::Config::PROJECT_ROOT), so a config change with no page update is red.
class AxesPageTest < Minitest::Test
  ROOT = Nabu::Config::PROJECT_ROOT
  PAGE = File.join(ROOT, "docs", "axes.md")

  def registry
    @registry ||= Nabu::SourceRegistry.load(File.join(ROOT, "config", "sources"))
  end

  # The "## The desks" section body — from that heading to the next H2.
  def desks_section
    md = File.read(PAGE)
    body = md[/^## The desks\n(.*?)(?=^## )/m, 1]
    refute_nil body, "docs/axes.md must carry a '## The desks' section closed by a following '## ' heading"
    body
  end

  # [[name, block-body], …] in page order, split on the H3 axis headings.
  def parsed_blocks
    desks_section.scan(/^### (.+?)\n(.*?)(?=^### |\z)/m)
  end

  def test_axis_headings_match_the_registry_names_in_order
    page_names = parsed_blocks.map { |name, _| name.strip }
    assert_equal registry.axes.each_axis.map(&:name), page_names,
                 "the ### desk headings must be exactly the AxisRegistry names, in ratified (file) order"
  end

  # Every desk is checked before the test fails: one stale desk must not
  # hide the others, so each mismatch is collected and all are reported.
  def test_each_desk_pins_persona_desc_and_members_to_the_registry
    blocks = parsed_blocks.to_h { |name, body| [name.strip, body] }
    problems = registry.axes.each_axis.flat_map { |axis| desk_problems(axis, blocks[axis.name]) }
    assert problems.empty?, "docs/axes.md drifted from the registry in #{problems.size} place(s):\n" \
                            "#{problems.join("\n")}"
  end

  def test_a_stale_desk_does_not_hide_the_others
    axes = registry.axes.each_axis.first(2)
    blocks = axes.to_h { |axis| [axis.name, "> #{axis.persona}\n\n#{axis.desc}\n\n**Members** (0):\n"] }
    stale = axes.reject { |axis| registry.public_axis_members(axis.name).empty? }
    assert_equal 2, stale.size, "both sampled desks hold members, so both blocks are stale"
    problems = axes.flat_map { |axis| desk_problems(axis, blocks[axis.name]) }
    stale.each { |axis| assert(problems.any? { |p| p.start_with?("#{axis.name}: the member slug list") }) }
  end

  private

  # The mismatches of one desk block against the registry, as messages.
  def desk_problems(axis, body)
    return ["docs/axes.md has no '### #{axis.name}' block"] if body.nil?

    problems = []
    persona = body[/^> (.+)$/, 1]
    unless axis.persona == persona&.strip
      problems << "#{axis.name}: the persona blockquote must be VERBATIM from config/axes.yml"
    end

    members_line = body[/^\*\*Members\*\*[^:\n]*:(.*)$/, 1]
    return problems << "#{axis.name}: expected a '**Members** (N): …' line" if members_line.nil?

    expected = registry.public_axis_members(axis.name)
    page_slugs = members_line.scan(/`([^`]+)`/).flatten
    unless expected == page_slugs
      problems << "#{axis.name}: the member slug list must equal SourceRegistry#public_axis_members " \
                  "(blocked grant-gated rows are not advertised publicly), in order — missing " \
                  "#{(expected - page_slugs).inspect}, extra #{(page_slugs - expected).inspect}"
    end

    count = body[/^\*\*Members\*\*\s*\((\d+)\):/, 1]
    unless expected.size.to_s == count
      problems << "#{axis.name}: the '(N)' member count must match the (public) slug list " \
                  "(#{expected.size}, the page says #{count.inspect})"
    end

    # The desc paragraph: the block's one content line that is neither the
    # persona blockquote nor the Members line — pinned verbatim.
    desc = body.lines.map(&:chomp).reject do |line|
      line.strip.empty? || line.start_with?(">") || line.start_with?("**Members**")
    end
    unless [axis.desc] == desc
      problems << "#{axis.name}: the membership-rationale paragraph must be VERBATIM from config/axes.yml"
    end
    problems
  end
end
