# frozen_string_literal: true

require "json"
require_relative "content_hash"
require_relative "language_dossier_loader"
require_relative "../language_shelf"
require_relative "run_findings"

module Nabu
  module Store
    # Persists dictionary adapter output (P11-4) — the DICTIONARY-shaped
    # sibling of Store::Loader, sharing its idempotency / revision /
    # withdrawal semantics and its LoadReport shape, with entries where the
    # passage loader has documents+passages:
    #
    # - Dictionaries upsert on slug (metadata refresh only — a dictionary row
    #   is identity, not content). Entries upsert on (dictionary, entry_id):
    #   new → insert at revision 1 + provenance "loaded"; same content sha →
    #   skipped (no writes); different sha → fields updated, revision += 1,
    #   citations replaced wholesale (they are content, part of the sha),
    #   provenance "revised" + durable ledger revision.
    # - Full loads assert batch completeness: entries of this source's
    #   dictionaries absent from the batch are withdrawn, never deleted;
    #   withdrawn entries that reappear are restored.
    # - One transaction per dictionary FILE (a quarantined file never rolls
    #   back its siblings); Nabu::ParseError quarantines the file and the
    #   batch continues.
    # - LoadReport counts are ENTRY-grained (added/updated/skipped/withdrawn)
    #   except errored, which counts quarantined FILES — a dictionary "run"
    #   honestly reports how many entries moved.
    #
    # Retention granularity is the FILE: an upstream-deleted letter file is
    # atticked by GitFetch and rediscovered by discover_with_attic, so its
    # entries simply keep loading — there is no entry-level retired flag
    # (nothing upstream can delete a single entry without revising a file we
    # keep either way).
    class DictionaryLoader
      TOOL = "nabu-dictionary-loader"

      # P123-1: crossref resolution looks targets up in IN-lists of this
      # many folded keys (a bounded statement whatever the shelf size).
      RESOLVE_SLICE = 2_000

      # +language_shelf_dir+ (P19-1; P71-2 resolved by the caller) roots the
      # language-notes accretion redirect:
      # notes a batch or adapter carries land as dossier SECTIONS under
      # the local-language shelf via Nabu::LanguageShelf (the
      # local shelf's sanctioned write gateway). nil (callers that cannot
      # name the corpus root — bare loader tests) accretes nothing, honestly.
      # +parse_breaker+ / +accept_parse_withdrawals+: the passage Loader's
      # parse breaker at ENTRY grain (see #sweep_withdrawn) — same limits,
      # same override (the sync path passes its --force).
      def initialize(db:, source:, ledger: nil, language_shelf_dir: nil, profile: nil,
                     parse_breaker: Loader::PARSE_BREAKER, accept_parse_withdrawals: false)
        @parse_breaker = parse_breaker
        @accept_parse_withdrawals = accept_parse_withdrawals
        @db = db
        @source = source
        @ledger = ledger
        @language_shelf_dir = language_shelf_dir
        @profile = profile # Nabu::RebuildProfile or nil (P36-0; nil on sync)
      end

      # Load an enumerable of Nabu::DictionaryDocument values.
      def load(documents, full: true, on_document: nil)
        run(full: full, on_document: on_document) do |process, _quarantine|
          documents.each { |document| process.call(document) }
        end
      end

      # discover → parse → load straight off a dictionary adapter, attic
      # included (retained letter files rediscover; live wins on duplicates).
      def load_from(adapter, workdir:, full: true, on_document: nil)
        report = run(full: full, on_document: on_document) do |process, quarantine|
          adapter.discover_with_attic(workdir, on_superseded: method(:journal_superseded)).each do |ref|
            document =
              begin
                time_parse { adapter.parse(ref) }
              rescue Nabu::ParseError => e
                quarantine.call(ref, e)
                next
              end
            process.call(document)
          end
        end
        accrete_adapter_language_notes(adapter)
        report
      end

      private

      # P36-0 stage timers, no-op without a profile (sync path untouched); under
      # `nabu rebuild` they fold parse / insert wall time into this source's
      # component buckets. Per dictionary FILE, not per entry.
      def time_parse(&) = @profile ? @profile.measure(scope: @source.slug, stage: :parse, &) : yield

      def time_insert(&) = @profile ? @profile.measure(scope: @source.slug, stage: :insert, &) : yield

      def run(full:, on_document: nil)
        counts = Hash.new(0)
        seen = Set.new
        processed = 0
        tick = lambda do
          processed += 1
          on_document&.call(processed, counts[:errored])
        end
        process = lambda do |document|
          load_document(document, counts, seen)
          tick.call
        end
        @quarantines = []
        @superseded_journal = nil
        # The names behind the counts (LoadReport#findings), bounded per kind.
        @findings = RunFindings::Collector.new
        quarantine = lambda do |ref, error|
          counts[:errored] += 1
          @findings.add("quarantined", ref.id, error.message)
          @quarantines << journal(event: "quarantined", params: { "ref_id" => ref.id, "error" => error.message })
          tick.call
        end
        yield(process, quarantine)
        sweep_withdrawn(seen, counts) if full
        resolve_crossrefs
        LoadReport.new(
          added: counts[:added], updated: counts[:updated], skipped: counts[:skipped],
          withdrawn: counts[:withdrawn], errored: counts[:errored],
          parse_withdrawn: counts[:parse_withdrawn], parse_held: counts[:parse_held],
          findings: @findings.list
        )
      end

      # One transaction per dictionary file; every entry of a file that lands
      # shields its row from the withdrawal sweep. A file that fails to
      # persist rolls back as ONE unit and shields nothing: a fresh full
      # rebuild would hold none of its entries (the write fails the same
      # way), so the entries reached before the failing one must not stay
      # served either — the full load's sweep withdraws them (incremental ≡
      # full), and the next clean load restores them. Its fates count the
      # same way: they tally per file and join the run's counts only once
      # the transaction commits, so a rolled-back file contributes nothing
      # to added/updated/skipped — the report says what actually landed.
      def load_document(document, counts, seen)
        reached = []
        fates = Hash.new(0)
        time_insert do
          @db.transaction do
            dictionary = upsert_dictionary(document)
            census = Hash.new(0)
            document.each do |entry|
              key = [document.slug, entry.entry_id]
              reached << key unless seen.include?(key)
              seen.add(key)
              fates[upsert_entry(dictionary, document, entry)] += 1
              entry.reflexes.each { |reflex| census[[reflex.lang_code, reflex.lang_name]] += 1 if reflex.lang_name }
            end
            replace_name_census(dictionary, census)
          end
        end
        fates.each { |fate, count| counts[fate] += count }
        accrete_document_language_notes(document)
      rescue Sequel::ConstraintViolation => e
        # Constraint-shaped failures only (the passage Loader's rule): a
        # file whose content SQLite refuses rolls back and quarantines; a
        # busy timeout, full disk or I/O error is the environment's and
        # aborts the load instead of being laundered into a quarantine.
        counts[:errored] += 1
        reached.each { |key| seen.delete(key) }
        @findings&.add("quarantined", document.canonical_path, e.message)
        @quarantines << journal(event: "quarantined",
                                params: { "path" => document.canonical_path, "error" => e.message })
      end

      # P18-5, redirected by P19-1: the language layer's programmatic write
      # path — notes a batch carries (IE-CoR's languages.csv metadata) land
      # as SECTIONS in the canonical/local-language dossiers through
      # Nabu::LanguageShelf, the local shelf's sanctioned write gateway (the
      # ledger language_notes home retired with the canonical-memory
      # migration). The P18-4 contract survives verbatim: a section is
      # written ONLY when its body differs (re-syncs and rebuild replays are
      # byte-level no-ops), each note supersedes only its OWN kind's section,
      # and per-record provenance rides the section header ("iecor"). The
      # changed dossiers refresh their derived catalog rows immediately, so
      # `nabu language` sees the accretion without waiting for the next
      # local-language re-scan. Guarded: no shelf dir accretes nothing,
      # silently and honestly.
      def accrete_document_language_notes(document)
        notes = document.language_notes
        return if notes.empty? || @language_shelf_dir.nil?

        source = notes.first.source
        accrete_dossier_sections(notes: notes, source: source)
      end

      # P18-6, same redirect: the language-notes rider — an adapter that
      # declares .language_notes ([lang_code, kind, body] rows; LIV/EDL
      # stage witnesses) accretes them with its own manifest id as the
      # per-record provenance.
      def accrete_adapter_language_notes(adapter)
        return if @language_shelf_dir.nil? || !adapter.class.respond_to?(:language_notes)

        accrete_dossier_sections(notes: adapter.class.language_notes, source: adapter.manifest.id)
      end

      def accrete_dossier_sections(notes:, source:)
        shelf = Nabu::LanguageShelf.new(dir: @language_shelf_dir)
        shelf.accrete!(notes: notes, source: source).each_value do |dossier|
          LanguageDossierLoader.replace_for_code!(@db, dossier)
        end
      end

      # P18-4: the derived language-name census (migration 011) — what the
      # batch's descendants nodes CALL each lang_code, counted raw ("Cyrillic
      # script" wrapper noise included; Nabu::Languages filters at read).
      # Replaced wholesale per dictionary like reflexes, inside the file
      # transaction — but ONLY when this batch carries names at all: a
      # reflex-less shelf (the TEI lexica) or a pre-P18-4 parse writes
      # nothing and leaves any existing census alone. Every reflex-bearing
      # dictionary today is a single-file kaikki extract, so file == full
      # census; a future multi-file reflex dictionary would need per-file
      # keying (noted, not built).
      def replace_name_census(dictionary, census)
        return if census.empty?

        LanguageName.where(dictionary_id: dictionary.id).delete
        census.each do |(lang_code, name), occurrences|
          LanguageName.create(dictionary_id: dictionary.id, lang_code: lang_code,
                              name: name, occurrences: occurrences)
        end
      end

      # Identity + metadata refresh, no revision bookkeeping: the dictionary
      # row is a namespace, its content lives in the entries.
      def upsert_dictionary(document)
        row = Dictionary.first(slug: document.slug)
        attrs = { source_id: @source.id, title: document.title, language: document.language }
        return Dictionary.create(slug: document.slug, **attrs) if row.nil?

        row.update(attrs)
        row
      end

      def upsert_entry(dictionary, document, entry)
        sha = ContentHash.dictionary_entry(entry)
        row = DictionaryEntry.first(dictionary_id: dictionary.id, entry_id: entry.entry_id)
        return insert_entry(dictionary, document, entry, sha) if row.nil?

        if row.content_sha256 == sha
          return :skipped unless row.withdrawn

          restore(row)
        else
          revise_entry(row, entry, sha)
        end
        :updated
      end

      def insert_entry(dictionary, document, entry, sha)
        row = DictionaryEntry.create(
          dictionary_id: dictionary.id, urn: entry_urn(document.slug, entry),
          entry_id: entry.entry_id, key_raw: entry.key_raw,
          headword: entry.headword, headword_folded: entry.headword_folded,
          gloss: entry.gloss, body: entry.body,
          content_sha256: sha, revision: 1, withdrawn: false, **annotation_attrs(entry)
        )
        insert_citations(row, entry)
        insert_senses(row, entry)
        insert_reflexes(row, entry)
        insert_crossrefs(row, entry)
        journal(event: "loaded", dictionary_entry_id: row.id)
        :added
      end

      def revise_entry(row, entry, sha)
        old_sha = row.content_sha256
        was_withdrawn = row.withdrawn
        row.update(
          key_raw: entry.key_raw, headword: entry.headword,
          headword_folded: entry.headword_folded, gloss: entry.gloss, body: entry.body,
          content_sha256: sha, revision: row.revision + 1, withdrawn: false, **annotation_attrs(entry)
        )
        DictionaryCitation.where(dictionary_entry_id: row.id).delete
        insert_citations(row, entry)
        @db[:dictionary_senses].where(dictionary_entry_id: row.id).delete if senses_table?
        insert_senses(row, entry)
        DictionaryReflex.where(dictionary_entry_id: row.id).delete
        insert_reflexes(row, entry)
        DictionaryCrossref.where(dictionary_entry_id: row.id).delete if crossrefs_table?
        insert_crossrefs(row, entry)
        journal(event: "revised", dictionary_entry_id: row.id,
                params: { "old_sha" => old_sha, "new_sha" => sha })
        durable(event: "revised", urn: row.urn, old_sha: old_sha, new_sha: sha)
        return unless was_withdrawn

        journal(event: "restored", dictionary_entry_id: row.id)
        durable(event: "restored", urn: row.urn, new_sha: sha)
      end

      def insert_citations(row, entry)
        entry.citations.each_with_index do |citation, seq|
          DictionaryCitation.create(
            dictionary_entry_id: row.id, seq: seq,
            urn_raw: citation.urn_raw, cts_work: citation.cts_work,
            citation: citation.citation, label: citation.label,
            **(senses_table? ? { sense_seq: citation.sense } : {})
          )
        end
      end

      # The entry's numbered senses persist like its citations — content of
      # the entry, replaced wholesale on revision (migration 071).
      def insert_senses(row, entry)
        return if entry.senses.empty? || !senses_table?

        @db[:dictionary_senses].multi_insert(entry.senses.each_with_index.map do |sense, seq|
          { dictionary_entry_id: row.id, seq: seq, label: sense.label, path: sense.path,
            level: sense.level, gloss: sense.gloss }
        end)
      end

      # P14-1: reflexes persist like citations — content of the entry,
      # replaced wholesale on revision, resolved only at query time.
      def insert_reflexes(row, entry)
        entry.reflexes.each_with_index do |reflex, seq|
          DictionaryReflex.create(
            dictionary_entry_id: row.id, seq: seq,
            lang_code: reflex.lang_code, language: reflex.language,
            word: reflex.word, roman: reflex.roman,
            word_folded: reflex.word_folded, roman_folded: reflex.roman_folded,
            borrowed: reflex.borrowed, uncertain: reflex.uncertain,
            relation: reflex.relation, attested: reflex.attested, attested_year: reflex.attested_year
          )
        end
      end

      # P123-1: entry→entry pointers persist like citations — content of
      # the entry, replaced wholesale on revision. to_entry_id is minted
      # by the resolution pass below, never here (the target may load
      # later in the same batch — another letter file).
      def insert_crossrefs(row, entry)
        return if entry.crossrefs.empty? || !crossrefs_table?

        entry.crossrefs.each_with_index do |crossref, seq|
          DictionaryCrossref.create(
            dictionary_entry_id: row.id, seq: seq, kind: crossref.kind,
            label: crossref.label, target: crossref.target,
            target_folded: crossref.target_folded, target_id: crossref.target_id,
            to_dictionary: crossref.to_dictionary
          )
        end
      end

      # The resolution pass (P123-1), after every load of this source:
      # each crossref of the source's dictionaries points at the ONE live
      # entry of its target dictionary — its own, or the one to_dictionary
      # names (P124-3) — whose headword_folded equals its target_folded,
      # or, for an id-keyed pointer (P124-3, target_id set), whose entry_id
      # equals its target_id; self excluded. Zero or several candidates (an
      # unheld headword, id or dictionary; an ambiguous homograph) leave
      # to_entry_id NULL, and the pointer renders verbatim. Re-run
      # wholesale so a withdrawal or a newly loaded target is always
      # reflected. A cross-dictionary target is re-resolved when the
      # POINTING source loads (the held case, OSHB -> BDB, is one source).
      def resolve_crossrefs
        return unless crossrefs_table?

        Dictionary.where(source_id: @source.id).select_map(:id).each do |dictionary_id|
          @db.transaction { resolve_dictionary_crossrefs(dictionary_id) }
        end
      end

      def resolve_dictionary_crossrefs(dictionary_id)
        entry_ids = DictionaryEntry.where(dictionary_id: dictionary_id).select(:id)
        rows = DictionaryCrossref.where(dictionary_entry_id: entry_ids)
                                 .select_map(%i[id dictionary_entry_id target_folded target_id to_dictionary
                                                to_entry_id])
        rows.group_by { |row| row[4] }.each do |slug, group|
          target_dictionary = slug.nil? ? dictionary_id : Dictionary.where(slug: slug).get(:id)
          resolve_crossref_group(target_dictionary, group)
        end
      end

      # One target dictionary's pointers (nil: the dictionary is not held —
      # every pointer stays unresolved).
      def resolve_crossref_group(dictionary_id, rows)
        by_fold = crossref_candidates(dictionary_id, :headword_folded, rows.filter_map do |row|
          row[2] unless row[3]
        end.uniq)
        by_id = crossref_candidates(dictionary_id, :entry_id, rows.filter_map { |row| row[3] }.uniq)
        rows.each do |id, from_id, folded, target_id, _slug, current|
          matches = (target_id ? by_id.fetch(target_id, []) : by_fold.fetch(folded, [])) - [from_id]
          resolved = matches.size == 1 ? matches.first : nil
          DictionaryCrossref.where(id: id).update(to_entry_id: resolved) unless resolved == current
        end
      end

      # key value (folded headword, or upstream entry_id) => [live entry
      # ids] within one dictionary; {} for an unheld one.
      def crossref_candidates(dictionary_id, column, keys)
        return {} if dictionary_id.nil?

        keys.each_slice(RESOLVE_SLICE).with_object({}) do |slice, out|
          DictionaryEntry.where(dictionary_id: dictionary_id, withdrawn: false, column => slice)
                         .select_map([column, :id])
                         .each { |key, id| (out[key] ||= []) << id }
        end
      end

      # The entry's annotations as canonical JSON (the passage
      # annotations_json encoding), NULL when it carries none — the common
      # case, and the entry facet builder's IS NOT NULL probe. Part of the
      # entry's content sha, so the column only ever moves with a revision.
      # A catalog predating migration 046 has no column: nothing written.
      def annotation_attrs(entry)
        return {} unless annotations_column?

        { annotations_json: entry.annotations.empty? ? nil : ContentHash.canonical_json(entry.annotations) }
      end

      def annotations_column?
        if @annotations_column.nil?
          @annotations_column = @db.schema(:dictionary_entries).any? { |name, _| name == :annotations_json }
        end
        @annotations_column
      end

      # A catalog predating migration 039 has no crossref table — the
      # loader writes none (the pre-migration degradation every shelf
      # table honors).
      def crossrefs_table?
        @crossrefs_table = @db.table_exists?(:dictionary_crossrefs) if @crossrefs_table.nil?
        @crossrefs_table
      end

      def senses_table?
        @senses_table = @db.table_exists?(:dictionary_senses) if @senses_table.nil?
        @senses_table
      end

      def restore(row)
        row.update(withdrawn: false)
        journal(event: "restored", dictionary_entry_id: row.id)
        durable(event: "restored", urn: row.urn, new_sha: row.content_sha256)
      end

      # Full loads assert completeness across this SOURCE's dictionaries.
      #
      # The entry-grain parse breaker (the passage Loader's ParseBreaker,
      # same limits): when any file of this pass failed (a ParseError
      # quarantine or a rolled-back constraint violation), the held entries
      # the sweep would withdraw are attributed to that failure — an entry
      # records no file, so the loader cannot tell a failed file's entries
      # from ones upstream dropped elsewhere, and in a failing pass it
      # deliberately treats them all as parse-caused (the conservative
      # side). Above the limit — min(cap, max(floor, share × held live
      # entries)) — NONE is withdrawn: every row stays served, the report
      # carries the kept count (parse_held: the rebuild leaves the source
      # unstamped, the sync prints the loud line) and each quarantine's
      # provenance records "kept". At or below it, or with the operator's
      # acceptance (sync --force), they are withdrawn and counted as
      # parse_withdrawn. A pass with no failed file is the plain
      # upstream-gone sweep, outside the breaker. A fresh full rebuild holds
      # no entries, so the breaker is inert there by construction.
      def sweep_withdrawn(seen, counts)
        @db.transaction do
          dictionaries = Dictionary.where(source_id: @source.id).to_h { |row| [row.id, row.slug] }
          live = DictionaryEntry.where(dictionary_id: dictionaries.keys, withdrawn: false)
          # Key columns only: a big shelf's bodies never ride the sweep.
          absent = live.select_map(%i[id dictionary_id entry_id urn content_sha256]).reject do |_, dict_id, entry_id|
            seen.include?([dictionaries.fetch(dict_id), entry_id])
          end
          next if absent.empty?
          next hold_parse_failures(absent.size, counts) if parse_breaker_trips?(absent.size, held: live.count)

          parse_caused = !@quarantines.empty?
          absent.each do |id, _, _, urn, sha|
            DictionaryEntry.where(id: id).update(withdrawn: true)
            journal(event: "withdrawn", dictionary_entry_id: id)
            @findings&.add("withdrawn", urn, parse_caused ? "absent after a quarantined file" : "upstream-gone")
            durable(event: "withdrawn", urn: urn, old_sha: sha)
            counts[:withdrawn] += 1
            counts[:parse_withdrawn] += 1 if parse_caused
          end
          annotate_quarantines("withdrawn" => true) if parse_caused
        end
      end

      def parse_breaker_trips?(failing, held:)
        !@quarantines.empty? && !@accept_parse_withdrawals && @parse_breaker.trips?(failing, held: held)
      end

      def hold_parse_failures(count, counts)
        counts[:parse_held] += count
        annotate_quarantines("kept" => "parse-breaker")
      end

      def annotate_quarantines(fate)
        @quarantines.each do |provenance|
          provenance.update(params_json: JSON.generate(JSON.parse(provenance.params_json).merge(fate)))
        end
      end

      # An attic duplicate of a live letter file: journal once, stay silent
      # in steady state (the passage loader's stance). These rows carry no
      # document, passage or entry id, so no index serves a per-twin probe:
      # on a catalogue of millions of provenance rows each probe was a full
      # scan, and a re-pinned dictionary has a twin for every letter file.
      # The journal is read ONCE per load instead, at the first twin only (a
      # load without twins reads nothing), and every twin is answered from it.
      def journal_superseded(ref)
        params = { "ref_id" => ref.id, "attic_path" => ref.path }
        return unless superseded_journal.add?(JSON.generate(params))

        journal(event: "superseded", params: params)
      end

      def superseded_journal
        @superseded_journal ||= Provenance.where(event: "superseded", tool: TOOL)
                                          .exclude(params_json: nil)
                                          .select_map(:params_json).to_set
      end

      def entry_urn(slug, entry)
        "urn:nabu:dict:#{slug}:#{entry.entry_id}"
      end

      def journal(event:, dictionary_entry_id: nil, params: nil)
        Provenance.create(
          event: event, dictionary_entry_id: dictionary_entry_id,
          tool: TOOL, tool_version: Nabu::VERSION,
          params_json: params && JSON.generate(params),
          at: Time.now
        )
      end

      def durable(event:, urn:, old_sha: nil, new_sha: nil)
        return unless @ledger

        Revision.create(urn: urn, event: event, old_sha: old_sha, new_sha: new_sha, at: Time.now)
      end
    end
  end
end
