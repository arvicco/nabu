# frozen_string_literal: true

require_relative "../lemma_keys"
require_relative "../normalize"
require_relative "lemma_form_index"
require_relative "../store/lemma_rollup"
require_relative "language_aliases"
require_relative "lemma_key_scope"
require_relative "form_tables"
require_relative "published_form_lemma"

module Nabu
  module Query
    # From a form to its lemma: `nabu lemma tulit --lang lat` answers that
    # tulit is a form of fero, with how many passages carry the spelling,
    # the lemma's attestations in the language and where they come from.
    #
    # Every read is precompiled (the desk-commands law):
    #
    # - the corpus lemma index's surface-form table (Store::LemmaForms) —
    #   per (folded lemma, folded form) the passages whose lemma rows carry
    #   that spelling — read through its form-keyed index, one range per
    #   folded key. Without that index the answer is an honest :unindexed,
    #   never a walk of the table;
    # - the catalog's lemma rollup (Store::LemmaRollup) for each candidate
    #   lemma: its attestations per language and grade (gold = verified
    #   annotation, silver = automatic) and the sources behind them. With a
    #   language, a candidate the rollup never attests in that language is
    #   dropped. The surface-form table is keyed by language, so under a
    #   language the passages spelled are that language's (Result#counted_in);
    #   a table built before that key counts every language, and the
    #   lemma's share of the language weighs the rank instead;
    # - the published Sanskrit form–lemma table (nabu-data, precompiled in
    #   db/form-tables.sqlite3 — Query::FormTables), with its part of
    #   speech, when the lane is fresh and the scope admits Sanskrit; and
    #   the published Greek, Old Norse and Old Irish tables
    #   (Query::PublishedFormLemma) on the same terms, each under its own
    #   language.
    #
    # The query folds like `lemma` and `search --lemma` (Normalize.query_forms
    # plus the language's own fold). An ambiguous form lists every lemma
    # with its counts, ranked by the lemma's own attestation in the scope:
    # gold before silver, then the most attested (Candidate#rank_key) —
    # never by the spelling's count, which the surface-form table keeps
    # across every language.
    class FormOf
      # One lemma the spelling belongs to. +passages+: passages whose lemma
      # rows carry the spelling under this lemma (every language);
      # +attestations+: { language => { "gold" => n, "silver" => n } } of
      # the lemma in the scope; +sources+: the top source slugs.
      # +share+: the part of the lemma's attestations, every language, that
      # lies in the scope (1.0 with no language given).
      Candidate = Data.define(:lemma, :key, :passages, :attestations, :sources, :share) do
        def initialize(share: 1.0, **) = super

        def gold = attestations.values.sum { |grades| grades.fetch("gold", 0) }
        def silver = attestations.values.sum { |grades| grades.fetch("silver", 0) }
        def languages = attestations.keys

        # The language attesting the lemma most (nil when the rollup holds
        # no attestation of it).
        def main_language
          attestations.max_by { |language, grades| [grades.values.sum, language] }&.first
        end

        # The rank under a language: a lemma some source verified (gold)
        # before one only a lemmatizer proposed, then the spelling's
        # passages taken in the lemma's share of the language — the
        # surface-form table counts a spelling across every language, so a
        # Finnish tulla's 212 passages spelled tulit weigh in Latin by the
        # one Latin attestation of tulla among its thousands.
        def scoped_rank = [gold.positive? ? 0 : 1, -(passages * share), lemma]
      end

      # One row of a published form–lemma table.
      Published = Data.define(:table, :lemma, :pos, :count)

      # +status+ :ok | :not_held (no lemma carries the spelling) |
      # :unindexed (the surface-form table or its form index is absent).
      # +counted_in+: the language the passages spelled are counted in, or
      # nil when they are every language's (no language named, or a
      # surface-form table built before its language key).
      Result = Data.define(:status, :form, :language, :candidates, :published, :notes, :seconds, :counted_in) do
        def initialize(counted_in: nil, **) = super

        def found? = status == :ok
        def lemmas = candidates.map(&:lemma) | published.map(&:lemma)

        # { language => candidates }, each candidate under the language
        # attesting it most, in the candidates' order (with no language
        # given: the passages carrying the spelling, most first), the
        # languages in the order of their first candidate; a candidate the
        # rollup does not attest under "".
        def by_language(rows = candidates)
          rows.group_by { |candidate| candidate.main_language.to_s }
        end

        # The corpus candidates other than the typed word itself (a word
        # that is a lemma AND, spelled so, a form of others).
        def others
          folded = Nabu::LemmaKeys.query_variants(form.to_s)
          candidates.reject { |candidate| folded.include?(candidate.key) }
        end

        # Whether the typed word is itself one of the corpus lemmas: a
        # lemma search that misses it missed by its filters or tier, never
        # because the word is no lemma.
        def itself_a_lemma? = others.size < candidates.size

        # "fero (695 passages), tollo (1)" — the unit on the first only.
        def listing(rows = others)
          rows.each_with_index.map do |candidate, index|
            unit = if index.zero?
                     " #{candidate.passages == 1 ? 'passage' : 'passages'}"
                   else
                     ""
                   end
            "#{candidate.lemma} (#{FormOf.delimit(candidate.passages)}#{unit})"
          end.join(", ")
        end
      end

      # The line under a lemma search that came back empty although the
      # typed word is a lemma (Result#itself_a_lemma?), with the other
      # lemmas the spelling belongs to.
      def self.filtered_lemma_clause(found)
        others = found.others
        "#{found.form} is a lemma; no passage carrying it is left under the filters or the tier read" \
          "#{" — spelled so it is also a form of #{found.listing(others)}" unless others.empty?}"
      end

      def self.delimit(number) = number.to_s.reverse.scan(/\d{1,3}/).join(",").reverse

      # const: render ceiling on candidate lemmas — a UX bound (an
      # ambiguous spelling rarely has more), not a corpus claim
      MAX_CANDIDATES = 12
      # const: render ceiling on the sources named per lemma
      TOP_SOURCES = 3
      # A lemma that is a word carries a letter; a lemmatizer's mark for an
      # unknown token ("[!]") does not and is never listed.
      WORD = /\p{L}/
      # The mark joining several lemmas on one token (the Referenzkorpus
      # Altdeutsch's "edere¦esse", "wesan¦sin"): no lemma a reader can look
      # up, so never offered as one. Where the index keys each reading
      # (Nabu::LemmaKeys, ReA) the readings answer as candidates; a join
      # whose readings are not keys is named among what is set aside.
      JOINED = "¦"
      # const: a ruled threshold, not a census — under a language, a lemma
      # with less than this share of its attestations there is a stray of
      # another language (#drop_noise)
      STRAY_SHARE = 0.05
      # The languages of the published tables beside Sanskrit, by name
      # (the unbuilt-table note).
      # const: one name per PublishedFormLemma lane, not a census
      PUBLISHED_NAMES = { "grc" => "Ancient Greek", "non" => "Old Norse", "sga" => "Old Irish" }.freeze

      INDEX_HINT = "the lemma index's form lookup is not built on this box — " \
                   "`bundle exec rake index:lemma_form_index` builds it (seconds; the next rebuild builds it too)"
      STALE_NOTE = "the surface-form table is flagged stale, so a count may lag the latest sync — " \
                   "`nabu index maintain` settles it"

      # +published+: the Greek, Old Norse and Old Irish tables
      # (PublishedFormLemma::Shelf or a stand-in); by default the shelf over
      # the same file as +form_tables+, when that is the instance's.
      def initialize(catalog:, fulltext:, form_tables: nil, published: :auto)
        @catalog = catalog
        @fulltext = fulltext
        @form_tables = form_tables
        @published = if published == :auto
                       form_tables.is_a?(FormTables::Shelf) &&
                         PublishedFormLemma::Shelf.new(path: form_tables.path, canonical_dir: form_tables.canonical_dir)
                     else
                       published
                     end
      end

      def run(form, language: nil)
        started = clock
        notes = []
        published = published_rows(form, language, notes)
        unless LemmaFormIndex.present?(@fulltext)
          status = published.empty? ? :unindexed : :ok
          return result(status, form, language, [], published, notes + [INDEX_HINT], started)
        end

        notes << STALE_NOTE unless Store::LemmaForms.usable?(@fulltext)
        candidates = corpus_candidates(form, language)
        noise = noise_note(language)
        notes << noise if noise
        status = candidates.empty? && published.empty? ? :not_held : :ok
        result(status, form, language, candidates, published, notes, started)
      end

      private

      def result(status, form, language, candidates, published, notes, started)
        Result.new(status: status, form: form, language: language, candidates: candidates,
                   published: published, notes: notes, seconds: clock - started,
                   counted_in: (language if language && LemmaFormIndex.per_language?(@fulltext)))
      end

      # The folded keys group by their language scope (Query::LemmaKeyScope):
      # a key only a script's transcode made (ཆོས → "chos") admits only the
      # lemmas attested in that script's languages, and counts only those.
      def corpus_candidates(form, language)
        @joined = []
        scoped = scoped_pairs(form, language)
        return [] if scoped.empty?

        merged = scoped.group_by(&:first).map do |lemma, group|
          [lemma, group.sum { |entry| entry[1] }, group.map(&:last).reduce { |a, b| a && b && (a | b) }]
        end
        merged.select! { |lemma, _, _| lemma.match?(WORD) }
        @joined, merged = merged.partition { |lemma, _, _| lemma.include?(JOINED) }
        @joined = answered_joins(@joined, merged)
        rows = rollup_rows(merged.map(&:first), language && LanguageAliases.variants(language))
        by_lemma = rows.group_by { |row| row[:lemma] }
        slugs = source_slugs(rows)
        kept = merged.filter_map do |lemma, passages, scope|
          own = by_lemma.fetch(lemma, [])
          own = own.select { |row| scope.include?(row[:language]) } if scope
          next if (language || scope) && own.empty?

          [lemma, passages, own, scope]
        end
        totals = (rollup_totals(kept.map(&:first)) if language)
        candidates = kept.map do |lemma, passages, own, _|
          held = own.sum { |row| row[:n] }
          share = totals && totals[lemma].to_i.positive? ? held.fdiv(totals[lemma]) : 1.0
          Candidate.new(lemma: lemma, key: lemma, passages: passages, attestations: attestations(own),
                        sources: top_sources(own, slugs), share: share)
        end
        ranked = if language && LemmaFormIndex.per_language?(@fulltext)
                   # The passages are the language's own: no share to weigh.
                   candidates.sort_by { |c| [c.gold.positive? ? 0 : 1, -c.passages, c.lemma] }
                 elsif language
                   candidates.sort_by(&:scoped_rank)
                 else
                   candidates.sort_by { |c| [-c.passages, c.key] }
                 end
        ranked = drop_noise(ranked)
        ranked.first(MAX_CANDIDATES).map do |candidate|
          scope = kept.find { |entry| entry.first == candidate.key }.last
          languages = (candidate.languages if scope)
          candidate.with(lemma: display_lemma(candidate.key, languages: languages))
        end
      end

      # The joined lemmas still to name as set aside: those whose readings
      # the index does not key (Nabu::LemmaKeys: ReA's readings are keys of
      # their own, so each answers as a candidate and the join needs no
      # word); a source whose ¦ the index keeps whole stays named.
      def answered_joins(joined, merged)
        keys = merged.map(&:first)
        joined.reject do |lemma, _, _|
          readings = lemma.split(JOINED).reject(&:empty?)
          !readings.empty? && (readings - keys).empty?
        end
      end

      # The noise rules (#drop_noise), applied only when a lemma some source
      # verified is listed: then a candidate is set aside, in this order,
      # when
      # - :echo — no source verified it and every attestation of it is a
      #   passage carrying this spelling (a lemmatizer naming the token
      #   after itself or after a look-alike: ṯuluṯ for tulit);
      # - :stray — under a language, under STRAY_SHARE of its attestations
      #   lie in that language (a Finnish tulla attested once in Latin);
      # - :form — its own spelling is a form of a lemma listed above it in
      #   more passages than it is attested as a lemma (ferre standing as
      #   a lemma beside fero, whose infinitive it is); a spelling a few
      #   misaligned rows hang on a big lemma (et under sum) is no such
      #   form. One read of the form index per candidate.
      # What was set aside is named in a note (#run).
      def drop_noise(ranked)
        @set_aside = []
        return ranked unless ranked.any? { |candidate| candidate.gold.positive? }

        kept = []
        ranked.each do |candidate|
          reason = noise_reason(candidate, kept)
          reason ? @set_aside << [candidate, reason] : kept << candidate
        end
        kept
      end

      def noise_reason(candidate, above)
        attested = candidate.gold + candidate.silver
        return :echo if candidate.gold.zero? && attested.positive? && attested <= candidate.passages
        return :stray if candidate.share < STRAY_SHARE
        return nil if above.empty?

        heads = LemmaFormIndex.lemmas_of(@fulltext, [candidate.key]).to_h
        head = above.find { |kept| kept.key != candidate.key && heads.fetch(kept.key, 0) > attested }
        head && [:form, head.key]
      end

      def noise_note(language)
        set_aside = @set_aside.to_a
        joined = @joined.to_a.first(MAX_CANDIDATES).map do |lemma, passages, _|
          "#{display_lemma(lemma)} (several lemmas joined, #{FormOf.delimit(passages)} " \
            "#{passages == 1 ? 'passage' : 'passages'})"
        end
        return nil if set_aside.empty? && joined.empty?

        languages = language && LanguageAliases.variants(language)
        named = set_aside.map do |candidate, reason|
          kind, head = reason
          attested = candidate.gold + candidate.silver
          why = case kind
                when :echo then "automatic, this spelling only"
                when :stray then "mostly another language, #{FormOf.delimit(attested)} " \
                                 "#{attested == 1 ? 'attestation' : 'attestations'} here"
                else "itself a form of #{display_lemma(head, languages: languages)}"
                end
          "#{display_lemma(candidate.key)} (#{why})"
        end
        "set aside as noise: #{(named + joined).join(', ')}"
      end

      # [[lemma, passages, scope-or-nil]] off the form index, per key scope.
      # The passages are counted in the language named (or the key's script
      # scope) where the surface-form table is keyed by language.
      def scoped_pairs(form, language)
        named = language && LanguageAliases.variants(language)
        LemmaKeyScope.keys(form, language: language).group_by { |_, scope| scope }.flat_map do |scope, keys|
          languages = named || scope&.to_a
          LemmaFormIndex.lemmas_of(@fulltext, keys.map(&:first), languages: languages)
                        .map { |lemma, passages| [lemma, passages, scope] }
        end
      end

      def rollup_rows(lemmas, languages)
        table = Store::LemmaRollup::LEMMA_TABLE
        return [] unless @catalog.table_exists?(table)

        ds = @catalog[table].where(lemma: lemmas)
        ds = ds.where(language: languages) if languages
        ds.group(:lemma, :language, :grade, :source_id)
          .select(:lemma, :language, :grade, :source_id, Sequel.function(:sum, :occurrences).as(:n))
          .all
      end

      # { lemma => its attestations in every language } — one grouped read
      # of the rollup for the candidates.
      def rollup_totals(lemmas)
        table = Store::LemmaRollup::LEMMA_TABLE
        return {} if lemmas.empty? || !@catalog.table_exists?(table)

        @catalog[table].where(lemma: lemmas).group(:lemma)
                       .select_hash(:lemma, Sequel.function(:sum, :occurrences).as(:n))
      end

      def attestations(rows)
        rows.each_with_object({}) do |row, out|
          grades = (out[row[:language]] ||= Hash.new(0))
          grades[row[:grade]] += row[:n]
        end
      end

      def source_slugs(rows)
        ids = rows.map { |row| row[:source_id] }.uniq
        ids.empty? ? {} : @catalog[:sources].where(id: ids).as_hash(:id, :slug)
      end

      def top_sources(rows, slugs)
        rows.group_by { |row| row[:source_id] }
            .map { |id, group| [slugs.fetch(id, id.to_s), group.sum { |row| row[:n] }] }
            .sort_by { |slug, n| [-n, slug] }
            .first(TOP_SOURCES).map(&:first)
      end

      # The lemma as the lemma index stores it unfolded (λέγω, not λεγω):
      # the first row of its postings range — one indexed read; for a
      # script-scoped candidate, the first row in its languages (ཅོས, not
      # a Latin "cos" sharing the folded key).
      def display_lemma(folded, languages: nil)
        table = Store::Indexer::LEMMA_TABLE
        return folded unless @fulltext.table_exists?(table)

        ds = @fulltext[table].where(lemma_folded: folded)
        ds = ds.where(language: languages) if languages
        ds.get(:lemma_raw) || folded
      end

      # The published Sanskrit table, when its precompiled lane is fresh
      # and the scope admits Sanskrit; a stale or unbuilt lane under an
      # explicit Sanskrit scope is named, never read whole.
      def published_rows(form, language, notes)
        sanskrit_rows(form, language, notes) + other_published_rows(form, language, notes)
      end

      # The Greek, Old Norse and Old Irish tables (PublishedFormLemma), each
      # read under its own language only; an unbuilt or stale one under an
      # explicit scope is named, never read whole.
      def other_published_rows(form, language, notes)
        return [] unless @published

        PublishedFormLemma.lanes_for(language).flat_map do |lane|
          resolver = @published.resolver(lane)
          if resolver.nil?
            state = @published.status(lane)
            if language && state != :no_source
              what = state == :stale ? FormTables.state_words(state, @published.moved(lane)) : "is #{state}"
              notes << "the published #{PUBLISHED_NAMES.fetch(lane)} form–lemma table #{what} — " \
                       "`#{FormTables::BUILD_COMMAND}` builds it"
            end
            next []
          end

          table = PublishedFormLemma::LANES.fetch(lane).name
          resolver.lookup(form).map do |row|
            Published.new(table: table, lemma: row.lemma, pos: row.pos, count: row.count)
          end
        end
      end

      def sanskrit_rows(form, language, notes)
        return [] if @form_tables.nil?
        return [] if language && !LanguageAliases.variants(language).include?("san")

        resolver = @form_tables.resolver("san")
        if resolver.nil?
          state = @form_tables.status("san")
          if language && state != :no_source
            notes << "the published Sanskrit form–lemma table is #{state} — " \
                     "`#{FormTables::BUILD_COMMAND}` builds it"
          end
          return []
        end

        resolver.lookup(form).map do |candidate|
          Published.new(table: "nabu-data form–lemma (san)", lemma: candidate.lemma, pos: candidate.pos,
                        count: candidate.count)
        end
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
