# frozen_string_literal: true

require "json"

require_relative "sibling_families"
require_relative "sibling_edition"
require_relative "folio_parallel"
require_relative "stated_parallel"
require_relative "language_aliases"

module Nabu
  module Query
    # `nabu show URN --parallel [LANG]` (P7-4, span-grouped P8-1b): resolve a
    # document or passage urn to the sibling edition of the same CTS work in a
    # target language and align the two passage lists by citation suffix.
    #
    # == Why citation suffixes are enough
    #
    # CTS editions of one work share the work's citation scheme
    # (conventions.md §2): urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1
    # and …perseus-eng4:1.1 cite the same Iliad line. So alignment needs no
    # stored links — a passage urn minus its document urn (":1.1") is the
    # alignment key, and any two editions of the work pair wherever those
    # suffixes are equal.
    #
    # == Span grouping (P8-1b — the owner feedback)
    #
    # Pure suffix-equality pairing works for verse-for-verse translations, but
    # card-cited prose translations (both English Homers) anchor ONE block of
    # text at a card's first line — e.g. the eng card :1.1 renders the whole
    # of Greek lines 1.1..1.43. The old pair-only rendering paired that block
    # with :1.1 and dashed every following line "—" ("frankly, not that
    # parallel," the owner). So alignment is now SPAN-GROUPED:
    #
    #   * Each translation suffix that also exists in the original is an ANCHOR.
    #     It OWNS the original passages from its own position up to (not
    #     including) the next anchor's position, computed over the FULL original
    #     document's suffix order — not just the queried slice. So a range
    #     1.5-1.10 is still covered by the card anchored at 1.1 even though 1.1
    #     lies outside the slice (the case that used to render all-"—").
    #   * A 1:1 anchor — owning exactly ONE original whose suffix equals the
    #     anchor — is a verse pair (:pair), rendered in the compact pair form.
    #     Verse-for-verse translations are all pairs and render byte-identically
    #     to the pre-P8-1b output.
    #   * An anchor owning a SPAN (more than one original, or one whose suffix
    #     differs from the anchor) is a coarse block (:block): the original
    #     lines first, then the translation once, labeled with its full coverage
    #     in the original's numbering and — when a slice shows only part of it —
    #     an explicit clip note.
    #   * Original passages that no anchor owns (they precede the first anchor)
    #     stay honest one-sided rows (:original). Translation suffixes absent
    #     from the original entirely stay one-sided the other way
    #     (:translation) — a translation-only block never becomes an owning
    #     anchor. An anchor suffix the original somehow lacks simply is not an
    #     anchor, so its block degrades to a one-sided :translation row.
    #
    # == The queried slice
    #
    # A range urn (P7-6) slices the QUERIED (original) document. Ownership is
    # still computed over the full documents; a group then RENDERS iff its
    # coverage intersects the slice, the original rows shown are those inside
    # the slice, and a block is flagged `clipped` (with the shown sub-range)
    # when its coverage runs past the slice on either end.
    #
    # == Sibling selection
    #
    # Sibling = same work, document language = LANG, different urn. When
    # several qualify the highest version wins (numeric then letter:
    # eng10 > eng2), except that the work's OWN document outranks its
    # variants when it qualifies.
    #
    # WHAT COUNTS AS A WORK is declared per source in the registry
    # (`siblings:` on the sources.yml row, P34-0) and compiled by
    # Query::SiblingFamilies — see its class note for the full design
    # (the CTS dotted-version form; the urn:nabu `<work>-<variant>`
    # families, ORACC P13-4 first, whose passage suffixes are the work's
    # own line labels, so the same suffix span-grouping applies unchanged
    # and the paragraph-grained SAA units render exactly like the
    # card-cited English Homers; both directions resolve). A urn whose
    # source declares no family (treebanks) has no work notion and
    # therefore no siblings — Result#right is nil and the CLI says so.
    #
    # == Cross-source translation links (P48-r2)
    #
    # A document with NO sibling edition may still carry a links-journal
    # `kind=translation` edge (the Kangyur↔84000 crosswalk, producer #10).
    # When a +journal+ handle is given, such documents pair CROSS-SOURCE at
    # Degé folio/page grain through FolioParallel (see its class note for
    # the full design: page-run :block groups, both directions, the
    # container hop, the honest TranslationMismatch on a lang the edge
    # cannot serve). No journal / no edge keeps today's right-nil Result.
    #
    # == Stated parallels (StatedParallel)
    #
    # A text with no edition and no translation in LANG may still have a
    # PARALLEL a source states (SuttaCentral: SN 56.11 ↔ Toh 337). Such a
    # counterpart is offered after the translations and editions (role
    # :parallel), and paired at the grain the statement gives — the stated
    # place, else the whole other text — with alignment :stated and a note
    # in words naming who states it (Result#stated_by).
    #
    # == Resolution parity with `show` (P48-r2)
    #
    # locate() mirrors Show#run exactly — passage, document, range, then
    # the P44 CITATION PREFIX (`…:toh846a:3b` listing the page's lines):
    # whatever argument plain `show` resolves, `--parallel` resolves too,
    # slicing the queried side to the prefix's children.
    #
    # Show-family semantics: withdrawn passages are included, flagged — this is
    # an inspection surface (see Show's header for the rationale).
    class Parallel
      # A translation edge exists but --parallel LANG names a language the
      # edge's one counterpart is not in (CLI/MCP → honest error naming the
      # language that would work).
      # The message is a reader's (no flags, languages by name);
      # +counterpart_language+ is the code that would work, for the command
      # line's own hint.
      class TranslationMismatch < Nabu::Error
        attr_reader :counterpart_language

        def initialize(message = nil, counterpart_language: nil)
          super(message)
          @counterpart_language = counterpart_language
        end
      end
      # One side's passage: its citation suffix, urn, text, withdrawn flag.
      # +anchor+ is the suffix this line aligns AT when it differs from its
      # own citation — upstream's "corresp" annotation on prose-paragraph
      # translations (ETCSL P31-5: p1 anchors at :A.1). nil = anchor by own
      # suffix, the P8-1b default.
      Line = Data.define(:suffix, :urn, :text, :withdrawn, :anchor)

      # One aligned group. +kind+ is one of:
      #   :pair        1:1 verse — a single original whose suffix == anchor,
      #                with its translation. Compact pair form.
      #   :block       coarse — an anchor owning a SPAN of originals; renders
      #                the originals then the translation once + coverage label.
      #   :original    an original passage no anchor owns (one-sided).
      #   :translation a translation suffix absent from the original (one-sided).
      #
      # anchor is the owning translation suffix (nil for :original).
      # covers_first/covers_last are the full ownership span in the original's
      # numbering (nil for :translation). originals are the original Lines IN
      # THE RENDERED SLICE (all of them when unsliced); translation is the
      # translation Line (nil for :original). clipped is true when the slice
      # shows only part of the coverage; shown_first/shown_last name the shown
      # sub-range then (== covers_first/last when not clipped).
      #
      # +label+ (optional) names the grain of the pairing in a reader's
      # words ("folio 72b", "paragraphs 7.137–7.139", an approximate
      # position); +approximate+ marks a window opened at a proportional
      # position because the pair is aligned only as whole works.
      Group = Data.define(
        :kind, :anchor, :covers_first, :covers_last,
        :originals, :translation, :clipped, :shown_first, :shown_last, :label, :approximate
      ) do
        def initialize(label: nil, approximate: false, **fields)
          super
        end
      end

      # One document header: urn, title, language, and the translator a
      # translation's document states (nil for an original, or where none
      # is stated) — what tells two English editions of one work apart.
      Side = Data.define(:urn, :title, :language, :translator) do
        def initialize(translator: nil, **fields)
          super
        end
      end

      # left is always the queried document; right is the counterpart (nil
      # when none exists). scope is the queried passage's suffix (nil for a
      # document/range urn); groups are pre-filtered to the scope/slice.
      # other_languages: the other languages the passage's counterparts are
      # held in, beside the two shown (what a reader may ask for next).
      # alignment: how the two sides meet — :citation (shared citation
      # suffixes), :folio (the translation's marks of the original's
      # pages), :whole_work (only the documents are paired; the passage's
      # exact counterpart is not marked). alignment_note says the last in
      # a reader's words. role: what the right side is to the left —
      # :original, :translation, :parallel (a parallel a source states,
      # alignment :stated), or nil when the catalogue does not say.
      # stated_by: who states a :parallel ("SuttaCentral"), else nil.
      # other_editions: the work's other editions in the right side's
      # language by another stated translator (Counterparts with their
      # translator) — Murray's Iliad named beside Butler's.
      Result = Data.define(:left, :right, :groups, :scope, :other_languages,
                           :alignment, :alignment_note, :role, :stated_by, :other_editions) do
        def initialize(other_languages: [], alignment: nil, alignment_note: nil, role: nil, stated_by: nil,
                       other_editions: [], **fields)
          super
        end
      end

      # The language tried first when the reader names none and the passage
      # is not itself in it (the choice applies only where a work has
      # several counterparts).
      DEFAULT_LANG = "eng"

      # Lines of the other side shown, at a proportional position, beside a
      # passage of a pair aligned only as whole works.
      # const: a render cap, not a corpus census
      WHOLE_WORK_WINDOW = 7

      # The document's first citation keys an edition is asked for when none
      # carries the queried passage (#key_sharer).
      # const: a statement-size bound (keys probed per edition), not a census
      KEY_SAMPLE = 50

      WHOLE_WORK_NOTE =
        "These two texts are paired as whole works: the exact counterpart of this passage is " \
        "not marked. The other side is opened at the same proportion of the way through, " \
        "which is only approximate."

      # +families+ (P34-0): the registry-declared work patterns — by default
      # the shipped sources.yml compile. The ten per-source regex constants
      # that used to live here retired into `siblings:` declarations; see
      # SiblingFamilies for the design note on what each encoded.
      # +journal+ (P48-r2): a read handle on the links journal, or nil —
      # enables the cross-source translation-edge arm (class note).
      # +names+: anything answering #language_name(code) (RecordLabels) —
      # the languages a refusal names in words; nil falls back to the
      # library's own names.
      def initialize(catalog:, families: SiblingFamilies.default, journal: nil, names: nil)
        @catalog = catalog
        @families = families
        @journal = journal
        @names = names
      end

      # Resolve +urn+ (document, passage, range, or citation prefix) and
      # align against the +lang+ sibling — or, when no sibling exists, the
      # translation-edge counterpart (class note). Returns a Result, or nil
      # when the urn is unknown. A range with a bad endpoint raises
      # Range::Error; a lang the translation edge cannot serve raises
      # TranslationMismatch (CLI → exit 1 either way).
      #
      # +lang+ nil = the reader named no language: the OTHER side of the
      # passage's own pairing, whatever its language — never the passage's
      # own language. Only where the work has several counterparts does a
      # choice apply (#counterparts): English first when the passage is not
      # English, otherwise the original; the rest in the catalogue's order
      # of the work's editions (an aligned source's column order: the
      # Sanskrit of a Polyglotta text before its Tibetan), preferring an
      # edition that carries the queried passage.
      #
      # Among several editions in one language, the one that carries the
      # queried passage (or, for a whole document or range, its first
      # passage) is preferred before the version rule: a recension that
      # lacks the sentence would pair nothing, or worse, stretch a distant
      # anchor over it.
      def run(urn, lang: nil)
        document, scope, slice = locate(urn)
        return nil if document.nil?

        carries = carrier(document, scope || slice&.first)
        offered = counterpart_list(document, carries)
        right, groups, alignment = if lang
                                     pairing_for(document, lang, carries)
                                   else
                                     default_pairing(document, offered, carries)
                                   end
        others = remaining_languages(offered, document, alignment == :stated ? right.row : right)
        if right.nil?
          return Result.new(left: side(document), right: nil, groups: [], scope: scope, other_languages: others)
        end
        return stated_result(document, right, scope, slice, others) if alignment == :stated

        role = offered.find { |c| c.urn == right.fetch(:urn) }&.role || role_of(document, right)
        alignment = :whole_work if whole_work?(groups, document, alignment)
        groups = if alignment == :whole_work && scope
                   [approximate_group(document, right, scope)].compact
                 elsif scope || slice
                   clip(groups, scope ? [scope] : slice)
                 else
                   groups
                 end
        shown = side(right)
        Result.new(left: side(document), right: shown, groups: groups, scope: scope, other_languages: others,
                   alignment: alignment, alignment_note: alignment == :whole_work ? WHOLE_WORK_NOTE : nil,
                   role: role, other_editions: other_translations(document, shown))
      end

      # One counterpart a reader may ask to see beside +urn+: its document
      # urn, language and role (:original, :translation, or nil when the
      # catalogue does not say), and its stated translator when it has one.
      Counterpart = Data.define(:urn, :language, :role, :translator) do
        def initialize(translator: nil, **fields)
          super
        end
      end

      # The counterparts of +urn+'s document in the order a reader is
      # offered them (the first is what #run shows with no language named),
      # the document's own language never among them; [] for an unknown urn
      # or a document with none. Cheap: a handful of indexed reads, no
      # alignment is built — the read page asks it for every passage.
      def counterparts(urn)
        document, scope, slice = locate(urn)
        return [] if document.nil?

        list = counterpart_list(document, carrier(document, scope || slice&.first))
        own = own_variants(document)
        preferred = preferred_counterpart(document, list)
        ([preferred] + list).compact.uniq(&:language).reject { |c| own.include?(c.language) }
      end

      private

      # The stated-parallel arm (class note), one per query.
      def stated
        @stated ||= StatedParallel.new(catalog: @catalog, journal: @journal)
      end

      # +right+ is a StatedParallel::Candidate: the pairing at its stated
      # grain, said in words.
      def stated_result(document, candidate, scope, slice, others)
        pairing = stated.pair(document, candidate, suffixes: scope ? [scope] : slice)
        Result.new(left: side(document), right: side(candidate.row), groups: pairing.groups, scope: scope,
                   other_languages: others, alignment: :stated, alignment_note: pairing.note,
                   role: :parallel, stated_by: candidate.stated_by)
      end

      # The translation-link arm, one per query (it caches the edge).
      def folio
        @folio ||= FolioParallel.new(catalog: @catalog, journal: @journal, names: @names)
      end

      # [Counterpart] — the stored translation link's other side first (the
      # pairing the catalogue holds for this very document), then one
      # sibling edition per other language, in the catalogue's order.
      def counterpart_list(document, carries)
        list = []
        edge = folio.counterpart(document)
        if edge
          row, direction = edge
          list << Counterpart.new(urn: row.fetch(:urn), language: row.fetch(:language),
                                  role: direction == :translation_left ? :original : :translation)
        end
        editions = SiblingEdition.new(catalog: @catalog, families: @families)
        own = own_variants(document)
        editions.languages(document).each do |language|
          next if own.include?(language) || list.any? { |c| c.language == language }

          row = editions.find(document, languages: [language], prefer: carries)
          list << Counterpart.new(urn: row.fetch(:urn), language: language, role: role_of(document, row)) if row
        end
        stated.candidates(document).each do |candidate|
          next if own.include?(candidate.language) || list.any? { |c| c.language == candidate.language }

          list << Counterpart.new(urn: candidate.urn, language: candidate.language, role: :parallel)
        end
        list
      end

      # What the right side is to the left for a sibling edition: the work's
      # own document is the original of its variants, and they its
      # translations; nil where the catalogue does not say.
      def role_of(document, row)
        editions = SiblingEdition.new(catalog: @catalog, families: @families)
        return :original if editions.work_document?(row)
        return :translation if editions.work_document?(document)

        nil
      end

      def own_variants(document)
        Nabu::Query::LanguageAliases.variants(document.fetch(:language).to_s)
      end

      def english?(language)
        Nabu::Query::LanguageAliases.variants(DEFAULT_LANG).include?(language.to_s)
      end

      # The rule for the unnamed language among several counterparts:
      # English when the passage is not English, else the original, else
      # the first in the list (whose order already prefers the link).
      def preferred_counterpart(document, list)
        own = own_variants(document)
        list = list.reject { |c| own.include?(c.language) }
        return list.first if list.size <= 1

        english = english?(document.fetch(:language)) ? nil : list.find { |c| english?(c.language) }
        english || list.find { |c| c.role == :original } || list.first
      end

      # [counterpart row, groups, alignment] for the unnamed language.
      def default_pairing(document, list, carries)
        chosen = preferred_counterpart(document, list)
        return [nil, [], nil] if chosen.nil?

        pairing_for(document, chosen.language, carries, urn: chosen.urn)
      end

      # The languages still on offer after +right+ (codes, the list's order).
      def remaining_languages(list, document, right)
        own = own_variants(document)
        shown = right ? Nabu::Query::LanguageAliases.variants(right.fetch(:language).to_s) : []
        list.map(&:language).uniq.reject { |language| own.include?(language) || shown.include?(language) }
      end

      # A pair aligned only as whole works, over a document of more than
      # one passage: no anchored group at all, or — by citation — a single
      # coarse block. A translation that marks the original's pages is
      # aligned by them even when the whole text fills one page.
      def whole_work?(groups, document, alignment)
        anchored = groups.reject { |g| %i[original translation].include?(g.kind) }
        return false if alignment == :folio && !anchored.empty?
        return false if anchored.size > 1 || anchored.first&.kind == :pair
        return false if @catalog[:passages].where(document_id: document.fetch(:id)).limit(2).count < 2

        true
      end

      # The queried passage beside a window of the other side opened at the
      # same proportion of the way through (WHOLE_WORK_WINDOW lines),
      # labelled approximate; the whole other side when it is no longer
      # than the window. nil when the other side holds nothing.
      def approximate_group(document, right, scope)
        left = lines(document)
        index = left.index { |line| line.suffix == scope }
        return nil if index.nil?

        other = lines(right)
        return nil if other.empty?

        approximate = other.size > WHOLE_WORK_WINDOW
        shown = approximate ? proportional_window(other, index, left.size) : other
        percent = ((index + 0.5) * 100 / left.size).round
        label = if approximate
                  "approximate position, about #{percent}% of the way through"
                else
                  "the whole of the other text"
                end
        joined = Line.new(suffix: shown.first.suffix, urn: shown.first.urn, text: shown.map(&:text).join(" "),
                          withdrawn: shown.any?(&:withdrawn), anchor: nil)
        own = left[index]
        Group.new(kind: :block, anchor: nil, covers_first: own.suffix, covers_last: own.suffix,
                  originals: [own], translation: joined, clipped: false,
                  shown_first: own.suffix, shown_last: own.suffix, label: label, approximate: approximate)
      end

      def proportional_window(other, index, total)
        center = ((index + 0.5) * other.size / total).floor
        start = (center - (WHOLE_WORK_WINDOW / 2)).clamp(0, other.size - WHOLE_WORK_WINDOW)
        other[start, WHOLE_WORK_WINDOW]
      end

      # [document row, scope suffix, slice suffixes]: the urn itself as a
      # document ([doc, nil, nil]); a passage ([doc, its-suffix, nil]); a
      # range or citation prefix ([doc, nil, the slice's suffixes]) —
      # Show#run's exact resolution order (class note). nil when unknown.
      def locate(urn)
        row = document_by(urn: urn)
        return [row, nil, nil] if row

        passage = @catalog[:passages].where(urn: urn).select(:urn, :document_id).first
        if passage
          document = document_by(id: passage.fetch(:document_id))
          return [document, passage.fetch(:urn).delete_prefix(document.fetch(:urn)), nil]
        end

        locate_range(urn) || locate_prefix(urn)
      end

      # A range urn → its document + the ordered list of in-slice suffixes, or
      # nil when the urn is not a range.
      def locate_range(urn)
        slice = Range.new(catalog: @catalog).resolve(urn)
        return nil if slice.nil?

        document = document_by(id: slice.document_id)
        suffixes = @catalog[:passages]
                   .where(document_id: slice.document_id)
                   .where(sequence: slice.start_seq..slice.end_seq)
                   .order(:sequence)
                   .select_map(:urn)
                   .map { |passage_urn| passage_urn.delete_prefix(document.fetch(:urn)) }
        [document, nil, suffixes]
      end

      # The P44 citation-prefix form, mirrored from Show#citation_prefix: the
      # longest ":"-bounded document head, sliced to the passages whose urns
      # extend the full prefix across a citation boundary (".", ":", "#") —
      # `…:toh846a:3b` opens into 3b.1…3b.6 and never swallows 3b2. Zero
      # children stays nil ("urn not found", exactly like plain show).
      def locate_prefix(urn)
        head = urn.dup
        document = nil
        while (cut = head.rindex(":"))
          head = head[0...cut]
          document = document_by(urn: head)
          break if document
        end
        return nil if document.nil?

        escaped = urn.gsub(/[\\%_]/) { |ch| "\\#{ch}" }
        suffixes = @catalog[:passages]
                   .where(document_id: document.fetch(:id))
                   .where(
                     Sequel.|(*%w[. : #].map { |b| Sequel.like(:urn, "#{escaped}#{b}%", { escape: "\\" }) })
                   )
                   .order(:sequence)
                   .select_map(:urn)
                   .map { |passage_urn| passage_urn.delete_prefix(document.fetch(:urn)) }
        suffixes.empty? ? nil : [document, nil, suffixes]
      end

      def document_by(criteria)
        @catalog[:documents].where(criteria).select(:id, :urn, :title, :language).first
      end

      # [counterpart row, groups, alignment] for +lang+ — the sibling
      # edition, else the translation edge — or [nil, [], nil]. +urn+, when
      # given, is the counterpart already chosen (#counterpart_list).
      #
      # The stated-parallel arm comes last: a translation link that cannot
      # serve LANG yields to a parallel in LANG before its refusal stands.
      def pairing_for(document, lang, carries, urn: nil)
        candidate = urn && stated.candidates(document).find { |c| c.urn == urn }
        return [candidate, [], :stated] if candidate

        sibling = if urn
                    document_by(urn: urn) unless urn_is_edge?(document, urn)
                  else
                    sibling_edition(document, lang, carries)
                  end
        return [sibling, build_groups(document, sibling), :citation] if sibling

        translated_or_stated(document, lang)
      end

      def translated_or_stated(document, lang)
        pairing = folio.pair(document, lang: lang)
        return [pairing.counterpart, pairing.groups, :folio] if pairing

        stated_pairing(document, lang) || [nil, [], nil]
      rescue TranslationMismatch
        stated_pairing(document, lang) || raise
      end

      def stated_pairing(document, lang)
        candidate = stated.find(document, lang)
        candidate && [candidate, [], :stated]
      end

      def urn_is_edge?(document, urn)
        edge = folio.counterpart(document)
        !edge.nil? && edge.first.fetch(:urn) == urn
      end

      # The preferences among several editions in one language, in order:
      # does an edition row carry the passage +suffix+; else does it carry
      # any of the document's own first citation keys (a sibling cited by
      # page and line, CAG-TEI beside First1K's divisions, shares none and
      # yields to one that does). nil when there is no suffix to ask about
      # (an empty document).
      def carrier(document, suffix)
        suffix ||= first_suffix(document)
        return nil if suffix.nil?

        [->(row) { !@catalog[:passages].where(urn: "#{row.fetch(:urn)}#{suffix}").empty? },
         key_sharer(document)]
      end

      # The predicate "carries one of the document's first citation keys";
      # the keys are read once, on first use.
      def key_sharer(document)
        keys = nil
        lambda do |row|
          keys ||= @catalog[:passages].where(document_id: document.fetch(:id)).order(:sequence)
                                      .limit(KEY_SAMPLE).select_map(:urn)
                                      .map { |urn| urn.delete_prefix(document.fetch(:urn)) }
          !@catalog[:passages].where(urn: keys.map { |key| "#{row.fetch(:urn)}#{key}" }).empty?
        end
      end

      def first_suffix(document)
        urn = @catalog[:passages].where(document_id: document.fetch(:id)).order(:sequence).get(:urn)
        urn&.delete_prefix(document.fetch(:urn))
      end

      # The LANG edition of the same work, or nil — SiblingEdition's
      # resolution (the work's own document first, else the highest
      # version), shared with the sibling arm of search --translations;
      # here narrowed first to the editions that carry the queried passage.
      def sibling_edition(document, lang, carries = nil)
        SiblingEdition.new(catalog: @catalog, families: @families)
                      .find(document, languages: Nabu::Query::LanguageAliases.variants(lang), prefer: carries)
      end

      def side(document)
        Side.new(urn: document.fetch(:urn), title: document.fetch(:title),
                 language: document.fetch(:language), translator: translator_of(document.fetch(:urn)))
      end

      # The "translator" a document's metadata states, or nil — one read
      # on the unique urn index.
      def translator_of(urn)
        metadata = @catalog[:documents].where(urn: urn).get(:metadata_json)
        metadata && JSON.parse(metadata)["translator"]
      end

      # The work's other editions in +shown+'s language whose stated
      # translator differs from +shown+'s (#other_editions on Result); []
      # when the shown side states none.
      def other_translations(document, shown)
        return [] if shown.translator.nil?

        SiblingEdition.new(catalog: @catalog, families: @families)
                      .editions(document, language: shown.language).filter_map do |row|
          next if row.fetch(:urn) == shown.urn || row.fetch(:urn) == document.fetch(:urn)

          translator = translator_of(row.fetch(:urn))
          next if translator.nil? || translator == shown.translator

          Counterpart.new(urn: row.fetch(:urn), language: row.fetch(:language), role: role_of(document, row),
                          translator: translator)
        end
      end

      # Span-group the two editions. The original (left) drives order; each
      # translation anchor owns the original passages from its position up to
      # the next anchor's. See the class header for the full rule.
      def build_groups(left_doc, right_doc)
        original = lines(left_doc)
        translation = lines(right_doc)

        # First position of each original suffix — the anchor target.
        position = {}
        original.each_with_index { |line, index| position[line.suffix] ||= index }

        anchors = anchor_slices(translation, original, position)
        groups = []
        # Original passages before the first anchor own no translation.
        first = anchors.empty? ? original.size : anchors.first.fetch(:pos)
        groups.concat(original[0...first].map { |line| one_sided_original(line) })
        # Walk the translation in its own order: an anchor emits its group, a
        # translation-only suffix emits a one-sided row, preserving both
        # editions' reading orders.
        anchor_by_index = anchors.to_h { |anchor| [anchor.fetch(:ti), anchor] }
        translation.each_with_index do |line, ti|
          anchor = anchor_by_index[ti]
          groups << (anchor ? anchor_group(anchor) : one_sided_translation(line))
        end
        groups
      end

      # The translation anchors (anchor suffix present in the original), each
      # carrying its original position, translation index, translation Line,
      # and the original Lines it owns (its position up to the next
      # anchor's). A line's anchor suffix is its own citation, or its
      # "corresp" annotation when upstream aligns prose against lines (the
      # ETCSL shape). Duplicate anchors at one position keep the first in
      # translation order — the rest fall one-sided rather than crash on an
      # empty ownership slice. Ordered by original position so ownership
      # intervals partition the original.
      def anchor_slices(translation, original, position)
        seen = {}
        anchors = translation.each_with_index.filter_map do |line, ti|
          key = line.anchor || line.suffix
          pos = position[key]
          next if pos.nil? || seen[pos]

          seen[pos] = true
          { suffix: key, line: line, pos: pos, ti: ti }
        end
        anchors.sort_by! { |anchor| anchor.fetch(:pos) }
        anchors.each_with_index do |anchor, k|
          stop = k + 1 < anchors.size ? anchors[k + 1].fetch(:pos) : original.size
          anchor[:owned] = original[anchor.fetch(:pos)...stop]
        end
        anchors
      end

      # An anchor → a :pair (1:1 verse) or a :block (coarse span).
      def anchor_group(anchor)
        owned = anchor.fetch(:owned)
        suffix = anchor.fetch(:suffix)
        if owned.size == 1 && owned.first.suffix == suffix
          verse_pair(owned.first, anchor.fetch(:line))
        else
          Group.new(
            kind: :block, anchor: suffix,
            covers_first: owned.first.suffix, covers_last: owned.last.suffix,
            originals: owned, translation: anchor.fetch(:line),
            clipped: false, shown_first: owned.first.suffix, shown_last: owned.last.suffix
          )
        end
      end

      def verse_pair(original_line, translation_line)
        Group.new(
          kind: :pair, anchor: original_line.suffix,
          covers_first: original_line.suffix, covers_last: original_line.suffix,
          originals: [original_line], translation: translation_line,
          clipped: false, shown_first: original_line.suffix, shown_last: original_line.suffix
        )
      end

      def one_sided_original(line)
        Group.new(
          kind: :original, anchor: nil, covers_first: line.suffix, covers_last: line.suffix,
          originals: [line], translation: nil,
          clipped: false, shown_first: line.suffix, shown_last: line.suffix
        )
      end

      def one_sided_translation(line)
        Group.new(
          kind: :translation, anchor: line.suffix, covers_first: nil, covers_last: nil,
          originals: [], translation: line,
          clipped: false, shown_first: nil, shown_last: nil
        )
      end

      # Filter groups to a slice (an ordered list of in-slice original
      # suffixes; a passage scope is a one-element slice). A group renders iff
      # its coverage intersects the slice; a block keeps only its in-slice
      # originals and is flagged clipped when its coverage runs past them.
      def clip(groups, suffixes)
        wanted = suffixes.to_set
        groups.filter_map do |group|
          case group.kind
          when :translation
            group if wanted.include?(group.anchor)
          else
            shown = group.originals.select { |line| wanted.include?(line.suffix) }
            next nil if shown.empty?

            clipped = shown.size < group.originals.size
            group.with(originals: shown, clipped: clipped,
                       shown_first: shown.first.suffix, shown_last: shown.last.suffix)
          end
        end
      end

      # [Line] in sequence order.
      def lines(document)
        urn = document.fetch(:urn)
        @catalog[:passages]
          .where(document_id: document.fetch(:id))
          .order(:sequence)
          .select(:urn, :text, :withdrawn, :annotations_json)
          .map do |row|
            corresp = JSON.parse(row[:annotations_json] || "{}")["corresp"]
            Line.new(suffix: row.fetch(:urn).delete_prefix(urn), urn: row.fetch(:urn),
                     text: row.fetch(:text), withdrawn: [true, 1].include?(row.fetch(:withdrawn)),
                     anchor: corresp && ":#{corresp}")
          end
      end
    end
  end
end
