# frozen_string_literal: true

require_relative "mordvin_folk_poetry_parser"
require_relative "../fetch/git_fetch"

module Nabu
  module Adapters
    # *Mordwinische Volksdichtung* — the Mordvin folk poetry of the Finno-
    # Ugrian Society's eight volumes (SUST 77, 81, 84, 91: vols. I–IV,
    # collected by Heikki Paasonen 1889–1912, edited and translated by
    # Paavo Ravila, 1938–1947; SUST 161, 162: vols. V–VI, collected by
    # Ignatij Zorin 1899–1910; SUST 176, 178: vols. VII–VIII, collected by
    # Evsev'ev, Školʹnikov, Šuvalov, Tarajkin and by Učaev, Čigin, Savkin;
    # transcribed by Paasonen, translated by Kaino Heikkilä, edited by
    # Martti Kahla, 1977–1981) — songs, laments and ballads in Paasonen's
    # transcription with the printed German translation, as the text files
    # of the EMERALD-FELT project (github.com/rueter/emerald,
    # emerald/fieldwork-and-early-literary-texts/, 8 files, 7.6 MB),
    # scanned and read by OCR with the Society's funding, two Erzya
    # volumes' songs proofread.
    #
    # == Licence (read first-hand 2026-12-23)
    #
    # The repository has no LICENSE; the directory README states none. The
    # only licence statement in the asset is on every proofread song's
    # header, verbatim: `status_eng="scientificUse" license="NC"` →
    # class nc for the whole source (the same Society volumes, the same
    # project). Credit: the collectors, Paasonen, Ravila, Heikkilä, Kahla,
    # Suomalais-Ugrilainen Seura; the EMERALD-FELT files by Jack Rueter,
    # proofreading by Jack Rueter (vol. I) and Olga Erina (vol. V).
    #
    # == Delivery grains (the cone, every file)
    #
    # - `<lang>_SUST_<n>.txt`, eight volumes — TAKEN. Each file yields one
    #   document per marked-up song (vol. I: 131 song blocks, vol. V: 24)
    #   and one volume document for the OCR text outside them (the other
    #   six volumes are only that). 163 documents.
    # - README.md — prose; skipped by rule, counted in discovery_skips.
    #
    # Reconciliation: the README lists eight volumes and the directory
    # holds eight files (its list gives vols. VII and VIII as SUST 167
    # and 168; the files and their title pages say 176 and 178, which
    # this adapter follows). Vol. I prints 129 numbered songs; its file
    # marks up 131 blocks numbered to 132, the last of which upstream
    # never closes and which runs to the end of the file, the back matter
    # included.
    #
    # == What a document is
    #
    # - A proofread song (27 in vol. I, all 24 in vol. V): one passage per
    #   verse record — the text is Paasonen's transcription (text_orig);
    #   the editors' Cyrillic (text, vol. I) and the German (text_deu)
    #   ride as annotations under upstream's keys, with pgno and sent_id.
    #   text_nature corrected-ocr.
    # - A song not yet proofread, and every volume document: one passage
    #   per language run of an OCR segment (segments bounded by blank
    #   lines and printed page numbers; the page number as annotation when
    #   a dashed one opened it): German lines (the translation, prefaces;
    #   see language_runs) are tagged de, the rest the volume's language.
    #   text_nature machine-ocr.
    #
    # Song metadata is upstream's header verbatim (singer, locale,
    # collector, title, genre, page range, text number) with place = the
    # locale (author_geo / locale) and datefrom/dateto as given (vol. I,
    # YYYYMMDD; vol. V's recording_time read to its year when it names
    # exactly one and no query mark).
    class MordvinFolkPoetry < Nabu::Adapter
      REPO_URL = "https://github.com/rueter/emerald"
      DIR = "emerald/fieldwork-and-early-literary-texts"
      SPARSE_PATHS = [DIR].freeze
      FILE = /\A(erz|mdf|erz-mdf)_SUST_(\d+)\.txt\z/

      # The file name's language mark → language. Vol. VIII holds Erzya
      # and Moksha songs side by side and no per-song mark: the Mordvin
      # family node, declared coarse.
      LANGUAGES = { "erz" => "myv", "mdf" => "mdf", "erz-mdf" => "urj-mdv" }.freeze

      # Volume number, year and collectors by SUST number (title pages).
      VOLUMES = {
        "77" => ["I", 1938, "Heikki Paasonen"], "81" => ["II", 1939, "Heikki Paasonen"],
        "84" => ["III", 1941, "Heikki Paasonen"], "91" => ["IV", 1947, "Heikki Paasonen"],
        "161" => ["V", 1977, "Ignatij Zorin"], "162" => ["VI", 1977, "Ignatij Zorin"],
        "176" => ["VII", 1980, "Makarij Evsev'ev, Ivan Školʹnikov, Andrej Šuvalov, Mihail Tarajkin"],
        "178" => ["VIII", 1981, "Roman Učaev, Sergej Čigin, Vladimir Savkin"]
      }.freeze

      GERMAN = %w[der die das und ist nicht ich mit von zu den dem ein eine auf sich wie aus bei nach
                  sie er du wir ihr des im zum seiner seine sein einen einem es als auch aber wenn dass
                  noch nur war hat für über mein meine meinen dein deine wird werden haben am zur vom
                  um ihm ihn ihre ihren ihrer mich mir dich dir uns oder dann sind bin wurde].to_set.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "mordvin-folk-poetry",
        name: "Mordwinische Volksdichtung I–VIII (EMERALD-FELT)",
        license: "No licence file; every proofread song's header states, verbatim: " \
                 "status_eng=\"scientificUse\" license=\"NC\" → non-commercial. Credit: the " \
                 "collectors (Heikki Paasonen; Ignatij Zorin; Evsev'ev, Školʹnikov, Šuvalov, Tarajkin; " \
                 "Učaev, Čigin, Savkin), Paavo Ravila, Kaino Heikkilä, Martti Kahla, " \
                 "Suomalais-Ugrilainen Seura 1938–1981; the EMERALD-FELT text by Jack Rueter",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "sust-felt-txt"
      )

      def self.manifest
        MANIFEST
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        volume_files(workdir).each do |path, lang, sust|
          base = "urn:nabu:#{manifest.id}:sust#{sust}"
          meta = { "file" => File.basename(path), "language" => lang, "sust" => sust }
          yield Nabu::DocumentRef.new(source_id: manifest.id, id: base, path: path, metadata: meta)
          song_keys(path).each_with_index do |key, index|
            yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{base}.t#{key}", path: path,
                                        metadata: meta.merge("song" => index))
          end
        end
      end

      def discovery_skips(workdir)
        dir = File.join(workdir, DIR)
        names = Dir.exist?(dir) ? Dir.children(dir).select { |name| File.file?(File.join(dir, name)) } : []
        notes = []
        unrecognized = 0
        names.sort.each do |name|
          next if FILE.match?(name)

          if name == "README.md"
            notes << "#{DIR}/README.md: skipped by rule (the directory's prose)"
          else
            unrecognized += 1
            notes << "#{DIR}/#{name}: unrecognized"
          end
        end
        DiscoverySkips.new(skipped_by_rule: notes.size - unrecognized, unrecognized: unrecognized, notes: notes)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        parser = MordvinFolkPoetryParser.new(document_ref.path)
        if meta.key?("song")
          parse_song(document_ref, parser.songs.fetch(meta["song"]))
        else
          parse_volume(document_ref, parser.segments)
        end
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      private

      def volume_files(workdir)
        Dir.glob(File.join(workdir, DIR, "*_SUST_*.txt")).filter_map do |path|
          match = FILE.match(File.basename(path)) or next
          [File.expand_path(path), LANGUAGES.fetch(match[1]), match[2]]
        end
      end

      # Each song's key: its text_number, else its ordinal (1-based).
      def song_keys(path)
        MordvinFolkPoetryParser.new(path).songs.each_with_index.map do |song, index|
          number = song.attributes["text_number"].to_s
          number.match?(/\A\d+\z/) ? number : "x#{index + 1}"
        end
      end

      def volume_metadata(meta)
        volume, year, collectors = VOLUMES.fetch(meta["sust"], [nil, nil, nil])
        { "sust" => meta["sust"], "volume" => volume, "publication_year" => year,
          "collectors" => collectors, "file" => meta["file"] }.compact
      end

      def parse_volume(ref, segments)
        lang = ref.metadata["language"]
        volume = volume_metadata(ref.metadata)
        document = Nabu::Document.new(
          urn: ref.id, language: lang, canonical_path: ref.path,
          title: "Mordwinische Volksdichtung #{volume['volume']} (SUST #{volume['sust']})",
          metadata: volume.merge("text_nature" => "machine-ocr")
        )
        add_segments(document, ref.id, segments, lang)
        raise ParseError, "#{ref.path}: no OCR text outside the songs" if document.empty?

        document
      end

      def parse_song(ref, song)
        attrs = song.attributes
        lang = song_language(attrs, ref.metadata["language"])
        document = Nabu::Document.new(
          urn: ref.id, language: lang, canonical_path: ref.path, title: song_title(attrs, ref.id),
          metadata: song_metadata(attrs, ref.metadata, song.proofread?)
        )
        if song.proofread?
          add_records(document, ref.id, song.records, lang)
        else
          add_segments(document, ref.id, song.segments, lang)
        end
        raise ParseError, "#{ref.id}: the song block holds no text" if document.empty?

        document
      end

      def song_language(attrs, fallback)
        code = attrs["iso_lang"] || attrs["xml:lang"]
        LANGUAGES.value?(code) ? code : fallback
      end

      def song_title(attrs, urn)
        title = %w[title_deu id_deu title_myv id_myv].filter_map { |key| stated(attrs[key]) }.first
        title || "Mordwinische Volksdichtung, #{urn.split(':').last}"
      end

      def song_metadata(attrs, meta, proofread)
        place = [attrs["author_geo"], attrs["locale"]].filter_map { |value| stated(value) }.first
        dates = attrs.key?("datefrom") ? {} : recording_dates(attrs["recording_time"])
        volume_metadata(meta).merge(attrs).merge(dates).merge(
          "place" => place, "text_nature" => proofread ? "corrected-ocr" : "machine-ocr"
        ).compact
      end

      # An attribute's value unless it is empty or one of vol. V's
      # placeholders ("Q", "??": not known).
      def stated(value)
        text = value.to_s.strip
        text.match?(/\A[?Q\s]*\z/) ? nil : text
      end

      # Vol. V's recording_time ("März 1899", "14/2 1899") → the year as
      # a datefrom/dateto pair when it names exactly one year and no "?".
      def recording_dates(value)
        text = value.to_s
        years = text.scan(/\b1[89]\d\d\b/).uniq
        return {} if years.size != 1 || text.include?("?")

        { "datefrom" => "#{years.first}0101", "dateto" => "#{years.first}1231", "date" => text }
      end

      def add_records(document, urn, records, lang)
        records.each do |record|
          fields = record.fields
          text = fields["text_orig"].to_s
          next if text.empty?

          annotations = fields.except("text_orig").reject { |_, value| value.to_s.empty? }
          document << Nabu::Passage.new(
            urn: "#{urn}:#{document.size + 1}", language: lang, sequence: document.size + 1,
            text: Nabu::Normalize.nfc(text), annotations: annotations.transform_values { |v| Nabu::Normalize.nfc(v) }
          )
        end
      end

      # One passage per language run of a segment: the OCR runs the Mordvin
      # text and its German translation together on one page.
      def add_segments(document, urn, segments, lang)
        segments.each do |segment|
          language_runs(segment.text, lang).each do |language, text|
            document << Nabu::Passage.new(
              urn: "#{urn}:#{document.size + 1}", language: language, sequence: document.size + 1,
              text: Nabu::Normalize.nfc(text), annotations: { "page" => segment.page }.compact
            )
          end
        end
      end

      # [language, text] runs of consecutive lines. A line is German when
      # one of its words is a German function word (der, und, nicht … —
      # none of them a Mordvin word in Paasonen's transcription) or a
      # capitalized word stands inside it (German nouns; the transcription
      # writes Mordvin in lower case), Mordvin when it has four words or
      # more and neither; a shorter line (a wrapped tail, a footnote mark)
      # joins the run it stands in. Finnish footnotes fall to the volume's
      # language — declared coarse.
      def language_runs(text, lang)
        runs = []
        text.each_line(chomp: true) do |line|
          language = line_language(line, lang)
          if runs.empty? || (language && language != runs.last[0])
            runs << [language, [line]]
          else
            runs.last[1] << line
          end
        end
        runs.map { |language, lines| [language || lang, lines.join("\n").strip] }
            .reject { |_, body| body.empty? }
      end

      def line_language(line, lang)
        words = line.scan(/\p{L}+/)
        return "de" if words.any? { |word| GERMAN.include?(word.downcase) }
        return "de" if words.drop(1).any? { |word| word.match?(/\A[A-ZÄÖÜ][a-zäöüß]{2,}\z/) }

        words.size >= 4 ? lang : nil
      end

      # Seam for tests (the house local-git pattern).
      def repo_url
        REPO_URL
      end
    end
  end
end
