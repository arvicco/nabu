# frozen_string_literal: true

require "csv"
require "stringio"

require_relative "../normalize"
require_relative "conllu_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # The Old English Dependency Treebank (OEDT) of the Nerthus Project,
    # Universidad de La Rioja (Javier Martín Arista, Dario Metola et al.),
    # as published on Hugging Face: Nerthus-Project/UD_Old_English-OEDT.
    # "This is a 55,000 word UD treebank of Old English … The treebank
    # comprises a UD-adapted version of ParCor (30k) and the revised dataset
    # of Domínguez Barragán, S. 2024. Universal Dependencies of Old English
    # … (25K)" (the dataset card). The library's first dependency treebank
    # of Old English (the YCOE is held in its own phrase-structure
    # formalism) and its first Old English lemma layer.
    #
    # == Why this source and not the ud pack
    #
    # The same treebank has a repository in the UD organisation,
    # UD_Old_English-OEDT — but its default branch is empty and only its
    # dev branch carries data: the 25,000-word revised set alone (its
    # README: "Data available since: UD v2.15", "Lemmas: manual native").
    # The Hugging Face set is that set expanded to 55,000 words with the
    # UD-adapted ParCor; it is taken here, whole, as its own source.
    #
    # == Upstream (read first-hand at REVISION, 2026-12-25)
    #
    # ang_oedt-ud-{train,dev,test}.csv — ACCEPTED: CoNLL-U exported through
    # a spreadsheet, ";"-separated, ten cells per row: comment rows
    # ("# sent_id = …", "# text = …", "# text_en = …", quoted when the
    # value holds a ";"), token rows (ID FORM LEMMA UPOS XPOS FEATS HEAD
    # DEPREL DEPS MISC), an all-empty row closing each sentence. 2,807
    # sentences / 54,448 tokens (train 1,179 / 22,147 · dev 699 / 14,042 ·
    # test 929 / 18,259), every sentence with its English (text_en). The
    # split is random; the TEXT is the document: sentences regroup by the
    # sent_id's text code — OROS, MARK, ÆHOM1, ASCA, ASCE, BERU (the
    # Benedictine Rule), BOET (Boethius), MART (the Martyrology) and the
    # laws (LAWSABT, LAWSAF, LAWSAGU, LAWSEGU, LAWSHL, LAWSIATR, LAWSIEW,
    # LAWSIIEW, LAWSWI → one document, the codes listed in text_codes) —
    # in citation order. Folds, all counted or noted: a trailing "." on
    # sent_ids (upstream writes both "MARK.001.001.001." and
    # "ASCA.YEAR0721.001.001") is dropped; one sent_id carries the prefix
    # twice ("# sent_id = # sent_id = BERU.002.009.004") and is read
    # through; a sentence repeated with identical text is dropped and
    # counted (repeated_sentences); a sent_id reused for a different
    # sentence takes the occurrence suffix "#2".
    #
    # ang_oedt-ud-{train,dev,test}.txt — REJECTED by rule: the same
    # sentences as plain text, one per line, no annotation.
    #
    # == Lemmas (gold)
    #
    # The UD repository's machine-readable metadata states "Lemmas: manual
    # native", and the card: "The treebank is a revised and expanded
    # version of the manual annotation" — gold (no lemma_tier). The LEMMA
    # cell is the Nerthus headword with, often, a gloss and a part-of-speech
    # tag: "tō ‘to, into’ (PREP)", "and 'and' (CONJ)", "timbran(ge)". The
    # token's lemma is the headword (Oedt.headword: the gloss, the tag and
    # the "(ge)" prefix mark dropped); the cell verbatim rides in MISC as
    # LemmaRaw= whenever it differs.
    #
    # == License
    #
    # The dataset card: "License: CC BY-SA 4.0" (front matter
    # "license: cc-by-sa-4.0"); the UD repository's LICENSE.txt: "The
    # treebank is licensed under the Creative Commons License
    # Attribution-ShareAlike 4.0 International." → attribution.
    class Oedt < Nabu::Adapter
      REPO_URL = "https://huggingface.co/datasets/Nerthus-Project/UD_Old_English-OEDT"
      REVISION = "f7009986fcc648502acba49955c621546edb1db8" # main @ 2026-03-20
      URN_PREFIX = "urn:nabu:oedt:"
      LANGUAGE = "ang"
      LABEL = "oedt"
      SPLITS = %w[train dev test].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "oedt",
        name: "Old English Dependency Treebank (OEDT) — Nerthus Project, Universidad de La Rioja",
        license: "CC BY-SA 4.0 (the dataset card: \"License: CC BY-SA 4.0\"; the UD repository's " \
                 "LICENSE.txt: \"licensed under the Creative Commons License Attribution-ShareAlike 4.0 " \
                 "International\"). Cite Martín Arista, Javier (ed.), et al. 2023. ParCorOEv3 " \
                 "[www.nerthusproject.com]",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "conllu",
        credit: "Javier Martín Arista (ed.), Sara Domínguez Barragán, Dario Metola and the Nerthus Project, " \
                "Universidad de La Rioja"
      )

      # Text code → title (the codes are ParCorOE's; the titles are the
      # works' usual English names).
      TITLES = {
        "aehom1" => "Ælfric's Catholic Homilies I", "asca" => "Anglo-Saxon Chronicle A",
        "asce" => "Anglo-Saxon Chronicle E", "beru" => "Benedictine Rule",
        "boet" => "Boethius, Consolation of Philosophy", "laws" => "Laws",
        "mark" => "Gospel of Mark", "mart" => "Old English Martyrology", "oros" => "Orosius"
      }.freeze

      # The held documents of the same works (ycoe: the parsed corpus;
      # doec: the dictionary corpus), checked against the live catalogue
      # 2026-12-25. The treebank's sentences are excerpts of these.
      TWINS = {
        "aehom1" => %w[urn:nabu:ycoe:cocathom1.o3],
        "asca" => %w[urn:nabu:ycoe:cochronA.o23 urn:nabu:doec:B17.1],
        "asce" => %w[urn:nabu:ycoe:cochronE.o34],
        "beru" => %w[urn:nabu:ycoe:cobenrul.o3],
        "boet" => %w[urn:nabu:ycoe:coboeth.o2],
        "laws" => %w[urn:nabu:ycoe:colawaf.o2 urn:nabu:doec:B14.1 urn:nabu:doec:B14.3.2
                     urn:nabu:doec:B14.5 urn:nabu:doec:B14.6.2],
        "mark" => %w[urn:nabu:ycoe:cowsgosp.o3],
        "mart" => %w[urn:nabu:ycoe:comart1 urn:nabu:ycoe:comart2 urn:nabu:ycoe:comart3.o23],
        "oros" => %w[urn:nabu:ycoe:coorosiu.o2]
      }.freeze

      SENT_ID = /\A(?:#\s*sent_id\s*=\s*)+/
      GLOSS = /[[:space:]]*[·[:space:]]?[‘'’].*\z/m
      POS_TAG = /[[:space:]]*\([A-Z]+\)[[:space:]]*\z/
      GE_MARK = /\(ge\)\z/i
      # Upstream's own "lemma missing" mark (Spanish), read as no lemma.
      NO_LEMMA = ["FALTA LEMA"].freeze
      # A quote character as FORM and LEMMA, as the export wrote it, and
      # the stand-in it is read through.
      QUOTE_PAIR = /\A(\d+);"\t";/
      QUOTE_MARK = "\u0001"

      # One sentence: its normalized id, comment lines and token rows, split.
      Sentence = Data.define(:id, :text, :comments, :tokens, :split, :malformed)

      def self.manifest
        MANIFEST
      end

      # The Nerthus LEMMA cell's headword: the gloss ('…' or ‘…’, with a
      # "·" or space before it), a trailing "(POS)" tag and the "(ge)"
      # prefix mark dropped, whitespace trimmed; an empty cell is "_".
      def self.headword(raw)
        cell = raw.to_s.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "")
        return "_" if cell.empty? || NO_LEMMA.include?(cell)

        head = cell.sub(POS_TAG, "").sub(GLOSS, "").sub(POS_TAG, "").gsub(/\A[[:space:]]+|[[:space:]]+\z/, "")
        head = head.sub(GE_MARK, "").gsub(/[[:space:]]+\z/, "")
        head.empty? ? cell : head
      end

      # The document slug of a sent_id's text code (every LAWS* code is one
      # document; Æ → ae).
      def self.text_slug(code)
        code.start_with?("LAWS") ? "laws" : code.downcase.gsub("æ", "ae")
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        by_text = sentences(workdir).group_by { |sentence| self.class.text_slug(code(sentence.id)) }
        by_text.keys.sort.each do |slug|
          split = by_text[slug].first.split
          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{slug}",
                                      path: File.expand_path(split_path(workdir, split, "csv")),
                                      metadata: { "text" => slug, "workdir" => File.expand_path(workdir) })
        end
      end

      def discovery_skips(workdir)
        plain = SPLITS.count { |split| File.file?(split_path(workdir, split, "txt")) }
        DiscoverySkips.new(skipped_by_rule: plain,
                           notes: ["#{plain} plain-text split file(s): the same sentences without annotation"])
      end

      def parse(document_ref)
        slug = document_ref.metadata.fetch("text")
        chosen = sentences(document_ref.metadata.fetch("workdir"))
                 .select { |sentence| self.class.text_slug(code(sentence.id)) == slug }
        readable = chosen.reject(&:malformed)
        kept, repeated = deduplicate(readable.sort_by { |sentence| citation_key(sentence.id) })
        ConlluParser.new.parse(
          StringIO.new(conllu(kept)), urn: document_ref.id, language: LANGUAGE,
                                      title: TITLES.fetch(slug, slug.upcase), canonical_path: document_ref.path,
                                      metadata: metadata(slug, chosen, repeated), sentence_comments: true
        )
      end

      def fetch(workdir, progress: nil, force: false)
        report = git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
        pin = report.sha == REVISION ? "at the census revision" : "upstream moved past #{REVISION[0, 8]}"
        report.with(notes: [report.notes, pin].compact.join("; "))
      end

      private

      def repo_url
        REPO_URL
      end

      def split_path(workdir, split, ext) = File.join(workdir, "ang_oedt-ud-#{split}.#{ext}")

      def code(id) = id[/\A[^.]+/]

      def metadata(slug, chosen, repeated)
        {
          "work" => slug,
          "text_code" => slug == "laws" ? nil : code(chosen.first.id),
          "text_codes" => slug == "laws" ? chosen.map { |sentence| code(sentence.id) }.uniq.sort : nil,
          "twins" => TWINS[slug],
          "splits" => chosen.map(&:split).tally.sort_by { |split, _| SPLITS.index(split) }.to_h,
          "repeated_sentences" => repeated.zero? ? nil : repeated,
          "malformed_sentences" => chosen.select(&:malformed).map(&:id).then { |ids| ids.empty? ? nil : ids }
        }.compact
      end

      # [kept sentences, identical repeats dropped]; a reused id for a
      # different sentence gets "#<n>".
      def deduplicate(sorted)
        seen = Hash.new { |hash, key| hash[key] = [] }
        repeated = 0
        kept = sorted.filter_map do |sentence|
          texts = seen[sentence.id]
          if texts.include?(sentence.text)
            repeated += 1
            next
          end
          texts << sentence.text
          texts.size > 1 ? sentence.with(id: "#{sentence.id}##{texts.size}") : sentence
        end
        [kept, repeated]
      end

      # Natural order of "OROS.001.029.001" / "ASCA.YEAR0721.001.002".
      def citation_key(id)
        id.split(".").map { |part| part.match?(/\A\d+\z/) ? [0, Integer(part, 10), ""] : [1, 0, part] }
      end

      def conllu(sentences)
        sentences.map do |sentence|
          lines = ["# sent_id = #{sentence.id}"] + sentence.comments
          lines += sentence.tokens.map { |cells| token_line(cells) }
          "#{lines.join("\n")}\n"
        end.join("\n")
      end

      def token_line(cells)
        cells = cells.map { |cell| cell.to_s.strip.empty? ? "_" : Nabu::Normalize.nfc(cell.to_s) }
        raw = cells[2]
        head = self.class.headword(raw)
        if head != raw && raw != "_"
          misc = cells[9] == "_" ? [] : [cells[9]]
          cells[9] = (misc + ["LemmaRaw=#{raw.strip.tr('|', '¦')}"]).join("|")
        end
        cells[2] = head
        cells.map { |cell| cell.tr("\t", " ") }.join("\t")
      end

      # Every sentence of the three split files, in file order (cached per
      # workdir for one adapter instance: discover and nine parses read the
      # same 5 MB once).
      def sentences(workdir)
        @sentences ||= {}
        @sentences[File.expand_path(workdir)] ||= SPLITS.flat_map do |split|
          path = split_path(workdir, split, "csv")
          File.file?(path) ? read_split(path, split) : []
        end
      end

      # Line by line (the class note): a comment row, an empty closing row,
      # or a token row — ";"-separated (spreadsheet-quoted), or one of the
      # stretches pasted with TABS. A quote character as FORM and LEMMA was
      # exported as `"<TAB>"`; that cell pair is read back as two quotes. A
      # token row neither shape can read makes its sentence MALFORMED: the
      # sentence is left out and named in the document's metadata.
      def read_split(path, split)
        found = []
        current = nil
        SourceRead.utf8_file(path, label: LABEL).delete_prefix("﻿").each_line do |raw|
          line = raw.chomp.sub(QUOTE_PAIR) { "#{Regexp.last_match(1)};#{QUOTE_MARK};#{QUOTE_MARK};" }
          next if line.delete(";").strip.empty?

          if line.match?(/\A"?#/)
            comment = comment_row(path, line)
            if comment.match?(SENT_ID)
              found << current if current
              current = { id: comment.sub(SENT_ID, "").strip.chomp("."), comments: [], tokens: [], malformed: false }
            else
              raise ParseError, "#{path}: a comment before any sent_id: #{comment[0, 60].inspect}" unless current

              current[:comments] << comment
            end
          else
            raise ParseError, "#{path}: a token row before any sent_id: #{line[0, 60].inspect}" unless current

            cells = token_cells(line)
            cells ? current[:tokens] << cells : current[:malformed] = true
          end
        end
        found << current if current
        found.map { |sentence| build_sentence(sentence, split) }
      end

      def comment_row(path, line)
        CSV.parse_line(line, col_sep: ";", liberal_parsing: true).map(&:to_s).reject(&:empty?).join(";")
      rescue CSV::MalformedCSVError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      # The ten cells of a token row, or nil when the row reads as neither shape.
      def token_cells(line)
        cells = if line.include?("\t")
                  first, *rest = line.split("\t", -1)
                  id, form = first.split(";", 2)
                  [id, *([form] if form), *rest]
                else
                  CSV.parse_line(line, col_sep: ";", liberal_parsing: true)
                end
        cells = cells.map { |cell| cell.to_s.tr(QUOTE_MARK, '"') }
        cells.pop while cells.size > 10 && cells.last.strip.empty?
        cells.size == 10 && cells.first.match?(/\A\d+\z/) ? cells : nil
      rescue CSV::MalformedCSVError
        nil
      end

      def build_sentence(raw, split)
        text = raw[:comments].find { |line| line.start_with?("# text =") }.to_s.delete_prefix("# text =").strip
        Sentence.new(id: raw[:id], text: Nabu::Normalize.nfc(text), comments: raw[:comments],
                     tokens: raw[:tokens], split: split, malformed: raw[:malformed])
      end
    end
  end
end
