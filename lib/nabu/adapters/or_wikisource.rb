# frozen_string_literal: true

require_relative "indexed_wikisource"
require_relative "odia_verse"

module Nabu
  module Adapters
    # or-wikisource — the pre-modern works on the Odia Wikisource
    # (or.wikisource.org): Sāraḷā Dāsa's Mahābhārata (its Ādi Parba, keyed
    # from a critical edition with its variant apparatus), the 16th-century
    # Pañcasakhā poets — Jagannātha Dāsa's Bhāgabata, Baḷarāma Dāsa's
    # Jagamohana Rāmāyaṇa and Lakṣmī Purāṇa, Acyutānanda Dāsa's Harivaṃśa
    # and mystic cautiśās, Yaśovanta Dāsa — and the Middle Odia kāvya and
    # song of the 17th to the early 19th century: Sālabega, Dīnakṛṣṇa
    # Dāsa, Upendra Bhañja, Banamālī Dāsa, Bhakta Caraṇa Dāsa, Abhimanyu
    # Sāmanta Siṅghāra, Kavisūrya Baladeva Ratha. The first Odia text held.
    #
    # The scan-indexed wikisource family (IndexedWikisource) does the
    # fetch — the cone, batched revisions, the Index evidence, one
    # oldid-pinned action=parse rendering per admitted page, the
    # ProofreadPage levels — this class is the census, the per-work
    # metadata and the verse rule (OdiaVerse).
    #
    # == The census (2026-12-28, read first-hand on the API)
    #
    # The wiki: 1,319 articles, 12,618 pages; 1,227 non-redirect main-
    # namespace pages, read whole with their categories. The cone is the
    # censused WORKS: every work the wiki files under a poet whose working
    # life ends before 1850 (the poets' "ରଚନାବଳୀ" categories and author
    # pages), by its root title and, for the works keyed in cantos, its
    # subpages — 76 roots, 229 pages, 13.9 MB of wikitext. Most texts are
    # keyed by hand straight into the page (no scan, no edition named);
    # six short pages are transclusions of scans (B. C. Mazumdar's Typical
    # Selections from Oriya Literature, Calcutta 1921–25, and two
    # cautiśā scans) and read through the rendering like the rest.
    #
    # Left out by the census (none of these enter the cone): Rāma Dāsa's
    # Dārḍhyatā Bhakti (its date is not fixed here); Pratāpa Rāya's
    # Śaśisenā, Dānai Dāsa's Gopībhāṣā, Bhīma Dhībara's Kapaṭapāśā (a 1940
    # print), the koilis of Lokanātha and Śaṅkara Dāsa, the anonymous
    # "ପ୍ରାଚୀନ ଓଡ଼ିଆ କବିତା" anthology and the single songs of some twenty
    # poets the wiki does not date — a later census; Gopālakṛṣṇa
    # Paṭṭanāyaka (1784–1862), whose working life crosses the Middle/Modern
    # seam; Bhīma Bhoi (1850–1895) and every modern author; Jayadeva's
    # Gītagovinda (Sanskrit, held through the Sanskrit lanes).
    #
    # == The rules
    #
    # contents (a work's landing page or table of contents: the {{କାବ୍ୟ}}
    # template, or a header section ସୂଚୀପତ୍ର / ମୁଖ୍ୟପୃଷ୍ଠ — 16 in the
    # census, two of them, the Caupadī Ratnākara and the Premodaya Campū,
    # works whose text is not keyed at all) · uncensused (a page whose root
    # is not in WORKS — never admitted, counted loudly) · then the family
    # rules (no page states a post-1930 edition; the scans' Index states
    # no year).
    #
    # == Passages
    #
    # The verse as the page marks it (OdiaVerse: a verse number after a
    # danda, else a double danda, else a single danda closes the verse;
    # a stanza with no mark stays whole). Odia script as keyed, NFC. The
    # Sāraḷā page's critical apparatus (variant readings and glosses set
    # between the verses) never reaches a passage; its line count rides
    # the document ("apparatus_lines").
    #
    # == Language, dates, places
    #
    # Language ory (the 639-3 Odia code, aliased to the registry's `or`)
    # for every passage; the Sanskrit invocation verses some works open
    # with carry the work's code (declared coarse). Each work carries its
    # composition date (class composition, the basis in raw): the poem's
    # own dating where it gives one (Sāraḷā's praise of Kapilendra Deva),
    # else the poet's working life from the wiki's author pages, read
    # against the standard periodization of Odia literature — every date
    # inside the Middle Odia band (1300–1850), so the date-band rule
    # stages the documents on or:mid. The 15th- and 16th-century dates are
    # traditional and say so. The attributed place rides "place" where the
    # tradition names one.
    #
    # == License
    #
    # The texts are public domain (works of the 15th to the early 19th
    # century). The transcription layer is the site's: rightsinfo
    # "Creative Commons Attribution-Share Alike 4.0"
    # (https://creativecommons.org/licenses/by-sa/4.0/, read 2026-12-28)
    # → attribution, credit the Wikisource contributors.
    class OrWikisource < IndexedWikisource
      API_URL = "https://or.wikisource.org/w/api.php"
      STATE_FILE = ".or-wikisource-fetch.json"
      URN_PREFIX = "urn:nabu:or-wikisource:"
      INDEX_NS = "ସୂଚୀ"
      PAGE_NS = 250
      LANGUAGE = "ory"
      # The API answered 429 to the census's bursts (2026-12-28): the
      # Catalan pace, slower than the house wiki delay.
      DELAY = 3.0
      # const: the first read's requests, about — the census of 2026-12-28:
      # one rendering per admitted page (213) beside 16 prefix listings,
      # about ten batched revision reads, the Index evidence and the
      # proofread-level reads
      FETCH_REQUESTS = 255

      # The whole read as this adapter declares it — what the run register
      # prices a fetching sync from (`nabu runs price sync or-wikisource`).
      def self.fetch_declaration = { requests: FETCH_REQUESTS, delay: DELAY }

      INDEX_FIELDS = {
        "title" => "Title", "author" => "Author", "editor" => "Editor", "publisher" => "Publisher",
        "place" => "Address", "year" => "Year", "language" => "Language", "source" => "Source",
        "progress" => "Progress"
      }.freeze

      # One poet: +name+ (romanized), +life+ (as the wiki's author page
      # states it, or the tradition), +date+ (the composition window, the
      # MetadataDates structured shape), +place+ (attributed, or nil).
      Poet = Data.define(:name, :life, :date, :place)

      def self.dated(first, last, raw:)
        { "not_before" => first, "not_after" => last, "class" => "composition", "raw" => raw }
      end

      POETS = {
        sarala: Poet.new(
          name: "Sāraḷā Dāsa", life: "15th century",
          date: dated(1435, 1467, raw: "composed under the Gajapati Kapilendra Deva (r. 1435–1467), " \
                                       "whom the poem praises in its opening; the traditional dating"),
          place: "Kanakavati Patana (Jhankad), Odisha — the poet's own statement, traditional"
        ),
        jagannatha: Poet.new(
          name: "Jagannātha Dāsa", life: "1491–1550 (the wiki's author page; traditional)",
          date: dated(1510, 1550, raw: "the poet's working life, 1491–1550 by the author page; the " \
                                       "Bhāgabata is placed in the early 16th century — traditional"),
          place: "Puri — attributed"
        ),
        balarama: Poet.new(
          name: "Baḷarāma Dāsa", life: "1472–1556 (the wiki's author page; traditional)",
          date: dated(1490, 1556, raw: "the poet's working life, 1472–1556 by the author page — traditional"),
          place: "Puri — attributed"
        ),
        achyutananda: Poet.new(
          name: "Acyutānanda Dāsa", life: "16th century (the author page's 1510–1631 is traditional)",
          date: dated(1500, 1600, raw: "the 16th century, the Pañcasakhā's traditional dating; works " \
                                       "attributed to him may be later"),
          place: "Nemala (Cuttack) — traditional"
        ),
        yasovanta: Poet.new(
          name: "Yaśovanta Dāsa", life: "16th century",
          date: dated(1500, 1600, raw: "the 16th century, the Pañcasakhā's traditional dating"),
          place: nil
        ),
        salabega: Poet.new(
          name: "Sālabega", life: "17th century (the author page: 1607/1608)",
          date: dated(1600, 1700, raw: "the 17th century; the author page's dates are inconsistent " \
                                       "(birth 1607/1608) — traditional"),
          place: "Puri — attributed"
        ),
        dinakrushna: Poet.new(
          name: "Dīnakṛṣṇa Dāsa", life: "1650–1710 (the wiki's author page)",
          date: dated(1670, 1710, raw: "the poet's working life, 1650–1710 by the author page"),
          place: nil
        ),
        upendra: Poet.new(
          name: "Upendra Bhañja", life: "1670–1740 (the wiki's author page; 1720 also given)",
          date: dated(1690, 1740, raw: "the poet's working life, 1670–1740 by the author page"),
          place: "Ghumusar (Ganjam) — the poet's principality"
        ),
        banamali: Poet.new(
          name: "Banamālī Dāsa", life: "1720–1793 (the wiki's author page)",
          date: dated(1740, 1793, raw: "the poet's working life, 1720–1793 by the author page"),
          place: nil
        ),
        bhaktacharana: Poet.new(
          name: "Bhakta Caraṇa Dāsa", life: "1729–1813 (the wiki's author page)",
          date: dated(1750, 1813, raw: "the poet's working life, 1729–1813 by the author page"),
          place: nil
        ),
        abhimanyu: Poet.new(
          name: "Abhimanyu Sāmanta Siṅghāra", life: "1760–1806 (the wiki's author page)",
          date: dated(1780, 1806, raw: "the poet's working life, 1760–1806 by the author page; the " \
                                       "Vidagdha Cintāmaṇi left at 97 of its 100 cantos at his death"),
          place: nil
        ),
        kavisurya: Poet.new(
          name: "Kavisūrya Baladeva Ratha", life: "1789–1845 (the wiki's author page)",
          date: dated(1805, 1845, raw: "the poet's working life, 1789–1845 by the author page"),
          place: "Athagada (Ganjam) — the court the poet served"
        )
      }.freeze

      # One censused work. +root+ the root page title (the census key: every
      # page under it is this work); +poet+ a POETS key; +prefix+ true when
      # the work is keyed in subpages (cantos, books); +work_title+ the
      # romanized title; +genre+ the census's own label (folded in
      # config/kind_map.yml); +apparatus+ true where the page carries the
      # edition's variant apparatus (OdiaVerse).
      Work = Data.define(:root, :poet, :prefix, :work_title, :genre, :apparatus)

      def self.work(root, poet, work_title, genre, prefix: false, apparatus: false)
        Work.new(root: root, poet: poet, prefix: prefix, work_title: work_title, genre: genre, apparatus: apparatus)
      end

      WORKS = [
        work("ସାରଳା ମହାଭାରତ", :sarala, "Mahābhārata, Ādi Parba (Sāraḷā Dāsa)", "epic", apparatus: true),
        work("ଓଡ଼ିଆ ଭାଗବତ", :jagannatha, "Bhāgabata (Jagannātha Dāsa)", "purāṇa", prefix: true),
        work("ଅର୍ଥକୋଇଲି (କିୟଦଂଶ)", :jagannatha, "Artha Koili (part)", "koili"),
        work("ମୃଗୁଣୀସ୍ତୁତି (ଜଗନ୍ନାଥ ଦାସ)", :jagannatha, "Mṛguṇī Stuti", "stuti"),
        work("ଆଉ ଏଣିକିରେ ମନ", :jagannatha, "Āu eṇikire mana", "bhajana"),
        work("ନମସ୍ତେ ପ୍ରଭୁ ଜଗନ୍ନାଥ", :jagannatha, "Namaste prabhu Jagannātha", "bhajana"),
        work("ଜଗମୋହନ ରାମାୟଣ", :balarama, "Jagamohana Rāmāyaṇa (Dāṇḍi Rāmāyaṇa)", "epic", prefix: true),
        work("ମାଣବସା ଲକ୍ଷ୍ମୀ ପୁରାଣ", :balarama, "Lakṣmī Purāṇa", "purāṇa"),
        work("ବଟ ଅବକାଶ", :balarama, "Baṭa Abakāśa", "kāvya"),
        work("କମଳଲୋଚନ ଚଉତିଶା", :balarama, "Kamaḷalocana Cautiśā", "cautiśā"),
        work("କାନ୍ତ କୋଇଲି", :balarama, "Kānta Koili", "koili"),
        work("ମୃଗୁଣୀସ୍ତୁତି (ବଳରାମ ଦାସ)", :balarama, "Mṛguṇī Stuti", "stuti"),
        work("ହରିବଂଶ", :achyutananda, "Harivaṃśa", "purāṇa", prefix: true),
        work("ଅଣାକାର ବ୍ରହ୍ମ ସଂହିତା", :achyutananda, "Aṇākāra Brahma Saṃhitā", "saṃhitā"),
        work("ଅଣାକାର ଭେଦନ ଚଉତିଶା", :achyutananda, "Aṇākāra Bhedana Cautiśā", "cautiśā"),
        work("ଜଗନ୍ନାଥ ତତ୍ତ୍ୱ ଚଉତିଶା", :achyutananda, "Jagannātha Tattva Cautiśā", "cautiśā"),
        work("ଶରୀରଭେଦ ଚଉତିଶା", :achyutananda, "Śarīrabheda Cautiśā", "cautiśā"),
        work("ଅଷ୍ଟ ଗୁଜ୍ଜରୀ", :achyutananda, "Aṣṭa Gujjarī", "bhajana"),
        work("ଅଣାକାର ଭଜନ ରଟ", :achyutananda, "Aṇākāra bhajana raṭa", "bhajana"),
        work("ଅଖିଳ ବ୍ରହ୍ମାଣ୍ତ ପତି ଆହେ ଦୀନବନ୍ଧୁ", :achyutananda, "Akhiḷa brahmāṇḍa pati", "bhajana"),
        work("ବଡ଼ ମାୟାବୀ ଜୀବ ନୋହେ କାହାରି", :yasovanta, "Baḍa māyābī jība", "bhajana"),
        work("ଆହେ ରାମହରି", :salabega, "Āhe Rāmahari", "bhajana"),
        work("କାହିଁପାଇଁ ଚକାଡୋଳା", :salabega, "Kāhiṃpāiṃ cakāḍoḷā", "bhajana"),
        work("କେଣେ ଘେନି ଯାଉଛ ଜଗନ୍ନାଥଙ୍କୁ", :salabega, "Keṇe gheni jāucha Jagannāthaṅku", "bhajana"),
        work("ଚାଲ ସଖୀ ଆମ୍ଭେ ଦର୍ଶନ କରିବା", :salabega, "Cāla sakhī āmbhe darśana karibā", "bhajana"),
        work("ରସକଲ୍ଲୋଳ", :dinakrushna, "Rasakallola", "kāvya", prefix: true),
        work("ନାବକେଳି", :dinakrushna, "Nābakeḷi", "kāvya"),
        work("ଅମୃତନିଧି ଚଉତିଶା", :dinakrushna, "Amṛtanidhi Cautiśā", "cautiśā"),
        work("ଅନୁରାଗ ରତ୍ନାକର ଚଉତିଶା", :dinakrushna, "Anurāga Ratnākara Cautiśā", "cautiśā"),
        work("ସ୍ନାନ ସ୍ମରଣ ଚଉତିଶା", :dinakrushna, "Snāna Smaraṇa Cautiśā", "cautiśā"),
        work("ଆହେ ନୀଳାଚଳ ନାୟକ", :dinakrushna, "Āhe Nīḷācaḷa nāyaka", "bhajana"),
        work("ଜଗବନ୍ଧୁ ଅଙ୍କେ ରତନ ପଲଙ୍କେ", :dinakrushna, "Jagabandhu aṅke ratana palaṅke", "bhajana"),
        work("ଜଗବନ୍ଧୁ ପରି ଜଣେ ସାମନ୍ତ", :dinakrushna, "Jagabandhu pari jaṇe sāmanta", "bhajana"),
        work("ବୈଦେହୀଶ ବିଳାସ", :upendra, "Baidehīśa Biḷāsa", "kāvya", prefix: true),
        work("ଲାବଣ୍ୟବତୀ", :upendra, "Lābaṇyabatī", "kāvya", prefix: true),
        work("କୋଟିବ୍ରହ୍ମାଣ୍ଡ ସୁନ୍ଦରୀ", :upendra, "Koṭibrahmāṇḍa Sundarī", "kāvya", prefix: true),
        work("ଚିତ୍ରକାବ୍ୟ ବନ୍ଧୋଦୟ", :upendra, "Citrakābya Bandhodaya", "kāvya", prefix: true),
        work("ଅବନା ରସତରଙ୍ଗ", :upendra, "Abanā Rasataraṅga", "kāvya", prefix: true),
        work("ଯମକରାଜ ଚଉତିଶା", :upendra, "Yamakarāja Cautiśā", "cautiśā"),
        work("କଳା ଶ୍ରୀମୁଖ ହେ", :upendra, "Kaḷā śrīmukha he", "bhajana"),
        work("ମାନ ଉଦ୍ଧାରଣ କର ହେ ତାରଣ", :upendra, "Māna uddhāraṇa kara he tāraṇa", "bhajana"),
        work("ରମାରମଣ ହେ", :upendra, "Ramāramaṇa he", "bhajana"),
        work("ଆଗୋ ଦୂତୀ! ଆଜ ରାତି", :banamali, "Āgo dūtī! āja rāti", "song"),
        work("ଆଲୋ ସଖୀ! ଅତି ବିଷମ ନେତ୍ର ପୀରତି", :banamali, "Ālo sakhī! ati biṣama netra pīrati", "song"),
        work("ଆଲୋ ସଖୀ! ପାଶୋରି ନୁହେଁ ଗିରିଧାରୀକି", :banamali, "Ālo sakhī! pāśori nuhẽ giridhārīki", "song"),
        work("ଆହେ ପ୍ରଭୁ କଳା ଶ୍ରୀମୁଖ (ବନମାଳୀ ଦାସ)", :banamali, "Āhe prabhu kaḷā śrīmukha", "bhajana"),
        work("ଏଡ଼େ ନିର୍ଦ୍ଦୟା କାହିଁକି ସୁନାବରନା", :banamali, "Eḍe nirddayā kāhiṃki sunābaranā", "song"),
        work("କଳାବତୀ ଖଞ୍ଜନାକ୍ଷି", :banamali, "Kaḷābatī khañjanākṣi", "song"),
        work("କିଏ ଲୋ ସଜନୀ! କେଳି କଦମ୍ବ ମୂଳେ", :banamali, "Kie lo sajanī! keḷi kadamba mūḷe", "song"),
        work("କୃଷ୍ଣ କେଶବ ହରି", :banamali, "Kṛṣṇa Keśaba Hari", "bhajana"),
        work("ଜଗନ୍ନାଥ ହୋ କିଛି ମାଗୁନାହିଁ ତୋତେ", :banamali, "Jagannātha ho kichi māgunāhiṃ tote", "bhajana"),
        work("ଜୟ ଜଗନ୍ନାଥ ହେ ଯଶୋଦା କୁମର", :banamali, "Jaya Jagannātha he Jaśodā kumara", "bhajana"),
        work("ଦୀନବନ୍ଧୁ ଏହି ଅଳି ଶ୍ରୀଛାମୁରେ", :banamali, "Dīnabandhu ehi aḷi śrīchāmure", "bhajana"),
        work("ଦୀନବନ୍ଧୁ ଦଇତାରୀ", :banamali, "Dīnabandhu daitārī", "bhajana"),
        work("ଦୁଃଖନାଶନ ହେ ସୁଖ ନ ପାଇଲି ଦିନେ", :banamali, "Duḥkhanāśana he sukha na pāili dine", "bhajana"),
        work("ମଣି ବିମାନେ ଗୋବିନ୍ଦ", :banamali, "Maṇi bimāne Gobinda", "bhajana"),
        work("ମଣିମା ହେ ଏତିକି ମାଗୁଣି ମୋର", :banamali, "Maṇimā he etiki māguṇi mora", "bhajana"),
        work("ସଙ୍ଗିନୀରେ ଚାହାଁ", :banamali, "Saṅginīre cāhā̃", "song"),
        work("ସରିବ କି ଏ ନିଶି ଗୋ", :banamali, "Sariba ki e niśi go", "song"),
        work("ମଥୁରା ମଙ୍ଗଳ", :bhaktacharana, "Mathurā Maṅgaḷa", "kāvya", prefix: true),
        work("ମନବୋଧ ଚଉତିଶା", :bhaktacharana, "Manabodha Cautiśā", "cautiśā"),
        work("କଳା କଳେବର ଚଉତିଶା", :bhaktacharana, "Kaḷā Kaḷebara Cautiśā", "cautiśā"),
        work("ବିଦଗ୍ଧ ଚିନ୍ତାମଣି", :abhimanyu, "Bidagdha Cintāmaṇi", "kāvya", prefix: true),
        work("ଜୟ ଜୟ ଜଗନ୍ନାଥ ଚଢ଼ି ନନ୍ଦିଘୋଷ ରଥ", :abhimanyu, "Jaya jaya Jagannātha caḍhi Nandighoṣa ratha",
             "bhajana"),
        work("ଦିନେ ଦିନେ ଚତୁରୀ ପ୍ରେମେ ହୋଇ ଆତୁରୀ", :abhimanyu, "Dine dine caturī preme hoi āturī", "song"),
        work("ଦୂତୀକର ଧରି ହରି ବୋଇଲେ କିଶୋରୀ", :abhimanyu, "Dūtīkara dhari Hari boile kiśorī", "song"),
        work("ଧୀରେ ଘେନ କାନନରେ କୃଷ୍ଣ ବିଳମ୍ବିତ", :abhimanyu, "Dhīre ghena kānanare Kṛṣṇa biḷambita", "song"),
        work("ଧୀରେ ରାଧା କର ଧରି କହୁଛନ୍ତି ଦୂତୀକି", :abhimanyu, "Dhīre Rādhā kara dhari kahuchanti dūtīki", "song"),
        work("ରାଧା ଧରି ସଖୀ କର", :abhimanyu, "Rādhā dhari sakhī kara", "song"),
        work("ଶ୍ରୀରାଧା ବାତୁଳୀ", :abhimanyu, "Śrīrādhā Bātuḷī", "song"),
        work("କିଶୋରଚନ୍ଦ୍ରାନନ୍ଦ ଚମ୍ପୂ", :kavisurya, "Kiśoracandrānanda Campū", "campū", prefix: true),
        work("କବିତା କଲ୍ଲୋଳିନୀ", :kavisurya, "Kabitā Kallolinī", "song", prefix: true),
        work("ସଙ୍ଗୀତ କଳ୍ପଲତା", :kavisurya, "Saṅgīta Kalpalatā", "song", prefix: true),
        work("ଚୌପଦୀ ରତ୍ନାକର", :kavisurya, "Caupadī Ratnākara", "campū", prefix: true),
        work("ପ୍ରେମୋଦୟ ଚମ୍ପୂ", :kavisurya, "Premodaya Campū", "campū", prefix: true),
        work("ଅରୁଣାମ୍ବୁଜ ଚରଣା", :kavisurya, "Aruṇāmbuja caraṇā", "bhajana")
      ].freeze

      WORK_BY_ROOT = WORKS.to_h { |work| [work.root, work] }.freeze

      CONE = {
        categories: {}, prefixes: WORKS.select(&:prefix).map(&:root),
        titles: WORKS.reject(&:prefix).map(&:root), indexes: []
      }.freeze

      # A work's landing page / table of contents (the {{କାବ୍ୟ}} landing
      # template, or a header section naming a contents page).
      CONTENTS_TEMPLATE = /\{\{\s*କାବ୍ୟ\s*[|}\n]/
      CONTENTS_SECTION = /\A(?:ସୂଚୀପତ୍ର|ମୁଖ୍ୟପୃଷ୍ଠ)\z/

      # The rendering sets the apparatus's rule of dashes as <hr> between
      # two paragraphs; for a work with an apparatus it is read back as the
      # rule line inside one stanza, so the notes after it open the block.
      HR_BETWEEN_PARAGRAPHS = %r{</p>\s*<hr\s*/?>\s*<p>}

      RULE_NOTES = IndexedWikisource::RULE_NOTES.merge(
        contents: "contents page(s) — a work's landing page or table of contents (the {{କାବ୍ୟ}} template " \
                  "or a header section ସୂଚୀପତ୍ର / ମୁଖ୍ୟପୃଷ୍ଠ); a stub work's only page is one"
      ).freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "or-wikisource",
        name: "Odia Wikisource — the pre-modern works (Sāraḷā Dāsa's Mahābhārata · the Pañcasakhā · " \
              "Upendra Bhañja and the Middle Odia kāvya)",
        license: "Texts public domain (works of the 15th to the early 19th century); the transcription " \
                 "layer: rightsinfo \"Creative Commons Attribution-Share Alike 4.0\" " \
                 "(or.wikisource.org, https://creativecommons.org/licenses/by-sa/4.0/, read 2026-12-28) " \
                 "→ attribution, credit the Wikisource contributors",
        license_class: "attribution",
        upstream_url: "https://or.wikisource.org/",
        parser_family: "wikisource-html",
        credit: "Odia Wikisource (or.wikisource.org) contributors, CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      def initialize(delay: DELAY, http: Nabu::ZipFetch.default_http)
        super
      end

      # The censused work a page title belongs to (by its root), or nil.
      def work_for(title) = WORK_BY_ROOT[title] || WORK_BY_ROOT[title.split("/").first]

      # The census gate first (contents pages, pages outside the census),
      # then the family rules.
      def wikitext_class(title, wikitext)
        work_for(title) or return :uncensused
        return :contents if contents?(wikitext)

        super
      end

      def discovery_skips(workdir)
        classes = Hash.new(0)
        unknown = []
        envelope_paths(workdir).each do |path|
          envelope = read_envelope(path)
          klass = page_class(envelope)
          next if klass == :text

          klass == :uncensused ? unknown << envelope.fetch("title") : classes[klass] += 1
        end
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: classes.values.sum, unrecognized: unknown.size,
          notes: RULE_NOTES.filter_map { |klass, note| "#{classes[klass]} #{note}" if classes[klass].positive? } +
                 unknown.map { |title| "uncensused page: #{title}" }
        )
      end

      private

      # The family's batched revisions read, following the API's own
      # continuation: a batch whose content passes the API's result-size
      # cap comes back with some pages revision-less and an rvcontinue
      # (the Bhāgabata's thirteen books are 6.8 MB of wikitext, a Harivaṃśa
      # part near 1.2 MB) — every page is read, never silently dropped
      # from the cone.
      def revisions_payload(batch)
        pages = {}
        continue = {}
        loop do
          payload = get_json("action" => "query", "format" => "json", "prop" => "revisions",
                             "rvprop" => "content|ids|timestamp", "rvslots" => "main",
                             "redirects" => "1", "titles" => batch.join("|"), **continue)
          (payload.dig("query", "pages") || {}).each do |key, page|
            pages[key] = page if !pages.key?(key) || page.key?("revisions")
          end
          token = payload.dig("continue", "rvcontinue") or break

          continue = { "rvcontinue" => token, "continue" => payload.dig("continue", "continue").to_s }
        end
        pages.values.reject { |page| page.key?("missing") || page.key?("invalid") }
      end

      def contents?(wikitext)
        return true if wikitext.match?(CONTENTS_TEMPLATE)

        section = header_field(wikitext, "section")
        !section.nil? && section.match?(CONTENTS_SECTION)
      end

      # The family parse, then the verse rule over each stanza's lines; a
      # stanza that only repeats the page's own title (a song's heading
      # keyed inside its poem) is the heading, never a passage.
      def passages_for(envelope)
        @passages ||= {}
        @passages[envelope.fetch("pageid")] ||= verse_passages(envelope).first
      end

      def apparatus_lines(envelope) = verse_passages(envelope).last

      def verse_passages(envelope)
        @verses ||= {}
        @verses[envelope.fetch("pageid")] ||= begin
          apparatus = work_for(envelope.fetch("title"))&.apparatus || false
          heading = Nabu::Normalize.nfc(envelope.fetch("title").split("/").last)
          html = envelope["html"].to_s
          html = html.gsub(HR_BETWEEN_PARAGRAPHS, "<br />#{OdiaVerse::RULE_MARK}<br />") if apparatus
          stanzas = rendered_stanzas(html, envelope.fetch("wikitext"))
                    .map { |stanza| [stanza.text.split("\n"), stanza] }
          split = OdiaVerse.page(stanzas, apparatus: apparatus)
          passages = split.verses.filter_map do |text, stanza|
            next if text == heading || text.match?(/\A[[:punct:][:space:]\d୦-୯]*\z/)

            stanza.with(text: text)
          end
          [passages, split.apparatus_lines]
        end
      end

      # The family parse reads only the scan transclusion when the page has
      # one; two cautiśā pages name scan sections that do not exist (the
      # transclusion renders empty) and key their text by hand below the
      # tag — read the page body then. A page with nothing keyed below its
      # tag stays empty (its hatnotes and header notes are never the text).
      def rendered_stanzas(html, wikitext)
        stanzas = parser.parse(html)
        return stanzas unless stanzas.empty? && html.include?("prp-pages-output") && keyed_below_scan?(wikitext)

        fragment = Nokogiri::HTML5.fragment(html)
        fragment.css("div.prp-pages-output").each(&:remove)
        parser.parse(fragment.to_html)
      end

      def keyed_below_scan?(wikitext)
        wikitext.split(%r{<pages\b[^>]*/?>}).drop(1).join.match?(/[।॥]/)
      end

      def extra_metadata(envelope)
        title = envelope.fetch("title")
        work = work_for(title)
        poet = POETS.fetch(work.poet)
        {
          "work" => work.root, "work_title" => work.work_title, "author" => poet.name, "poet_life" => poet.life,
          "date" => poet.date, "place" => poet.place, "genre" => work.genre,
          "facets" => { "genre" => { "value" => work.genre } },
          "edition" => edition(envelope, work),
          "apparatus_lines" => (apparatus_lines(envelope) if work.apparatus),
          "url" => "https://or.wikisource.org/wiki/#{title.tr(' ', '_')}"
        }.compact.transform_values { |value| value.is_a?(String) ? Nabu::Normalize.nfc(value) : value }
      end

      def edition(envelope, work)
        return "a critical edition with its manuscript variants (sigla ଖ, ଗ, ପା) — not named on the page" if
          work.apparatus

        indexes = Array(envelope["indexes"]).map { |index| index["name"] }
        return "transcribed from the scan #{indexes.join(', ')}" unless indexes.empty?

        "keyed by hand; the page names no edition"
      end
    end
  end
end
