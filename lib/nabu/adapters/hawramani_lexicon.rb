# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "nokogiri"
require "uri"
require "zlib"

require_relative "../fetch/zip_fetch"
require_relative "../fetch/wiki_fetch"
require_relative "../redirect_follow"
require_relative "../normalize"
require_relative "../paced_crawl"
require_relative "source_read"

module Nabu
  module Adapters
    # hawramani-lexicon: The Arabic Lexicon (arabiclexicon.hawramani.com),
    # Ikram Hawramani's entry-segmented hyperdictionary of the classical
    # Arabic lexicographical tradition — Kitāb al-ʿAin, the Ṣiḥāḥ, the
    # Muḥkam, Lisān al-ʿArab, al-Qāmūs al-Muḥīṭ, Tāj al-ʿArūs and some forty
    # more — one WordPress post per headword spelling, each post carrying
    # the entries every component dictionary files under that spelling.
    # (lexicon.hawramani.com, the name the site is sometimes cited by, does
    # not resolve; the site answers only at arabiclexicon.hawramani.com.)
    #
    # == License
    #
    # Every page's footer, verbatim (read 2026-12-13): "Software and
    # presentation © 2026 Hawramani.com. All texts belong to the public
    # domain." The Terms of Use page (a stock template naming "Lisaan.net")
    # grants no further licence and restricts nothing about the texts; the
    # About page states none. robots.txt (read 2026-12-13) disallows only
    # /wp-admin/, the login and register pages, trackbacks, feeds, embeds,
    # the search (/?s=) and author pages — the entry posts and the
    # dictionary index pages are open. The texts are taken as the footer
    # states them, class open, credited to the site; the CONTEMPORARY
    # components the site also carries are not public domain whatever the
    # footer says, and are excluded by rule (COMPONENTS, below).
    #
    # == Upstream's delivery grains (census 2026-12-13)
    #
    # - the dictionary listing (POST admin-ajax.php action=
    #   get_dictionary_listing) — 51 component dictionaries (the home page
    #   still says "47 dictionaries" and "229437 entries"; its own boxes list
    #   45, the six newest contemporary works missing). Read once at the
    #   census; never fetched by the adapter: COMPONENTS is the table.
    # - the per-dictionary INDEX PAGE (/<dictionary-slug>/, a category
    #   archive) — TAKEN as the census: every headword the dictionary files,
    #   letter by letter, each a link /<post-slug>/?book=<category id>. Only
    #   the ADMITTED components' index pages are fetched (indexes/<code>.html).
    # - the ENTRY POST (/<post-slug>/) — TAKEN; the COMPONENT DICTIONARY is
    #   the document. The canonical post page shows every component's entry
    #   under that spelling (div.definition-container, credited by a link to
    #   the component's index page); the ?book=N variant the index links to
    #   shows one component's only, so the crawl asks the canonical page
    #   ONCE per post and every admitted component sharing it reads it.
    #   Stored gzipped verbatim (entries/<post-slug>.html.gz, the slug in
    #   the site's own lowercase percent-encoding). The "Similar and related
    #   entries" block under the article belongs to OTHER posts and is never
    #   read.
    # - an entry post on which only EXCLUDED components sit — rejected
    #   grain: never in the census, so never crawled; a specimen on disk is
    #   skipped by rule with the component it carries.
    # - the sitemaps (148 post sitemaps, 147,474 post URLs) — REJECTED: a
    #   blind list of every spelling, including posts that hold no entry at
    #   all (the site's own "entry_count_0" posts) and posts only excluded
    #   components file; the index pages are the exact census instead.
    # - the ?p=<id>#<anchor> permalinks, the search, the per-letter
    #   browsing reel — navigation, never fetched.
    #
    # == Reconciliation (census 2026-12-13)
    #
    # 26 of the 51 index pages were read at the census (the request budget
    # of a fixture visit); their link counts are the "entries" column of
    # the components table in this source's config comment. The 25
    # admitted ones among them list 124,925 headword links over 64,553
    # distinct posts (the classical lexica share their root spellings: Lisān
    # 9,245, Tāj 11,835 and the Qāmūs 10,325 overlap heavily). The 15
    # admitted components not read are small or share the same root
    # spellings (two more read last, 4,855 links, added 106 posts). The
    # exact universe is the first census's union, logged at the crawl's
    # SEED line; held + ledgered must account for it.
    #
    # == The fetch (the paced-crawl rail, architecture §19)
    #
    # Every sync re-reads the admitted components' index pages (paced; an
    # index listing no headword, or fewer than INDEX_FLOOR of the held
    # page's, aborts before anything lands), then ENTRY_CRAWL takes one
    # paced GET per post in the census order (the components in COMPONENTS
    # order, each index's own order, a post shared with an earlier
    # component asked once), SLICE posts a sync, held = entries/<post>.
    # Paced at DELAY = 5 s (robots.txt names no delay). Ledgered in
    # .hawramani-lexicon-crawl.json and never re-asked: 403/404/410
    # ("denied"), a timeout after the retries ("timeout-stuck"; the 37 of
    # the first read are re-asked once, STUCK_RELEASE). A 5xx, or a 200
    # that is not an entry post (a maintenance or challenge page), is the
    # engine's unserved rule: asked once more, recorded with status and
    # date, asked again at the next sync (the old "server-error" and
    # "no-entry" classes hand their ids to that record). A held post is
    # never re-fetched.
    #
    # == Documents and entries
    #
    # Document = one admitted component dictionary, a DictionaryDocument
    # whose shelf slug is the component's code (COMPONENTS), minted as soon
    # as one of its posts is held (a long crawl loads periodically, so the
    # shelves fill as it goes; discovery_skips names what is still to come).
    # Entry = one div.definition-container of that component on a held
    # post:
    #
    #   entry_id  the post id (body class postid-N, the site's ?p=N); a
    #             second entry of the same component on the same post is
    #             "<N>.2", and so on, in page order
    #   key_raw   the post's headword as the page title prints it
    #   headword  the same, NFC; headword_folded its house Arabic search
    #             form (Normalize.search_form, language ara)
    #   body      the entry text, line breaks kept (<br>, block elements),
    #             whitespace collapsed, otherwise verbatim — including the
    #             Tāj's "{" and "!" headword markers and the typists' slips
    #   annotations  permalink (the site's ?p=N#<anchor>), post_id, and
    #             meta_language for the bilingual components (Dozy fr,
    #             Salmoné en)
    #
    # The site gives ONE headword per post — the spelling the post is
    # filed under (a bare root in the root-ordered lexica, a vocalized or
    # article-bearing word in the term dictionaries); it states no separate
    # root or lemma, so none is claimed. A post an index lists that does not
    # carry that component's entry adds nothing (upstream's own
    # inconsistency, never invented).
    #
    # == Mined axes (declared)
    #
    # The component's death year (the site's "(d. 1311 CE)") rides the
    # shelf title; a dictionary shelf carries no document dates or places
    # (Muʿjam al-Buldān's headwords are toponyms, but without coordinates —
    # a later place-link lane, not a document place). Language ara on every
    # shelf (config/lect_overrides.yml). Script Arab.
    class HawramaniLexicon < Nabu::Adapter
      SLUG = "hawramani-lexicon"
      BASE_URL = "https://arabiclexicon.hawramani.com"
      POST_URL = "#{BASE_URL}/%s/".freeze
      LANGUAGE = "ara"

      INDEX_DIRNAME = "indexes"
      ENTRY_DIRNAME = "entries"
      ENTRY_EXT = ".html.gz"
      LEDGER_FILE = ".hawramani-lexicon-crawl.json"

      # const: crawl politeness pause, not a corpus claim — robots.txt names
      # no delay; one request every five seconds, the house pace.
      DELAY = 5.0
      # 720 posts a slice, one hour paced.
      SLICE = 720
      TIMEOUT_ATTEMPTS = 3
      TIMEOUT_BACKOFF = 5.0
      OUTAGE_RUN = 3
      NO_ENTRY = "no-entry"
      STUCK = "timeout-stuck"
      SERVER_ERROR = "server-error"
      # A re-read index page listing fewer headwords than this share of the
      # held page's is a broken page, never a dictionary that shrank.
      INDEX_FLOOR = 0.9
      # A 200 that is not an entry post (a maintenance or challenge page —
      # WordPress answers a post it does not have with a 404) is no verdict
      # on a listed post: it is the engine's unserved rule, asked again at
      # the next sync. The old "no-entry" class, ledgered for good before
      # this rule, hands its ids to that record (unserved_from).
      ENTRY_CRAWL = Nabu::PacedCrawl::Spec.new(
        name: "entries", ledger_file: LEDGER_FILE,
        classes: { denied: "denied", empty: NO_ENTRY, timeout: STUCK },
        subclasses: { timeout: [SERVER_ERROR] }, unserved_from: [SERVER_ERROR, NO_ENTRY],
        delay: DELAY, slice: SLICE, timeout_attempts: TIMEOUT_ATTEMPTS, timeout_backoff: TIMEOUT_BACKOFF,
        outage_statuses: [:timeout], outage_run: OUTAGE_RUN,
        schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 8, stop_after_zero_slices: 1)
      )
      LEDGER_CLASSES = ENTRY_CRAWL.class_names.freeze
      DENIED_STATUSES = [403, 404, 410].freeze
      SERVER_ERRORS = (500..599).to_a.freeze
      ENTRY_MARK = 'class="dictionary-entry-content"'
      # The one-time release (PacedCrawl::Release) of the posts ledgered
      # "timeout-stuck": a timeout after the retries says nothing about the
      # post (37 on the live ledger, 2026-12-21, beside 70,387 held — the
      # site answered the rest). Run once under its marker: the next sync
      # asks them again in census order; one that times out again is
      # ledgered again and stays.
      STUCK_RELEASE = Nabu::PacedCrawl::Release.new(
        name: "timeout-stuck-2026-12", ledger_class: STUCK, select: ->(_id) { true },
        note: "re-asking %<count>d posts ledgered timeout-stuck"
      )
      UNRESERVED = /[A-Za-z0-9\-._~]/

      # One component dictionary of the site. +upstream+ is the site's own
      # slug for it (its index page, and the credit link on every entry);
      # +verdict+ is :premodern, :modern_pd (author dead more than seventy
      # years) — both admitted — or :contemporary / :duplicate — excluded.
      Component = Data.define(:code, :upstream, :title, :author, :date, :verdict, :note, :meta_language) do
        def admitted? = %i[premodern modern_pd].include?(verdict)
        def index_url = "#{HawramaniLexicon::BASE_URL}/#{upstream}/"
        def shelf_title = "#{title} — #{author} (#{date})"
      end

      def self.component(code, upstream, title, author, date, verdict, note: nil, meta_language: nil)
        Component.new(code: code, upstream: upstream, title: title, author: author, date: date,
                      verdict: verdict, note: note, meta_language: meta_language)
      end
      private_class_method :component

      # The 51 components of the dictionary listing (2026-12-13), in the
      # order the home page lists them (by the author's death), the six the
      # home page omits after. Titles and dates as the site states them;
      # the death years of the excluded contemporary authors are the
      # standard reference dates.
      COMPONENTS = [
        component("gharib-al-quran-ibn-abbas", "abdullah-ibn-abbas-gharib-al-quran-fi-shir-al-arab",
                  "Gharīb al-Qurʾān fī Shiʿr al-ʿArab", "ʿAbdullāh ibn ʿAbbās", "d. 687 CE", :premodern),
        component("kitab-al-ain", "al-khalil-b-ahmad-al-farahidi-kitab-al-ain",
                  "Kitāb al-ʿAin", "al-Khalīl b. Aḥmad al-Farāhīdī", "d. 786 CE", :premodern),
        component("ishtiqaq-al-asma", "al-asmai-ishtiqaq-al-asma",
                  "Ishtiqāq al-Asmāʾ", "al-Aṣmaʿī", "d. 831 CE", :premodern),
        component("al-farq", "ibn-abi-thabit-al-lughawi-al-farq",
                  "al-Farq", "Ibn Abī Thābit al-Lughawī", "c. 835 CE", :premodern),
        component("gharib-al-hadith-abu-ubayd", "abu-ubayd-al-qasim-bin-salam-gharib-al-hadith",
                  "Gharīb al-Ḥadīth", "Abū ʿUbayd al-Qāsim bin Salām al-Harawī", "d. 838 CE", :premodern),
        component("risalat-al-khatt", "ibn-qutayba-al-dinawari-risalat-al-khatt-wa-l-qalam",
                  "Risālat al-Khaṭṭ wa-l-Qalam", "Ibn Qutayba al-Dīnawarī", "d. 885 CE", :premodern),
        component("al-mudhakkar-wal-muannath", "ibn-al-tustari-al-mudhakkar-wa-l-muannath",
                  "al-Mudhakkar wa-l-Muʾannath", "Ibn al-Tustarī al-Kātib", "d. 896 CE", :premodern,
                  note: "the site's description gives d. 972 CE / 361 AH; its heading 896"),
        component("al-asharat", "ghulam-thalab-al-asharat-fi-gharib-al-lugha",
                  "al-ʿAsharāt fī Gharīb al-Lugha", "Ghulām Thaʿlab", "d. 957 CE", :premodern),
        component("al-muhit-fil-lugha", "al-sahib-bin-abbad-al-muhit-fi-l-lugha",
                  "al-Muḥīṭ fī l-Lugha", "al-Ṣāḥib bin ʿAbbād", "d. c. 995 CE", :premodern),
        component("al-sihah", "ismail-bin-hammad-al-jawhari-taj-al-lugha-wa-sihah-al-arabiya",
                  "Tāj al-Lugha wa Ṣiḥāḥ al-ʿArabīya", "Ismāʿīl bin Ḥammād al-Jawharī", "d. 1003 CE", :premodern),
        component("maqayis-al-lugha", "ibn-faris-maqayis-al-lugha",
                  "Maqāyīs al-Lugha", "Ibn Fāris", "d. 1004 CE", :premodern),
        component("al-muhkam", "ibn-sida-al-mursi-al-muhkam-wa-l-muhit-al-aazam",
                  "al-Muḥkam wa-l-Muḥīṭ al-Aʿẓam", "Ibn Sīda al-Mursī", "d. 1066 CE", :premodern),
        component("mufradat-al-raghib", "al-raghib-al-isfahani-al-mufradat-fi-gharib-al-quran",
                  "al-Mufradāt fī Gharīb al-Qurʾān", "al-Rāghib al-Iṣfahānī", "d. c. 1109 CE", :premodern),
        component("asas-al-balagha", "al-zamakhshari-asas-al-balagha",
                  "Asās al-Balāgha", "al-Zamakhsharī", "d. 1143 CE", :premodern),
        component("al-majmu-al-mughith",
                  "abu-musa-al-madini-al-majmu-al-mughith-fi-gharibay-al-quran-wa-l-hadith",
                  "al-Majmūʿ al-Mughīth fī Gharībay al-Qurʾān wa-l-Ḥadīth", "Abū Mūsā al-Madīnī", "d. 1185 CE",
                  :premodern),
        component("al-nihaya", "ibn-al-athir-al-jazari-al-nihaya-fi-gharib-al-hadith-wa-l-athar",
                  "al-Nihāya fī Gharīb al-Ḥadīth wa-l-Athar", "Ibn al-Athīr al-Jazarī", "d. 1210 CE", :premodern),
        component("al-mughrib", "al-mutarrizi-al-mughrib-fi-tartib-al-murib",
                  "al-Mughrib fī Tartīb al-Muʿrib", "al-Muṭarrizī", "d. 1213 CE", :premodern),
        component("mujam-al-buldan", "yaqut-al-hamawi-mujam-al-buldan",
                  "Muʿjam al-Buldān", "Yāqūt al-Ḥamawī", "d. 1229 CE", :premodern),
        component("al-shawarid", "al-saghani-al-shawarid",
                  "al-Shawārid", "al-Ṣaghānī", "d. 1252 CE", :premodern),
        component("al-ubab", "al-saghani-al-ubab-al-zakhir-wa-l-lubab-al-fakhir",
                  "al-ʿUbāb al-Zākhir wa-l-Lubāb al-Fākhir", "al-Ṣaghānī", "d. 1252 CE", :premodern),
        component("mukhtar-al-sihah", "zayn-al-din-al-razi-mukhtar-al-sihah",
                  "Mukhtār al-Ṣiḥāḥ", "Zayn al-Dīn al-Rāzī", "d. 1266 CE", :premodern),
        component("al-alfaz-al-mukhtalifa", "ibn-malik-al-alfaz-al-mukhtalifa-fi-l-maani-al-mutalifa",
                  "al-Alfāẓ al-Mukhtalifa fī l-Maʿānī al-Muʾtalifa", "Ibn Mālik", "d. 1274 CE", :premodern),
        component("al-itimad", "ibn-malik-al-itimad-fi-nazair-al-za-wa-l-dad",
                  "al-Iʿtimād fī Naẓāʾir al-Ẓāʾ wa-l-Ḍād", "Ibn Mālik", "d. 1274 CE", :premodern),
        component("lisan-al-arab", "ibn-manzur-lisan-al-arab",
                  "Lisān al-ʿArab", "Ibn Manẓūr", "d. 1311 CE", :premodern),
        component("tuhfat-al-arib", "abu-hayyan-al-gharnati-tuhfat-al-arib-bi-ma-fi-l-quran-min-al-gharib",
                  "Tuḥfat al-Arīb bi-mā fī l-Qurʾān min al-Gharīb", "Abū Ḥayyān al-Gharnāṭī", "d. 1344 CE",
                  :premodern),
        component("al-misbah-al-munir", "al-fayyumi-al-misbah-al-munir-fi-gharib-al-sharh-al-kabir",
                  "al-Miṣbāḥ al-Munīr fī Gharīb al-Sharḥ al-Kabīr", "al-Fayyūmī", "d. 1368 CE", :premodern),
        component("al-tarifat", "al-sharif-al-jurjani-kitab-al-tarifat",
                  "Kitāb al-Taʿrīfāt", "al-Sharīf al-Jurjānī", "d. 1413 CE", :premodern),
        component("al-qamus-al-muhit", "firuzabadi-al-qamus-al-muhit",
                  "al-Qāmūs al-Muḥīṭ", "al-Fīrūzābādī", "d. 1414 CE", :premodern),
        component("maqalid-al-ulum", "al-suyuti-mujam-maqalid-al-ulum-fi-l-hudud-wa-l-rusum",
                  "Muʿjam Maqālīd al-ʿUlūm fī l-Ḥudūd wa-l-Rusūm", "al-Suyūṭī", "d. 1505 CE", :premodern),
        component("al-muhadhdhib", "al-suyuti-al-muhadhdhib-fi-ma-waqaa-fi-l-quran-min-al-muarrab",
                  "al-Muhadhdhib fī-mā Waqaʿa fi l-Qurʾān min al-Muʿarrab", "al-Suyūṭī", "d. 1505 CE", :premodern),
        component("majma-bihar-al-anwar",
                  "al-fattini-majma-bihar-al-anwar-fi-gharaib-al-tanzil-wa-lataif-al-akhbar",
                  "Majmaʿ Biḥār al-Anwār fī Gharāʾib al-Tanzīl wa Laṭāʾif al-Akhbār", "Muḥammad al-Fattinī",
                  "d. 1578 CE", :premodern),
        component("al-tawqif", "al-munawi-al-tawqif-ala-muhimmat-al-taarif",
                  "al-Tawqīf ʿalā Muhimmāt al-Taʿārīf", "al-Munāwī", "d. 1622 CE", :premodern),
        component("kashf-al-zunun", "katip-celebi-haji-khalifa-kashf-al-zunun",
                  "Kashf al-Ẓunūn ʿan Asāmī al-Kutub wa-l-Funūn", "Kâtip Çelebi (Ḥājī Khalīfa)", "d. 1657 CE",
                  :premodern),
        component("dastur-al-ulama", "ahmadnagari-dastur-al-ulama-or-jami-al-ulum-fi-istilahat-al-funun",
                  "Dastūr al-ʿUlamāʾ, or Jāmiʿ al-ʿUlūm fī Iṣṭilāḥāt al-Funūn", "Aḥmadnagarī",
                  "d. 18th century CE", :premodern),
        component("kashshaf-istilahat", "al-tahanawi-kashshaf-is%e1%b9%adilahat-al-funun-wa-l-ulum",
                  "Kashshāf Iṣṭilāḥāt al-Funūn wa-l-ʿUlūm", "al-Tahānawī", "d. 1777 CE", :premodern),
        component("taj-al-arus", "murtada-al-zabidi-taj-al-arus-fi-jawahir-al-qamus",
                  "Tāj al-ʿArūs fī Jawāhir al-Qāmūs", "Murtaḍā al-Zabīdī", "d. 1790 CE", :premodern),
        component("lane", "william-edward-lane-arabic-english-lexicon",
                  "Arabic-English Lexicon", "Edward William Lane", "d. 1876", :duplicate,
                  note: "held from the Perseus/Alpheios TEI as lane-lexicon (entry-segmented, " \
                        "root-grouped) — excluded as a duplicate", meta_language: "en"),
        component("dozy-supplement", "supplement-aux-dictionnaires-arabes-by-reinhart-dozy",
                  "Supplément aux dictionnaires arabes", "Reinhart Dozy", "d. 1883 CE", :modern_pd,
                  meta_language: "fr"),
        component("salmone", "habib-anthony-salmone-an-advanced-learners-arabic-english-dictionary",
                  "An Advanced Learner's Arabic-English Dictionary", "Habib Anthony Salmoné", "1889",
                  :modern_pd, note: "published 1889; the author, born 1860, died long before 1956",
                              meta_language: "en"),
        component("abjad-al-ulum", "siddiq-hasan-khan-abjad-al-ulum",
                  "Abjad al-ʿUlūm", "Ṣiddīq Ḥasan Khān", "d. 1890", :modern_pd),
        component("mufradat-al-farahi", "hamiduddin-farahi-mufradat-al-quran",
                  "Mufradāt al-Qurʾān", "Ḥamīd al-Dīn al-Farāhī", "d. 1930 CE", :modern_pd),
        component("min-balaghat-al-quran", "ahmad-ahmad-al-badawi-min-balaghat-al-quran",
                  "Min Balāghat al-Qurʾān", "Aḥmad Aḥmad al-Badawī", "d. c. 1968 CE", :contemporary),
        component("al-tarifat-al-fiqhiya", "al-barakati-al-tarifat-al-fiqhiya",
                  "al-Taʿrīfāt al-Fiqhīya", "al-Barakatī", "d. 1975 CE", :contemporary),
        component("al-mustalahat-al-arbaa", "maududi-al-mustalahat-al-arbaa-fi-l-quran",
                  "al-Muṣṭalaḥāt al-Arbaʿa fī l-Qurʾān", "Mawdūdī", "d. 1979 CE", :contemporary),
        component("qaboos-arab-names", "sultan-qaboos-encyclopedia-of-arab-names",
                  "Encyclopedia of Arab Names", "Sultan Qaboos University", "1985", :contemporary),
        component("al-mujam-al-wasit", "academy-of-the-arabic-language-in-cairo-al-mujam-al-wasit",
                  "al-Muʿjam al-Wasīṭ", "Academy of the Arabic Language in Cairo", "1960", :contemporary),
        component("mujam-al-lugha-al-muasira", "ahmad-mukhtar-umar-mujam-al-lugha-al-arabiya-al-muasira",
                  "Muʿjam al-Lugha al-ʿArabīya al-Muʿāṣira", "Aḥmad Mukhtār ʿUmar", "d. 2003", :contemporary),
        component("mujam-al-sawab", "ahmad-mukhtar-umar-mujam-al-sawab-al-lughawi",
                  "Muʿjam al-Ṣawāb al-Lughawī", "Aḥmad Mukhtār ʿUmar", "d. 2003", :contemporary),
        component("al-ijaz-al-bayani", "aisha-abd-al-rahman-al-ijaz-al-bayani-lil-quran",
                  "al-Iʿjāz al-Bayānī lil-Qurʾān", "ʿĀʾisha ʿAbd al-Raḥmān", "d. 1998", :contemporary),
        component("mukhtasar-al-ibarat", "al-dawsari-mukhtasar-al-ibarat-li-mujam-mustalahat-al-qiraat",
                  "Mukhtaṣar al-ʿIbārāt li-Muʿjam Muṣṭalaḥāt al-Qirāʾāt", "al-Dawsarī", "contemporary",
                  :contemporary),
        component("ma-waqaa-bi-ghayr-lughat-al-arab",
                  "muhammad-taqi-ud-din-al-hilali-ma-waqaa-fi-l-quran-bi-ghayr-lughat-al-arab",
                  "Mā Waqaʿa fī l-Qurʾān bi Ghayr Lughat al-ʿArab", "Muḥammad Taqī al-Dīn al-Hilālī", "d. 1987",
                  :contemporary)
      ].freeze
      BY_CODE = COMPONENTS.to_h { |c| [c.code, c] }.freeze
      BY_UPSTREAM = COMPONENTS.to_h { |c| [c.upstream.downcase, c] }.freeze
      ADMITTED = COMPONENTS.select(&:admitted?).freeze

      CREDIT = "The Arabic Lexicon, Ikram Hawramani (arabiclexicon.hawramani.com)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "The Arabic Lexicon (Hawramani) — the classical Arabic dictionaries, entry by entry",
        license: "Public domain as the site states it — every page's footer, verbatim: \"Software and " \
                 "presentation © 2026 Hawramani.com. All texts belong to the public domain.\" The " \
                 "contemporary components the site also carries are excluded. Credit: The Arabic Lexicon, " \
                 "Ikram Hawramani (arabiclexicon.hawramani.com)",
        license_class: "open",
        upstream_url: "#{BASE_URL}/",
        parser_family: "hawramani-html",
        credit: CREDIT
      )

      # One entry container of a post: the component's upstream slug (as
      # its credit link spells it, downcased), the permalink, the text.
      Container = Data.define(:upstream, :permalink, :body)

      def self.manifest = MANIFEST

      # Entries, not passages — SyncRunner/Rebuild load through
      # Store::DictionaryLoader (architecture §11).
      def self.content_kind = :dictionary

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "The Arabic Lexicon home page", zip_url: MANIFEST.upstream_url, metadata_url: nil,
          state_subdir: "", liveness_only: true
        )]
      end

      # -- the page readers (class methods: pure functions of the HTML) -------

      # A link or path → the post id: its last path segment in the site's
      # own lowercase percent-encoding (unreserved ASCII kept), so the same
      # post always maps to the same file name.
      def self.post_id(href)
        path = href.to_s.strip.sub(%r{\A[a-z][a-z0-9+.-]*://[^/]*}i, "").split(/[?#]/, 2).first.to_s
        segment = path.split("/").reject(&:empty?).last.to_s
        decoded = URI.decode_www_form_component(segment)
        decoded.b.chars.map { |char| char.match?(UNRESERVED) ? char : format("%%%02x", char.ord) }.join
      rescue ArgumentError
        nil
      end

      # An index page → its post ids, in the page's order, each once.
      def self.index_ids(html)
        Nokogiri::HTML(html).css("a.letter-nav-post-link").filter_map { |a| post_id(a["href"]) }
                                                          .reject(&:empty?).uniq
      end

      # One saved entry post, read. Pure: no I/O, no network.
      class Page
        attr_reader :post_id, :headword, :containers

        def initialize(html)
          doc = Nokogiri::HTML(html)
          article = doc.at_css("div.page-outer > article")
          raise Nabu::ParseError, "not an entry post (no article)" if article.nil?

          @post_id = doc.at_css("body")&.[]("class").to_s[/\bpostid-(\d+)\b/, 1]
          raise Nabu::ParseError, "not an entry post (no post id)" if @post_id.nil?

          @headword = squish(article.at_css("h1.dictionary-entry-title")&.text)
          @containers = article.css("div.definition-container").map { |node| container(node) }
        end

        private

        def container(node)
          credit = node.at_css(".credits a")&.[]("href").to_s
          upstream = credit.split("/").reject(&:empty?).last.to_s.downcase
          Container.new(upstream: upstream, permalink: squish(node.at_css(".sectionperma")&.text),
                        body: body(node.at_css("div.definition")))
        end

        # The definition's text: <br> and block elements break lines,
        # whitespace collapses inside a line, empty lines drop.
        def body(node)
          return "" if node.nil?

          flatten(node).split("\n").map { |line| line.gsub(/[[:space:]]+/, " ").strip }.reject(&:empty?)
                       .join("\n")
        end

        def flatten(node)
          node.children.map do |child|
            if child.text? then child.text
            elsif child.name == "br" then "\n"
            elsif %w[p div li h1 h2 h3 h4 blockquote].include?(child.name) then "\n#{flatten(child)}\n"
            elsif child.element? then flatten(child)
            else ""
            end
          end.join
        end

        def squish(text)
          value = text.to_s.gsub(/[[:space:]]+/, " ").strip
          value.empty? ? nil : Normalize.nfc(value)
        end
      end

      # +components+ narrows the census to those codes (admitted only);
      # +only+ narrows the crawl to those post ids.
      def initialize(delay: DELAY, slice: SLICE, only: nil, components: nil, http: Nabu::ZipFetch.default_http,
                     timeout_backoff: TIMEOUT_BACKOFF, sleeper: ->(seconds) { sleep(seconds) },
                     user_agent: Nabu::WikiFetch::USER_AGENT)
        super()
        @delay = delay
        @slice = slice
        @only = only&.map(&:to_s)
        @components = components ? components.map { |code| BY_CODE.fetch(code.to_s) }.select(&:admitted?) : ADMITTED
        @http = http
        @timeout_backoff = timeout_backoff
        @sleeper = sleeper
        @user_agent = user_agent
      end

      # -- fetch -------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        census_note = refresh_census!(workdir, progress, @components)
        crawl = entry_crawl(workdir, progress: progress)
        @sleeper.call(@delay) if @delay.positive?
        report = crawl.slice!
        lines = report.lines
        lines.each { |line| progress&.call("#{line}\n") }
        abort_outage!(report) if report.outage_aborted?
        Nabu::FetchReport.new(sha: crawl_sha(workdir, crawl.ledger), fetched_at: Time.now,
                              notes: ([census_note] + lines).join("; "))
      end

      # The chain runner's seam (rake crawl:chain): the one paced lane.
      def paced_crawls(workdir, progress: nil)
        { ENTRY_CRAWL.name => entry_crawl(workdir, progress: progress) }
      end

      # The crawl-list hook (PacedCrawl.seeds_census?): a crawl started
      # before every admitted index page is held fetches the missing ones
      # (paced, defended as #fetch defends them); held pages are left to the
      # syncs. The census note, or nil when every page was held.
      def ensure_crawl_census!(workdir, progress: nil)
        missing = @components.reject { |component| File.file?(index_path(workdir, component)) }
        return nil if missing.empty?

        refresh_census!(workdir, progress, missing)
      end

      # The entry lane over +workdir+: the held indexes' posts in census
      # order (narrowed by +only+), held = entries/<post>.html.gz.
      def entry_crawl(workdir, progress: nil)
        Nabu::PacedCrawl::Engine.new(
          spec: ENTRY_CRAWL.with(delay: @delay, slice: @slice, timeout_backoff: @timeout_backoff),
          dir: workdir, progress: progress, sleeper: @sleeper, releases: [STUCK_RELEASE],
          universe: -> { universe(workdir) },
          held: ->(id) { File.file?(entry_path(workdir, id)) },
          fetch_one: ->(id) { fetch_entry!(workdir, id) }
        )
      end

      # The held census: component code → its post ids, for every admitted
      # component whose index page is held, in COMPONENTS order.
      def census(workdir)
        @components.each_with_object({}) do |component, held|
          path = index_path(workdir, component)
          next unless File.file?(path)

          held[component.code] = self.class.index_ids(SourceRead.utf8_file(path, label: "#{SLUG} index"))
        end
      end

      # The crawl's universe: the held census's posts, each once, in census
      # order (narrowed by +only+).
      def universe(workdir)
        ids = census(workdir).values.flatten.uniq
        @only ? ids & @only : ids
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
        component = BY_CODE.fetch(document_ref.metadata.fetch("component"))
        workdir = File.dirname(document_ref.path, 2)
        document = Nabu::DictionaryDocument.new(slug: component.code, language: LANGUAGE,
                                                title: component.shelf_title, canonical_path: document_ref.path)
        ids = self.class.index_ids(SourceRead.utf8_file(document_ref.path, label: "#{SLUG} index"))
        ids.each do |id|
          path = entry_path(workdir, id)
          next unless File.file?(path)

          entries(read_page(path), component).each { |entry| document << entry }
        end
        raise ParseError, "#{document_ref.id}: no held post carries a #{component.code} entry" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{SLUG}: #{document_ref.id}: #{e.message}"
      end

      private

      # The component's entries on one post, in page order.
      def entries(page, component)
        mine = page.containers.select { |c| c.upstream == component.upstream.downcase }
        mine.each_with_index.filter_map do |container, index|
          next if container.body.empty?

          headword = page.headword || container.body.lines.first.to_s.strip
          Nabu::DictionaryEntry.new(
            entry_id: index.zero? ? page.post_id : "#{page.post_id}.#{index + 1}",
            key_raw: headword, language: LANGUAGE, headword: headword,
            headword_folded: folded(headword),
            body: SourceRead.nfc(container.body, language: LANGUAGE, source: SLUG),
            annotations: { "post_id" => page.post_id, "permalink" => container.permalink,
                           "meta_language" => component.meta_language }.compact
          )
        end
      end

      def folded(headword)
        form = Normalize.search_form(headword, language: LANGUAGE)
        form.strip.empty? ? Normalize.nfc(headword) : form
      end

      def read_page(path)
        Page.new(SourceRead.utf8_gzip(path, label: "#{SLUG} entry post"))
      rescue Zlib::Error, SystemCallError => e
        raise ParseError, "#{path}: unreadable entry post: #{e.message}"
      rescue Nabu::ParseError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      # -- the census ----------------------------------------------------------

      # GET each of +components+' index pages (paced), defend each against
      # the held page, then land them all — nothing lands when one fails.
      def refresh_census!(workdir, progress, components)
        pages = components.each_with_index.map do |component, position|
          @sleeper.call(@delay) if position.positive? && @delay.positive?
          [component, index_get!(component, progress)]
        end
        counts = pages.map do |component, html|
          [component, defend_index!(workdir, component, self.class.index_ids(html).size)]
        end
        pages.each { |component, html| write_atomic!(index_path(workdir, component), html) }
        total = counts.sum(&:last)
        "census: #{pages.size} index page(s), #{total} headword links"
      end

      def index_get!(component, progress)
        progress&.call("#{SLUG} index: #{component.index_url}\n")
        response, = Nabu::RedirectFollow.get(component.index_url, http: @http, error: Nabu::FetchError,
                                                                  headers: { "User-Agent" => @user_agent })
        response.body.to_s.dup.force_encoding(Encoding::UTF_8)
      end

      def defend_index!(workdir, component, count)
        if count.zero?
          raise FetchError, "#{SLUG}: the #{component.code} index lists no headword — a reshaped or " \
                            "maintenance page, nothing written"
        end
        path = index_path(workdir, component)
        held = File.file?(path) ? self.class.index_ids(SourceRead.utf8_file(path, label: "#{SLUG} index")).size : nil
        if held && count < (held * INDEX_FLOOR).floor
          raise FetchError, "#{SLUG}: the #{component.code} index lists #{count} headwords against #{held} " \
                            "held — a truncated page, nothing written"
        end
        count
      end

      # -- the crawl ---------------------------------------------------------

      def abort_outage!(report)
        ids = report.outage[:ids]
        raise FetchError, "#{SLUG} crawl aborted — upstream outage: #{ids.size} consecutive post(s) failed " \
                          "(#{ids.join(', ')}); nothing ledgered for the run, the next sync resumes here"
      end

      # One GET → a PacedCrawl::Outcome: :ok (the post held), :denied (a
      # refusal), :timeout (transport timeout), :unserved (a 5xx, or a 200
      # that is not an entry post — a maintenance page).
      def fetch_entry!(workdir, id)
        response, = Nabu::RedirectFollow.get(
          format(POST_URL, id), http: @http, error: Nabu::FetchError,
                                accept: [200, *DENIED_STATUSES, *SERVER_ERRORS],
                                headers: { "User-Agent" => @user_agent }
        )
        return outcome(:denied, response) if DENIED_STATUSES.include?(response.status)
        return outcome(:unserved, response) if SERVER_ERRORS.include?(response.status)

        body = response.body.to_s.b
        return outcome(:unserved, response) unless body.include?(ENTRY_MARK) && body.include?("postid-")

        store!(entry_path(workdir, id), body)
        outcome(:ok, response)
      rescue Nabu::FetchError => e
        Nabu::PacedCrawl.timeout_outcome(e)
      end

      def outcome(status, response, ledger_class: nil)
        Nabu::PacedCrawl::Outcome.from_body(status, http_status: response.status, body: response.body,
                                                    ledger_class: ledger_class)
      end

      # The post body, gzipped (mtime 0, so the same bytes gzip the same).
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

      def index_path(workdir, component) = File.join(workdir, INDEX_DIRNAME, "#{component.code}.html")

      def entry_path(workdir, id) = File.join(workdir, ENTRY_DIRNAME, "#{id}#{ENTRY_EXT}")

      # The crawl identity: the held posts' and index pages' bytes and the
      # ledgered classes.
      def crawl_sha(workdir, ledger)
        files = Dir.glob(File.join(workdir, "{#{INDEX_DIRNAME},#{ENTRY_DIRNAME}}", "*")).select { |p| File.file?(p) }
        digests = files.map { |path| [path.delete_prefix(workdir), Digest::SHA256.file(path).hexdigest] }
        classes = LEDGER_CLASSES.map { |key| ledger.fetch(key, []).sort }
        Digest::SHA256.hexdigest(JSON.generate([digests.sort, *classes]))
      end

      # -- discovery ---------------------------------------------------------

      def scan(workdir)
        result = { refs: [], skipped: [], unrecognized: [] }
        census = census(workdir)
        held = held_entries(workdir)
        ledgered = ledgered(workdir)
        @components.each { |component| component_ref(workdir, component, census, held, ledgered, result) }
        claimed = census.values.flatten.to_set
        held.sort.each { |id| classify_unclaimed(workdir, id, result) unless claimed.include?(id) }
        classify_indexes(workdir, result)
        result[:unrecognized].concat(stray_files(workdir))
        result
      end

      def component_ref(workdir, component, census, held, ledgered, result)
        ids = census[component.code]
        if ids.nil?
          result[:skipped] << "#{component.code}: index page not held — awaiting the census"
          return
        end

        held_ids = ids.select { |id| held.include?(id) }
        if held_ids.empty?
          result[:skipped] << "#{component.code}: awaiting the crawl — 0 of #{ids.size} posts held"
          return
        end

        refused = ids.count { |id| !held.include?(id) && ledgered.include?(id) }
        result[:refs] << Nabu::DocumentRef.new(
          source_id: SLUG, id: "#{SLUG}:#{component.code}",
          path: File.expand_path(index_path(workdir, component)),
          metadata: { "component" => component.code, "listed" => ids.size, "held" => held_ids.size,
                      "refused" => refused }
        )
      end

      # A held post no admitted index lists: by rule when it carries only
      # excluded components, loud otherwise.
      def classify_unclaimed(workdir, id, result)
        name = "#{ENTRY_DIRNAME}/#{id}#{ENTRY_EXT}"
        page = read_page(entry_path(workdir, id))
        components = page.containers.map { |c| BY_UPSTREAM[c.upstream] }
        if components.empty? || components.any?(&:nil?)
          result[:unrecognized] << "#{name}: a post no admitted index lists, carrying no known component"
        elsif components.none?(&:admitted?)
          result[:skipped] << "#{name}: carries only excluded components " \
                              "(#{components.uniq.map { |c| exclusion(c) }.join('; ')}) — skipped by rule"
        else
          result[:unrecognized] << "#{name}: a post no held index lists"
        end
      rescue Nabu::ParseError => e
        result[:unrecognized] << "#{name}: #{e.message}"
      end

      def exclusion(component)
        reason = component.verdict == :duplicate ? component.note : "contemporary, in copyright — excluded"
        "#{component.title}, #{component.author} (#{component.date}): #{reason}"
      end

      # Index pages that are no admitted component's: an excluded
      # component's by rule, anything else loud.
      def classify_indexes(workdir, result)
        Dir.glob(File.join(workdir, INDEX_DIRNAME, "*")).select { |p| File.file?(p) }.sort.each do |path|
          base = File.basename(path)
          next if base.start_with?(".")

          component = base.end_with?(".html") ? BY_CODE[base.delete_suffix(".html")] : nil
          next if component&.admitted?

          name = "#{INDEX_DIRNAME}/#{base}"
          if component
            result[:skipped] << "#{name}: the index of an excluded component (#{exclusion(component)})"
          else
            result[:unrecognized] << "#{name}: not an index page of a known component"
          end
        end
      end

      def held_entries(workdir)
        Dir.glob(File.join(workdir, ENTRY_DIRNAME, "*#{ENTRY_EXT}"))
           .to_set { |path| File.basename(path).delete_suffix(ENTRY_EXT) }
      end

      # Files outside indexes/ and entries/ (dotfiles — the ledger — the
      # attic and a README excepted), and anything in entries/ that is not
      # a stored post.
      def stray_files(workdir)
        Dir.glob(File.join(workdir, "**", "*"))
           .select { |path| File.file?(path) }
           .reject { |path| path.include?("/#{ATTIC_DIRNAME}/") || File.basename(path).start_with?(".") }
           .reject { |path| path.start_with?(File.join(workdir, INDEX_DIRNAME, "")) }
           .reject { |path| path.start_with?(File.join(workdir, ENTRY_DIRNAME, "")) && path.end_with?(ENTRY_EXT) }
           .reject { |path| File.basename(path).casecmp?("readme.md") }
           .map { |path| "#{path.delete_prefix("#{workdir}/")}: non-corpus file" }
      end

      # Every post id the crawl ledgered terminally.
      def ledgered(workdir)
        path = File.join(workdir, LEDGER_FILE)
        return Set.new unless File.file?(path)

        doc = JSON.parse(SourceRead.utf8_file(path, label: "#{SLUG} crawl ledger"))
        LEDGER_CLASSES.flat_map { |key| Array(doc[key]) }.to_set
      rescue JSON::ParserError
        Set.new
      end
    end
  end
end
