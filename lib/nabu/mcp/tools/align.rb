# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_align tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      ALIGN_DESCRIPTION =
        "Cross-source alignment over the local nabu corpus: one citation of a registered work " \
        "rendered across EVERY witness the alignment registry names — e.g. the same New " \
        "Testament verse in Greek, Latin, Gothic, Classical Armenian, and Old Church Slavonic " \
        "at once. `ref` is a citation in the work's scheme (\"MARK 2.3\"; case/spacing/" \
        "chapter:verse colons normalize) or a passage urn to pivot from a search/show hit. " \
        "`work` picks the registry work when several exist (optional with one). Witnesses come " \
        "in registry order; each carries its language and license_class (the NT witnesses are " \
        "nc — PRESERVE the license fields when quoting), and every sentence row carries urn + " \
        "language + license_class + source. Sentence≠verse: a sentence spanning a verse " \
        "boundary lists every ref it covers. Honest absence: a witness lacking the verse reads " \
        "status no_match; a registered-but-unsynced witness reads not_synced. `ref` may also be " \
        "a whole CHAPTER (\"JON 1\") or an inclusive same-book verse RANGE (\"JON 1.1-1.16\"): " \
        "the reply is a `refs` array, one entry per ref in document order (each with the same " \
        "witness columns), capped at #{MAX_ALIGN_REFS} with an honest truncation note. Witnesses " \
        "absent from EVERY ref of a range are summarized once in `absent_witnesses` " \
        "(reason not_attested|not_synced) and omitted from the per-ref columns, so a chapter stays " \
        "readable. A SINGLE ref folds the same way by default: witnesses with nothing at the ref " \
        "(no_match / not_synced) collapse into `absent_witnesses` (label + reason) with " \
        "`absent_counts`, and only attesting/withheld witnesses keep full blocks; absent_witnesses names " \
        "at most #{Query::Align::ABSENT_NAMED} (absent_truncated says when more were counted); `long: true` " \
        "restores every witness column. `collate: true` returns a witness DIFF instead: an apparatus per " \
        "(language, script) cell (base reading + each witness's real differences — sub/del/ins/move, " \
        "counted — with words compared after the search fold but quoted as written), with cross-script " \
        "witnesses rendered undiffed and labelled honestly — the fold cannot bridge e.g. the " \
        "Cyrillic Marianus and the Helsinki-ASCII CCMH codices. `renderings: LEMMA` (no ref) answers how " \
        "every witness of the work renders one lemma of the base witness (`base`, default the first) — " \
        "for Greek λόγος in the New Testament, Gothic waurd, Old Church Slavonic слово, Latin verbum and " \
        "sermo — the lemmas standing in the same verses ranked by Dice score over verses, each with the " \
        "verses it shares (`nabu align --renderings`).".freeze

      ALIGN_SCHEMA = {
        type: "object",
        properties: {
          ref: { type: "string",
                 description: "Citation in the work's scheme (e.g. \"MARK 2.3\"), a whole " \
                              "chapter (\"JON 1\"), an inclusive same-book verse range " \
                              "(\"JON 1.1-1.16\"), or a passage urn to pivot from." },
          work: { type: "string",
                  description: "Alignment work id from the registry (optional when exactly " \
                               "one work is registered)." },
          collate: { type: "boolean",
                     description: "Diff the witnesses instead of listing them: an apparatus per " \
                                  "(language, script) cell — base reading plus each witness's real " \
                                  "differences only (words compared after the search fold: case, " \
                                  "accents, breathings, final sigma, the nu overline, punctuation; a " \
                                  "case-significant transcription such as Helsinki is compared " \
                                  "verbatim); cross-script witnesses rendered undiffed and labelled " \
                                  "honestly (the fold cannot bridge e.g. the Cyrillic Marianus and " \
                                  "the Helsinki-ASCII CCMH codices)." },
          base: { type: "string",
                  description: "With collate: the base witness (label or document urn) each cell " \
                               "diffs against (default: the first witness in registry order); with " \
                               "renderings: the witness whose lemma is read." },
          orthography: { type: "boolean", default: false,
                         description: "With collate: also return each witness's spelling-only " \
                                      "differences (equal after the fold, written differently) " \
                                      "as `orthography` (op orth)." },
          long: { type: "boolean", default: false,
                  description: "Single ref: list EVERY registered witness in full (no_match / " \
                               "not_synced columns included) instead of folding the absent ones " \
                               "into absent_witnesses + absent_counts (the default — the nt hub " \
                               "registers some 375 witnesses, most absent at any verse). Ranges " \
                               "keep their own absent-from-every-ref summary either way. On both, " \
                               "absent_witnesses names only the first #{Query::Align::ABSENT_NAMED} " \
                               "unless long: true (absent_counts always counts them all)." },
          renderings: { type: "string",
                        description: "Instead of a ref: a lemma of the base witness (\"λόγος\"); the " \
                                     "answer is how every other witness of the work renders it — the " \
                                     "lemmas standing in the same verses, each with the verses it " \
                                     "shares and its Dice score over verses (2 × shared / (verses with " \
                                     "the lemma + verses with the other), 1.0 = exactly the same " \
                                     "verses), read off the stored gold lemmas. The alignment is by " \
                                     "verse, so the first rows are the renderings and the rest are " \
                                     "company. `work` names the work (optional with one), `base` the " \
                                     "witness the lemma is read in, `witnesses` narrows the others, " \
                                     "`long` shows #{Query::AlignRenderings::LONG_SHOWN} rows per " \
                                     "witness instead of #{Query::AlignRenderings::SHOWN}." },
          witnesses: { type: "array", items: { type: "string" },
                       description: "With renderings: read only these witnesses (labels or document " \
                                    "urns) beside the base, in this order." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        additionalProperties: false
      }.freeze

      private

      def align(args)
        return align_renderings(args) if string_arg(args, "renderings")

        ref = string_arg(args, "ref") or
          raise InvalidArguments, "nabu_align needs a ref (a citation like MARK 2.3, or a passage urn) " \
                                  "or renderings (a lemma of the base witness)"
        registry = resolve(@alignments)
        return note(NO_ALIGNMENTS_NOTE) if registry.nil? || registry.empty?

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        fulltext = resolve(@fulltext)
        return note(ALIGN_REBUILDING_NOTE) unless fulltext&.table_exists?(Store::AlignmentIndexer::TABLE)

        include_restricted = args["include_restricted"] == true
        return collate(args, catalog, fulltext, registry, include_restricted) if args["collate"] == true

        result = Query::Align.new(catalog: catalog, fulltext: fulltext, registry: registry)
                             .run(ref, work: string_arg(args, "work"))
        payload = if result.is_a?(Query::Align::RangeResult)
                    align_range_payload(result, include_restricted: include_restricted, long: args["long"] == true)
                  else
                    align_payload(result, include_restricted: include_restricted, long: args["long"] == true)
                  end
        json(with_witness_labels(catalog, payload))
      rescue Query::Align::Error => e
        # Caller-fixable (unknown work, unaligned urn): isError so the model
        # self-corrects (SEP-1303), same stance as bad arguments.
        tool_error(align_refusal(e.message))
      end

      # `collate: true` on nabu_align (P15-4): the witness DIFF apparatus. Same
      # index/registry contract as align; the license gate WITHHOLDS excluded
      # witnesses from the diff bodily (they cannot leak through a divergence
      # line) unless include_restricted.
      def collate(args, catalog, fulltext, registry, include_restricted)
        exclude = include_restricted ? [] : EXCLUDED_LICENSE_CLASSES
        collation = Query::Collation.new(catalog: catalog, fulltext: fulltext, registry: registry)
        result = collation.run(string_arg(args, "ref"), work: string_arg(args, "work"),
                                                        base: string_arg(args, "base"), exclude_licenses: exclude)
        json(collation_payload(result, orthography: args["orthography"] == true))
      end

      # -- align internals ---------------------------------------------------------

      # A single ref (compact by default, mirroring `nabu align`): witnesses
      # with nothing at the ref are folded through the SAME seam the CLI and
      # the range view use (Query::Align.lift_absent_witnesses) into
      # absent_witnesses (the range payload's row shape) + absent_counts;
      # long: true keeps every column. The attestation count in the note
      # always names the full registered roster.
      def align_payload(result, include_restricted:, long: false)
        attesting = result.witnesses.count { |witness| witness.status == :ok }
        shown, absent = fold_single_ref(result, long: long)
        {
          type: "alignment", work: result.work, title: result.title, ref: result.ref,
          witnesses: shown.map { |witness| align_witness_payload(witness, include_restricted) },
          absent_witnesses: absent_rows(absent, long: long),
          absent_counts: absent_counts(absent),
          absent_truncated: absent_truncated?(absent, long: long),
          note: "#{attesting} of #{result.witnesses.size} registered witnesses attest #{result.ref}; " \
                "statuses: ok (sentences follow), no_match (verse absent from that witness), " \
                "not_synced (registered, no data yet), withheld (license-excluded)#{single_fold_note(absent)}" \
                "#{absent_cap_note(absent, long: long)}"
        }
      end

      def fold_single_ref(result, long:)
        return [result.witnesses, []] if long

        group = Query::Align::RefGroup.new(ref: result.ref, witnesses: result.witnesses)
        (present,), absent = Query::Align.lift_absent_witnesses([group])
        [present.witnesses, absent]
      end

      def absent_counts(absent)
        { not_attested: absent.count { |witness| witness.reason == :not_attested },
          not_synced: absent.count { |witness| witness.reason == :not_synced },
          total: absent.size }
      end

      # The absent list names at most Query::Align::ABSENT_NAMED witnesses
      # (the full library's nt hub registers ~375, most absent at any verse);
      # absent_counts always counts them all, and long: true names every one.
      def absent_rows(absent, long:)
        rows = long ? absent : absent.first(Query::Align::ABSENT_NAMED)
        rows.map { |witness| { label: witness.label, reason: witness.reason.to_s } }
      end

      def absent_truncated?(absent, long:)
        !long && absent.size > Query::Align::ABSENT_NAMED
      end

      def absent_cap_note(absent, long:)
        return "" unless absent_truncated?(absent, long: long)

        "; absent_witnesses names the first #{Query::Align::ABSENT_NAMED} of #{absent.size} " \
          "(absent_counts counts them all) — pass long: true to list every one"
      end

      def single_fold_note(absent)
        return "" if absent.empty?

        "; #{absent.size} witness(es) with nothing at this ref are folded into absent_witnesses " \
          "(reason: not_attested|not_synced) — pass long: true to list every witness column"
      end

      # A range/chapter query: the query string, the ref groups in document
      # order (each carrying the same witness columns as a single-ref reply),
      # and the honest cap accounting — total refs, how many are shown, whether
      # the ceiling clipped them (nabu_define's cap style).
      def align_range_payload(result, include_restricted:, long: false)
        {
          type: "alignment_range", work: result.work, title: result.title, query: result.query,
          total_refs: result.total, shown_refs: result.groups.size, truncated: result.truncated,
          # P11-9: witnesses absent from EVERY ref are summarized here once and
          # dropped from the per-ref witness arrays (the per-ref columns stay
          # readable). reason: not_attested (live, verses absent) | not_synced.
          absent_witnesses: absent_rows(result.absent, long: long),
          absent_counts: absent_counts(result.absent),
          absent_truncated: absent_truncated?(result.absent, long: long),
          refs: result.groups.map do |group|
            { ref: group.ref,
              witnesses: group.witnesses.map { |witness| align_witness_payload(witness, include_restricted) } }
          end,
          note: "#{range_note(result)}#{absent_cap_note(result.absent, long: long)}"
        }
      end

      def range_note(result)
        base = "#{result.query}: #{result.groups.size} refs in document order, each with its witness " \
               "columns (statuses: ok, no_match, not_synced, withheld)#{absent_note(result.absent)}"
        return base unless result.truncated

        "#{base} — TRUNCATED at #{MAX_ALIGN_REFS} of #{result.total} refs; narrow the range"
      end

      # The absent-witness clause (P11-9): present only when witnesses were
      # lifted out of the per-ref columns, so the model knows to read them off
      # absent_witnesses rather than expecting them per ref.
      def absent_note(absent)
        return "" if absent.empty?

        "; #{absent.size} witness(es) absent from every ref are summarized in absent_witnesses " \
          "(reason: not_attested|not_synced) and omitted from the per-ref columns"
      end

      # One witness column. A witness whose effective license class is
      # default-excluded is WITHHELD bodily (status + license class only, no
      # urns, no text) unless include_restricted — the same never-leak stance
      # as everywhere else on this surface.
      def align_witness_payload(witness, include_restricted)
        base = { label: witness.label, document_urn: witness.document_urn,
                 title: witness.title, language: witness.language,
                 license_class: witness.license_class, source: witness.source_slug }
        # P13-5: a witness whose psalter is numbered in another system (the WEB
        # Hebrew/Masoretic numbering) flags it so the model knows its refs were
        # remapped into the work vocabulary.
        base[:numbering] = witness.numbering if witness.numbering
        return base.merge(status: "withheld", sentences: []) if withhold?(witness.license_class, include_restricted)

        base.merge(status: witness.status.to_s,
                   sentences: witness.sentences.map { |sentence| align_sentence_payload(witness, sentence) })
      end

      # Every sentence row carries the full contract fields (urn + language +
      # license_class + source) plus the refs it covers — sentence≠verse,
      # stated per row. A remapped witness (P13-5) also reports its WITNESS-
      # NATIVE ref (Hebrew "PSA 23.1" under work "PSA 22.1") when it diverges.
      def align_sentence_payload(witness, sentence)
        row = { urn: sentence.urn, language: witness.language,
                license_class: witness.license_class, source: witness.source_slug,
                text: sentence.text, refs: sentence.refs }
        row[:native_ref] = sentence.native_ref if sentence.native_ref
        row
      end

      # -- align --collate internals (P15-4) ---------------------------------------

      def collation_payload(result, orthography: false)
        {
          type: "collation", work: result.work, title: result.title, query: result.query,
          total_refs: result.total, shown_refs: result.refs.size, truncated: result.truncated,
          refs: result.refs.map { |ref_collation| collation_ref_payload(ref_collation, orthography) },
          note: "apparatus per (language, script) cell: each cell diffs its witnesses against a base " \
                "(agreements elided; op sub/del/ins/move — move = the same words in another place, " \
                "`after` the witness word they now follow; `variants` counts them). comparison " \
                "\"folded\" = words compared by their search form (case, accents, breathings, final " \
                "sigma, the nu overline ¯, punctuation) yet quoted as written; \"verbatim\" = a " \
                "case-significant transcription compared raw. orthography (on request) lists the " \
                "spelling-only differences. " \
                "asides are witnesses rendered UNDIFFED — reason cross_script (a same-language " \
                "witness exists in another script the fold cannot bridge) or sole (the only witness " \
                "of its language here). missing lists no_match/not_synced/withheld witnesses."
        }
      end

      def collation_ref_payload(ref_collation, orthography)
        {
          ref: ref_collation.ref,
          cells: ref_collation.cells.map { |cell| collation_cell_payload(cell, orthography) },
          asides: ref_collation.asides.map do |aside|
            { label: aside.label, language: aside.language, script: aside.script,
              license_class: aside.license_class, source: aside.source_slug,
              reason: aside.reason.to_s, text: aside.text }
          end,
          missing: ref_collation.missing.map { |witness| { label: witness.label, status: witness.status.to_s } }
        }
      end

      def collation_cell_payload(cell, orthography)
        base = cell.readings.find(&:is_base)
        {
          language: cell.language, script: cell.script, base: cell.base_label,
          comparison: cell.comparison.to_s, base_tokens: base.tokens,
          witnesses: cell.readings.reject(&:is_base).map do |reading|
            row = { label: reading.label, license_class: reading.license_class, source: reading.source_slug,
                    agrees: reading.edits.empty?, variants: reading.edits.size, tokens: reading.tokens,
                    edits: reading.edits.map { |edit| collation_edit_payload(edit) } }
            row[:orthography] = reading.orthography.map { |edit| collation_edit_payload(edit) } if orthography
            row
          end
        }
      end

      def collation_edit_payload(edit)
        row = { op: edit.op.to_s, base: edit.base, witness: edit.witness }
        row[:after] = edit.after if edit.op == :move
        row
      end
    end
  end
end
