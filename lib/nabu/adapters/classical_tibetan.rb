# frozen_string_literal: true

require_relative "conllu_parser"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # The Classical Tibetan Corpus (tibetan-nlp/classical-tibetan-corpus):
    # five Classical Tibetan texts in CoNLL-U with a LEMMA on every token,
    # UPOS + UD features converted from the SOAS tagset ("No information
    # was lost in this process" — upstream README), and the verb-argument
    # relations annotated by hand in BRAT under the AHRC project
    # "Lexicography in Motion" (2017–2020). The library's first Classical
    # Tibetan lemma layer. A thin composition of the shared ConlluParser —
    # the old-tibetan mold (same upstream organisation, same file shape).
    #
    # == The five texts (upstream README metadata tables) and what is new
    #
    #   bu_ston       Bu ston's History of Buddhism, composed 1322   10,155 sentences / 90,199 tokens
    #   marpa         The life of Marpa, composed 1505               4,905 / 47,807
    #   mdzangs_blun  Sutra of the Wise and the Foolish (Toh 341),   10,520 / 119,676
    #                 translated into Tibetan ca. 9th/10th century
    #   mila          The life of Milarepa, completed 1488           1,965 / 60,537
    #   taranatha     Tāranātha's History of Buddhism in India, 1608 6,467 / 79,132
    #
    # (census of the v1.0 tree, 2026-12-24: 34,012 sentences / 397,351
    # tokens.) The first four are the SOAS "Tibetan in Digital
    # Communication" texts the library already holds as `soas-tibetan`
    # (4 documents, 991 page-lines, 318,230 form|tag tokens there against
    # 318,219 here — the same tokenization, which carries no lemma); this
    # source re-holds them at sentence grain WITH the lemma, feature and
    # relation layers, and says so in each document's "same_text"
    # metadata. Tāranātha is new text. POS on the four SOAS texts is the
    # hand-tagged gold; Tāranātha "was machine-tagged between 2017-2020"
    # (README) — each document's "pos_tagging" says which.
    #
    # == Identity
    #
    #   document urn  urn:nabu:classical-tibetan:<text id>    (upstream's Text ID)
    #   sibling urn   urn:nabu:classical-tibetan:<text id>-en
    #   passage urn   <document-urn>:<page>:<first token id>  (…:mila:011a:T1)
    #
    # sent_ids are `<text id>:<page>:<brat token id>` (unique per file; the
    # page is the woodblock folio side); the citation hook strips the
    # redundant `<text id>:` prefix. Language `xct` for all five (the
    # soas-tibetan ruling): not `bo` (modern), not `otb` (Dunhuang).
    #
    # == The layers, honestly labeled
    #
    # Lemmas are assigned by LOOKUP: "Use the word + part-of-speech as the
    # key. Then look the key up in `nonverbs-with-lemmas.txt` … `verbs-with-
    # lemmas.txt`" (archive/README.md); nothing upstream says they were
    # checked by hand → the registry row pins `lemma_tier: silver`. In the
    # v1.0 CoNLL-U every token carries one lemma (no `_`, no candidate list
    # in MISC — counted 2026-12-24). Lemmas ride verbatim, `√` marks and
    # all (དུ་√case, ནས་√cv: upstream's own marking of grammatical
    # morphemes). The relation layer is sparse by design: verbs' arguments
    # only, everything else `0 root`.
    #
    # == The English (-en siblings)
    #
    # mila carries Quintman's English on every sentence (`# text_en`,
    # 1,965). marpa and mdzangs_blun carry theirs only in the
    # `<text id>-translated.conllu` renderings (181 and 55 blocks), whose
    # blocks run over one or more of the plain file's sentences; each
    # block's sent_id is the sent_id of the first sentence it covers
    # (verified for all 236), so its English pairs with that sentence by
    # identical citation suffix (the coarse-anchor shape). bu_ston and
    # taranatha have no English upstream: their -en refs skip by rule.
    #
    # == Grains upstream serves, and which are documents
    #
    # Accepted: conllu/<text id>.conllu (5 → 5 documents) and the English
    # comment lanes (→ 3 -en documents). Rejected by rule, counted in
    # discovery_skips: the two -translated files' Tibetan side (the same
    # tokens again, at page grain), the brat/ standoff pages (1,450 page
    # .txt files with their .ann — the annotation tool's working copy,
    # "only provided for completeness"), and the three lemma lookup
    # tables (lexicon data, kept in canonical for a lexicon lane).
    # Reconciliation: upstream's README lists five texts; 5 accepted.
    #
    # == License (read 2026-12-24)
    #
    # The GitHub README's per-text metadata tables (commit ef1be0a,
    # 2021-06-30), on all five texts: "| Licensing | Creative Commons
    # Attribution 4.0 International License (CC-BY) |". The repository
    # carries no LICENSE file; the Zenodo record 4727108 (v1.0, the tree as
    # of 2021-03-19, before the tables) says only "Other (Open)" — so the
    # fetch takes the GitHub repository, whose README states the licence.
    # Cite Edward Garrett, Nathan Hill, Samyo Rode, Nikolai Solmsdorf and
    # Sonam Wangyal (the README's citation line); the English is Quintman
    # 2010 (Milarepa), the Nalanda Translation Committee 1982 (Marpa) and
    # Frye 1981 (the Sutra), aligned by Sonam Wangyal.
    class ClassicalTibetan < Nabu::Adapter
      REPO_URL = "https://github.com/tibetan-nlp/classical-tibetan-corpus"

      MANIFEST = Nabu::SourceManifest.new(
        id: "classical-tibetan",
        name: "Classical Tibetan Corpus — five texts lemmatized and annotated (tibetan-nlp)",
        license: "CC BY 4.0 (the repository README's per-text metadata tables: \"Licensing | " \
                 "Creative Commons Attribution 4.0 International License (CC-BY)\"; the Zenodo " \
                 "record 4727108 says 'Other (Open)'). Cite Edward Garrett, Nathan Hill, Samyo " \
                 "Rode, Nikolai Solmsdorf and Sonam Wangyal; AHRC projects Tibetan in Digital " \
                 "Communication and Lexicography in Motion",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "conllu"
      )

      CONLLU_DIR = "conllu"
      BRAT_DIR = "brat"
      README = "README.md"
      TRANSLATED_SUFFIX = "-translated"
      LANGUAGE = "xct"
      TRANSLATION_LANGUAGE = "eng"
      URN_PREFIX = "urn:nabu:classical-tibetan:"
      TRANSLATION_SUFFIX = "-en"

      # The held soas-tibetan documents carrying the same text in the same
      # tokenization (soas-tibetan's stems drop upstream's underscores).
      SAME_TEXT = {
        "bu_ston" => "urn:nabu:soas-tibetan:buston",
        "marpa" => "urn:nabu:soas-tibetan:marpa",
        "mdzangs_blun" => "urn:nabu:soas-tibetan:mdzangsblun",
        "mila" => "urn:nabu:soas-tibetan:mila"
      }.freeze

      # "With the exception of ཏཱ་ར་ནཱ་ཐ, which was machine-tagged between
      # 2017-2020, the above texts were part-of-speech tagged by human
      # beings" (README).
      MACHINE_TAGGED = %w[taranatha].freeze

      # Upstream's own unknown marks in the metadata tables: no claim.
      NO_VALUE = ["(?)", "Unknown", "No", ""].freeze

      # The annotator's notes date each text in one of two phrasings.
      YEAR_NOTE = /\b(?:Composed|Completed) in (\d{3,4})\./
      CENTURY_PAIR_NOTE = %r{[^.]*?\bca\. (\d{1,2})\./(\d{1,2})\. century\.}

      def self.manifest
        MANIFEST
      end

      # +translations+: when true (the registry posture), discover also
      # yields one -en ref per text.
      def initialize(translations: false)
        super()
        @translations = translations
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        document_refs(workdir).each(&block)
      end

      def discovery_skips(workdir)
        translated = Dir.glob(File.join(workdir, CONLLU_DIR, "*#{TRANSLATED_SUFFIX}.conllu")).size
        brat = Dir.glob(File.join(workdir, BRAT_DIR, "*", "*.txt")).size
        tables = Dir.glob(File.join(workdir, "{archive/,}*-with-lemmas.txt")).size
        DiscoverySkips.new(
          skipped_by_rule: translated + brat + tables,
          notes: [
            "#{translated} -translated renderings (the same tokens at page grain; their English is read)",
            "#{brat} brat standoff pages (the annotation tool's working copy)",
            "#{tables} lemma lookup tables (lexicon data, not text)"
          ]
        )
      end

      def parse(document_ref)
        if document_ref.metadata["kind"] == "translation"
          parse_translation(document_ref)
        else
          parse_original(document_ref)
        end
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      # Whole-repo git fetch (architecture §8).
      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      private

      def repo_url
        REPO_URL
      end

      def document_refs(workdir)
        Dir.glob(File.join(workdir, CONLLU_DIR, "*.conllu")).reject { |path| translated?(path) }
                                                            .flat_map { |path| refs_for(path) }.sort_by(&:id)
      end

      def refs_for(path)
        stem = File.basename(path, ".conllu")
        urn = "#{URN_PREFIX}#{stem}"
        refs = [Nabu::DocumentRef.new(source_id: manifest.id, id: urn,
                                      path: File.expand_path(path), metadata: {})]
        return refs unless @translations

        translated = File.join(File.dirname(path), "#{stem}#{TRANSLATED_SUFFIX}.conllu")
        refs << Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{urn}#{TRANSLATION_SUFFIX}",
          path: File.expand_path(File.exist?(translated) ? translated : path),
          metadata: { "kind" => "translation", "text_id" => stem }
        )
      end

      def translated?(path)
        File.basename(path, ".conllu").end_with?(TRANSLATED_SUFFIX)
      end

      def parse_original(document_ref)
        stem = File.basename(document_ref.path, ".conllu")
        table = readme_tables(document_ref.path).fetch(stem, {})
        ConlluParser.new.parse(
          document_ref.path, urn: document_ref.id, language: LANGUAGE,
                             title: table["Title (eng)"] || stem,
                             metadata: original_metadata(stem, table),
                             citation: ->(sent_id) { sent_id.delete_prefix("#{stem}:") }
        )
      end

      def original_metadata(stem, table)
        {
          "text_id" => stem,
          "title_bod" => value(table, "Title (bod)"),
          "author" => value(table, "Author"),
          "genre" => value(table, "Genre"),
          "region" => value(table, "Region"),
          "date" => composition_date(value(table, "Annotator's notes")),
          "annotator_notes" => value(table, "Annotator's notes"),
          "tagged_by" => value(table, "Tagging"),
          "annotated_by" => value(table, "Annotation"),
          "pos_tagging" => MACHINE_TAGGED.include?(stem) ? "machine" : "hand",
          "same_text" => SAME_TEXT[stem]
        }.compact
      end

      # The annotator's note's composition date as a year envelope, class
      # composition; a note without one of the two phrasings dates nothing.
      def composition_date(note)
        return nil if note.nil?

        if (match = YEAR_NOTE.match(note))
          year = Integer(match[1], 10)
          { "not_before" => year, "not_after" => year, "raw" => match[0], "class" => "composition" }
        elsif (match = CENTURY_PAIR_NOTE.match(note))
          { "not_before" => ((Integer(match[1], 10) - 1) * 100) + 1,
            "not_after" => Integer(match[2], 10) * 100,
            "raw" => match[0].strip, "class" => "composition" }
        end
      end

      def parse_translation(document_ref)
        stem = document_ref.metadata.fetch("text_id")
        table = readme_tables(document_ref.path).fetch(stem, {})
        document = Nabu::Document.new(
          urn: document_ref.id, language: TRANSLATION_LANGUAGE,
          title: "#{table['Title (eng)'] || stem} (English translation)",
          canonical_path: document_ref.path,
          metadata: { "kind" => "translation", "text_id" => stem,
                      "translator" => value(table, "Translation"),
                      "translation_source" => value(table, "Source (eng)"),
                      "aligned_by" => value(table, "Alignment") }.compact
        )
        append_translations(document, document_ref)
        if document.empty?
          raise DocumentSkipped.new("#{document_ref.path}: no text_en lane upstream",
                                    reason: "no text_en translation lane")
        end

        document
      end

      def append_translations(document, document_ref)
        prefix = "#{File.basename(document_ref.path, '.conllu')}:"
        sequence = 0
        each_translated_block(document_ref.path) do |sent_id, text_en|
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{sent_id.delete_prefix(prefix)}",
            language: TRANSLATION_LANGUAGE, text: Nabu::Normalize.nfc(text_en),
            annotations: {}, sequence: sequence
          )
          sequence += 1
        end
      end

      # Stream the comment lanes only: yield [sent_id, text_en] for each
      # block carrying both.
      def each_translated_block(path)
        sent_id = text_en = nil
        SourceRead.utf8_lines(path, label: "classical-tibetan") do |raw|
          line = raw.chomp
          if line.empty?
            yield sent_id, text_en if sent_id && text_en
            sent_id = text_en = nil
          elsif (found = comment_value(line, "sent_id"))
            sent_id = found
          elsif (found = comment_value(line, "text_en"))
            text_en = found
          end
        end
        yield sent_id, text_en if sent_id && text_en
      end

      def comment_value(line, key)
        match = line.match(/\A#\s?#{Regexp.escape(key)}\s*=\s*(.*)\z/)
        found = match && match[1].strip
        found unless found.nil? || found.empty?
      end

      # The README's "| Key | Value |" tables, keyed by their Text ID row:
      # {text id => {key => value}}. The README sits at the tree's root, one
      # level above conllu/. A tree without one yields {} (titles fall back
      # to the text id; nothing is dated).
      def readme_tables(conllu_path)
        readme = File.join(File.dirname(conllu_path, 2), README)
        return {} unless File.file?(readme)

        tables = []
        current = nil
        SourceRead.utf8_lines(readme, label: "classical-tibetan README") do |line|
          row = table_row(line)
          if row.nil?
            current = nil
          elsif row.first == "Key"
            current = {}
            tables << current
          elsif current && !row.first.start_with?("---")
            current[row.first] = Nabu::Normalize.nfc(row.last)
          end
        end
        tables.to_h { |table| [table["Text ID"], table] }.reject { |id, _| id.nil? }
      end

      def table_row(line)
        stripped = line.strip
        return nil unless stripped.start_with?("|") && stripped.end_with?("|")

        cells = stripped[1..-2].split("|", 2).map(&:strip)
        cells.size == 2 ? cells : nil
      end

      def value(table, key)
        found = table[key]
        NO_VALUE.include?(found.to_s.strip) ? nil : found.strip
      end
    end
  end
end
