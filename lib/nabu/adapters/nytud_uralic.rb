# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"

require_relative "nytud_merged_parser"
require_relative "source_read"
require_relative "../fetch/zip_fetch"
require_relative "../fetch/wiki_fetch"
require_relative "../redirect_follow"

module Nabu
  module Adapters
    # The old texts of the Uralic databases of the Research Institute for
    # Linguistics, Budapest (NYTUD; built in the project "Languages under
    # the Influence. Uralic syntax changing in an asymmetrical contact
    # situation", ERC_15_HU / OTKA 118079): folk texts taken down by the
    # great collectors of the eastern Uralic languages, re-transcribed,
    # put into Cyrillic and IPA, and translated sentence by sentence into
    # English, Hungarian, German or Russian. Five collections:
    #
    #   munkacsi   Udmurt         Munkácsi, Votják népköltészeti hagyományok (1887)          6 texts
    #   wichmann   Udmurt         Wichmann, Wotjakische Sprachproben II (1901)              12 texts
    #   paasonen   Surgut Khanty  Paasonen's Yugan texts, ed. Vértes (MSFOu 240, 2001)       4 texts (5 files)
    #   steinitz   Synja Khanty   Steinitz, Ostjakologische Arbeiten (1975)                  4 texts
    #   lehtisalo  Tundra Nenets  Lehtisalo, Juraksamojedische Volksdichtung (1947)         13 texts
    #
    # Parser family nytud-merged (NytudMergedParser): document = one text
    # (one merged file; Paasonen's text 1314 comes as two files, 1314a and
    # 1314b, kept as upstream splits it), passage = one sentence, urn
    # urn:nabu:nytud-uralic:<collection>:<text>:<sentence number>.
    #
    # == Which layer is the passage text
    #
    # The collector's own transcription where the database carries it
    # (Munkácsi, Wichmann, Steinitz), Hajdú's transliteration of Lehtisalo
    # (the database does not carry Lehtisalo's own), and the IPA for
    # Paasonen (the only original-language layer of that database). Every
    # other layer rides the passage's annotations under its layer name:
    # ipa, cyrillic, transliteration (Ruttkay-Miklián's of Steinitz, Mus's
    # of Lehtisalo) and translation_en / _hu / _de / _ru. The layer order of
    # each collection's files is stated nowhere in them; it was read
    # 2026-12-23 against the per-layer files the databases also serve and
    # is fixed in COLLECTIONS.
    #
    # == Delivery grains (read 2026-12-23)
    #
    # The databases' pages (archive.nytud.hu/depts/tlp/uralic/dbases_*.html)
    # link open Apache directory listings on corpus.nytud.hu (robots.txt
    # disallows only /cgi-bin). Per collection:
    # - aligned/sentence/<name>_merged.txt — every layer, sentence-aligned:
    #   TAKEN, one document each; the listing is held as the census
    #   (<collection>/listing.html);
    # - text/… — the same layers one file each (transcription, Cyrillic,
    #   IPA, each translation): REJECTED, the merged file carries them all;
    # - morf/<name>_morf.txt — the morphological analysis (Cyrillic form,
    #   transcription, IPA, morphemes, lemma, Hungarian morpheme gloss, part
    #   of speech): NOT READ here — a token layer, for a packet of its own;
    # - final/*.eaf (ELAN, 0.3–1.2 MB each) and audio/: REJECTED;
    # - the databases' NEW texts (blogs, a magazine, folklore books of
    #   1995–2013, recordings of 2011–2017; republished by the publishers'
    #   permission, which the pages acknowledge) are not old texts and are
    #   never fetched.
    # A file of a rejected grain found in the tree is skipped by rule.
    #
    # Reconciliation (2026-12-23): the five listings name 40 merged files —
    # munkacsi 6, wichmann 12, paasonen 5, steinitz 4, lehtisalo 13; the
    # metadata tables (metadata/*.pdf) name 39 texts (Paasonen's 1314 is one
    # text in two files). A dry parse of all 40 files: 40 documents, 2,443
    # sentences (munkacsi 167, wichmann 194, paasonen 820, steinitz 581,
    # lehtisalo 681); upstream states no sentence counts. Five Steinitz
    # English lines print their number with a full stop ("41."), and one
    # prints another number ("152" on sentence 151 of text 1): the block
    # places the line, and the misprint rides that passage's "misnumbered"
    # annotation.
    #
    # == Licence
    #
    # None stated on the pages, the listings or the files (read
    # 2026-12-23). The texts are folklore and narratives taken down by
    # Munkácsi (d. 1937), Wichmann (d. 1932), Paasonen (d. 1919), Steinitz
    # (d. 1967) and Lehtisalo (d. 1962); the transliterations, IPA and
    # translations are the project's. Held in a private research library,
    # credited, never republished → research_private (the pomic shape).
    #
    # == fetch
    #
    # Five listing GETs, then one GET per listed merged file not yet held,
    # a second apart (about 45 requests, under a minute and a half). A
    # listing without the autoindex shape or without a merged file aborts
    # before anything lands. Nothing is ever deleted: a file the listing no
    # longer names stays held and is still read.
    class NytudUralic < Nabu::Adapter
      SLUG = "nytud-uralic"
      BASE_URL = "https://corpus.nytud.hu/people/eszter/uralic_preerc"
      PAGE_URL = "https://archive.nytud.hu/depts/tlp/uralic/dbases.html"
      URN_PREFIX = "urn:nabu:nytud-uralic:"
      LISTING_FILE = "listing.html"
      LISTING_PATH = "aligned/sentence/"
      MERGED_SUFFIX = "_merged.txt"
      INDEX_MARKER = "Index of"
      MERGED_HREF = %r{href="([^"?/]+_merged\.txt)"}
      # const: crawl politeness pause, not a corpus claim — a small
      # institute server; one request a second.
      DELAY = 1.0

      CREDIT = "Research Institute for Linguistics, Budapest — the Uralic old-text databases of the project " \
               "\"Languages under the Influence\" (ERC_15_HU, OTKA 118079); archive.nytud.hu/depts/tlp/uralic/"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Uralic old texts of the Budapest Research Institute for Linguistics — Munkácsi and " \
              "Wichmann (Udmurt), Paasonen and Steinitz (Khanty), Lehtisalo (Nenets)",
        license: "No licence stated (the database pages, directory listings and files read 2026-12-23). " \
                 "The texts were taken down by Munkácsi (published 1887), Wichmann (1901), Paasonen (ed. " \
                 "Vértes 2001), Steinitz (1975) and Lehtisalo (1947); the transliterations, IPA and " \
                 "translations are the project's work, held in a private research library, credited, " \
                 "never republished.",
        license_class: "research_private",
        upstream_url: PAGE_URL,
        parser_family: "nytud-merged",
        credit: CREDIT
      )

      # One collection: its directory under BASE_URL, the language, the
      # database's own name for the variety (the dialect facet), the
      # layers in file order, the layer the passage text is, what each
      # layer is, the edition, the recording envelope and the place the
      # database names for the whole collection (nil: per text, or none).
      # The recording envelopes are NOT read from the source: checked on the
      # held tree 2026-12-28, the directory listings carry only the files'
      # 2017 upload dates and the text files no header at all. Each envelope
      # is the collector's fieldwork years as the Uralic literature gives
      # them, closed by the edition's year, and its raw says so.
      Collection = Data.define(:key, :path, :language, :database, :layers, :text_layer, :layer_notes,
                               :edition, :short, :date, :place)

      COLLECTIONS = [
        Collection.new(
          key: "munkacsi", path: "udm/regi_szovegek/Munkacsi", language: "udm", database: "Udmurt",
          layers: %w[ipa transcription cyrillic translation_en translation_hu], text_layer: "transcription",
          layer_notes: { "transcription" => "Munkácsi's transcription", "ipa" => "IPA",
                         "cyrillic" => "Cyrillic", "translation_en" => "English",
                         "translation_hu" => "Hungarian" },
          edition: "Munkácsi Bernát, Votják népköltészeti hagyományok. Budapest: Magyar Tudományos Akadémia, 1887",
          short: "Munkácsi 1887",
          date: { "not_before" => 1885, "not_after" => 1887,
                  "raw" => "taken down on Munkácsi's Udmurt journey of 1885; published 1887" },
          place: nil
        ),
        Collection.new(
          key: "wichmann", path: "udm/regi_szovegek/Wichmann", language: "udm", database: "Udmurt",
          layers: %w[ipa transcription cyrillic translation_en translation_de], text_layer: "transcription",
          layer_notes: { "transcription" => "Wichmann's transcription", "ipa" => "IPA",
                         "cyrillic" => "Cyrillic", "translation_en" => "English",
                         "translation_de" => "German (Wichmann's)" },
          edition: "Yrjö Wichmann, Wotjakische Sprachproben II. Sprichwörter, Rätsel, Märchen, Sagen und " \
                   "Erzählungen. Journal de la Société Finno-Ougrienne XIX. Helsinki, 1901, 1–200",
          short: "Wichmann 1901",
          date: { "not_before" => 1891, "not_after" => 1901,
                  "raw" => "taken down on Wichmann's Udmurt journeys of the 1890s; published 1901" },
          place: nil
        ),
        Collection.new(
          key: "paasonen", path: "kca/szurguti/regi_szovegek/Paasonen", language: "kca",
          database: "Surgut Khanty",
          layers: %w[ipa translation_en translation_hu translation_de translation_ru], text_layer: "ipa",
          layer_notes: { "ipa" => "IPA (Vértes's re-transcription of Paasonen)", "translation_en" => "English",
                         "translation_hu" => "Hungarian", "translation_de" => "German",
                         "translation_ru" => "Russian" },
          edition: "Edith Vértes, Heikki Paasonens surgutostjakische Textsammlungen am Jugan. Mémoires de la " \
                   "Société Finno-Ougrienne 240. Helsinki, 2001",
          short: "Paasonen (Vértes 2001)",
          date: { "not_before" => 1900, "not_after" => 1902,
                  "raw" => "taken down on the Yugan on Paasonen's Ob-Ugric journey of 1900–1902; edited 2001" },
          place: "Yugan"
        ),
        Collection.new(
          key: "steinitz", path: "kca/szinjai/regi_szovegek/steinitz", language: "kca",
          database: "Synja Khanty",
          layers: %w[ipa transcription transliteration translation_en translation_hu translation_de],
          text_layer: "transcription",
          layer_notes: { "transcription" => "Steinitz's transcription", "ipa" => "IPA",
                         "transliteration" => "transliteration by Eszter Ruttkay-Miklián",
                         "translation_en" => "English", "translation_hu" => "Hungarian",
                         "translation_de" => "German" },
          edition: "Wolfgang Steinitz, Ostjakologische Arbeiten. Budapest: Akadémiai Kiadó, 1975",
          short: "Steinitz 1975",
          date: { "not_before" => 1935, "not_after" => 1935,
                  "raw" => "taken down on the Synja on Steinitz's journey of 1935; published 1975" },
          place: "Synja"
        ),
        Collection.new(
          key: "lehtisalo", path: "yrk/regi_szovegek/Lehtisalo", language: "yrk", database: "Tundra Nenets",
          layers: %w[ipa transcription transliteration cyrillic translation_en translation_hu translation_de],
          text_layer: "transcription",
          layer_notes: { "transcription" => "transliteration by Péter Hajdú", "ipa" => "IPA",
                         "transliteration" => "transliteration by Nikolett Mus", "cyrillic" => "Cyrillic",
                         "translation_en" => "English", "translation_hu" => "Hungarian",
                         "translation_de" => "German (Lehtisalo's)" },
          edition: "Toivo Lehtisalo, Juraksamojedische Volksdichtung. Helsinki: Suomalais-Ugrilainen Seura, 1947",
          short: "Lehtisalo 1947",
          date: { "not_before" => 1911, "not_after" => 1914,
                  "raw" => "taken down on Lehtisalo's Nenets journeys of 1911–1912 and 1914; published 1947" },
          place: nil
        )
      ].freeze

      # The databases' metadata tables (archive.nytud.hu/depts/tlp/uralic/
      # metadata/udmurt01.pdf, udmurt02.pdf, surgutkhanty01.pdf,
      # synjakhanty01.pdf, tundranenec01.pdf; read 2026-12-23), transcribed:
      # per file text, the English title, the edition's text number and
      # pages, the genre and the (sub)dialect column verbatim ("n.a." and
      # blanks dropped).
      TEXTS = {
        "munkacsi" => {
          "III3" => ["the human's sin", "III/3", "52", "folklore, legend fragment", "Sarapul, Southern dialect"],
          "III4" => ["the women's sin", "III/4", "53-54", "folklore, legend fragment", "Sarapul, Southern dialect"],
          "V4" => ["the three magi", "V/4", "85-86", "folklore, folktale", "Southern, periferial"],
          "VI2" => ["the Vu-murt and the rope-maker", "VI/2", "111-112", "folklore, folktale",
                    "Sarapul, Southern dialect"],
          "VII1" => ["why is the rabbit's ear tip black and why is its tail short?", "VII/1", "118-119",
                     "folklore, animal tale", "Sarapul, Southern dialect"],
          "X" => ["the Akaška festival", "X", "169-171", "folklore, description of folk customs",
                  "Southern, periferial"]
        },
        "wichmann" => {
          "2" => ["the man and the forest sprite", "2", "56-7", "folklore", "Malmyzh-Urzhum, Southern, periferial"],
          "14" => ["the human and the forest sprite", "14", "85-86", "folklore", "Yelabuga, Southern, periferial"],
          "15" => ["the origin of the bear", "15", "87", "folklore", "Yelabuga, Southern, periferial"],
          "23" => ["the human and the bear", "23", "115-6", "folklore", "Malmyzh, Southern, periferial"],
          "24" => ["the fox", "24", "117", "folklore", "Malmyzh, Southern, periferial"],
          "25" => ["how the water sprite was talking to the votyak", "25", "119", "folklore",
                   "Glazov, Northern dialect"],
          "26" => ["the man and the water sprites", "26", "120-121", "folklore", "Glazov, Northern dialect"],
          "27" => ["how the votyak knave married the water sprite's daughter", "27", "122", "folklore",
                   "Glazov, Northern dialect"],
          "28" => ["the water sprite and the bear", "28", "124", "folklore", "Glazov, Northern dialect"],
          "29" => ["how the water sprite, the bear, the forest sprite and the familiar spirit originated", "29",
                   "125", "folklore", "Glazov, Northern dialect"],
          "30" => ["the fight between the forest sprites and the water sprites", "30", "126-7", "folklore",
                   "Glazov, Northern dialect"],
          "31" => ["what the forest sprite lost and won by playing cards", "31", "128-9", "folklore",
                   "Glazov, Northern dialect"]
        },
        "paasonen" => {
          "1313" => ["The Village with Seven Houses", "1313", "18-31", "tale", "Yugan"],
          "1314a" => ["The Little Bird and his Sister", "1314", "44-57", "tale", "Yugan"],
          "1314b" => ["The Little Bird and his Sister", "1314", "44-57", "tale", "Yugan"],
          "1315" => ["To Make a Boat", "1315", "68-79", "tale", "Yugan"],
          "1316" => ["A Strong Man", "1316", "94-99", "tale", "Yugan"]
        },
        "steinitz" => {
          "1" => ["The River Elder", "1", "53-79", "essay", nil],
          "2" => ["The moś lady and the por lady", "2", "80-89", "tale", nil],
          "3" => ["kemjas, the youngest of three men", "3", "89-101", "tale", nil],
          "4" => ["kaj", "4", "101-107", "tale", nil]
        },
        "lehtisalo" => {
          "3" => ["Holy legend", "3", "6-9", "folklore", nil],
          "6" => ["Once there was a huge sacred place…", "6", "13-15", "folklore", nil],
          "7" => ["Holy legend", "7", "15-16", "folklore", nil],
          "8" => ["The shaman's journey to the other world", "8", "16-17", "folklore", "Obdorsk, Eastern (?)"],
          "10" => ["The ostyak elder lives alone…", "10", "20-22", "folklore", "Taz, Eastern"],
          "12" => ["When the earth was created, there lived three men…", "12", "24-25", "folklore", nil],
          "15" => ["Legend", "15", "30-31", "folklore", "Obdorsk, Eastern (?)"],
          "20" => ["When the earth was created, there lived a man…", "20", "36-37", "folklore", nil],
          "26" => ["Legend", "26", "69-71", "folklore", nil],
          "30" => ["Legend", "30", "74-76", "folklore", "Western (?)"],
          "40" => ["Legend", "40", "95-97", "folklore", "Obdorsk, Eastern (?)"],
          "47" => ["The Parnee elder has a daughter", "47", "109-113", "folklore", "Taz, Eastern"],
          "79" => ["A narrative song of lament", "79", "420-438", "folklore", nil]
        }
      }.freeze

      # The first comma part of the (sub)dialect column is a place unless
      # it names a dialect group.
      DIALECT_WORDS = /\A(Southern|Northern|Eastern|Western)\b/

      # Files of the rejected grains, by name.
      REJECTED = [
        [/_morf\.txt\z/, "the morphological analysis — a token layer, not read by this adapter"],
        [/\.eaf\z/, "an ELAN file — the merged file carries the same layers"],
        [/\.(wav|mp3)\z/, "audio — not taken"]
      ].freeze
      LAYER_FILE_NOTE = "a single-layer file — the merged file carries every layer"

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        COLLECTIONS.map do |collection|
          Nabu::Adapter::HttpProbeTarget.new(label: "#{collection.key} listing", zip_url: listing_url(collection),
                                             metadata_url: nil, state_subdir: "", liveness_only: true)
        end
      end

      def self.collection(key) = COLLECTIONS.find { |c| c.key == key }

      def self.listing_url(collection) = "#{BASE_URL}/#{collection.path}/#{LISTING_PATH}"

      # The merged file names a listing page names, in page order.
      def self.listed_files(html) = html.scan(MERGED_HREF).flatten.uniq

      def initialize(delay: DELAY, http: Nabu::ZipFetch.default_http, sleeper: ->(seconds) { sleep(seconds) },
                     user_agent: Nabu::WikiFetch::USER_AGENT)
        super()
        @delay = delay
        @http = http
        @sleeper = sleeper
        @user_agent = user_agent
        @requests = 0
      end

      # -- discover / parse ------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        COLLECTIONS.each do |collection|
          merged_files(workdir, collection).each do |path|
            text = text_id(collection, File.basename(path))
            next unless text

            yield Nabu::DocumentRef.new(
              source_id: SLUG, id: "#{URN_PREFIX}#{collection.key}:#{text.downcase}",
              path: File.expand_path(path), metadata: { "collection" => collection.key, "text" => text }
            )
          end
        end
      end

      def parse(document_ref)
        collection = self.class.collection(document_ref.metadata.fetch("collection"))
        text = document_ref.metadata.fetch("text")
        sentences = NytudMergedParser.new(layers: collection.layers).sentences(document_ref.path)
        document = Nabu::Document.new(urn: document_ref.id, language: collection.language,
                                      title: title(collection, text), canonical_path: document_ref.path,
                                      metadata: document_metadata(collection, text))
        sequence = 0
        sentences.each do |sentence|
          passage = passage(document_ref.id, collection, sentence, sequence)
          next unless passage

          document << passage
          sequence += 1
        end
        raise ParseError, "#{document_ref.path}: no sentences" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      def discovery_skips(workdir)
        skipped = []
        unrecognized = []
        Dir.children(workdir).sort.each do |entry|
          next if entry.start_with?(".")

          collection = self.class.collection(entry)
          if collection
            census_collection(workdir, collection, skipped, unrecognized)
          else
            stray_files(workdir, entry).each do |file|
              skipped << "#{file}: not one of the five old-text collections — the databases' new texts " \
                         "are not taken"
            end
          end
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped.size, unrecognized: unrecognized.size,
                                          notes: skipped + unrecognized)
      end

      # -- fetch -----------------------------------------------------------------

      # +force+ is part of the fetch interface; nothing here ever deletes.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        listings = COLLECTIONS.to_h do |collection|
          progress&.call("#{SLUG} listing #{collection.key}…\n")
          [collection, read_listing(collection)]
        end
        fetched = 0
        held = 0
        listings.each do |collection, (html, names)|
          write_atomic!(File.join(workdir, collection.key, LISTING_FILE), html)
          names.each do |name|
            target = File.join(workdir, collection.key, name)
            if File.file?(target)
              held += 1
              next
            end

            progress&.call("#{SLUG} #{collection.key}/#{name}\n")
            write_atomic!(target, merged_body(collection, name))
            fetched += 1
          end
        end
        Nabu::FetchReport.new(sha: tree_sha(workdir), fetched_at: Time.now,
                              notes: "#{listings.values.sum { |(_, names)| names.size }} listed; " \
                                     "#{fetched} fetched, #{held} already held")
      end

      private

      def merged_files(workdir, collection)
        Dir.glob(File.join(workdir, collection.key, "*#{MERGED_SUFFIX}")).sort_by do |path|
          text = text_id(collection, File.basename(path)).to_s
          [text.to_i, text]
        end
      end

      # "munkacsiIII4_merged.txt" → "III4"; nil for a name outside the
      # collection's own pattern.
      def text_id(collection, name)
        stem = name.delete_suffix(MERGED_SUFFIX)
        return nil if stem == name || !stem.downcase.start_with?(collection.key)

        text = stem[collection.key.size..]
        text.match?(/\A[0-9A-Za-z]+\z/) ? text : nil
      end

      def census_collection(workdir, collection, skipped, unrecognized)
        dir = File.join(workdir, collection.key)
        return unless File.directory?(dir)

        listed = held_listing(dir)
        files = Dir.children(dir).reject { |name| name.start_with?(".") }.sort
        files.each do |name|
          next if name == LISTING_FILE

          note = file_note(collection, name)
          next if note == :taken

          (note ? skipped : unrecognized) << "#{collection.key}/#{name}: #{note || 'unrecognized'}"
        end
        listed&.each do |name|
          unless files.include?(name)
            skipped << "#{collection.key}/#{name}: listed upstream, not held — awaiting the fetch"
          end
        end
      end

      # The files under a top-level entry that is no collection,
      # workdir-relative.
      def stray_files(workdir, entry)
        path = File.join(workdir, entry)
        return [entry] unless File.directory?(path)

        files = Dir.glob("**/*", base: path).select { |file| File.file?(File.join(path, file)) }
        files.map { |file| "#{entry}/#{file}" }
      end

      # :taken, a skip note, or nil (unrecognized).
      def file_note(collection, name)
        return :taken if name.end_with?(MERGED_SUFFIX) && text_id(collection, name)

        REJECTED.each { |(pattern, note)| return note if name.match?(pattern) }
        LAYER_FILE_NOTE if name.downcase.start_with?(collection.key)
      end

      def held_listing(dir)
        path = File.join(dir, LISTING_FILE)
        File.file?(path) ? self.class.listed_files(SourceRead.utf8_file(path, label: "#{SLUG} listing")) : nil
      end

      def title(collection, text)
        row = TEXTS.dig(collection.key, text)
        return "#{collection.short}, text #{text}" unless row

        "#{row[0]} (#{collection.short}, #{row[1]})"
      end

      def document_metadata(collection, text)
        english, number, pages, genre, subdialect = TEXTS.dig(collection.key, text)
        place = collection.place || place_of(subdialect)
        facets = { "collection" => collection.key, "dialect" => collection.database, "genre" => genre,
                   "subdialect" => subdialect }.compact
        { "collection" => collection.key, "database" => collection.database, "edition" => collection.edition,
          "text_number" => number, "pages" => pages, "title_en" => english, "file_text" => text,
          "layers" => collection.layer_notes, "text_layer" => collection.text_layer,
          "date" => collection.date, "place" => place, "facets" => facets }.compact
      end

      def place_of(subdialect)
        first = subdialect.to_s.split(",").first.to_s.strip
        first.empty? || first.match?(DIALECT_WORDS) ? nil : first
      end

      def passage(document_urn, collection, sentence, sequence)
        text = sentence.layers[collection.text_layer]
        return nil if text.nil?

        annotations = sentence.layers.except(collection.text_layer).compact
                              .transform_values { |value| Normalize.nfc(value) }
        # upstream's misprinted line numbers, kept as printed
        annotations["misnumbered"] = sentence.misnumbered unless sentence.misnumbered.empty?
        Nabu::Passage.new(urn: "#{document_urn}:#{sentence.number}", language: collection.language,
                          text: Normalize.nfc(text), annotations: annotations, sequence: sequence)
      end

      # -- fetch helpers -----------------------------------------------------------

      def read_listing(collection)
        url = self.class.listing_url(collection)
        html = get(url)
        names = self.class.listed_files(html)
        if names.empty? || !html.include?(INDEX_MARKER)
          raise FetchError, "#{SLUG}: #{url} is not a directory listing naming merged files — an outage or " \
                            "a reshaped site; nothing written"
        end

        [html, names]
      end

      def merged_body(collection, name)
        body = get("#{self.class.listing_url(collection)}#{name}")
        unless merged_text?(body, "#{collection.key}/#{name}")
          raise FetchError, "#{SLUG}: #{collection.key}/#{name} is not a merged text file (an error page?) — " \
                            "nothing written"
        end

        body
      end

      # A fetched body that reads as UTF-8 and opens on a numbered line.
      def merged_text?(body, label)
        SourceRead.utf8(body, label: "#{SLUG}: #{label}").delete_prefix(NytudMergedParser::BOM).match?(/\A\d+[ .]/)
      rescue Nabu::ParseError
        false
      end

      def get(url)
        @sleeper.call(@delay) if @delay.positive? && @requests.positive?
        @requests += 1
        response, = Nabu::RedirectFollow.get(url, http: @http, error: Nabu::FetchError,
                                                  headers: { "User-Agent" => @user_agent })
        response.body.to_s.dup.force_encoding(Encoding::UTF_8)
      end

      def write_atomic!(target, body)
        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite("#{target}.tmp", body)
        File.rename("#{target}.tmp", target)
      end

      def tree_sha(workdir)
        files = COLLECTIONS.flat_map do |collection|
          Dir.glob(File.join(workdir, collection.key, "{#{LISTING_FILE},*#{MERGED_SUFFIX}}"))
        end
        held = files.map { |path| [path.delete_prefix(workdir), Digest::SHA256.file(path).hexdigest] }.sort
        Digest::SHA256.hexdigest(JSON.generate(held))
      end
    end
  end
end
