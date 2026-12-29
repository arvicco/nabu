# frozen_string_literal: true

require "date"
require "yaml"

module Nabu
  module Ops
    # The per-axis site-page generator (P37-9, `rake site:axes`). Writes one
    # committed Jekyll page per research axis (site/axis/<name>.md, permalink
    # /axis/<name>/) plus the /axis/ index — the site rendition of
    # docs/axes.md. Every page is a PROJECTION of the live registry
    # (config/axes.yml + config/sources/) merged with a HAND-CURATED
    # fragments file (site/axis/_fragments.yml — recipes, display notes, the
    # desk's instruments) that this generator READS and NEVER writes.
    #
    # Two kinds of fact ride each page, with different honesty rules:
    #   * REGISTRY facts (persona, desc, member slug list) are pinned to the
    #     live registry by test/site/axis_pages_test.rb — a registry change
    #     with no page regeneration fails the gate (the docs/axes.md
    #     precedent, now over 18 files + the index).
    #   * HOLDINGS counts (documents/passages/entries) are read live from the
    #     catalog and stamped with an AS-OF DATE, so they stay honest between
    #     regenerations and are never pinned (they drift by design). A source
    #     with nothing synced says so; a feature module (kind: module, no
    #     documents by design) states its declared function instead.
    #
    # The catalog is opened READ-ONLY; a missing catalog is not an error (the
    # holdings cells read "not built in this checkout"), so the generator runs
    # in a fresh worktree and against a live, actively-written db alike.
    class AxisPages
      Result = Data.define(:path, :axis)

      WORD_NUMBERS = %w[zero one two three four five six seven eight nine ten eleven twelve
                        thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty
                        twenty-one twenty-two twenty-three twenty-four twenty-five].freeze

      # The footnote line rendered ONLY on axis pages with ≥1 blocked member
      # (P44-r3a): grant-gated private research materials are excluded from the
      # member table and holdings above, so the page says so honestly.
      BLOCKED_FOOTNOTE = "Private research materials are not listed."

      # Language codes shown by the desks' languages line before the "… and
      # N more" tail — the `nabu axis` card's compact cap, mirrored (the
      # house render-cap rule, P48-r3).
      LANGUAGES_ITEMS = 10

      # Pack-spillover codes shown in the labelled tail before its own
      # "… and N more" (the tail is context, not the desk's headline).
      SPILLOVER_ITEMS = 5

      # Sources named by the lead's main-holdings line.
      MAIN_HOLDINGS_ITEMS = 5

      # Languages and holdings named per desk by the index's field finder.
      FINDER_ITEMS = 3

      # One desk's live language holdings: +list+ is every [code, count]
      # over the desk's public members (holdings descending); +proper+ the
      # codes some NON-multilingual member holds; +packs+ the desk's
      # multilingual (whole-source pack) members.
      DeskLanguages = Data.define(:list, :proper, :packs) do
        def desk_proper = list.select { |pair| proper.include?(pair.first) }
        def spillover = list.reject { |pair| proper.include?(pair.first) }
      end

      # +fulltext_path+ (P105-5a) feeds the lemma shelf's holdings cell
      # (tier-silver rows live in the fulltext db); nil or absent file
      # degrades that one cell to its honest sync status.
      # +module_functions+ (ModuleFunctions): each feature module's
      # declared function phrase, printed in its holdings cell.
      # +examples_dir+: the hand-written walk-throughs, one include per desk
      # (site/_includes/desk_examples/<name>.md). The generator only checks
      # which exist and pulls each in with a Jekyll include; it never
      # writes them. nil means no walk-throughs.
      def initialize(registry:, fragments_path:, output_dir:, catalog_path:,
                     fulltext_path: nil, as_of: Date.today, module_functions: ModuleFunctions.new,
                     examples_dir: nil)
        @registry = registry
        @examples_dir = examples_dir
        @module_functions = module_functions
        @axes = registry.axes
        @fragments = load_fragments(fragments_path)
        @fragments_path = fragments_path
        @output_dir = output_dir
        @catalog_path = catalog_path
        @fulltext_path = fulltext_path
        @as_of = as_of
      end

      # A source's name for a desk page's lead: the head of its manifest
      # name, before any parenthesis, dash or colon subtitle ("ERAB — Eesti
      # regilaulude andmebaas (…)" → "ERAB"; "rKTs Kanjur e-texts: the Lhasa
      # and Lithang Kanjur (…)" → "rKTs Kanjur e-texts"). The parenthesis
      # goes first, so a dash inside one never leaves half of it behind;
      # the table of shelves below carries the full name.
      def self.short_name(name)
        head = name.split(/\s+\(/, 2).first.split(/\s+[—–]\s+/, 2).first.split(/:\s+/, 2).first.strip
        head.empty? ? name.strip : head
      end

      # Render and WRITE every page (18 axis pages + the /axis/ index). Returns
      # the list of Results in ratified order (index last).
      def generate!
        require "fileutils"
        FileUtils.mkdir_p(@output_dir)
        census, language_holdings = read_catalog
        results = @axes.each_axis.map do |axis|
          path = File.join(@output_dir, "#{axis.name}.md")
          File.write(path, render_axis(axis, census, language_holdings))
          Result.new(path: path, axis: axis.name)
        end
        index_path = File.join(@output_dir, "index.md")
        File.write(index_path, render_index(census, language_holdings))
        results + [Result.new(path: index_path, axis: nil)]
      end

      private

      # The curated fragments file: a mapping of axis name => { instruments,
      # recipes, display, blurb } plus a top-level `kinds:` slug => holds-label
      # override map. A missing file is a valid empty curation (the pages then
      # carry only the generic quartet and derived holds-kinds).
      def load_fragments(path)
        return {} unless File.exist?(path)

        data = YAML.safe_load_file(path) || {}
        raise ValidationError, "axis fragments must be a mapping, got #{data.class}" unless data.is_a?(Hash)

        data
      end

      def kinds_overrides
        @fragments.fetch("kinds", nil) || {}
      end

      def fragment(axis_name)
        @fragments.fetch(axis_name, nil) || {}
      end

      # Open the catalog READ-ONLY once and take both live projections — the
      # content census (one row per source) and the per-desk language
      # holdings (P48-r3, the `nabu axis` languages line: doc-or-entry
      # counts over each desk's PUBLIC members, holdings descending) — or
      # [nil, nil] when no catalog exists in this checkout. Tolerates the
      # live db's locks via the store's busy timeout.
      def read_catalog
        return [nil, nil] unless File.exist?(@catalog_path)

        catalog = Nabu::Store.connect(@catalog_path, readonly: true)
        Nabu::Store.setup!(catalog)
        if @fulltext_path && File.exist?(@fulltext_path)
          fulltext = Nabu::Store.connect_fulltext(@fulltext_path, readonly: true)
        end
        census = Nabu::Query::List.new(catalog: catalog, fulltext: fulltext)
                                  .census.to_h { |row| [row.slug, row] }
        info = Nabu::Query::LanguageInfo.new(catalog: catalog)
        holdings = @axes.each_axis.to_h do |axis|
          [axis.name, desk_languages(info, @registry.public_axis_members(axis.name))]
        end
        [census, holdings]
      ensure
        fulltext&.disconnect
        catalog&.disconnect
      end

      # Desk-proper vs pack spillover: a code is desk-proper when some
      # member that is NOT a multilingual pack (the registry's
      # `multilingual: true` marker) holds it; the rest arrive only with a
      # whole-source pack's other languages.
      def desk_languages(info, members)
        packs = members.select { |slug| @registry.multilingual?(slug) }
        proper = info.language_holdings_for(members - packs).map(&:first)
        DeskLanguages.new(list: info.language_holdings_for(members), proper: proper.to_set, packs: packs)
      end

      # ---- page rendering -------------------------------------------------

      def render_axis(axis, census, language_holdings)
        # PUBLIC surfaces exclude grant-gated private-research members (P44-r3a):
        # the member table and holdings list only the public holdings, and a
        # footnote fires when this axis has any blocked member.
        members = @registry.public_axis_members(axis.name)
        <<~PAGE
          ---
          title: "#{axis.name.capitalize} — #{persona_lead(axis)}"
          permalink: /axis/#{axis.name}/
          description: >-
            #{description_line(axis)}
          ---

          > #{axis.persona}

          #{axis.desc}
          #{blurb_block(axis)}#{main_holdings_block(axis, members, census)}#{quickstart_pointer}#{examples_block(axis)}## The desk's instruments

          #{instruments_block(axis)}

          ## Working the #{axis.name} desk

          The generic desk surfaces — every desk answers to these, in working
          order (enable once, sync, then query):

          ```
          nabu enable #{axis.name}               # first time: put this desk's shelves in this box's profile
          nabu sync #{axis.name}                 # fetch/refresh the desk's enabled members
          nabu list --axis #{axis.name}          # the shelf census, this desk only
          nabu axis #{axis.name}                 # the desk card: members, holdings, gold coverage
          nabu search WORD --axis #{axis.name}   # a query scoped to this desk's shelves
          ```
          #{recipes_block(axis)}
          #{mcp_block(axis)}## The shelves

          #{shelves_intro(members)}

          #{shelves_table(members, census)}#{blocked_footnote_block(axis)}

          #{languages_block(axis, language_holdings)}#{display_block(axis)}---

          #{footer(axis)}
        PAGE
      end

      def render_index(census = nil, language_holdings = nil)
        <<~PAGE
          ---
          title: Research desks
          permalink: /axis/
          description: >-
            The #{desk_count_word} research desks of the Nabu library — tags over the
            source list, each a scholarly hat with its own shelves, instruments
            and commands.
          ---

          The library is one flat list of corpora (the shelf map is
          [The Library]({{ '/library/' | relative_url }}); the code-per-language
          table is [Languages]({{ '/languages/' | relative_url }})). This page is
          the other view of the same sources: the **research desks**
          (the CLI calls them axes) — scholarly hats, each worn to work one
          tradition.

          A desk is **not a folder**. It is a **tag** over the source list, and a
          source wears every tag it serves — the Vulgate sits at the Classicist's
          desk for its Latin and at the Biblical scholar's for its scripture; the
          UD treebanks answer to nine desks at once. Multi-membership is the point,
          not an accident to be tidied away. The full rationale, with the
          dual-tagging and whole-source-membership rulings, is
          [docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md).

          Each desk below leads with its **persona** — the hat's one-line
          self-description, printed verbatim by `nabu axis` — and links to its own
          page, where the member shelves, live holdings, instruments, CLI recipes
          and terminal setup live.

          Under each desk a size line sums its public sources: their documents,
          passages and dictionary entries, the disk their downloaded files
          take, and a measured sync time — for each source, the longest fetch
          and the longest load recorded on the machine that publishes this
          site, added up. A source shared by two desks counts at both. The
          time is a guide to what a first `nabu sync` of the desk costs, not a
          promise: a network, a disk and a paced crawl's slices all move it.

          #{quickstart_pointer}## Field finder

          Each field's desk, the languages it holds most of, its main holdings,
          and one command to try first (read from the live catalogue on
          #{as_of_human}; a desk whose shelves are not synchronized on the
          machine that publishes this site shows a dash).

          #{field_finder(census, language_holdings)}

          ## The #{desk_count_word} desks

          #{jump_line}

          #{index_entries}

          ---

          The desk listing on this page is a projection of the live registry
          (`config/axes.yml`), regenerated with `rake site:axes` and pinned to the
          registry by the suite — it can never silently drift from the sources it
          documents.
        PAGE
      end

      # One in-page anchor per desk, registry order — kramdown's auto-ids
      # for the `### <name>` headings below are the bare names.
      def jump_line
        "Jump to a desk: #{@axes.each_axis.map { |axis| "[#{axis.name}](##{axis.name})" }.join(' · ')}"
      end

      def index_entries
        @axes.each_axis.map do |axis|
          <<~ENTRY.rstrip
            ### #{axis.name}

            > #{axis.persona}

            #{axis.desc}

            #{desk_size_line(axis)}

            [Open the #{axis.name} desk]({{ '/axis/#{axis.name}/' | relative_url }})
          ENTRY
        end.join("\n\n")
      end

      # The field finder (the newcomer review): field → languages → main
      # holdings → a command to try, one row per desk in registry order. The
      # languages are the desk's own (multilingual packs left out), the
      # holdings the desk page's main holdings, the command the desk's first
      # curated recipe that names no grant-gated source — else the desk's
      # census, a real command with nothing to fill in.
      def field_finder(census, language_holdings)
        rows = @axes.each_axis.map do |axis|
          members = @registry.public_axis_members(axis.name)
          desk = "[#{persona_lead(axis).delete_prefix('The ')}]({{ '/axis/#{axis.name}/' | relative_url }})"
          "| #{desk} | #{finder_languages(axis, language_holdings)} | " \
            "#{finder_holdings(axis, members, census)} | `#{finder_command(axis)}` |"
        end
        (["| Desk | Languages | Main holdings | Try |", "|---|---|---|---|"] + rows).join("\n")
      end

      def finder_languages(axis, language_holdings)
        proper = language_holdings&.fetch(axis.name, nil)&.desk_proper || []
        codes = proper.first(FINDER_ITEMS).map { |code, _count| "`#{code}`" }
        codes.empty? ? "—" : codes.join(", ")
      end

      def finder_holdings(axis, members, census)
        curated = fragment(axis.name)["holdings"]
        slugs = if curated
                  curated.select { |slug| members.include?(slug) && @registry[slug] }
                elsif census
                  ranked_holdings(members, census)
                else
                  []
                end
        names = slugs.map { |slug| self.class.short_name(@registry[slug].manifest.name) }.uniq.first(FINDER_ITEMS)
        names.empty? ? "—" : names.join(" · ").gsub(/([|\[\]])/) { "\\#{::Regexp.last_match(1)}" }
      end

      def finder_command(axis)
        blocked = @registry.blocked_axis_members(axis.name)
        recipe = Array(fragment(axis.name)["recipes"]).map { |entry| entry.fetch("cmd") }
                                                      .find { |cmd| blocked.none? { |slug| cmd.include?(slug) } }
        recipe || "nabu list --axis #{axis.name}"
      end

      # The desk's size and measured sync time on the index (the newcomer
      # review: "disk and time per desk"), rendered from sources.yml's desk
      # rows (Ops::SiteData#sources) through Liquid — a figure is never typed
      # here, and a part the data does not carry (no measured tree, no
      # recorded sync) is left out rather than guessed.
      def desk_size_line(axis)
        data = %(site.data.sources.desks["#{axis.name}"])
        "{% assign desk = #{data} -%}\n" \
          "{% if desk.sources == 0 %}*Size:* nothing to download — this desk's shelves hold " \
          "a library's own material, filed locally.{% else %}" \
          "*Size:* {{ desk.sources }} sources — {{ desk.documents_display }} documents, " \
          "{{ desk.passages_display }} passages{% if desk.entries > 0 %}, " \
          "{{ desk.entries_display }} dictionary entries{% endif %}" \
          "{% if desk.canonical_display %}; {{ desk.canonical_display }} on disk{% endif %}" \
          "{% if desk.sync_display %}; a full sync measured at {{ desk.sync_display }}{% endif %} " \
          "({{ site.data.sources.as_of }}).{% endif %}"
      end

      # ---- fragment-driven blocks -----------------------------------------

      # "The Celticist — …" → "The Celticist" for the page title / description.
      def persona_lead(axis)
        axis.persona.split(/\s+[—–-]\s+/, 2).first.strip
      end

      def description_line(axis)
        "#{persona_lead(axis)}'s desk: its shelves, instruments, CLI recipes and terminal setup."
          .gsub(/\s+/, " ")
      end

      # The single reverse-funnel line every desk page and the /axis/ index
      # carry, in a consistent slot (right before the first section heading):
      # a newcomer's onward path back to the Quickstart. Verbatim and
      # identical across all pages (P39-r2), so the hand-applied committed
      # pages and a future `rake site:axes` regen stay byte-consistent.
      def quickstart_pointer
        "New here? The [Quickstart]({{ '/quickstart/' | relative_url }}) " \
          "sets up the library in minutes.\n\n"
      end

      def blurb_block(axis)
        blurb = fragment(axis.name)["blurb"]
        blurb ? "\n#{blurb.strip}\n\n" : "\n"
      end

      def shelves_intro(members)
        "#{count_phrase(members.size)} Holdings are read live from the catalog and " \
          "dated; a shelf with nothing synced yet says so."
      end

      def shelves_table(members, census)
        header = "| Source | Name | Holds | License | Holdings " \
                 "<span title=\"read live from the catalog\">(as of #{as_of_human})</span> |\n" \
                 "|---|---|---|---|---|"
        rows = members.map { |slug| shelf_row(slug, census) }
        ([header] + rows).join("\n")
      end

      # Empty unless this axis has ≥1 blocked (grant-gated private) member
      # (P44-r3a): then a single honest footnote below the (public-only) table.
      def blocked_footnote_block(axis)
        return "" if @registry.blocked_axis_members(axis.name).empty?

        "\n\n#{BLOCKED_FOOTNOTE}"
      end

      def shelf_row(slug, census)
        entry = @registry[slug]
        holds = holds_label(slug, entry)
        # The index tier (architecture §5): a print-tier source says so, so
        # a reader sees why a plain search on the desk leaves it out.
        holds = "#{holds} · [print tier]({{ '/library/' | relative_url }}#the-two-tiers)" if entry&.print_tier?
        license = entry ? entry.manifest.license_class : "?"
        holdings = entry&.feature_module? ? module_cell(census, slug) : holdings_cell(census, slug)
        "| `#{slug}` | #{row_name(slug, entry)} | #{holds} | #{license} | #{holdings} |"
      end

      # What the source IS, by its manifest's own short name — no row reads
      # as a bare id.
      # A short name that only re-cases the slug ("LANGAS" for `langas`)
      # gives way to the manifest's full name; a manifest whose full name is
      # the slug fails the generation by name — the cell is never an echo.
      def row_name(slug, entry)
        raise Error, "desk page: #{slug} is not in the registry" unless entry

        full = entry.manifest.name.to_s.strip
        name = [self.class.short_name(full), full].find { |candidate| !echo?(candidate, slug) }
        raise Error, "desk page: the manifest name of #{slug} only repeats its slug — give it a real name" unless name

        name.gsub(/([|\[\]])/) { "\\#{::Regexp.last_match(1)}" }
      end

      def echo?(name, slug)
        folded = name.downcase.gsub(/[^\p{Alnum}]/, "")
        folded.empty? || folded == slug.downcase.gsub(/[^\p{Alnum}]/, "")
      end

      # The desk's main holdings by the sources' own names (the newcomer
      # review, December 2026: a desk page leads with what it holds, the
      # table of slugs comes after). A desk's fragment may name them by hand
      # (`holdings:`, a list of slugs, printed in that order), where size
      # misleads; otherwise the largest first by passages plus dictionary
      # entries, documents breaking ties, read live and dated. Feature
      # modules, empty shelves and multilingual packs (counted whole, so
      # never a measure of one desk) are left out of the ranking; a
      # catalog-less checkout leaves the ranked line out rather than guess.
      def main_holdings_block(axis, members, census)
        curated = fragment(axis.name)["holdings"]
        if curated
          slugs = curated.select { |slug| members.include?(slug) && @registry[slug] }
          return slugs.empty? ? "" : holdings_line(slugs, dated: false)
        end
        return "" if census.nil?

        top = ranked_holdings(members, census).first(MAIN_HOLDINGS_ITEMS)
        top.empty? ? "" : holdings_line(top, dated: true)
      end

      def ranked_holdings(members, census)
        ranked = members.filter_map do |slug|
          entry = @registry[slug]
          row = census[slug]
          next if entry.nil? || entry.feature_module? || @registry.multilingual?(slug) || row.nil?

          size = row.passages + row.entries
          [slug, [size, row.docs]] if size.positive? || row.docs.positive?
        end
        ranked.sort_by { |slug, key| [-key[0], -key[1], slug] }.map(&:first)
      end

      # One name per source, in order; sources sharing a name (the Perseus
      # Greek and Latin canons) share one entry.
      def holdings_line(slugs, dated:)
        named = slugs.group_by { |slug| self.class.short_name(@registry[slug].manifest.name) }
        names = named.map { |name, group| "#{name} (#{group.map { |slug| "`#{slug}`" }.join(', ')})" }
        stamp = dated ? " <span title=\"read live from the catalog\">(largest first, as of #{as_of_human})</span>" : ""
        "**Main holdings**#{stamp}: #{names.join(' · ')}. The full table of sources is [below](#the-shelves).\n\n"
      end

      # The desk's walk-throughs, written by hand in one include per desk and
      # pulled in here so the generator never overwrites them.
      def examples_block(axis)
        return "" unless @examples_dir && File.exist?(File.join(@examples_dir, "#{axis.name}.md"))

        "## Examples\n\n{% include desk_examples/#{axis.name}.md %}\n\n"
      end

      # The coarse content kind from the adapter (dictionary/passages/local
      # shelves), refined by a curated per-slug override (treebank,
      # feature-module, inscriptions…) where the coarse kind under-describes.
      # A kind: module row is machinery, never a peer corpus (P39-0): it reads
      # "feature module" so `content_kind :passages` never renders it as
      # "texts" (a curated override — e.g. bridging's "crosswalk module" — is
      # more specific and still wins).
      def holds_label(slug, entry)
        override = kinds_overrides[slug]
        return override if override
        return "corpus" unless entry
        return "feature module" if entry.feature_module?

        case entry.adapter_class.content_kind
        when :dictionary then "dictionary"
        when :language then "language dossiers"
        when :notes then "owner notes"
        when :lemmas then "silver lemmas"
        when :source then "source records"
        else "texts"
        end
      end

      def holdings_cell(census, slug)
        return "not built in this checkout" if census.nil?

        row = census[slug]
        parts = row ? holdings_parts(row) : []
        parts.empty? ? "not yet synchronized" : parts.join(" / ")
      end

      # A feature module mints no documents by design: its cell states what
      # the module DOES (the registry's function: phrase), with any live
      # counts the catalog does hold appended — never an absence, which
      # reads as an empty corpus. A module with no phrase fails the
      # generation by name.
      def module_cell(census, slug)
        phrase = @module_functions[slug] || raise(Error, "feature module #{slug} has no function: phrase")
        row = census && census[slug]
        parts = row ? holdings_parts(row) : []
        parts.empty? ? phrase : "#{phrase} — #{parts.join(' / ')}"
      end

      def holdings_parts(row)
        parts = []
        parts << "#{commas(row.docs)} docs" if row.docs.positive?
        parts << "#{commas(row.passages)} passages" if row.passages.positive?
        parts << "#{commas(row.entries)} entries" if row.entries.positive?
        parts << "#{commas(row.dossiers)} dossiers" if row.dossiers.positive?
        # P105-5a: the two non-document local shelves census their own grains.
        parts << "#{commas(row.notes)} notes" if row.notes.positive?
        parts << "#{commas(row.lemma_rows)} lemma rows" if row.lemma_rows.positive?
        parts
      end

      # The desk's language codes (P48-r3): one merged doc-or-entry count
      # per code over the desk's public members, holdings descending, dated
      # like the holdings cells (never pinned; it drifts by design). The
      # desk's OWN languages lead; codes that arrive only with a
      # multilingual pack's whole-source membership follow in a separate,
      # labelled, still-counted tail (the November 2026 site review: the
      # Celtic desk's line opened on the kaikki extracts' Chinese). A
      # catalog-less checkout and a nothing-synced desk each say so (the
      # holdings-cell precedent).
      def languages_block(axis, holdings)
        desk = holdings&.fetch(axis.name, nil)
        "**Languages on this desk** #{languages_cell(axis, holdings, desk)}\n\n#{spillover_block(axis, desk)}"
      end

      def languages_cell(axis, holdings, desk)
        return "— not built in this checkout." if holdings.nil?
        return "— no source on this desk is synchronized yet." if desk.nil? || desk.list.empty?

        proper = desk.desk_proper
        return "— none beyond the multilingual packs below." if proper.empty?

        "<span title=\"read live from the catalog\">(live doc-or-entry counts as of " \
          "#{as_of_human})</span>: #{capped_codes(axis, proper, LANGUAGES_ITEMS)}."
      end

      # Empty unless pack-only codes exist; then one labelled paragraph
      # naming the packs, capped like the line above it.
      def spillover_block(axis, desk)
        spill = desk ? desk.spillover : []
        return "" if spill.empty?

        packs = desk.packs.map { |slug| "`#{slug}`" }.join(", ")
        "**Carried in by multilingual packs** (#{packs} — whole-source members whose other " \
          "languages ride along, as of #{as_of_human}): #{capped_codes(axis, spill, SPILLOVER_ITEMS)}.\n\n"
      end

      def capped_codes(axis, list, cap)
        shown = list.first(cap).map { |code, count| "`#{code}` #{commas(count)}" }
        hidden = list.size - shown.size
        tail = hidden.positive? ? " … and #{hidden} more (`nabu axis #{axis.name}` lists all)" : ""
        "#{shown.join(' · ')}#{tail}"
      end

      def instruments_block(axis)
        text = fragment(axis.name)["instruments"]
        return "No desk-specific instruments curated yet — the generic surfaces below apply." unless text

        text.strip
      end

      def recipes_block(axis)
        recipes = fragment(axis.name)["recipes"]
        return "" unless recipes && !recipes.empty?

        lines = ["", "This desk's own surfaces:", "", "```"]
        recipes.each do |recipe|
          cmd = recipe.fetch("cmd")
          note = recipe["note"]
          lines << (note ? "#{cmd}#{padding(cmd)}# #{note}" : cmd)
        end
        lines << "```"
        "#{lines.join("\n")}\n"
      end

      # The per-desk MCP examples (P44-4): projected from the ONE curated
      # home site/axis/_mcp.yml (the fragments precedent) — real questions a
      # person at this desk asks their model, the tool composition that
      # answered, and what actually came back, every example live-verified
      # at curation time (the P4-2 no-fiction guard). No home entry, no block.
      def mcp_block(axis)
        entries = mcp_examples.dig(axis.name, "mcp")
        return "" unless entries && !entries.empty?

        lines = ["", "## Ask your model", "",
                 "With the [MCP server]({{ '/tools/#ask-your-model' | relative_url }}) connected, this desk answers " \
                 "conversational research questions. Each example ran live against this library:", ""]
        entries.each do |entry|
          lines << "- **“#{entry.fetch('ask')}”** → `#{entry.fetch('call')}` — #{entry.fetch('answer').strip}"
        end
        # The trailing blank line is load-bearing (owner report, 2026-07-26:
        # the romance page rendered its MCP bullet as a giant heading): with
        # no display block after this one, the page's closing `---` lands
        # directly under the last bullet and kramdown reads it as a setext
        # underline, not a rule.
        "#{lines.join("\n")}\n\n"
      end

      # The curated MCP-examples home, a sibling of the fragments file.
      def mcp_examples
        @mcp_examples ||= begin
          path = File.join(File.dirname(@fragments_path), "_mcp.yml")
          File.exist?(path) ? (YAML.safe_load_file(path) || {}) : {}
        end
      end

      def display_block(axis)
        text = fragment(axis.name)["display"]
        return "" unless text

        # No leading newline: the preceding block (recipes or MCP) ends with
        # its own blank line, so pages with and without an MCP block render
        # the same seam.
        "## Terminal setup\n\n#{text.strip}\n\nThe full guidance, per script, is on the " \
          "[display page](https://github.com/arvicco/nabu/blob/main/docs/display.md).\n\n"
      end

      # The desk count as a word for the index/footer prose (P44-r2 flagged
      # the hardcoded "eighteen" two desks stale) — derived from the live
      # registry so a new axis can never stale it again; counts past
      # WORD_NUMBERS fall back to digits honestly.
      def desk_count_word
        count = @registry.axes.names.size
        WORD_NUMBERS.fetch(count) { count.to_s }
      end

      def footer(_axis)
        "One of the [#{desk_count_word} research desks]({{ '/axis/' | relative_url }}); the flat " \
          "shelf map is [The Library]({{ '/library/' | relative_url }}) and the reasoning is " \
          "[docs/axes.md](https://github.com/arvicco/nabu/blob/main/docs/axes.md)."
      end

      # ---- small helpers --------------------------------------------------

      def as_of_human
        @as_of.strftime("%-d %B %Y")
      end

      def commas(number)
        number.to_s.reverse.gsub(/(\d{3})(?=\d)/, '\\1,').reverse
      end

      def padding(cmd)
        width = 38
        cmd.length >= width ? "  " : " " * (width - cmd.length)
      end

      def count_phrase(count)
        return "The single shelf below answers this desk." if count == 1

        word = WORD_NUMBERS[count] || count.to_s
        "A source wears every desk it serves — these #{word} answer this desk."
      end
    end
  end
end
