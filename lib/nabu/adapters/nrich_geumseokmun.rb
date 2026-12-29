# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "nokogiri"
require "zlib"

require_relative "../fetch/zip_fetch"
require_relative "../fetch/wiki_fetch"
require_relative "../redirect_follow"
require_relative "../normalize"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # nrich-geumseokmun: 한국금석문 — the Korean inscriptions database of
    # the National Research Institute of Cultural Heritage (국립문화유산연구원,
    # NRICH), served on its research portal (portal.nrich.go.kr, 국가유산
    # 지식이음): some 6,600 inscribed objects from the Lelang commandery and
    # the Three Kingdoms to the colonial period — the Goguryeo royal stele of
    # King Gwanggaeto (414), the Silla stelae of Naengsu-ri, Bongpyeong-ri
    # and Jinheung's tour monuments, Goryeo epitaph tablets and monks' stupa
    # steles, and above all the Joseon tomb and spirit-path steles, merit
    # steles and memorials, with bells, mirrors, seals, roof tiles, bricks,
    # lacquerware and ceramics. For each object the portal shows its record
    # (era, date, type, material, size, find-spot, present location, the
    # composer, engraver and calligrapher, heritage designation, an
    # overview) and every transcription (판독문) it holds — often several, by
    # different scholars or editions — and every modern Korean translation
    # (해석문).
    #
    # == License (KOGL Type 1 → attribution)
    #
    # The portal's Open API page for this database (apiView.do idx=51,
    # RP_KSM) and its Data Set page (dataView.do ex_idx=51) both read
    # "공공누리 제 1유형 : 출처표시" — Korea Open Government License Type 1,
    # attribution; every API record carries its own KOGL code (USE_SCOPE),
    # 6,548 of the 6,554 records read at the 2026-12-11 census Type 1 (371),
    # five Type 4 (374, attribution + non-commercial + no derivatives) and
    # one Type 2 (372, attribution + non-commercial). The inscriptions
    # themselves are public domain; the readings and translations are the
    # institute's and its scholars' work under those terms. Credited:
    # 국립문화유산연구원 (NRICH), 한국금석문 database, beside every passage.
    #
    # == Upstream's delivery grains (census 2026-12-11)
    #
    # - the Open API, http://portal.nrich.go.kr/kor/openapi.do?idx=51 — one
    #   XML <data> record per inscription (no key, no account): ROW_NUM,
    #   KSM_IDX, the names in Korean and in characters, era code and name,
    #   date text, type, size, address, script style, composer / engraver /
    #   calligrapher, designation, overview, copyright holder, KOGL code and
    #   label, the record's page URL. Metadata only — no text. Rows are
    #   asked for by range (firstindex = the first ROW_NUM, recordcountperpage
    #   = the LAST ROW_NUM, not a page size; a 7,000-row range answers 502,
    #   ranges of ROWS_PER_REQUEST answer); over https the endpoint returns an
    #   empty XML prolog, so it is read over http. 6,557 rows at the census
    #   (ROW_NUM 1–6,557). KEPT under catalog/rows-<first>-<last>.xml as the
    #   universe and the licence record.
    # - the record page, https://portal.nrich.go.kr/kor/ksmUsrView.do?
    #   menuIdx=584&ksm_idx=<id> — TAKEN as the document: the record's
    #   metadata (dl/dt/dd), its overview, and the readings/translations
    #   table — every 판독문 and 해석문 row whole (the 15 readings of
    #   Gwanggaeto's stele included; the table is never paged), each row's
    #   pan_idx, label, reader/edition and full text with its footnotes.
    #   Stored verbatim, gzipped, as inscriptions/<ksm_idx>.html.gz. About
    #   500 KB a page, nearly all of it site navigation.
    # - the per-text viewer popup, ksmPandokView.do?ksm_idx=&pan_idx1= (and
    #   its JSON helpers ksmPandokWriter.do, ajaxPandokClob.do) — REJECTED:
    #   the same texts one at a time. A specimen on disk
    #   (inscriptions/<id>-pandok.html) is skipped by rule.
    # - the bulk "판독/해석문 다운로드" export, ksmPandokExcelDownload.do (a
    #   hidden button on the search page) — REJECTED: a 19 MB zip of two
    #   legacy binary Excel workbooks (OLE2/BIFF8, read first-hand
    #   2026-12-11: 15,336 text rows) whose inscription-name and
    #   reading/translation columns are EMPTY in every row — the texts carry
    #   no key back to their inscriptions. Never fetched.
    # - the 전체목록 list export (ksmDatasetExcelDownload.do), the rubbing and
    #   photo images, the PDF research reports and the bibliography
    #   (참고문헌) — not texts; never fetched.
    #
    # == Reconciliation (census 2026-12-11; the full crawl, 2026-12-13)
    #
    # The search page counts 6,660 inscriptions (re-read 2026-12-13); the
    # Open API serves 6,557 rows, 6,557 distinct ksm_idx. The 103 the API
    # does not list are not enumerable without paging the search page and
    # are not taken.
    #
    # The finished crawl: 6,557 = 6,556 held + 1 ledgered. The one is
    # ksm_idx 14758 (하홍도 묘갈 河弘度 墓碣, 1672, Hadong): the API lists it,
    # but its record page redirects to the portal's error page (error.do,
    # "페이지를 찾을 수 없습니다", re-checked 2026-12-13 while other records
    # answer) — ledgered no-record, and discover counts it as skipped by
    # rule. Of the 6,556 held pages, 200 hold no 판독문 row (skipped by
    # rule, counted); the other 6,356 are the inscription documents
    # (151,921 line passages). With `translations: true`, 6,123 of them
    # mint the -ko sibling (96,569 line passages): the 233 that do not hold
    # no 해석문 row or sit under a KOGL Type 2/4 code. Hence 12,479
    # documents (6,356 readings + 6,123 translations) and 248,490 passages
    # for 6,556 records: the ratio is the reading/translation pair, never
    # several documents per face or per reader (every reading of a record
    # rides one document).
    #
    # == The fetch (the paced-crawl rail, architecture §19)
    #
    # Every sync re-reads the API census in ROWS_PER_REQUEST ranges (paced
    # like the crawl) until a range comes back short; a census answering
    # no row, or fewer than CENSUS_FLOOR of the held census's, aborts before
    # anything lands. PAGE_CRAWL is one paced GET per record page in the
    # census order, SLICE pages a sync, held = inscriptions/<id>.html.gz.
    # robots.txt (read 2026-12-11) is "Allow: /" with no crawl delay; the
    # lane paces at DELAY = 5 s. Ledgered in .nrich-geumseokmun-crawl.json
    # and never re-asked: 403/404/410 ("denied"), a page that is not a
    # record page — the portal redirects an unknown id to its search page —
    # ("no-record"), a timeout after the retries ("timeout-stuck"). A 5xx
    # is the engine's unserved rule: asked once more, recorded with status
    # and date, asked again at the next sync (the old "server-error" class
    # hands its ids to that record). A held page is never re-fetched: to take a revised
    # record, delete its file.
    #
    # == Documents and passages
    #
    #   urn:nabu:nrich-geumseokmun:<ksm_idx>                 the readings
    #   urn:nabu:nrich-geumseokmun:<ksm_idx>:<pan_idx>.<k>   one line
    #   urn:nabu:nrich-geumseokmun:<ksm_idx>-ko              the translations
    #
    # The inscription document holds every 판독문 (reading) in the page's
    # order; a passage is one non-blank line of a reading, cited by the
    # reading's own pan_idx and the line's ordinal in it, so a reading added
    # or removed upstream never renumbers another. Each passage carries
    # "reader" (the scholar or edition the row names) and, where the
    # reading draws a character as an image (the portal's rare-glyph
    # images), "glyph_images" (the media ids) — the glyph itself is written
    # 〓 (U+3013, the geta mark), the text keeping its place. Text otherwise
    # VERBATIM: ▨ (an illegible character), 」 (the line-end marks some
    # readings carry), the editors' brackets and section heads ((第一面),
    # [전면]), the layout's full-width spaces inside a line.
    #
    # With the registry's `translations: true`, a record whose KOGL code is
    # Type 1 or Type 0 mints the -ko sibling: every 해석문 row, one passage
    # per non-blank line (urn …-ko:<pan_idx>.<k>), language ko. Records
    # under Types 2–4 (non-commercial / no-derivatives) keep their
    # translations out.
    #
    # == Language (labelled by what the page says a text is)
    #
    # The page labels each text 판독문 (the reading of the inscription
    # itself) or 해석문 (the modern Korean translation); it names no
    # language. A reading is the inscription's own text, read line by line
    # by its script: Literary Chinese (lzh), unless the line's Hangul
    # syllables outnumber its Han characters — the vernacular lines of the
    # few Hangul inscriptions (the warning on the 1536 tomb stele of Yi
    # Yuntak, the "불조심" fire-warning stones) — which read ko. An editor's
    # bracketed head ([전면], (第一面)) takes its reading's majority.
    # Translations are ko. The document's language is its first reading's
    # majority.
    #
    # == Dropped layers (declared)
    #
    # - Footnotes: the readings and translations carry the editors'
    #   footnotes (Gwanggaeto's stele: 141 on one reading — variant
    #   readings by other scholars); the markers and the note list are
    #   deleted from the text and counted in metadata "footnotes".
    # - The overview (개관) rides metadata "overview" (the institute's modern
    #   description), never passage text.
    #
    # == Mined axes
    #
    # - date — the page's 연대: every year it states outside parentheses
    #   (the reign-year glosses in parentheses are skipped), BCE when it
    #   says 기원전, centuries (세기) as their span, the envelope of all of
    #   them ("545~550년", "552년…, 732년 추정"); a text naming no year
    #   outside its parentheses is dated by the years and centuries its
    #   parentheses state ("웅진기(熊津期 : 475~538)", "고려 초(10세기)" —
    #   three- or four-digit years only, so a reign year never counts); a
    #   text naming none at all falls
    #   back to its era (시대) as the dynasty's conventional span (ERA_BANDS;
    #   raw says "era: <name>"). The Bronze/Iron-age and undated records
    #   stay undated.
    # - place — the find-spot (출토지) as written (a modern Korean address
    #   or site name); 미상 (unknown) places nothing. The present location
    #   (소재지) and holder (소장처) ride metadata only.
    # - kind — the record's name ends in the inscription's own genre term
    #   (신도비 spirit-path stele, 묘갈/묘표/묘비 grave steles, 묘지(명)/지석
    #   epitaph tablets, 탑비 a monk's stupa stele, 선정비/불망비/송덕비/
    #   거사비 merit steles, 정려비/효자비/열녀비 virtue memorials, 사적비/
    #   유허비 site steles, 순수비 royal tour steles …): GENRE_TERMS, the
    #   longest matching term → facet "genre", folded by config/kind_map.yml.
    #   A name ending in a bare 비 (stele) or an object word names no genre.
    # - material (재질), type (유형), era (시대), designation (지정사항) →
    #   facets; size, script style, composer / engraver / calligrapher and
    #   the KOGL record → metadata.
    class NrichGeumseokmun < Nabu::Adapter
      SLUG = "nrich-geumseokmun"
      PORTAL = "https://portal.nrich.go.kr"
      API_URL = "http://portal.nrich.go.kr/kor/openapi.do?idx=51&firstindex=%d&recordcountperpage=%d"
      PAGE_URL = "#{PORTAL}/kor/ksmUsrView.do?menuIdx=584&ksm_idx=%s".freeze
      URN_PREFIX = "urn:nabu:nrich-geumseokmun:"
      TRANSLATION_TAIL = "-ko"

      CATALOG_DIRNAME = "catalog"
      PAGES_DIRNAME = "inscriptions"
      LEDGER_FILE = ".nrich-geumseokmun-crawl.json"
      ROWS_FILE = /\Arows-(\d{5})-(\d{5})\.xml\z/
      PAGE_FILE = /\A(\d+)\.html\.gz\z/
      POPUP_FILE = /\A\d+-pandok\.html?\z/

      # const: census request size — a 7,000-row range answered 502 at the
      # census (2026-12-11), 1,000-row ranges answered in seconds; 500
      # keeps each request well inside the server's limit.
      ROWS_PER_REQUEST = 500
      # const: crawl politeness pause, not a corpus claim — robots.txt names
      # no delay; one request every five seconds, the house pace after a
      # faster crawl elsewhere was cut off (2026-12-10).
      DELAY = 5.0
      # 500 pages a slice, about 45 minutes paced: the 6,557-page census
      # takes 14 slices.
      SLICE = 500
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 5.0
      OUTAGE_RUN = 3
      STUCK = "timeout-stuck"
      SERVER_ERROR = "server-error"
      NO_RECORD = "no-record"
      CENSUS_FLOOR = 0.9
      # The page lane's declared schedule: four slices a phase (about three
      # hours paced), until a slice finds nothing to ask.
      PAGE_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "pages", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: NO_RECORD, timeout: STUCK },
        subclasses: { timeout: [SERVER_ERROR] }, unserved_from: [SERVER_ERROR],
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 4, stop_after_zero_slices: 1)
      )
      LEDGER_CLASSES = PAGE_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404, 410].freeze
      SERVER_ERRORS = (500..599).to_a.freeze
      RECORD_MARK = 'class="detail_tech'

      # The API <data> record: md_data<N> in the response's own order
      # (the specification page lists the columns alphabetically; the
      # response order, read 2026-12-11, is this one).
      API_FIELDS = {
        1 => "row_num", 2 => "ksm_idx", 3 => "name", 4 => "name_hanja", 5 => "era_code", 6 => "era",
        7 => "date_text", 8 => "type_code", 9 => "type", 10 => "size", 11 => "address", 12 => "script_style",
        13 => "composer", 14 => "engraver", 15 => "calligrapher", 16 => "designation_code",
        17 => "designation", 18 => "overview", 19 => "copyright_holder", 20 => "use_scope",
        21 => "use_scope_name", 22 => "data_link"
      }.freeze
      # KOGL codes whose terms admit a modified copy (Type 0 free use,
      # Type 1 attribution): the translations ride only under these.
      OPEN_SCOPES = %w[3396 371].freeze

      # The era (시대) as the dynasty's conventional span — the fallback
      # date when the 연대 field states no year. Signed years, BCE negative.
      # const: standard Korean historiography's dates — Lelang 108 BCE–313;
      # the Three Kingdoms by the Samguk sagi's foundation years (Silla 57
      # BCE, Goguryeo 37 BCE, Baekje 18 BCE) to their falls (660, 668;
      # Silla to the unification, 676); Gaya 42–562; Unified Silla 676–935;
      # Balhae 698–926; Goryeo 918–1392; Joseon 1392–1897; the Korean
      # Empire 1897–1910; the colonial period 1910–1945.
      ERA_BANDS = {
        "낙랑" => [-108, 313], "고구려" => [-37, 668], "백제" => [-18, 660], "신라" => [-57, 676],
        "가야" => [42, 562], "통일신라" => [676, 935], "발해" => [698, 926], "고려" => [918, 1392],
        "조선" => [1392, 1897], "대한제국" => [1897, 1910], "일제강점기" => [1910, 1945]
      }.freeze

      # The genre term a record's name ends in (class comment). Longest
      # match wins (묘지명 before 묘지, 선정비 before 비).
      GENRE_TERMS = %w[
        신도비 묘갈 묘갈명 묘표 묘비 묘비명 묘지명 묘지 지석 탑비 릉표 능표 영비
        선정비 불망비 송덕비 거사비 공덕비 청덕비 애민비 정려비 효자비 열녀비 충신비
        사적비 유허비 기적비 기념비 순수비 중수비 중건비 창건비 제단비 단비 정계비 척화비
      ].sort_by { |term| -term.length }.freeze

      LACKING = %w[미상 불명 없음 -].freeze
      EDITORIAL_HEAD = /\A[\[［〔(（【].*[\]］〕)）】]\z/
      GLYPH = "〓"
      READING = "판독문"
      TRANSLATION = "해석문"

      CREDIT = "국립문화유산연구원 (National Research Institute of Cultural Heritage), 한국금석문 database " \
               "(#{PORTAL}/kor/ksmUsrList.do?menuIdx=584)".freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "한국금석문 — Korean inscriptions (National Research Institute of Cultural Heritage)",
        license: "공공누리 제1유형 (KOGL Type 1, attribution): \"국립문화유산연구원이(가) 개방한 Open API " \
                 "개방목록 저작물은 공공누리 제 1유형 : 출처표시 조건에 따라 이용할수 있습니다\" (the Open API " \
                 "page for the inscriptions database); each record carries its own KOGL code — the few " \
                 "Type 2/4 records keep their translations out. The inscriptions are public domain. " \
                 "Credit 국립문화유산연구원 (NRICH), 한국금석문",
        license_class: "attribution",
        upstream_url: "#{PORTAL}/kor/ksmUsrList.do?menuIdx=584",
        parser_family: "nrich-ksm-html",
        credit: CREDIT
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "nrich inscription search page", zip_url: MANIFEST.upstream_url, metadata_url: nil,
          state_subdir: "", liveness_only: true
        )]
      end

      # -- the census (class methods: pure functions of the XML) -------------

      # One API range → [record Hash], the response's order. Raises
      # FetchError on a body that is not the API's XML list.
      def self.records(xml)
        doc = Nokogiri::XML(xml.to_s)
        list = doc.at_xpath("/list")
        raise Nabu::FetchError, "#{SLUG}: the API answered no <list> (#{xml.to_s[0, 60].inspect})" if list.nil?

        list.xpath("./data").map do |data|
          API_FIELDS.each_with_object({}) do |(n, key), record|
            value = data.at_xpath("./md_data#{n}")&.text.to_s.strip
            record[key] = value unless value.empty? || value == "null"
          end
        end
      end

      # A 연대 text → [not_before, not_after] or nil (class comment).
      def self.years(text)
        return nil if text.nil?

        bare = text
        bare = bare.gsub(/\([^()]*\)/, "(") while bare.match?(/\([^()]*\)/) # nested glosses, innermost first
        stated_years(bare) || glossed_years(text)
      end

      # A text naming no year outside its parentheses, dated by the years
      # its innermost parentheses state — the period's own gloss
      # ("웅진기(熊津期 : 475~538)", "고려 초(10세기)"; six live records,
      # 2026-12-28). Only years of three or four digits and centuries count
      # here: a bare one- or two-digit number in a gloss is a reign year
      # ("(인조 7)"), never a year of the era.
      def self.glossed_years(text)
        bounds = text.scan(/\(([^()]*)\)/).flatten.filter_map { |gloss| stated_years(gloss, min_year: 100) }
        bounds.empty? ? nil : bounds.flatten.minmax
      end

      # The years and centuries +text+ states, as [min, max], or nil.
      def self.stated_years(text, min_year: 1)
        bare = text
        found = []
        bare.scan(/(기원전\s*)?(\d{1,2})\s*세기/) do |bce, century|
          c = century.to_i
          found.push(*(bce ? [-(c * 100), -((c - 1) * 100) - 1] : [((c - 1) * 100) + 1, c * 100]))
        end
        bare = bare.gsub(/\d{1,2}\s*세기/, "")
        bare.scan(/(기원전\s*)?(\d{1,4})(?=\s*(?:년|\(|~|∼|$))/) do |bce, year|
          y = year.to_i
          next if y < min_year || y > 2000

          found << (bce ? -y : y)
        end
        found.empty? ? nil : found.minmax
      end

      # The genre term the record's name ends in, or nil.
      def self.genre(name)
        compact = name.to_s.gsub(/\s+/, "").sub(/[\d\-ⅠⅡⅢⅣⅤ()]+\z/, "")
        GENRE_TERMS.find { |term| compact.end_with?(term) }
      end

      # The language a reading's text is in: ko when its Hangul syllables
      # outnumber its Han characters, else lzh.
      def self.reading_language(text)
        hangul = text.scan(/\p{Hangul}/).size
        han = text.scan(/\p{Han}/).size
        hangul > han ? "ko" : "lzh"
      end

      # One reading line's language: an editor's bracketed head ([전면],
      # (第一面), ［西側面］) speaks for no language and takes the reading's;
      # any other line is read by its own script (the Hangul lines of a
      # mixed stele read ko inside a Literary Chinese reading).
      def self.line_language(line, reading)
        return reading if line.match?(EDITORIAL_HEAD)

        reading_language(line)
      end

      def initialize(translations: false, delay: DELAY, slice: SLICE, only: nil,
                     http: Nabu::ZipFetch.default_http, timeout_backoff: TIMEOUT_BACKOFF,
                     sleeper: ->(seconds) { sleep(seconds) }, user_agent: Nabu::WikiFetch::USER_AGENT)
        super()
        @translations = translations
        @delay = delay
        @slice = slice
        @only = only&.map(&:to_s)
        @http = http
        @timeout_backoff = timeout_backoff
        @sleeper = sleeper
        @user_agent = user_agent
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        census_note = refresh_census!(workdir, progress)
        crawl = page_crawl(workdir, progress: progress)
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now,
                              notes: ([census_note] + lines).join("; "))
      end

      # The chain runner's seam (rake crawl:chain): the one paced lane.
      def paced_crawls(workdir, progress: nil)
        { PAGE_CRAWL.name => page_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started on
      # a never-synced tree fetches the API census first (its paced
      # ranges, defended as #fetch defends them); a held census is left to
      # the syncs. The census note, or nil when it was held.
      def ensure_crawl_census!(workdir, progress: nil)
        return nil if census(workdir)

        refresh_census!(workdir, progress)
      end

      def page_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: PAGE_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress, sleeper: @sleeper,
          universe: -> { universe(workdir) },
          held: ->(id) { File.file?(page_path(workdir, id)) },
          fetch_one: ->(id) { fetch_page!(workdir, id) }
        )
      end

      # The held census: ksm_idx → record Hash, in ROW_NUM order; nil when
      # catalog/ holds no range.
      def census(workdir)
        files = Dir.glob(File.join(workdir, CATALOG_DIRNAME, "rows-*.xml"))
                   .select { |path| File.basename(path).match?(ROWS_FILE) }.sort
        return nil if files.empty?

        files.each_with_object({}) do |path, records|
          xml = SourceRead.utf8_file(path, label: "#{SLUG} census")
          self.class.records(xml).each { |record| records[record.fetch("ksm_idx")] ||= record }
        end
      rescue Nabu::FetchError => e
        raise Nabu::ParseError, e.message
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        scan(workdir).fetch(:refs).each(&block)
      end

      def discovery_skips(workdir)
        result = scan(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: result.fetch(:skipped).size,
                                          unrecognized: result.fetch(:unrecognized).size,
                                          notes: result.fetch(:skipped) + result.fetch(:unrecognized))
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        page = Page.new(read_page(document_ref.path))
        translation = document_ref.metadata["kind"] == "translation"
        label = translation ? TRANSLATION : READING
        texts = page.texts.select { |text| text.label == label }
        raise ParseError, "#{document_ref.path}: the page holds no #{label} row" if texts.empty?

        # The census record, NFC (the API writes compatibility ideographs —
        # 李 as U+F9E1) and without its "unknown" sentinels.
        record = document_ref.metadata.fetch("record", {}).filter_map do |key, value|
          [key, Normalize.nfc(value)] unless LACKING.include?(value)
        end.to_h
        document = Nabu::Document.new(
          urn: document_ref.id, language: translation ? "ko" : self.class.reading_language(texts.first.body),
          canonical_path: document_ref.path, title: display_title(page, record, translation),
          metadata: if translation
                      translation_metadata(page, record, document_ref.metadata["ksm_idx"])
                    else
                      document_metadata(page, record, document_ref.metadata["ksm_idx"])
                    end
        )
        texts.each { |text| add_passages(document, text, translation) }
        raise ParseError, "#{document_ref.path}: no #{label} line carries text" if document.empty?

        document
      end

      # One saved record page, read. Pure: no I/O, no network.
      class Page
        # One row of the readings/translations table.
        # +glyphs+ runs parallel to +lines+: each line's glyph-image media
        # ids in order (nil for an image carrying none).
        Text = Data.define(:pan_idx, :label, :reader, :lines, :glyphs, :footnotes) do
          def body = lines.join("\n")
        end

        # Stands in for a glyph image while the lines are cut, so a 〓 the
        # text itself carries is never mistaken for one.
        MARK = "\u{F8FF}"

        attr_reader :title, :fields, :overview, :texts

        def initialize(html)
          doc = Nokogiri::HTML(html)
          detail = doc.at_css("div.detail_tech")
          raise Nabu::ParseError, "not a record page (no detail block)" if detail.nil?

          @title = squish(detail.at_css("h3.tit")&.text)
          @fields = read_fields(detail)
          @overview = squish(doc.at_css("div.abstract p.ws_pw")&.text)
          @texts = doc.css("input[name=panDokChkBox]").filter_map { |input| read_row(input) }
        end

        private

        def read_fields(detail)
          detail.css("dl > dt").each_with_object({}) do |dt, fields|
            dd = dt.next_element
            next unless dd&.name == "dd"

            value = dd.css("button").empty? ? squish(dd.text) : nil
            fields[squish(dt.text)] = value unless value.nil? || value.empty?
          end
        end

        def read_row(input)
          row = input.ancestors("tr").first or return nil
          cells = row.xpath("./td")
          return nil if cells.size < 4

          div = cells[3].at_css("div.ksm_pan_txt_div") || cells[3]
          ids = []
          footnotes = div.css("div.footnotes li").size
          lines = flatten(div, ids).split("\n").map { |line| clean(line) }.reject(&:empty?)
          glyphs = lines.map { |line| ids.shift(line.count(MARK)) }
          Text.new(pan_idx: input["value"].to_s, label: squish(cells[1].text), reader: squish(cells[2].text),
                   lines: lines.map { |line| line.tr(MARK, GLYPH) }, glyphs: glyphs, footnotes: footnotes)
        end

        # The div's text with the page's markup resolved: footnote markers
        # and lists deleted, a glyph image → 〓 (its media id kept), <br> →
        # a line break, anything else its text.
        def flatten(node, glyphs)
          node.children.map do |child|
            if dropped?(child) then ""
            elsif child.text? then child.text
            elsif child.name == "br" then "\n"
            elsif child.name == "img"
              glyphs << child["src"].to_s[/media_id=([\w-]+)/, 1]
              MARK
            elsif %w[p div li].include?(child.name) then "#{flatten(child, glyphs)}\n"
            else flatten(child, glyphs)
            end
          end.join
        end

        # A comment, a footnote marker (sup) or the footnote list.
        def dropped?(node)
          node.comment? || node.name == "sup" || node["class"].to_s.split.include?("footnotes")
        end

        def clean(line)
          line.gsub(/[ \t\r\f\v]+/, " ").gsub(/\A[[:space:]]+|[[:space:]]+\z/, "")
        end

        def squish(text)
          text && Normalize.nfc(text.gsub(/[[:space:]]+/, " ").strip)
        end
      end

      private

      # -- census ------------------------------------------------------------

      # GET the API in ranges (paced) until one comes back short; defend the
      # total against the held census; land the ranges.
      def refresh_census!(workdir, progress)
        ranges = []
        first = 1
        loop do
          last = first + ROWS_PER_REQUEST - 1
          xml = census_get!(format(API_URL, first, last), progress, first: first == 1)
          records = self.class.records(xml)
          ranges << [first, last, xml, records.size]
          break if records.size < ROWS_PER_REQUEST

          first = last + 1
        end
        total = ranges.sum(&:last)
        raise FetchError, "#{SLUG}: the API census answered no record — a reshaped or failing endpoint" if total.zero?

        held = census(workdir)&.size
        if held && total < (held * CENSUS_FLOOR).floor
          raise FetchError, "#{SLUG}: the API census answered #{total} records against #{held} held — " \
                            "a truncated census, nothing written"
        end
        ranges.each do |range_first, range_last, xml, _count|
          write_atomic!(rows_path(workdir, range_first, range_last), xml)
        end
        "census #{total} API records in #{ranges.size} range(s)"
      end

      def census_get!(url, progress, first:)
        @sleeper.call(@delay) if !first && @delay.positive?
        progress&.call("#{SLUG} census: #{url}\n")
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError,
                                                  headers: { "User-Agent" => @user_agent })
        response.body.to_s.dup.force_encoding(Encoding::UTF_8)
      end

      def universe(workdir)
        ids = census(workdir)&.keys || []
        @only ? ids & @only : ids
      rescue Nabu::ParseError => e
        raise FetchError, e.message
      end

      # -- the crawl ---------------------------------------------------------

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive page(s) failed " \
                          "(#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → a PacedCrawl::Outcome: :ok (the page held), :denied (a
      # refusal), :empty (not a record page — no-record), :timeout
      # (transport timeout), :unserved (a 5xx).
      def fetch_page!(workdir, id)
        response, = Nabu::RedirectFollow.get(
          format(PAGE_URL, id), http: @http, error: Nabu::FetchError,
                                accept: [200, *DENIED_STATUSES, *SERVER_ERRORS],
                                headers: { "User-Agent" => @user_agent }
        )
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)
        return outcome(:unserved, response) if SERVER_ERRORS.include?(response.status)

        body = response.body.to_s.b
        return outcome(:empty, response) unless body.include?(RECORD_MARK)

        store!(page_path(workdir, id), body)
        outcome(:ok, response)
      rescue Nabu::FetchError => e
        Nabu::PacedCrawl.timeout_outcome(e)
      end

      def outcome(status, response, ledger_class: nil)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body,
                                                    ledger_class: ledger_class)
      end

      # The page body, gzipped (mtime 0, so the same bytes gzip the same).
      def store!(target, body)
        return if File.file?(target)

        FileUtils.mkdir_p(File.dirname(target))
        Zlib::GzipWriter.open("#{target}.tmp") do |gz|
          gz.mtime = 0
          gz.write(body)
        end
        File.rename("#{target}.tmp", target)
      end

      def write_atomic!(target, body)
        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def rows_path(workdir, first, last)
        File.join(workdir, CATALOG_DIRNAME, format("rows-%<first>05d-%<last>05d.xml", first: first, last: last))
      end

      def page_path(workdir, id) = File.join(workdir, PAGES_DIRNAME, "#{id}.html.gz")

      # The crawl identity: the held pages' bytes and the ledgered classes
      # (the census carries ROW_NUMs that shift — metadata, not text).
      def crawl_sha(workdir, ledger)
        pages = Dir.glob(File.join(workdir, PAGES_DIRNAME, "*.html.gz")).map do |path|
          [File.basename(path), Digest::SHA256.file(path).hexdigest]
        end
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([pages.sort, *classes]))
      end

      # -- discovery ---------------------------------------------------------

      def scan(workdir)
        refs = []
        skipped = []
        unrecognized = []
        held = census(workdir)
        page_files(workdir).each do |path|
          name = File.basename(path)
          if (match = name.match(PAGE_FILE))
            scan_page(path, match[1], held, refs, skipped)
          elsif name.match?(POPUP_FILE)
            skipped << "#{PAGES_DIRNAME}/#{name}: a per-text viewer popup (the same text as the record page) — " \
                       "rejected grain, skipped by rule"
          elsif !name.start_with?(".")
            unrecognized << "#{PAGES_DIRNAME}/#{name}: not a record page"
          end
        end
        unrecognized << "#{CATALOG_DIRNAME}/rows-*.xml absent — the census was never fetched" if
          held.nil? && refs.any?
        skipped.concat(ledgered_skips(workdir, held))
        { refs: refs, skipped: skipped, unrecognized: unrecognized + stray_files(workdir) }
      end

      # Census records the crawl ledgered terminally (the portal served no
      # record page for them) and that hold no page: counted, by id.
      def ledgered_skips(workdir, held)
        path = File.join(workdir, LEDGER_FILE)
        return [] unless held && File.file?(path)

        ledger = JSON.parse(SourceRead.utf8_file(path, label: "#{SLUG} crawl ledger"))
        LEDGER_CLASSES.flat_map do |klass|
          ids = Array(ledger[klass]).map(&:to_s).select { |id| held.key?(id) && !File.file?(page_path(workdir, id)) }
          ids.map do |id|
            "#{id}: the portal served no record page (ledgered #{klass}) — nothing to mint, skipped by rule"
          end
        end
      rescue JSON::ParserError
        []
      end

      # Held pages in ksm_idx order (numeric), then anything else by name.
      def page_files(workdir)
        Dir.glob(File.join(workdir, PAGES_DIRNAME, "*")).select { |path| File.file?(path) }
                                                        .sort_by do |path|
          [
            File.basename(path)[/\A\d+/].to_i, File.basename(path)
          ]
        end
      end

      def scan_page(path, id, held, refs, skipped)
        html = read_page(path)
        readings = html.match?(row_pattern(READING))
        record = held&.fetch(id, nil) || {}
        unless readings
          skipped << "#{PAGES_DIRNAME}/#{File.basename(path)}: the record holds no #{READING} (reading) — " \
                     "nothing of the inscription's own text, skipped by rule"
          return
        end

        meta = { "ksm_idx" => id, "record" => record }
        urn = "#{URN_PREFIX}#{id}"
        refs << Nabu::DocumentRef.new(source_id: SLUG, id: urn, path: File.expand_path(path), metadata: meta)
        return unless @translations && OPEN_SCOPES.include?(record["use_scope"]) &&
                      html.match?(row_pattern(TRANSLATION))

        refs << Nabu::DocumentRef.new(source_id: SLUG, id: "#{urn}#{TRANSLATION_TAIL}", path: File.expand_path(path),
                                      metadata: meta.merge("kind" => "translation"))
      end

      def row_pattern(label)
        @row_patterns ||= {}
        @row_patterns[label] ||= /name="panDokChkBox"[^<]*>(?:(?!panDokChkBox).){0,600}?<td>\s*#{label}\s*</m
      end

      def census_file?(workdir, path)
        path.start_with?(File.join(workdir, CATALOG_DIRNAME, "")) && File.basename(path).match?(ROWS_FILE)
      end

      # Files outside inscriptions/ and the census ranges (dotfiles — the
      # ledger — the attic and a README excepted).
      def stray_files(workdir)
        Dir.glob(File.join(workdir, "**", "*"))
           .select { |path| File.file?(path) }
           .reject { |path| path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") }
           .reject { |path| path.start_with?(File.join(workdir, PAGES_DIRNAME, "")) }
           .reject { |path| census_file?(workdir, path) || File.basename(path).casecmp?("readme.md") }
           .map { |path| "#{path.delete_prefix("#{workdir}/")}: non-corpus file" }
      end

      # -- parse internals ---------------------------------------------------

      def read_page(path)
        SourceRead.utf8_gzip(path, label: "#{SLUG} record page")
      rescue Zlib::Error, SystemCallError => e
        raise ParseError, "#{path}: unreadable record page: #{e.message}"
      end

      def add_passages(document, text, translation)
        reading = translation ? "ko" : self.class.reading_language(text.body)
        text.lines.zip(text.glyphs).each_with_index do |(line, glyphs), index|
          language = translation ? "ko" : self.class.line_language(line, reading)
          annotations = { "reader" => text.reader }
          annotations["glyph_images"] = glyphs if glyphs.any?
          document << Nabu::Passage.new(
            urn: "#{document.urn}:#{text.pan_idx}.#{index + 1}", language: language,
            text: SourceRead.nfc(line, language: language, source: SLUG),
            sequence: document.size + 1, annotations: annotations
          )
        end
      end

      def display_title(page, record, translation)
        title = page.title || record["name"] || "inscription #{record['ksm_idx']}"
        Normalize.nfc(translation ? "#{title} — 해석문 (Korean translation)" : title)
      end

      def document_metadata(page, record, id)
        fields = page.fields
        readings = page.texts.select { |text| text.label == READING }
        era = field(fields, "시대") || record["era"]
        type = field(fields, "유형") || record["type"]
        material = field(fields, "재질")
        designation = field(fields, "지정사항") || record["designation"]
        genre = self.class.genre(record["name"] || page.title.to_s.sub(/\(.*\)\z/, ""))
        {
          "ksm_idx" => id, "name" => record["name"], "name_hanja" => record["name_hanja"],
          "era" => era, "era_code" => record["era_code"],
          "date" => date_for(field(fields, "연대") || record["date_text"], era),
          "date_text" => field(fields, "연대") || record["date_text"],
          "type" => type, "type_code" => record["type_code"], "material" => material, "genre" => genre,
          "size" => field(fields, "크기") || record["size"],
          "place" => field(fields, "출토지"), "location" => field(fields, "소재지") || record["address"],
          "holder" => field(fields, "소장처"), "script_style" => field(fields, "서체") || record["script_style"],
          "makers" => makers(fields, record), "designation" => designation,
          "overview" => nfc_or_nil(page.overview || record["overview"]),
          "license" => license(record),
          "readers" => readings.map(&:reader).uniq,
          "footnotes" => readings.sum(&:footnotes).then { |n| n.zero? ? nil : n },
          "source_url" => format(PAGE_URL, id),
          "facets" => facets(era: era, type: type, material: material, designation: designation, genre: genre)
        }.compact
      end

      def translation_metadata(page, record, id)
        translations = page.texts.select { |text| text.label == TRANSLATION }
        {
          "kind" => "translation", "ksm_idx" => id, "translators" => translations.map(&:reader).uniq,
          "footnotes" => translations.sum(&:footnotes).then { |n| n.zero? ? nil : n },
          "license" => license(record), "source_url" => format(PAGE_URL, id)
        }.compact
      end

      def field(fields, label)
        value = fields[label]
        value.nil? || LACKING.include?(value) ? nil : Normalize.nfc(value)
      end

      def nfc_or_nil(text) = text.nil? || text.empty? ? nil : Normalize.nfc(text)

      # The 연대 years (class comment), else the era's band.
      def date_for(text, era)
        if (bounds = self.class.years(text))
          return { "not_before" => bounds[0], "not_after" => bounds[1], "raw" => text }
        end

        band = ERA_BANDS[era.to_s]
        band && { "not_before" => band[0], "not_after" => band[1], "raw" => "era: #{era}" }
      end

      # 찬자/각자/서자 — "composer / engraver / calligrapher" on the page.
      def makers(fields, record)
        page_value = fields.find { |label, _| label.start_with?("찬자") }&.last
        parts = page_value ? page_value.split(%r{\s*/\s*}, 3) : record.values_at("composer", "engraver", "calligrapher")
        makers = %w[composer engraver calligrapher].zip(parts).to_h.transform_values { |v| v.to_s.strip }
        makers.reject { |_, v| v.empty? || LACKING.include?(v) }.transform_values { |v| Normalize.nfc(v) }
                                                                .then { |h| h.empty? ? nil : h }
      end

      def license(record)
        return nil unless record["use_scope"]

        { "kogl_code" => record["use_scope"], "terms" => record["use_scope_name"] }.compact
      end

      def facets(era:, type:, material:, designation:, genre:)
        facets = {}
        facets["era"] = { "value" => era } if era
        facets["type"] = { "value" => type } if type
        facets["material"] = { "value" => material } if material
        facets["designation"] = { "value" => designation } if designation
        facets["genre"] = { "value" => genre } if genre
        facets.empty? ? nil : facets
      end
    end
  end
end
