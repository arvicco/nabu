# frozen_string_literal: true

require "json"

require_relative "source_read"
require_relative "../normalize"

module Nabu
  module Adapters
    # arukh — Nathan ben Jehiel of Rome, Sefer he-Arukh (ספר הערוך, finished
    # 1101), the first great dictionary of the Talmud and the Midrash, in
    # the text of Alexander Kohut's Aruch Completum (Vienna 1878–92), as
    # read from the scans and translated into English in the Open Seforim
    # project (github.com/openseforim/arukh, ed. Ezra Brand). Upstream gives
    # Nathan's entries with Benjamin Mussafia's additions in place and
    # Kohut's short source references; Kohut's own entries, etymologies and
    # notes are left out.
    #
    # == Text quality
    #
    # Hebrew: "read from the scan (data/he/part-NN.he.txt), with the OCR text
    # as a draft and Sefaria's text (a 19th-century popular print) as a
    # second witness. Spelling and abbreviations as printed." English: made
    # by a language model (upstream names it), "directed and reviewed by Ezra Brand (data/en/).
    # Close and literal." — every part translated by one model pass and
    # reviewed by a second (README, read 2026-12-26). Both stated on the
    # shelf and in every entry body's English heading.
    #
    # == Delivery grains (the repo, read 2026-12-26)
    #
    # data/he/part-NN.he.txt (298 parts, Nathan's Hebrew, one paragraph per
    # entry, each entry opening with its headword in <<…>>) and
    # data/en/part-NN.en.txt (the English, paragraph for paragraph) — TAKEN:
    # one entry per headword paragraph, its English paragraph and the
    # part's ⚠-notes (data/en/part-NN.notes.json) in the body. Paragraphs
    # without a headword — the letter headings (# אות …), the closing rhymes
    # and the closing poems (part 298) — are SKIPPED BY RULE as entries and
    # counted (132 on 2026-12-26). The {page:lNNNN} marks are the scan
    # leaves (archive.org set) the entry stands on: annotation "leaves".
    #
    # Reconciliation (dry parse 2026-12-26, commit 70485823): 8,373 entries.
    # The README's per-letter counts (it gives none for ו and ז) agree
    # letter for letter except ח (431 there, 430 parsed) and ס (446, 444);
    # every paragraph of those parts without a headword is a letter heading
    # or a closing rhyme, so the residue of 3 is in the README's counting.
    # Not fetched (the sparse cone): docs/scans/ (3,093 page
    # images), data/seg/ (the sentence alignment), data/sefaria/ (the row
    # map to Sefaria's text), data/sources/, the review notes and scripts.
    #
    # == Language
    #
    # heb: the headwords are the Talmud's and the Midrash's words —
    # Aramaic, Hebrew, and Greek, Latin and Persian loans — which upstream
    # does not label one by one; the explanatory prose is Nathan's medieval
    # Hebrew. Stored heb, declared coarse (the lect posture).
    #
    # == License
    #
    # "Texts and translation: CC BY-SA 4.0." (README, verbatim; LICENSE the
    # CC BY-SA 4.0 legal code) → attribution. Kohut's edition is public
    # domain.
    class Arukh < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "arukh",
        name: "Nathan of Rome, Sefer he-Arukh (Kohut's text) with English translation — Open Seforim",
        license: "CC BY-SA 4.0 (README, verbatim: \"Texts and translation: CC BY-SA 4.0.\"); Kohut's Aruch " \
                 "Completum (Vienna 1878–92) public domain",
        license_class: "attribution",
        upstream_url: "https://github.com/openseforim/arukh",
        parser_family: "arukh-parts",
        credit: "Nathan ben Jehiel, Sefer he-Arukh, Kohut's text, Hebrew read from the scans and English " \
                "translation, ed. Ezra Brand, Open Seforim, CC BY-SA 4.0"
      )

      DICTIONARY_SLUG = "arukh"
      LANGUAGE = "heb"
      TITLE = "Sefer he-Arukh (Nathan of Rome, 1101; Kohut's text) — the Talmud dictionary, with English"
      SPARSE_PATHS = ["/data/he/", "/data/en/", "/README.md", "/LICENSE"].freeze
      HE_DIR = File.join("data", "he")
      EN_DIR = File.join("data", "en")
      PART = /\Apart-(\d+)\.he\.txt\z/
      HEADWORD = /<<(.+?)>>/
      PAGE_MARK = /\{page:l(\d+)\}\s*/
      NOTE_MARK = /⚠(\d+)/
      ENGLISH_HEAD = "English (a language-model translation, directed and reviewed by Ezra Brand):"

      def self.manifest = MANIFEST

      # Entries, not passages (architecture §11).
      def self.content_kind = :dictionary

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: manifest.upstream_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        dir = File.join(workdir, HE_DIR)
        return if part_paths(dir).empty?

        yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{HE_DIR}",
                                    path: File.expand_path(dir), metadata: { "dictionary" => DICTIONARY_SLUG })
      end

      def discovery_skips(workdir)
        dir = File.join(workdir, HE_DIR)
        skipped = part_paths(dir).sum { |path| paragraphs(path).count { |paragraph| !paragraph.match?(HEADWORD) } }
        notes = if skipped.positive?
                  ["#{skipped} paragraph(s) without a headword (letter headings, closing " \
                   "rhymes and poems, continuations) — not entries"]
                else
                  []
                end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: 0, notes: notes)
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        en_dir = File.join(File.dirname(document_ref.path, 2), EN_DIR)
        part_paths(document_ref.path).each do |path|
          part = Integer(File.basename(path)[PART, 1], 10)
          entries_of(path, en_dir, part).each { |entry| document << entry }
        end
        document
      end

      private

      def part_paths(dir)
        parts = Dir.glob(File.join(dir, "part-*.he.txt")).select { |path| File.basename(path).match?(PART) }
        parts.sort_by { |path| Integer(File.basename(path)[PART, 1], 10) }
      end

      # Blank-line-separated paragraphs, stripped, NFC.
      def paragraphs(path)
        text = SourceRead.utf8_file(path, label: manifest.id)
        text.split(/\n[ \t]*\n/).map { |paragraph| Nabu::Normalize.nfc(paragraph.strip) }.reject(&:empty?)
      end

      def entries_of(path, en_dir, part)
        hebrew = paragraphs(path)
        english_path = File.join(en_dir, format("part-%02d.en.txt", part))
        english = File.file?(english_path) ? paragraphs(english_path) : []
        if english.size != hebrew.size
          raise Nabu::ParseError, "arukh: part #{part}: #{hebrew.size} Hebrew paragraphs, #{english.size} English"
        end

        notes = notes_of(File.join(en_dir, format("part-%02d.notes.json", part)))
        counts = Hash.new(0)
        hebrew.each_with_index.filter_map do |paragraph, index|
          next unless (headword = paragraph[HEADWORD, 1])

          build_entry(part, index, headword, paragraph, english[index], notes, counts)
        end
      end

      def notes_of(path)
        return {} unless File.file?(path)

        JSON.parse(SourceRead.utf8_file(path, label: manifest.id))
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "arukh: #{path}: #{e.message}"
      end

      def build_entry(part, index, headword, hebrew, english, notes, counts)
        display = Nabu::Normalize.nfc(headword.strip)
        bare = display.gsub(/[֑-ׇ]/, "")
        counts[bare] += 1
        id = "#{format('%03d', part)}:#{bare}#{":#{counts[bare]}" if counts[bare] > 1}"
        Nabu::DictionaryEntry.new(
          entry_id: id, key_raw: display, language: LANGUAGE, headword: display,
          headword_folded: Nabu::Normalize.search_form(display, language: LANGUAGE),
          gloss: nil, body: body(hebrew, english, notes),
          annotations: { "part" => part.to_s, "paragraph" => (index + 1).to_s,
                         "leaves" => hebrew.scan(PAGE_MARK).flatten.join(" ") }.reject { |_, v| v.empty? }
        )
      end

      def body(hebrew, english, notes)
        lines = [hebrew.gsub(PAGE_MARK, "")]
        lines << "#{ENGLISH_HEAD}\n#{english}"
        english.scan(NOTE_MARK).flatten.uniq.each do |key|
          note = notes[key] or next
          lines << "⚠#{key} #{note['he']}: #{note['note']}"
        end
        Nabu::Normalize.nfc(lines.join("\n\n"))
      end
    end
  end
end
