# frozen_string_literal: true

require "nokogiri"

require_relative "../fetch/zip_fetch"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # tartu-livonian: Tartu Ülikooli liivi keele korpus — the University of
    # Tartu Livonian corpus (Miina Norvik, Tuuli Tuisk, 2024; Institute of
    # Estonian and General Linguistics; DataDOI doi:10.23673/RE-473, version
    # 1, released 2024-07-29). Livonian texts from three published
    # collections — E. N. Setälä's "Näytteitä liivin kielestä" (1953, texts
    # written down in 1888 and 1912), L. Kettunen's "Untersuchung über die
    # livische Sprache" (1925, recorded 1920–1925) and J. Mägiste's
    # "Liiviläisiä tekstejä" (1964, recorded 1943) — in the collections'
    # own phonetic transcription, and three transcribed recordings of
    # Poulīn Kļaviņa (2000) and Grizelda Kristiņ (2010) in Livonian
    # orthography; East Livonian, West Livonian and Salaca (Īra) Livonian.
    # Every word is annotated by hand: Livonian lemma, Estonian and English
    # meaning, part of speech and form.
    #
    # == Upstream and grains (read 2026-12-31 on the Dataverse API)
    #
    # The dataset serves nine files: README.txt, liivi_korpuse_taustaks.txt
    # (the annotation notes), metaandmed_kirjalikud.csv (the written texts'
    # speaker metadata), four frequency lists (sagedusloend_*.csv), a
    # statistics page (migratsioonieelne_statistika.html) and
    # morf_liv_korpus.zip — the annotated texts. The adapter fetches the
    # zip only: the metadata CSV repeats what every text's own <info>
    # carries (the one column it adds, the speaker's name as the source
    # spells it, is left — declared coarse), and the frequency lists and
    # statistics are derived from the same texts.
    #
    # Inside the zip (209 members): liivike/kirjalikud/<collection>/ (the
    # written texts; Setälä's in three sub-folders Satuja "tales",
    # Tarinoita "stories", Tapojen_kuvauksia "descriptions of customs") and
    # liivike/suulised/ (the recordings), 201 XML files and 8 directory
    # entries. ZipFetch unpacks the single top directory into the workdir.
    #
    #   text (<liivike>, one file)      THE DOCUMENT — 198 written + 3 oral
    #   sentence (<lause id="l<n>">)    THE PASSAGE — 6,410 filed
    #   word (<sone>)                   annotations "tokens" — 119,315
    #
    # Dry parse of the pin (2026-12-31, 1.6 s): 201 documents / 6,374
    # passages (6,117 liv + 257 apparatus lines, below), 119,279 tokens.
    # 36 filed sentences hold one blank <sone> only (Kettunen_45 l4 …):
    # no passage, each named on its document's "blank_sentences".
    # Reconciliation with upstream's own count (the README and
    # sagedusloend_sonad_kokku.csv): "kirjalik 116531 / suuline 2784" words
    # are the word tokens; the 119,315 <sone> elements also hold the
    # punctuation and transcription marks (meta="vahemärk", 30,610) and
    # the 36 blanks. Every file is taken; nothing is skipped by rule.
    #
    # == Documents and passages
    #
    # urn:nabu:tartu-livonian:<file stem> (Kettunen_01, Satuja_01,
    # SU0271-07_LIIVI_Grizelda_Kristin — stems are unique across the
    # folders); passage <document>:<lause id> (…:Kettunen_01:l1). The
    # passage text is the sentence's words in order, every <sone> kept as
    # upstream transcribes it — the editors' comments, numbers and
    # transcription marks (| = / //) included, as the collections print
    # them: sentence punctuation (. , : ; ? ! and closing brackets) closes
    # up to the word before it, an opening bracket to the word after; every
    # other piece is space-separated. The words ride as annotations
    # "tokens" — form, lemma (Livonian, modern orthography), gloss
    # (Estonian, upstream "tahendus"), gloss_en ("ingl"), gloss_lv
    # ("lati"), pos ("liik"), morph ("vorm"), page ("lk", the collection's
    # page), meta (upstream's class of a non-word: vahemärk punctuation,
    # number, kommentaar, muukeelne other-language word, intervjueerija,
    # poolik sõna), lang ("keel"), comment, style, auto — each only when
    # upstream gives it. The sentence's speaker id ("koneleja") rides as
    # "speaker", the collection page of its first word as "page".
    #
    # == Axes (aggressive mining)
    #
    # date — the year the text was written down or recorded (<lindistus
    # aasta>: "1888?", "1925", "2010") on the :structured lane, one-year
    # envelopes, the "?" kept in raw; the collection's publication year
    # rides in "collection". place — the village (<kyla>: Irē, Kūolka,
    # Pizā, Vaid …) with upstream's own coordinates as "lat, lon". dialect
    # — <murre> (idaliivi, lääneliivi, Īra) as facet "dialect" with an
    # English label; text type — <tyyp> (kirjalik written / suuline oral)
    # as facet "text_type"; the Setälä sub-folder as facet "genre"
    # (Satuja, Tarinoita, Tapojen_kuvauksia — upstream's own section
    # titles). The speakers (<keelejuht>, <intervjueerija>: name, id, sex,
    # age, birth year and place) ride as "speakers"; the recording's and
    # transcription's record (tape id, recorders, transcriber, length) as
    # "recording". lect — liv on every passage (the interviewers of the
    # recordings speak Livonian too; single Estonian or Latvian words are
    # marked on their tokens), except the editors' apparatus: a sentence
    # in which no token is a Livonian word — every token upstream-classed
    # punctuation, number, comment or other-language word (muukeelne), none
    # lemmatized — is the collection's own line (a text number, the
    # speaker-and-date line, "(Phonogr. nr. 14)", Mägiste's Finnish
    # titles) and reads "und" with annotation "apparatus" (257). Declared
    # coarse: the few Estonian sentences the oral transcripts leave
    # unmarked ("see on hea öelda") stay liv.
    #
    # == License
    #
    # The dataset record's licence: "CC BY 4.0"
    # (http://creativecommons.org/licenses/by/4.0, SPDX CC-BY-4.0; read
    # 2026-12-31) → attribution. Cite as the README asks: Norvik, Miina,
    # Tuuli Tuisk. 2024. Tartu Ülikooli liivi keele korpus. Tartu Ülikooli
    # eesti ja üldkeeleteaduse instituut. https://doi.org/10.23673/re-473.
    class TartuLivonian < Nabu::Adapter
      SLUG = "tartu-livonian"
      URN_PREFIX = "urn:nabu:#{SLUG}:".freeze
      DATASET_URL = "https://datadoi.ee/dataset.xhtml?persistentId=doi:10.23673/RE-473"
      ZIP_URL = "https://datadoi.ee/api/access/datafile/7822"
      # sha256 of morf_liv_korpus.zip (1,673,151 B; its md5
      # 58f54ab3b5fe940d348e095c9d664089 is the dataset record's own
      # checksum), fetched 2026-12-31. The dataset version is frozen: a new
      # version is a new file and a re-pin.
      ZIP_SHA256 = "c2807fce8fea61932bb3b84ff48aa67ed43cf360d576f24a66de4e23257afed2"
      TEXT_DIRS = %w[kirjalikud suulised].freeze
      LANGUAGE = "liv"

      DIALECTS = { "idaliivi" => "East Livonian", "lääneliivi" => "West Livonian",
                   "Īra" => "Salaca Livonian" }.freeze
      TEXT_TYPES = { "kirjalik" => "written", "suuline" => "oral" }.freeze
      GENRE_DIRS = %w[Satuja Tarinoita Tapojen_kuvauksia].freeze

      TOKEN_KEYS = { "lemma" => "lemma", "tahendus" => "gloss", "ingl" => "gloss_en", "lati" => "gloss_lv",
                     "liik" => "pos", "vorm" => "morph", "lk" => "page", "meta" => "meta", "keel" => "lang",
                     "kommentaar" => "comment", "stiil" => "style", "auto" => "auto" }.freeze
      CLOSE_LEFT = /\A(?:[.,:;?!)\]]+|\.\.\.?)\z/
      OPEN_RIGHT = /\A[(\[]\z/
      NO_VALUE = ["N/A", ""].freeze
      # An apparatus line's language is not stated (Finnish headings in
      # Mägiste, German notes in Kettunen and Setälä, bare numbers); the
      # token classes that make a line apparatus when no token is a word.
      APPARATUS_LANGUAGE = "und"
      APPARATUS_META = %w[vahemärk number kommentaar muukeelne].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Tartu Ülikooli liivi keele korpus — the University of Tartu Livonian corpus (Norvik, Tuisk 2024)",
        license: "CC BY 4.0 — the DataDOI dataset record's licence (doi:10.23673/RE-473). Cite: Norvik, " \
                 "Miina, Tuuli Tuisk. 2024. Tartu Ülikooli liivi keele korpus. Tartu Ülikooli eesti ja " \
                 "üldkeeleteaduse instituut. https://doi.org/10.23673/re-473",
        license_class: "attribution",
        upstream_url: DATASET_URL,
        parser_family: "liivike-xml"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "morf_liv_korpus.zip", zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      # +pin+ overrides the release sha (tests).
      def initialize(pin: ZIP_SHA256)
        super()
        @pin = pin
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
                                   progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now,
                              notes: [fetch.not_modified? ? "not modified (304)" : "datadoi sha pin verified",
                                      attic_notes(fetch.atticked)].compact.join("; "))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir)
        return enum_for(:discover, workdir) unless block_given?

        text_paths(workdir).each do |path|
          rel = path.delete_prefix("#{File.expand_path(workdir)}/")
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{File.basename(path, '.xml')}",
                                      path: path, metadata: { "file" => rel })
        end
      end

      def parse(document_ref)
        xml = Nokogiri::XML(SourceRead.utf8_file(document_ref.path, label: SLUG), &:strict)
        root = xml.root
        raise Nabu::ParseError, "#{document_ref.path}: not a liivike text" unless root&.name == "liivike"

        info = root.at_xpath("./info") or raise Nabu::ParseError, "#{document_ref.path}: no <info>"
        sentences = root.xpath("./sisu/lause")
        raise Nabu::ParseError, "#{document_ref.path}: no sentences" if sentences.empty?

        rel = document_ref.metadata.fetch("file")
        passages = sentences.filter_map { |sentence| passage(document_ref.id, sentence) }
        raise Nabu::ParseError, "#{document_ref.path}: no sentence carries a word" if passages.empty?

        metadata = document_metadata(info, rel)
        blank = sentences.map { |s| s["id"] } - passages.map { |p| p.urn.split(":").last }
        metadata["blank_sentences"] = blank unless blank.empty?
        document = Document.new(urn: document_ref.id, language: LANGUAGE, title: title(info, document_ref),
                                canonical_path: document_ref.path, metadata: metadata)
        passages.each_with_index { |unit, sequence| document << unit.with(sequence: sequence) }
        document
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      def text_paths(workdir)
        root = File.expand_path(workdir)
        TEXT_DIRS.flat_map { |dir| Dir.glob(File.join(root, dir, "**", "*.xml")).sort }
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "#{SLUG}: downloaded artifact misses the release sha256 pin (expected #{@pin}, got #{fetch.sha}) " \
              "— the DataDOI dataset version is frozen; read #{DATASET_URL} before re-pinning"
      end

      # -- the document ------------------------------------------------------

      def title(info, ref)
        stem = File.basename(ref.path, ".xml")
        speaker = value(info.at_xpath("./keelejuht"))
        village = value(info.at_xpath("./kyla"))
        who = [speaker, village && "(#{village})"].compact.join(" ")
        head = if (work = info.at_xpath("./teos"))
                 "#{value(work)} #{work['aasta']}, #{stem}"
               else
                 "Recording #{value(info.at_xpath('./lindistus')) || stem}"
               end
        Normalize.nfc(who.empty? ? head : "#{head} — #{who}")
      end

      def document_metadata(info, rel)
        murre = value(info.at_xpath("./murre"))
        tyyp = value(info.at_xpath("./tyyp"))
        {
          "file" => rel,
          "transcription" => value(info.at_xpath("./kirjaviis")),
          "dialect" => murre,
          "text_type" => tyyp,
          "collection" => collection(info.at_xpath("./teos")),
          "speakers" => speakers(info),
          "recording" => recording(info),
          "date" => date(info.at_xpath("./lindistus")&.[]("aasta")),
          "place" => place(info.at_xpath("./kyla")),
          "facets" => facets(murre, tyyp, rel)
        }.compact.then { |meta| deep_nfc(meta) }
      end

      def collection(work)
        return nil if work.nil?

        { "editor" => value(work), "title" => work["pealkiri"], "year" => work["aasta"],
          "place" => work["koht"] }.compact
      end

      def speakers(info)
        list = info.xpath("./keelejuht | ./intervjueerija").map do |node|
          role = node.name == "keelejuht" ? "speaker" : "interviewer"
          attrs = { "id" => node["id"], "sex" => node["sugu"], "age" => node["vanus"],
                    "birth_year" => node["synniaasta"], "birthplace" => node["synnikoht"],
                    "education" => node["haridus"] }.reject { |_key, val| NO_VALUE.include?(val.to_s) }
          { "name" => value(node), "role" => role }.merge(attrs).compact
        end
        list.empty? ? nil : list
      end

      def recording(info)
        tape = info.at_xpath("./lindistus")
        transcript = info.at_xpath("./litereering")
        record = {
          "tape" => value(tape), "recorded_by" => tape&.[]("lindistaja"),
          "transcribed" => transcript&.[]("aasta"), "transcribed_by" => transcript&.[]("litereerija"),
          "note" => value(info.at_xpath("./muu"))
        }.reject { |_key, val| val.nil? || NO_VALUE.include?(val) }
        record.empty? ? nil : record
      end

      # "1888?" → 1888–1888 with the query kept in raw.
      def date(raw)
        return nil if raw.nil? || NO_VALUE.include?(raw)

        year = raw[/\A\d{4}/] or return { "raw" => raw }
        { "not_before" => year.to_i, "not_after" => year.to_i, "raw" => raw }
      end

      # The village with upstream's own coordinates, "lat, lon".
      def place(village)
        name = value(village)
        return nil if name.nil?

        lat = village["latituud"]
        lon = village["longituud"]
        geo = [lat, lon].all? { |part| part.to_s.match?(/\A-?\d+(?:\.\d+)?\z/) } ? "#{lat}, #{lon}" : nil
        { "ancient" => name, "geo" => geo }.compact
      end

      def facets(murre, tyyp, rel)
        facets = {}
        facets["dialect"] = { "value" => DIALECTS.fetch(murre, murre), "raw" => murre } if murre
        facets["text_type"] = { "value" => TEXT_TYPES.fetch(tyyp, tyyp), "raw" => tyyp } if tyyp
        genre = rel.split("/").find { |part| GENRE_DIRS.include?(part) }
        facets["genre"] = { "value" => genre, "raw" => genre } if genre
        facets.empty? ? nil : facets
      end

      # -- the sentence ------------------------------------------------------

      # nil for a sentence whose only word is blank (upstream files a few:
      # Kettunen_45 l4 holds one <sone> of a single space) — named on the
      # document's "blank_sentences", never a passage.
      def passage(doc_urn, sentence)
        id = sentence["id"].to_s.strip
        raise Nabu::ParseError, "#{doc_urn}: a <lause> without an id" if id.empty?

        tokens = sentence.xpath("./sone").map { |word| token(word) }.reject { |tok| tok["form"].empty? }
        return nil if tokens.empty?

        apparatus = apparatus?(tokens)
        annotations = { "speaker" => sentence["koneleja"], "page" => tokens.first["page"],
                        "apparatus" => (true if apparatus), "tokens" => tokens }.compact
        Nabu::Passage.new(urn: "#{doc_urn}:#{id}", language: apparatus ? APPARATUS_LANGUAGE : LANGUAGE,
                          text: reading(tokens), annotations: annotations, sequence: 0)
      end

      # The editor's own lines — a text's number, the speaker-and-date
      # line, the phonograph reference, a Finnish or German heading: no
      # token is a word (each one is upstream-classed punctuation, number
      # or comment) and none carries a lemma.
      def apparatus?(tokens)
        tokens.none? { |tok| tok["lemma"] || !APPARATUS_META.include?(tok["meta"]) }
      end

      def token(word)
        token = { "form" => Normalize.nfc(word.text.gsub(/[[:space:]]+/, " ").strip) }
        TOKEN_KEYS.each do |attr, key|
          val = word[attr].to_s.strip
          token[key] = Normalize.nfc(val) unless val.empty?
        end
        token
      end

      # The documented join: closing punctuation to the left, an opening
      # bracket to the right, everything else space-separated.
      def reading(tokens)
        out = +""
        glue_next = false
        tokens.each do |tok|
          form = tok["form"]
          out << " " unless out.empty? || glue_next || (tok["meta"] == "vahemärk" && form.match?(CLOSE_LEFT))
          out << form
          glue_next = tok["meta"] == "vahemärk" && form.match?(OPEN_RIGHT)
        end
        out
      end

      def value(node)
        return nil if node.nil?

        text = Normalize.nfc(node.text.gsub(/[[:space:]]+/, " ").strip)
        NO_VALUE.include?(text) ? nil : text
      end

      def deep_nfc(val)
        case val
        when String then Normalize.nfc(val)
        when Hash then val.transform_values { |v| deep_nfc(v) }
        when Array then val.map { |v| deep_nfc(v) }
        else val
        end
      end
    end
  end
end
