# frozen_string_literal: true

require_relative "freem_tsv_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # FreEM LPM — "Linguistically annotated corpora of modern French
    # (16-18th c.)" with lemma, POS and morphology (Simon Gabay, Thibault
    # Clérice, Matthias Gille Levenson, Jean-Baptiste Camps, Jean-Baptiste
    # Tanguy; github.com/FreEM-corpora/FreEMlpm, Zenodo 10.5281/zenodo.6481300;
    # successor of e-ditiones/LEM17). FreemTsvParser reads the files.
    #
    # == Delivery grains (the repository tree at master, censused 2026-12-24)
    #
    # Every data file is a Git LFS object; the clone holds ~130-byte
    # pointers and the fetch materializes only the taken ones.
    #
    # - Data/presto_max/presto_max_v7.1.txt (112,752,576 B) — "all the
    #   modern (16th-18th c.) texts of the Presto project, with lemmas
    #   heavily corrected": TAKEN. One stream; a text opens at a marker row
    #   (`<year>_<Author>_<Work>.tsv  xxx  XXX`), a sentence is a blank-line
    #   block. Census of the whole file (streamed 2026-12-24): 34 marker rows,
    #   4,714,485 token rows, 141,416 blank lines. One text has no marker: a
    #   bare header row at byte 74,396,559 opens the Encyclopédie (title page
    #   "ENCYCLOPÉDIE, ou DICTIONNAIRE RAISONNÉ DES SCIENCES …") inside what
    #   the markers would give to 1797_Perouse_Voyage — a header row that
    #   follows no marker opens a document of its own ("untitled-1"), so the
    #   file yields 35 documents. 1578_Lery_Bresil is upstream's own stub:
    #   its title sentence and three words (19 tokens), then Montaigne's
    #   marker — kept as delivered. Tags: POS automatic (README), lemmas
    #   corrected → the passages declare lemma_tier silver.
    # - Data/cornMol/cornmol_gold_v2.tsv — "CornMol is a gold corpus": TAKEN.
    #   41 plays by P. and T. Corneille, Molière, Scarron, Rotrou and
    #   d'Ouville, each sampled in three excerpts opened by a marker row
    #   (`CORNEILLEP_SUIVANTE_TRAIN  …`, then _DEV, _TEST; 123 markers);
    #   one DOCUMENT per play, its excerpts in train, dev, test order (the
    #   passage urn names the excerpt: …:corneillep_suivante:train.1). Gold.
    # - Data/presto_gold/presto_gold_v2.tsv — Presto's TreeTagger training
    #   set "converted to CATTEX and lightly corrected": TAKEN, one document
    #   (the excerpts carry no boundaries). Gold.
    # - Data/setaf/*_gold.tsv — eight 16th-century pamphlets (SETAF), gold:
    #   TAKEN, one document each.
    # - Data/Gallicorpora/gallicorpora-<century>-<Gallica ark>.tsv — 18
    #   Gallica prints of the 15th–18th centuries: TAKEN, one document each.
    #   Upstream states no correction status → silver.
    # - The earlier versions beside each taken file (presto_max.tsv … _v7.txt,
    #   cornMol_gold.tsv, presto_gold.tsv): SUPERSEDED, skipped by rule
    #   (their pointers stay in the clone; their payloads are never fetched).
    # - Data/frantext_oa/*.tab (32) — Frantext open data, automatic tags,
    #   19th–20th c.: SKIPPED by rule (and outside the sparse cone).
    # - Data_outOfDomain/**/*.tsv (200) — the lemmatizer's out-of-domain
    #   test sets, 16th–20th c., normalised and original twins: SKIPPED by
    #   rule (pointers only).
    # - Authority_list/, Models/, scripts/, images/ — lexica, trained
    #   models, tooling: no text grain, outside the cone.
    #
    # Reconciliation: upstream advertises no document or token total (the
    # project site gives only "7.26M" lemmatised tokens across all FreEM
    # corpora). Taken: 35 + 41 + 1 + 8 + 18 = 103 documents.
    #
    # == Overlaps with held sources (handled by rule)
    #
    # - theatre-classique: CornMol's text IS Théâtre Classique's normalised
    #   text (CORNEILLEP_SUIVANTE "Ami, j'ai beau rêver, toute ma rêverie" =
    #   urn:nabu:theatre-classique:corneillep_suivante:1.1.2); all 41 play
    #   ids are held there under the lowercased id. A CornMol document is an
    #   ALIGNMENT WITNESS — sampled excerpts carrying the gold lemma layer,
    #   never a second copy of the play: its metadata names the held play
    #   ("witness_of"), whose card carries the print date and place.
    # - pleias-french-books: machine-read (OCR) copies of a few presto_max
    #   texts (e.g. Gargantua) are held there; presto_max is a different,
    #   edited text with lemmas. Both stay, as two editions of one work — the
    #   same rule as every other edition pair; no dedupe.
    #
    # == Axes
    #
    # - Language: fra, except a document dated wholly before 1500 (the six
    #   15th-century Gallica prints) — frm, Middle French (the DMF's and
    #   LGeRM's 1500 seam). French documents stage by date (fr:cls,
    #   1600–1789) through the registry's band inference.
    # - Dates (all from upstream's own file names and subcorpus labels):
    #   presto_max — the year the file name gives (Presto's year of the
    #   edition transcribed), class edition; the unmarked Encyclopédie text
    #   carries none. Gallicorpora — the century of the file name, class
    #   edition (the Gallica print). CornMol — "CORNMOL (17th c.)" (FreEM's
    #   label), class composition; setaf — "SETAF (16th c.)", class edition;
    #   presto_gold — the Presto window 1500–1799, no class. Declared coarse.
    # - Places: none at document grain (no imprint field). The presto_max
    #   named-entity columns (persons, places, organizations … with Wikidata
    #   ids) ride every passage as "entities" records.
    # - Kinds: the "collection" facet (the subcorpus); config/kind_map.yml.
    #
    # == License
    #
    # README "Licences" (read 2026-12-24): "Our work is licensed under a
    # Creative Commons Attribution 4.0 International Licence" (the link goes
    # to by-sa/4.0, the badge is by/4.0) and "_Presto_ and _LGeRM_ data are
    # licensed under a Creative Commons Attribution 4.0 International
    # Licence" (the link and badge are by-nc-sa/4.0); CITATION.cff:
    # "license: cc-by-nc-sa-4.0". Source class nc: presto_max and
    # presto_gold are Presto data, and CornMol's text is Théâtre Classique's
    # (CC BY-NC-SA, held as nc). setaf and Gallicorpora are the project's
    # own work: license_override attribution per document. The texts
    # themselves are public domain.
    class Freem < Nabu::Adapter
      SLUG = "freem"
      URN_PREFIX = "urn:nabu:#{SLUG}:".freeze
      REPO_URL = "https://github.com/FreEM-corpora/FreEMlpm"

      PRESTO_MAX = "Data/presto_max/presto_max_v7.1.txt"
      CORNMOL = "Data/cornMol/cornmol_gold_v2.tsv"
      PRESTO_GOLD = "Data/presto_gold/presto_gold_v2.tsv"
      SETAF_GLOB = "Data/setaf/*.tsv"
      GALLICA_GLOB = "Data/Gallicorpora/gallicorpora-*.tsv"
      # The folders whose other files are superseded versions of the taken one.
      VERSIONED = { "Data/presto_max" => PRESTO_MAX, "Data/cornMol" => CORNMOL,
                    "Data/presto_gold" => PRESTO_GOLD }.freeze

      # The sparse cone: the README and citation, the taken folders, and the
      # out-of-domain pointers (counted, never materialized).
      SPARSE_PATHS = ["README.md", "CITATION.cff", "Data/presto_max", "Data/presto_gold", "Data/cornMol",
                      "Data/setaf", "Data/Gallicorpora", "Data_outOfDomain"].freeze

      SKIP_GRAINS = [
        ["Data/frantext_oa/*.tab", "Frantext open-data file(s) (automatic tags, 19th–20th c.)"],
        ["Data_outOfDomain/**/*.tsv", "out-of-domain test file(s) (Data_outOfDomain)"]
      ].freeze

      PRESTO_MARKER = "xxx"
      PRESTO_STEM = /\A(?<year>\d{4})_(?<author>[^_]+)_(?<work>.+?)(?:\.tsv)?\z/
      CORNMOL_MARKER = /\A(?<play>[A-Z0-9]+_[A-Z0-9]+)_(?<split>TRAIN|DEV|TEST)\z/
      HEADER = /\Aform\tlemma\tPOS(?:\t|\r?\n|\z)/
      GALLICA_NAME = /\Agallicorpora-(?<century>\d{2})-(?<ark>[a-z0-9]+)\.tsv\z/
      CENTURY_LABELS = { "15" => "15th", "16" => "16th", "17" => "17th", "18" => "18th" }.freeze
      # const: the DMF and LGeRM close Middle French with the 15th century (to 1500)
      MIDDLE_FRENCH_THROUGH = 1500
      TITLE_INCIPIT = 60

      SUBCORPORA = {
        "presto-max" => { scheme: :presto, tier: "silver" },
        "cornmol" => { scheme: :cattex, tier: nil },
        "presto-gold" => { scheme: :cattex, tier: nil },
        "setaf" => { scheme: :cattex, tier: nil, license_override: "attribution" },
        "gallicorpora" => { scheme: :cattex, tier: "silver", license_override: "attribution" }
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "FreEM LPM — lemmatized corpora of early-modern French (Presto, CornMol, SETAF, Gallicorpora)",
        license: "README: \"Our work is licensed under a Creative Commons Attribution 4.0 International " \
                 "Licence\"; \"Presto and LGeRM data are licensed under\" CC BY-NC-SA 4.0 (link and badge); " \
                 "CITATION.cff cc-by-nc-sa-4.0 — nc for the Presto files and CornMol (Théâtre Classique's " \
                 "text); setaf and Gallicorpora attribution per document; the texts public domain",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "freem-tsv",
        credit: "FreEM LPM (Lemma, POS-tags, Morphology) corpus, S. Gabay, T. Clérice, M. Gille Levenson, " \
                "J.-B. Camps, J.-B. Tanguy, doi:10.5281/zenodo.6481300; Presto project (ENS Lyon); " \
                "CornMol: Camps, Gabay, Fièvre, Clérice, Cafiero, JDMDH 2021, doi:10.46298/jdmdh.6485"
      )

      def self.manifest = MANIFEST

      def self.parallel_parse? = true

      # The GitFetch choreography (sparse cone) wrapped with LFS
      # materialization of the taken files only (the cdli pattern).
      def fetch(workdir, progress: nil, force: false)
        LfsFetch.new(repo_url: REPO_URL, dir: workdir, paths: []).restore_pointers!
        report = git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force,
                            sparse: SPARSE_PATHS)
        lfs_notes = LfsFetch.new(repo_url: REPO_URL, dir: workdir, paths: taken_paths(workdir))
                            .materialize!(progress: progress)
        report.with(notes: [report.notes, lfs_notes].compact.join(" · "))
      rescue LfsFetch::Error => e
        raise FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        presto_max_refs(workdir).each(&block)
        cornmol_refs(workdir).each(&block)
        whole_file_ref(workdir, PRESTO_GOLD, "presto-gold", "#{URN_PREFIX}presto-gold")&.then(&block)
        Dir.glob(File.join(workdir, SETAF_GLOB)).each do |path|
          relative = relative_path(workdir, path)
          ref = whole_file_ref(workdir, relative, "setaf", "#{URN_PREFIX}setaf:#{setaf_id(path)}")
          yield ref if ref
        end
        Dir.glob(File.join(workdir, GALLICA_GLOB)).each do |path|
          match = GALLICA_NAME.match(File.basename(path)) or next
          ref = whole_file_ref(workdir, relative_path(workdir, path), "gallicorpora",
                               "#{URN_PREFIX}gallicorpora:#{match[:ark]}",
                               "century" => match[:century], "gallica_ark" => match[:ark])
          yield ref if ref
        end
      end

      def discovery_skips(workdir)
        skipped = 0
        notes = []
        superseded = VERSIONED.sum do |folder, taken|
          Dir.glob(File.join(workdir, folder, "*")).count do |path|
            File.file?(path) && relative_path(workdir, path) != taken
          end
        end
        if superseded.positive?
          skipped += superseded
          notes << "#{superseded} superseded version(s) of presto_max / cornMol / presto_gold skipped by rule"
        end
        SKIP_GRAINS.each do |glob, label|
          count = Dir.glob(File.join(workdir, glob)).count { |path| File.file?(path) }
          next if count.zero?

          skipped += count
          notes << "#{count} #{label} skipped by rule"
        end
        pointers = taken_paths(workdir).select { |relative| LfsFetch.pointer?(File.join(workdir, relative)) }
        pointers.each { |relative| notes << "#{relative}: unmaterialized Git LFS pointer — re-run sync" }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: pointers.size, notes: notes)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        subcorpus = SUBCORPORA.fetch(meta.fetch("subcorpus"))
        date = date_for(meta)
        language = date && date["not_after"] <= MIDDLE_FRENCH_THROUGH ? "frm" : "fra"
        passages = passages_for(document_ref, subcorpus, language)
        raise ParseError, "#{document_ref.id}: no sentences in #{meta['file']}" if passages.empty?

        document = Nabu::Document.new(
          urn: document_ref.id, language: language, title: title_for(meta, passages.first),
          canonical_path: document_ref.path, metadata: metadata_for(meta, date, passages),
          license_override: subcorpus[:license_override]
        )
        passages.each { |passage| document << passage }
        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.id}: #{e.message}"
      end

      private

      def parser
        @parser ||= FreemTsvParser.new
      end

      def relative_path(workdir, path) = path.delete_prefix(File.join(workdir, ""))

      def taken_paths(workdir)
        [PRESTO_MAX, CORNMOL, PRESTO_GOLD] +
          [SETAF_GLOB, GALLICA_GLOB].flat_map do |glob|
            Dir.glob(File.join(workdir, glob)).map { |path| relative_path(workdir, path) }
          end
      end

      def usable?(path) = File.file?(path) && !LfsFetch.pointer?(path)

      def setaf_id(path) = File.basename(path, ".tsv").delete_suffix("_gold").downcase

      def ref(workdir, relative, id, metadata)
        Nabu::DocumentRef.new(source_id: SLUG, id: id, path: File.expand_path(File.join(workdir, relative)),
                              metadata: metadata)
      end

      def whole_file_ref(workdir, relative, subcorpus, id, extra = {})
        path = File.join(workdir, relative)
        return nil unless usable?(path)

        ref(workdir, relative, id, { "subcorpus" => subcorpus, "file" => relative,
                                     "ranges" => [[nil, 0, File.size(path)]] }.merge(extra))
      end

      # -- presto_max: one pass recording each text's byte range -------------

      def presto_max_refs(workdir)
        path = File.join(workdir, PRESTO_MAX)
        return [] unless usable?(path)

        segments = presto_segments(path)
        untitled = 0
        segments.map do |segment|
          stem = segment[:stem]
          id = stem ? File.basename(stem, ".tsv").downcase : "untitled-#{untitled += 1}"
          ref(workdir, PRESTO_MAX, "#{URN_PREFIX}presto:#{id}",
              { "subcorpus" => "presto-max", "file" => PRESTO_MAX, "stem" => stem,
                "ranges" => [[nil, segment[:offset], segment[:length]]] }.compact)
        end
      end

      # Segment = [marker stem or nil, first byte after the opening row,
      # length]. A marker row opens a named text; a header row that follows
      # no marker and is not followed by one opens an unnamed text (the
      # class note's Encyclopédie). Rows before the first opener belong to
      # no text (the file's own header).
      def presto_segments(path)
        segments = []
        offset = 0
        after_marker = false
        pending = nil
        SourceRead.utf8_lines(path, label: SLUG) do |line|
          fields = line.split("\t", 3)
          if fields[1] == PRESTO_MARKER
            open_segment(segments, Normalize.nfc(fields[0]), offset + line.bytesize, offset)
            after_marker = true
            pending = nil
          elsif HEADER.match?(line)
            pending = offset unless after_marker
            after_marker = false
          else
            open_segment(segments, nil, pending, pending) if pending && !line.strip.empty?
            pending = nil if pending && !line.strip.empty?
            after_marker = false
          end
          offset += line.bytesize
        end
        close_segment(segments, offset)
        segments
      end

      def open_segment(segments, stem, start, boundary)
        close_segment(segments, boundary)
        segments << { stem: stem, offset: start }
      end

      def close_segment(segments, boundary)
        last = segments.last
        last[:length] ||= boundary - last[:offset] if last
      end

      # -- cornMol: each play's three excerpts --------------------------------

      def cornmol_refs(workdir)
        path = File.join(workdir, CORNMOL)
        return [] unless usable?(path)

        plays = {}
        open = nil
        offset = 0
        SourceRead.utf8_lines(path, label: SLUG) do |line|
          form = line.split("\t", 2).first.to_s
          if (match = CORNMOL_MARKER.match(form))
            open[:range][2] = offset - open[:range][1] if open
            open = { range: [match[:split].downcase, offset + line.bytesize, nil] }
            (plays[match[:play]] ||= []) << open[:range]
          end
          offset += line.bytesize
        end
        open[:range][2] = offset - open[:range][1] if open
        plays.map do |play, ranges|
          ref(workdir, CORNMOL, "#{URN_PREFIX}cornmol:#{play.downcase}",
              { "subcorpus" => "cornmol", "file" => CORNMOL, "play" => play,
                "ranges" => ranges.sort_by { |split, _, _| %w[train dev test].index(split) } })
        end
      end

      # -- parse -------------------------------------------------------------

      def passages_for(document_ref, subcorpus, language)
        passages = []
        SourceRead.binary_file(document_ref.path) do |file|
          document_ref.metadata.fetch("ranges").each do |split, offset, length|
            chunk = SourceRead.utf8_at(file, offset: offset, length: length, label: "#{SLUG}: #{document_ref.path}")
            parser.sentences(chunk, scheme: subcorpus[:scheme]).each_with_index do |sentence, index|
              citation = split ? "#{split}.#{index + 1}" : (passages.size + 1).to_s
              passages << passage(document_ref, sentence, citation, split, subcorpus, language, passages.size)
            end
          end
        end
        passages
      end

      def passage(document_ref, sentence, citation, split, subcorpus, language, sequence)
        annotations = {}
        annotations["tokens"] = sentence.tokens unless sentence.tokens.empty?
        if subcorpus[:tier] && sentence.tokens.any? { |token| token.key?("lemma") }
          annotations["lemma_tier"] = subcorpus[:tier]
        end
        annotations["entities"] = sentence.entities unless sentence.entities.empty?
        annotations["excerpt"] = split if split
        Nabu::Passage.new(urn: "#{document_ref.id}:#{citation}", language: language, text: sentence.text,
                          annotations: annotations, sequence: sequence)
      end

      def metadata_for(meta, date, passages)
        out = meta.slice("subcorpus", "file", "stem", "play", "century", "gallica_ark")
        out["facets"] = { "collection" => { "value" => meta["subcorpus"] } }
        out["date"] = date if date
        out["date_note"] = "no marker row names this text; upstream gives it no date" if untitled?(meta)
        out["token_count"] = passages.sum { |passage| Array(passage.annotations["tokens"]).size }
        if (stem = PRESTO_STEM.match(meta["stem"].to_s))
          out["author_label"] = stem[:author]
          out["work_label"] = stem[:work]
        end
        if meta["play"]
          out["author_label"] = meta["play"].split("_").first
          out["witness_of"] = "urn:nabu:theatre-classique:#{meta['play'].downcase}"
          out["witness_note"] = "CornMol samples this play's Théâtre Classique text (train, dev and test " \
                                "excerpts) with gold lemma, POS and morphology"
        end
        out["gallica_url"] = "https://gallica.bnf.fr/ark:/12148/#{meta['gallica_ark']}" if meta["gallica_ark"]
        out
      end

      def untitled?(meta) = meta["subcorpus"] == "presto-max" && meta["stem"].nil?

      def title_for(meta, first)
        case meta["subcorpus"]
        when "presto-max"
          stem = PRESTO_STEM.match(meta["stem"].to_s)
          return "#{stem[:author]}, #{stem[:work]} (#{stem[:year]})" if stem

          incipit = first.text.length > TITLE_INCIPIT ? "#{first.text[0, TITLE_INCIPIT].rstrip}…" : first.text
          "Untitled presto_max text: #{incipit}"
        when "cornmol" then "#{meta['play']} — CornMol gold excerpts"
        when "presto-gold" then "presto_gold — the Presto gold excerpts (CATTEX)"
        when "setaf"
          code, *words = File.basename(meta["file"], ".tsv").delete_suffix("_gold").split("_")
          "#{words.join(' ')} (#{code})"
        when "gallicorpora"
          "Gallica #{meta['gallica_ark']} (#{CENTURY_LABELS.fetch(meta['century'], meta['century'])}-c. print)"
        end
      end

      # The structured date (class note "Dates"), or nil.
      def date_for(meta)
        case meta["subcorpus"]
        when "presto-max"
          stem = PRESTO_STEM.match(meta["stem"].to_s) or return nil
          year = Integer(stem[:year], 10)
          { "not_before" => year, "not_after" => year, "raw" => stem[:year], "class" => "edition",
            "basis" => "presto_max file name (#{meta['stem']})" }
        when "gallicorpora"
          century = Integer(meta["century"], 10)
          { "not_before" => ((century - 1) * 100) + 1, "not_after" => century * 100,
            "raw" => "#{CENTURY_LABELS.fetch(meta['century'], meta['century'])} c.", "class" => "edition",
            "basis" => "Gallicorpora file name (gallicorpora-#{meta['century']}-…)" }
        when "cornmol"
          { "not_before" => 1601, "not_after" => 1700, "raw" => "17th c.", "class" => "composition",
            "basis" => "FreEM's subcorpus label \"CORNMOL (17th c.)\"" }
        when "setaf"
          { "not_before" => 1501, "not_after" => 1600, "raw" => "16th c.", "class" => "edition",
            "basis" => "FreEM's subcorpus label \"SETAF (16th c.)\"" }
        when "presto-gold"
          { "not_before" => 1501, "not_after" => 1800, "raw" => "16th–18th c.",
            "basis" => "the Presto project's window (README: modern, 16th-18th c.)" }
        end
      end
    end
  end
end
