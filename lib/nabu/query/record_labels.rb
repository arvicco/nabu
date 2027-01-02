# frozen_string_literal: true

require_relative "date_basis"
require_relative "line_century"
require_relative "../timeline"
require_relative "../place_roles"
require_relative "../languages"
require_relative "../lects"
require_relative "../text_quality"

module Nabu
  module Query
    # The label facts a reader sees on every text and every dictionary
    # entry — language (or lect) by name, the family it descends from,
    # date, kind and place — read once for a page, never per hit. One code
    # path for the pages of `nabu server`, the assistants' tools and the
    # command line's hit line.
    #
    # Names come from the lect registry (Nabu::Lects: an anchor's or a
    # stage's name) and, for a code the registry does not hold, the
    # language names the library already holds (Nabu::Languages: the
    # curated dossier name, else the dictionaries' census). +family+ is
    # the top anchor of the lect's line of descent (the registry's parent
    # walk to its root); +branch+ the first-level branch below that root on
    # the same walk (the anchor whose parent edge reaches the root:
    # Italic, Hellenic, Semitic…), given only in a family large enough to
    # branch (BRANCHING_FAMILY_SIZE). The pages colour the language label
    # by branch, else family. Absent facts are absent keys, never
    # "unknown".
    class RecordLabels
      # const: the parent walk's guard against a cycle in a hand-edited
      # registry (no line of descent is near this deep).
      MAX_DESCENT = 40
      # A family whose registry line holds at least this many anchors is
      # coloured by its first-level branches (Indo-European, Uralic,
      # Austronesian, Afro-Asiatic, Sino-Tibetan in the registry of
      # 2026-12); a smaller one keeps one colour for all its languages.
      # Read against the registry as loaded, never a census of the library.
      BRANCHING_FAMILY_SIZE = 20
      # A stage named only by a period word plus a dialect ("Old
      # Babylonian") does not read alone on a card: its anchor's name is
      # added ("Old Babylonian Akkadian"). A stage named otherwise
      # ("Demotic", "Riksmål", "Ruthenian (prosta mova)") is a name in its
      # own right and stays as the registry has it.
      PERIOD_WORDS = %w[old middle new neo late early archaic classical standard].freeze

      # The registry facts the walk needs, computed once per loaded
      # registry: {root anchor => anchors on its line}, the anchors some
      # other anchor descends from, and every anchor's folded name.
      CENSUS = ObjectSpace::WeakKeyMap.new

      # const: the holding roles that are the work's own text (an edition or
      # an excerpt) — a translation's or a witness's date is its own.
      WORK_ROLES = %w[edition excerpt].freeze
      # const: the classes that date a work across its editions.
      WORK_CLASSES = [DateBasis::COMPOSITION, DateBasis::LIFETIME].freeze
      # const: the timeline's precision word for a date its source gives as
      # approximate ("Around 1362", "c. 1500") — the hit prints it "ca.",
      # the house form the language card's circa bands already use.
      CIRCA = "circa"

      # +qualities+: { source slug => text-quality label } (the registry's,
      # TierList#text_qualities, handed in — this layer reads no registry
      # of its own); nil leaves the quality fact out.
      def initialize(catalog:, lects: nil, branching_family_size: BRANCHING_FAMILY_SIZE, qualities: nil)
        @catalog = catalog
        @lects = lects
        @qualities = qualities
        @branching_family_size = branching_family_size
        @languages = Languages.new(catalog: catalog)
        @names = {}
        @descents = {}
      end

      # {language_name:, lect_name:, family:, branch:} for a record in
      # +language+ (and, when it carries one, +lect+) — each key present
      # only when held.
      def names(language, lect: nil)
        labels = {}
        name = language_name(language)
        labels[:language_name] = name if name
        lect_record = lect && @lects&.lect(lect)
        labels[:lect_name] = lect_name(lect_record) if lect_record
        id = lect_record ? lect : language
        top = family(id)
        labels[:family] = top if top
        fork = branch(id)
        labels[:branch] = fork if fork
        labels
      end

      # The lect's name as it reads alone on a card (PERIOD_WORDS): the
      # registry's name, with the anchor language's name added after a
      # stage named only by period and dialect.
      def lect_name(record)
        return record.name unless record.stage && @lects

        stage = @lects.lect("#{record.anchor}:#{record.stage}")&.name
        anchor = @lects.lect(record.anchor)&.name
        return record.name if stage.nil? || anchor.nil? || stands_alone?(record, stage, anchor)

        record.name.sub(stage, "#{stage} #{anchor}")
      end

      # The first-level branch of +id+'s family (the anchor just below the
      # root on its parent walk), in a family of BRANCHING_FAMILY_SIZE or
      # more anchors; nil at the root itself, in a smaller family, or off
      # the registry.
      def branch(id)
        line = descent(id) or return nil
        return nil if line.size < 2 || census[:sizes].fetch(line.last, 0) < @branching_family_size

        line[-2]
      end

      # The registry's name for +code+ (an anchor, or a code the codemap
      # sends to one), else the library's own name for it; nil when
      # neither holds one.
      def language_name(code)
        return nil if code.nil? || code.to_s.empty?

        key = code.to_s
        return @names[key] if @names.key?(key)

        @names[key] = registry_name(key) || @languages.name(key) || resolved_name(key)
      end

      # The top anchor of +id+'s line of descent (a lect id or a bare
      # code the codemap may send to one); nil when the registry does not
      # place it.
      def family(id)
        descent(id)&.last
      end

      # { passage urn => {date:, lect:, lect_basis:, kind:, place:} } for
      # the passages in +urns+, each key present only when held — four
      # indexed reads for the page (the passages' documents, their facet
      # rows, their primary dated rows, their place rows).
      def passages(urns)
        return {} if urns.empty?

        document_of = @catalog[:passages].where(urn: urns.uniq).select_hash(:urn, :document_id)
        facts = documents(document_of.values.uniq)
        document_of.each_with_object({}) do |(urn, id), labels|
          labels[urn] = facts.fetch(id, {})
        end
      end

      # { document id => {date:, lect:, lect_basis:, kind:, place:} } — the
      # same facts keyed by document.
      def documents(document_ids)
        return {} if document_ids.empty?

        facts = Hash.new { |hash, id| hash[id] = {} }
        dates(document_ids).each { |id, date| facts[id][:date] = date }
        facets(document_ids).each { |id, row| facts[id].merge!(row) }
        places(document_ids).each { |id, place| facts[id][:place] = place }
        text_qualities(document_ids).each { |id, quality| facts[id][:text_quality] = quality }
        facts.default_proc = nil
        facts
      end

      # { document id => its source's text-quality label } — every label
      # but edited (Nabu::TextQuality.tag: ordinary text carries none);
      # {} without +qualities+. One keyed read.
      def text_qualities(document_ids)
        return {} if @qualities.nil? || @qualities.values.none? { |value| TextQuality.tag(value) }

        @catalog[:documents].join(:sources, id: :source_id).where(Sequel[:documents][:id] => document_ids)
                            .select_map([Sequel[:documents][:id], Sequel[:sources][:slug]])
                            .each_with_object({}) do |(id, slug), held|
          tag = TextQuality.tag(@qualities[slug])
          held[id] = tag if tag
        end
      end

      # { dictionary slug => the shelf's own lect } for the shelves in
      # +slugs+ whose census row names a lect other than the shelf's
      # language code (the registry's own node: a reconstruction shelf's
      # proto-language, a staged shelf's period). One read on the
      # precompiled dictionary census; {} without it.
      def shelf_lects(slugs)
        return {} if slugs.empty? || !@catalog.table_exists?(:dictionary_stats)

        @catalog[:dictionary_stats].where(slug: slugs.uniq).exclude(lect: nil)
                                   .select(:slug, :language, :lect).all
                                   .reject { |row| row[:lect] == row[:language] }
                                   .to_h { |row| [row[:slug], row[:lect]] }
      end

      # The kind rows of the document at +document_urn+ ([{value:, raw:}],
      # raw only when held — the document record's own `kind` shape); []
      # when it is unclassed. One indexed read.
      def document_kinds(document_urn)
        return [] unless @catalog.table_exists?(:document_facets)

        id = @catalog[:documents].where(urn: document_urn).get(:id) or return []
        @catalog[:document_facets].where(document_id: id, facet: "kind").order(:id)
                                  .select(:value, :raw).all
                                  .map { |row| { value: row[:value], raw: row[:raw] }.compact }
      end

      # The facts as the command line's hit line prints them: language or
      # lect by name · date · kind · place · licence, the parts held,
      # " · "-joined (the line already prints the bare code in brackets, so
      # a language nobody names adds nothing here).
      def self.line(names:, facts:, license_class: nil)
        parts = [names[:lect_name] || names[:language_name]]
        date = facts[:date]
        parts << "#{date[:span]} (#{date[:basis_label] || DateBasis.label(date[:basis])})" if date && date[:span]
        parts << facts[:kind] if facts[:kind]
        parts << facts[:place] if facts[:place]
        parts << license_class if license_class
        parts << facts[:text_quality] if facts[:text_quality]
        parts.compact.reject { |part| part.to_s.empty? }.join(" · ")
      end

      private

      def registry_name(code)
        @lects&.lect(code)&.name
      end

      # A code the registry holds only through the codemap (a collection's
      # own spelling of a language): the name of the anchor it resolves to.
      def resolved_name(code)
        return nil unless @lects

        record = @lects.lect(@lects.resolve(code)) or return nil
        @lects.lect(record.anchor)&.name
      end

      # The anchors on +id+'s line of descent, its own first, the root
      # last (a lect id, or a bare code the codemap may send to one); nil
      # when the registry does not place it.
      def descent(id)
        return nil if id.nil? || @lects.nil?

        key = id.to_s
        return @descents[key] if @descents.key?(key)

        start = @lects.lect(key) ? key : @lects.resolve(key)
        @descents[key] = @lects.lect(start) ? walk(start) : nil
      end

      # The anchors from +id+ up its parent edges to the root.
      def walk(id)
        line = [Lects.parse_id(id)[:anchor]]
        current = id
        MAX_DESCENT.times do
          parent = @lects.parent_of(current)
          break if parent.nil? || @lects.lect(parent).nil?

          anchor = Lects.parse_id(parent)[:anchor]
          line << anchor unless line.last == anchor
          current = parent
        end
        line
      end

      def census
        CENSUS[@lects] ||= begin
          sizes = Hash.new(0)
          parents = Set.new
          @lects.anchor_codes.each do |code|
            line = walk(code)
            sizes[line.last] += 1
            parents << line[1] if line[1]
          end
          names = @lects.anchor_codes.filter_map { |code| @lects.lect(code)&.name }.to_set { |name| fold(name) }
          { sizes: sizes, parents: parents, names: names }
        end
      end

      # Does a stage name read alone? A reconstruction ("Proto-Semitic"),
      # a stage of a family node, a name sharing a word with its anchor's
      # ("Koine Greek", "Old Leonese" under Asturleonese), a name holding
      # another registered language's whole name ("Middle Russian span"),
      # or one not opened by a period word.
      def stands_alone?(record, stage, anchor)
        return true if record.mode == :reconstructed || census[:parents].include?(record.anchor)

        own = words(anchor)
        mine = words(stage)
        return true if mine.any? { |w| own.any? { |o| o.include?(w) || w.include?(o) || o[0, 5] == w[0, 5] } }
        return true if mine.any? { |w| census[:names].include?(w) }

        !PERIOD_WORDS.include?(fold(stage).split(/[^a-z]+/).first)
      end

      def fold(text)
        text.unicode_normalize(:nfd).gsub(/\p{M}/, "").downcase
      end

      def words(text)
        fold(text).split(/[^a-z]+/).reject { |word| word.size < 4 }
      end

      # The primary dated row's span, basis and century, dated documents
      # only. The row is Query::DateBasis's (the row `nabu show` renders
      # and a sort: "date" page prints: document grain, a bound held,
      # composition before artifact before attributed before edition before
      # a silver estimate, then the earliest, then the row id); its century
      # is that row's midpoint (DateBasis.century), or "not placed in a
      # century" for a document the count by century places in none
      # (LineCentury.of, Store::CenturyPlacement) — not the lemma card's
      # envelope, which reads the whole timeline. The signed bounds ride
      # beside the span (not_before/not_after, negative = BCE, each present
      # when held) for a reader that computes with the years; and when the
      # primary row is not an edition's, the earliest print year a document-
      # grain edition row holds stays available as `edition` (a span).
      #
      # A document the timeline dates only by its print, or not at all — a
      # treebank's edition, a second edition of a dated work — takes its
      # WORK's date where another edition or excerpt of the same work (the
      # work registry) carries one (work_rows): the date is the work's
      # (`by_work` true) and the print year rides as `edition`. A
      # translation is never dated by its work. `basis_label` is what a
      # reader is shown for the class (DateBasis.label). A row whose source
      # gives the date as approximate (precision "circa") prints its span
      # "ca. 1362 CE" and carries `circa` true.
      # The documents the count by century places in none, read once.
      def unplaced_ids = @unplaced_ids ||= Store::CenturyPlacement.unplaced_ids(@catalog)

      def dates(document_ids)
        primary = DateBasis.primary_rows(@catalog, document_ids)
        printed = document_ids.reject { |id| primary[id] && primary[id][:date_class] != DateBasis::EDITION }
        by_work = work_rows(printed)
        primary = primary.merge(by_work)
        editions = edition_spans(primary.reject { |_, row| row[:date_class] == DateBasis::EDITION }.keys)
        primary.to_h do |id, row|
          klass = row[:date_class] || DateBasis::ARTIFACT
          circa = row[:precision] == CIRCA
          span = Timeline.format_span(row[:not_before], row[:not_after])
          date = { span: circa && span ? "ca. #{span}" : span, basis: klass,
                   basis_label: DateBasis.label(klass),
                   century: LineCentury.label(LineCentury.of(row[:not_before], row[:not_after],
                                                             document_id: id, unplaced: unplaced_ids)) }
          date[:not_before] = row[:not_before] if row[:not_before]
          date[:not_after] = row[:not_after] if row[:not_after]
          date[:edition] = editions[id] if editions[id]
          date[:by_work] = true if by_work.key?(id)
          date[:circa] = true if circa
          [id, date]
        end
      end

      # { document id => the best composition or lifetime row of another
      # edition or excerpt of its work } for +document_ids+ that are
      # themselves an edition or excerpt — ranked as DateBasis ranks a
      # document's own rows (the work-date lane first). {} without the
      # work registry.
      def work_rows(document_ids)
        holdings = :work_documents
        return {} if document_ids.empty? || !@catalog.table_exists?(holdings) || !@catalog.table_exists?(:works)

        mine = @catalog[holdings].where(document_id: document_ids, role: WORK_ROLES).select(:document_id, :work_id)
        axes = Sequel[:document_axes]
        rows = @catalog.from(mine.as(:mine))
                       .join(Sequel[holdings].as(:them), work_id: Sequel[:mine][:work_id])
                       .join(:document_axes, document_id: Sequel[:them][:document_id])
                       .where(Sequel[:them][:role] => WORK_ROLES, axes[:date_class] => WORK_CLASSES,
                              axes[:passage_seq_from] => nil)
                       .exclude(Sequel[:them][:document_id] => Sequel[:mine][:document_id])
                       .exclude(axes[:not_before] => nil, axes[:not_after] => nil)
                       .select(Sequel[:mine][:document_id], axes[:id], axes[:not_before], axes[:not_after],
                               axes[:date_class], axes[:axis_source], axes[:precision]).all
        rows.group_by { |row| row[:document_id] }.transform_values do |own|
          own.min_by { |row| [DateBasis.rank(row), row[:not_before] || row[:not_after], row[:id]] }
        end
      end

      # { document id => its earliest edition-class row's span }.
      def edition_spans(document_ids)
        return {} if document_ids.empty?

        @catalog[:document_axes].where(document_id: document_ids, passage_seq_from: nil,
                                       date_class: DateBasis::EDITION)
                                .where(Sequel.|(Sequel.~(not_before: nil), Sequel.~(not_after: nil)))
                                .select(:document_id, :id, :not_before, :not_after).all
                                .group_by { |row| row[:document_id] }
                                .transform_values do |rows|
                                  row = rows.min_by { |each| [each[:not_before] || each[:not_after], each[:id]] }
                                  Timeline.format_span(row[:not_before], row[:not_after])
                                end
      end

      # The lect facet row (value + its provenance basis) and the kind rows
      # (" · "-joined values, row order) of each document.
      def facets(document_ids)
        return {} unless @catalog.table_exists?(:document_facets)

        rows = @catalog[:document_facets].where(document_id: document_ids, facet: %w[lect kind])
                                         .order(:id).select(:document_id, :facet, :value, :raw).all
        rows.group_by { |row| row[:document_id] }.transform_values do |own|
          fields = {}
          lect = own.find { |row| row[:facet] == "lect" }
          if lect
            fields[:lect] = lect[:value]
            fields[:lect_basis] = lect[:raw] if lect[:raw]
          end
          kinds = own.select { |row| row[:facet] == "kind" }.map { |row| row[:value] }.uniq
          fields[:kind] = kinds.join(" · ") unless kinds.empty?
          fields
        end
      end

      # The place named on the document's document-grain axis rows, the
      # primary row's first (the date rank, then row id). A role place
      # (Nabu::PlaceRoles: a letter's destination, its sender's place)
      # answers only where no main row names one, and says its role.
      def places(document_ids)
        return {} unless @catalog.table_exists?(:document_axes)

        @catalog[:document_axes].where(document_id: document_ids, passage_seq_from: nil)
                                .exclude(place_name: nil).exclude(place_name: "")
                                .select(:document_id, :id, :place_name, :date_class, :axis_source).all
                                .group_by { |row| row[:document_id] }
                                .transform_values do |rows|
                                  row = rows.min_by do |candidate|
                                    [Nabu::PlaceRoles.role?(candidate[:axis_source]) ? 1 : 0,
                                     DateBasis.rank(candidate), candidate[:id]]
                                  end
                                  Nabu::PlaceRoles.labelled(row[:place_name], row[:axis_source])
                                end
      end
    end
  end
end
