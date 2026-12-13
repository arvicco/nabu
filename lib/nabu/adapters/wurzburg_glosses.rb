# frozen_string_literal: true

require "digest"
require "json"

module Nabu
  module Adapters
    # The Würzburg glosses — the Old Irish (and Latin) glosses on the Pauline
    # epistles in Würzburg, Universitätsbibliothek, M.p.th.f.12, the largest
    # body of Old Irish gloss text, in Adrian Doyle's digital text of
    # Thesaurus Palaeohibernicus I (Stokes & Strachan, 1901), made in 2018
    # "with the kind permission of the Dublin Institute for Advanced Studies"
    # and deposited on Zenodo (doi 10.5281/zenodo.5508250, v1.0,
    # 2021-09-14, CC BY 4.0).
    #
    # == Canonical artifact
    #
    # ONE JSON file, Wb_Content_1_0.json (2,761,872 B): an array of 14
    # epistles → folios ("f. 1a" — folio + column) → glosses, each gloss
    # carrying the Thesaurus page, the gloss number, the biblical reference
    # and Latin verse it sits on, the Latin lemma (and its character offset in
    # the verse), the scribal hand, the gloss in three forms (plain, plain
    # with footnote markers, fully tagged), the Thesaurus footnotes and the
    # Thesaurus English translation. FileFetch of the Zenodo file URL,
    # sha256-PINNED (the deposit is versioned and immutable; a new version is
    # a re-pin decision). Upstream serves one grain only — the whole JSON —
    # and the adapter takes every gloss in it.
    #
    # == Grain and citation
    #
    # Document = manuscript column (133 columns, "f. 1a" … "f. 34a"),
    # urn:nabu:wurzburg-glosses:<folio><column>; passage = one gloss, urn
    # <document>:<gloss number> — so the conventional citation "Wb. 5a12"
    # is urn:nabu:wurzburg-glosses:5a:12, and annotation "citation" carries
    # it verbatim ("Wb. 5a12"). Inserted glosses keep the edition's letter
    # ("8a"), a joint number its comma ("10, 11" → urn suffix "10,11").
    # Nine columns straddle two epistles: the document names both, each
    # gloss its own.
    #
    # One upstream filing quirk, ruled generically: f. 2b opens with two
    # glosses numbered 22 and 23 (on Rom. III. 14) before restarting at 1,
    # and later has its own 22 and 23. The leading run continues f. 2a's
    # numbering (2a ends at 21, on Rom. III. 12), so a column whose numbers
    # drop is read as a leading run that continues the previous column —
    # cited there ("Wb. 2a22"), the upstream folio kept in "folio" and the
    # reason in "citation_basis" — but only when the run's first number is
    # exactly the previous column's last + 1; otherwise a duplicate keeps
    # upstream's column and takes the house b<n> suffix. This is the only
    # drop in the file (census 2026-12-13).
    #
    # == Text and layers (the St Gall Priscian model on the same desk)
    #
    # Passage text = the gloss in upstream's plain form (format 1: no
    # footnote markers; the <em> that italicises Latin unwrapped; the
    # editors' bracketed remarks "[in marg.]" and restorations "(as)" kept
    # as printed). Beside it, annotations: "latin_text" (the glossed Latin
    # verse — a searchable Latin layer, AnnotationKeys), "latin_lemma" and
    # "lemma_position", "bible_ref", "translation" (the Thesaurus English —
    # a TranslationKeys layer; upstream's "No translation available." is an
    # absence and mints nothing), "footnotes" (verbatim), "hand", the
    # Thesaurus "thesaurus_page", "latin_spans" (the [GLat] code-switch
    # spans of the tagged form) and "tagged" (the fully tagged form,
    # verbatim — contractions, supplied text, restorations and comments
    # stay recoverable). The dataset carries NO token-level analysis (no
    # lemma or part of speech) — nothing to mint as tokens.
    #
    # == Language
    #
    # sga, except a gloss whose tagged form holds no letters outside its
    # [GLat] Latin spans and its .i./rl./ɫ. connectives and editorial
    # comments: that gloss is wholly Latin → lat. Document language = the
    # majority of its glosses.
    #
    # == Dating, places, hands
    #
    # One envelope on every column, upstream's own statement ("dated to about
    # the 8th century") → 700–800. The hand rides each gloss ("Hand One
    # (Prima Manus)", "Hand Two" — the main glossator, "Hand Three", and the
    # joint "Hand One (Prima Manus) and Hand Two"); upstream gives the hands
    # no dates, so the relative chronology is not converted into per-gloss
    # years. The dataset names no place: Würzburg is the holding library
    # ("repository", never a place claim) and the origin is carried hedged,
    # "Ireland (?)" — the standard attribution of an Irish-written codex,
    # not upstream's statement.
    #
    # == Other editions held
    #
    # corph holds the Würzburg MATTHEW minor glosses (a different text);
    # ud holds Doyle's own treebank of a slice of these glosses (the DipWBG
    # test split). This is the first full edition of the Pauline glosses —
    # a second edition beside that slice, not a duplicate; no cross-links
    # are minted.
    #
    # == Counts (dry parse of the full file, 2026-12-13)
    #
    # 133 documents / 3,648 passages (sga 3,511 · lat 137); hands: Hand Two
    # 3,472, Hand Three 94, Prima Manus 74, joint 8; 281 glosses without a
    # translation. Upstream advertises no gloss total; the 14 epistles'
    # folio lists sum to the same 3,648.
    class WurzburgGlosses < Nabu::Adapter
      RECORD_URL = "https://zenodo.org/records/5508250"
      FILE_URL = "https://zenodo.org/api/records/5508250/files/Wb_Content_1_0.json/content"
      FILENAME = "Wb_Content_1_0.json"
      # sha256 of the full v1.0 artifact (2,761,872 B; Zenodo md5
      # 6d70378601c0267c4e2fe347df27c7c0 verified), fetched 2026-12-13.
      FILE_SHA256 = "1894d4bc6d0492284e0a41384228660eb425fd6372bf165f422ca0bf1b77f32b"
      URN_PREFIX = "urn:nabu:wurzburg-glosses:"

      IRISH = "sga"
      LATIN = "lat"
      SCRIPT = "Latn"

      MANUSCRIPT = "Würzburg, Universitätsbibliothek, M.p.th.f.12"
      REPOSITORY = "Würzburg, Universitätsbibliothek"
      ORIG_PLACE = "Ireland (?)"
      EDITION = "Adrian Doyle, Würzburg Old Irish Glosses, v1.0 (2021), Zenodo doi 10.5281/zenodo.5508250 — " \
                "the text of Thesaurus Palaeohibernicus I (1901)"
      DATE = {
        "not_before" => 700, "not_after" => 800,
        "raw" => "about the 8th century (upstream: \"the Würzburg Glosses on the Pauline Epistles, dated to " \
                 "about the 8th century\")"
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "wurzburg-glosses",
        name: "Würzburg Old Irish Glosses on the Pauline Epistles (Doyle, Zenodo 5508250)",
        license: "CC BY 4.0 (Zenodo record 5508250 license field cc-by-4.0). Credit: Adrian Doyle, " \
                 "Würzburg Old Irish Glosses (2021), doi:10.5281/zenodo.5508250 — digital text of " \
                 "Thesaurus Palaeohibernicus I (Stokes & Strachan, 1901), created \"with the kind " \
                 "permission of the Dublin Institute for Advanced Studies\".",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "wurzburg-json"
      )

      # Upstream's "no translation" and "no verse" placeholders — absences.
      NO_TRANSLATION = "No translation available."
      NO_VERSE = /No Chapter or Verse Information Available/
      # The tagged form's non-Irish material: Latin spans, the connectives
      # (.i. / rl. / ɫ.), editorial comments, footnote markers.
      NON_IRISH_SPANS = %r{\[(GLat|ie|etc|vel|Com)\].*?\[/\1\]}m
      FOOTNOTE_MARK = /\[[a-k]\]/

      def self.manifest = MANIFEST

      # The probe HEADs the file URL (Last-Modified drift vs the
      # .file-fetch.json pin); the sha256 pin is the real drift guard.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: FILE_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +file_sha256+ exists for the WebMock'd fetch tests.
      def initialize(file_sha256: FILE_SHA256)
        super()
        @file_sha256 = file_sha256
        @corpus = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        corpus_for(File.expand_path(path)).each_key do |column|
          yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{column}",
                                      path: File.expand_path(path), metadata: { "column" => column })
        end
      end

      def parse(document_ref)
        column = document_ref.id.delete_prefix(URN_PREFIX)
        glosses = corpus_for(document_ref.path)[column] or
          raise Nabu::ParseError, "#{document_ref.path}: no glosses in column #{column}"

        build_document(column, glosses, urn: document_ref.id, path: document_ref.path)
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::FileFetch.new(url: FILE_URL, dir: workdir, filename: FILENAME,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "wurzburg-glosses fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pin!(fetch)
        return if fetch.sha == @file_sha256

        raise Nabu::FetchError,
              "wurzburg-glosses: #{FILENAME} drifted — fetched sha256 #{fetch.sha} != pinned #{@file_sha256}; " \
              "the deposit is frozen at v1.0 (Zenodo 5508250) — review upstream and re-pin (owner decision)"
      end

      # -- corpus: column => [Gloss], in manuscript order ------------------------

      Gloss = Data.define(:epistle, :folio, :number, :row, :basis)
      private_constant :Gloss

      def corpus_for(path)
        @corpus[path] ||= load_corpus(path)
      end

      def load_corpus(path)
        columns = {}
        previous = nil
        JSON.parse(SourceRead.utf8_file(path, label: "wurzburg-glosses")).each do |epistle|
          epistle.fetch("folios").each do |folio|
            label = folio.fetch("folio")
            column = column_of(label)
            rows = folio.fetch("glosses")
            run = leading_run(rows)
            run = 0 unless previous && continues?(columns[previous], rows.first)
            rows.each_with_index do |row, index|
              number = row.fetch("glossNo").to_s.strip
              gloss = Gloss.new(epistle: epistle.fetch("epistle"), folio: label, number: number, row: row, basis: nil)
              target = column
              if index < run
                target = previous
                gloss = gloss.with(basis: "numbered #{number} at the head of #{label} before its numbering " \
                                          "restarts at 1; continues f. #{previous}'s run")
              end
              (columns[target] ||= []) << gloss
            end
            previous = column unless columns[column].nil?
          end
        end
        columns
      end

      # "f. 12b" → "12b".
      def column_of(label)
        label.delete_prefix("f.").strip.tap do |column|
          raise Nabu::ParseError, "unreadable folio label #{label.inspect}" unless column.match?(/\A\d+[a-d]\z/)
        end
      end

      # The number of glosses before the column's numbering drops (0 when
      # it never drops).
      def leading_run(rows)
        numbers = rows.map { |row| row.fetch("glossNo").to_i }
        drop = numbers.each_cons(2).find_index { |a, b| b < a }
        drop ? drop + 1 : 0
      end

      def continues?(previous_glosses, first_row)
        return false if previous_glosses.nil? || previous_glosses.empty?

        first_row.fetch("glossNo").to_i == previous_glosses.last.number.to_i + 1
      end

      # -- documents -----------------------------------------------------------

      def build_document(column, glosses, urn:, path:)
        seen = Hash.new(0)
        passages = glosses.map do |gloss|
          suffix = gloss.number.gsub(/\s*,\s*/, ",")
          seen[suffix] += 1
          suffix = "#{suffix}b#{seen[suffix]}" if seen[suffix] > 1
          passage_for(gloss, column: column, urn: "#{urn}:#{suffix}")
        end
        document = Document.new(urn: urn, language: majority(passages), title: "Würzburg glosses, f. #{column}",
                                canonical_path: path, metadata: document_metadata(column, glosses))
        passages.each_with_index do |unit, sequence|
          document << Passage.new(urn: unit[:urn], language: unit[:language], text: unit[:text],
                                  annotations: unit[:annotations], sequence: sequence)
        end
        document
      end

      def majority(passages)
        passages.map { |unit| unit[:language] }.tally.max_by { |_code, count| count }.first
      end

      def document_metadata(column, glosses)
        {
          "folio" => "f. #{column}", "epistles" => glosses.map(&:epistle).uniq,
          "thesaurus_pages" => glosses.map { |gloss| gloss.row["tphPage"].to_s }.uniq,
          "manuscript" => MANUSCRIPT, "repository" => REPOSITORY, "orig_place" => ORIG_PLACE,
          "date" => DATE.dup, "script" => SCRIPT, "edition" => EDITION
        }
      end

      # -- one gloss -----------------------------------------------------------

      def passage_for(gloss, column:, urn:)
        row = gloss.row
        text = plain(row.fetch("glossText").to_s)
        raise Nabu::ParseError, "gloss #{gloss.folio} #{gloss.number}: empty text" if text.empty?

        tagged = row["glossFullTags"].to_s
        { urn: urn, language: language_of(tagged, text), text: Normalize.nfc(text),
          annotations: deep_nfc(annotations_for(gloss, column, tagged)) }
      end

      def language_of(tagged, text)
        source = tagged.empty? ? text : tagged
        rest = source.gsub(NON_IRISH_SPANS, " ").gsub(FOOTNOTE_MARK, " ").gsub(/\[[^\]]*\]/, "")
        rest.match?(/\p{L}/) ? IRISH : LATIN
      end

      def annotations_for(gloss, column, tagged)
        row = gloss.row
        notes = { "citation" => "Wb. #{column}#{gloss.number}", "folio" => gloss.folio,
                  "gloss_no" => gloss.number, "epistle" => gloss.epistle }
        notes["citation_basis"] = gloss.basis if gloss.basis
        put(notes, "hand", row["glossHand"])
        put(notes, "thesaurus_page", row["tphPage"])
        put(notes, "bible_ref", row["latLine"]) unless row["latLine"].to_s.match?(NO_VERSE)
        put(notes, "latin_lemma", row["lemma"])
        notes["lemma_position"] = Integer(row["lemPos"], 10) if row["lemPos"].to_s.match?(/\A\d+\z/)
        put(notes, "latin_text", plain(row["latin"].to_s))
        translation = plain(row["glossTrans"].to_s)
        put(notes, "translation", translation) unless translation == NO_TRANSLATION
        footnotes = Array(row["footnotes"]).map(&:to_s).reject { |note| note.strip.empty? }
        notes["footnotes"] = footnotes unless footnotes.empty?
        spans = tagged.scan(%r{\[GLat\](.*?)\[/GLat\]}m).flatten.map { |span| span.gsub(/\[[^\]]*\]/, "").strip }
        spans.reject!(&:empty?)
        notes["latin_spans"] = spans unless spans.empty?
        put(notes, "tagged", tagged)
        notes
      end

      def put(notes, key, value)
        value = value.to_s.strip
        notes[key] = value unless value.empty?
      end

      # Upstream's HTML: <sup> footnote markers dropped, every other tag
      # (<em>) unwrapped, whitespace collapsed.
      def plain(html)
        html.gsub(%r{<sup>.*?</sup>}m, "").gsub(%r{</?[a-z]+[^<>]*>}i, "").gsub(/\s+/, " ").strip
      end

      def deep_nfc(value)
        case value
        when String then Normalize.nfc(value)
        when Hash then value.transform_values { |v| deep_nfc(v) }
        when Array then value.map { |v| deep_nfc(v) }
        else value
        end
      end
    end
  end
end
