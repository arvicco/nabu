# frozen_string_literal: true

require_relative "gutenberg_html_blocks"

module Nabu
  module Adapters
    # The gutenberg-html parser family's shared walk: a Project Gutenberg
    # HTML dictionary is a run of sibling paragraphs in which one paragraph
    # opens one entry and some paragraphs continue it (a second sense
    # printed as its own paragraph, an author's note under the article).
    # This base reads the region through GutenbergHtmlBlocks, groups the
    # paragraphs into entries, and does what every edition shares:
    #
    # - entry_id: the edition's own anchor on the entry paragraph (the
    #   transcribers' word_… ids — stable, and what the edition's links
    #   point at) when the subclass names one; otherwise the headword, NFC,
    #   numbered 1-based in file order ("acht:1", "acht:2") when more than
    #   one unanchored entry prints it — the definitions-json precedent.
    # - body: every paragraph of the entry as one line of plain text,
    #   whitespace collapsed, superscripts as "^n" (the editions' own
    #   plain-text convention: "ÆH 2·268^9" = page 268, line 9),
    #   page-number spans dropped.
    # - crossrefs: every in-book link (<a href="#…">) inside the entry.
    #   A link whose anchor belongs to an entry of the region resolves to
    #   that entry's id (target_id) — an anchor on a continuation
    #   paragraph resolves to the entry that owns it; a link the region
    #   cannot place keeps its printed target and folded form only.
    #
    # Every block the walk does not turn into an entry is counted by
    # reason in #census (front matter outside the region never reaches
    # it), so a dry parse states exactly what it could not assign.
    #
    # A subclass defines:
    #
    #   LANGUAGE        the entries' language tag
    #   REGION_FROM     line pattern opening the dictionary region
    #   REGION_TO       line pattern closing it
    #   classify(node)  :entry, :continuation, or a Symbol residue reason
    #   describe(draft) {headword:, key_raw:, gloss:, annotations:} for the
    #                   grouped entry (draft.nodes, draft.texts available)
    #   anchor_of(node) the entry paragraph's own id, or nil (default nil)
    #   crossref_kind(before) the pointer class from the text printed
    #                   just before a link (default "see")
    class GutenbergDictionaryParser
      Draft = Struct.new(:nodes, :texts, :anchor, :fields, :entry_id)

      SUPERSCRIPT = "^"

      # The pointer word or sign printed right before a link, kept in the
      # crossref label as printed ("= ȳtemest", "see Of").
      POINTER_SIGN = /(?:==?|(?<!\p{L})(?:v|cf|cp|Cf|Cp)\.|(?<!\p{L})(?:see|See)(?: also)?)\s*\z/

      attr_reader :census

      def entries(path)
        @census = Hash.new(0)
        prepare(path)
        drafts = group(path)
        drafts.each { |draft| draft.fields = describe(draft) }
        assign_ids(drafts)
        owners = anchor_owners(drafts)
        drafts.map { |draft| build(draft, owners, path) }
      end

      # The search fold of a printed form: the subclass's own cleanup, then
      # the conventions §9 search form in the shelf language.
      def fold(form)
        Nabu::Normalize.search_form(form, language: self.class::LANGUAGE)
      end

      private

      # Hook: read anything the parse needs from elsewhere in the file
      # (an abbreviation list). Default: nothing.
      def prepare(_path); end

      def anchor_of(_node) = nil

      def crossref_kind(_before) = "see"

      # Hook: crossrefs found in the entry's printed text rather than in
      # links (an edition with no link markup). Default: none.
      def text_crossrefs(_draft) = []

      def group(path)
        drafts = []
        GutenbergHtmlBlocks.new(path, from: self.class::REGION_FROM, to: self.class::REGION_TO).each do |node|
          case classify(node)
          in :entry
            drafts << Draft.new(nodes: [node], texts: [render(node)], anchor: anchor_of(node))
            @census[:entries] += 1
          in :continuation if drafts.any?
            drafts.last.nodes << node
            drafts.last.texts << render(node)
            @census[:continuations] += 1
          in :continuation
            @census[:orphan_continuations] += 1
          in Symbol => reason
            @census[reason] += 1
          end
        end
        drafts
      end

      def assign_ids(drafts)
        bare = drafts.reject(&:anchor)
        totals = bare.map { |draft| draft.fields[:headword] }.tally
        seen = Hash.new(0)
        drafts.each do |draft|
          if draft.anchor
            draft.entry_id = draft.anchor
          else
            word = draft.fields[:headword]
            seen[word] += 1
            draft.entry_id = totals[word] > 1 ? "#{word}:#{seen[word]}" : word
          end
        end
        ids = drafts.map(&:entry_id)
        duplicate = ids.tally.find { |_, count| count > 1 }
        raise Nabu::ParseError, "gutenberg-html: duplicate entry id #{duplicate.first.inspect}" if duplicate
      end

      # Every anchor (name or id) inside an entry's paragraphs → that entry.
      def anchor_owners(drafts)
        drafts.each_with_object({}) do |draft, owners|
          draft.nodes.each do |node|
            node.xpath("descendant-or-self::a[@name or @id]").each do |a|
              [a["name"], a["id"]].compact.each { |name| owners[name] ||= draft.entry_id }
            end
          end
        end
      end

      def build(draft, owners, path)
        fields = draft.fields
        Nabu::DictionaryEntry.new(
          entry_id: draft.entry_id, key_raw: fields[:key_raw], language: self.class::LANGUAGE,
          headword: fields[:headword], headword_folded: fields[:folded] || fold(fields[:headword]),
          gloss: present(fields[:gloss]), body: draft.texts.join("\n"),
          crossrefs: link_crossrefs(draft, owners) + text_crossrefs(draft),
          annotations: (fields[:annotations] || {}).reject { |_, value| value.nil? || value == [] || value == "" }
        )
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "gutenberg-html: #{path}: entry #{draft.entry_id.inspect}: #{e.message}"
      end

      def link_crossrefs(draft, owners)
        draft.nodes.flat_map do |node|
          node.xpath(".//a[starts-with(@href, '#')]").filter_map do |link|
            target = flat(link.text)
            next if target.empty?

            before = preceding_text(link)
            kind = crossref_kind(before)
            owner = owners[link["href"].delete_prefix("#")]
            sign = before[POINTER_SIGN]&.strip
            label = sign ? "#{sign} #{target}" : target
            if owner
              Nabu::DictionaryCrossref.new(kind: kind, label: label, target: target, target_id: owner)
            else
              folded = present(fold(target))
              Nabu::DictionaryCrossref.new(kind: kind, label: label, target: target, target_folded: folded)
            end
          end
        end
      end

      # The plain text printed before +node+ inside its paragraph, last
      # dozen characters — what decides a pointer's class ("= ", "see ").
      def preceding_text(node)
        text = +""
        node.xpath("preceding::text()").reverse_each do |t|
          text.prepend(t.text)
          break if text.size >= 12
        end
        flat(text)[-12..] || flat(text)
      end

      # The block as one line of plain text.
      def render(node)
        buffer = +""
        walk(node, buffer)
        flat(buffer)
      end

      def walk(node, buffer)
        node.children.each do |child|
          if child.text?
            buffer << child.text
          elsif child.element?
            case child.name
            when "sup" then buffer << SUPERSCRIPT << flat(child.text)
            when "br" then buffer << " "
            when "span" then walk(child, buffer) unless child["class"].to_s.split.include?("pagenum")
            else walk(child, buffer)
            end
          end
        end
      end

      def flat(text)
        Nabu::Normalize.nfc(text.tr(" ", " ").gsub(/\s+/, " ").strip)
      end

      def present(text)
        text.nil? || text.strip.empty? ? nil : text
      end
    end
  end
end
