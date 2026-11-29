# frozen_string_literal: true

require "stringio"
require_relative "penn_psd_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # IcePaHC — the Icelandic Parsed Historical Corpus (Joel C. Wallenberg,
    # Anton Karl Ingason, Einar Freyr Sigurðsson, Eiríkur Rögnvaldsson;
    # release 2024.03, "the stable public release immediately following
    # Version 0.9"): 61 Icelandic texts dated 1150–2008, about one million
    # words, every sentence hand-parsed in the Penn historical-corpora
    # scheme with gold lemmas fused onto every leaf — the First Grammatical
    # Treatise and the Icelandic Homily Book, Íslendinga saga, Grágás,
    # Morkinskinna, the family and chivalric sagas, Oddur Gottskálksson's
    # 1540 New Testament, Vídalínspostilla, the 17th-century travel books,
    # and nineteenth- to twenty-first-century fiction.
    #
    # == Upstream's delivery grains (census of the release zip, 2026-11-29)
    #
    # ONE zip (icepahc-v2024.03.zip, 13,025,504 bytes) with one top
    # directory, icepahc-v2024.03/, holding four parallel sets of 61 files
    # each, named "<year>.<text id>.<genre code>.<ext>", plus README and
    # cc-by-4.0.txt:
    # - psd/*.psd — the parsed text (Penn bracketing, fused form-lemma
    #   leaves, case-suffixed tags) → THE DOCUMENT GRAIN,
    #   urn:nabu:icepahc:<file stem> (urn:nabu:icepahc:2008.ofsi.nar-sag).
    #   The stem is the corpus's own text identifier — every tree's ID
    #   opens with it, upper-cased (2008.OFSI.NAR-SAG,.1).
    # - info/*.info — the per-text record (Author / Birthdate / TextId /
    #   Textname / Edition / Date / Genre / Wordcount / Sample / Note(s)):
    #   MINED onto its psd's document, never a document itself.
    # - tagged/*.tagged — the same leaves re-serialized as form / tag /
    #   lemma columns, one token per line: SKIPPED BY RULE (a derived view;
    #   the psd carries every form, tag and lemma it has, and the tree).
    # - txt/*.txt — the raw text, one sentence per line, tokens space-
    #   separated: SKIPPED BY RULE (a derived view of the psd surface).
    # - README, cc-by-4.0.txt — the release's notes and licence: read for
    #   the manifest, not grains.
    # Anything else under psd/ or info/, or in any other directory, counts
    # UNRECOGNIZED with its path until reviewed.
    #
    # == Grain: one passage per tree (the sibling Penn sources' call)
    #
    # HeliPaD, PPCHY and PCMEP mint one passage per tree block; IcePaHC
    # does the same. The tree is the corpus's own citation unit (the ID),
    # its annotation is meaningless cut anywhere else, and the ID is the
    # join key to the UD conversion (below). Passage urn tails are the ID
    # after the comma (",.1" → 1; ",625.1" → 625.1 — the page-and-ordinal
    # form 11 texts use).
    #
    # == Text: the penn-psd family's :icepahc profile
    #
    # This release differs from HeliPaD/PPCHE in real bytes, so the family
    # parser gained the :icepahc profile (its class notes, tested against
    # this fixture): the /* … */ header comment every file opens with, the
    # "$" split-word marker (bíl$ + $inn → bílinn), the <dash/> entity
    # markup in forms, (LB |-|) verse-line breaks on the code lane, the
    # case as a final tag segment (N-A → pos N, morph A), and the 17
    # ID-less blocks recorded as metadata "unidentified_trees". The surface
    # reproduces the release's own txt line with closing punctuation
    # attached. Spelling: the corpus prints every text in MODERNIZED
    # Icelandic spelling (the info records say so — homiliubok: "since the
    # spelling is modernized in our parsed version, any phonological
    # studies should refer to the text in the Wisén edition"); canonical
    # means this edition's spelling, held verbatim.
    #
    # == Reconciliation (dry parse of the pinned release, 2026-11-29)
    #
    # Upstream advertises 61 texts (the sets carry 61 files each): 61
    # psd files → 61 documents, 0 unrecognized; 122 skipped by rule (61
    # tagged + 61 txt); 61 info records, every one paired with its psd.
    # 73,051 tree blocks: 73,034 carry an ID → 73,029 passages (the other
    # five hold only CODE leaves — editorial comments, a chapter heading,
    # dash runs: Morkinskinna .1749, Ævintýri .1096, Jón Steingrímsson
    # 106.146, Vordraumur .641/.707 — and mint no passage, the family
    # rule); the 17 ID-less blocks are recorded on their documents. The
    # passages carry 1,017,454 word and punctuation tokens, 1,016,783 of
    # them with a gold lemma (the README's "about 1.0M words"), beside
    # 104,714 empty categories and 9,373 code-lane markers. Two info
    # records carry a TextId that disagrees with their file name
    # (1260.jomsvikingar says "jomsvik", 1883.voggur says "grimur"): the
    # file name is the identity, the TextId rides verbatim as "text_id".
    #
    # == Mined axes
    #
    # - Date: the file-name year — the corpus's own dating of each text
    #   (it is "organized by period" on this year) — as the :structured
    #   one-year envelope; the info record's Date rides verbatim as
    #   "date_record" (prose such as "written c.1200, manuscript dates from
    #   1275", ranges, "late 12th century or c.1200"). Deliberately the
    #   year, not the prose: one uniform, corpus-assigned claim per text.
    # - Kind: the file-name genre code (nar-sag, rel-ser, law-law …; all
    #   61) → "genre_code", folded in config/kind_map.yml; the info Genre
    #   (60 of 61, free text) rides verbatim as "genre".
    # - Author / title / edition: Author, Birthdate (author_birthdate),
    #   Textname (the document title), Edition, Wordcount (words), Sample,
    #   Note(s) — verbatim, whitespace-folded, NFC. Four info files open
    #   with a BOM, one carries a BOM inside its Textname, one is CRLF:
    #   upstream noise, stripped.
    # - Lect: every document is isl; the registry's isl stages (old 1100–
    #   1350, mid 1350–1550, mod 1550–) take each text by date-band
    #   inference off the year. The three 1350 texts sit on the old/mid
    #   seam and stay honestly bare.
    # - Place: the release carries no place field.
    #
    # == The sibling edition: UD_Icelandic-IcePaHC inside `ud`
    #
    # The same corpus is held as a UD conversion (ud's icelandic-icepahc
    # treebank, CoNLL-U, its own licence). Two editions of a work are two
    # versions, never a dedupe (conventions §3 — the goo300k/IMP and
    # CCMH/PROIEL alt-edition precedent): this native release is the gold
    # constituency edition with the per-text record, the UD treebank the
    # dependency conversion. The passage annotation "id" here is
    # verbatim the tree ID the UD files carry as "# X_ID", so the two
    # editions join sentence by sentence without either being suppressed.
    #
    # == License
    #
    # Release README (verbatim, in MANIFEST.license): CC BY 4.0 or any
    # later version; cc-by-4.0.txt ships in the zip → attribution.
    #
    # == fetch / sync policy
    #
    # ONE release zip, sha256-pinned and checked BETWEEN download and any
    # tree mutation (the josephus-latin ZipFetch mold); the zip's single
    # top directory maps onto the workdir, so the tree IS upstream's
    # release tree (a plain tree — the identity walk hashes every byte,
    # nothing to declare in materialized_paths). The URL names the file on
    # upstream's master branch, so a replaced zip fails the pin loudly; a
    # new release (named YYYY.MM) is an owner re-pin → sync_policy manual.
    class Icepahc < Nabu::Adapter
      SLUG = "icepahc"
      ZIP_URL = "https://github.com/antonkarl/icecorpus/raw/master/release/icepahc-v2024.03.zip"
      # sha256 of the 13,025,504-byte release zip, downloaded 2026-11-29.
      RELEASE_SHA256 = "fa58fc815767d5b6bb35062df38bd0118c65d07bd21fe3a3f6404933e7e7b454"
      LANGUAGE = "isl"
      URN_PREFIX = "urn:nabu:icepahc:"
      STEM = /\A(\d{4})\.([A-Za-z0-9]+)\.([a-z]+-[a-z]+)\z/

      # The rejected grains (class notes), by directory and extension.
      REJECTED = {
        "tagged" => [".tagged", "the psd's own leaves re-serialized as form/tag/lemma columns — a derived " \
                                "view, the psd is read"],
        "txt" => [".txt", "the psd surface as plain sentence lines — a derived view, the psd is read"]
      }.freeze
      # Top-level entries that are neither grains nor unrecognized.
      HOUSEKEEPING = [ATTIC_DIRNAME, Nabu::ZipFetch::STATE_FILE].freeze

      # The info record's labels → metadata keys.
      INFO_FIELDS = { "Author" => "author", "Birthdate" => "author_birthdate", "TextId" => "text_id",
                      "Textname" => "title", "Edition" => "edition", "Date" => "date_record",
                      "Genre" => "genre", "Sample" => "sample", "Note" => "notes", "Notes" => "notes" }.freeze
      INFO_LABEL = /\A([A-Za-z]+):[ \t]*(.*)\z/
      BOM = "﻿"

      LICENSE_STATEMENT = "Icelandic Parsed Historical Corpus (IcePaHC) 2024.03 is free software: you can " \
                          "redistribute it and/or modify it under the terms of the Creative Commons " \
                          "Attribution International Public License (CC BY), either version 4.0 of the " \
                          "License, or (at your option) any later version."

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "IcePaHC — Icelandic Parsed Historical Corpus (release 2024.03)",
        license: "CC BY 4.0 or later. The release README, verbatim: \"#{LICENSE_STATEMENT}\" The " \
                 "licence text ships in the zip (cc-by-4.0.txt). Copyright 2024 Joel C. Wallenberg, " \
                 "Anton Karl Ingason, Einar Freyr Sigurðsson, Eiríkur Rögnvaldsson",
        license_class: "attribution",
        upstream_url: "https://github.com/antonkarl/icecorpus",
        parser_family: "penn-psd",
        credit: "Wallenberg, Ingason, Sigurðsson & Rögnvaldsson, Icelandic Parsed Historical Corpus " \
                "(IcePaHC), version 2024.03"
      )

      def self.manifest = MANIFEST

      # HEAD the release zip: reachability + Last-Modified drift against
      # the .zip-fetch.json pin. The licence travels in the zip.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: File.basename(ZIP_URL), zip_url: ZIP_URL, metadata_url: nil, state_subdir: ""
        )]
      end

      # An info file's text → { upstream label => value }: a line opening
      # "Label:" starts a field, an indented line continues it; values are
      # whitespace-folded, BOMs dropped, NFC.
      def self.info_record(text)
        fields = {}
        current = nil
        text.delete(BOM).each_line do |line|
          line = line.chomp.delete_suffix("\r")
          if (match = INFO_LABEL.match(line)) && !line.match?(/\A\s/)
            current = match[1]
            fields[current] = [fields[current], match[2]].compact.join(" ")
          elsif current && !line.strip.empty?
            fields[current] = "#{fields[current]} #{line}"
          end
        end
        fields.transform_values { |value| Nabu::Normalize.nfc(value.gsub(/\s+/, " ").strip) }
              .reject { |_, value| value.empty? }
      end

      # +pin+ overrides the release sha (tests; a future re-pin drill).
      def initialize(pin: RELEASE_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        texts(workdir).each do |stem, (year, _text_id, genre_code)|
          block.call(Nabu::DocumentRef.new(
                       source_id: SLUG, id: "#{URN_PREFIX}#{stem}",
                       path: File.expand_path(File.join(workdir, "psd", "#{stem}.psd")),
                       metadata: { "stem" => stem, "year" => year.to_i, "genre_code" => genre_code }
                     ))
        end
      end

      def discovery_skips(workdir)
        skipped = []
        unknown = []
        stems = texts(workdir).keys
        entries(workdir, "psd").each do |name|
          unknown << "psd/#{name}: not a <year>.<text>.<genre>.psd file — unrecognized, review" unless text_stem(name)
        end
        entries(workdir, "info").each do |name|
          stem = name.delete_suffix(".info")
          next if name.end_with?(".info") && stems.include?(stem)

          unknown << "info/#{name}: an info record without its psd text — unrecognized, review"
        end
        REJECTED.each do |dir, (ext, why)|
          entries(workdir, dir).each do |name|
            next skipped << "#{dir}/#{name}: #{why}" if name.end_with?(ext)

            unknown << "#{dir}/#{name}: not a #{ext} file — unrecognized, review"
          end
        end
        other_directories(workdir).each do |dir|
          Dir.glob("**/*", base: File.join(workdir, dir)).sort.each do |rel|
            path = File.join(workdir, dir, rel)
            unknown << "#{dir}/#{rel}: not a release grain — unrecognized, review" if File.file?(path)
          end
        end
        DiscoverySkips.new(skipped_by_rule: skipped.size, unrecognized: unknown.size, notes: skipped + unknown)
      end

      def parse(document_ref)
        stem = document_ref.metadata.fetch("stem")
        text = SourceRead.utf8_file(document_ref.path, label: SLUG)
        metadata = document_metadata(document_ref)
        PennPsdParser.new.parse(
          StringIO.new(text), urn: document_ref.id, language: LANGUAGE, title: metadata["title"] || stem,
                              canonical_path: document_ref.path, conventions: :icepahc, metadata: metadata
        )
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      # Download + verify the hard sha pin + unpack; the pin check runs
      # BETWEEN download and any tree mutation (prepare → pin → breaker →
      # complete); a 304 replays the stored pin and touches nothing.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir,
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: fetch_notes(fetch))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "icepahc fetch failed into #{workdir}: #{e.message}"
      end

      private

      # stem => [year, text id, genre code], sorted by stem.
      def texts(workdir)
        entries(workdir, "psd").filter_map { |name| (stem = text_stem(name)) && [stem, STEM.match(stem).captures] }
                               .sort.to_h
      end

      def text_stem(name)
        stem = name.delete_suffix(".psd")
        name.end_with?(".psd") && STEM.match?(stem) ? stem : nil
      end

      def entries(workdir, dir)
        path = File.join(workdir, dir)
        return [] unless File.directory?(path)

        Dir.children(path).select { |name| File.file?(File.join(path, name)) }.sort
      end

      def other_directories(workdir)
        return [] unless File.directory?(workdir)

        known = %w[psd info] + REJECTED.keys + HOUSEKEEPING
        Dir.children(workdir).sort.select { |name| File.directory?(File.join(workdir, name)) && !known.include?(name) }
      end

      def document_metadata(document_ref)
        meta = document_ref.metadata
        year = meta.fetch("year")
        record = info_for(document_ref)
        metadata = { "file" => "psd/#{meta.fetch('stem')}.psd", "year" => year,
                     "genre_code" => meta.fetch("genre_code"),
                     "date" => { "not_before" => year, "not_after" => year, "raw" => "#{year} (file name)" } }
        INFO_FIELDS.each do |label, key|
          next unless record[label]

          metadata[key] = [metadata[key], record[label]].compact.join(" ")
        end
        metadata["words"] = Integer(record["Wordcount"], 10) if record["Wordcount"]&.match?(/\A\d+\z/)
        metadata["words_raw"] = record["Wordcount"] if record["Wordcount"] && !metadata.key?("words")
        metadata
      end

      # The text's info record (beside the psd/ directory), {} when absent.
      def info_for(document_ref)
        path = File.join(File.dirname(document_ref.path, 2), "info", "#{document_ref.metadata.fetch('stem')}.info")
        return {} unless File.file?(path)

        self.class.info_record(SourceRead.utf8_file(path, label: "#{SLUG} info"))
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "icepahc: downloaded release zip misses its sha256 pin (expected #{@pin}, got #{fetch.sha}) — " \
              "the file at #{ZIP_URL} changed; review upstream's release notes and re-pin " \
              "RELEASE_SHA256 only after reading them (owner decision)"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "release 2024.03 zip sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
