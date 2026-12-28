# frozen_string_literal: true

require "json"

require_relative "../errors"
require_relative "../display"
require_relative "../lemma_keys"
require_relative "../alignment_registry"
require_relative "../store/alignment_indexer"
require_relative "align"
require_relative "catalog_join"

module Nabu
  module Query
    # `nabu align --renderings LEMMA --work ID` (and `nabu export align
    # --renderings LEMMA`): how each witness of an aligned work renders one
    # lemma of the base witness — for Greek λόγος across the New Testament,
    # Gothic waurd, Old Church Slavonic слово, Latin verbum and sermo — each
    # with the number of verses it shares with the base lemma.
    #
    # == What it rests on
    #
    # The alignment hub aligns at VERSE grain (config/alignments.yml, the
    # alignment_refs index); no witness stores word-to-word links. So a
    # rendering is read off verse co-occurrence: in the verses where the
    # base witness has a token of LEMMA, which lemmas the other witness's
    # stored gold tokens carry. A lemma that stands in nearly every verse of
    # the witness (an article, "and") co-occurs everywhere, so the rows rank
    # by the Dice coefficient over verses,
    #
    #   dice = 2 · shared / (verses with LEMMA + verses with the lemma)
    #
    # both counted on the verses THIS witness attests — 1.0 when the two
    # lemmas stand in exactly the same verses. The count shown is `shared`:
    # the verses in which the lemma stands opposite LEMMA. Nothing is
    # guessed: a witness whose tokens carry no lemma (a form-only edition)
    # says so, and one whose documents are not in the catalogue says that.
    #
    # A token's verse is its own citation_part (the PROIEL family stores one
    # per token, so a sentence spanning a verse boundary splits honestly);
    # a token without one belongs to every verse its sentence covers in the
    # alignment index. The base lemma matches the stored lemma as written,
    # without a homograph number (εἰμί finds εἰμί#1), or, failing that,
    # folded (case and accents: λογος finds λόγος).
    #
    # Witnesses are read only when their first passage carries a lemma, so a
    # hub of hundreds of form-only manuscripts costs one probe each.
    class AlignRenderings
      include CatalogJoin

      class Error < Nabu::Error; end

      # const: rows shown per witness by default (--long widens to LONG_SHOWN)
      SHOWN = 5
      # const: the --long row count per witness
      LONG_SHOWN = 20
      # const: a statement-size bound (documents probed per read), not a census
      PROBES_PER_READ = 2_000

      Rendering = Data.define(:lemma, :verses, :dice)
      # +status+: :ok | :no_lemmas (form-only tokens) | :not_synced (no
      # document in the catalogue) | :no_shared (none of the base lemma's
      # verses attested). +shared+: the base lemma's verses this witness
      # attests; +attested+: every verse it attests.
      Witness = Data.define(:label, :language, :source_slug, :license_class, :status, :shared, :attested,
                            :renderings)
      Result = Data.define(:work, :title, :lemma, :base, :base_language, :base_lemmas, :verses, :witnesses)

      # A witness's verses: { lemma => Set of refs } and every ref attested.
      Verses = Data.define(:by_lemma, :refs)

      # The printed answer (`align --renderings`, and the summary `export
      # align --renderings` prints): the header, what the numbers mean, one
      # block per lemmatized witness, then the witnesses that could not
      # answer, named (the first Align::ABSENT_NAMED unless +long+).
      # +name+: a language code → its name, or nil.
      def self.lines(result, long: false, name: ->(_code) {})
        label = ->(code) { [name.call(code), code && "[#{code}]"].compact.join(" ") }
        lines = ["#{result.lemma} across #{result.work} — #{result.title}",
                 "  the base, #{result.base} (#{label.call(result.base_language)}), has #{result.lemma} in " \
                 "#{result.verses} verse#{'s' unless result.verses == 1}" \
                 "#{" (stored as #{result.base_lemmas.join(', ')})" if result.base_lemmas != [result.lemma]}",
                 "  under each witness: the lemmas standing in the same verses, with the verses each shares with " \
                 "#{result.lemma} and its Dice score (1.00 = exactly the same verses); the alignment is by verse, " \
                 "no word is linked to a word"]
        result.witnesses.select { |witness| witness.status == :ok }.each do |witness|
          lines << ""
          lines << "#{witness.label} — #{label.call(witness.language)}   license: #{witness.license_class}   " \
                   "#{witness.shared} of the #{result.verses} verses attested"
          width = [witness.renderings.map { |row| Nabu::Display.width(row.lemma) }.max.to_i, 5].max
          lines << "    #{'lemma'.ljust(width)}  verses   Dice"
          witness.renderings.each do |row|
            pad = " " * (width - Nabu::Display.width(row.lemma))
            lines << format("    %<lemma>s%<pad>s  %<verses>6d  %<dice>5.2f", lemma: row.lemma, pad: pad,
                                                                              verses: row.verses, dice: row.dice)
          end
        end
        lines + absent_lines(result, long)
      end

      ABSENT_REASONS = { no_lemmas: "no lemmas stored (forms only)", not_synced: "not in the catalogue",
                         no_shared: "none of these verses attested" }.freeze

      def self.absent_lines(result, long)
        by_reason = result.witnesses.reject { |witness| witness.status == :ok }.group_by(&:status)
        return [] if by_reason.empty?

        [""] + ABSENT_REASONS.filter_map do |status, reason|
          labels = by_reason.fetch(status, []).map(&:label)
          next if labels.empty?

          named = long ? labels : labels.first(Align::ABSENT_NAMED)
          rest = labels.size - named.size
          "#{reason}: #{labels.size} witness#{'es' unless labels.size == 1} — #{named.join(', ')}" \
            "#{", and #{rest} more (--long names them all)" if rest.positive?}"
        end
      end

      def initialize(catalog:, fulltext:, registry:)
        @catalog = catalog
        @fulltext = fulltext
        @registry = registry
      end

      # +witnesses+: labels (or document urns) to read beside the base; nil =
      # every witness of the work.
      def run(lemma, work: nil, base: nil, witnesses: nil, limit: SHOWN)
        wanted = lemma.to_s.strip.unicode_normalize(:nfc)
        raise Error, "give a lemma (e.g. λόγος)" if wanted.empty?

        target = resolve_work(work)
        ensure_index!
        base_witness = base ? find_witness(target, base) : target.witnesses.first
        chosen = Array(witnesses).map(&:to_s).map(&:strip).reject(&:empty?).map { |each| find_witness(target, each) }
        documents = documents_by_urn(target)
        raise Error, "#{base_witness.label} is not in the catalogue" unless header(base_witness, documents)

        others = (chosen.empty? ? target.witnesses : chosen).reject { |witness| witness.equal?(base_witness) }
        @probes = lemma_probes([base_witness, *others], documents)
        base_verses = verses(target, base_witness, documents) ||
                      raise(Error, "#{base_witness.label} stores no lemmas — name a lemmatized witness as the base")
        matched = matching_lemmas(base_verses, wanted)
        if matched.empty?
          raise Error, "no token of #{base_witness.label} carries the lemma #{wanted} — " \
                       "`nabu lemma #{wanted}` shows where it is attested"
        end

        lemma_refs = matched.flat_map { |each| base_verses.by_lemma[each].to_a }.to_set
        Result.new(work: target.id, title: target.title, lemma: wanted, base: base_witness.label,
                   base_language: header(base_witness, documents)&.fetch(:language), base_lemmas: matched,
                   verses: lemma_refs.size,
                   witnesses: others.map { |witness| renderings(target, witness, documents, lemma_refs, limit) })
      end

      private

      def resolve_work(id)
        raise Error, "no alignment works registered — add one to config/alignments.yml" if @registry.empty?
        if id
          return @registry.work(id) || raise(Error, "unknown alignment work #{id.inspect} — registered: " \
                                                    "#{@registry.works.map(&:id).join(', ')}")
        end

        @registry.sole_work ||
          raise(Error, "name the work (registered: #{@registry.works.map(&:id).join(', ')})")
      end

      def ensure_index!
        return if @fulltext.table_exists?(Store::AlignmentIndexer::TABLE)

        raise Error, "alignment index not built — run nabu sync or nabu rebuild"
      end

      def find_witness(work, wanted)
        key = wanted.to_s.strip.downcase
        work.witnesses.find do |witness|
          witness.label.to_s.downcase == key || witness.document_urns.any? { |urn| urn.downcase == key }
        end || raise(Error, "no witness #{wanted.inspect} in work #{work.id} — witnesses: " \
                            "#{work.witnesses.map(&:label).join(', ')}")
      end

      def renderings(work, witness, documents, lemma_refs, limit)
        live = header(witness, documents)
        return absent(witness, :not_synced) unless live

        held = verses(work, witness, documents)
        return absent(witness, :no_lemmas, live) if held.nil? || held.by_lemma.empty?

        shared = lemma_refs.count { |ref| held.refs.include?(ref) }
        return absent(witness, :no_shared, live, attested: held.refs.size) if shared.zero?

        rows = held.by_lemma.filter_map do |lemma, refs|
          both = refs.count { |ref| lemma_refs.include?(ref) }
          if both.positive?
            Rendering.new(lemma: lemma, verses: both,
                          dice: (2.0 * both / (shared + refs.size)).round(4))
          end
        end
        rows = rows.sort_by { |row| [-row.dice, -row.verses, row.lemma] }.first(limit)
        Witness.new(label: witness.label, language: live[:language], source_slug: live[:source_slug],
                    license_class: live[:license_class], status: :ok, shared: shared, attested: held.refs.size,
                    renderings: rows)
      end

      def absent(witness, status, live = nil, attested: 0)
        Witness.new(label: witness.label, language: live&.fetch(:language), source_slug: live&.fetch(:source_slug),
                    license_class: live&.fetch(:license_class), status: status, shared: 0, attested: attested,
                    renderings: [])
      end

      # The witness's first live document (language, source, licence are
      # uniform per edition), or nil when none is in the catalogue.
      def header(witness, documents) = witness.document_urns.filter_map { |urn| documents[urn] }.first

      # The stored lemmas of +witness+ by verse, or nil when its documents
      # are absent or carry no lemma (the one-passage probe).
      def verses(work, witness, documents)
        live = witness.document_urns.filter_map { |urn| documents[urn] }
        return nil if live.empty? || !lemmatized_any?(live)

        spec = LemmaKeys.spec_for(live.first[:source_slug])
        by_lemma = Hash.new { |hash, lemma| hash[lemma] = Set.new }
        refs = Set.new
        # Millions of tokens, a few thousand distinct citations and lemmas:
        # each is folded once, and a verse is the one frozen string the
        # sets then hold.
        cited = Hash.new { |hash, part| hash[part] = [witness.normalize_ref(part)&.then(&:-@)].compact }
        nfc = Hash.new { |hash, lemma| hash[lemma] = lemma.unicode_normalize(:nfc) }
        spans = nil
        live.each do |document|
          passages(document).each do |id, json|
            tokens = json ? JSON.parse(json)["tokens"] : nil
            next unless tokens.is_a?(Array)

            tokens.each do |token|
              next unless token.is_a?(Hash)

              part = token["citation_part"]
              token_refs = part.is_a?(String) ? cited[part] : (spans ||= spans_for(work, live)).fetch(id, [])
              token_refs.each { |ref| refs << ref }
              LemmaKeys.lemmas(token, spec).each do |lemma|
                next if lemma.to_s.empty?

                held = by_lemma[nfc[lemma]]
                token_refs.each { |ref| held << ref }
              end
            end
          end
        end
        Verses.new(by_lemma: by_lemma, refs: refs)
      end

      # Whether any of +documents+ stores lemmas, by each document's first
      # annotated passage (the one-passage probe; #lemma_probes).
      def lemmatized_any?(documents)
        missing = documents.reject { |document| @probes&.key?(document[:id]) }
        probes = missing.empty? ? @probes : (@probes || {}).merge(probe_reads(missing.map { |document| document[:id] }))
        documents.any? { |document| lemmatized?(document, probes[document[:id]]) }
      end

      # { document id => its first annotated passage's annotations, or
      # nil } for the live documents of +witnesses+: the probe of every
      # document the run reads, in one statement (a correlated read per
      # document) instead of one statement per document.
      def lemma_probes(witnesses, documents)
        ids = witnesses.flat_map { |witness| witness.document_urns.filter_map { |urn| documents[urn]&.fetch(:id) } }
        probe_reads(ids.uniq)
      end

      def probe_reads(ids)
        first = @catalog[:passages].where(Sequel[:passages][:document_id] => Sequel[:documents][:id],
                                          Sequel[:passages][:withdrawn] => false)
                                   .exclude(Sequel[:passages][:annotations_json] => nil)
                                   .select(Sequel[:passages][:annotations_json]).limit(1)
        out = ids.to_h { |id| [id, nil] }
        ids.each_slice(PROBES_PER_READ) do |slice|
          out.merge!(@catalog[:documents].where(id: slice).select_hash(:id, first.as(:probe)))
        end
        out
      end

      def lemmatized?(document, json)
        json.to_s.include?('"lemma"') || LemmaKeys.spec_for(document[:source_slug]).keys.any? do |key|
          json.to_s.include?("\"#{key}\"")
        end
      end

      def passages(document)
        @catalog[:passages].where(document_id: document[:id], withdrawn: false)
                           .order(:sequence).select_map(%i[id annotations_json])
      end

      # passage id => the refs its sentence covers under this work.
      def spans_for(work, documents)
        @fulltext[Store::AlignmentIndexer::TABLE]
          .where(work: work.id, document_urn: documents.map { |document| document[:urn] })
          .select_hash_groups(:passage_id, :ref)
      end

      # The base's stored lemmas that are +wanted+: as written, without a
      # homograph number, or folded (case and accents).
      def matching_lemmas(held, wanted)
        lemmas = held.by_lemma.keys
        exact = lemmas.select { |lemma| lemma == wanted || lemma.sub(/#\d+\z/, "") == wanted }
        return exact unless exact.empty?

        key = fold(wanted)
        lemmas.select { |lemma| fold(lemma.sub(/#\d+\z/, "")) == key }
      end

      def fold(text) = text.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase.tr("ς", "σ")

      def documents_by_urn(work)
        @catalog[:documents]
          .join(:sources, id: Sequel[:documents][:source_id])
          .where(Sequel[:documents][:urn] => work.witnesses.flat_map(&:document_urns))
          .where(Sequel[:documents][:withdrawn] => false)
          .select(Sequel[:documents][:id], Sequel[:documents][:urn], Sequel[:documents][:language],
                  Sequel[:sources][:slug].as(:source_slug), license_expr.as(:license_class))
          .to_h { |row| [row.fetch(:urn), row] }
      end
    end
  end
end
