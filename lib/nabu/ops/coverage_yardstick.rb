# frozen_string_literal: true

require "date"
require "digest"
require "fileutils"
require "json"
require "yaml"
require_relative "../lects"
require_relative "../query/dictionary_pointers"
require_relative "../query/lect_holdings"

module Nabu
  module Ops
    # The coverage table against an outside list (`rake coverage:yardstick`):
    # what the library holds, language by language, read against ISO
    # 639-3's class of historical languages — the yardstick the acquisition
    # segment opens with, so a gap is measured against a list nobody on the
    # boards wrote.
    #
    # READ-ONLY and fast by construction: precompiled derived tables only
    # (source_stats_languages for passages and documents, dictionary_stats
    # for entries, lemma_rollup for gold and silver lemmas, language_curve
    # for centuries and the period/basis totals, lect_stats for documents
    # held under a registry stage) — never a passage scan. The one live
    # read is a node's own holdings (Query::LectHoldings: the lect facet's
    # value index, then passages by document), only for a historical
    # language the registry places on a node of another anchor.
    #
    # == The outside list
    #
    # The registration authority's code table, iso-639-3.tab (tab-separated:
    # Id, Part2b, Part2t, Part1, Scope, Language_Type, Ref_Name, Comment),
    # from https://iso639-3.sil.org/sites/iso639-3/files/downloads/iso-639-3.tab.
    # Its terms of use allow incorporating the codes in software with
    # attribution to iso639-3.sil.org, but not providing a means to
    # redistribute the code set, and name that site the only authorized
    # distribution point — so the pinned copy lives in the untracked
    # instance tree (local/reference/iso-639-3/, a README beside it records
    # URL, date and terms), never in this public repository. PIN_SHA256 is
    # the copy fetched 2026-12-20; a different file still runs, with a note.
    #
    # The historical class is Language_Type H (the table carries no type A
    # rows any more): 214 individual languages and one macrolanguage
    # (Sanskrit) — 215 codes in the 2026-12-20 table.
    #
    # == Placing a catalog code on the list
    #
    # The registry's reading wins (Nabu::Lects, per-source override >
    # codemap > identity): a code the registry ALIASES to a bare anchor is
    # that anchor's language (iri, the retired code for Irish, is gle — not
    # ISO 639-3's living Rigwe; wel is cym); a code the registry maps to a
    # stage or variety keeps its own ISO identity when it has one (vsn is
    # Vedic Sanskrit, not Sanskrit); otherwise the code itself, then its
    # primary subtag, through the table's Id/Part2b/Part2t/Part1 columns.
    # Codes that land nowhere are listed as unplaced, with their passages.
    #
    # == Held under a parent code
    #
    # A historical language whose text sits on a registry node of ANOTHER
    # anchor — a stage's own `iso:` field (och on zho:old, ohu on hu:old)
    # or a codemap row to a stage or variety (vsn → san:ved) — counts that
    # node's documents and passages as held (Query::LectHoldings: the
    # materialized lect facet, the one resolution the library keeps for a
    # document's stage, whether a date band, a rule, an override or a
    # ruling reached it). The node joins the row's codes. Documents stored
    # under the language's own codes are not added twice; a stage's
    # documents still count under their anchor's language too (Old
    # Hungarian's codices are Hungarian text as well).
    #
    # A historical language with nothing held under any of its codes is
    # still "held under a parent code" when the registry places it on a
    # node of another anchor — a codemap row (vsn → san:ved) or a stage's
    # own `iso:` field (och on zho:old) — and either that node carries
    # documents in lect_stats (counted) or its anchor's language is held
    # (named, not counted: the stage's share sits inside the anchor's
    # bulk).
    #
    # == A dictionary filed under another code
    #
    # A held language with no dictionary of its own that a dictionary filed
    # under another code answers for (config/dictionary_pointers.yml — the
    # Ebla glossary, which Oracc tags Early Akkadian, for Eblaite) is not
    # listed as text without a dictionary: it has its own list, which names
    # the dictionary. Its entry count stays zero — the dictionary is
    # counted under the code it is filed under.
    #
    # Gold and silver lemmas are distinct lemmas per catalog code and grade,
    # summed over the codes placed on one language (two codes of one
    # language may count a lemma twice).
    class CoverageYardstick
      class MissingTable < Nabu::Error; end

      ISO_URL = "https://iso639-3.sil.org/sites/iso639-3/files/downloads/iso-639-3.tab"
      PIN_SHA256 = "07ce5fed94472312bdd1a4bd7f297c83e7cd4ac4ff335dfbed0824a270f482ed"
      HISTORICAL = "H"
      FILE_PATTERN = /\Acoverage-yardstick-(\d{4}-\d{2}-\d{2})\.md\z/
      DATA_MARK = "coverage-yardstick-data:"
      # const: the review's "thin" line — held languages under it are listed
      SMALL = 5_000
      # const: how many of the largest languages the lemma-layer line reads
      LARGEST = 10
      # const: render ceiling for the per-language passage deltas — a UX bound
      DELTA_ROWS = 25

      # Century-index bands (Timeline#century_index: -6 is the 6th c. BCE).
      PERIODS = [
        ["before 500 BCE", -Float::INFINITY..-6], ["500–1 BCE", -5..-1], ["1–500 CE", 1..5],
        ["501–1000", 6..10], ["1001–1500", 11..15], ["1501–1800", 16..18], ["after 1800", 19..Float::INFINITY]
      ].freeze
      UNDATED = "undated"
      STATUS_WORDS = { held: "held as text", dictionary_only: "dictionary only", records: "records, no text",
                       nothing: "nothing held" }.freeze

      Language = Data.define(:iso, :name, :type, :codes, :passages, :documents, :entries, :gold, :silver,
                             :earliest, :latest, :pointed) do
        def initialize(pointed: [], **) = super

        # :records — catalogue records held with no passage of text (two
        # Carian records, eleven Qatabanian ones): something is held, so
        # it is not "nothing held", yet no text is.
        def status
          return :held if passages.positive?
          return :dictionary_only if entries.positive?

          documents.positive? ? :records : :nothing
        end
      end

      # +lect+: the registry node; +documents+: lect_stats documents on it
      # (nil = not counted); +anchor_held+: the node's anchor language holds.
      UnderParent = Data.define(:iso, :name, :lect, :documents, :anchor_held)

      Result = Data.define(:date, :languages, :historical, :under_parent, :periods, :bases, :unplaced,
                           :largest, :pin_note) do
        def list(kind)
          case kind
          when :held, :dictionary_only, :records, :nothing then historical.select { |row| row.status == kind }
          when :text_only then historical.select { |row| text_without_dictionary?(row) && row.pointed.empty? }
          when :pointed then historical.select { |row| text_without_dictionary?(row) && row.pointed.any? }
          when :small then historical.select { |row| row.status == :held && row.passages < SMALL }
          else raise ArgumentError, "unknown list #{kind}"
          end
        end

        def text_without_dictionary?(row) = row.status == :held && row.entries.zero?
      end

      Run = Data.define(:path, :summary, :previous_date)

      # {iso => lect id} for every registry stage or variety that names its
      # own ISO code (`iso:`) — read from lects.yml (the resolver keeps the
      # raw rows private). Absent file → {}.
      def self.stage_isos(lects_yml_path)
        return {} unless lects_yml_path && File.file?(lects_yml_path)

        anchors = (YAML.safe_load_file(lects_yml_path) || {}).fetch("anchors", nil) || {}
        anchors.each_with_object({}) do |(anchor, row), acc|
          { "stages" => ":", "varieties" => "/" }.each do |key, joint|
            ((row || {})[key] || {}).each do |tag, node|
              acc[node["iso"].to_s] = "#{anchor}#{joint}#{tag}" if node.is_a?(Hash) && node["iso"]
            end
          end
        end
      end

      def initialize(catalog:, iso_path:, lects: nil, stage_isos: {}, today: Date.today,
                     pointers: Nabu::Query::DictionaryPointers.default)
        @catalog = catalog
        @iso_path = iso_path
        @lects = lects
        @stage_isos = stage_isos
        @pointers = pointers
        @today = today
      end

      def compute
        table = iso_table
        placed, unplaced = place_codes(table)
        languages = table.to_h do |iso, row|
          [iso, language_row(iso, row, placed.fetch(iso, {}))]
        end
        historical = languages.values.select { |row| row.type == HISTORICAL }.sort_by(&:iso)
        Result.new(date: @today, languages: languages, historical: historical,
                   under_parent: under_parent(historical, languages), periods: period_totals,
                   bases: basis_totals, unplaced: unplaced, largest: largest(languages), pin_note: pin_note)
      end

      # Write the dated file into +out+ (a directory, or a file path whose
      # directory holds the dated series) and return the Run: its path, the
      # stdout summary, and the previous dated file's date (nil if none).
      def write(out)
        result = compute
        dir, path = target(out)
        previous_date, previous = previous_data(dir)
        FileUtils.mkdir_p(dir)
        deltas = previous ? delta_lines(result, previous) : []
        File.write(path, render(result, previous_date, deltas))
        Run.new(path: path, summary: summary(result, previous_date, previous, deltas, path),
                previous_date: previous_date)
      end

      # The stdout summary without writing (no board on this box).
      def summary_only
        result = compute
        summary(result, nil, nil, [], nil)
      end

      private

      # -- the outside list ----------------------------------------------------

      def iso_table
        @iso_table ||= read_iso_table
      end

      def read_iso_table
        raise MissingTable, "no ISO 639-3 table at #{@iso_path} (pin it from #{ISO_URL})" unless
          File.file?(@iso_path)

        lines = File.readlines(@iso_path, chomp: true, encoding: "bom|utf-8")
        lines.drop(1).each_with_object({}) do |line, acc|
          id, part2b, part2t, part1, scope, type, name = line.delete_suffix("\r").split("\t", -1)
          next if id.to_s.empty?

          acc[id] = { part2b: part2b, part2t: part2t, part1: part1, scope: scope, type: type, name: name }
        end
      end

      def aliases(table)
        @aliases ||= table.each_with_object({}) do |(id, row), acc|
          [row[:part2b], row[:part2t], row[:part1]].each do |code|
            acc[code] ||= id unless code.to_s.empty?
          end
        end
      end

      def iso_of(code, table)
        return nil if code.to_s.empty?
        return code if table.key?(code)

        aliases(table)[code]
      end

      def pin_note
        digest = Digest::SHA256.file(@iso_path).hexdigest
        return nil if digest == PIN_SHA256

        "the ISO table at #{@iso_path} differs from the pin of 2026-12-20 (sha256 #{digest[0, 12]}…): " \
          "re-pin its README when the new table is meant"
      end

      # -- placing catalog codes -----------------------------------------------

      # {iso => {code => true}} for every catalog code placed on the list,
      # and [[code, passages]] for codes placed nowhere (largest first).
      def place_codes(table)
        @placements = Hash.new { |hash, key| hash[key] = place(key.first, key.last, table) }
        codes = @catalog[:source_stats_languages].join(:sources, id: :source_id)
                                                 .select_map([Sequel[:source_stats_languages][:language],
                                                              Sequel[:sources][:slug],
                                                              Sequel[:source_stats_languages][:passages]])
        placed = Hash.new { |hash, key| hash[key] = {} }
        unplaced = Hash.new(0)
        codes.each do |code, slug, passages|
          iso = @placements[[code, slug]]
          iso ? placed[iso][code] = true : unplaced[code] += passages
        end
        [placed, unplaced.sort_by { |code, passages| [-passages, code] }]
      end

      def place(code, slug, table)
        resolution = @lects&.resolution(code, source: slug)
        if resolution&.basis
          match = Nabu::Lects.parse_id(resolution.id)
          if match
            bare = match[:stage].nil? && match[:variety].nil? && match[:ortho].nil?
            return iso_of(match[:anchor], table) || identity(code, table) if bare

            return identity(code, table) || iso_of(match[:anchor], table)
          end
        end
        identity(code, table)
      end

      def identity(code, table)
        iso_of(code, table) || iso_of(code.to_s.split("-").first, table)
      end

      # -- per-language rows ---------------------------------------------------

      def language_row(iso, row, codes)
        sums = totals[iso]
        staged = row[:type] == HISTORICAL ? stage_holding(iso, codes.keys) : nil
        on_node = staged&.documents&.positive?
        Language.new(iso: iso, name: row[:name], type: row[:type],
                     codes: (codes.keys + (on_node ? [staged.lect] : [])).sort,
                     passages: sums[:passages] + (on_node ? staged.passages : 0),
                     documents: sums[:documents] + (on_node ? staged.documents : 0), entries: sums[:entries],
                     gold: sums[:gold], silver: sums[:silver],
                     earliest: sums[:centuries].min, latest: sums[:centuries].max,
                     pointed: pointed(iso))
      end

      # What the registry node +iso+ names under another anchor holds, its
      # own stored codes excluded; nil when it names no such node.
      def stage_holding(iso, codes)
        node = registry_node(iso) or return nil

        Nabu::Query::LectHoldings.count(@catalog, node, exclude_codes: codes + [iso])
      end

      # The dictionaries filed under another code that answer for +iso+
      # (config/dictionary_pointers.yml), "slug (n entries)" each.
      def pointed(iso)
        return [] unless @pointers

        @pointers.targets(@catalog, iso).map { |target| "#{target.slug} (#{number(target.entries)} entries)" }
      end

      # {iso => sums}: one pass over each derived table's rows.
      def totals
        @totals ||= begin
          sums = Hash.new do |hash, key|
            hash[key] = { passages: 0, documents: 0, entries: 0, gold: 0, silver: 0, centuries: [] }
          end
          texts.each do |(code, slug), stats|
            iso = @placements[[code, slug]] or next
            sums[iso][:passages] += stats[:passages]
            sums[iso][:documents] += stats[:documents]
          end
          dictionaries.each do |(code, slug), count|
            iso = @placements[[code, slug]] or next
            sums[iso][:entries] += count
          end
          lemmas.each do |(code, grade), count|
            iso = @placements[[code, nil]] or next
            sums[iso][grade.to_sym] += count if %w[gold silver].include?(grade)
          end
          curve_centuries.each do |(code, slug), list|
            iso = @placements[[code, slug]] or next
            sums[iso][:centuries].concat(list)
          end
          sums
        end
      end

      def texts
        @texts ||= @catalog[:source_stats_languages].join(:sources, id: :source_id)
                                                    .select_map([Sequel[:source_stats_languages][:language],
                                                                 Sequel[:sources][:slug],
                                                                 Sequel[:source_stats_languages][:documents],
                                                                 Sequel[:source_stats_languages][:passages]])
                                                    .each_with_object({}) do |(code, slug, docs, passages), acc|
          acc[[code, slug]] = { documents: docs, passages: passages }
        end
      end

      def dictionaries
        @dictionaries ||= @catalog[:dictionary_stats].join(:sources, id: :source_id)
                                                     .select_map([Sequel[:dictionary_stats][:language],
                                                                  Sequel[:sources][:slug],
                                                                  Sequel[:dictionary_stats][:entries]])
                                                     .each_with_object(Hash.new(0)) do |(code, slug, count), acc|
          acc[[code, slug]] += count
        end
      end

      # Distinct lemmas per (code, grade); resolved without a source (the
      # rollup's lemma counts are not split per source here).
      def lemmas
        @lemmas ||= @catalog[:lemma_rollup].exclude(lemma: "")
                                           .group(:language, :grade)
                                           .select(:language, :grade,
                                                   Sequel.function(:count, :lemma).distinct.as(:lemmas))
                                           .to_h { |row| [[row[:language], row[:grade]], row[:lemmas]] }
      end

      def curve_rows
        @curve_rows ||= @catalog[:language_curve].join(:sources, id: :source_id)
                                                 .group(Sequel[:language_curve][:language], Sequel[:sources][:slug],
                                                        Sequel[:language_curve][:century],
                                                        Sequel[:language_curve][:basis])
                                                 .select(Sequel[:language_curve][:language],
                                                         Sequel[:sources][:slug],
                                                         Sequel[:language_curve][:century],
                                                         Sequel[:language_curve][:basis],
                                                         Sequel.function(:sum, Sequel[:language_curve][:passages])
                                                               .as(:passages))
                                                 .all
      end

      def curve_centuries
        @curve_centuries ||= curve_rows.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |row, acc|
          acc[[row[:language], row[:slug]]] << row[:century] if row[:century]
        end
      end

      def period_totals
        totals = PERIODS.to_h { |label, _| [label, 0] }.merge(UNDATED => 0)
        curve_rows.each do |row|
          century = row[:century]
          label = century ? PERIODS.find { |_, range| range.cover?(century) }&.first : UNDATED
          totals[label || UNDATED] += row[:passages]
        end
        totals
      end

      def basis_totals
        curve_rows.each_with_object(Hash.new(0)) { |row, acc| acc[row[:basis] || UNDATED] += row[:passages] }
                  .sort.to_h
      end

      def under_parent(historical, languages)
        lect_docs = @catalog[:lect_stats].where(kind: "lect").to_h { |row| [row[:key], row[:documents]] }
        historical.select { |row| row.status == :nothing }.filter_map do |row|
          lect = registry_node(row.iso) or next
          match = Nabu::Lects.parse_id(lect) or next
          anchor_iso = iso_of(match[:anchor], iso_table)
          anchor = anchor_iso && languages[anchor_iso]
          anchor_held = anchor ? anchor.status != :nothing : false
          documents = lect_docs[lect]
          next unless documents&.positive? || anchor_held

          UnderParent.new(iso: row.iso, name: row.name, lect: lect, documents: documents, anchor_held: anchor_held)
        end
      end

      # The registry node an ISO code names, when it is a node UNDER another
      # anchor: a stage's own iso field, or a codemap row to a stage or
      # variety. A codemap row to a bare anchor (omn → lab: Minoan is the
      # language of the Linear A corpus) names a sibling, not a parent, and
      # is not counted here.
      def registry_node(iso)
        return @stage_isos[iso] if @stage_isos.key?(iso)

        resolution = @lects&.resolution(iso)
        return nil unless resolution&.basis

        match = Nabu::Lects.parse_id(resolution.id)
        return nil unless match && match[:anchor] != iso
        return nil if match[:stage].nil? && match[:variety].nil?

        resolution.id
      end

      def largest(languages)
        languages.values.select { |row| row.passages.positive? }.max_by(LARGEST, &:passages)
      end

      # -- output --------------------------------------------------------------

      def target(out)
        name = "coverage-yardstick-#{@today.iso8601}.md"
        return [out, File.join(out, name)] if File.directory?(out) || File.extname(out).empty?

        [File.dirname(out), out]
      end

      def previous_data(dir)
        return [nil, nil] unless File.directory?(dir)

        dated = Dir.children(dir).sort.filter_map do |entry|
          stamp = entry[FILE_PATTERN, 1] or next
          date = Date.iso8601(stamp)
          [date, File.join(dir, entry)] if date < @today
        end
        date, path = dated.max_by(&:first)
        return [nil, nil] unless path

        line = File.foreach(path, encoding: Encoding::UTF_8).find { |each| each.include?(DATA_MARK) }
        return [nil, nil] unless line

        [date, JSON.parse(line[/#{DATA_MARK}\s*(\{.*\})\s*-->/o, 1])]
      rescue JSON::ParserError, Date::Error
        [nil, nil]
      end

      def headline(result)
        {
          "historical" => result.historical.size,
          "held" => result.list(:held).size,
          "dictionary_only" => result.list(:dictionary_only).size,
          "records" => result.list(:records).size,
          "nothing" => result.list(:nothing).size,
          "under_parent" => result.under_parent.size,
          "small" => result.list(:small).size,
          "text_only" => result.list(:text_only).size
        }
      end

      HEADLINE_LABELS = {
        "historical" => "ISO 639-3 historical languages", "held" => "Held as text",
        "dictionary_only" => "Dictionary only", "records" => "Records, no text", "nothing" => "Nothing held",
        "under_parent" => "… of which held under a parent code", "small" => "Held, under 5,000 passages",
        "text_only" => "Text, no dictionary"
      }.freeze
      private_constant :HEADLINE_LABELS

      def data(result)
        { "date" => result.date.iso8601, "headline" => headline(result),
          "languages" => result.historical.to_h do |row|
            [row.iso, { "status" => row.status.to_s, "passages" => row.passages, "entries" => row.entries }]
          end }
      end

      def signed(number) = number.zero? ? "±0" : format("%+d", number)

      def delta_lines(result, previous)
        before = previous.fetch("languages", {})
        names = result.languages
        lines = []
        result.historical.each do |row|
          was = before[row.iso]
          old = was ? was["status"].to_sym : :nothing
          next if old == row.status

          lines << "#{row.iso} (#{row.name}): #{STATUS_WORDS.fetch(old, old)} → #{STATUS_WORDS.fetch(row.status)}"
        end
        moved = result.historical.filter_map do |row|
          change = row.passages - before.dig(row.iso, "passages").to_i
          [row, change] unless change.zero?
        end
        moved.max_by(DELTA_ROWS) { |_, change| change.abs }.each do |row, change|
          lines << "#{row.iso} (#{names[row.iso].name}): passages #{signed(change)}"
        end
        lines
      end

      def summary(result, previous_date, previous, deltas, path)
        old = previous&.fetch("headline", {}) || {}
        lines = ["coverage:yardstick — #{result.date} — the library against ISO 639-3's historical class"]
        headline(result).each do |key, value|
          suffix = previous ? " (#{signed(value - old[key].to_i)})" : ""
          lines << format("  %<label>-42s %<value>d%<suffix>s", label: HEADLINE_LABELS.fetch(key).downcase,
                                                                value: value, suffix: suffix)
        end
        bare = result.largest.reject { |row| (row.gold + row.silver).positive? }
        lines << "  largest #{LARGEST} languages without gold or silver lemmas: #{bare.size} " \
                 "(#{bare.map(&:iso).join(', ')})"
        lines << "  catalog codes placed on no ISO code: #{result.unplaced.size}"
        if previous_date
          lines << "Deltas against #{previous_date}:"
          lines.concat(deltas.empty? ? ["  none"] : deltas.map { |line| "  #{line}" })
        end
        lines << "NOTE  #{result.pin_note}" if result.pin_note
        lines << "written: #{path}" if path
        lines.join("\n")
      end

      def number(value) = value.to_s.reverse.scan(/\d{1,3}/).join(",").reverse

      def century(value)
        value ? Nabu::Timeline.century_label(value) : "—"
      end

      def render(result, previous_date, deltas)
        heads = headline(result)
        out = []
        out << "# Coverage yardstick — #{result.date}"
        out << ""
        out << "The library's derived language tables read against ISO 639-3's class of historical " \
               "languages (Language_Type H). Codes from iso639-3.sil.org (#{ISO_URL}), pinned copy; " \
               "generated by `rake coverage:yardstick`, read-only."
        out << "Deltas against #{previous_date}." if previous_date
        out << "" << "> NOTE #{result.pin_note}" if result.pin_note
        out << "" << "## Headline" << "" << "| Measure | Count |" << "|---|---|"
        heads.each { |key, value| out << "| #{HEADLINE_LABELS.fetch(key)} | #{value} |" }
        if previous_date
          out << "" << "## Deltas against #{previous_date}" << ""
          out.concat(deltas.empty? ? ["None."] : deltas.map { |line| "- #{line}" })
        end
        out << "" << "## The historical languages" << ""
        out << "| ISO | Language | Codes held | Passages | Documents | Dictionary entries | Gold lemmas | " \
               "Silver lemmas | Earliest | Latest | Status |"
        out << "|---|---|---|---:|---:|---:|---:|---:|---|---|---|"
        result.historical.sort_by { |row| [-row.passages, -row.entries, row.iso] }.each do |row|
          out << "| #{row.iso} | #{row.name} | #{row.codes.join(' ')} | #{number(row.passages)} | " \
                 "#{number(row.documents)} | #{number(row.entries)} | #{number(row.gold)} | #{number(row.silver)} | " \
                 "#{century(row.earliest)} | #{century(row.latest)} | #{STATUS_WORDS.fetch(row.status)} |"
        end
        render_lists(out, result)
        render_totals(out, result)
        out << "" << "<!-- #{DATA_MARK} #{JSON.generate(data(result))} -->"
        "#{out.join("\n")}\n"
      end

      def render_lists(out, result)
        {
          "Dictionary only" => :dictionary_only, "Text only (no dictionary)" => :text_only,
          "Held, under 5,000 passages" => :small, "Records, no text" => :records, "Nothing held" => :nothing
        }.each do |title, kind|
          rows = result.list(kind)
          out << "" << "## #{title} (#{rows.size})" << ""
          out << rows.map { |row| list_entry(row, kind) }.join(" · ")
        end
        pointed = result.list(:pointed)
        out << "" << "## Text, dictionary filed under another code (#{pointed.size})" << ""
        pointed.each do |row|
          out << "- #{row.iso} #{row.name} (#{number(row.passages)}) → #{row.pointed.join(', ')}"
        end
        out << "" << "## Held under a parent code (#{result.under_parent.size})" << ""
        result.under_parent.each do |row|
          held = row.documents ? "#{number(row.documents)} documents on the node" : "the parent holds text; not counted"
          out << "- #{row.iso} #{row.name} → #{row.lect} (#{held})"
        end
        out << "" << "## The #{LARGEST} largest languages and their lemma layer" << ""
        out << "| ISO | Language | Passages | Gold lemmas | Silver lemmas |" << "|---|---|---:|---:|---:|"
        result.largest.each do |row|
          out << "| #{row.iso} | #{row.name} | #{number(row.passages)} | #{number(row.gold)} | #{number(row.silver)} |"
        end
      end

      def list_entry(row, kind)
        documents = kind == :records ? "; #{number(row.documents)} documents" : ""
        "#{row.iso} #{row.name} (#{number(row.passages)} / #{number(row.entries)}#{documents})"
      end

      def render_totals(out, result)
        all = result.periods.values.sum
        share = ->(value) { all.zero? ? "—" : format("%.1f%%", 100.0 * value / all) }
        out << "" << "## Passages by period (all languages, language_curve)" << ""
        out << "| Period | Passages | Share |" << "|---|---:|---:|"
        result.periods.each { |label, value| out << "| #{label} | #{number(value)} | #{share.call(value)} |" }
        out << "" << "## Passages by date basis" << ""
        out << "| Basis | Passages | Share |" << "|---|---:|---:|"
        result.bases.each { |label, value| out << "| #{label} | #{number(value)} | #{share.call(value)} |" }
        out << "" << "## Catalog codes placed on no ISO code (#{result.unplaced.size})" << ""
        out << result.unplaced.map { |code, passages| "#{code} #{number(passages)}" }.join(" · ")
      end
    end
  end
end
