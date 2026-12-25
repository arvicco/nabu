# frozen_string_literal: true

require_relative "works"

module Nabu
  module Query
    # `nabu align "Iliad 1.1"`: one citation of any work the work registry
    # holds (Store::WorkRegistry), rendered in every holding — the sibling
    # of the curated alignment hub (Query::Align over config/alignments.yml),
    # which it backs up: Align asks here when its registry cannot answer.
    #
    # REF is "<work> <citation>" — the work by any title or identifier its
    # holdings carry ("Iliad", "Ilias", "tlg0012.tlg001"), or named apart
    # with --work — or a passage urn to pivot from. Each edition,
    # translation and excerpt answers at the citation:
    # - its passage cited exactly there (a CTS line urn `…:1.1`, a GLAUx or
    #   Diorisis sentence whose recorded line is 1.1);
    # - else the passage whose citation starts before it in the same
    #   parent (book) at the same depth — the English card `…:1.1` for line
    #   1.5, the sentence that began at 1.1 for line 1.3 — labeled
    #   "1.1 ff." so the span is never hidden;
    # - else "not attested".
    # Witnesses (papyri, tablets) cite their own lines, not the work's, and
    # are not aligned. Single citations only; a range over a held work is a
    # caller error for now, and a hyphenated citation that is neither held
    # nor a range of two citations is no such passage.
    class WorkAlign
      Error = Align::Error

      # A trailing token holding a digit is the citation ("1.1", "12a", and
      # "11.13/14" — the Primary Chronicle collation's label for a line that
      # straddles two lines of its base edition).
      CITATION = %r{\A[\p{L}\p{N}.:/]*\d[\p{L}\p{N}.:/]*\z}

      def initialize(catalog:)
        @catalog = catalog
        @works = Works.new(catalog: catalog)
      end

      # An Align::Result, or nil when REF names no registered work (the
      # caller keeps its own answer then).
      def run(ref, work: nil)
        return nil unless @works.available?

        target, cite = resolve(ref.to_s.strip, work)
        return nil if target.nil?

        holdings = @works.holdings(target.id).reject { |holding| holding.role == "witness" }
        refuse_hyphen!(target, cite, holdings) if cite.include?("-") && !held_citation?(holdings, cite)

        label = "#{target.title} #{cite}"
        Align::Result.new(work: target.key, title: "#{target.title} (#{target.key})", ref: label,
                          witnesses: columns(holdings, cite, label))
      end

      private

      # A hyphen in a citation no holding carries is either a range of two
      # citations (not supported over a held work) or no citation at all:
      # the work has no such passage ("999-").
      def refuse_hyphen!(target, cite, holdings)
        ends = cite.split("-", -1)
        if ends.size == 2 && ends.all? { |part| part.match?(CITATION) }
          raise Error, "#{target.title} #{cite}: a citation range over a held work is not supported — " \
                       "give one citation"
        end

        raise Error, "#{target.title} #{cite}: no such passage — no holding of the work " \
                     "(#{holdings.map(&:urn).join(', ')}) carries that citation"
      end

      # A citation that itself carries a hyphen ("1.5-6") and is held.
      def held_citation?(holdings, cite)
        urns = holdings.map { |holding| "#{holding.urn}:#{cite}" }
        @catalog[:passages].where(urn: urns, withdrawn: false).any?
      end

      def resolve(ref, work)
        return pivot(ref) if ref.start_with?("urn:") && work.nil?
        return [named(work), Works.normalize_citation(ref)] if work

        name, _sep, cite = ref.rpartition(/\s+/)
        return nil if name.empty? || !cite.match?(CITATION)

        [named(name), Works.normalize_citation(cite)]
      end

      # The one work +name+ names; nil when none does (the caller's own
      # answer stands), a caller error when several do.
      def named(name)
        found = @works.find(name)
        return nil if found.empty?
        return found.first if found.size == 1

        raise Error, "several works are named #{name.inspect} (#{found.map do |w|
          "#{w.key} #{w.title}"
        end.join('; ')}) " \
                     "— pick one with --work KEY"
      end

      def pivot(urn)
        document_id, cite = @works.citations([urn])[urn]
        held = document_id && @works.work_of(document_id)
        held && cite ? [held, cite] : nil
      end

      def columns(holdings, cite, label)
        labels = holdings.map { |holding| "#{holding.source_slug} (#{holding.role})" }
        holdings.each_with_index.map do |holding, index|
          name = labels.count(labels[index]) > 1 ? "#{labels[index]} #{holding.urn.split(':').last}" : labels[index]
          sentences = sentences(holding, cite, label)
          Align::Witness.new(label: name, document_urn: holding.urn, title: holding.title,
                             language: holding.language, license_class: holding.license_class,
                             source_slug: holding.source_slug, status: sentences.empty? ? :no_match : :ok,
                             sentences: sentences, numbering: nil)
        end
      end

      def sentences(holding, cite, label)
        exact = live_passages(holding).where(Sequel[:passages][:urn] => "#{holding.urn}:#{cite}").all
        return exact.map { |row| sentence(row, [label]) } unless exact.empty?

        cited = cited_passages(holding)
        hits = cited.select { |_row, start| start == cite }
        return hits.map { |row, _start| sentence(row, [label]) } unless hits.empty?

        covering = covering(cited, cite)
        covering ? [sentence(covering.first, ["#{label.delete_suffix(cite)}#{covering.last} ff."])] : []
      end

      def sentence(row, refs)
        Align::Sentence.new(urn: row.fetch(:urn), text: row.fetch(:text), refs: refs, native_ref: nil)
      end

      def live_passages(holding)
        @catalog[:passages].where(document_id: holding.document_id, withdrawn: false)
                           .select(:urn, :text, :annotations_json, :sequence)
      end

      # [[row, start citation], …] in sequence order.
      def cited_passages(holding)
        path = Works::CITATION_PATHS[holding.source_slug]
        rows = live_passages(holding).order(:sequence)
        if path
          value = Sequel.function(:json_extract, :annotations_json, path)
          rows.select_append(value.as(:cite)).all.filter_map do |row|
            row.fetch(:cite) && [row, Works.normalize_citation(row.fetch(:cite))]
          end
        else
          rows.all.map { |row| [row, row.fetch(:urn).delete_prefix("#{holding.urn}:")] }
        end
      end

      # The passage that starts last before +cite+ inside the same parent at
      # the same depth, when the next passage of that parent starts after
      # it — the citation is bracketed, so the passage runs over it. An
      # edition whose lines simply stop (or lack the parent) is not
      # stretched over the gap.
      def covering(cited, cite)
        parent, _dot, last = cite.rpartition(".")
        return nil unless last.match?(/\A\d+\z/)

        numbered = cited.filter_map do |row, start|
          start_parent, _sep, start_last = start.rpartition(".")
          [row, start, start_last.to_i] if start_parent == parent && start_last.match?(/\A\d+\z/)
        end
        before = numbered.select { |_row, _start, line| line < last.to_i }.max_by(&:last)
        after = numbered.any? { |_row, _start, line| line > last.to_i }
        before && after ? before.first(2) : nil
      end
    end
  end
end
