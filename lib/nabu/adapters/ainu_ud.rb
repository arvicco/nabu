# frozen_string_literal: true

require_relative "conllu_parser"
require_relative "source_read"
require_relative "../normalize"

module Nabu
  module Adapters
    # Universal Dependencies for Ainu (github.com/KoichiYasuoka/UD-Ainu;
    # Koichi Yasuoka, Kyoto University): Ainu texts of 1875–2024 annotated
    # in Universal Dependencies — lemma, UPOS, a Japanese XPOS (名詞,
    # 自動詞, 人称接辞 …), a basic dependency tree. Ainu is a language
    # isolate of Hokkaido, Sakhalin and the Kurils; these are the library's
    # first Ainu TEXTS (beside two Ainu dictionaries). A thin composition
    # of the shared ConlluParser (the old-nubian-ud mold), git-fetched.
    #
    # == Shape (censused 2026-12-28, upstream HEAD 16e578aa, 2026-03-27)
    #
    # Six CoNLL-U files at the repository root, one work (or one series)
    # each — the train/test suffix is UD's split label, not a division of
    # any work: no work is spread over two files, so documents follow the
    # works directly and no split has to be reconciled back.
    #
    #   ain_kanazawa-ud-train.conllu  Jimbo Kotora & Kanazawa Shōzaburō,
    #     アイヌ會話字典 (Tokyo: Kinkōdō, 1898) — 3,884 entries / 17,725
    #     words, Latin script; each entry a Japanese headword or phrase
    #     (`# text_ja`, 3,867 — 17 phrases follow their headword bare) and
    #     its Ainu (`# text`); `# page` 278 (pp. 1–278), `# title` 44 (the
    #     kana sections ア, イ …). No `# sent_id` at all.
    #   ain_syos-ud-test.conllu  Chiri Yukie, アイヌ神謠集 (Tokyo: Kyōdo
    #     kenkyūsha, 1923) — 103 sentences / 2,382 words, Latin script, of
    #     three of the book's thirteen kamuy yukar (1, the owl god's song
    #     "Shirokanipe ranran pishkan", 64 sentences; 6, 27; 10, 12);
    #     sent_id SYOS_<song>_<lines>; Chiri's printed lines ride as
    #     `# text_ain` and her own Japanese translation as `# text_ja`
    #     (344 lines each). One stray block holds only an empty `# text =`
    #     (between SYOS_10_23-28 and SYOS_10_28-29): no sentence, dropped.
    #   ain_kagake-ud-test.conllu  五倫名義解 in Ainu, Kaga family documents
    #     (加賀家文書館, K3-21) — 76 sentences / 1,858 words in KATAKANA
    #     (with the odd kanji: 子 for ne, 五倫), sent_id Gorin<n>-<m>; each
    #     with the Japanese original it renders (`# text_ja`). Six
    #     text-less blocks carry the work title and the five relationship
    #     headings (父子有親 …): they become each following sentence's
    #     `section`.
    #   ain_cyrillic-ud-test.conllu  M. M. Dobrotvorsky, Аинско-русский
    #     словарь, appendix p. 90 (Kazan, 1875) — 8 sentences / 64 words in
    #     CYRILLIC (lemmas in Latin); no sent_id. The registry records
    #     Dobrotvorsky as a witness of Sakhalin Ainu: the document carries
    #     the `dialect` facet "Sakhalin Ainu" for the lect rule.
    #   ain_nam-ud-test.conllu  nine publications of the National Ainu
    #     Museum (Shiraoi) and one Tokyo exhibition catalogue, 2020–2024 —
    #     253 blocks / 1,890 words in katakana with the Ainu small kana
    #     (ㇰ ㇷ゚ ㇻ …); 120 blocks annotated, 133 carry the Ainu text only
    #     (no token lines — passages without tokens); no sent_id; one
    #     block holds two `# text` lines (a missing blank line upstream):
    #     the two sentences ride as one passage, joined by a space. Each
    #     publication opens with its own `# doc` line → ONE DOCUMENT PER
    #     PUBLICATION, cited by its date (urn …:nam-2020-03-31).
    #   ja_syos-ud-test.conllu  REJECTED by rule: Chiri's Japanese
    #     translation of songs 6 and 10 parsed as Japanese (41 sentences) —
    #     the same Japanese lines already ride as translations on the Ainu
    #     passages.
    #
    # Upstream's own count: the README lists exactly these files (the
    # five Ainu treebanks and the Japanese one); 5 files accepted → 13
    # documents (kanazawa, syos, kagake, dobrotvorsky + 9 museum
    # publications), 1 skipped by rule. doc/ (the viewers, the Gorin
    # source texts in ain/ja .txt) and editor/ (annotation tooling) are
    # not treebank files and are never read.
    #
    # == Passage citations
    #
    # Upstream's sent_id where the file has one (syos, kagake). Where it
    # has none, the id is minted from upstream's own `# page`: "<page>.<n>",
    # the n-th sentence on that page (kanazawa "1.1" = p. 1, entry 1;
    # Dobrotvorsky "90.3"); a museum publication without page marks counts
    # from its start ("1", "2" …). Stable across parses: the counts follow
    # upstream's block order.
    #
    # == Annotations
    #
    # tokens (ConlluParser; gold lemma tier — Yasuoka's hand-checked
    # annotation, nothing marks the columns as a tagger's output);
    # translations {"text_ja" => …} (the Japanese lines joined without a
    # separator, as Japanese is written); text_ain (Chiri's printed Ainu
    # lines, an array); page; section (kanazawa's kana section, kagake's
    # relationship heading). Upstream writes the kanji 神 as the
    # compatibility form U+FA19 in the syos/kanazawa Japanese: NFC at the
    # boundary folds it to U+795E, here as everywhere (tokens included).
    #
    # == License
    #
    # LICENSE.txt is the full text of "Attribution-ShareAlike 4.0
    # International" (GitHub's licence field CC-BY-SA-4.0) → attribution.
    class AinuUd < Nabu::Adapter
      REPO_URL = "https://github.com/KoichiYasuoka/UD-Ainu"
      SLUG = "ainu-ud"
      URN_PREFIX = "urn:nabu:ainu-ud:"
      LANGUAGE = "ain"
      NAM_FILE = "ain_nam-ud-test.conllu"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Universal Dependencies for Ainu (Koichi Yasuoka)",
        license: "CC BY-SA 4.0 — the repository's LICENSE.txt is the full text of \"Attribution-ShareAlike " \
                 "4.0 International\". Cite: Koichi Yasuoka, UD-Ainu (github.com/KoichiYasuoka/UD-Ainu).",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "conllu"
      )

      # The single-work files: stem → the document's fixed metadata.
      WORKS = {
        "ain_kanazawa-ud-train.conllu" => {
          "stem" => "kanazawa", "split" => "train", "script" => "Latn",
          "title" => "Ainu Conversation Dictionary (アイヌ會話字典; Jimbo & Kanazawa, 1898)",
          "genre" => "conversation dictionary", "place" => "Tokyo",
          "date" => { "not_before" => 1898, "not_after" => 1898, "class" => "composition",
                      "raw" => "神保小虎, 金澤庄三郞: アイヌ會話字典, 東京: 金港堂書籍, 1898 — the dictionary's " \
                               "publication year (upstream's # doc line)" }
        },
        "ain_syos-ud-test.conllu" => {
          "stem" => "syos", "split" => "test", "script" => "Latn",
          "title" => "Ainu Shin'yōshū (アイヌ神謠集; Chiri Yukie, 1923)",
          "genre" => "kamuy yukar", "place" => "Tokyo",
          "date" => { "not_before" => 1923, "not_after" => 1923, "class" => "composition",
                      "raw" => "知里幸惠: アイヌ神謠集, 東京: 郷土研究社, 1923 — Chiri Yukie's written text of the " \
                               "songs and her translation, published 1923 (upstream's # doc line); the " \
                               "songs themselves are older oral tradition, undated" }
        },
        "ain_kagake-ud-test.conllu" => {
          "stem" => "kagake", "split" => "test", "script" => "Kana",
          "title" => "Gorin meigi-kai in Ainu (五倫名義解, Kaga family documents K3-21)",
          "genre" => "moral primer",
          "date" => { "not_before" => 1801, "not_after" => 1900, "class" => "artifact",
                      "raw" => "五倫名義解(アイヌ語訳), 加賀家文書館, K3-21 — a manuscript of the Kaga family " \
                               "documents (the papers of the family's Ainu interpreters, 19th century); " \
                               "the repository gives no year, so the band is the century" }
        },
        "ain_cyrillic-ud-test.conllu" => {
          "stem" => "dobrotvorsky", "split" => "test", "script" => "Cyrl",
          "title" => "Ainu–Russian Dictionary, appendix texts (Аинско-русский словарь; Dobrotvorsky, 1875)",
          "genre" => "dictionary appendix texts", "place" => "Kazan",
          "facets" => { "dialect" => "Sakhalin Ainu" },
          "date" => { "not_before" => 1875, "not_after" => 1875, "class" => "composition",
                      "raw" => "М. М. Добротворский: Аинско-русский словарь, приложенія, Казань, 1875 — the " \
                               "dictionary's publication year (upstream's # doc line); recorded on Sakhalin" }
        }
      }.freeze

      # The museum publications' shared metadata; title, date and place
      # come from each publication's own # doc line.
      NAM = { "split" => "test", "script" => "Kana", "genre" => "museum publication" }.freeze

      # "<title>, <place>: <publisher>, <YYYY>年<M>月[<D>日]"
      NAM_DOC = Regexp.new('\A(?<title>.+), (?<place>[^,:]+): (?<publisher>[^,]+), ' \
                           '(?<year>\d{4})年(?<month>\d{1,2})月(?:(?<day>\d{1,2})日)?\z')
      NAM_PLACES = { "白老" => "Shiraoi", "東京" => "Tokyo" }.freeze

      SKIPPED = {
        "ja_syos-ud-test.conllu" => "Chiri Yukie's Japanese translation of songs 6 and 10 parsed as Japanese — " \
                                    "the same Japanese lines ride as translations (text_ja) on the Ainu passages"
      }.freeze

      def self.manifest = MANIFEST

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        WORKS.each do |file, spec|
          path = File.join(workdir, file)
          next unless File.file?(path)

          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{spec['stem']}",
                                      path: File.expand_path(path), metadata: {})
        end
        nam = File.join(workdir, NAM_FILE)
        return unless File.file?(nam)

        doc_lines(nam).each do |doc|
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{nam_stem(doc)}",
                                      path: File.expand_path(nam), metadata: {})
        end
      end

      def discovery_skips(workdir)
        files = Dir.exist?(workdir) ? Dir.children(workdir).grep(/\.conllu\z/).sort : []
        others = files - WORKS.keys - [NAM_FILE]
        known, unknown = others.partition { |name| SKIPPED.key?(name) }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: known.size, unrecognized: unknown.size,
          notes: known.map { |name| "#{name}: skipped by rule — #{SKIPPED.fetch(name)}" } +
                 unknown.map { |name| "#{name}: unrecognized — a treebank file this adapter does not know, review" }
        )
      end

      def parse(document_ref)
        path = document_ref.path
        file = File.basename(path)
        stem = document_ref.id.delete_prefix(URN_PREFIX)
        extras = {}
        if file == NAM_FILE
          doc = doc_lines(path).find { |value| nam_stem(value) == stem } ||
                raise(Nabu::ParseError, "#{path}: no publication #{stem}")
          spec = nam_spec(doc)
        else
          doc = nil
          spec = WORKS.fetch(file).merge("doc" => doc_lines(path).first)
        end
        stream = BlockStream.new(path, extras: extras, doc: doc)
        parsed = ConlluParser.new.parse(stream, urn: document_ref.id, language: LANGUAGE, title: spec["title"],
                                                canonical_path: path, metadata: metadata(file, spec))
        finish(parsed, extras)
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{path}: #{e.message}"
      end

      # Whole-repo git fetch (fetch objects → breaker → attic → ff-merge;
      # architecture §8).
      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      # One pass over a CoNLL-U file as blocks, rewritten for the parser:
      # every sentence block leaves with a `# sent_id` (upstream's, else
      # minted from the page), its `# text` (the joined text lines) and its
      # token lines verbatim; text-less blocks feed the section heading;
      # the per-sentence extras (translations, printed lines, page,
      # section) land in +extras+ keyed by sent_id. With +doc+, only the
      # blocks of that `# doc` publication pass.
      class BlockStream
        def initialize(path, extras:, doc: nil)
          @path = path
          @extras = extras
          @doc = doc
        end

        def each_line(&)
          state = { doc: nil, page: nil, section: nil, count: 0 }
          each_block do |comments, tokens|
            lines = sentence(comments, tokens, state)
            lines&.each(&)
          end
        end

        private

        def each_block
          comments = []
          tokens = []
          SourceRead.utf8_lines(@path, label: SLUG) do |raw|
            line = raw.chomp
            if line.empty?
              yield comments, tokens unless comments.empty? && tokens.empty?
              comments = []
              tokens = []
            elsif line.start_with?("#")
              key, value = line.sub(/\A#\s?/, "").split(/\s*=\s?/, 2)
              comments << [key.strip, Normalize.nfc(value.to_s.strip)]
            else
              tokens << "#{line}\n"
            end
          end
          yield comments, tokens unless comments.empty? && tokens.empty?
        end

        def values(comments, key) = comments.filter_map { |k, v| v if k == key && !v.empty? }

        def sentence(comments, tokens, state)
          if (doc = values(comments, "doc").first)
            state.merge!(doc: doc, page: nil, section: nil, count: 0)
          end
          if (page = values(comments, "page").first)
            state.merge!(page: page, count: 0)
          end
          title = values(comments, "title").first
          state[:section] = title if title
          return nil if @doc && state[:doc] != @doc

          text = values(comments, "text").join(" ")
          if tokens.empty? && text.empty?
            heading = values(comments, "text_ja").last
            state[:section] = heading if heading
            return nil
          end

          sent_id = values(comments, "sent_id").first || mint(state)
          @extras[sent_id] = extras(comments, state)
          ["# sent_id = #{sent_id}\n", "# text = #{text}\n", *tokens, "\n"]
        end

        def mint(state)
          state[:count] += 1
          state[:page] ? "#{state[:page]}.#{state[:count]}" : state[:count].to_s
        end

        def extras(comments, state)
          result = {}
          japanese = values(comments, "text_ja")
          result["translations"] = { "text_ja" => japanese.join } unless japanese.empty?
          printed = values(comments, "text_ain")
          result["text_ain"] = printed unless printed.empty?
          result["page"] = state[:page] if state[:page]
          result["section"] = state[:section] if state[:section]
          result
        end
      end
      private_constant :BlockStream

      private

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL

      # Upstream's `# doc` lines (the bibliographic line opening a work),
      # in file order.
      def doc_lines(path)
        SourceRead.utf8_lines(path, label: SLUG).filter_map do |line|
          line[/\A#\s*doc\s*=\s*(.+?)\s*\z/, 1]&.then { |value| Normalize.nfc(value) }
        end
      end

      # A publication's citation stem: its date (all nine differ).
      def nam_stem(doc)
        match = NAM_DOC.match(doc) || raise(Nabu::ParseError, "#{NAM_FILE}: unreadable # doc line #{doc.inspect}")
        parts = [match[:year], format("%02d", match[:month].to_i)]
        parts << format("%02d", match[:day].to_i) if match[:day]
        "nam-#{parts.join('-')}"
      end

      def nam_spec(doc)
        match = NAM_DOC.match(doc)
        year = match[:year].to_i
        NAM.merge(
          "title" => "#{match[:title]} (#{match[:publisher]}, #{year})",
          "place" => NAM_PLACES[match[:place]],
          "doc" => doc,
          "date" => { "not_before" => year, "not_after" => year, "class" => "composition",
                      "raw" => "#{doc} — the publication's own date (upstream's # doc line)" }
        ).compact
      end

      # The document's metadata: upstream's # doc line verbatim, the file,
      # split, script, genre, typed date, place and facets of the spec.
      def metadata(file, spec)
        spec.except("stem", "title").merge("file" => file).compact
      end

      def finish(parsed, extras)
        document = Nabu::Document.new(urn: parsed.urn, language: parsed.language, title: parsed.title,
                                      canonical_path: parsed.canonical_path,
                                      metadata: parsed.metadata)
        parsed.each do |passage|
          sent_id = passage.urn.delete_prefix("#{parsed.urn}:")
          annotations = deep_nfc(passage.annotations).merge(extras.fetch(sent_id, {}))
          document << passage.with(annotations: annotations)
        end
        document
      end

      def deep_nfc(value)
        case value
        when String then Normalize.nfc(value)
        when Hash then value.transform_values { |v| deep_nfc(v) }
        when Array then value.map { |v| deep_nfc(v) }
        else value
        end
      end
    end
  end
end
