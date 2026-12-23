# frozen_string_literal: true

require "csv"
require "date"
require "yaml"
require_relative "../errors"
require_relative "../lects"

module Nabu
  module Ops
    # The ladder audit (`rake lects:ladders`, and a probe in `rake
    # boards:check`): every language the lect registry holds, in any stage,
    # read against the historic stages an outside list names for it — so a
    # missing rung (Old / Middle / Classical …) shows before a text of that
    # stage arrives and has to be placed by a ruling.
    #
    # READ-ONLY: the registry (canonical/nabu-lects lects.yml + codemap.yml),
    # a pinned reference file, the declared table and — for which languages
    # hold text — the catalog's precompiled source_stats_languages. Board and
    # registry tooling: lib/nabu/ops is outside the derivation fingerprint
    # (DerivationFingerprint::EXCLUDED_DIRS) and neither config file below is
    # a declared parser or builder reader, so nothing here dirties a stamp.
    #
    # == The outside list, and what it cannot see
    #
    # 1. Glottolog's languoid tree (Glottolog 5.4, CC BY 4.0), pinned as an
    #    extract at config/glottolog/languoids.csv (README beside it: URL,
    #    DOI, the zip's sha256, the extraction rule). Glottolog draws a
    #    language's history in its tree: the stages of Irish are dialects of
    #    Early Irish (Primitive, Archaic, Old, Middle Irish, Hiberno-Scottish
    #    Gaelic), Middle English sits beside Macro-English under
    #    Middle-Modern English, Old English beside Later Anglic under Anglic.
    #    Glottolog carries no "historical" flag, so a languoid counts as a
    #    stage when its name carries a period word or a date (STAGE_WORDS).
    # 2. ISO 639-3's historical class (Language_Type H), read from the
    #    instance's pinned ISO table (local/reference/iso-639-3/, the
    #    coverage yardstick's copy; its terms forbid redistributing the code
    #    set from this public repository), CORROBORATES a stage (basis
    #    "iso-h") but never adds one: the class marks historical LANGUAGES,
    #    and Glottolog hangs extinct sisters under held languages as readily
    #    as stages (Edomite under Hebrew, Vandalic under Gothic). Absent
    #    table = no corroboration, stated in the report header.
    # 3. config/lect_ladders.yml, the declared table: stages the field names
    #    that neither list carries (Glottolog has no Classical or Middle
    #    Newar; ISO 639-3 has no Middle Ottoman or Early Modern Finnish), each
    #    with its basis, plus `not_stages:` — Glottolog nodes whose name reads
    #    like a period but is not one (a region called "Middle …").
    #
    # Neither list sees a stage the handbooks name without a code or a
    # Glottolog node (most Middle/Early Modern periods of the modern
    # national languages): those enter only through the declared table.
    #
    # == A language's ladder
    #
    # The registry's own descent chain (anchor -> `parent:` anchors, stopping
    # at a family or a reconstructed stage) is placed on the tree: every
    # chain anchor and attested stage that maps to a languoid (`glottocode:`,
    # its own or `iso:` code, or a codemap alias onto it). The candidates are
    # the stage languoids that are children of any node on the paths from
    # those languoids up to one level above their lowest common ancestor,
    # and every stage languoid below a mapped one. A candidate is MINTED when
    # the registry carries its glottocode, its ISO code (an anchor, a stage's
    # `iso:`, or a codemap key onto a stage or variety — an alias onto a bare
    # anchor folds the code, it mints no rung) or its name (parenthetical
    # dates dropped). Declared stages join the ladder of every language
    # whose chain contains one of their `of:` anchors.
    #
    # == Failures and notes
    #
    # A missing stage on the ladder of a language that holds text (any
    # catalog code resolving to its anchor) is a board-check failure; the
    # others are notes. Languages the extract cannot place are listed.
    class LectLadders
      class MissingExtract < Nabu::Error; end
      class BadDeclaration < Nabu::Error; end

      EXTRACT_FILE = File.join("config", "glottolog", "languoids.csv")
      DECLARED_FILE = File.join("config", "lect_ladders.yml")
      COLUMNS = %w[id parent_id level iso639P3code name].freeze
      GLOTTOLOG_VERSION = "5.4"
      GLOTTOLOG_URL = "https://zenodo.org/records/24104033/files/glottolog_languoid.csv.zip"
      GLOTTOLOG_SHA256 = "74a6874c4945ca5f9ac2157bcd97d1adf142290e30cd7b854d212648458d15ee"
      HISTORICAL = "H"
      BOOKKEEPING = "book1242"
      OUTSIDE = "(outside Glottolog)"
      LEVELS = %w[language dialect].freeze
      STAGE_WORDS = /\b(?:Old|Middle|Early|Archaic|Primitive|Classical|Ancient|Medieval|Mediaeval|Late)\b|
                     \([^)]*\d[^)]*\)/x

      Languoid = Data.define(:id, :parent, :level, :iso, :name)

      # One stage of the outside list: +glottocode+/+iso+ may be nil;
      # +bases+ the lists that name it (declared / glottolog / iso-h).
      Stage = Data.define(:key, :name, :glottocode, :iso, :bases)

      # One missing stage: the registry languages whose ladder lacks it, the
      # ones among them that hold text, and the Glottolog family it sits in.
      Missing = Data.define(:stage, :family, :languages, :held) do
        def failing? = !held.empty?
      end

      Report = Data.define(:languages, :unseen, :missing, :iso_marker, :held_known) do
        def findings = missing.select(&:failing?)
        def notes = missing.reject(&:failing?)
      end

      # Glottolog's languoid table, read by its own header names — the full
      # download and the pinned extract alike.
      class Tree
        def self.read(path)
          raise MissingExtract, "no Glottolog extract at #{path}" unless File.file?(path)

          rows = {}
          CSV.foreach(path, headers: true, encoding: "bom|utf-8") do |row|
            id = row["id"].to_s
            # Glottolog's Bookkeeping pseudo-family (retired and duplicate
            # ISO codes) is no placement: never read, never pinned.
            next if id.empty? || row["bookkeeping"] == "True" || id == BOOKKEEPING

            rows[id] = Languoid.new(id: id, parent: blank(row["parent_id"]), level: row["level"].to_s,
                                    iso: blank(row["iso639P3code"]), name: row["name"].to_s)
          end
          new(rows)
        end

        def self.blank(value) = value.to_s.empty? ? nil : value.to_s

        def initialize(rows)
          @rows = rows
          @children = Hash.new { |hash, key| hash[key] = [] }
          @by_iso = Hash.new { |hash, key| hash[key] = [] }
          rows.each_value do |row|
            @children[row.parent] << row.id if row.parent
            @by_iso[row.iso] << row if row.iso
          end
        end

        def [](id) = @rows[id]
        def rows = @rows.values
        def children(id) = @children.fetch(id, [])
        def by_iso(code) = @by_iso.fetch(code, [])

        # +id+ first, the root last.
        def ancestors(id)
          chain = []
          while id && @rows.key?(id) && !chain.include?(id)
            chain << id
            id = @rows[id].parent
          end
          chain
        end

        def descendants(id)
          out = []
          stack = children(id).dup
          until stack.empty?
            node = stack.pop
            out << node
            stack.concat(children(node))
          end
          out
        end
      end

      # config/lect_ladders.yml: declared stages and not-stages.
      class Declared
        Entry = Data.define(:name, :iso, :glottocode, :of, :basis)

        attr_reader :stages, :not_stages, :same_as

        def self.load(path)
          from_hash(File.file?(path) ? (YAML.safe_load_file(path) || {}) : {})
        end

        def self.from_hash(hash)
          stages = (hash["stages"] || []).map do |row|
            name = row["name"].to_s
            of = Array(row["of"]).map(&:to_s)
            raise BadDeclaration, "declared stage without a name: #{row.inspect}" if name.empty?
            raise BadDeclaration, "declared stage #{name} names no language (of:)" if of.empty?
            raise BadDeclaration, "declared stage #{name} carries no basis" if row["basis"].to_s.strip.empty?

            Entry.new(name: name, iso: row["iso"]&.to_s, glottocode: row["glottocode"]&.to_s, of: of,
                      basis: row["basis"].to_s)
          end
          new(stages, (hash["not_stages"] || {}).transform_keys(&:to_s),
              (hash["same_as"] || {}).to_h { |key, lect| [key.to_s, lect.to_s] })
        end

        def initialize(stages = [], not_stages = {}, same_as = {})
          @stages = stages
          @not_stages = not_stages
          @same_as = same_as
        end
      end

      def self.stage_name?(name) = STAGE_WORDS.match?(name.to_s)

      # The ISO 639-3 Language_Type H ids from the pinned table; an empty set
      # when the table is absent (a public clone).
      def self.iso_historical(path)
        return Set.new unless path && File.file?(path)

        File.readlines(path, chomp: true, encoding: "bom|utf-8").drop(1).each_with_object(Set.new) do |line, acc|
          id, _part2b, _part2t, _part1, _scope, type = line.delete_suffix("\r").split("\t", -1)
          acc << id if type == HISTORICAL && !id.to_s.empty?
        end
      end

      # {anchor => passages} for every catalog code resolving (per-source
      # override > codemap > identity) to a registry anchor.
      def self.held_anchors(catalog:, lects:)
        rows = catalog[:source_stats_languages].join(:sources, id: :source_id)
                                               .select_map([Sequel[:source_stats_languages][:language],
                                                            Sequel[:sources][:slug],
                                                            Sequel[:source_stats_languages][:passages]])
        rows.each_with_object(Hash.new(0)) do |(code, slug, passages), acc|
          match = Nabu::Lects.parse_id(lects.resolve(code, source: slug)) ||
                  Nabu::Lects.parse_id(code.to_s.split("-").first)
          acc[match[:anchor]] += passages.to_i if match && passages.to_i.positive?
        end.to_h
      end

      # The pin's extraction rule: from the full languoid table, every
      # ancestor of a languoid the registry maps to, and every language- or
      # dialect-level child of such an ancestor or descendant of a mapped
      # non-family anchor's languoid (or of a kept stage) that the audit
      # could count as a stage: a stage name, or an ISO code of the
      # historical class (+iso_historical+, the instance's ISO table; nil =
      # every coded languoid, the table being absent). Sorted by id.
      def self.extract(tree:, anchors:, codemap:, iso_historical: nil)
        view = new(anchors: anchors, codemap: codemap, tree: tree)
        mapped = view.all_mapped
        ancestors = mapped.flat_map { |id| tree.ancestors(id) }.to_set
        keep = ancestors.dup
        wanted = lambda do |id|
          node = tree[id]
          LEVELS.include?(node.level) &&
            (stage_name?(node.name) || (node.iso && (iso_historical.nil? || iso_historical.include?(node.iso))))
        end
        stages = ancestors.flat_map { |id| tree.children(id).select { |child| wanted.call(child) } }
        stages.concat(view.all_mapped(families: false).flat_map do |id|
          tree.descendants(id).select { |node| wanted.call(node) }
        end)
        stages.dup.each { |id| stages.concat(tree.descendants(id).select { |node| wanted.call(node) }) }
        (keep + stages).map { |id| tree[id] }.sort_by(&:id)
      end

      def self.write_extract(rows, path)
        CSV.open(path, "w", encoding: "utf-8") do |csv|
          csv << COLUMNS
          rows.each { |row| csv << [row.id, row.parent, row.level, row.iso, row.name] }
        end
      end

      # The instance's audit: the registry at +lects_dir+ (default
      # canonical/nabu-lects), the pinned extract and declared table under
      # +repo+, the ISO table (default local/reference/iso-639-3/), held text
      # from the catalog (default db/catalog.sqlite3; absent = unknown, so no
      # failures). nil when the registry is absent.
      def self.for_instance(config:, repo:, lects_dir: nil, catalog_path: nil, iso_path: nil)
        dir = lects_dir || File.join(config.canonical_dir, Nabu::Lects::SLUG)
        lects_path = File.join(dir, Nabu::Lects::LECTS_FILE)
        return nil unless File.file?(lects_path)

        anchors = (YAML.safe_load_file(lects_path) || {}).fetch("anchors", nil) || {}
        codemap_path = File.join(dir, Nabu::Lects::CODEMAP_FILE)
        codemap = File.file?(codemap_path) ? (YAML.safe_load_file(codemap_path) || {}).fetch("map", nil) || {} : {}
        iso_path ||= File.join(config.local_dir, "reference", "iso-639-3", "iso-639-3.tab")
        new(anchors: anchors, codemap: codemap, tree: Tree.read(File.join(repo, EXTRACT_FILE)),
            declared: Declared.load(File.join(repo, DECLARED_FILE)), iso_historical: iso_historical(iso_path),
            held: instance_held(config, dir, catalog_path || config.catalog_path)).run
      end

      def self.instance_held(config, dir, catalog_path)
        return nil unless File.file?(catalog_path)

        require_relative "../store"
        catalog = Nabu::Store.connect(catalog_path, readonly: true)
        lects = Nabu::Lects.load(dir, overrides_path: config.lect_overrides_paths, overlay: {})
        held_anchors(catalog: catalog, lects: lects)
      ensure
        catalog&.disconnect
      end
      private_class_method :instance_held

      # +held+: {anchor => passages}; nil = unknown (no catalog on this box).
      def initialize(anchors:, codemap:, tree:, declared: Declared.new, iso_historical: Set.new, held: {})
        @anchors = anchors
        @codemap = codemap
        @tree = tree
        @declared = declared
        @iso_historical = iso_historical
        @held = held
      end

      def run
        languages = @anchors.keys.reject { |code| family?(code) }.sort
        unseen = []
        found = {}
        languages.each do |code|
          ladder = chain(code)
          stages = glottolog_stages(ladder)
          unseen << code if stages.nil?
          (stages || []).each { |stage| add(found, stage, code) }
          declared_stages(ladder).each { |stage| add(found, stage, code) }
        end
        missing = found.values.map { |entry| missing_row(entry) }
                              .sort_by do |row|
          [row.family == OUTSIDE ? 1 : 0, row.family,
           row.stage.name]
        end
        Report.new(languages: languages, unseen: unseen, missing: missing,
                   iso_marker: !@iso_historical.empty?, held_known: !@held.nil?)
      end

      # Every languoid any registry node maps to (the extraction's seeds).
      def all_mapped(families: true)
        @anchors.keys.reject { |code| !families && family?(code) }.flat_map { |code| mapped_ids(code) }.uniq
      end

      def self.render(report, date: Date.today)
        out = ["lects:ladders — #{date.iso8601} — the registry's ladders against Glottolog " \
               "#{GLOTTOLOG_VERSION} (stage names), ISO 639-3's historical class " \
               "(#{report.iso_marker ? 'read' : 'ABSENT — marker off'}) and the declared table"]
        out << "languages audited: #{report.languages.size} (placed on the Glottolog extract: " \
               "#{report.languages.size - report.unseen.size}; outside it: #{report.unseen.size})"
        out << "missing stages: #{report.missing.size} distinct — #{report.findings.size} on ladders of " \
               "languages with held text (board failures), #{report.notes.size} notes" \
               "#{' (held text UNKNOWN: no catalog on this box, so no failures)' unless report.held_known}"
        report.missing.group_by(&:family).each do |family, rows|
          out << "" << "## #{family}"
          rows.each { |row| out << render_row(row) }
        end
        out << "" << "## Languages the extract cannot place (declared stages only)"
        out << "  #{report.unseen.join(', ')}"
        "#{out.join("\n")}\n"
      end

      # +status+: false drops the leading FAIL/note column (the board probe
      # prints its own STALE).
      def self.render_row(row, status: true)
        stage = row.stage
        ids = [stage.glottocode, stage.iso].compact.join(" · ")
        line = if status
                 "  #{row.failing? ? 'FAIL' : 'note'}  "
               else
                 ""
               end
        line += "#{stage.name}#{" [#{ids}]" unless ids.empty?} — ladder of #{row.languages.join(', ')}"
        line += "; held: #{row.held.join(', ')}" if row.failing?
        "#{line} (#{stage.bases.join('+')})"
      end

      # A name for matching: lowercase, parenthetical dates dropped.
      def self.normal_name(name)
        name.to_s.downcase.gsub(/\([^)]*\)/, " ").gsub(/[^\p{L}\p{N}]+/, " ").strip
      end

      private

      def family?(code) = @anchors.dig(code, "kind") == "family"

      # The registry's descent chain from +code+: parent anchors until a
      # family, a reconstructed stage, an unknown anchor or a loop.
      def chain(code)
        out = [code]
        current = @anchors[code] || {}
        while (parent = current["parent"])
          match = Nabu::Lects.parse_id(parent) or break
          anchor = match[:anchor]
          row = @anchors[anchor]
          break if row.nil? || row["kind"] == "family" || out.include?(anchor)
          break if match[:stage] && row.dig("stages", match[:stage], "mode") == "reconstructed"

          out << anchor
          current = row
        end
        out
      end

      def mapped_ids(code)
        row = @anchors[code] || {}
        ids = []
        ids << row["glottocode"] if row["glottocode"] && @tree[row["glottocode"]]
        anchor_isos(code).each { |iso| ids.concat(@tree.by_iso(iso).map(&:id)) } if ids.empty?
        (row["stages"] || {}).each_value do |stage|
          next unless stage.is_a?(Hash) && stage["mode"] != "reconstructed"

          ids << stage["glottocode"] if stage["glottocode"] && @tree[stage["glottocode"]]
          ids.concat(@tree.by_iso(stage["iso"]).map(&:id)) if stage["iso"]
        end
        ids.uniq
      end

      def anchor_isos(code)
        own = code.match?(/\A[a-z]{3}\z/) ? [code] : []
        own + @codemap.select { |key, target| target == code && key.match?(/\A[a-z]{3}\z/) }.keys
      end

      # nil when no chain node maps onto the extract.
      def glottolog_stages(ladder)
        ids = ladder.flat_map { |code| mapped_ids(code) }.uniq
        return nil if ids.empty?

        top = top_of(ids)
        found = Set.new
        ids.each do |id|
          @tree.ancestors(id).each do |node|
            @tree.children(node).each { |child| found << child if stage?(child) }
            break if node == top
          end
        end
        (ids + found.to_a).each { |id| @tree.descendants(id).each { |node| found << node if stage?(node) } }
        (found.to_a - ids).reject { |id| minted?(@tree[id].iso, id, @tree[id].name) }.map do |id|
          node = @tree[id]
          Stage.new(key: id, name: node.name, glottocode: id, iso: node.iso, bases: bases_of(node))
        end
      end

      # One level above the lowest common ancestor — never a root: a
      # language hung straight on a family root or a pseudo-family
      # (Unclassifiable, Sign Language …) is not grouped with its siblings.
      def top_of(ids)
        paths = ids.map { |id| @tree.ancestors(id).reverse }
        common = paths.first.take_while.with_index { |node, index| paths.all? { |path| path[index] == node } }
        return paths.first.first if common.empty?

        common.size >= 3 ? common[-2] : common.last
      end

      # A candidate counts by its stage name only. ISO's historical class
      # holds extinct SISTER languages and dialects as readily as stages —
      # Glottolog hangs Edomite under Hebrew, Vandalic under Gothic, Aequian
      # under Umbrian, all type H — so the class corroborates a stage (the
      # "iso-h" basis) and never adds one; a stage only it would show is
      # declared (Classical Gaelic, ISO ghc).
      def stage?(id)
        node = @tree[id]
        return false unless node && LEVELS.include?(node.level) && !@declared.not_stages.key?(id)

        self.class.stage_name?(node.name)
      end

      def bases_of(node)
        bases = ["glottolog"]
        bases << "iso-h" if @iso_historical.include?(node.iso)
        bases
      end

      def declared_stages(ladder)
        @declared.stages.filter_map do |entry|
          next unless entry.of.intersect?(ladder)
          next if minted?(entry.iso, entry.glottocode, entry.name)

          Stage.new(key: entry.glottocode || entry.iso || "declared:#{entry.name}", name: entry.name,
                    glottocode: entry.glottocode, iso: entry.iso,
                    bases: ["declared", ("iso-h" if @iso_historical.include?(entry.iso))].compact)
        end
      end

      def add(found, stage, code)
        entry = found[stage.key] ||= { stage: stage, languages: Set.new }
        unless entry[:stage].equal?(stage)
          merged = (entry[:stage].bases + stage.bases).uniq.sort
          name = stage.bases.include?("declared") ? stage.name : entry[:stage].name
          entry[:stage] = entry[:stage].with(bases: merged, name: name, iso: entry[:stage].iso || stage.iso)
        end
        entry[:languages] << code
      end

      def missing_row(entry)
        stage = entry[:stage].with(bases: entry[:stage].bases.uniq.sort)
        languages = entry[:languages].to_a.sort
        Missing.new(stage: stage, family: family_of(stage, languages), languages: languages,
                    held: languages.select { |code| @held.to_h.fetch(code, 0).positive? })
      end

      def family_of(stage, languages)
        node = stage.glottocode && @tree[stage.glottocode]
        node ||= languages.lazy.flat_map { |code| mapped_ids(code) }.map { |id| @tree[id] }.first
        node ? @tree[@tree.ancestors(node.id).last].name : OUTSIDE
      end

      # -- what the registry mints ----------------------------------------------

      def minted?(iso, glottocode, name)
        (glottocode && minted_glottocodes.include?(glottocode)) || (iso && minted_isos.include?(iso)) ||
          minted_names.include?(self.class.normal_name(name)) || same_as_minted?(glottocode)
      end

      # A declared equivalence (same_as: glottocode => lect id) counts only
      # while the lect it names is minted: a stage the registry calls by
      # another name (Byzantine Greek for Glottolog's Medieval Greek).
      def same_as_minted?(glottocode)
        lect = glottocode && @declared.same_as[glottocode] or return false
        match = Nabu::Lects.parse_id(lect) or return false
        anchor = @anchors[match[:anchor]] or return false
        match[:stage].nil? || anchor.dig("stages", match[:stage]).is_a?(Hash)
      end

      def nodes
        @nodes ||= @anchors.flat_map do |code, row|
          row ||= {}
          [[code, row]] + %w[stages varieties].flat_map do |key|
            (row[key] || {}).filter_map { |tag, node| ["#{code}:#{tag}", node] if node.is_a?(Hash) }
          end
        end
      end

      def minted_glottocodes
        @minted_glottocodes ||= (nodes.filter_map { |_id, row| row["glottocode"] } +
                                 @anchors.keys.flat_map { |code| mapped_ids(code) }).to_set
      end

      def minted_isos
        @minted_isos ||= begin
          isos = @anchors.keys.grep(/\A[a-z]{3}\z/)
          isos += nodes.filter_map { |_id, row| row["iso"] }
          isos += @codemap.select { |_key, target| target.to_s.match?(%r{[:/]}) }.keys
          isos.to_set
        end
      end

      def minted_names
        @minted_names ||= nodes.filter_map { |_id, row| row["name"] && self.class.normal_name(row["name"]) }.to_set
      end
    end
  end
end
