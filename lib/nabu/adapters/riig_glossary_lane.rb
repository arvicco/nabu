# frozen_string_literal: true

require "nokogiri"
require_relative "../normalize"
require_relative "riig_epidoc_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # riig's declared secondary dictionary lane (Adapter.dictionary_lane,
    # the multi-shelf seam): the Gaulish word forms the RIIG editors
    # discuss in their commentary, with the glosses they give them, as one
    # dictionary shelf — slug "riig-glossary", language xtg. These are the
    # edition's commentary glosses, not a dictionary's entries.
    #
    # == What it reads
    #
    # No fetch of its own: the shelf is read from the records riig already
    # holds (documents/<ID>.xml). The editors' prose (apparatus,
    # commentary, translation notes, the header's descriptions) tags each
    # word it discusses as <mentioned xml:lang="…" ana="…">; the lane
    # collects them. The records stay riig's text documents; the shelf adds
    # entries, never passages or documents, so the text is counted once.
    #
    # == Census (the held records, 428 files, 2026-12-26)
    #
    # 5,470 <mentioned>; the Gaulish ones carry xtg 2,534 · xtg-Grek 813 ·
    # xtg-Latn 87 · xcg 12, and a handful of misspelt tags (xtg-Ital 3,
    # xtg-La 2, xtg-Grk 1, XTG 1). Other tags are the comparanda (la, cel,
    # ine, sga, grc, cy, xce …) and stay out; "cel" is the editors'
    # Proto-Celtic, not Gaulish. 2,370 Gaulish mentions carry an ana
    # (idionym, anthroponymic_element, stem, verb, suffix …, verbatim,
    # misspellings included). No record uses <gloss> or <term>: the
    # editors gloss in the running prose, in guillemets.
    #
    # == Gloss attachment (deliberately strict)
    #
    # A gloss is taken only when the text right after the mention opens a
    # guillemet pair — "ieuru, « a offert, a dédié »", "Cintu- (« premier »"
    # — and the pair closes inside the same paragraph with no second «
    # before it. "ieuru n'est pas « fēcit »" and "(qui est « dēdicāuit »)"
    # are discussion, not glosses, and are not taken. The gloss is kept
    # verbatim (French or Latin, as the editors wrote it).
    #
    # == Entry shape
    #
    # One entry per (language, headword as the editors write it); several
    # inscriptions' mentions of one form merge. An entry needs at least one
    # mention with a part of speech (ana) or an attached gloss; a form only
    # ever quoted bare ("... ieuru... sosin celicnon...") makes none.
    #
    # - entry_id: "<language>:<headword>" (stable while the editors keep
    #   the spelling).
    # - language: xtg or xcg, the code the mention carries without its
    #   script subtag (xtg-Grek → xtg; the script rides "scripts"). The
    #   shelf is filed under xtg; a Cisalpine entry carries its own code
    #   as the "language" annotation, which define's language filter reads.
    # - gloss: the distinct glosses joined with " · "; nil when none.
    # - annotations: pos (the ana values), glosses ([{gloss, inscription,
    #   urn}] in inscription order), inscriptions (the urns of every held
    #   record that mentions the form), scripts, language.
    #
    # == License
    #
    # riig's own: every record's in-file grant, CC BY 4.0 → attribution.
    class RiigGlossaryLane < Nabu::Adapter
      SLUG = "riig-glossary"
      LANGUAGE = "xtg"
      REF_ID = "riig-glossary:#{SLUG}".freeze
      TITLE = "RIIG commentary glosses — the Gaulish word forms the editors of the Recueil informatisé des " \
              "inscriptions gauloises discuss, with the glosses they give (the edition's commentary, " \
              "not a dictionary)"
      LANGUAGE_NAMES = { "xtg" => "Transalpine Gaulish", "xcg" => "Cisalpine Gaulish" }.freeze
      # The Gaulish xml:lang tags, case-blind, script subtag optional.
      GAULISH = /\A(xtg|xcg)(?:-([A-Za-z]+))?\z/i
      SCRIPTS = { "grek" => "Grek", "grk" => "Grek", "latn" => "Latn", "lat" => "Latn", "la" => "Latn",
                  "ital" => "Ital" }.freeze
      # Punctuation allowed between a mention and the « of its gloss.
      GLOSS_OPEN = /\A[[:space:],:]*\(?[[:space:]]*«/
      GLOSS_MAX = 200
      NOTE = "the RIIG edition's commentary gloss, not a dictionary's entry"

      Mention = Data.define(:language, :headword, :script, :pos, :gloss, :inscription, :urn)
      private_constant :Mention

      def self.manifest = Riig::MANIFEST

      def self.content_kind = :dictionary

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        dir = File.join(workdir, Riig::DOCUMENTS_DIRNAME)
        return if Dir.glob(File.join(dir, "*.xml")).empty?

        yield Nabu::DocumentRef.new(source_id: Riig::MANIFEST.id, id: REF_ID, path: File.expand_path(dir),
                                    metadata: { "dictionary" => SLUG })
      end

      def parse(document_ref)
        mentions = Dir.glob(File.join(document_ref.path, "*.xml")).flat_map { |path| record_mentions(path) }
        document = Nabu::DictionaryDocument.new(slug: SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        mentions.group_by { |mention| [mention.language, mention.headword] }
                .sort_by { |(language, headword), _| [language, headword] }
                .each do |(language, headword), group|
          next unless group.any? { |mention| mention.pos || mention.gloss }

          document << build_entry(language, headword, group)
        end
        raise Nabu::ParseError, "#{SLUG}: no glossed or tagged Gaulish mention in #{document_ref.path}" \
          if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{SLUG} #{document_ref.id}: #{e.message}"
      end

      private

      # The Gaulish mentions of one record. A record that is not well-formed
      # yields none here; the text load quarantines it under its own urn.
      def record_mentions(path)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: SLUG), &:strict)
        doc.remove_namespaces!
        inscription = File.basename(path, ".xml")
        urn = "#{RiigEpidocParser::URN_PREFIX}#{inscription.downcase}"
        doc.xpath("//mentioned").filter_map { |node| mention(node, inscription, urn) }
      rescue Nokogiri::XML::SyntaxError, Nabu::ParseError
        []
      end

      def mention(node, inscription, urn)
        match = GAULISH.match(node["lang"].to_s.strip) or return nil
        headword = Normalize.nfc(mention_text(node))
        return nil if headword.empty?

        pos = node["ana"].to_s.strip
        Mention.new(language: match[1].downcase, headword: headword,
                    script: match[2] && SCRIPTS.fetch(match[2].downcase, match[2]),
                    pos: pos.empty? ? nil : pos, gloss: adjacent_gloss(node),
                    inscription: inscription, urn: urn)
      end

      # The mention's text as written: inner mentions and <hi> read through;
      # the pretty-printer's line-break indentation between elements is not
      # text ("Epa<hi>ts</hi>\n   " → "Epats").
      def mention_text(node)
        node.xpath(".//text()").map(&:text)
            .reject { |text| text.strip.empty? && text.include?("\n") }
            .join.then { |text| squeeze(text) }
      end

      # Whitespace collapsed, the editors' no-break spaces inside the
      # guillemets included.
      def squeeze(text) = text.gsub(/[[:space:]]+/, " ").strip

      # The guillemet pair right after the mention (class note), or nil.
      def adjacent_gloss(node)
        following = node.next_sibling
        return nil unless following&.text?

        opened = GLOSS_OPEN.match(following.text) or return nil
        buffer = following.text[opened.end(0)..]
        until (close = buffer.index("»"))
          following = following.next_sibling
          return nil if following.nil? || buffer.include?("«") || buffer.length > GLOSS_MAX

          buffer += following.text
        end
        gloss = buffer[0...close]
        return nil if gloss.include?("«")

        gloss = Normalize.nfc(squeeze(gloss))
        gloss.empty? ? nil : gloss
      end

      def build_entry(language, headword, group)
        glosses = group.select(&:gloss).uniq { |mention| [mention.gloss, mention.urn] }.sort_by(&:urn)
        glosses = glosses.map { |mention| gloss_record(mention) }
        pos = group.filter_map(&:pos).uniq
        scripts = group.filter_map(&:script).uniq.sort
        inscriptions = group.map(&:urn).uniq.sort
        Nabu::DictionaryEntry.new(
          entry_id: "#{language}:#{headword}", key_raw: headword, language: language, headword: headword,
          headword_folded: folded(headword, language),
          gloss: glosses.empty? ? nil : glosses.map { |gloss| gloss["gloss"] }.uniq.join(" · "),
          body: Normalize.nfc(body_lines(headword, language, pos, glosses, inscriptions).join("\n")),
          annotations: {
            "language" => language, "pos" => pos.empty? ? nil : pos,
            "glosses" => glosses.empty? ? nil : glosses, "inscriptions" => inscriptions,
            "scripts" => scripts.empty? ? nil : scripts
          }.compact
        )
      end

      def gloss_record(mention)
        { "gloss" => mention.gloss, "inscription" => mention.inscription, "urn" => mention.urn }
      end

      def folded(headword, language)
        key = Normalize.search_form(headword, language: language)
        key.to_s.empty? ? headword : key
      end

      def body_lines(headword, language, pos, glosses, inscriptions)
        head = [LANGUAGE_NAMES.fetch(language), *pos].join(", ")
        [
          "#{headword} — #{head}",
          *(glosses.empty? ? ["no gloss in the commentary"] : glosses.map { |gloss| gloss_line(gloss) }),
          "discussed in: #{inscriptions.join(' · ')}",
          NOTE
        ]
      end

      def gloss_line(gloss) = "« #{gloss['gloss']} » — #{gloss['inscription']} (#{gloss['urn']})"
    end
  end
end
