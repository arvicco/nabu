# frozen_string_literal: true

require_relative "../fetch/git_fetch"

module Nabu
  module Adapters
    # The Hachidaishū — the first eight imperial anthologies of waka
    # (Kokinshū c. 905 to Shinkokinshū 1205) — as the hand-annotated token
    # table of the Hachidaishu Classical Japanese Poetic Vocabulary Dataset
    # (Hilofumi Yamamoto and Bor Hodošček, v1.0.1, 2024; github.com/yamagen/
    # hachidaishu, tag v1.0.1; Zenodo 10.5281/zenodo.14001396). Every poem
    # is cut into words by hand, each word given its lemma in kanji and kana,
    # its inflected form, a ChaSen (IPAdic) part of speech and one or more
    # classes of the Bunruigoihyō thesaurus (Yamamoto 2007, 2009).
    #
    # == Licence (read first-hand 2026-12-24)
    #
    # The Zenodo record's licence field reads "cc-by-4.0" (Creative Commons
    # Attribution 4.0 International); the repository carries no LICENSE
    # file and its README states none. The TEI file the release also ships
    # (not read here) states "CC BY-SA 4.0" in its own header — a licence
    # for that conversion. The table this adapter reads is the record's
    # CC BY 4.0 → attribution, crediting the authors and citing the DOI.
    #
    # == Delivery grains (the release tree)
    #
    # - hachidai.db — the token table (UTF-8, space-separated, nine columns:
    #   anthology:poem:serial, row type, Bunruigoihyō class, ChaSen POS
    #   number, surface, lemma kanji, lemma kana, inflected kanji, inflected
    #   kana). TAKEN: one document per anthology, one passage per poem.
    # - hachidaishu.xml (TEI) and hachidaishu.jsonl — SKIPPED BY RULE: a
    #   conversion of the same table whose IPAdic tags were mapped to UniDic
    #   and UD automatically, which keeps one class per word.
    # - hachidaishu.py, dictionaryconverter.py and two notebooks — SKIPPED
    #   BY RULE: the authors' code. README.md — prose, skipped by rule.
    # The fetch is a sparse clone of hachidai.db and README.md alone.
    #
    # == Rows → tokens
    #
    # Consecutive rows sharing a serial id are one word. Its first A (single), B
    # (compound) or D (compound proper name) row gives the token; further
    # A/B/D rows of the same serial (A10, A20 …: another sense) add their
    # Bunruigoihyō class to "semantic"; C and E rows (a compound's parts)
    # follow their B/D row and become its "parts", never running words.
    #
    # Upstream marks variant readings inline with rows of class BG-16
    # (POS 77): a bare ＊ before the span that varies, then, after the
    # poem, the variant — opened by "＊N" (N words), a second bare ＊, or a
    # "＊…" note — and closed by イ (異本) or a source note (後撰△). The
    # passage text is the main reading with the marks dropped; everything
    # from the variant's opening mark on rides verbatim as "variant"
    # (marks and readings, space-separated). 〈 〉 around a repeated phrase
    # are dropped and the words kept. Census of the whole table
    # (2026-12-24): 560 poems carry marks; 557 have a variant tail
    # (3,292 rows), one has no variant span the marks name (Shinkokinshū
    # 1510: a lone ＊ and a final イ) — its words all stay in the text and
    # "variant_unresolved" says so.
    #
    # Place names — the IPAdic 名詞-固有名詞-地域 parts of speech, single
    # or D compounds — ride as the passage's "places" mentions (value the
    # lemma, form the surface): names inside a poem, never a findspot.
    #
    # Reconciliation: the TEI header advertises 8 anthologies, 9,499 poems
    # and 159,835 morphemes; the table holds 211,352 rows over 159,835
    # serial ids in 9,499 poems (Kokinshū 1,111, Gosenshū 1,426, Shūishū
    # 1,351, Goshūishū 1,219, Kin'yōshū 712, Shikashū 413, Senzaishū 1,286,
    # Shinkokinshū 1,981) → 8 documents, 9,499 passages, 155,923 running
    # tokens (the serial ids less 1,790 marks and the variant tails'
    # words; Kokinshū 101 repeats serials 0004/0005 out of order, and a
    # word is a run of consecutive rows, so its 16 words all count), 5,747
    # of them compounds with parts, and 2,253 place mentions.
    # Poems are numbered as upstream numbers them, the Shinpen kokka taikan
    # numbering (Kokinshū 2 is the held kokubunken kokin:n2, a different
    # witness).
    class Hachidaishu < Nabu::Adapter
      REPO_URL = "https://github.com/yamagen/hachidaishu"
      RELEASE_TAG = "v1.0.1" # 2024-10-28, commit d4c7739105e82310a626fadeca0aeec4fc9d9699
      TABLE = "hachidai.db"
      SPARSE_PATHS = ["/#{TABLE}", "/README.md"].freeze
      LANGUAGE = "jpn"
      SKIPPED = {
        "hachidaishu.xml" => "the TEI conversion of the same table (POS mapped to UniDic and UD automatically)",
        "hachidaishu.jsonl" => "the flat conversion of the TEI file",
        "hachidaishu.py" => "the authors' reader code",
        "dictionaryconverter.py" => "the authors' POS mapping code",
        "Hachidaishu_Vocabulary_Dataset_Examples.ipynb" => "the authors' notebook",
        "Hachidaishu_WLSP_TEI_Conversion.ipynb" => "the authors' notebook",
        "README.md" => "the repository's prose"
      }.freeze

      # Upstream's anthology ids (README: "01..Kokinshu, 02..Gosenshu, …")
      # → [urn stem, upstream name, Japanese title, romanized title].
      ANTHOLOGIES = {
        "01" => %w[kokinshu Kokinshu 古今和歌集 Kokinshū],
        "02" => %w[gosenshu Gosenshu 後撰和歌集 Gosenshū],
        "03" => %w[shuishu Shuishu 拾遺和歌集 Shūishū],
        "04" => %w[goshuishu Goshuishu 後拾遺和歌集 Goshūishū],
        "05" => %w[kinyoshu Kin'yoshu 金葉和歌集 Kin'yōshū],
        "06" => %w[shikashu Shikashu 詞花和歌集 Shikashū],
        "07" => %w[senzaishu Senzaishu 千載和歌集 Senzaishū],
        "08" => %w[shinkokinshu Shinkokinshu 新古今和歌集 Shinkokinshū]
      }.freeze

      # The ChaSen IPAdic POS numbers the table uses → the IPAdic POS name
      # (upstream's own table, dictionaryconverter.py chasenid2pos).
      POS = {
        "00" => "？", "01" => "名詞", "02" => "名詞-一般", "03" => "名詞-固有名詞",
        "04" => "名詞-固有名詞-一般", "05" => "名詞-固有名詞-人名", "06" => "名詞-固有名詞-人名-一般",
        "07" => "名詞-固有名詞-人名-姓", "08" => "名詞-固有名詞-人名-名", "09" => "名詞-固有名詞-組織",
        "10" => "名詞-固有名詞-地域", "11" => "名詞-固有名詞-地域-一般", "12" => "名詞-固有名詞-地域-国",
        "13" => "名詞-代名詞", "14" => "名詞-代名詞-一般", "15" => "名詞-代名詞-縮約",
        "16" => "名詞-副詞可能", "17" => "名詞-サ変接続", "18" => "名詞-形容動詞語幹", "19" => "名詞-数",
        "20" => "名詞-非自立", "21" => "名詞-非自立-一般", "22" => "名詞-非自立-副詞可能",
        "23" => "名詞-非自立-助動詞語幹", "24" => "名詞-非自立-形容動詞語幹", "25" => "名詞-特殊-",
        "26" => "名詞-特殊-助動詞語幹", "27" => "名詞-接尾", "28" => "名詞-接尾-一般", "29" => "名詞-接尾-人名",
        "30" => "名詞-接尾-地域", "31" => "名詞-接尾-サ変接続", "32" => "名詞-接尾-助動詞語幹",
        "33" => "名詞-接尾-形容動詞語幹", "34" => "名詞-接尾-副詞可能", "35" => "名詞-接尾-助数詞",
        "36" => "名詞-接尾-特殊", "37" => "名詞-接続詞的", "38" => "名詞-動詞非自立的",
        "39" => "名詞-引用文字列", "40" => "名詞-ナイ形容詞語幹", "41" => "接頭詞", "42" => "接頭詞-名詞接続",
        "43" => "接頭詞-動詞接続", "44" => "接頭詞-形容詞接続", "45" => "接頭詞-数接続", "46" => "動詞",
        "47" => "動詞-自立", "48" => "動詞-非自立", "49" => "動詞-接尾", "50" => "形容詞", "51" => "形容詞-自立",
        "52" => "形容詞-非自立", "53" => "形容詞-接尾", "54" => "副詞", "55" => "副詞-一般",
        "56" => "副詞-助詞類接続", "57" => "連体詞", "58" => "接続詞", "59" => "助詞", "60" => "助詞-格助詞",
        "61" => "助詞-格助詞-一般", "62" => "助詞-格助詞-引用", "63" => "助詞-格助詞-連語",
        "64" => "助詞-接続助詞", "65" => "助詞-係助詞", "66" => "助詞-副助詞", "67" => "助詞-間投助詞",
        "68" => "助詞-並立助詞", "69" => "助詞-終助詞", "70" => "助詞-副助詞／並立助詞／終助詞",
        "71" => "助詞-連体化", "72" => "助詞-副詞化", "73" => "助詞-特殊", "74" => "助動詞", "75" => "感動詞",
        "76" => "記号", "77" => "記号-一般", "78" => "記号-句点", "79" => "記号-読点", "80" => "記号-空白",
        "81" => "記号-アルファベット", "82" => "記号-括弧開", "83" => "記号-括弧閉", "84" => "その他",
        "85" => "その他-間投", "86" => "フィラー", "87" => "非言語音", "88" => "語断片", "89" => "未知語"
      }.freeze
      PLACE_POS = %w[10 11 12].freeze
      MARK_CLASS = "BG-16"
      BARE_MARK = "＊"
      UNRESOLVED_MARK = "イ"

      Row = Data.define(:serial, :type, :semantic, :pos_id, :form, :lemma, :lemma_reading, :inflected,
                        :inflected_reading) do
        def head? = %w[A B D].include?(type[0])
        def mark? = semantic.start_with?(MARK_CLASS)
      end

      MANIFEST = Nabu::SourceManifest.new(
        id: "hachidaishu",
        name: "Hachidaishū — the eight imperial waka anthologies (Hachidaishu Vocabulary Dataset)",
        license: "CC BY 4.0 (the Zenodo record's licence field, cc-by-4.0). Hilofumi Yamamoto and " \
                 "Bor Hodošček, Hachidaishu Classical Japanese Poetic Vocabulary Dataset, v1.0.1 " \
                 "(2024), doi:10.5281/zenodo.14001396",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "hachidaishu-db"
      )

      def self.manifest
        MANIFEST
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, TABLE)
        return unless File.file?(path)

        ids = anthology_ids(path)
        ANTHOLOGIES.each do |id, (stem, name, _title, _roman)|
          next unless ids.include?(id)

          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "urn:nabu:#{manifest.id}:#{stem}",
                                      path: File.expand_path(path),
                                      metadata: { "anthology_id" => id, "anthology" => name })
        end
      end

      def discovery_skips(workdir)
        names = Dir.exist?(workdir) ? Dir.children(workdir).select { |name| File.file?(File.join(workdir, name)) } : []
        notes = []
        unrecognized = 0
        names.sort.each do |name|
          next if name == TABLE

          if (why = SKIPPED[name])
            notes << "#{name}: skipped by rule (#{why})"
          else
            unrecognized += 1
            notes << "#{name}: unrecognized"
          end
        end
        DiscoverySkips.new(skipped_by_rule: notes.size - unrecognized, unrecognized: unrecognized, notes: notes)
      end

      def parse(document_ref)
        id = document_ref.metadata.fetch("anthology_id")
        _stem, name, title, roman = ANTHOLOGIES.fetch(id)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path, title: "#{title} (#{roman})",
          metadata: { "anthology_id" => id, "anthology" => name, "anthology_title" => title }
        )
        poems(document_ref.path, id).each do |number, rows|
          document << poem_passage(document, number, rows)
        end
        raise ParseError, "#{document_ref.id}: the table holds no poem of anthology #{id}" if document.empty?

        document
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   ref: RELEASE_TAG, sparse: SPARSE_PATHS)
      end

      private

      def anthology_ids(path)
        File.foreach(path, encoding: "UTF-8").each_with_object(Set.new) { |line, ids| ids << line[0, 2] }
      end

      # { poem number => [Row …] } for one anthology, in table order.
      def poems(path, id)
        prefix = "#{id}:"
        grouped = {}
        File.foreach(path, encoding: "UTF-8").with_index(1) do |line, lineno|
          next unless line.start_with?(prefix)

          row = row(line, path, lineno)
          (grouped[Integer(line[3, 6], 10)] ||= []) << row
        end
        grouped
      end

      def row(line, path, lineno)
        raise ParseError, "#{path}:#{lineno}: not UTF-8" unless line.valid_encoding?

        cells = line.split
        raise ParseError, "#{path}:#{lineno}: #{cells.size} columns, expected 9" unless cells.size == 9

        key, type, semantic, pos_id, *forms = cells
        Row.new(serial: key.split(":").last, type: type, semantic: semantic, pos_id: pos_id,
                **%i[form lemma lemma_reading inflected inflected_reading].zip(forms.map { Normalize.nfc(_1) }).to_h)
      end

      def poem_passage(document, number, rows)
        words = words(rows)
        tail = tail_start(words)
        main = tail ? words[0...tail] : words
        tokens = main.reject { |word| word[:head].mark? }.map { |word| token(word) }
        annotations = { "poem" => number, "tokens" => tokens }
        annotations["variant"] = variant(words[tail..]) if tail
        annotations["variant_unresolved"] = true if main.any? { |word| word[:head].form == UNRESOLVED_MARK }
        places = tokens.select { |token| PLACE_POS.include?(token["pos_id"]) }
                       .map { |token| { "value" => token["lemma"], "form" => token["form"] } }
        annotations["places"] = places unless places.empty?
        Nabu::Passage.new(urn: "#{document.urn}:#{number}", language: LANGUAGE,
                          text: tokens.map { |token| token["form"] }.join,
                          sequence: document.size + 1, annotations: annotations)
      end

      # One word per serial id: its head row, the classes of its other
      # head rows, and the part rows that follow the first head.
      def words(rows)
        rows.chunk_while { |a, b| a.serial == b.serial }.map do |group|
          heads = group.select(&:head?)
          head = heads.first || group.first
          parts = group.drop_while { |row| !row.equal?(head) }.drop(1).take_while { |row| !row.head? }
          { head: head, semantic: heads.map(&:semantic).uniq, parts: parts }
        end
      end

      # The index of the word that opens the variant tail: the first mark
      # carrying more than the bare ＊ (＊４, ＊イニナシ), else the second bare
      # ＊; nil when the marks open none.
      def tail_start(words)
        marks = words.each_index.select { |index| words[index][:head].mark? }
        forms = marks.to_h { |index| [index, words[index][:head].form] }
        opener = marks.find { |index| forms[index].start_with?(BARE_MARK) && forms[index] != BARE_MARK }
        opener || marks.select { |index| forms[index] == BARE_MARK }[1]
      end

      # The tail verbatim: each mark on its own, the readings between them
      # joined, space-separated (＊４ うへけん人の イ).
      def variant(words)
        words.chunk_while { |a, b| !a[:head].mark? && !b[:head].mark? }
             .map { |run| run.map { |word| word[:head].form }.join }.join(" ")
      end

      def token(word)
        hash = part(word[:head])
        hash["semantic"] = word[:semantic]
        return hash if word[:parts].empty?

        hash["parts"] = word[:parts].map { |row| part(row).merge("semantic" => [row.semantic]) }
        hash
      end

      def part(row)
        { "form" => row.form, "lemma" => row.lemma, "lemma_reading" => row.lemma_reading,
          "inflected" => row.inflected, "inflected_reading" => row.inflected_reading,
          "pos" => POS.fetch(row.pos_id) { raise ParseError, "unknown ChaSen POS number #{row.pos_id}" },
          "pos_id" => row.pos_id }
      end

      # Seam for tests (the house local-git pattern).
      def repo_url
        REPO_URL
      end
    end
  end
end
