# frozen_string_literal: true

require "fileutils"
require_relative "relannis_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # ReA — the Referenzkorpus Altdeutsch 1.2 (Deutsch Diachron Digital;
    # Humboldt-Universität zu Berlin, Goethe-Universität Frankfurt,
    # Friedrich-Schiller-Universität Jena; Zeige, Schnelle, Klotz,
    # Donhauser, Gippert, Lühr, 2022): the Old High German and Old Saxon
    # record from the beginning of continuous writing (c. 750) to c. 1050,
    # every text manually annotated — lemma, part of speech, inflection,
    # inflection class, a Modern German gloss per word, clause spans,
    # manuscript page/line, verse and rhyme — over 604,837 words: Tatian,
    # Otfrid, Isidor, Notker's Psalter, Boethius, Martianus Capella and
    # smaller works, the Benediktinerregel, the Murbacher Hymnen, the
    # Monsee fragments, the Physiologus, the Heliand and the Old Saxon
    # Genesis, and the smaller Old High German and Old Saxon monuments.
    # Four texts carry the Latin they render as parallel corpora (Tatian,
    # Isidor, the Benediktinerregel, the Murbacher Hymnen). The Old German
    # sibling of the held ReM (rem) and ReN (ren). Reader: RelannisParser.
    #
    # == Format choice: relANNIS
    #
    # LAUDATIO serves the corpus in three formats: relANNIS (132,717,035 B),
    # graphANNIS GraphML (161,378,674 B) and Excel (65,980,083 B, 1,944
    # .xlsx sheets in 25 folders). relANNIS is plain tab-separated tables
    # with the token extents in its node table, read line by line with no
    # new dependency; GraphML is the same graph as one XML stream per
    # corpus with the extents spelled as edges; the Excel sheets are a
    # display export (zip + SpreadsheetML per document, no corpus-level
    # metadata rows). relANNIS is the most faithful and the simplest.
    #
    # == Upstream's delivery grains (the relANNIS zip, enumerated)
    #
    # The download is a zip holding ONE member, relannis/DDD-AD_1.2-
    # relannis_1-2.zip (186,051,314 B, stored): a zip of corpora/<corpus>/
    # directories — 26 relANNIS corpora, 461 entries, 1.13 GB unpacked.
    # Per corpus:
    # - the five tables the reader reads (annis.version, corpus.annis,
    #   corpus_annotation.annis, node.annis, node_annotation.annis) → THE
    #   TEXT AND ITS ANNOTATION;
    # - text.annis (the timeline's whitespace), component.annis,
    #   rank.annis, edge_annotation.annis (coverage edges the node table's
    #   token columns already state — no dominance or pointing relations in
    #   this corpus), resolver_vis_map.annis and ExtData/ (ANNIS
    #   visualizer configuration: css, config, properties, json) → skipped
    #   by rule, counted in discovery_skips;
    # - ANNIS DOCUMENTS (2,001): the corpus's own subdivisions — chapters
    #   (Tatian, Benediktinerregel, Isidor, Otfrid), fitts (Heliand),
    #   psalms (Notker), manuscript pages (Notker's Categoriae), hymns
    #   (Murbach), and in the two "Kleinere Denkmäler" corpora one monument
    #   each. They are the DIVISIONS of the Nabu document (below), never
    #   documents of their own. One of them is empty — N_Ps_Glossen_32_99
    #   (Notker's Psalter glosses) carries no text segment at all — and is
    #   set aside by rule, recorded on its document as "skipped_divisions".
    #
    # == Document grain: upstream's TEXT (LAUDATIO's 123 documents)
    #
    # LAUDATIO's own record lists 123 documents, one per text, and the
    # corpus metadata rides at that grain: a corpus without per-document
    # metadata is ONE text (its CORPUS row carries the text's title,
    # language, dialect, date, form, topic, depository); the two
    # "Kleinere Denkmäler" corpora carry the metadata on each ANNIS
    # document, one text per document — except the two texts upstream
    # splits into numbered pieces, "AnfP_<n>" (Altniederfränkische Psalmen,
    # 24 psalms) and "FH_<n>_…_Hs<K|M>" (Freckenhorster Heberegister, 30
    # pieces from two manuscripts), each ONE text on LAUDATIO's list ("anfp",
    # "frh"). So: urn:nabu:rea:<corpus> for a corpus text
    # (urn:nabu:rea:Tatian, urn:nabu:rea:Z-Notker-Psalmen — the corpus
    # directory minus "DDD-AD-", verbatim), urn:nabu:rea:<ANNIS document>
    # for a monument (urn:nabu:rea:H_Hildebrandlied), urn:nabu:rea:<siglum>
    # for a numbered text (urn:nabu:rea:AnfP, urn:nabu:rea:FH) — all from
    # upstream names, never from the set discovered (a trimmed sample
    # mints the urns the full corpus does).
    #
    # The four Latin corpora (<corpus>_Latein) are the Latin source text of
    # their partner and ride as its translation SIBLING, urn
    # <partner urn>-lat, language lat — the house sibling mechanism
    # (config/sources/rea.yml siblings: ["-lat"]; Query::Parallel pairs
    # passages by suffix). The Latin divisions are named after the
    # partner's (B_13_lat → B_13, T_TatianLatein_(155) → T_Tat155,
    # MH_Murb.H.XIGK → MH_Murb.H.XI; LATIN_DIVISIONS), so suffixes agree.
    #
    # == Passage grain: upstream's own citable unit, per division
    #
    # A passage is one VERSE, SUBCHAPTER (Tatian/Isidor's numbered
    # sections), manuscript LINE or PAGE — the first of those (UNIT_KEYS,
    # in that order) whose spans cover at least half of the division's
    # tokens with a real value ("n/a" is upstream's no-value), else the one
    # covering most (Psalm 118's lines); a division none covers at all is
    # one passage (Benediktinerregel chapters). Verses are cited by the poem's own
    # numbers (Otfrid, Heliand, Genesis, the Hymns), lines and pages as the
    # manuscript is (Notker, Monsee, the monuments). Tokens a chosen unit
    # leaves uncovered (a chapter heading, the verse number between two
    # verses) form their own passages, labelled u1, u2 … within the
    # division. A unit value that repeats within a division is qualified
    # by its frame — a verse by its chapter (the Murbach hymn's strophe),
    # a line by its page, and by the chapter too where a page number
    # repeats (the Geistliche Ratschläge print German and Latin on the
    # same pages: …:D.S164.1, …:L.S164.1); a one-token page milestone
    # frames the lines after it. What still repeats takes "-2". Passage urn =
    # <document>:<division>.<unit> (…:Otfrid:O_Otfr.Ev.1.1.15,
    # …:Murbacher_Hymnen:MH_Murb.H.XI.2.3); a monument's tail drops the
    # division (…:MI_Muenzinschrift:2). The one deliberate coarsening:
    # TATIAN is cut at its chapters (the ANNIS documents) on both sides,
    # because the Latin Tatian carries no subchapter spans — a finer OHG
    # cut would leave every Latin passage unpaired; Sievers' subchapters
    # (and the manuscript lines and scribal hands) ride each token as
    # milestones, nothing is lost.
    #
    # == Text and annotation
    #
    # Passage text = the "text" segmentation — the word division every
    # annotation rides (the "edition" segmentation follows the printed
    # edition's word division, sometimes coarser — "Druftinciu" for
    # "Druftin ciu" — and in places incomplete) — joined by upstream's own
    # spacing rule (the edition.css of the ANNIS visualizer: no space
    # before , . : ; ? ) - -- !, none after "("). The edition rendering
    # rides as the passage annotation "edition" when it differs. Each
    # token: "form" plus its word-level spans — lemma, pos, pos_lemma,
    # inflection, inflection_class, inflection_class_lemma, gloss (the
    # Modern German meaning, upstream "translation"), lang (upstream's
    # per-word language code), rhyme — and "milestones" where a chapter,
    # subchapter, verse, line, page or scribal hand begins inside the
    # passage; the structure at the passage's first token rides as "ref".
    # Clause spans ride the house "spans" lane ({"type" => "clause",
    # "node", "ranges", "clause" => upstream's clause label}). A passage's
    # language is the majority of its words' lang codes among goh / osx /
    # gmh / lat / grc (Notker alternates Latin and German sentence by
    # sentence), else the document's.
    #
    # == Mined axes
    #
    # Language: upstream's label ("ahd." → goh, "spätahd." → goh, "as." →
    # osx, "lat." → lat; a compound label "as.lat" names the first). The
    # dialect ("alem.", "bair.", "mfrk." …), language area, form, topic,
    # literary form (Notker's psalm classes, per division), relation to the
    # Latin original and depository (the PRESENT holding library — never
    # an origin claim) ride verbatim as metadata. Date: upstream's "time"
    # century grid ("9.1" first half of the 9th century, "9-10", "11.2",
    # "M: 9.2; C: 10.2" per manuscript — the union) → the MetadataDates
    # :structured envelope.
    #
    # == Reconciliation (whole-download dry parse, 2026-11-29)
    #
    # Upstream advertises 123 documents — the LAUDATIO record's
    # corpus_documents list (123 sigla: "anfp", "frh", "hel", "n_ps" …)
    # and its document-count badge. The zip yields 20 corpus texts + 87
    # Old High German monuments + 16 Old Saxon (14 monuments, AnfP, FH) =
    # 123 documents — exact — plus the 4 Latin siblings = 127 discovered.
    # Through the adapter: 127 documents (goh 105 · osx 18 · lat 4), 43,489
    # passages (goh 27,052 · lat 8,710 · osx 7,113 · gmh 611 · grc 3;
    # 2,067 of them u-runs, 44 tails taking "-2"/"-3" where upstream
    # repeats a line number on one page), 747,697 tokens (1,268 carrying
    # a word annotation re-homed from a disagreeing word division), 0
    # parse errors; skipped by rule: 280 furniture files (6 per corpus +
    # 150 ExtData files) and 1 empty ANNIS document; 0 unrecognized. The
    # advertised 604,837 words: the corpus holds 606,688 lemma-bearing
    # words (605,663 non-punctuation POS tags) over all 26 corpora — the
    # 0.3% residue is upstream's own word count, not explained by the
    # release. Every one of the 123 texts is dated. Wall time ≈ 68 s
    # single-process, peak RSS ≈ 1 GB (Notker's Psalter, one document,
    # 166,409 tokens; its longest passage the 2,973-token unnumbered opening
    # of Psalm 118, whose lines upstream leaves "n/a").
    #
    # == License (nc)
    #
    # The LAUDATIO record: corpus_publication_license
    # https://creativecommons.org/licenses/by-nc-sa/3.0/, license
    # description "Open Source Projekt, CC-BY-NC-SA 3.0." → nc,
    # redistributable (the fixtures are real trimmed corpora).
    #
    # == fetch / sync policy
    #
    # ZipFetch (stream) of the pinned download, the sha256 checked between
    # download and any tree mutation (the EDB mold); the unpacked tree is
    # upstream's inner zip, which fetch then extracts into corpora/ (the
    # declared materialization — files a new extraction drops go to the
    # attic first). The LAUDATIO version is frozen (1.2, 2022): a new
    # version is a new URL and an owner re-pin.
    class Rea < Nabu::Adapter
      SLUG = "rea"
      URN_PREFIX = "urn:nabu:rea:"
      RECORD_URL = "https://www.laudatio-repository.org/browse/corpus/MiXVDnMB7CArCQ9CABmW/corpora"
      ZIP_URL = "https://www.laudatio-repository.org/download/format/1/53/1.2"
      # sha256 of the 132,717,035-byte relANNIS download, 2026-11-29.
      RELEASE_SHA256 = "06b926e3e5c9220bbfa34f52e2a4dd3665423d4f96884c056108aafe0666ebb8"
      INNER_ZIP = "DDD-AD_1.2-relannis_1-2.zip"
      CORPORA_DIR = "corpora"
      CORPUS_PREFIX = "DDD-AD-"
      LATIN_SUFFIX = "_Latein"
      SIBLING_TAIL = "-lat"

      # The tables RelannisParser reads; every other corpus file is
      # skipped by rule.
      READ_FILES = %w[annis.version corpus.annis corpus_annotation.annis node.annis node_annotation.annis].freeze

      # A numbered piece of a monument split upstream ("AnfP_53",
      # "FH_27_Freckenhorster_Heberegister_HsK") → its siglum.
      NUMBERED = /\A([^_]+)_\d+(?:_.+)?\z/

      # The passage units, in preference order, and the frame that
      # qualifies a value repeating within a division.
      UNIT_KEYS = %w[verse subchapter line page].freeze
      FRAMES = { "verse" => %w[chapter], "subchapter" => %w[chapter], "line" => %w[page chapter],
                 "page" => %w[chapter] }.freeze
      MIN_COVERAGE = 0.5
      NO_VALUE = "n/a"
      # Corpora cut at their divisions whatever their spans (class note:
      # the Latin Tatian has no subchapters).
      DIVISION_GRAIN = %w[Tatian].freeze

      # Structure spans: the passage "ref" and the token "milestones".
      STRUCTURE_KEYS = %w[chapter subchapter verse line line_m page writer].freeze
      # Span keys that are neither word annotation nor structure.
      OTHER_SPAN_KEYS = %w[clause document].freeze
      # Word-level span keys → token keys (any other word-level key rides
      # under its own name).
      TOKEN_KEYS = {
        "lemma" => "lemma", "pos" => "pos", "posLemma" => "pos_lemma", "inflection" => "inflection",
        "inflectionClass" => "inflection_class", "inflectionClassLemma" => "inflection_class_lemma",
        "translation" => "gloss", "lang" => "lang", "rhyme" => "rhyme"
      }.freeze

      # The Latin division name → its partner's (class note).
      LATIN_DIVISIONS = [
        [/\AT_Tatian[Ll]atein_\((\d+)\)\z/, 'T_Tat\1'], [/_lat\z/, ""], [/GK\z/, ""], [/_J\z/, ""]
      ].freeze

      # Upstream's language label (its first component) → the code.
      LANGUAGE_LABELS = { "ahd" => "goh", "spätahd" => "goh", "as" => "osx", "lat" => "lat" }.freeze
      # The word lang codes a passage's language is voted from.
      VOTING_LANGUAGES = %w[goh osx gmh lat grc].freeze

      # The ANNIS visualizer's spacing rule (ExtData/edition.css).
      NO_SPACE_BEFORE = [",", ".", ":", ";", "?", ")", "--", "-", "!"].freeze
      OPEN_PAREN = "("

      # Division names sort by their numbers, Roman numerals included
      # (Murbach hymn XXVa after XXV).
      ROMAN = { "I" => 1, "V" => 5, "X" => 10, "L" => 50, "C" => 100, "D" => 500, "M" => 1000 }.freeze

      # Upstream's century grid: "9", "9.1", "9-10", "11.2-12.1"; one or
      # more "; "-joined claims, each optionally "<witness>: "-labelled.
      GRID = /\A(\d{1,2})(?:\.([12]))?(?:-(\d{1,2})(?:\.([12]))?)?\z/

      # Upstream metadata keys renamed on the document (the rest ride
      # verbatim); "text" is the title.
      METADATA_RENAMES = { "language" => "language_label" }.freeze

      LICENSE = "CC BY-NC-SA 3.0 — the LAUDATIO record's corpus_publication_license " \
                "(https://creativecommons.org/licenses/by-nc-sa/3.0/) and license description " \
                "\"Open Source Projekt, CC-BY-NC-SA 3.0.\""

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "ReA — Referenzkorpus Altdeutsch 1.2 (Old High German and Old Saxon, Deutsch Diachron Digital)",
        license: LICENSE,
        license_class: "nc",
        upstream_url: RECORD_URL,
        parser_family: "relannis",
        credit: "Zeige, Lars Erik; Schnelle, Gohar; Klotz, Martin; Donhauser, Karin; Gippert, Jost; " \
                "Lühr, Rosemarie: Deutsch Diachron Digital — Referenzkorpus Altdeutsch, version 1.2 " \
                "(Humboldt-Universität zu Berlin, 2022), LAUDATIO repository"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "relANNIS 1.2", zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      # The inner zip's extraction (class note).
      def self.materialized_paths = [CORPORA_DIR]

      # The siglum of a numbered piece, else nil.
      def self.siglum(name) = NUMBERED.match(name)&.[](1)

      # The partner's division name for a Latin division.
      def self.latin_division(name)
        LATIN_DIVISIONS.reduce(name) { |out, (pattern, to)| out.sub(pattern, to) }
      end

      # The document language for upstream's label, or nil.
      def self.language_for(label)
        head = label.to_s.strip.split(%r{[./,;\s]}).first
        LANGUAGE_LABELS[head]
      end

      # The :structured date envelope for upstream's time grid, or nil.
      def self.date_envelope(time)
        raw = time.to_s.strip
        return nil if raw.empty?

        bounds = raw.split(";").map { |claim| grid_bounds(claim.sub(/\A\s*[^:]+:\s*/, "").strip) }
        return { "raw" => raw } if bounds.empty? || bounds.any?(&:nil?)

        { "not_before" => bounds.map(&:first).min, "not_after" => bounds.map(&:last).max, "raw" => raw }
      end

      def self.grid_bounds(claim)
        match = GRID.match(claim) or return nil

        first = century(match[1], match[2])
        last = match[3] ? century(match[3], match[4]) : first
        first[0] <= last[1] ? [first[0], last[1]] : nil
      end

      # The CoraDateLane convention: century C = (C-1)*100 .. C*100, a half
      # its 50 years.
      def self.century(number, half)
        start = (Integer(number, 10) - 1) * 100
        return [start, start + 100] if half.nil?

        start += (Integer(half, 10) - 1) * 50
        [start, start + 50]
      end

      # +pin+ overrides the release sha (tests; a future re-pin drill).
      def initialize(pin: RELEASE_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        document_refs(workdir).each(&block)
      end

      def discovery_skips(workdir)
        root = File.join(workdir, CORPORA_DIR)
        return DiscoverySkips.new unless Dir.exist?(root)

        skipped = Hash.new(0)
        notes = []
        unknown = 0
        Dir.children(root).sort.each do |name|
          dir = File.join(root, name)
          next unless File.directory?(dir)

          unless RelannisParser.corpus_dir?(dir)
            unknown += 1
            notes << "#{CORPORA_DIR}/#{name}: not a relANNIS corpus directory — unrecognized, review"
            next
          end
          files = Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).select { |rel| File.file?(File.join(dir, rel)) }
          (files - READ_FILES).each { |rel| skipped[rel.start_with?("ExtData/") ? "ExtData/" : rel] += 1 }
        end
        notes.concat(skipped.sort.map do |rel, count|
          "#{count} × #{rel}: ANNIS graph/visualizer furniture, skipped by rule"
        end)
        DiscoverySkips.new(skipped_by_rule: skipped.values.sum, unrecognized: unknown, notes: notes)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        dir = meta.fetch("corpus_dir")
        graphs = graphs_for(dir, meta.fetch("divisions"), whole: meta["role"] != "monuments")
        build_document(document_ref, graphs)
      rescue KeyError => e
        raise ParseError, "#{document_ref.id}: #{e.message}"
      end

      # Download (streamed) + verify the hard sha pin + unpack, then
      # extract the inner zip into corpora/.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir, stream: true, keep: [CORPORA_DIR],
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        atticked = extract!(workdir, fresh: !fetch.not_modified?)
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now,
                              notes: fetch_notes(fetch, workdir, atticked))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "rea fetch failed into #{workdir}: #{e.message}"
      end

      private

      # -- discovery -------------------------------------------------------

      def corpus_dirs(workdir)
        root = File.join(workdir, CORPORA_DIR)
        return [] unless Dir.exist?(root)

        dirs = Dir.children(root).sort.map { |name| File.join(root, name) }
        dirs.select { |dir| File.directory?(dir) && RelannisParser.corpus_dir?(dir) }
      end

      def corpus_key(dir) = Normalize.nfc(File.basename(dir)).delete_prefix(CORPUS_PREFIX)

      def document_refs(workdir)
        dirs = corpus_dirs(workdir)
        keys = dirs.to_h { |dir| [corpus_key(dir), dir] }
        dirs.flat_map do |dir|
          key = corpus_key(dir)
          corpus = RelannisParser.new(dir, label: "#{SLUG}: #{key}").corpus
          partner = key.delete_suffix(LATIN_SUFFIX)
          if key.end_with?(LATIN_SUFFIX) && keys.key?(partner)
            [corpus_ref(dir, "#{URN_PREFIX}#{partner}#{SIBLING_TAIL}", corpus, "latin",
                        "partner" => "#{URN_PREFIX}#{partner}")]
          elsif corpus.documents.any? { |entry| entry.metadata.key?("text") }
            monument_refs(dir, corpus)
          else
            [corpus_ref(dir, "#{URN_PREFIX}#{key}", corpus, "corpus")]
          end
        end.sort_by(&:id)
      end

      def corpus_ref(dir, urn, corpus, role, extra = {})
        Nabu::DocumentRef.new(
          source_id: SLUG, id: urn, path: File.expand_path(File.join(dir, "node.annis")),
          metadata: { "corpus_dir" => File.expand_path(dir), "role" => role,
                      "divisions" => corpus.documents.map(&:name) }.merge(extra)
        )
      end

      # One ref per monument; a numbered text's pieces under one siglum.
      def monument_refs(dir, corpus)
        corpus.documents.group_by { |entry| self.class.siglum(entry.name) || entry.name }.map do |key, entries|
          Nabu::DocumentRef.new(
            source_id: SLUG, id: "#{URN_PREFIX}#{key}", path: File.expand_path(File.join(dir, "node.annis")),
            metadata: { "corpus_dir" => File.expand_path(dir), "role" => "monuments",
                        "divisions" => entries.map(&:name),
                        "numbered" => !self.class.siglum(entries.first.name).nil? }
          )
        end
      end

      # -- parse -----------------------------------------------------------

      # The graphs of +names+ in +dir+. A monuments corpus is read once and
      # held (one slot) while its documents parse; a whole-corpus text is
      # read for itself.
      def graphs_for(dir, names, whole:)
        return RelannisParser.new(dir, label: "#{SLUG}: #{File.basename(dir)}").each_graph.to_a if whole

        unless @held&.first == dir
          graphs = RelannisParser.new(dir, label: "#{SLUG}: #{File.basename(dir)}").each_graph.to_a
          @held = [dir, graphs.to_h { |graph| [graph.entry.name, graph] }]
        end
        names.map { |name| @held.last.fetch(name) }
      end

      def build_document(ref, graphs)
        meta = ref.metadata
        role = meta.fetch("role")
        corpus = RelannisParser.new(meta.fetch("corpus_dir"), label: "#{SLUG}: #{ref.id}").corpus
        source_meta = role == "monuments" ? graphs.first.entry.metadata : corpus.metadata
        language = role == "latin" ? "lat" : document_language(ref, source_meta, corpus.metadata)
        multi = role != "monuments" || meta["numbered"]
        state = { urn: ref.id, labels: Hash.new(0), sequence: 0, skipped: [], passages: [] }
        divisions(graphs, role).each do |name, graph|
          add_division(graph, name, multi: multi, language: language, state: state, grain: grain_for(meta, graph))
        end
        raise ParseError, "#{ref.id}: no division carries a text segment" if state[:passages].empty?

        metadata = document_metadata(meta, source_meta, graphs, role)
        metadata["skipped_divisions"] = skipped_divisions(state[:skipped]) unless state[:skipped].empty?
        document = Nabu::Document.new(urn: ref.id, language: language, title: title(source_meta, meta),
                                      canonical_path: ref.path, metadata: metadata)
        state[:passages].each { |passage| document << passage }
        document
      end

      def document_language(ref, source_meta, corpus_meta)
        label = source_meta["language"] || corpus_meta["language"]
        self.class.language_for(label) or
          raise ParseError, "#{ref.id}: upstream language label #{label.inspect} names no known language"
      end

      def title(source_meta, meta)
        text = source_meta["text"]
        text = text.to_s.strip
        text.empty? ? meta.fetch("divisions").first : text
      end

      def document_metadata(meta, source_meta, graphs, role)
        out = { "corpus" => File.basename(meta.fetch("corpus_dir")), "annis_documents" => graphs.size }
        source_meta.each do |key, value|
          next if key == "text"

          out[METADATA_RENAMES.fetch(key, key)] = value
        end
        date = self.class.date_envelope(source_meta["time"])
        out["date"] = date if date
        out["parallel_of"] = meta["partner"] if role == "latin"
        own = division_metadata(graphs, source_meta)
        out["division_metadata"] = own unless own.empty?
        out
      end

      # Division metadata beyond the document's own (Notker's per-psalm
      # literary form; a numbered text's pieces when they differ).
      def division_metadata(graphs, source_meta)
        graphs.each_with_object({}) do |graph, out|
          extra = graph.entry.metadata.reject { |key, value| source_meta[key] == value }
          out[graph.entry.name] = extra unless extra.empty?
        end
      end

      # [division label, graph] in reading order.
      def divisions(graphs, role)
        named = graphs.map do |graph|
          name = graph.entry.name
          [role == "latin" ? self.class.latin_division(name) : name, graph]
        end
        named.sort_by { |name, _| natural_key(name) }
      end

      def natural_key(name)
        name.scan(/\d+|[^\d]+/).map { |part| part.match?(/\A\d+\z/) ? [0, Integer(part, 10), ""] : roman_key(part) }
      end

      # A trailing upper-case numeral (with an optional lower-case letter,
      # "XXVa") sorts by value after its prefix; anything else as text.
      def roman_key(part)
        match = /\A(.*?)([IVXLCDM]+)([a-z]?)\z/.match(part)
        return [1, 0, part] unless match && (match[1].empty? || match[1].match?(/[^A-Za-z]\z/))

        values = match[2].chars.map { |c| ROMAN.fetch(c) }
        value = values.each_with_index.sum { |v, i| values[i + 1].to_i > v ? -v : v }
        [1, 0, match[1], value, match[3]]
      end

      # The unit key a division is cut by (class note), or nil.
      def grain_for(meta, graph)
        key = corpus_key(meta.fetch("corpus_dir")).delete_suffix(LATIN_SUFFIX)
        return nil if DIVISION_GRAIN.include?(key)

        tokens = graph.segmentations.fetch("text", [])
        return nil if tokens.empty?

        shares = UNIT_KEYS.to_h { |unit| [unit, coverage(graph, tokens, unit)] }
        preferred = UNIT_KEYS.find { |unit| shares[unit] >= MIN_COVERAGE }
        return preferred if preferred

        best = shares.max_by { |unit, share| [share, -UNIT_KEYS.index(unit)] }
        best.last.positive? ? best.first : nil
      end

      def coverage(graph, tokens, unit)
        covered = Array.new(graph.timeline + 1, false)
        graph.spans.each do |span|
          next unless real?(span.annotations[unit])

          (span.left..span.right).each { |i| covered[i] = true }
        end
        tokens.count { |token| covered[token.left] }.fdiv(tokens.size)
      end

      def real?(value) = !value.nil? && value != NO_VALUE

      def skipped_divisions(names)
        names.map { |name| { "name" => name, "reason" => "no text segment (an empty ANNIS document)" } }
      end

      # -- one division ----------------------------------------------------

      def add_division(graph, name, multi:, language:, state:, grain:)
        tokens = graph.segmentations.fetch("text", [])
        return state[:skipped] << graph.entry.name if tokens.empty?

        index = SpanIndex.new(graph)
        unit_of = unit_assignment(graph, grain)
        labels = unit_labels(index, grain, unit_of)
        unlabelled = 0
        runs(tokens, unit_of).each do |span, run|
          label = span ? labels.fetch(span.node) : "u#{unlabelled += 1}"
          tail = passage_tail(name, label, multi: multi, grain: grain)
          passage = build_passage(graph, index, run, tail, name, language, state)
          state[:passages] << passage if passage
        end
      end

      # timeline position → the unit span covering it (the latest-starting
      # one where spans nest), nil for none.
      def unit_assignment(graph, grain)
        out = Array.new(graph.timeline + 1)
        return out if grain.nil?

        graph.spans.each do |span|
          next unless real?(span.annotations[grain])

          (span.left..span.right).each { |i| out[i] = span }
        end
        out
      end

      # span node → its label: the value, qualified by its frame when the
      # value repeats within the division.
      def unit_labels(index, grain, unit_of)
        return {} if grain.nil?

        spans = unit_of.compact.uniq(&:node)
        frames = FRAMES.fetch(grain)
        # The shallowest framing with the fewest repeats (what repeats even
        # then takes the "-2" disambiguator).
        candidates = (0..frames.size).map do |depth|
          spans.to_h { |span| [span.node, unit_label(index, span, grain, frames.first(depth))] }
        end
        candidates.min_by.with_index { |labels, depth| [labels.size - labels.values.uniq.size, depth] }
      end

      # The value, prefixed by its frames' values outermost first
      # ("D.S164.1": chapter D, page S164, line 1); a frame with no real
      # value at the span is left out.
      def unit_label(index, span, grain, frames)
        prefix = frames.reverse.filter_map { |frame| index.value_at(frame, span.left) }
        [*prefix, span.annotations[grain]].join(".")
      end

      # [[unit span or nil, [tokens]], …] — consecutive tokens sharing a unit.
      def runs(tokens, unit_of)
        tokens.chunk_while { |a, b| unit_of[a.left].equal?(unit_of[b.left]) }
              .map { |run| [unit_of[run.first.left], run] }
      end

      def passage_tail(division, label, multi:, grain:)
        return division if grain.nil?

        multi ? "#{division}.#{label}" : label
      end

      def build_passage(graph, index, run, tail, division, language, state)
        tail = clean_tail(tail)
        state[:labels][tail] += 1
        tail = "#{tail}-#{state[:labels][tail]}" if state[:labels][tail] > 1
        text = join(run.map(&:value))
        return nil if text.strip.empty?

        first = run.first.left
        last = run.map(&:right).max
        annotations = { "division" => division, "tokens" => run.map { |token| token_record(token, index, first) } }
        ref = index.structure_at(first)
        annotations["ref"] = ref unless ref.empty?
        edition = edition_text(graph, first, last)
        annotations["edition"] = edition if edition && edition != text
        clauses = index.clauses(run, first, last)
        annotations["spans"] = clauses unless clauses.empty?
        state[:sequence] += 1
        Nabu::Passage.new(urn: "#{state[:urn]}:#{tail}", language: passage_language(run, index, language),
                          text: text, sequence: state[:sequence], annotations: annotations)
      end

      # URN-safe: whitespace and ":" (the urn separator) become "_".
      def clean_tail(tail) = tail.gsub(/[\s:]+/, "_")

      def token_record(token, index, first)
        record = { "form" => token.value }
        index.word_annotations(token).each do |key, value|
          record[TOKEN_KEYS.fetch(key, key)] = value
        end
        milestones = token.left == first ? {} : index.milestones_at(token.left)
        record["milestones"] = milestones unless milestones.empty?
        record
      end

      def edition_text(graph, first, last)
        segments = graph.segmentations.fetch("edition", []).select { |seg| seg.left.between?(first, last) }
        segments.empty? ? nil : join(segments.map(&:value))
      end

      def join(values)
        values.each_with_index.with_object(+"") do |(value, i), out|
          out << " " if i.positive? && !NO_SPACE_BEFORE.include?(value) && values[i - 1] != OPEN_PAREN
          out << value
        end
      end

      def passage_language(run, index, fallback)
        votes = run.filter_map { |token| index.word_annotations(token)["lang"] }
                   .select { |code| VOTING_LANGUAGES.include?(code) }.tally
        return fallback if votes.empty?

        top = votes.values.max
        winners = votes.select { |_, count| count == top }.keys
        winners.size == 1 ? winners.first : fallback
      end

      # -- fetch -----------------------------------------------------------

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "rea: downloaded artifact misses the release sha256 pin (expected #{@pin}, got " \
              "#{fetch.sha}) — the LAUDATIO 1.2 release is frozen, so this is corruption or an " \
              "unannounced re-release; verify #{RECORD_URL} and re-pin RELEASE_SHA256 only after " \
              "reading the record"
      end

      # Extract the inner zip into corpora/ (staged, then swapped in; files
      # the new extraction lacks go to the attic first). Returns the
      # atticked relative paths. Skipped when the download was not
      # modified and corpora/ is already there.
      def extract!(workdir, fresh:)
        live = File.join(workdir, CORPORA_DIR)
        return [] if !fresh && Dir.exist?(live)

        inner = File.join(workdir, INNER_ZIP)
        raise Nabu::FetchError, "rea: #{INNER_ZIP} missing after unpack" unless File.file?(inner)

        staging = File.join(workdir, ".rea-extract")
        FileUtils.rm_rf(staging)
        Nabu::Shell.run("unzip", "-q", "-o", inner, "-d", staging)
        fresh_tree = File.join(staging, CORPORA_DIR)
        raise Nabu::FetchError, "rea: #{INNER_ZIP} holds no #{CORPORA_DIR}/ tree" unless Dir.exist?(fresh_tree)

        atticked = attic_vanished!(workdir, live, fresh_tree)
        FileUtils.rm_rf(live)
        FileUtils.mv(fresh_tree, live)
        atticked
      ensure
        FileUtils.rm_rf(staging) if staging
      end

      def attic_vanished!(workdir, live, fresh_tree)
        return [] unless Dir.exist?(live)

        files = ->(root) { Dir.glob("**/*", base: root).select { |rel| File.file?(File.join(root, rel)) } }
        (files.call(live) - files.call(fresh_tree)).map do |rel|
          destination = File.join(workdir, ATTIC_DIRNAME, CORPORA_DIR, rel)
          unless File.exist?(destination)
            FileUtils.mkdir_p(File.dirname(destination))
            FileUtils.cp(File.join(live, rel), destination)
          end
          File.join(CORPORA_DIR, rel)
        end
      end

      def fetch_notes(fetch, workdir, atticked)
        base = fetch.not_modified? ? "not modified (304)" : "LAUDATIO relANNIS 1.2 sha pin verified"
        corpora = corpus_dirs(workdir).size
        [base, "#{corpora} relANNIS corpora", attic_notes(atticked)].compact.join("; ")
      end

      # Lookups over one division's spans, by timeline position.
      class SpanIndex
        def initialize(graph)
          @word = Hash.new { |h, k| h[k] = {} }
          @starts = Hash.new { |h, k| h[k] = {} }
          @structure = []
          @clauses = []
          graph.spans.each { |span| file(span) }
          rehome_words(graph.segmentations.fetch("text", []))
        end

        # The word-level annotations of +token+ (spans of exactly its extent).
        def word_annotations(token) = @word[[token.left, token.right]]

        # Structure values beginning at +position+.
        def milestones_at(position) = @starts[position]

        # Structure values covering +position+ (real values only).
        def structure_at(position)
          @structure.each_with_object({}) do |span, out|
            next unless position.between?(span.left, span.right)

            span.annotations.each do |key, value|
              out[key] = value if STRUCTURE_KEYS.include?(key) && value != NO_VALUE
            end
          end
        end

        # The real value of +key+ at +position+: the innermost span covering
        # it, else the latest ONE-TOKEN span before it (upstream marks some
        # pages as one-token milestones — Notker's Psalm 118), or nil.
        def value_at(key, position)
          before = @structure.select do |candidate|
            candidate.left <= position && ![nil, NO_VALUE].include?(candidate.annotations[key])
          end
          span = before.reverse.find { |candidate| position <= candidate.right } ||
                 before.reverse.find { |candidate| candidate.left == candidate.right }
          span&.annotations&.[](key)
        end

        # The clause spans meeting a passage's tokens, as passage-relative
        # token ranges (the house "spans" lane).
        def clauses(run, first, last)
          @clauses.filter_map do |span|
            next if span.right < first || span.left > last

            inside = run.each_index.select { |i| run[i].left.between?(span.left, span.right) }
            next if inside.empty?

            record = { "type" => "clause", "node" => span.node, "ranges" => [[inside.first, inside.last]],
                       "clause" => span.annotations["clause"] }
            record["partial"] = true if span.left < first || span.right > last
            record
          end
        end

        private

        def file(span)
          keys = span.annotations.keys
          return if keys.empty?

          @clauses << span if keys.include?("clause")
          if keys.intersect?(STRUCTURE_KEYS)
            @structure << span
            span.annotations.each do |key, value|
              @starts[span.left][key] = value if STRUCTURE_KEYS.include?(key) && value != NO_VALUE
            end
          end
          word = span.annotations.reject { |key, _| STRUCTURE_KEYS.include?(key) || OTHER_SPAN_KEYS.include?(key) }
          @word[[span.left, span.right]].merge!(word) unless word.empty?
        end

        # A word annotation whose extent is no text token's (0.03% of the
        # corpus: the word divisions disagree — "min" over two text
        # tokens) rides the first token it covers, with "extent_tokens"
        # counting the tokens it spans; never dropped.
        def rehome_words(tokens)
          extents = tokens.to_h { |token| [[token.left, token.right], true] }
          (@word.keys - extents.keys).each do |left, right|
            covered = tokens.select { |token| token.left.between?(left, right) }
            next if covered.empty?

            annotations = @word.delete([left, right])
            home = @word[[covered.first.left, covered.first.right]]
            annotations.each { |key, value| home[key] ||= value }
            home["extent_tokens"] = covered.size
          end
        end
      end
      private_constant :SpanIndex
    end
  end
end
