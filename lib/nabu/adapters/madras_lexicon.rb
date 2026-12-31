# frozen_string_literal: true

require_relative "madras_lexicon_parser"
require_relative "../fetch/git_fetch"

module Nabu
  module Adapters
    # The Tamil Lexicon of the University of Madras (சென்னைப் பல்கலைக்கழகத்
    # தமிழ்ப் பேரகராதி, 1924–1936; six volumes and a supplement) as the
    # Tamil-script dictionary shelf `madras-lexicon`, from a third person's
    # copy on GitHub (github.com/ThaniThamizhAkarathiKalanjiyam/
    # TamilLexiconDictionary, "Unofficial realease", "Copyleft by
    # Pitchaimuthu M"): the Digital South Asia Library's database of the
    # Lexicon (dsal.uchicago.edu/dictionaries/tamil-lex), one file per
    # headword. Taken whole and kept as the copy has it: the canonical tree
    # is the clone, never edited; the parser corrects nothing
    # (MadrasLexiconParser).
    #
    # == Delivery grains (census of master, 2026-12-30, commit 00ad68c4)
    #
    # - docs/<headword> — 107,450 entry files, no extension (38.7 MB):
    #   TAKEN, one entry each, entry id = the file name.
    # - README.md — the copier's four lines: skipped by rule.
    #
    # Reconciliation: neither the copy nor the Digital South Asia Library's
    # front page states an entry count. Every one of the 107,450 files opens
    # with the Lexicon's title, a headword and the separator (census of the
    # clone), so all mint; a file that does not is skipped by rule with its
    # name.
    #
    # THIS COPY KEEPS ONE ENTRY PER SPELLING. The file name is the headword,
    # so where the printed Lexicon has homographs the copy holds only one of
    # them: ஆறு holds "Front, entrance, as of a house" (not 'river', not
    # 'six'), படி "A measure of 34 palam", அடி "A herb", இடி "Ram,
    # he-goat" (not 'thunder'). No other file or directory carries the rest
    # (the tree is README.md and docs/ only), and just 14 file names keep a
    # homograph digit (தீவகம்1, தீவகம்2). A lower bound of the loss, from
    # the copy's own cross-references: they cite homograph numbers ("See
    # சாகரம்2") up to 2 or more for 1,454 spellings held as one file, which
    # implies at least 6,326 printed entries absent. The shelf holds
    # 107,450 entries; the loss is upstream's and is not repaired here.
    #
    # == Fetch
    #
    # Whole clone of the default branch through GitFetch (one 25.6 MB pack;
    # the copy has not changed since 2022-02-13). sync_policy manual.
    class MadrasLexicon < Nabu::Adapter
      REPO_URL = "https://github.com/ThaniThamizhAkarathiKalanjiyam/TamilLexiconDictionary"
      DOCS = "docs"
      README = "README.md"
      DICTIONARY_SLUG = "madras-lexicon"
      TITLE = "Tamil Lexicon (University of Madras, 1924–1936) — the Digital South Asia Library text"

      MANIFEST = Nabu::SourceManifest.new(
        id: DICTIONARY_SLUG,
        name: "Tamil Lexicon of the University of Madras (1924–1936), from a copy of the Digital South Asia " \
              "Library's text",
        license: "CC BY-NC-ND 2.0 — the Digital South Asia Library's Tamil Lexicon page " \
                 "(dsal.uchicago.edu/dictionaries/tamil-lex, read 2026-12-30): \"This work is licensed under a " \
                 "Creative Commons License.\", linking creativecommons.org/licenses/by-nc-nd/2.0/; the copy's " \
                 "README: \"Copyleft by Pitchaimuthu M\". Held non-commercially and unaltered (the canonical " \
                 "tree is the clone; entries keep the copy's text line for line).",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "madras-lexicon-md",
        credit: "Tamil Lexicon, University of Madras (1924–1936); the database of the Digital South Asia " \
                "Library, University of Chicago (dsal.uchicago.edu); copy by Pitchaimuthu M " \
                "(github.com/ThaniThamizhAkarathiKalanjiyam)."
      )

      def self.manifest = MANIFEST

      # Entries, not passages (architecture §11).
      def self.content_kind = :dictionary

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        docs = File.join(workdir, DOCS)
        return unless File.directory?(docs)

        yield Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{DOCS}", path: File.expand_path(docs),
          metadata: { "dictionary" => DICTIONARY_SLUG }
        )
      end

      def discovery_skips(workdir)
        notes = []
        if File.file?(File.join(workdir, README))
          notes << "#{README}: skipped by rule — the copier's README (title, \"Unofficial realease\", " \
                   "\"Copyleft by Pitchaimuthu M\"), no entry"
        end
        docs = File.join(workdir, DOCS)
        entry_names(docs).each do |name|
          reason = MadrasLexiconParser.malformed(head_lines(File.join(docs, name)))
          notes << "#{DOCS}/#{name}: skipped by rule — #{reason}" if reason
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size, unrecognized: 0, notes: notes)
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(slug: DICTIONARY_SLUG, language: MadrasLexiconParser::LANGUAGE,
                                                title: TITLE, canonical_path: document_ref.path)
        parser = MadrasLexiconParser.new
        entry_names(document_ref.path).each do |name|
          entry = parser.entry(File.join(document_ref.path, name), name: Normalize.nfc(name))
          document << entry if entry.is_a?(Nabu::DictionaryEntry)
        end
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "madras-lexicon: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      private

      # The entry files, in byte order of their (NFC) names.
      def entry_names(docs)
        return [] unless File.directory?(docs)

        Dir.children(docs).reject { |name| name.start_with?(".") }
                          .select { |name| File.file?(File.join(docs, name)) }.sort
      end

      def head_lines(path)
        SourceRead.binary_file(path) { |file| file.read(4096) }.to_s.force_encoding(Encoding::UTF_8).scrub
                  .split("\n").first(3).map { |line| line.delete("\r") }
      end

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL
    end
  end
end
