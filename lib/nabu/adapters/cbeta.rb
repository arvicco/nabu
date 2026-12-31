# frozen_string_literal: true

require_relative "cbeta_tei_parser"
require_relative "hyangchal"

module Nabu
  module Adapters
    # The CBETA adapter (P33-2; sino-survey lanes SINO-D/E): the Chinese
    # Buddhist Electronic Text Archive's TEI P5 corpus from
    # github.com/cbeta-org/xml-p5, scoped to fifteen Category A canons: the two
    # central ones — T (Taishō Tripiṭaka 大正新脩大藏經, vols 1–85) and X
    # (Xuzangjing 卍新纂大日本續藏經, vols 1–88) — plus K (the Koreana-only
    # residue, P108-7), J (嘉興大藏經, the Ming–Qing Jiaxing canon) and N
    # (漢譯南傳大藏經, the Yuan Heng Temple Chinese translation of the Pāli
    # Tipiṭaka) — P126 — plus the ten historical canons of the copyright
    # page's 歷代藏經補輯 group (P140, below).
    #
    # == The historical canons (master dbdea41 "CBETA 2026.R2", censused
    #    2026-10-21 from upstream's own git tree + a full parse of every file)
    #
    # The copyright page lists, under Category A 歷代藏經補輯, 《嘉興大藏經》
    # (J, held), 《房山石經》、《趙城金藏》、《永樂北藏》等等 and
    # 「國家圖書館善本佛典」. The "等等" covers the remaining historical
    # canon editions upstream serves; the core grant (「本資料庫未特別說明處
    # 皆採用」CC BY-NC-SA 4.0) covers them in any case, and every file
    # carries the header grant (re-verified at parse). Per canon — files /
    # MB / documents / print-line passages (all files parse; 0 errors):
    #
    #   A 趙城金藏 (Jin)                     12 /  7.6 /  12 /  46,426
    #   C 中華大藏經 (Zhonghua)               12 / 14.7 /  12 /  74,618
    #   D 國家圖書館善本佛典 (NCL rare books) 64 / 42.7 /  64 / 217,672
    #   F 房山石經 (Fangshan stone sutras)    27 /  8.5 /  27 /  26,293
    #   G 佛教大藏經 (Fojiao)                 69 / 18.8 /  69 / 121,059
    #   L 乾隆大藏經 (Qianlong)               26 / 25.3 /  26 / 198,826
    #   M 卍正藏經 (Manji)                     1 /  1.2 /   1 /   9,155
    #   P 永樂北藏 (Northern Yongle)          20 / 16.8 /  20 / 119,486
    #   S 宋藏遺珍 (Songzang yizhen)           2 /  0.4 /   2 /   2,808
    #   U 洪武南藏 (Southern Hongwu)           3 /  2.4 /   3 /  20,434
    #   total                               236 / 138.4 / 236 / 836,777
    #
    # Upstream serves only the texts NOT already read through T/X (the
    # Koreana pattern): the vol dirs are sparse (A 10 of 121 vols, P 15 of
    # 200). All lzh; no witness edition, no new element — the held family
    # parses them unchanged. 176 of 236 bylines carry a seat; 157 band
    # (唐/宋/明/清/元/遼/隋/東晉/劉宋/民國/朝鮮 — all period_bands rows) and
    # 日本 ×19 is a place seat that bands nothing, as in T.
    #
    # Still out (skipped by rule, censused): the modern compilations of
    # 近代新編文獻 — B 大藏經補編 (204 files), GA 中國佛寺史志彙刊 (58), GB
    # 中國佛寺志叢刊 (2), I 北朝佛教石刻拓片百品 (101), ZW 藏外佛教文獻
    # (202), ZS 正史佛教資料類編 (1) — and CC CBETA 選集 (6), a modern
    # selection the copyright page does not name: a separate scope decision.
    #
    # == J + N census (master dbdea41 "CBETA 2026.R2", 2026-09-05)
    #
    # J = 26 vol dirs (J01, J07, J10, J15, J19–J40) / 287 files / 105.2 MB
    # (none > 5 MB, max 2.4 MB J34nB311); stems J<vol>n<A|B><nnn> (A×3,
    # B×284), 285 distinct works. N = 70 vol dirs / 83 files / 56.3 MB
    # (max 1.4 MB N60n0029); 38 works, the long ones split one file per
    # volume (N01n0001 + N02n0001 …), each file its own document. Both
    # carry the T/X header grant verbatim, own-siglum lb streams only (no
    # witness editions), stand-off <back> apparatus — the held family
    # parses them unchanged. N alone adds <ref cRef="PTS.…"/> Pāli page
    # anchors (see the parser).
    #
    # == Repo census (master 2b8ab8d "CBETA 2026.R1", 2026-05-10; ~1.2 GB)
    #
    # canons.json declares 29 canons; 26 ship as top-level dirs (Q/R/Z are
    # apparatus-witness editions with no dir). Layout
    # <canon>/<canon><vol>/<canon><vol>n<work>.xml, pure XML:
    # T = 2,471 files / 815.9 MB (27 files > 5 MB, max 17.2 MB T25n1509);
    # X = 1,236 files / 645.1 MB (7 > 5 MB, max 9.0 MB X04n0223);
    # schema/ = cbeta-p5.rnc + .rng (508 KB); canons.json 6 KB.
    #
    # == THE CANON-LEVEL LICENSE GATE (cbeta.org/copyright, read 2026-07-20)
    #
    # CBETA's 版權宣告 splits the corpus at CANON grain (the Sefaria
    # precedent). Category A ("類別 A：隨本站以創用 CC 條款共同開放之文獻" —
    # T, X, J, N and the other listed canons) is released, verbatim: 「除下方
    # 「二、底本來源與授權分類」中特別註明不適用之文獻外，本資料庫未特別說明處皆
    # 採用「Creative Commons 姓名標示-非商業性-相同方式分享 4.0 國際授權條款」
    # 釋出。」 (CC BY-NC-SA 4.0), corroborated per file by the availability
    # header (CbetaTeiParser::AVAILABILITY_GRANT, re-verified at every
    # parse) → license_class "nc": local research use, served locally
    # with its license label, never redistributed.
    #
    # Category B ("類別 B：不屬於創用 CC 條款授權之文獻" — distribution
    # rights only, NOT CC) is NEVER ingested. The named list, verbatim from
    # the copyright page, IS the CATEGORY_B constant below; #discover
    # refuses LOUDLY (FetchError) if any of those canon dirs ever appears in
    # the workdir, and the fetch cone never asks for them (Category B list
    # re-read unchanged 2026-10-14 and 2026-10-21). Category A canons
    # beyond the scope (B, GA, GB, I, ZW, ZS, CC) are skipped by rule,
    # censused in discovery_skips, a future scope decision.
    #
    # == Identity (FROZEN minting)
    #
    # urn = urn:nabu:cbeta:<filename stem> — upstream's own stable id
    # (T85n2884 = canon T, vol 85, work No. 2884; the stem regex is the
    # gate). Passage urns append the print-line citation (see the parser).
    # Trimmed fixtures carry a suffixed stem (T01n0001-xu, N44n0021-xu), so
    # fixture urns never collide with corpus urns (the SARIT rule).
    #
    # == fetch (GitFetch sparse cone)
    #
    # The flat top-level canon layout takes a sparse cone cleanly:
    # SPARSE_CONE = the 15 scope canon dirs + canons.json + schema/ ≈ 1.74
    # GiB working tree (T 859 MB + X 679 MB + K 38 MB + J 105 MB + N 56 MB +
    # the ten historical canons 138 MB at 2026.R2) instead of the full
    # 26-canon checkout —
    # and the cone is ALSO the Category B firewall: excluded dirs are never
    # materialized. Shared non-destructive path (attic + mass-deletion
    # breaker). Upstream ships dated releases (2026.R1) → sync_policy
    # manual; a fresh cone lands the current release.
    #
    # == Overlap honesty (SuttaCentral lzh, measured 2026-07-20 — nothing
    #    promised)
    #
    # SuttaCentral's 272 root/lzh/sct documents are RE-EDITED Taishō texts
    # ("SuttaCentral Taisho", CC0) — provenance-distinct witnesses of the
    # same works, NEVER deduped against this source. Measured against the
    # synced suttacentral canonical tree: all 272 map onto SEVEN Taishō
    # numbers, every one present in T — 207 docs carry the number in their
    # own uid (t765.* ×140 → T17n0765, t1536.* ×33 → T26n1536, t1537.* ×22
    # → T26n1537, t1548.* ×12 → T28n1548) and 65 map via SuttaCentral's own
    # documented Āgama correspondences (ma ×15 → T01n0026, sa ×49 →
    # T02n0099, ea19 ×1 → T02n0125). Reference edges are a future producer
    # decision, not minted here.
    class Cbeta < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "cbeta",
        name: "CBETA — Chinese Buddhist Electronic Text Archive (Taishō, Xuzangjing, Koreana, " \
              "Jiaxing, Nanchuan + the historical canon editions; TEI P5)",
        license: "CC BY-NC-SA 4.0 — cbeta.org/copyright Category A verbatim: 「Creative Commons " \
                 "姓名標示-非商業性-相同方式分享 4.0 國際授權條款」; per-file header: \"Available for " \
                 "non-commercial use when distributed with this header intact.\"",
        license_class: "nc",
        upstream_url: "https://github.com/cbeta-org/xml-p5",
        parser_family: "cbeta-tei"
      )

      # This phase's ingest scope: the two central canons (owner-widened).
      # P108-7 (the scope-widening remainder, ruled next-in-line): + K —
      # the Tripiṭaka Koreana texts WITHOUT Taishō parallels (Category A
      # like T/X; upstream holds just 6 volume dirs / 10 XMLs — the
      # Koreana-only residue, everything else already reads through T).
      # P126: + J (嘉興大藏經, the Ming–Qing Jiaxing canon — Category A
      # 「《嘉興大藏經》（新文豐出版公司）第一冊至第四十冊」; censused
      # 26 vol dirs / 287 XMLs / 105 MB at 2026.R2, Literary Chinese, lzh)
      # and N (漢譯南傳大藏經, Yuan Heng Temple edition — Category A
      # 「《漢譯南傳大藏經》（元亨寺 ©）第一冊至第七十冊」; 70 vol dirs /
      # 83 XMLs / 56 MB — a modern CHINESE translation of the Pāli
      # Tipiṭaka, cmn, see CbetaTeiParser::CANON_LANGUAGES). Copyright page
      # re-read 2026-10-14: Category A/B lists unchanged but for the
      # widening's own two rows already present.
      # P140: + the 歷代藏經補輯 historical canons — A 趙城金藏, C 中華藏,
      # D 國圖善本佛典, F 房山石經, G 佛教大藏經, L 乾隆藏, M 卍正藏, P 永樂北藏,
      # S 宋藏遺珍, U 洪武南藏 (census in the class note; copyright page
      # re-read 2026-10-21, Category A/B lists unchanged).
      CANONS = %w[T X K J N A C D F G L M P S U].freeze

      # Category B, verbatim from cbeta.org/copyright (類別 B：不屬於創用 CC
      # 條款授權之文獻 — read 2026-07-20): canon dir code → named corpus.
      # NEVER ingested; #discover refuses on sight, the fetch cone never
      # asks. Test-pinned.
      CATEGORY_B = {
        "Y" => "印順法師佛學著作集（印順文教基金會 ©）",
        "LC" => "呂澂佛學著作集（呂應中等 ©）",
        "TX" => "太虛大師全書（印順文教基金會 ©）",
        "YP" => "演培法師全集（演培法師全集出版委員會 ©）"
      }.freeze

      # The sparse checkout cone (P26-0 GitFetch mechanics): scope canons +
      # the canon registry + the RelaxNG schema. ≈1.74 GiB of working tree
      # at 2026.R2 (J + N added ≈161 MB, the historical canons ≈138 MB);
      # everything else — including every
      # Category B dir — is never materialized. GitFetch widens an existing
      # checkout's cone on the next pull (widen_sparse_cone!).
      SPARSE_CONE = (CANONS.map { |canon| "#{canon}/" } + ["canons.json", "schema/"]).freeze

      # Upstream's own filename grammar: <canon><vol>n<work>.xml
      # (T85n2884, X01n0001, T85n2917A). The stem IS the document id.
      STEM = /\A(?<canon>[A-Z]{1,2})(?<vol>\d{2,3})n(?<work>.+)\z/

      def self.manifest
        MANIFEST
      end

      # Parallel replay (audited): #parse streams one juan file through a
      # fresh CbetaTeiParser — no state crosses refs.
      def self.parallel_parse? = true

      # Walk the scope canon dirs (<workdir>/T/T01/*.xml …), one ref per
      # file, sorted by urn — after refusing any Category B canon dir
      # LOUDLY. Pure filename walk: no file is opened (breaker-friendly);
      # titles are captured at parse.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        refuse_category_b!(workdir)
        document_refs(workdir).each(&block)
      end

      # Non-scope Category A canon dirs (B, GA, ZW, … — a future scope
      # decision) are skipped by rule; an xml under a scope canon whose stem defies
      # upstream's own grammar is unrecognized, loudly (P11-7).
      def discovery_skips(workdir)
        skipped = out_of_scope_files(workdir).size
        strays = stray_files(workdir)
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: skipped, unrecognized: strays.size,
          notes: strays.map { |path| "unrecognized filename stem: #{path}" }
        )
      end

      # The hyangchal posture (Hyangchal): the fourteen hyangga of the
      # Samguk yusa (T49n2039) are written in hyangchal — Korean in Chinese
      # characters — and their print lines are restaged as Old Korean (oko);
      # every other document passes through unchanged.
      def parse(document_ref)
        document = CbetaTeiParser.new.parse(
          document_ref.path,
          urn: document_ref.id,
          canon: document_ref.metadata["canon"]
        )
        Hyangchal.restage(document)
      end

      # Clone or non-destructively pull the sparse cone (attic +
      # mass-deletion breaker). No network in tests: exercised against a
      # local fixture repo.
      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_CONE)
      end

      private

      # Split out so fetch tests can point a singleton at a local git
      # tmpdir (the house pattern).
      def repo_url
        manifest.upstream_url
      end

      # The canon-dir refusal — the Category B gate's last line of defense
      # behind the sparse cone. Loud (aborts the sync), never silent.
      def refuse_category_b!(workdir)
        present = CATEGORY_B.keys.select { |code| Dir.exist?(File.join(workdir, code)) }
        return if present.empty?

        names = present.map { |code| "#{code} = #{CATEGORY_B[code]}" }.join(", ")
        raise FetchError, "#{manifest.id}: Category B canon dir(s) present in #{workdir}: #{names} — " \
                          "cbeta.org/copyright 類別 B is not CC-licensed and is never ingested"
      end

      def document_refs(workdir)
        scope_files(workdir).filter_map do |path|
          stem = File.basename(path, ".xml")
          match = STEM.match(stem)
          next unless match

          Nabu::DocumentRef.new(
            source_id: manifest.id,
            id: "urn:nabu:cbeta:#{stem}",
            path: File.expand_path(path),
            metadata: { "canon" => match[:canon], "vol" => match[:vol], "work" => match[:work] }
          )
        end.sort_by(&:id)
      end

      def scope_files(workdir)
        CANONS.flat_map { |canon| Dir.glob(File.join(workdir, canon, "*", "*.xml")) }
      end

      def stray_files(workdir)
        scope_files(workdir).reject { |path| STEM.match?(File.basename(path, ".xml")) }
      end

      # xml files under top-level canon dirs outside the scope. Category B
      # dirs are excluded here too: their presence is a refusal (#discover
      # raises), never a benign skip census line.
      def out_of_scope_files(workdir)
        out_of_scope = Dir.children(workdir).sort.select do |entry|
          Dir.exist?(File.join(workdir, entry)) && !CANONS.include?(entry) &&
            !CATEGORY_B.key?(entry) && entry != Nabu::Adapter::ATTIC_DIRNAME && entry != "schema"
        end
        out_of_scope.flat_map { |entry| Dir.glob(File.join(workdir, entry, "**", "*.xml")) }
      end
    end
  end
end
