# frozen_string_literal: true

require_relative "../link_aliases"
require_relative "language_aliases"

module Nabu
  module Query
    # The third arm of `show --parallel`: a PARALLEL a source states, not a
    # translation and not an edition of the same work. SuttaCentral's
    # parallels graph (SuttacentralParallels, kind=reference edges whose
    # detail carries a "parallels" clause) says, for instance, that SN 56.11
    # (Pāli) has a parallel in Toh 337 of the Derge Kangyur, at folio lines
    # sa275a6–sa277a4. This class follows such a statement — through the
    # declared id mappings (Nabu::LinkAliases: d337 → toh337) — to the held
    # counterpart and pairs the two at the grain the statement itself gives:
    #
    # - the stated PLACE when the far side's locator names passages the
    #   library holds (Derge folio lines "sa275a6" → :275a.6; a SuttaCentral
    #   segment id "6.17.1" → :6.17.1), one block: the queried passages
    #   beside that range;
    # - otherwise the WHOLE other text, labelled as such.
    #
    # Never a sentence pairing nobody states: the queried passage (or the
    # document, or the range) is shown once, the stated range once, side by
    # side. A "mentions" or "retells" clause is not a parallel, and a mapping
    # that only places a sūtra somewhere WITHIN a whole collection (ea19.2 →
    # the whole Ekottarika) states no place, so it is not offered.
    #
    # Several parallels in one language: the one with a stated place first,
    # then one upstream does not mark as resembling (its "~"), then urn
    # order; the others in that language are named in the note.
    class StatedParallel
      KIND = "reference"
      CLAUSE = "parallels"

      # Lines of the other side shown at most (the stated range, or the whole
      # other text).
      # const: a render cap, not a corpus census
      CAP = 60

      # One stated parallel: the held counterpart document row, its
      # language, the place stated on the far side (an ordered pair of
      # passage suffixes, or nil) and on the queried side (likewise),
      # whether upstream marks it resembling, and who states it.
      Candidate = Data.define(:row, :language, :place, :own_place, :resembling, :stated_by) do
        def urn = row.fetch(:urn)
        def title = row.fetch(:title)
      end

      Pairing = Data.define(:candidate, :groups, :note)

      def initialize(catalog:, journal:)
        @catalog = catalog
        @journal = journal
        @candidates = {}
      end

      # [Candidate] for +document+, best first (class note), one or more per
      # language; [] with no journal or no stated parallel held.
      def candidates(document)
        return [] if @journal.nil?

        @candidates[document.fetch(:urn)] ||= build_candidates(document)
      end

      # The best candidate in +lang+ (its stage and ISO spellings folded),
      # or nil.
      def find(document, lang)
        wanted = expand(lang)
        candidates(document).find { |candidate| wanted.intersect?(expand(candidate.language)) }
      end

      # Pair +document+ (sliced to +suffixes+, an ordered list of the queried
      # side's suffixes, or the whole document when nil) against
      # +candidate+. Returns a Pairing.
      def pair(document, candidate, suffixes:)
        left = lines(document)
        own = in_place(left, candidate.own_place)
        shown_left = if suffixes
                       wanted = suffixes.to_set
                       left.select { |line| wanted.include?(line.suffix) }
                     else
                       own || left
                     end
        other = lines(candidate.row)
        stated = in_place(other, candidate.place)
        right = stated || other
        groups = shown_left.empty? || right.empty? ? [] : [block(shown_left, right, candidate, stated: !stated.nil?)]
        Pairing.new(candidate: candidate, groups: groups, note: note(document, candidate))
      end

      private

      def build_candidates(document)
        ends = [document.fetch(:urn)] + LinkAliases.reverse(document.fetch(:urn))
        stated = {}
        edges(ends).each do |edge|
          far = ends.include?(edge.fetch(:from_urn)) ? edge.fetch(:to_urn) : edge.fetch(:from_urn)
          clause = parallels_clause(edge[:detail], far)
          next if clause.nil?

          row = held(far)
          next if row.nil? || row.fetch(:urn) == document.fetch(:urn)

          far_token, near_token = clause
          stated[row.fetch(:urn)] ||= Candidate.new(
            row: row, language: row.fetch(:language).to_s,
            place: place(far_token, row), own_place: place(near_token, document),
            resembling: far_token.start_with?("~"), stated_by: stated_by(edge.fetch(:run_id))
          )
        end
        stated.values.sort_by { |c| [c.place ? 0 : 1, c.resembling ? 1 : 0, c.urn] }
      end

      def edges(ends)
        @journal[:links].where(kind: KIND)
                        .where(Sequel.|({ from_urn: ends }, { to_urn: ends }))
                        .select(:from_urn, :to_urn, :detail, :run_id).all
      end

      # [far token, near token] of the edge's "parallels" clause — the raw
      # uid spellings ("~d337#sa275a6-#sa277a4", "sn56.11") matched to the
      # two ends by their document uid — or nil when the edge states no
      # parallel (a mention, a retelling).
      def parallels_clause(detail, far)
        detail.to_s.split("; ").each do |clause|
          next unless clause.start_with?("#{CLAUSE} ")

          tokens = clause.delete_prefix("#{CLAUSE} ").split(" ↔ ", 2)
          next unless tokens.size == 2

          far_token = tokens.find { |token| uid(token) == uid_of(far) }
          near_token = tokens.find { |token| !token.equal?(far_token) }
          return [far_token, near_token] if far_token && near_token
        end
        nil
      end

      def uid(token)
        token.delete_prefix("~").split("#", 2).first.split(":", 2).first
      end

      def uid_of(urn)
        urn.split(":").last.to_s
      end

      # The held document an endpoint names: itself, else the identity
      # mapping's target (a within-mapping states no place; class note).
      def held(urn)
        own = document_row(urn)
        return own if own

        candidate = LinkAliases.candidate(urn)
        return nil unless candidate&.relation == :same

        rows = @catalog[:documents].where(urn: candidate.urns).select(:id, :urn, :title, :language).all
        candidate.urns.lazy.filter_map { |target| rows.find { |row| row.fetch(:urn) == target } }.first
      end

      def document_row(urn)
        @catalog[:documents].where(urn: urn).select(:id, :urn, :title, :language).first
      end

      # The stated place of +token+ in +document+, as [first suffix, last
      # suffix] when every endpoint names a held passage; nil otherwise.
      def place(token, document)
        locator = token.split("#", 2)[1]
        return nil if locator.nil? || locator.empty?

        ends = locator.split("-#", 2).map { |spot| held_suffix(spot, document) }
        return nil if ends.any?(&:nil?)

        [ends.first, ends.last]
      end

      # A locator spot → the passage suffix the document holds for it: the
      # spot itself (a segment id), or a Derge folio line ("sa275a6", the
      # volume's letters before the folio → :275a.6).
      def held_suffix(spot, document)
        forms = [":#{spot}"]
        derge = spot.match(/\A[a-z]*?(\d+[ab])(\d+)\z/)
        forms << ":#{derge[1]}.#{derge[2]}" if derge
        forms.find do |suffix|
          !@catalog[:passages].where(document_id: document.fetch(:id), urn: "#{document.fetch(:urn)}#{suffix}").empty?
        end
      end

      def in_place(lines, place)
        return nil if place.nil?

        first = lines.index { |line| line.suffix == place.first }
        last = lines.index { |line| line.suffix == place.last }
        return nil if first.nil? || last.nil? || last < first

        lines[first..last]
      end

      # "SuttaCentral": the stating source's name (its catalogue name up to
      # the first dash), else the producer's own name.
      def stated_by(run_id)
        producer = @journal[:link_runs].where(id: run_id).get(:producer).to_s
        name = @catalog[:sources].where(slug: producer).get(:name)
        name ? name.split(" — ", 2).first.strip : producer
      end

      def block(left, right, candidate, stated:)
        shown = right.first(CAP)
        Parallel::Group.new(
          kind: :block, anchor: "#{right.first.suffix}–#{right.last.suffix}",
          covers_first: left.first.suffix, covers_last: left.last.suffix,
          originals: left, translation: joined(shown), clipped: false,
          shown_first: left.first.suffix, shown_last: left.last.suffix,
          label: label(right, shown, candidate, stated: stated)
        )
      end

      def label(right, shown, candidate, stated:)
        words = if stated
                  "#{place_words(right.first.suffix, right.last.suffix)} of the other text, " \
                    "the place #{candidate.stated_by} states"
                else
                  "the whole of the other text — #{candidate.stated_by} states no narrower place"
                end
        shown.size < right.size ? "#{words}; its first #{shown.size} of #{right.size} lines shown" : words
      end

      # "folio lines 275a.6–277a.4" for Derge lines; "passages 6.17.1–6.31.4"
      # otherwise.
      def place_words(first, last)
        first = first.delete_prefix(":")
        last = last.delete_prefix(":")
        noun = first.match?(/\A\d+[ab]\.\d+\z/) ? "folio line" : "passage"
        first == last ? "#{noun} #{first}" : "#{noun}s #{first}–#{last}"
      end

      def note(document, candidate)
        mark = candidate.resembling ? " (it marks the parallel as resembling)" : ""
        where = if candidate.place
                  " at #{place_words(*candidate.place)}"
                else
                  ", naming no narrower place than the whole text"
                end
        others = candidates(document).select { |c| c.language == candidate.language && c.urn != candidate.urn }
        named = others.map(&:title).join("; ")
        also = others.empty? ? "" : " It also states as parallels in the same language: #{named}."
        "A parallel, not a translation of this text: #{candidate.stated_by} states that #{candidate.title} " \
          "is a parallel of it#{where}#{mark}. The two are shown side by side at that grain; no sentence " \
          "of one is paired with a sentence of the other.#{also}"
      end

      def joined(lines)
        Parallel::Line.new(suffix: lines.first.suffix, urn: lines.first.urn, text: lines.map(&:text).join(" "),
                           withdrawn: lines.any?(&:withdrawn), anchor: nil)
      end

      def lines(document)
        urn = document.fetch(:urn)
        @catalog[:passages].where(document_id: document.fetch(:id)).order(:sequence)
                           .select(:urn, :text, :withdrawn).map do |row|
          Parallel::Line.new(suffix: row.fetch(:urn).delete_prefix(urn), urn: row.fetch(:urn), text: row.fetch(:text),
                             withdrawn: [true, 1].include?(row.fetch(:withdrawn)), anchor: nil)
        end
      end

      def expand(code)
        variants = LanguageAliases.variants(code.to_s)
        variants | variants.filter_map { |c| FolioParallel::STAGE_FOLD[c] }
      end
    end
  end
end
