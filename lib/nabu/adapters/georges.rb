# frozen_string_literal: true

require_relative "georges_json_parser"

module Nabu
  module Adapters
    # Georges: Karl Ernst Georges, Ausführliches lateinisch-deutsches
    # Handwörterbuch (8th edition, Hannover 1913–1918), in the Poliorcetes
    # JSON edition (github.com/Poliorcetes/Georges-Lateinisch-Deutsch) — the
    # Zeno.org text (the html field is Zeno's article markup; Zeno's own
    # virtus page reads word for word the same) cut into four JSON parts for
    # a static viewer. Latin headwords, German articles: the classical-to-
    # late Latin lexicon beside Lewis & Short (two witnesses, one fold).
    #
    # Stored language lat — the bare anchor, declared: the book covers
    # Latin from Plautus to the Church Fathers and inscriptions, no one
    # stage.
    #
    # == Upstream / grains (verified 2026-12-13)
    #
    # The repo (default branch main, head 12133d2, pushed 2026-05-05)
    # serves:
    #
    # - georges_teil1.json … georges_teil4.json (17,251,501 / 16,274,404 /
    #   15,379,586 / 14,892,704 B; 63.8 MB together) — ACCEPTED, one
    #   DictionaryDocument each under the one georges shelf (the LSJ
    #   many-files shape). Each is ONE line: {"teil", "teile",
    #   "eintraege": [...]}, streamed (GeorgesJsonParser).
    # - index.html — the static viewer page that loads the four parts in
    #   the browser — REJECTED by rule (apparatus, no entries).
    # - README.md — a two-line title, not data.
    #
    # Earlier history cut the same text into eight parts (teil5–8 deleted
    # 2026-05-05 when the four-part cut landed); only the live tree is
    # fetched.
    #
    # Census by a dry parse of the four parts through GeorgesJsonParser
    # (2026-12-13): 54,831 entries (13,707 + 13,707 + 13,707 + 13,710),
    # 54,831 distinct ids (georges_000001 … georges_054831; the file order
    # is the alphabetical one, so 770 id steps are not +1), 53,380
    # distinct clean headwords (the
    # homographs carry " [n]" in the raw lemma), 94 records non-NFC
    # upstream (composed at the boundary), 0 errored. Upstream advertises no
    # total (the viewer counts the loaded entries at run time); the printed
    # Georges is usually given as about 54,000 headwords — consistent.
    #
    # == License
    #
    # The repo carries no LICENSE file and makes no claim of its own over
    # the digitization; its viewer page states the status: "8. Auflage ·
    # Hannover 1913 · gemeinfrei" and "Karl Ernst Georges · Ausführliches
    # Lateinisch-Deutsches Handwörterbuch · 1913 · Gemeinfrei / Public
    # Domain". The text is Zeno.org's, whose article pages state "Lizenz:
    # Gemeinfrei". Georges died in 1895 → a public-domain work with no
    # further claim → license_class "open".
    class Georges < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "georges",
        name: "Georges, Ausführliches lateinisch-deutsches Handwörterbuch (8th ed., 1913) — Poliorcetes JSON",
        license: "Public domain. The repo's viewer page, verbatim: \"Gemeinfrei / Public Domain\"; the text " \
                 "is Zeno.org's, whose article pages state \"Lizenz: Gemeinfrei\". No further claim over " \
                 "the digitization.",
        license_class: "open",
        upstream_url: "https://github.com/Poliorcetes/Georges-Lateinisch-Deutsch",
        parser_family: "georges-json"
      )

      PART_GLOB = "georges_teil*.json"
      PART_NAME = /\Ageorges_teil(\d+)\.json\z/
      REJECTED_FILES = {
        "index.html" => "the static viewer page that loads the parts in the browser — apparatus, no entries"
      }.freeze
      DICTIONARY_SLUG = "georges"
      LANGUAGE = "lat"
      TITLE = "Ausführliches lateinisch-deutsches Handwörterbuch (Georges 1913)"

      class << self
        def manifest = MANIFEST

        # Entries, not passages — SyncRunner/Rebuild load through
        # Store::DictionaryLoader (architecture §11).
        def content_kind = :dictionary
      end

      # One DocumentRef per part file, in part order. Nothing before a
      # fetch.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        parts(workdir).each do |path|
          yield Nabu::DocumentRef.new(
            source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{File.basename(path)}",
            path: File.expand_path(path), metadata: { "dictionary" => DICTIONARY_SLUG }
          )
        end
      end

      def discovery_skips(workdir)
        present = REJECTED_FILES.select { |name, _| File.file?(File.join(workdir, name)) }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: present.size,
          notes: present.map { |name, why| "#{name}: skipped by rule — #{why}" }
        )
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE, canonical_path: document_ref.path
        )
        check_envelope!(document_ref.path)
        parser.each_entry(document_ref.path) { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      private

      def parser = GeorgesJsonParser.new

      def parts(workdir)
        Dir.glob(File.join(workdir, PART_GLOB))
           .select { |path| File.basename(path).match?(PART_NAME) }
           .sort_by { |path| File.basename(path)[PART_NAME, 1].to_i }
      end

      # The part file's name and its envelope must agree on the part number.
      def check_envelope!(path)
        envelope = parser.envelope(path)
        named = File.basename(path)[PART_NAME, 1].to_i
        return if envelope.teil == named

        raise Nabu::ParseError, "#{manifest.id}: #{path}: envelope says teil #{envelope.teil}, the name #{named}"
      end

      # Split out so fetch tests can point a singleton at a local git tmpdir
      # (the house pattern), keeping fetch off the network.
      def repo_url = manifest.upstream_url
    end
  end
end
