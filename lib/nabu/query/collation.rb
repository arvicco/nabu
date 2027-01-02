# frozen_string_literal: true

require_relative "align"

module Nabu
  module Query
    # `align REF --collate [--base LABEL]` (docs/intertext-design.md §2, P15-4):
    # witness DIFF over the alignment hub. Align renders the witness columns;
    # the eye still does the diffing. Collation does it mechanically, in the
    # compact APPARATUS style of textual criticism: the base reading in full,
    # then per witness ONLY the divergences (substitutions/omissions/
    # insertions marked, agreements elided). It is a renderer over Align's
    # aligned rows — not a new lookup model, so the P11-8 range grammar and the
    # P15-8 --long rule compose for free.
    #
    # == Compared after the search fold, printed verbatim
    #
    # Tokens are COMPARED by the key the search would match them by: the
    # conventions-§9 search form of the token for the cell's language
    # (Normalize.search_form — case, accents and breathings, final sigma,
    # the per-language rules), with punctuation removed (the search
    # tokenizer never sees it: SBLGNT's ⸂ ⸃, a trailing full stop) and, for
    # Greek, the CNTR suspension overline ¯ read as the ν it stands for
    # (COMPARE_EXTRAS). Without this the unaccented lower-case majuscule
    # transcriptions differ from an accented edition in every word, and the
    # real variants drown. The PRINTED readings are always the witness's own
    # tokens; differences that vanish under the fold (spelling only) are kept
    # apart on Reading#orthography, shown only on request.
    #
    # The exception is a CASE-SIGNIFICANT transcription: Helsinki ASCII
    # writes letters with capitals and symbols (S = š, E = ę, O = ǫ, I = ь),
    # so downcasing would conflate real variants. A cell where any witness
    # shows a capital after a lower-case letter inside a word (pridO, ZIlamI)
    # is compared VERBATIM (raw tokens, as before), stated on Cell#comparison.
    #
    # The fold still does NOT bridge scripts (Cyrillic stays Cyrillic while
    # Helsinki merely downcases), so comparison happens only between
    # witnesses that share BOTH language AND Unicode script — the measured
    # collatable cell. A same-work witness in a DIFFERENT script (the PROIEL
    # Cyrillic Marianus beside the Helsinki CCMH codices) renders undiffed,
    # aligned but honestly labelled "not collated — different transcription
    # system".
    #
    # == Grouping: (language, script), argued
    #
    # Language ALONE is not enough (chu holds both the Cyrillic Marianus and the
    # Helsinki-ASCII CCMH codices — the same language in two scripts that cannot
    # be folded together). Script ALONE is not enough either (Gothic, Latin,
    # English and the Helsinki CCMH are all written in the Latin script but are
    # four different languages). So the collatable cell is the PAIR: witnesses
    # that share the language (the measured collatable axis — grc 7,643 /
    # lat 6,974 / chu 3,764 same-language verses) AND the majority Unicode
    # script of their rendered text. Script is detected from the TEXT, not from
    # metadata, because the metadata language code (chu) does not record which
    # transcription a witness uses.
    #
    # Cells cannot repeat a witness (P18-3, the dedupe audit): they are
    # hash-grouped by (language, script) and Align yields each registered
    # witness at most once per ref, so every reading lands in exactly one
    # cell, exactly once.
    #
    # == Base witness
    #
    # The base of a cell is its FIRST witness in REGISTRY ORDER (the registry is
    # the curated display order — see Align), unless `--base` names one by label
    # or document urn, in which case that witness heads the cell it belongs to.
    class Collation
      # Same caller-fixable surface as Align (unknown work, ref not found, index
      # not built) plus the --base miss — the CLI/MCP layers turn it into
      # exit 1 / isError.
      Error = Align::Error

      # The Unicode scripts collation can name (majority wins; anything else is
      # "Other"). Order is irrelevant — the counts decide. P86-2: covers every
      # byte-checkable registry script (the script_check_test drift guard
      # asserts ⊇ ScriptCheck::PROPERTIES) plus the display-grouping extras a
      # witness cell needs beyond registry claims (Georgian, the kana pair).
      SCRIPTS = {
        "Greek" => /\p{Greek}/, "Latin" => /\p{Latin}/, "Cyrillic" => /\p{Cyrillic}/,
        "Armenian" => /\p{Armenian}/, "Hebrew" => /\p{Hebrew}/, "Arabic" => /\p{Arabic}/,
        "Georgian" => /\p{Georgian}/, "Coptic" => /\p{Coptic}/, "Syriac" => /\p{Syriac}/,
        "Devanagari" => /\p{Devanagari}/, "Han" => /\p{Han}/,
        "Hiragana" => /\p{Hiragana}/, "Katakana" => /\p{Katakana}/,
        "Ogham" => /\p{Ogham}/, "Old Italic" => /\p{Old_Italic}/,
        "Egyptian Hieroglyphs" => /\p{Egyptian_Hieroglyphs}/, "Glagolitic" => /\p{Glagolitic}/,
        "Runic" => /\p{Runic}/, "Gothic" => /\p{Gothic}/, "Cuneiform" => /\p{Cuneiform}/,
        "Phoenician" => /\p{Phoenician}/, "Tibetan" => /\p{Tibetan}/,
        "Ethiopic" => /\p{Ethiopic}/, "Hangul" => /\p{Hangul}/, "Avestan" => /\p{Avestan}/,
        "Ugaritic" => /\p{Ugaritic}/, "Old Persian" => /\p{Old_Persian}/,
        "Myanmar" => /\p{Myanmar}/, "Gurmukhi" => /\p{Gurmukhi}/,
        "Balinese" => /\p{Balinese}/, "Javanese" => /\p{Javanese}/,
        "Rejang" => /\p{Rejang}/, "Sundanese" => /\p{Sundanese}/,
        "Linear A" => /\p{Linear_A}/, "Linear B" => /\p{Linear_B}/,
        "Cypriot" => /\p{Cypriot}/, "Sinhala" => /\p{Sinhala}/,
        "Mongolian" => /\p{Mongolian}/, "Tangut" => /\p{Tangut}/,
        "Cherokee" => /\p{Cherokee}/
      }.freeze
      private_constant :SCRIPTS

      # A token that is ENTIRELY punctuation/separator — dropped before the diff
      # (a bare "." between words). A token carrying even one letter/digit is
      # kept verbatim, markers and all ("k&", "Cetyr$mi" stay whole — stripping
      # their markers would destroy information exactly as folding does).
      PUNCT_ONLY = /\A[\p{P}\p{S}\p{Z}]+\z/
      private_constant :PUNCT_ONLY

      # Comparison-only folds on top of the search form, keyed by primary
      # language subtag. grc: CNTR writes ¯ (U+00AF) for a suspended nu
      # (φερο¯τεσ, παραλυτικο¯ — the MES grammar's "terminating-nu
      # overline"); the stored search form keeps it, so a comparison must
      # read it as ν or every such word is a false variant. Collation-only by
      # design: moving it into the search fold changes the stored search
      # column and needs a rebuild.
      COMPARE_EXTRAS = { "grc" => ->(key) { key.tr("¯", "ν") } }.freeze
      private_constant :COMPARE_EXTRAS

      # A capital after a lower-case letter inside a word: the mark of a
      # case-significant transcription (Helsinki pridO, ZIlamI, nosEqe).
      CASE_SIGNIFICANT = /\p{Ll}\p{Lu}/
      private_constant :CASE_SIGNIFICANT

      # One word-level edit of a witness against its cell's base, in base order:
      #   :sub   base tokens the witness REPLACES (with `witness` tokens)
      #   :del   base tokens the witness OMITS (nothing in their place)
      #   :ins   tokens the witness INSERTS (absent from the base)
      #   :move  base tokens the witness has in ANOTHER place (a word-order
      #          variant: an omission and an addition of the same folded
      #          tokens); `after` is the witness token they now follow (nil
      #          when they open the witness)
      #   :orth  (Reading#orthography only) tokens equal after the fold but
      #          spelled differently
      # Tokens are always the readings' own, never their folded keys.
      Edit = Data.define(:op, :base, :witness, :after) do
        def initialize(after: nil, **fields) = super
      end

      # A witness collated against the base: its label + effective license +
      # source, its divergences (empty ⇒ agrees with the base after the fold),
      # its spelling-only differences (:orth edits; empty in a verbatim cell),
      # its full raw tokens (rendered only under --long), whether it IS the
      # base row, and the passage urns its text comes from (the exporter's row
      # identity).
      Reading = Data.define(:label, :license_class, :source_slug, :is_base, :edits, :orthography, :tokens, :urns)

      # A same-(language, script) cell of ≥2 witnesses collated against a base.
      # `readings` lead with the base row, then the rest in registry order.
      # `comparison` is :folded (tokens compared by their search form) or
      # :verbatim (a case-significant transcription — raw tokens).
      Cell = Data.define(:language, :script, :base_label, :comparison, :readings)

      # A witness that could NOT be collated, rendered undiffed and honestly:
      #   :cross_script — a same-language witness in a DIFFERENT script exists,
      #                   and the fold cannot bridge them (Cyrillic vs Helsinki)
      #   :sole         — the only witness of its (language, script) at this ref
      # +urns+ are the witness's passage urns, as on Reading.
      Aside = Data.define(:label, :language, :script, :license_class, :source_slug, :text, :reason, :urns)

      # A witness with no collatable text here — named, never diffed. `status` is
      # :no_match / :not_synced (from Align) or :withheld (license-excluded on a
      # gated surface).
      Missing = Data.define(:label, :status)

      # One ref's apparatus: the ref, its collated cells, its uncollated asides,
      # and its missing witnesses.
      RefCollation = Data.define(:ref, :cells, :asides, :missing)

      # The whole answer: work/title, the normalized query, one RefCollation per
      # ref (a single ref → one entry; a range → one per attested ref, capped as
      # Align caps unless --long), plus the range cap accounting.
      Result = Data.define(:work, :title, :query, :refs, :truncated, :total)

      def initialize(catalog:, fulltext:, registry:)
        @align = Align.new(catalog: catalog, fulltext: fulltext, registry: registry)
      end

      # Collate +ref+ (a citation, a range/chapter, or a passage urn) across the
      # witnesses of +work+. `base` overrides the per-cell base by label/urn;
      # `long` lifts the range cap AND asks the renderer for full tokens;
      # `exclude_licenses` withholds those license classes from the diff (the
      # MCP gate — the CLI, an owner-local surface, passes none).
      def run(ref, work: nil, base: nil, long: false, exclude_licenses: [])
        aligned = @align.run(ref, work: work, long: long)
        validate_base!(aligned, base)
        case aligned
        when Align::RangeResult
          refs = aligned.groups.map do |group|
            collate(group.ref, group.witnesses, base: base, exclude_licenses: exclude_licenses)
          end
          Result.new(work: aligned.work, title: aligned.title, query: aligned.query,
                     refs: refs, truncated: aligned.truncated, total: aligned.total)
        else
          rc = collate(aligned.ref, aligned.witnesses, base: base, exclude_licenses: exclude_licenses)
          Result.new(work: aligned.work, title: aligned.title, query: aligned.ref,
                     refs: [rc], truncated: false, total: 1)
        end
      end

      # One ref's apparatus over Align's witnesses for it (the exporter's seam:
      # it walks a whole work chapter by chapter through Align and collates
      # each group). No range-wide --base check here — a base absent from this
      # ref simply leaves each cell on its registry-order base, which is what
      # a work-wide walk needs; #run keeps the caller-facing refusal.
      def collate(ref, witnesses, base: nil, exclude_licenses: [])
        attesting = witnesses.select { |witness| witness.status == :ok }
        withheld, present = attesting.partition { |witness| exclude_licenses.include?(witness.license_class) }
        missing = witnesses.reject { |witness| witness.status == :ok }
                           .map { |witness| Missing.new(label: witness.label, status: witness.status) }
        missing += withheld.map { |witness| Missing.new(label: witness.label, status: :withheld) }

        cells, asides = partition_cells(present, base)
        RefCollation.new(ref: ref, cells: cells, asides: asides, missing: missing)
      end

      private

      # -- per-ref collation -------------------------------------------------------

      # Group the present witnesses (registry order) by (language, script). A
      # cell of ≥2 collates; a lone witness becomes an aside — :cross_script when
      # its language has another (differently-scripted) witness here, :sole
      # otherwise.
      def partition_cells(present, base)
        by_language = present.group_by(&:language)
        cells = []
        asides = []
        present.group_by { |witness| [witness.language, script_of(witness_text(witness))] }
               .each do |(language, script), members|
          if members.size >= 2
            cells << build_cell(language, script, members, base)
          else
            witness = members.first
            reason = by_language[language].size > 1 ? :cross_script : :sole
            asides << Aside.new(label: witness.label, language: language, script: script,
                                license_class: witness.license_class, source_slug: witness.source_slug,
                                text: witness_text(witness), reason: reason, urns: urns_of(witness))
          end
        end
        [cells, asides]
      end

      def build_cell(language, script, members, base)
        base_witness = members.find { |witness| base_match?(witness, base) } || members.first
        comparison = members.any? { |witness| witness_text(witness).match?(CASE_SIGNIFICANT) } ? :verbatim : :folded
        base_tokens = tokens_of(base_witness)
        base_keys = keys_of(base_tokens, language, comparison)
        readings = members.map do |witness|
          is_base = witness.equal?(base_witness)
          tokens = tokens_of(witness)
          edits, orthography = if is_base
                                 [[], []]
                               else
                                 diff(base_tokens, base_keys, tokens, keys_of(tokens, language, comparison))
                               end
          Reading.new(label: witness.label, license_class: witness.license_class,
                      source_slug: witness.source_slug, is_base: is_base, edits: edits,
                      orthography: orthography, tokens: tokens, urns: urns_of(witness))
        end
        ordered = readings.select(&:is_base) + readings.reject(&:is_base)
        Cell.new(language: language, script: script, base_label: base_witness.label, comparison: comparison,
                 readings: ordered)
      end

      # -- tokens & scripts --------------------------------------------------------

      def witness_text(witness)
        witness.sentences.map(&:text).join(" ")
      end

      def urns_of(witness)
        witness.sentences.map(&:urn)
      end

      def tokens_of(witness)
        witness_text(witness).split(/\s+/).reject { |token| token.empty? || token.match?(PUNCT_ONLY) }
      end

      # The comparison keys of +tokens+: the tokens themselves in a verbatim
      # cell, else each token's search form for +language+ with punctuation
      # removed and the language's COMPARE_EXTRAS applied. A token that folds
      # to nothing keeps itself as its key (never silently equal to another).
      def keys_of(tokens, language, comparison)
        return tokens if comparison == :verbatim

        extra = COMPARE_EXTRAS[Normalize.primary_subtag(language)]
        tokens.map do |token|
          key = Normalize.search_form(token, language: language).gsub(/\p{P}/, "")
          key = extra.call(key) if extra
          key.empty? ? token : key
        end
      end

      # The majority Unicode script of +text+ (counting characters), or "Other"
      # when none of the named scripts appear — the honest fallback rather than a
      # wrong guess.
      def script_of(text)
        name, count = SCRIPTS.map { |script, pattern| [script, text.scan(pattern).size] }.max_by(&:last)
        count.positive? ? name : "Other"
      end

      # -- word-level LCS diff -----------------------------------------------------

      # The apparatus of +other+ against +base+, as [edits, orthography]. A
      # classic LCS backtrack over the comparison KEYS yields per-token
      # equal/delete/insert ops (by index); adjacent non-equal ops coalesce
      # into one Edit (a run of deletes + inserts is a substitution; deletes
      # alone an omission; inserts alone an insertion), an omission and an
      # insertion of the same keys pair into one :move, and adjacent equal
      # ops whose raw tokens differ coalesce into :orth edits. Every Edit
      # carries the raw tokens.
      def diff(base, base_keys, other, other_keys)
        ops = lcs_ops(base_keys, other_keys)
        # chunk's nil key drops the op and closes the run.
        edit_runs = ops.chunk { |kind, _, _| kind == :eq ? nil : true }.map(&:last)
        spelling_runs = ops.chunk { |kind, i, j| true if kind == :eq && base[i] != other[j] }.map(&:last)
        edits = pair_moves(edit_runs, base_keys, other_keys).map { |run| edit_of(run, base, other) }
        orthography = spelling_runs.map do |run|
          Edit.new(op: :orth, base: run.map { |_, i, _| base[i] }, witness: run.map { |_, _, j| other[j] })
        end
        [edits, orthography]
      end

      # Pair each pure-omission run with the first unpaired pure-insertion run
      # carrying the same keys: the word moved. The pair becomes one
      # [:move, del_run, ins_run] entry at the omission's place; the
      # insertion run leaves the list.
      def pair_moves(runs, base_keys, other_keys)
        taken = {}
        moves = {}
        runs.each_with_index do |run, at|
          next unless run.all? { |kind, _, _| kind == :del }

          keys = run.map { |_, i, _| base_keys[i] }
          partner = runs.each_index.find do |other_at|
            !taken[other_at] && runs[other_at].all? { |kind, _, _| kind == :ins } &&
              runs[other_at].map { |_, _, j| other_keys[j] } == keys
          end
          next unless partner

          taken[partner] = true
          moves[at] = partner
        end
        runs.each_with_index.filter_map do |run, at|
          next if taken[at]

          moves.key?(at) ? [:move, run, runs[moves[at]]] : run
        end
      end

      # Each op is [:eq | :del | :ins, base index or nil, other index or nil].
      def lcs_ops(base, other)
        table = lcs_table(base, other)
        ops = []
        i = base.length
        j = other.length
        while i.positive? && j.positive?
          if base[i - 1] == other[j - 1]
            ops << [:eq, i - 1, j - 1]
            i -= 1
            j -= 1
          elsif table[i - 1][j] >= table[i][j - 1]
            ops << [:del, i - 1, nil]
            i -= 1
          else
            ops << [:ins, nil, j - 1]
            j -= 1
          end
        end
        (ops << [:del, i - 1, nil]) && (i -= 1) while i.positive?
        (ops << [:ins, nil, j - 1]) && (j -= 1) while j.positive?
        ops.reverse
      end

      def lcs_table(base, other)
        table = Array.new(base.length + 1) { Array.new(other.length + 1, 0) }
        (1..base.length).each do |i|
          (1..other.length).each do |j|
            table[i][j] = if base[i - 1] == other[j - 1]
                            table[i - 1][j - 1] + 1
                          else
                            [table[i - 1][j], table[i][j - 1]].max
                          end
          end
        end
        table
      end

      # An Edit from one run of ops (or a [:move, del_run, ins_run] pairing),
      # with the readings' raw tokens.
      def edit_of(run, base, other)
        if run.first == :move
          _, removed, added = run
          first = added.first[2]
          return Edit.new(op: :move, base: removed.map { |_, i, _| base[i] },
                          witness: added.map { |_, _, j| other[j] }, after: first.positive? ? other[first - 1] : nil)
        end

        base_tokens = run.filter_map { |kind, i, _| base[i] if kind == :del }
        witness_tokens = run.filter_map { |kind, _, j| other[j] if kind == :ins }
        op = if base_tokens.any? && witness_tokens.any? then :sub
             elsif base_tokens.any? then :del
             else :ins
             end
        Edit.new(op: op, base: base_tokens, witness: witness_tokens)
      end

      # -- --base resolution -------------------------------------------------------

      def validate_base!(aligned, base)
        return if base.nil?

        witnesses = aligned.is_a?(Align::RangeResult) ? aligned.groups.flat_map(&:witnesses) : aligned.witnesses
        return if witnesses.any? { |witness| base_match?(witness, base) }

        labels = witnesses.map(&:label).uniq
        raise Error, "no witness matches the base #{base.inspect} — witnesses here: #{labels.join(', ')}"
      end

      def base_match?(witness, base)
        return false if base.nil?

        wanted = base.to_s.strip.downcase
        witness.label.to_s.downcase == wanted || witness.document_urn.to_s.downcase == wanted
      end
    end
  end
end
