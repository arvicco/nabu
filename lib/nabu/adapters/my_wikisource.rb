# frozen_string_literal: true

require_relative "slavic_wikisource"
require_relative "../eras"

module Nabu
  module Adapters
    # my-wikisource: Burmese literature from Pagan to Konbaung on the
    # Burmese Wikisource (my.wikisource.org), selected by the wiki's own
    # PERIOD categories (the "by era" list, ကဏ္ဍ:ခေတ်အလိုက်ပြစာရင်း).
    #
    # == The census (api.php, 2026-12-25)
    #
    # The six historic period categories and their main-namespace members
    # (the categories also file 51 author pages, namespace 102, which the
    # walk never takes; no page sits in two periods):
    #
    #   category        period                       pages  stone inscr.  admitted
    #   ပုဂံခေတ်         Pagan (Bagan)                  163      142           21
    #   ပင်းယခေတ်        Pinya                           71       59           12
    #   အင်းဝခေတ်        Ava (Inwa)                       9        0            9
    #   တောင်ငူခေတ်      Taungoo                         25        0           25
    #   ညောင်ရမ်းခေတ်    Nyaungyan (Restored Taungoo)    18        2           18
    #   ကုန်းဘောင်ခေတ်   Konbaung                       240        1          240
    #                                                  526      204          325
    #
    # The later era categories (colonial, independence, the military and
    # parliamentary eras) are not walked; a page that ever carries one
    # beside a historic period skips by rule (modern). None does today, and
    # no page in the cone names a translator (the translation rule stays a
    # guard). The texts are keyed directly on the main-namespace page: none
    # of the 526 transcludes a scan (the wiki's 14 scan Indexes serve only
    # later works), so upstream's proofreading levels — the 245 "not yet
    # proofread" Page: pages — do not touch the cone. What a page states is
    # its {{TextQuality|N%}} mark, recorded verbatim (metadata
    # "textquality"); a page without one is recorded "unmarked".
    #
    # == The stone inscriptions are held already (skip by rule)
    #
    # The Pagan and Pinya stone inscriptions (ကျောက်စာများ / ကျောက်စာ, 201
    # pages) are the Ancient Burmese Inscriptions edition the library
    # holds as obi-burmese (OBI, 1,121 faces, dated to the 1360s and
    # beyond). Probe 2026-12-25: three words from the body of each of 21
    # sampled pages searched in obi-burmese — 18 found two or three, three
    # found one. They skip by rule, counted, never doubled. The ink
    # inscriptions (မင်စာ, 24 — painted on temple walls, outside OBI's
    # stone corpus) and the three later stone inscriptions are admitted.
    #
    # == Claims
    #
    # Date: the period category is the work's attributed era (the
    # dynastic span below, class composition); the header's year= is
    # finer when it states one exact year inside the period — "သက္ကရာဇ်
    # N" is the Burmese era (config/eras.yml burmese, +638/639), a bare
    # year is read as CE when it falls inside the period, else as the
    # Burmese era when that falls inside, else not read. A year marked
    # approximate (ခန့် about, ကျော် more than) is not read. The stated
    # value rides verbatim in "year_stated" whatever is read.
    #
    # Language: obr for the Pagan, Pinya and Ava periods (Old Burmese,
    # whose registry band runs to the fall of Ava, 1555); my for Taungoo,
    # Nyaungyan and Konbaung, except a work whose own year falls before
    # 1555 (OLD_BURMESE_END), which is Old Burmese whatever its period. The
    # registry stages my as Middle (1555–1752) and Modern Burmese (from
    # 1752): date-band inference stages each my work by its date; a
    # Taungoo work dated only by its period (1510–1599) straddles the seam
    # and stays bare my.
    #
    # Author: the header's author= (override_author= when set). Genre:
    # the page's most specific verse-form category (GENRES, upstream's
    # own label verbatim, folded in config/kind_map.yml). Variety:
    # ရခိုင်ကဗျာများ (Arakanese poems) → "Arakanese". Base edition: the
    # page's notes section (မှတ်ချက်) when it lists its witnesses, else
    # "unstated".
    class MyWikisource < SlavicWikisource
      API_URL = "https://my.wikisource.org/w/api.php"
      STATE_FILE = ".my-wikisource-fetch.json"
      URN_PREFIX = "urn:nabu:my-wikisource:"
      LANGUAGE = "my"
      HEADER_TEMPLATES = %w[header].freeze
      CATEGORY_NS = "ကဏ္ဍ"
      # The wiki answered 429 to a few fast requests (the 2026-12 scout):
      # a slower pace than the house wiki delay. About 20 requests a fetch.
      DELAY = 3.0

      # The ruled period table: the category name, its English name, the
      # dynastic span (the conventional spans of the Burmese dynasties, as
      # in G. E. Harvey, History of Burma, 1925), and the lect it claims.
      Period = Data.define(:category, :name, :not_before, :not_after, :lect)
      PERIODS = [
        Period.new(category: "ပုဂံခေတ်", name: "Pagan", not_before: 1044, not_after: 1297, lect: "obr"),
        Period.new(category: "ပင်းယခေတ်", name: "Pinya", not_before: 1297, not_after: 1364, lect: "obr"),
        Period.new(category: "အင်းဝခေတ်", name: "Ava", not_before: 1364, not_after: 1555, lect: "obr"),
        Period.new(category: "တောင်ငူခေတ်", name: "Taungoo", not_before: 1510, not_after: 1599, lect: "my"),
        Period.new(category: "ညောင်ရမ်းခေတ်", name: "Nyaungyan", not_before: 1599, not_after: 1752, lect: "my"),
        Period.new(category: "ကုန်းဘောင်ခေတ်", name: "Konbaung", not_before: 1752, not_after: 1885, lect: "my")
      ].freeze

      # The last year of Old Burmese, the registry's obr band end (the fall
      # of Ava to Taungoo, 1555): a work dated wholly before it is obr.
      OLD_BURMESE_END = 1555

      CONE = PERIODS.map do |period|
        Cone.new(category: "Category:#{period.category}", depth: 0, label: period.category)
      end.freeze
      EXCLUSIONS = {}.freeze

      # Stone-inscription categories, and the periods whose stone
      # inscriptions obi-burmese holds.
      STONE = %w[ကျောက်စာများ ကျောက်စာ].freeze
      STONE_HELD_PERIODS = %w[ပုဂံခေတ် ပင်းယခေတ်].freeze
      # The later era categories of the same by-era list: a page carrying
      # one is a modern work.
      MODERN_ERAS = [
        "ကိုလိုနီခေတ်", "ကိုလိုနိခေတ်", "လွတ်လပ်ပြီးခေတ်", "ပါလီမန်ခေတ်", "တော်လှန်ရေးကောင်စီခေတ်", "မဆလခေတ်",
        "နိုင်ငံတော်ငြိမ်ဝပ်ပိပြားမှု တည်ဆောက်ရေးအဖွဲ့ခေတ်", "နိုင်ငံတော်အေးချမ်းသာယာရေးနှင့် ဖွံ့ဖြိုးရေးကောင်စီခေတ်",
        "ပြည်ထောင်စုလွှတ်တော်ခေတ်", "နိုင်ငံတော်စီမံအုပ်ချုပ်ရေးကောင်စီခေတ်"
      ].freeze

      # The verse-form and medium categories, most specific first (the
      # generic "Burmese poems" and "poem" last). Upstream's label → gloss.
      GENRES = {
        "ရတု" => "yadu", "လင်္ကာ" => "linka", "တေးထပ်" => "tedat", "လေးချိုးကြီး" => "great lay-chyo",
        "လေးချိုး" => "lay-chyo", "ဒွေးချိုး" => "dwe-chyo", "လွမ်းချင်း" => "lwan-chin", "လူးတား" => "luta",
        "တျာချင်း" => "tya-chin", "တျာဘွဲ့သီချင်း" => "tya song", "တမ်းချင်း" => "tam-chin",
        "အဲချင်း" => "e-chin", "အိုင်ချင်း" => "aing-chin", "ဧချင်း" => "eigyin", "ဒုံးချင်း" => "don-chin",
        "အန်ချင်း" => "an-chin", "ကာချင်း" => "ka-chin", "ညည်းချင်း" => "nyi-chin", "ငိုချင်း" => "ngo-chin",
        "သာချင်း" => "tha-chin", "ပတ်ပျိုး" => "patpyo", "ဘောလယ်" => "bawle", "ကောက်စိုက်တေး" => "rice-planting song",
        "ဗုံကြီးသံ" => "bon-gyi song", "သီချင်းခန့်" => "thachin-gan", "ခွန်းထောက်" => "khun-dauk",
        "မြန်မာမဟာဂီတ" => "Mahagita song", "ပျို့" => "pyo", "ရကန်" => "yagan", "မော်ကွန်း" => "mawgun",
        "မေတ္တာစာ" => "myitta-sa (verse letter)", "မင်စာ" => "ink inscription",
        "ကျောက်စာများ" => "stone inscription", "ကျောက်စာ" => "stone inscription",
        "အုတ်ခွက်စာ" => "inscribed votive tablet",
        "မြန်မာကဗျာများ" => "Burmese poem", "ကဗျာ" => "poem"
      }.freeze
      VARIETIES = { "ရခိုင်ကဗျာများ" => "Arakanese" }.freeze

      # The notes/witness and reference sections, and the misspelt "see
      # also" heading one page writes (စကား + ZWNJ + ေ, verbatim — the
      # escape keeps the invisible joiner visible, hence its own push).
      APPARATUS_HEADINGS_MY = "မှတ်ချက်|မှတ်ချက်များ|ကိုးကား|ကိုးကားချက်|ကိုးကားချက်များ"
                              .split("|").push("စကား\u200cေ").freeze
      BURMESE_DIGITS = "၀၁၂၃၄၅၆၇၈၉"
      ERA_MARK = /သက္ကရာဇ်|သကရာဇ်|ကောဇာ/
      APPROXIMATE = /ခန့်|ကျော်|လောက်|\?/

      MANIFEST = Nabu::SourceManifest.new(
        id: "my-wikisource",
        name: "Burmese Wikisource — Burmese literature by period, Pagan to Konbaung",
        license: "Hosted texts PD (the pages' {{PD-old}}); the transcription layer Creative Commons " \
                 "Attribution-ShareAlike 4.0 (my.wikisource.org footer, verified 2026-12-25) → " \
                 "attribution, credit the Wikisource contributors",
        license_class: "attribution",
        upstream_url: "https://my.wikisource.org/",
        parser_family: "wikisource-slavic",
        credit: "Burmese Wikisource (my.wikisource.org) contributors, CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      def initialize(delay: DELAY, http: Nabu::ZipFetch.default_http)
        super
      end

      # The page's period rows, in table order (one, at census).
      def periods_of(envelope)
        labels = Array(envelope["cone"]) | page_categories(envelope)
        PERIODS.select { |period| labels.include?(period.category) }
      end

      # The header year= → [not_before, not_after] inside +period+, or nil
      # (class note: Burmese era when marked, a bare year as CE or as the
      # Burmese era when it lands inside the period, approximate not read).
      def stated_year(value, period)
        return nil if value.nil? || value.match?(APPROXIMATE)

        digits = value.tr(BURMESE_DIGITS, "0123456789").scan(/\d{3,4}/)
        return nil unless digits.size == 1

        year = Integer(digits.first, 10)
        return inside(era_year(year), period) if value.match?(ERA_MARK)

        inside([year, year], period) || inside(era_year(year), period)
      end

      private

      def parser
        @parser ||= WikisourceSlavicParser.new(header_templates: header_templates,
                                               apparatus_headings: APPARATUS_HEADINGS + APPARATUS_HEADINGS_MY)
      end

      # A heading line always opens a new block in MediaWiki; the shared
      # parser splits blocks at blank lines only and hoists every heading
      # of a block onto its text (the last one wins), so the ratu pages
      # that write "===N===" straight above each quotation lost all but
      # the last section. A blank line around every heading restores the
      # wiki's own blocks before the parse.
      def parsed(envelope)
        pageid = envelope.fetch("pageid")
        unless @parsed&.first == pageid
          wikitext = envelope.fetch("wikitext").gsub(/^(={2,6}[^\n]*={2,6})[ \t]*$/) { "\n#{::Regexp.last_match(1)}\n" }
          @parsed = [pageid, parser.parse(wikitext)]
        end
        @parsed.last
      end

      def page_categories(envelope)
        Array(envelope["categories"]).map { |category| category.sub(/\A[^:]+:/, "") }
      end

      def page_skip_reason(envelope, _result)
        categories = page_categories(envelope)
        modern = categories.find { |category| MODERN_ERAS.include?(category) }
        return "modern work (a post-1885 era category: #{modern})" if modern

        stone = STONE.any? { |category| categories.include?(category) }
        held = periods_of(envelope).any? { |period| STONE_HELD_PERIODS.include?(period.category) }
        return "stone inscription held in obi-burmese (the Ancient Burmese Inscriptions edition)" if stone && held

        nil
      end

      def language_for(envelope, result)
        period = periods_of(envelope).first
        return LANGUAGE unless period

        span = stated_year(header_value(result.header, %w[year]), period)
        return "obr" if span && span.last < OLD_BURMESE_END

        period.lect
      end

      def extra_metadata(envelope, result)
        period = periods_of(envelope).first
        header = result.header.transform_values { |value| Nabu::Normalize.nfc(value) }
        categories = page_categories(envelope)
        {
          "author" => header_value(header, %w[override_author]) || header_value(header, %w[author]),
          "notes" => header_value(header, %w[notes]),
          "period" => period && "#{period.name} (#{period.category})",
          "year_stated" => header_value(header, %w[year]),
          "date" => (typed_date(period, header_value(header, %w[year])) if period),
          "genre" => GENRES.keys.find { |label| categories.include?(label) },
          "variety" => VARIETIES.find { |label, _| categories.include?(label) }&.last,
          "textquality" => textquality(envelope, header) || "unmarked"
        }.compact
      end

      def typed_date(period, stated)
        span = stated_year(stated, period)
        if span
          raw = Nabu::Normalize.nfc("year= #{stated} (#{period.name} period)")
          return { "not_before" => span.first, "not_after" => span.last, "class" => "composition", "raw" => raw }
        end

        { "not_before" => period.not_before, "not_after" => period.not_after, "class" => "composition",
          "raw" => "#{period.name} period (#{period.category}), #{period.not_before}–#{period.not_after}" }
      end

      def era_year(year)
        conversion = Nabu::Eras.default.to_ce("burmese", year)
        [conversion.not_before, conversion.not_after]
      end

      def inside(span, period)
        return nil unless span.first >= period.not_before && span.last <= period.not_after + 1

        span
      end

      def textquality(envelope, _header)
        envelope.fetch("wikitext")[/\{\{\s*TextQuality\s*\|\s*([^}|]+?)\s*\}\}/i, 1]
      end

      def base_edition(_envelope, result)
        notes = result.apparatus.find { |heading, _| heading.start_with?("မှတ်ချက်") }
        lines = notes ? notes[1].split("\n").map { |line| line.sub(/\A[:;*#\s]+/, "").strip }.reject(&:empty?) : []
        lines.empty? ? "unstated" : Nabu::Normalize.nfc(lines.join(" · "))
      end
    end
  end
end
