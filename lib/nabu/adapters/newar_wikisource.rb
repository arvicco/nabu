# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "uri"

require_relative "source_read"
require_relative "../eras"
require_relative "../fetch/wiki_fetch"
require_relative "../fetch/zip_fetch"
require_relative "../normalize"
require_relative "../redirect_follow"

module Nabu
  module Adapters
    # newar-wikisource — the Newar manuscripts transcribed on Multilingual
    # Wikisource (wikisource.org) in the "Wikisource Loves Manuscript in
    # Nepal" campaign: Svasthānī, the Aṣṭamīvrata story, a Rāgamālā, a
    # Mahāyāna sūtra, the Kapiśa and Devya avadānas, the Caryāgīti, the
    # Kārttika–Tripurasundarī dialogue and some thirty bhajan books, typed
    # by hand in Devanagari from scans of Pracalit-script manuscripts held
    # in Nepalese family collections, temple music groups and the British
    # Library's Endangered Archives Programme copies.
    #
    # == Delivery grains (the category census, 2026-12-27)
    #
    # Category:Nepal bhasa holds 112 members:
    # - 87 Index: pages (ns 106), one per scanned manuscript (a PDF on
    #   Commons). ACCEPTED: the Index is the document. Its text lives in the
    #   Page: namespace (ns 104), one Page: per scan page, "<file>/<n>"; the
    #   wiki transcludes almost none of it into main-namespace pages, so the
    #   fetch reads the Page: pages under each Index directly.
    # - 22 Page: pages filed in the category themselves (AN-PM-13 and
    #   AN-PM-19): skipped by rule (page_member) — they are read through
    #   their Index, never twice.
    # - 2 main-namespace pages: Vṛddhilakṣmī's poems Ka Kha Yā Mye and
    #   Bhairava Taleju Bihune Varadana (romanized, header year 1740).
    #   ACCEPTED as documents of their own (poem), one passage per verse line.
    # - 1 Wikisource: portal (the Nepal Bhasa main page): skipped by rule.
    # Index rules: "Index:File:AN 113 Bhajan 84.pdf", a mis-titled duplicate
    # of AN 113 with no pages, is malformed_index; an Index whose Language=
    # is set to another language is not_newar (none today; an empty
    # Language= in this category reads as Newar); an Index with no
    # proofread page carrying text is no_proofread_text (51 today: scanned,
    # partly OCR'd, not yet proofread).
    #
    # == Reconciliation (the whole category read through this adapter, 2026-12-27)
    #
    # 112 members = 87 Indexes + 22 Page: members + 2 poem pages + 1
    # portal. Documents 37: 35 Indexes with proofread text + the 2 poems;
    # skipped by rule 75 (51 no_proofread_text, 22 page_member, 1
    # malformed_index, 1 portal); 0 unrecognized. Passages 1,632: 1,588
    # proofread pages with text (of 1,590 at level 3 — two keep no text
    # after the translation cut) + 44 verse lines; nwx 537 · new 670 · san 425. Upstream
    # advertises no count of its own beyond the category and the Index
    # pages; all 2,707 Page: pages are read and counted in each document's
    # level histogram.
    #
    # == Proofread levels (the passage gate)
    #
    # ProofreadPage levels: 0 without text, 1 not proofread, 2 problematic,
    # 3 proofread, 4 validated. Only levels 3–4 mint passages (ADMITTED_LEVELS).
    # Level 1 here is often raw OCR of the Pracalit script ("निमनन/दम-रसमस
    # 1 कलधर"), never a reading. Census 2026-12-27: 2,707 Page: pages, 1,590
    # at level 3, none at 4; each document records its level histogram.
    #
    # == The translation cut
    #
    # Volunteers often add a modern Nepali (and sometimes an English or a
    # romanized) rendering below the transcription on the same page: after
    # an "अनुवाद" / "Translation" heading, or simply after a blank line. The
    # transcription is the page's FIRST block; each later blank-line block
    # is kept only while it is not a heading, not mostly Latin letters
    # (LATIN_SHARE) and not measured as Nepali (NEPALI_SHARE of NEPALI_WORDS
    # and Nepali endings — calibrated 2026-12-27: transcription blocks
    # score 0.0 median, 0.04 at the 99th percentile; the translations after a
    # heading 0.25 median, 0.10 at the 5th percentile). From the first cut
    # block to the page end, everything is dropped. A translation typed
    # line by line inside the transcription block cannot be told apart and
    # stays — a known limit, rare in the census.
    #
    # == Documents and passages
    #
    # urn:nabu:newar-wikisource:<pageid> — the Index's (or the poem page's)
    # wiki pageid. One passage per admitted Page: page, cited p<n> (the scan
    # page), its kept lines joined by line breaks as typed (the manuscript's
    # own lines); the search form reads the breaks as spaces. Poem pages: one
    # passage per verse line, cited by line number.
    #
    # == Dates and the Newar ladder
    #
    # The manuscript's date comes, in this order, from (1) Nepal Saṃvat
    # years: the Commons description's "Nepal Samvat N" and the dated
    # colophons the proofread transcription carries ("सम्वत् ९६६", "नेपालि
    # सम्वत् १०३५"); a three-digit saṃvat year in a Newar manuscript is the
    # Nepal era, converted through config/eras.yml (nepal_samvat: expired
    # years, CE = NS + 879/880) — a four-digit year is converted only when
    # "नेपाल" names the era, else it rides raw unconverted (a Vikrama year
    # is possible after 1769); several years make one envelope; (2) else the
    # Commons file page's date field ("17th century" → 1601–1700); (3) else
    # the Index's own Year= (often a round placeholder — 1700, 1800 — that
    # contradicts Commons, so it ranks last and always rides "index_year"). The
    # colophons often contradict Commons (the Caryāgīti: Commons "18th
    # century", colophon NS 978 = 1857/58), so the colophon wins and the
    # Commons dating rides "catalogue_date".
    #
    # Each document is placed on the registry's ladder by its date's
    # midpoint (LadderStage): before 1500 Classical (Old) Newar nwc; to 1769,
    # the Gorkha conquest, Middle Newar nwx; after it Newar new — the band
    # seams the registry's notes cite (Tamot and Otter 2021). An undated
    # document keeps the Index's own code (new). An 18th-century Commons
    # dating (1701–1800, midpoint 1750) lands in nwx: two thirds of the
    # century lie inside the band and the seam is approximate. Eight Indexes
    # hold Sanskrit, not Newar (SANSKRIT_INDEXES, read and measured): their
    # passages claim san. Bhajan books
    # hold Newar songs beside Maithili and Sanskrit ones; the whole book
    # carries the stage code (declared coarse — no per-song language).
    #
    # == License (read first-hand 2026-12-27)
    #
    # Transcriptions: the site's rightsinfo, "Creative Commons Attribution-
    # Share Alike 4.0" (https://creativecommons.org/licenses/by-sa/4.0/) →
    # attribution, credit the Wikisource contributors. The manuscripts: the
    # Commons file pages tag the scans {{PD-old}} / {{PD-old-70}}.
    class NewarWikisource < Nabu::Adapter
      API_URL = "https://wikisource.org/w/api.php"
      COMMONS_API_URL = "https://commons.wikimedia.org/w/api.php"
      CATEGORY = "Category:Nepal bhasa"
      URN_PREFIX = "urn:nabu:newar-wikisource:"
      STATE_FILE = ".newar-wikisource-fetch.json"
      MEMBERS_FILE = "members.json"
      INDEXES_DIRNAME = "indexes"
      POEMS_DIRNAME = "poems"
      # Wikimedia answered HTTP 429 to a 1.5 s pace during the survey; 5 s
      # held through the 56-request census read (2026-12-27).
      DELAY = 5.0
      BATCH = 50
      INDEX_NS = 106
      PAGE_NS = 104
      ADMITTED_LEVELS = [3, 4].freeze
      LEVEL_KEYS = %w[0 1 2 3 4].freeze
      INDEX_CODE = "new"
      SCRIPT = "Deva"

      NEPALI_WORDS = %w[लाई भयो थियो गरी गरेर गर्न भने भन्ने हुन्छ छन् भएको उनको उहाँ उहाँको यसपछि त्यसपछि
                        त्यस तपाईं तपाईंको हामी मलाई यसरी गर्नु हुनेछ छौं थिए भए र यो त्यो तिनीहरू
                        तिनीहरूलाई उनी जुन कुनै सबै आफ्नो आफ्ना गर्दछ गर्छ गर्छन् गरिन्छ भनिन्छ हुँदा
                        पछि].to_set.freeze
      NEPALI_ENDING = /(?:हरू|हरु)(?:को|का|की|लाई|मा|ले|बाट)?\z|लाई\z|बाट\z|्छ(?:न्)?\z|नुहोस्\z|एको\z|ेको\z|ियो\z|ेर\z/
      NEPALI_SHARE = 0.08
      LATIN_SHARE = 0.5
      HEADING = /\A\s*(?:'''|=+)?\s*(?:Translation\b|(?:नेपाली\s*)?अनुवाद)/i
      COLOPHON = /(नेपाल[िी]?\s*)?स(?:म्|ं)[वब]त्?\s*([०-९]{3,4})(?![०-९])/
      DEVANAGARI_DIGITS = "०१२३४५६७८९"

      # Ordered genre rules over the Index title + the Commons description
      # (the label rides metadata "genre" → config/kind_map.yml).
      GENRES = [
        [/स्वस्थानी|ashtami|vrata|ब्रत|uposadh/i, "vrata narrative"],
        [/बाखं|bakh|sambad|sambodan|kath[aā]\b|कथा|vetala/i, "story"],
        [/awadan|avad[aā]n|अवदान/i, "avadāna"],
        [/carya/i, "caryā songs"],
        [/bhajan|भजन|dafah|ragh\b|ragamala|r[aā]gm[aā]la/i, "devotional songs"],
        [/sutra|sūtra|pragyaparamita|praj[ñn][aā]p[aā]ramit[aā]/i, "sūtra"],
        [/sotra|stotra|path\b|paath|पाठ|namas?angati|pancharakshya|biu\b/i, "recitation"],
        [/pur[aā][nṇ]a/i, "purāṇa"],
        [/nidana|ayurved/i, "medicine"],
        [/chanakya/i, "nīti"],
        [/legal/i, "law"]
      ].freeze

      # Indexes whose text is SANSKRIT, not Newar, though the Index says
      # Language=new (census 2026-12-27: read page by page, and measured —
      # the Newar function words थ्व/जुल/याना/धाल… at 0.0–0.2% of the words
      # against 4–9% in the Newar narratives). Their passages claim san; a
      # Newar colophon at the end rides with the text. An Index not named
      # here keeps the ladder code.
      SANSKRIT_INDEXES = {
        "AN 87 21 Tara Sotra.pdf" => "the Sanskrit hymn to the twenty-one Tārās (Avalokiteśvara's answer " \
                                     "to Vajrapāṇi, in ślokas)",
        "AN 89 Pancharakshya Path.pdf" => "the Pañcarakṣā dhāraṇīs (svāhā formulas)",
        "AN 91 Amoha Paas Lokeshwor Path.pdf" => "the Amoghapāśahṛdaya, a Sanskrit Mahāyāna sūtra",
        "AN 92 Namsangati.pdf" => "the Mañjuśrīnāmasaṅgīti in Sanskrit verse",
        "AN 93 Mahayan Sutra.pdf" => "Vikramānanda's Adbhutakuladīpa-dharmarājakathā in Sanskrit verse " \
                                     "(a print of NS 1035, its colophon in Newar)",
        "AN 94 Karanya Biu Paath.pdf" => "the Kāraṇḍavyūha's Sanskrit prose (the assembly lists)",
        "AN 96 Debya Awadan.pdf" => "a Sanskrit avadāna prose (the Divyāvadāna tradition)",
        "AN 100 KartikandTripurasundariSambad.pdf" => "a Sanskrit stotra in ślokas (Kārttikeya uvāca …)"
      }.freeze

      RULE_NOTES = {
        malformed_index: "mis-titled Index page(s) (Index:File:…) — a duplicate of a real Index, no pages",
        not_newar: "Index page(s) whose Language= names another language",
        no_proofread_text: "Index page(s) with no Page: page at proofread level 3–4 carrying text " \
                           "(scanned, OCR'd or partly typed, not yet proofread)",
        page_member: "Page: page(s) filed in the category directly — read through their Index, never twice",
        portal: "Wikisource: portal page(s) (the Nepal Bhasa main page) — navigation",
        no_poem: "main-namespace page(s) without a <poem> text",
        other_namespace: "member(s) in another namespace (Category/Template/File)",
        outside_cone: "envelope(s) the last fetch's category listing no longer names — kept, never re-admitted"
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "newar-wikisource",
        name: "Multilingual Wikisource — Newar manuscripts (Wikisource Loves Manuscript in Nepal)",
        license: "Transcriptions: \"Creative Commons Attribution-Share Alike 4.0\" (wikisource.org " \
                 "rightsinfo, https://creativecommons.org/licenses/by-sa/4.0/, read 2026-12-27) → " \
                 "attribution, credit the Wikisource contributors; the manuscript scans PD-old on Commons",
        license_class: "attribution",
        upstream_url: "https://wikisource.org/wiki/Category:Nepal_bhasa",
        parser_family: "wikisource-pages",
        credit: "Multilingual Wikisource (wikisource.org) contributors, CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "api.php", zip_url: "#{API_URL}?action=query&meta=siteinfo&format=json",
          metadata_url: nil, state_subdir: ".", state_file: STATE_FILE
        )]
      end

      # The search derivation: the typed line breaks read as spaces.
      def self.search_source(text) = text.tr("\n", " ")

      # -- the date rules (class methods: pure, tested directly) -------------

      # Devanagari digits → Integer.
      def self.devanagari_number(text) = Integer(text.tr(DEVANAGARI_DIGITS, "0123456789"), 10)

      # The dated colophons a transcription carries: [{"year", "named", "raw"}].
      def self.colophon_years(text)
        text.to_s.scan(COLOPHON).map do |named, digits|
          { "year" => devanagari_number(digits), "named" => !named.nil?,
            "raw" => "#{named}#{text[/स(?:म्|ं)[वब]त्?\s*#{digits}/]}".strip }
        end
      end

      # A colophon year read as Nepal Saṃvat: three digits, or a four-digit
      # year whose era "नेपाल" names. nil when the era is not established.
      def self.nepal_samvat?(entry)
        entry["year"] < 1000 || (entry["named"] && entry["year"] < 1200)
      end

      # The Commons date field → [not_before, not_after] or nil.
      def self.commons_bounds(value)
        text = value.to_s.strip
        century = text[/\{\{\s*other date\s*\|\s*century\s*\|\s*(\d{1,2})\s*\}\}/i, 1] ||
                  text[/\A(\d{1,2})(?:st|nd|rd|th)\s+century\z/i, 1]
        return [((Integer(century, 10) - 1) * 100) + 1, Integer(century, 10) * 100] if century

        year = text[/\A(1\d{3})\z/, 1]
        year ? [Integer(year, 10)] * 2 : nil
      end

      # The Commons date field as words ("{{other date|century|17}}" →
      # "17th century").
      def self.commons_words(value)
        text = value.to_s.strip
        century = text[/\{\{\s*other date\s*\|\s*century\s*\|\s*(\d{1,2})\s*\}\}/i, 1]
        century ? "#{century}th century" : text
      end

      # The ladder rule: the date's midpoint → nwc / nwx / new.
      def self.ladder_stage(not_before, not_after)
        return INDEX_CODE if not_before.nil? || not_after.nil?

        middle = (not_before + not_after) / 2.0
        return "nwc" if middle < 1500
        return "nwx" if middle <= 1769

        "new"
      end

      # The page's transcription (the translation cut, class note) →
      # [text, cut] where cut is nil, :heading or :translation.
      def self.transcription(wikitext)
        body = wikitext.to_s.gsub(%r{<noinclude>.*?</noinclude>}m, "").gsub(/<!--.*?-->/m, "")
                       .gsub(%r{<br\s*/?>}i, "\n").gsub(%r{</?[a-z][^>]*>}i, "").gsub("&nbsp;", " ")
        kept = []
        cut = nil
        body.split(/\n[ \t ​]*\n/).map(&:strip).reject(&:empty?).each_with_index do |block, index|
          cut = :heading if block.match?(HEADING)
          cut ||= :translation if index.positive? && translation_block?(block)
          break if cut

          kept << block
        end
        text = kept.join("\n").lines.map(&:strip).reject(&:empty?).join("\n")
        [Normalize.nfc(text), cut]
      end

      def self.translation_block?(block)
        letters = block.scan(/\p{L}/)
        return false if letters.empty?
        return true if letters.count { |char| char.match?(/\p{Latin}/) }.fdiv(letters.size) >= LATIN_SHARE

        nepali_share(block) >= NEPALI_SHARE
      end

      def self.nepali_share(block)
        words = block.scan(/[\p{Devanagari}‌‍]+/)
        return 0.0 if words.empty?

        words.count { |word| NEPALI_WORDS.include?(word) || word.match?(NEPALI_ENDING) }.fdiv(words.size)
      end

      def self.genre(*labels)
        text = labels.compact.join(" ")
        GENRES.find { |pattern, _| text.match?(pattern) }&.last
      end

      def initialize(delay: DELAY, http: Nabu::ZipFetch.default_http, eras: nil)
        super()
        @delay = delay
        @http = http
        @eras = eras
      end

      # -- fetch ---------------------------------------------------------------

      # The category listing, every Index's wikitext and Commons file page,
      # the Page: pages under each Index (content + proofread level), and the
      # poem pages — all held in memory and written only after the last
      # request lands (a failed read leaves the tree as it was). Nothing is
      # ever deleted: an Index that leaves the category keeps its envelope
      # (outside_cone).
      def fetch(workdir, progress: nil, force: false)
        @requests = 0
        guard_mass_deletion!(workdir, [], force: force) # the fetch never deletes: nothing is doomed
        members = category_members
        progress&.call("#{CATEGORY}: #{members.size} member(s)\n")
        texts = wikitexts(API_URL, members.select { |m| [0, INDEX_NS].include?(m["ns"]) }.map { |m| m["title"] })
        indexes = members.select { |m| m["ns"] == INDEX_NS }
        commons = wikitexts(COMMONS_API_URL, indexes.map { |m| commons_title(m["title"]) }.uniq)
        envelopes = indexes.each_with_index.map do |member, ordinal|
          progress&.call("  Index #{ordinal + 1}/#{indexes.size}: #{member['title']}\n")
          index_envelope(member, texts[member["title"]], commons[commons_title(member["title"])])
        end
        poems = members.select { |m| m["ns"].zero? }.map { |m| { "member" => m, "page" => texts[m["title"]] } }
        write_tree!(workdir, members, envelopes, poems)
        sha = Digest::SHA256.hexdigest(JSON.generate(pins(members, envelopes)))
        write_state!(workdir, sha)
        Nabu::FetchReport.new(sha: sha, fetched_at: Time.now,
                              notes: "#{indexes.size} Index envelope(s), " \
                                     "#{envelopes.sum { |e| e['pages'].size }} Page: page(s), " \
                                     "#{poems.size} poem page(s) in #{@requests} api.php request(s)")
      end

      # -- discovery -----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir).each do |row|
          next unless %i[text poem].include?(row[:class])

          yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{row[:pageid]}",
                                      path: row[:path], metadata: { "pageid" => row[:pageid],
                                                                    "grain" => row[:class].to_s })
        end
      end

      def discovery_skips(workdir)
        classes = census(workdir).map { |row| row[:class] }.tally
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: RULE_NOTES.keys.sum { |klass| classes.fetch(klass, 0) },
          unrecognized: 0,
          notes: RULE_NOTES.filter_map { |klass, note| "#{classes[klass]} #{note}" if classes[klass] }
        )
      end

      def parse(document_ref)
        envelope = read_json(document_ref.path)
        if document_ref.metadata.fetch("grain") == "poem"
          parse_poem(document_ref, envelope)
        else
          parse_index(document_ref, envelope)
        end
      end

      private

      def eras = @eras ||= Nabu::Eras.default

      # -- census --------------------------------------------------------------

      # One row per category member (+ every envelope the listing no longer
      # names): {pageid, path, class}.
      def census(workdir)
        @census ||= {}
        @census[workdir] ||= build_census(workdir)
      end

      def build_census(workdir)
        listing = File.join(workdir, MEMBERS_FILE)
        return [] unless File.file?(listing)

        members = read_json(listing).fetch("members")
        rows = members.map { |member| member_row(workdir, member) }
        listed = rows.filter_map { |row| row[:path] }.to_set
        strays = (Dir.glob(File.join(workdir, INDEXES_DIRNAME, "*.json")) +
                  Dir.glob(File.join(workdir, POEMS_DIRNAME, "*.json"))).map { |path| File.expand_path(path) }
        rows + strays.reject { |path| listed.include?(path) }.sort.map do |path|
          { pageid: File.basename(path, ".json").to_i, path: path, class: :outside_cone }
        end
      rescue KeyError => e
        raise Nabu::FetchError, "#{listing}: unreadable category listing (#{e.message}) — re-run the fetch"
      end

      def member_row(workdir, member)
        pageid = member.fetch("pageid")
        case member.fetch("ns")
        when INDEX_NS then envelope_row(workdir, INDEXES_DIRNAME, pageid) { |env| index_class(env) }
        when 0 then envelope_row(workdir, POEMS_DIRNAME, pageid) { |env| poem_lines(env).empty? ? :no_poem : :poem }
        when PAGE_NS then { pageid: pageid, path: nil, class: :page_member }
        when 4 then { pageid: pageid, path: nil, class: :portal }
        else { pageid: pageid, path: nil, class: :other_namespace }
        end
      end

      def envelope_row(workdir, dirname, pageid)
        path = File.expand_path(File.join(workdir, dirname, "#{pageid}.json"))
        unless File.file?(path)
          raise Nabu::FetchError, "#{workdir}: the category listing names page #{pageid} but #{dirname}/ has no " \
                                  "envelope — re-run the fetch"
        end

        { pageid: pageid, path: path, class: yield(read_json(path)) }
      end

      def index_class(envelope)
        name = envelope.fetch("title").delete_prefix("Index:")
        return :malformed_index if name.start_with?("File:")

        language = index_field(envelope, "Language").to_s.strip.downcase
        return :not_newar unless language.empty? || language == INDEX_CODE
        return :no_proofread_text if admitted_pages(envelope).empty?

        :text
      end

      # [[number, page, text]] — the proofread Page: pages with kept text,
      # in scan order.
      def admitted_pages(envelope)
        @admitted ||= {}
        @admitted[envelope.fetch("pageid")] ||= envelope.fetch("pages").filter_map do |page|
          next unless ADMITTED_LEVELS.include?(page["quality"])

          text, = self.class.transcription(page["wikitext"])
          [page_number(page["title"]), page, text] unless text.empty?
        end.sort_by(&:first)
      end

      def page_number(title) = Integer(title[%r{/(\d+)\z}, 1], 10)

      # -- parse: Index documents ---------------------------------------------

      def parse_index(document_ref, envelope)
        pages = admitted_pages(envelope)
        raise ParseError, "#{document_ref.id}: no proofread page with text" if pages.empty?

        dating = dating(envelope, pages)
        language = if sanskrit_reason(envelope)
                     "san"
                   else
                     self.class.ladder_stage(dating["not_before"],
                                             dating["not_after"])
                   end
        document = Nabu::Document.new(urn: document_ref.id, language: language, title: index_title(envelope),
                                      canonical_path: document_ref.path,
                                      metadata: index_metadata(envelope, pages, dating, language))
        pages.each do |number, page, text|
          document << passage(document, "p#{number}", text, language,
                              "page" => page["title"], "proofread" => page["quality"], "script" => SCRIPT)
        end
        document
      end

      def passage(document, citation, text, language, annotations)
        Nabu::Passage.new(
          urn: "#{document.urn}:#{citation}", language: language, text: text,
          text_normalized: Normalize.search_form(self.class.search_source(text), language: language),
          annotations: annotations, sequence: document.size
        )
      end

      def index_title(envelope)
        name = envelope.fetch("title").delete_prefix("Index:").delete_suffix(".pdf")
        title = index_field(envelope, "Title").to_s.strip
        described = commons_fields(envelope)["description"].to_s
        title = described if title.empty? && described.size < 60
        Normalize.nfc(title.empty? || title.casecmp?(name) ? name : "#{title} (#{name})")
      end

      # The date evidence (class note) → {"not_before", "not_after", "raw",
      # "basis"} (bounds nil when undated).
      def dating(envelope, pages)
        commons = commons_fields(envelope)
        years = nepal_years(commons, pages)
        unless years.empty?
          conversions = years.map { |entry| eras.to_ce("nepal_samvat", entry["year"]) }
          raw = years.map { |entry| "NS #{entry['year']} (#{entry['raw']}) = #{ce_words(entry['year'])}" }
          return { "not_before" => conversions.map(&:not_before).min, "not_after" => conversions.map(&:not_after).max,
                   "raw" => raw.uniq.join(" · "), "basis" => "nepal_samvat" }
        end

        bounds = self.class.commons_bounds(commons["date"])
        if bounds
          return { "not_before" => bounds.first, "not_after" => bounds.last, "basis" => "commons",
                   "raw" => "#{self.class.commons_words(commons['date'])} (the Commons file page)" }
        end

        year = index_field(envelope, "Year").to_s[/\A1\d{3}\z/]&.to_i
        { "not_before" => year, "not_after" => year, "basis" => year && "index_year",
          "raw" => year && "Year=#{year} (the Index page)" }
      end

      def ce_words(year)
        conversion = eras.to_ce("nepal_samvat", year)
        "#{conversion.not_before}/#{conversion.not_after.to_s[-2..]} CE"
      end

      # Nepal Saṃvat years from the Commons description ("Nepal Samvat
      # 1063") and the proofread transcription's colophons.
      def nepal_years(commons, pages)
        stated = commons["description"].to_s.scan(/Nepal\s+Samvat\s+(\d{3,4})/i).map do |(digits)|
          { "year" => Integer(digits, 10), "named" => true, "raw" => "the Commons description: Nepal Samvat #{digits}" }
        end
        colophons = pages.flat_map { |_, _, text| self.class.colophon_years(text) }
                         .select { |entry| self.class.nepal_samvat?(entry) }
        (stated + colophons).uniq { |entry| entry["year"] }.sort_by { |entry| entry["year"] }
      end

      def unconverted_years(pages)
        pages.flat_map { |_, _, text| self.class.colophon_years(text) }
             .reject { |entry| self.class.nepal_samvat?(entry) }.map { |entry| entry["raw"] }.uniq
      end

      def index_metadata(envelope, pages, dating, language)
        commons = commons_fields(envelope)
        date = dating["not_before"] && { "not_before" => dating["not_before"], "not_after" => dating["not_after"],
                                         "raw" => Normalize.nfc(dating["raw"]) }
        {
          "index" => Normalize.nfc(envelope.fetch("title")),
          "index_language" => index_field(envelope, "Language"),
          "commons_file" => envelope.dig("commons", "title"),
          "description" => commons["description"],
          "repository" => commons["source"],
          "scan_license" => commons["license"],
          "catalogue_date" => commons["date"] && self.class.commons_words(commons["date"]),
          "index_year" => index_field(envelope, "Year").then { |year| year.to_s.empty? ? nil : year },
          "date" => date,
          "date_basis" => dating["basis"],
          "unconverted_years" => unconverted_years(pages).then { |list| list.empty? ? nil : list.join(" · ") },
          "orig_place" => orig_place(commons),
          "lect_rule" => lect_rule(dating, language, envelope),
          "genre" => self.class.genre(index_field(envelope, "Title"), commons["description"], envelope["title"]),
          "script" => SCRIPT,
          "transcription" => "typed by hand in Devanagari from the scans of a Pracalit-script manuscript; " \
                             "proofread pages (levels 3–4) only; the translation below a transcription dropped",
          "pages_in_index" => envelope.fetch("pages").size,
          "pages_admitted" => pages.size,
          "proofread" => level_histogram(envelope),
          "translation_cut_pages" => translation_cut_pages(envelope),
          "revid" => envelope["revid"]
        }.compact.transform_values { |value| value.is_a?(String) ? Normalize.nfc(value) : value }
      end

      def sanskrit_reason(envelope) = SANSKRIT_INDEXES[envelope.fetch("title").delete_prefix("Index:")]

      def lect_rule(dating, language, envelope = nil)
        reason = envelope && sanskrit_reason(envelope)
        return "san: the text is Sanskrit — #{reason} (census; the Index says #{INDEX_CODE})" if reason
        return "undated: the Index's own code #{INDEX_CODE}" unless dating["not_before"]

        middle = (dating["not_before"] + dating["not_after"]) / 2.0
        "#{language}: date midpoint #{middle.round(1)} (#{dating['not_before']}–#{dating['not_after']}) on the " \
          "ladder nwc < 1500 ≤ nwx ≤ 1769 < new"
      end

      # The origin: the town a catalogue description names ("copied … in
      # Lalitpur"), else Nepal — every manuscript of the campaign is a
      # Nepalese holding in Newar ("Manuscripts from Nepal" on Commons).
      def orig_place(commons)
        commons["description"].to_s[/\bcopied\b[^.]*?\bin\s+(\p{Lu}\p{L}+)\s*\./, 1] || "Nepal"
      end

      def level_histogram(envelope)
        counts = envelope.fetch("pages").map { |page| page["quality"].to_s }.tally
        LEVEL_KEYS.filter_map { |key| [key, counts[key]] if counts[key] }.to_h
      end

      def translation_cut_pages(envelope)
        envelope.fetch("pages").count do |page|
          ADMITTED_LEVELS.include?(page["quality"]) && self.class.transcription(page["wikitext"]).last
        end
      end

      # The Commons {{Information}} fields + licence tag (verbatim, NFC).
      def commons_fields(envelope)
        text = envelope.dig("commons", "wikitext").to_s
        {
          "date" => information_field(text, "date"),
          "source" => information_field(text, "source"),
          "description" => text[/\|\s*description\s*=\s*\{\{en\|1=(.*?)\}\}/m, 1]&.strip,
          "license" => text[/\{\{\s*(PD-old[^}|]*)/i, 1]&.strip
        }.reject { |_, value| value.nil? || value.empty? }
      end

      def information_field(text, field)
        text[/^\|\s*#{field}\s*=(.*)$/, 1]&.strip
      end

      def index_field(envelope, field)
        envelope.fetch("wikitext").to_s[/^\|#{field}=(.*)$/, 1]&.strip
      end

      # -- parse: poem pages ---------------------------------------------------

      def parse_poem(document_ref, envelope)
        lines = poem_lines(envelope)
        raise ParseError, "#{document_ref.id}: no poem lines" if lines.empty?

        year = header_field(envelope, "year").to_s[/\A\d{4}\z/]&.to_i
        language = self.class.ladder_stage(year, year)
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, title: Normalize.nfc(envelope.fetch("title")),
          canonical_path: document_ref.path,
          metadata: {
            "author" => header_field(envelope, "author")&.then { |a| a[/\|([^\]]+)\]\]/, 1] || a },
            "date" => year && { "not_before" => year, "not_after" => year, "class" => "composition",
                                "raw" => "year = #{year} (the page header)" },
            "lect_rule" => year && lect_rule({ "not_before" => year, "not_after" => year }, language),
            "genre" => "poem", "script" => "Latn",
            "transcription" => "romanized on the page (IAST-style), no scan behind it",
            "revid" => envelope["revid"]
          }.compact
        )
        lines.each_with_index do |line, index|
          document << passage(document, (index + 1).to_s, line, language, "script" => "Latn")
        end
        document
      end

      def poem_lines(envelope)
        body = envelope.fetch("wikitext").to_s[%r{<poem>(.*?)</poem>}m, 1].to_s
        body.lines.map { |line| Normalize.nfc(line.strip) }.reject(&:empty?)
      end

      def header_field(envelope, field)
        envelope.fetch("wikitext").to_s[/^\s*\|\s*#{field}\s*=\s*(.*)$/, 1]&.strip
      end

      def read_json(path)
        JSON.parse(SourceRead.utf8_file(path, label: "newar-wikisource envelope"))
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: unreadable envelope: #{e.message}"
      end

      # -- fetch internals -----------------------------------------------------

      def commons_title(index_title) = index_title.sub(/\AIndex:(?:File:)?/, "File:")

      def category_members
        members = []
        continue = {}
        loop do
          payload = get_json(API_URL, "action" => "query", "format" => "json", "list" => "categorymembers",
                                      "cmtitle" => CATEGORY, "cmlimit" => "500", "cmprop" => "ids|title",
                                      **continue)
          members.concat((payload.dig("query", "categorymembers") || []).map do |row|
            { "pageid" => row.fetch("pageid"), "ns" => row.fetch("ns"), "title" => row.fetch("title") }
          end)
          continue = payload["continue"]&.except("continue") or break
        end
        members.sort_by { |member| member["pageid"] }
      end

      # title → {"title", "pageid", "revid", "wikitext"} (missing pages absent).
      def wikitexts(api, titles)
        found = {}
        titles.each_slice(BATCH) do |batch|
          payload = Nabu::WikiFetch.continued_query("action" => "query", "format" => "json", "prop" => "revisions",
                                                    "rvprop" => "content|ids", "rvslots" => "main",
                                                    "titles" => batch.join("|")) { |params| get_json(api, params) }
          normalized = (payload.dig("query", "normalized") || []).to_h { |row| [row["to"], row["from"]] }
          (payload.dig("query", "pages") || {}).each_value do |page|
            revision = page.dig("revisions", 0) or next

            found[normalized.fetch(page["title"], page["title"])] =
              { "title" => page["title"], "pageid" => page["pageid"], "revid" => revision["revid"],
                "wikitext" => revision.dig("slots", "main", "*").to_s }
          end
        end
        found
      end

      def index_envelope(member, index, commons)
        { "title" => member["title"], "pageid" => member["pageid"], "revid" => index&.fetch("revid"),
          "wikitext" => index&.fetch("wikitext").to_s, "commons" => commons, "pages" => index_pages(member["title"]) }
      end

      # Every Page: page "<file>/<n>" under the Index, content + level.
      def index_pages(index_title)
        prefix = "#{index_title.delete_prefix('Index:')}/"
        # The generator's batches and the revisions' result-size parts both
        # ride the API's continuation, passed back whole (its `continue`
        # marker included) and merged by page (Nabu::WikiFetch.continued_query).
        payload = Nabu::WikiFetch.continued_query(
          "action" => "query", "format" => "json", "generator" => "allpages",
          "gapnamespace" => PAGE_NS.to_s, "gapprefix" => prefix, "gaplimit" => BATCH.to_s,
          "prop" => "revisions|proofread", "rvprop" => "content|ids", "rvslots" => "main"
        ) { |params| get_json(API_URL, params) }
        pages = payload.dig("query", "pages").each_value.filter_map do |page|
          revision = page.dig("revisions", 0) or next

          { "title" => page["title"], "pageid" => page["pageid"], "revid" => revision["revid"],
            "quality" => page.dig("proofread", "quality"), "wikitext" => revision.dig("slots", "main", "*").to_s }
        end
        pages.sort_by { |page| page_number(page["title"]) }
      end

      def write_tree!(workdir, members, envelopes, poems)
        envelopes.each do |envelope|
          write_json!(File.join(workdir, INDEXES_DIRNAME, "#{envelope['pageid']}.json"), envelope)
        end
        poems.each do |poem|
          page = poem["page"] or next

          write_json!(File.join(workdir, POEMS_DIRNAME, "#{poem['member']['pageid']}.json"),
                      page.merge("title" => poem["member"]["title"]))
        end
        write_json!(File.join(workdir, MEMBERS_FILE), { "category" => CATEGORY, "members" => members })
      end

      def write_json!(target, payload)
        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", "#{JSON.pretty_generate(payload)}\n")
        File.rename("#{target}.tmp", target)
      end

      def pins(members, envelopes)
        {
          "members" => members.map { |member| member["pageid"] },
          "indexes" => envelopes.to_h do |envelope|
            [envelope["pageid"].to_s, [envelope["revid"], envelope.dig("commons", "revid"),
                                       envelope["pages"].map { |page| page["revid"] }]]
          end
        }
      end

      def write_state!(workdir, sha)
        FileUtils.mkdir_p(workdir)
        state = { "last_modified" => nil, "sha256" => sha, "url" => API_URL }
        File.write(File.join(workdir, STATE_FILE), JSON.pretty_generate(state))
      end

      def get_json(api, params)
        sleep(@delay) if @delay.positive? && @requests.to_i.positive?
        @requests = @requests.to_i + 1
        url = "#{api}?#{URI.encode_www_form(params)}"
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError, tries: 3,
                                                  headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT })
        payload = JSON.parse(response.body.to_s)
        raise Nabu::FetchError, "api.php error: #{payload['error']}" if payload.key?("error")

        payload
      rescue JSON::ParserError => e
        raise Nabu::FetchError, "api.php returned unparseable JSON: #{e.message}"
      end
    end
  end
end
