# frozen_string_literal: true

require "cgi"
require_relative "stardict_reader"

module Nabu
  module Adapters
    # Bailly: Anatole Bailly, Dictionnaire grec-français, in the 2020
    # digital revision by Gérard Gréco with André Charbonnet, Mark De Wilde
    # and Bernard Maréchal ("Bailly 2020", the Hugo Chávez edition), as the
    # latin-dict StarDict build (github.com/latin-dict/Bailly2020, release
    # v1.2). Ancient Greek headwords, French articles: the French-language
    # Greek lexicon beside LSJ (two witnesses, one fold).
    #
    # Stored language grc — the bare anchor: the dictionary runs from Homer
    # to the Byzantine authors, no one stage.
    #
    # == Upstream / grains (verified 2026-12-13)
    #
    # The repo holds only a README; the data ride the releases. Release
    # v1.2 (2021-04-30, "sync with Chæréphon's v1.2"; "oxia > tonos";
    # "ϐ > β (in keys only)") serves three builds of one dataset:
    # Bailly2020-stardict.zip (12,255,366 B) — TAKEN, the only one whose
    # container a stdlib reader opens (StardictReader); Bailly2020-mdict.zip
    # (9,930,390 B, MDict's compressed, encrypted-capable format) and
    # Bailly2020-slob.zip (13,097,407 B, Aard 2's slob) — the same articles
    # in other app formats, not fetched. No TEI/XML or tab-separated build
    # is published; the LaTeX source the StarDict was converted from
    # (dated 2020-07-18) lives on the editor's own site, not here.
    #
    # Inside the zip (one top folder, unpacked flat by ZipFetch):
    #
    # - Bailly2020-grc-fra.{ifo,idx,dict.dz} — the dictionary, ACCEPTED as
    #   one DictionaryDocument; the index entry is the grain.
    # - Bailly2020-reference.{ifo,idx,dict} — REJECTED by rule: the
    #   1,253-entry key to the author and work abbreviations (A.Aphr …),
    #   apparatus, not Greek headwords.
    # - Bailly2020-grc-fra.jpg, Bailly2020-reference.jpg — REJECTED by rule:
    #   the app icons.
    # - LICENCE.txt — the licence, read below.
    #
    # Census by a dry parse of the release zip (2026-12-13): 110,624
    # entries = the .ifo's own wordcount=110,624; 109,268 distinct keys —
    # 1,356 keys appear twice (homographs as separate articles, numbered
    # key:1, key:2 in index order) — and 1,551 further keys carry the
    # print's superscript homograph mark in the key itself ("αἰανής ²"),
    # kept in the id and dropped from the display headword. 0 non-NFC,
    # 0 errored; 87,532 entries (79.1%) yield a gloss. The
    # "107,809" figure circulating for this edition is not upstream's; the
    # build itself states 110,624.
    #
    # Per entry: entry_id the key (numbered when repeated); key_raw the key
    # verbatim; headword the key less a trailing superscript homograph
    # mark, NFC; body the article's HTML as lines (<br> and <p> break),
    # markup stripped, entities decoded, NFC — the build's no-break spaces
    # (French typography before ":" and ";", and the runs that indent the
    # sense hierarchy A / I / 1) kept verbatim; gloss the first French run
    # outside the bold/italic/font markup and outside parentheses (the
    # translation Bailly prints roman after the grammar), cut before the
    # first author abbreviation (HDT., IL.) or Greek example; nil when the
    # article opens with none (cross-reference stubs like "v. λόω").
    #
    # Deliberately unmined (declared): the author citations (HDT. 2, 35)
    # are print abbreviations without CTS targets, and the cf./Étym.
    # pointers stay body text.
    #
    # == License
    #
    # LICENCE.txt, verbatim: "Gérard Gréco met à disposition cette
    # ressource électronique structurée … selon les termes de la licence
    # Creative Commons : « Attribution-NonCommercial-NoDerivatives 4.0
    # International ». Les organisations Wikipedia, Wiktionary, Wikisources
    # et similaires sont exclues du bénéfice de cette licence." — CC
    # BY-NC-ND 4.0 → license_class "nc" (the e84000 BY-NC-ND precedent:
    # held for private research, never redistributed or altered).
    #
    # == Fetch
    #
    # Nabu::ZipFetch of the v1.2 release asset, its sha256 checked between
    # download and any tree mutation (the opengnt choreography). The tree
    # is plain (non-git), so its identity is its bytes; nothing is
    # materialized beside it.
    class Bailly < Nabu::Adapter
      RELEASE = "v1.2"
      ZIP_URL = "https://github.com/latin-dict/Bailly2020/releases/download/#{RELEASE}/Bailly2020-stardict.zip".freeze
      ZIP_SHA256 = "e4e4c793c42c612ef24f2498a1c0d178740afeec37b35c90bb69a5f050e776c7"

      MANIFEST = Nabu::SourceManifest.new(
        id: "bailly",
        name: "Bailly, Dictionnaire grec-français (Bailly 2020, Gréco et al.) — latin-dict StarDict build",
        license: "CC BY-NC-ND 4.0. LICENCE.txt, verbatim: \"Gérard Gréco met à disposition cette ressource " \
                 "électronique structurée, protégée par le code de la propriété intellectuelle sur les bases " \
                 "de données (L341-1), selon les termes de la licence Creative Commons : « Attribution-" \
                 "NonCommercial-NoDerivatives 4.0 International ».\" Credit: Gérard Gréco, André Charbonnet, " \
                 "Mark De Wilde, Bernard Maréchal.",
        license_class: "nc",
        upstream_url: "https://github.com/latin-dict/Bailly2020",
        parser_family: "stardict"
      )

      STEM = "Bailly2020-grc-fra"
      DICTIONARY_SLUG = "bailly"
      LANGUAGE = "grc"
      TITLE = "Dictionnaire grec-français (Bailly 2020)"
      REJECTED_FILES = {
        "Bailly2020-reference.ifo" => "the key to the author and work abbreviations (with its .idx/.dict) — " \
                                      "apparatus, not Greek headwords",
        "Bailly2020-grc-fra.jpg" => "the dictionary's app icon",
        "Bailly2020-reference.jpg" => "the reference key's app icon"
      }.freeze

      HOMOGRAPH_MARK = /\s*[⁰¹²³⁴⁵⁶⁷⁸⁹]+\z/
      BREAK = %r{<br\s*/?>|<p\b[^>]*>|</p\s*>}i
      TAG = /<[^>]+>/
      MARKUP_OPEN = /\A<(b|i|font|sup)\b/i
      AUTHOR = /(?<!\p{L})\p{Lu}{2,}\.?(?!\p{Ll})/
      GLOSS_MIN_LETTERS = 3
      private_constant :HOMOGRAPH_MARK, :BREAK, :TAG, :MARKUP_OPEN, :AUTHOR, :GLOSS_MIN_LETTERS

      class << self
        def manifest = MANIFEST

        # Entries, not passages — SyncRunner/Rebuild load through
        # Store::DictionaryLoader (architecture §11).
        def content_kind = :dictionary

        # One HEAD against the pinned release asset (reachability; drift
        # means the asset was replaced — the sha pin refuses it at fetch).
        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: File.basename(ZIP_URL), zip_url: ZIP_URL, metadata_url: nil,
            state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
          )]
        end
      end

      # +pin+ exists for the WebMock'd fetch tests — real syncs keep the
      # frozen ZIP_SHA256.
      def initialize(pin: ZIP_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        ifo = File.join(workdir, "#{STEM}.ifo")
        return unless File.file?(ifo)

        yield Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{STEM}",
          path: File.expand_path(ifo), metadata: { "dictionary" => DICTIONARY_SLUG }
        )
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
        reader = StardictReader.new(document_ref.path)
        counts = reader.words.tally
        seen = Hash.new(0)
        reader.each_article do |article|
          key = article.word
          seen[key] += 1
          document << build(article, counts[key] > 1 ? "#{key}:#{seen[key]}" : key)
        end
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      # ZipFetch with the phases driven by hand so the sha pin is checked
      # BETWEEN download and any tree mutation.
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
        raise Nabu::FetchError, "bailly fetch failed into #{workdir}: #{e.message}"
      end

      private

      def build(article, entry_id)
        key = Normalize.nfc(article.word)
        headword = key.sub(HOMOGRAPH_MARK, "")
        headword = key if headword.empty?
        html = Normalize.nfc(article.data)
        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: key, language: LANGUAGE,
          headword: headword,
          headword_folded: Normalize.search_form(headword, language: LANGUAGE),
          gloss: gloss(html),
          body: body(html, key)
        )
      end

      def body(html, key)
        text = html.split(BREAK).map { |chunk| plain(chunk) }.reject(&:empty?).join("\n")
        raise Nabu::ParseError, "bailly: #{key}: empty article" if text.empty?

        text
      end

      def plain(html)
        CGI.unescapeHTML(html.gsub(TAG, "")).gsub(/\s+/, " ").strip
      end

      # The first run of text OUTSIDE any b/i/font/sup element, before the
      # first paragraph break (<p> opens the étymology/notes blocks), with
      # Latin-script letters in it — Bailly prints the French translation
      # roman, the grammar bold, the labels and loci italic, the prosody in
      # a coloured font. Parenthesized text never counts ("(au sens de
      # parole)" is a remark, not the translation); the run is cut at the
      # first author abbreviation or Greek letter (a quoted example).
      def gloss(html)
        depth = 0
        parens = 0
        html.scan(/<[^>]+>|[^<]+/) do |token|
          if token.start_with?("<")
            break if token.match?(/\A<p\b/i)

            depth += 1 if token.match?(MARKUP_OPEN)
            depth -= 1 if token.match?(%r{\A</(b|i|font|sup)\b}i) && depth.positive?
            next
          end
          text = CGI.unescapeHTML(token)
          visible, parens = outside_parentheses(text, parens)
          next unless depth.zero?

          candidate = trim(visible.split(AUTHOR, 2).first.to_s.split(/\p{Greek}/, 2).first.to_s)
          return candidate if candidate.scan(/\p{Latin}/).size >= GLOSS_MIN_LETTERS
        end
        nil
      end

      # +text+ with every parenthesized stretch removed, given the
      # parenthesis depth open before it; returns [visible, depth after].
      def outside_parentheses(text, parens)
        visible = +""
        text.each_char do |char|
          if char == "("
            parens += 1
          elsif char == ")"
            parens -= 1 if parens.positive?
          elsif parens.zero?
            visible << char
          end
        end
        [visible, parens]
      end

      def trim(text)
        text.gsub(/[[:space:]]+/, " ").sub(/\A[[:space:],;:.]+/, "").sub(/[[:space:],;:.(]+\z/, "")
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "bailly: downloaded zip misses the sha256 pin (expected #{@pin}, got #{fetch.sha}) — " \
              "release #{RELEASE}'s asset was replaced; read upstream before re-pinning ZIP_SHA256"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "release #{RELEASE} zip sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
