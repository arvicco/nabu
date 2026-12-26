# frozen_string_literal: true

require "csv"
require "nokogiri"
require_relative "../normalize"
require_relative "../errors"
require_relative "../model/validation"
require_relative "../model/dictionary_entry"
require_relative "source_read"

module Nabu
  module Adapters
    # The TAMILEX lexicon's two upstream grains → DictionaryEntry values.
    #
    # == lemmaindex.csv (the lemma index; every entry comes from here)
    #
    # Five unnamed columns ("Column1".."Column5", a spreadsheet export) in
    # two row shapes, exactly as upstream's own reader (_src/articleindex.mjs)
    # takes them:
    #
    #   head row   Column1 = the headword, Column3 = the lemma id
    #              ("muṟam[DEDR5005]", "amai[DEDR162]2", "nākam2"),
    #              Column4 = the grammar tags ("v.4.|v.r."), Column5 = the
    #              gloss as upstream writes it
    #   form row   Column1 empty, Column2 = an attested form, Column3 = the
    #              lemma id it belongs to, Column4 = its grammar tags
    #
    # One entry per head row; entry_id = the lemma id verbatim (the key the
    # articles' entry/@corresp and the upstream lemma list use). Form rows
    # attach to the head whose id they name — by id, never by position.
    #
    # Skipped by rule, counted in #skips (never silent):
    # - a head row whose Column1 carries a stray double quote ("kurīi\""):
    #   a two-word headword (tūkkaṇaṅ kurīi) spilt across cells, its columns
    #   shifted (the id cell holds "tūkkaṇaṅ", "ib." or "p.n.");
    # - a head row with no lemma id (the "tūkkaṇaṅ" opener of that block);
    # - a form row whose lemma id names no head row ("iḻu[DEDR504]" while the
    #   head reads "iḻu[DEDR504(a)]"; the id-less forms of the spilt block).
    #
    # The lemma id is mined, never rewritten: the bracketed reference
    # (`DEDR5005` → the Dravidian Etymological Dictionary number(s) as
    # `dedr`; `TL`, `PNind.505-c1`, … verbatim as `reference`) and a
    # trailing homograph number. The gloss column keeps its own shape in
    # the body; the short gloss drops a leading note that upstream closes
    # with a colon and two spaces ("(not DEDR):  boat" → "boat"), and a
    # leading loan etymology ("< Skt. vajra-  club" → "club") becomes the
    # entry's donor reflex (Sanskrit or Prakrit, relation borrowed) and the
    # `loan` annotation. "san." in the grammar column is upstream's tag for
    # a sandhi form (aḵtu beside atu, kāṉalōṭ’), kept verbatim with the
    # other tags — it is not a Sanskrit marker.
    #
    # == The articles (<letter>/<headword>.xml, TEI)
    #
    # The worked entries — senses, attestations quoted from the editions
    # with translations, notes, the nikaṇṭu (traditional lexicon) meanings,
    # the earlier dictionaries' page references, commentators' glosses. An
    # article joins its CSV entry by entry/@corresp = the lemma id
    # (upstream's own join) and is rendered into that entry's body; an
    # article whose id has no CSV row mints an entry of its own (headword =
    # its form). An attestation linked to a held TAMILEX edition names the
    # edition's document urn (urn:nabu:tamilex:<file stem>) beside the
    # quotation.
    class TamilexLexiconParser
      LANGUAGE = "tam-Latn"
      COLUMNS = 5
      TEI = { "t" => "http://www.tei-c.org/ns/1.0" }.freeze

      LOAN = /\A<\s*(?<lang>Skt|Pkt)\.\s+(?<word>\S+)(?:\s+\((?<note>[^)]*)\))?\s{2,}(?<gloss>\S.*)\z/m
      NOTED_GLOSS = /\A(?<note>.*?):\s{2,}(?<gloss>\S.*)\z/m
      DONORS = { "Skt" => "san", "Pkt" => "pra" }.freeze
      LEMMA_ID = /\A(?<stem>.*?)(?:\[(?<ref>[^\]]*)\])?(?<homograph>\d+)?\z/
      EDITION_URL = %r{\Ahttps?://uhh-tamilex\.github\.io/[^/]+/(?<stem>[^/?#]+)\.xml}

      Skip = Data.define(:line, :note)

      attr_reader :skips

      def initialize
        @skips = []
      end

      # Every entry of +csv_path+ with the +articles+ (paths) merged in.
      def entries(csv_path, articles: [])
        @skips = []
        heads, forms = read_rows(csv_path)
        by_id = attach_forms(heads, forms)
        rendered = read_articles(articles)
        entries = by_id.map { |id, head| entry(id, head, rendered.delete(id)) }
        entries + rendered.map { |id, article| article_only_entry(id, article) }
      end

      private

      # --- the CSV ---------------------------------------------------------

      def read_rows(path)
        heads = []
        forms = []
        CSV.parse(SourceRead.utf8_file(path, label: "tamilex-lexicon")).each.with_index(1) do |row, line|
          next if line == 1

          cells = Array.new(COLUMNS) { |index| clean(row[index]) }
          if cells[0]
            head_row(cells, line, heads)
          elsif cells[1]
            forms << { line: line, form: cells[1], id: cells[2], grammar: cells[3], gloss: cells[4] }
          end
        end
        [heads, forms]
      rescue CSV::MalformedCSVError => e
        raise Nabu::ParseError, "tamilex-lexicon: #{path}: #{e.message}"
      end

      def head_row(cells, line, heads)
        if cells[0].include?('"')
          skip(line, "head row #{cells[0].inspect}: a stray quote — a two-word headword spilt across cells")
        elsif cells[2].nil?
          skip(line, "head row #{cells[0].inspect}: no lemma id")
        else
          heads << { line: line, headword: cells[0], id: cells[2], grammar: cells[3], gloss: cells[4], forms: [] }
        end
      end

      def attach_forms(heads, forms)
        by_id = {}
        heads.each do |head|
          id = head[:id]
          id = "#{id}-b" while by_id.key?(id) # an upstream duplicate id keeps both rows
          by_id[id] = head
        end
        forms.each do |form|
          owner = form[:id] && by_id[form[:id]]
          if owner then owner[:forms] << form
          else skip(form[:line], "form #{form[:form].inspect}: lemma id #{form[:id].inspect} names no head row")
          end
        end
        by_id
      end

      def skip(line, note)
        @skips << Skip.new(line: line, note: "lemmaindex.csv line #{line}: #{note}")
      end

      # --- entries ---------------------------------------------------------

      def entry(id, head, article)
        gloss_text = head[:gloss]
        loan = gloss_text&.match(LOAN)
        reflexes = loan ? [reflex(loan)] : []
        Nabu::DictionaryEntry.new(
          entry_id: id, key_raw: head[:id], language: LANGUAGE,
          headword: head[:headword], headword_folded: fold(head[:headword]),
          gloss: short_gloss(gloss_text, loan), body: body(head, article),
          reflexes: reflexes, annotations: annotations(head, loan, article)
        )
      end

      def article_only_entry(id, article)
        headword = article[:headword] or raise Nabu::ParseError, "tamilex-lexicon: article #{article[:path]}: no form"
        Nabu::DictionaryEntry.new(
          entry_id: id, key_raw: id, language: LANGUAGE,
          headword: headword, headword_folded: fold(headword),
          gloss: article[:definitions].first, body: (["#{headword}  [#{id}]"] + article[:lines]).join("\n"),
          annotations: id_annotations(id).merge(article_annotations(article))
        )
      end

      def short_gloss(text, loan)
        return nil unless text
        return squish(loan[:gloss]) if loan

        noted = text.match(NOTED_GLOSS)
        squish(noted ? noted[:gloss] : text)
      end

      def reflex(loan)
        language = DONORS.fetch(loan[:lang])
        word = loan[:word]
        Nabu::DictionaryReflex.new(
          lang_code: "#{loan[:lang]}.", language: language, word: word,
          word_folded: fold(word.delete_suffix("-"), language: language),
          borrowed: true, relation: "borrowed"
        )
      end

      def body(head, article)
        lines = ["#{head[:headword]}  [#{head[:id]}]#{" — #{head[:grammar]}" if head[:grammar]}"]
        lines << squish(head[:gloss]) if head[:gloss]
        lines << "forms: #{head[:forms].map { |form| form_label(form) }.join(' · ')}" unless head[:forms].empty?
        lines.concat(article[:lines]) if article
        lines.join("\n")
      end

      def form_label(form)
        extras = [form[:grammar], form[:gloss] && squish(form[:gloss])].compact
        extras.empty? ? form[:form] : "#{form[:form]} (#{extras.join('; ')})"
      end

      def annotations(head, loan, article)
        result = id_annotations(head[:id])
        result["grammar"] = head[:grammar].split("|") if head[:grammar]
        unless head[:forms].empty?
          result["forms"] = head[:forms].map do |form|
            { "form" => form[:form], "grammar" => form[:grammar]&.split("|"), "gloss" => form[:gloss] }.compact
          end
        end
        result["loan"] = { "from" => "#{loan[:lang]}.", "form" => loan[:word] } if loan
        result["sanskrit"] = true if loan && loan[:lang] == "Skt"
        result.merge(article ? article_annotations(article) : {})
      end

      def id_annotations(id)
        parts = id.match(LEMMA_ID)
        result = {}
        reference = parts[:ref]
        if reference
          result["reference"] = reference
          dedr = reference.scan(/\d+/) if reference.start_with?("DED")
          result["dedr"] = dedr.map(&:to_i) if dedr && !dedr.empty?
        end
        result["homograph"] = parts[:homograph].to_i if parts[:homograph]
        result
      end

      def article_annotations(article)
        { "article" => article[:path], "editor" => article[:editor],
          "article_grammar" => article[:grammar], "attestations" => article[:attestations] }
          .reject { |_, value| value.nil? || value == [] }
      end

      # --- the articles ----------------------------------------------------

      def read_articles(paths)
        paths.each_with_object({}) do |path, by_id|
          article = read_article(path)
          next unless article

          if by_id.key?(article[:id])
            @skips << Skip.new(line: nil, note: "#{article[:path]}: lemma id #{article[:id]} already has an article")
          else
            by_id[article[:id]] = article
          end
        end
      end

      def read_article(entry_path)
        path, relative = entry_path
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "tamilex-lexicon"), &:strict)
        entry = doc.at_xpath("//t:text/t:body/t:entry[@corresp]", TEI)
        id = clean(entry&.[]("corresp"))
        unless id
          @skips << Skip.new(line: nil, note: "#{relative}: no entry/@corresp — an empty article shell")
          return nil
        end

        render_article(entry, doc, relative).merge(id: Normalize.nfc(id))
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "tamilex-lexicon: #{relative}: #{e.message}"
      end

      def render_article(entry, doc, relative)
        editor = doc.xpath("//t:titleStmt/t:editor", TEI).map { |node| flat(node) }.reject(&:empty?)
        grammar = entry.xpath("./t:gramGrp/t:gram", TEI).map { |node| flat(node) }.reject(&:empty?)
        lines = ["article#{" (ed. #{editor.join(', ')})" unless editor.empty?}: #{relative}"]
        lines << "grammar: #{grammar.join(', ')}" unless grammar.empty?
        definitions = []
        entry.element_children.each do |child|
          case child.name
          when "sense" then sense_lines(child, lines, definitions, lines.count { |l| l.start_with?("sense ") } + 1)
          when "cit" then lines << cit_line(child)
          when "note" then lines << "note: #{flat(child)}"
          end
        end
        { path: relative, headword: clean(flat(entry.at_xpath("./t:form", TEI))), editor: editor.join(", "),
          grammar: grammar, lines: lines.compact, definitions: definitions,
          attestations: entry.xpath(".//t:cit[not(@type)]", TEI).size }
      end

      def sense_lines(sense, lines, definitions, number)
        defs = sense.xpath("./t:def", TEI).map { |node| flat(node) }.reject(&:empty?)
        definitions.concat(defs)
        lines << "sense #{number}#{' (uncertain)' if sense['cert'] == 'low'}: #{defs.join(' · ')}"
        sense.element_children.each do |child|
          case child.name
          when "cit" then lines << "  #{cit_line(child)}"
          when "note" then lines << "  note: #{flat(child)}"
          when "usg"
            usage = flat(child)
            lines << "  usage: #{usage}" unless usage.empty?
          end
        end
      end

      def cit_line(cit)
        parts = cit.element_children.map { |child| child.name == "sense" ? flat_sense(child) : flat(child) }
        parts.reject!(&:empty?)
        return nil if parts.empty?

        label = cit["type"] ? "#{cit['type']}: " : ""
        urn = edition_urn(cit)
        "#{label}#{parts.join(' — ')}#{" [#{urn}]" if urn}"
      end

      # A nikaṇṭu sense: the form, then each lexicon's reference with its
      # meanings ("Tivākaram 11.90: katir oḷi, kaṭal cārpiṉ cōlai").
      def flat_sense(sense)
        sense.element_children.map { |child| child.name == "cit" ? nikantu_meaning(child) : flat(child) }
                              .reject(&:empty?).join(" · ")
      end

      def nikantu_meaning(cit)
        reference = flat(cit.at_xpath("./t:ref", TEI))
        meanings = cit.xpath("./t:def", TEI).map { |node| flat(node) }.reject(&:empty?)
        meanings.empty? ? reference : "#{reference}: #{meanings.join(', ')}"
      end

      def edition_urn(cit)
        targets = [cit["source"], *cit.xpath("./t:ref/@target", TEI).map(&:value)].compact
        stem = targets.filter_map { |target| target.match(EDITION_URL)&.[](:stem) }.first
        stem && "urn:nabu:tamilex:#{Normalize.nfc(stem)}"
      end

      # An element's text, whitespace collapsed; an empty abbreviation
      # pointer (<expan ref="#NA"/>, <abbr ref="#TL"/>) reads as its key.
      def flat(node)
        return "" unless node

        copy = node.dup
        copy.xpath(".//*[local-name()='expan' or local-name()='abbr'][@ref][not(normalize-space())]").each do |pointer|
          pointer.replace(pointer["ref"].delete_prefix("#"))
        end
        separate_abutting(copy)
        squish(copy.text).to_s
      end

      # Two sibling elements with no text between them (<date/><title/>,
      # <ref/><ref/>) and a footnote set straight after its word are
      # separate words, never one run of text.
      def separate_abutting(node)
        node.xpath(".//*").each do |element|
          element.add_next_sibling(" ") if element.next_sibling&.element?
          element.add_previous_sibling(" ") if element.name == "note" && element.previous_sibling&.text?
        end
      end

      # --- text --------------------------------------------------------------

      def clean(value)
        return nil if value.nil?

        text = Normalize.nfc(value.to_s).strip
        text.empty? ? nil : text
      end

      def squish(value)
        return nil if value.nil?

        text = Normalize.nfc(value.to_s).gsub(/\s+/, " ").strip
        text.empty? ? nil : text
      end

      def fold(text, language: LANGUAGE)
        Normalize.search_form(text, language: language)
      end
    end
  end
end
