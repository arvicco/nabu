# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The HIS TEI parser family — the TEI P5 dialect of *Henrik Ibsens
    # skrifter* (Centre for Ibsen Studies, University of Oslo): TEI plus the
    # edition's own namespace (xmlns:HIS="http://www.example.org/ns/HIS",
    # upstream's literal URI) for the speech, verse-group, stage-direction,
    # cast-list, envelope and link elements (HIS:hisSp, HIS:hisLg,
    # HIS:hisStage, HIS:hisCastList, HIS:envelope, HIS:hisRef …) and for the
    # manuscript layers (HIS:hisDel, HIS:hisAdd, HIS:hisRdg,
    # HIS:clarification). One file holds a play (Drama/), a period of letters
    # (Letters/: a <group> of <text rend="letter"> keyed to the header's
    # HIS:letterinfo) or the poems (Poems/: a <group> of collections, each
    # poem a <div type="poem">). No file reaches 5 MB (the largest letters
    # file is 2.2 MB), so the family reads DOM.
    #
    # The family answers three questions and leaves documents and URNs to
    # the adapter: which units a file holds (.letters, .poems), what their
    # header says (.letter_info, .witness_years, .drama_header), and the
    # reading-text blocks of a node set (.blocks).
    #
    # == The reading text (.blocks)
    #
    # A block is one passage: a verse line <l>, a paragraph <p>, a stage
    # direction (HIS:hisStage, <stage>), a heading, a cast-list entry, a
    # title-page part (titlePart, byline, docEdition), a dateline, salute,
    # signature, address line, list item, table row (cells joined " | "),
    # a poem's tune line (HIS:tune), and the author's own notes (<note
    # resp="author"|"narrator"> — Ibsen's footnotes, emitted after their
    # host, "type" note). Containers (text, group, front, body, back, div,
    # HIS:hisDiv, lg/HIS:hisLg, sp/HIS:hisSp, the cast lists, titlePage,
    # docTitle, HIS:envelope, address, quote, list, table, set) recurse.
    # The speaker label (HIS:spOpener/speaker) mints no block: it rides the
    # speech's blocks as "speaker" (and sp@who as "who"); act and scene ride
    # as "act"/"scene" (div @n), a letter's postscript / letter part /
    # attachment / envelope as "section".
    #
    # Inside a block the text is the edition's reading text: struck text
    # (HIS:hisDel, del) and the rejected readings of an alteration
    # (HIS:hisRdg, rdg) are OUT, the accepted reading (lem), additions,
    # supplied and unclear letters and the clarified letters IN; the
    # editors' commentary links (HIS:hisRef type="tcNote", the lemma and
    # "ht" anchors) are transparent — the text they wrap stays, the link
    # goes; Ibsen's own footnote markers ("*)") stay as printed. Dropped as
    # apparatus or furniture, never text: the editors' notes (metrical notes
    # <note type="met">, transposition counts, resp="editor"), page and
    # column breaks of every witness (pb/cb — the print edition's, the
    # centenary edition's and the facsimile pages'), forme work (fw),
    # figures (ornamental bars, numbering), gaps, the title page's imprint
    # (HIS:hisDocImprint — mined as metadata by the adapter), the envelope's
    # postage stamp, the poem collections' contents tables and the edition's
    # title and first-line registers. Line breaks (lb) read as a space;
    # whitespace collapses; nothing else is touched (Ibsen's orthography —
    # "Kjærlighed", "staae", aa for å — is the text).
    class HisTeiParser
      TEI_NS = "http://www.tei-c.org/ns/1.0"
      HIS_NS = "http://www.example.org/ns/HIS"
      NS = { "t" => TEI_NS, "h" => HIS_NS }.freeze

      # Block = one passage's text plus its context annotations.
      Block = Data.define(:text, :type, :context)

      # A letter unit: the <text rend="letter"> node, its id (text@corresp,
      # the edition's letter id) and its xml:lang.
      Letter = Data.define(:id, :node, :xml_lang)

      # A poem unit: its id (the first div's xml:id), every div of it in
      # document order (a serial poem continues in further divs whose
      # @corresp names the id), and the collection <text> it sits in.
      Poem = Data.define(:id, :divs, :collection, :xml_lang)

      # Containers recurse; every other element reached between blocks is a
      # block (the class note lists the ones the edition uses).
      CONTAINERS = %w[text group front body back div hisDiv lg hisLg sp hisSp castList hisCastList
                      castGroup hisCastGroup titlePage docTitle envelope address quote list table set
                      closer opener blockSeg lem].freeze
      # Elements whose whole subtree is out of the reading text.
      DROPPED = %w[hisDel del hisRdg rdg fw figure gap anchor pb cb join hisDocImprint stamp spOpener
                   speaker diacrit].freeze
      AUTHOR_NOTES = %w[author narrator].freeze
      # Divisions that are the editors' apparatus, never Ibsen's text.
      APPARATUS_DIVS = %w[contents_simple reg_title reg_firstLine].freeze
      SECTION_DIVS = %w[postscript letterpart attachment].freeze

      class << self
        # Parse +xml+ strictly; a malformed file is a Nabu::ParseError.
        def load(xml, label:)
          Nokogiri::XML(xml) { |config| config.strict.nonet }
        rescue Nokogiri::XML::SyntaxError => e
          raise Nabu::ParseError, "#{label}: malformed XML (#{e.message.strip})"
        end

        # Every letter of a letters file, in document order.
        def letters(doc)
          doc.xpath("/t:TEI/t:text/t:group/t:text[@corresp]", NS).map do |node|
            Letter.new(id: node["corresp"], node: node, xml_lang: node["xml:lang"])
          end
        end

        # The header's HIS:letterinfo for every letter id: sender(s),
        # recipient, the origDate attributes and text, the place of writing,
        # and the holding (repository + shelfmark) of the witness.
        def letter_info(doc)
          doc.xpath("//t:sourceDesc//h:letterinfo[@corresp]", NS).to_h do |info|
            witness = info.parent
            date = info.at_xpath("t:origDate", NS)
            place = info.at_xpath("t:origPlace", NS)
            [info["corresp"], {
              "senders" => names(info, "sender"),
              "recipients" => names(info, "recipient"),
              "recipient_refs" => info.xpath("t:name[@role='recipient']//h:hisRef/@target", NS)
                                      .map { |target| register_id(target.value) },
              "date_when" => date&.[]("when"), "date_not_before" => date&.[]("notBefore"),
              "date_not_after" => date&.[]("notAfter"), "date_text" => date && collapse(date.text),
              "place" => place && collapse(place.text),
              "place_ref" => place&.at_xpath(".//h:hisRef/@target", NS)&.then { register_id(_1.value) },
              "repository" => witness.at_xpath("t:msIdentifier/t:repository", NS)&.then { collapse(_1.text) },
              "shelfmark" => witness.at_xpath("t:msIdentifier/t:idno", NS)&.then { collapse(_1.text) }
            }]
          end
        end

        # Every poem of the poems file: one unit per poem id, its serial
        # continuations folded in.
        def poems(doc)
          units = {}
          # "//div" over the whole tree: libxml2 evaluates a rooted path
          # followed by "//" step by step (seconds on the poems file).
          doc.xpath("//t:div[@type='poem']", NS).each do |div|
            id = div["xml:id"] || div["corresp"]
            next if id.nil?

            if (unit = units[id])
              units[id] = unit.with(divs: unit.divs + [div])
            else
              collection = div.ancestors.select { |a| a.element? && a.name == "text" }.last(2).first
              units[id] = Poem.new(id: id, divs: [div], collection: collection, xml_lang: inherited_lang(div))
            end
          end
          units.values
        end

        # Divs of type poem with neither an id nor a continuation link — the
        # discover-side count of poems no unit can carry.
        def unkeyed_poems(doc)
          doc.xpath("//t:div[@type='poem'][not(@xml:id) and not(@corresp)]", NS).size
        end

        # The edition's own label of a poem in its collection's contents
        # table ("Svanen [1851]"), or nil.
        def contents_label(collection, poem_id)
          row = collection.xpath("./t:front//t:row[.//t:ptr[@target='#{poem_id}']]", NS).first
          row && collapse(row.text)
        end

        # The header witnesses keyed to +id+: every sourceDesc element whose
        # xml:id is "<id>_<witness>" and every manuscript whose msItem
        # @corresp names +id+.
        def witnesses(doc, id)
          by_id = doc.xpath("//t:sourceDesc//*[starts-with(@xml:id, '#{id}_')]", NS).to_a
          by_item = doc.xpath("//t:sourceDesc//t:msItem[@corresp='#{id}']", NS).map do |item|
            item.ancestors.find { |a| a.name == "hisMsDesc" } || item
          end
          (by_id + by_item).uniq
        end

        # [typed years, text years] of one witness: the years of every
        # date/docDate/origDate @when/@notBefore/@notAfter, and — when none is
        # typed — the four-digit years written in those elements' text
        # ("[1864/65]" → 1864, 1865; "Senest 26. september 1850" → 1850).
        def witness_years(witness)
          dates = witness.xpath(".//t:date | .//t:docDate | .//t:origDate", NS)
          typed = dates.flat_map { |d| %w[when notBefore notAfter].filter_map { |a| year_of(d[a]) } }
          [typed.uniq.sort, dates.flat_map { |d| text_years(d.text) }.uniq.sort]
        end

        # Four-digit years in free text, a "YYYY/YY" or "YYYY–YY" second
        # year expanded in the first's century.
        def text_years(text)
          text.to_s.scan(%r{(?<!\d)(1[6-9]\d\d)(?:\s*[/–-]\s*(\d{2,4}))?(?!\d)}).flat_map do |first, second|
            years = [first.to_i]
            if second
              later = second.size == 2 ? (first.to_i / 100 * 100) + second.to_i : second.to_i
              years << later if later > first.to_i && later - first.to_i < 100
            end
            years
          end
        end

        # A typed ISO date's year ("1851-06-01" → 1851), else nil.
        def year_of(value)
          value.to_s[/\A(\d{4})/, 1]&.to_i
        end

        # The reading-text blocks of +nodes+ (an element or an array of
        # them), in document order.
        def blocks(nodes, context: {})
          out = []
          (nodes.is_a?(Nokogiri::XML::Node) ? [nodes] : nodes).each { |node| walk(node, context, out) }
          out
        end

        def collapse(text)
          text.to_s.gsub(/[[:space:]]+/, " ").strip
        end

        # "Navneregister_HISe.xml#plGri" → "plGri" (the edition's name
        # register id).
        def register_id(target)
          target.to_s.split("#", 2).last
        end

        private

        def names(info, role)
          info.xpath("t:name[@role='#{role}']", NS).map { |name| collapse(name.text) }.reject(&:empty?)
        end

        def inherited_lang(node)
          [node, *node.ancestors.select(&:element?)].each do |element|
            lang = element["xml:lang"]
            return lang if lang
          end
          nil
        end

        def walk(node, context, out)
          return unless node.element?

          name = node.name
          return if DROPPED.include?(name)
          return if name == "note" && !author_note?(node)
          return if %w[div hisDiv].include?(name) && APPARATUS_DIVS.include?(node["type"])

          if CONTAINERS.include?(name)
            inner = descend(node, context)
            node.element_children.each { |child| walk(child, inner, out) }
          else
            # A block — or an unexpected element between blocks, whose text
            # is still the text: read whole as a block of its own kind.
            block_context = name == "note" ? context.merge(place: node["place"]) : context
            emit(node, name, block_context, out)
          end
        end

        def descend(node, context)
          case node.name
          when "div", "hisDiv"
            case node["type"]
            when "act" then context.merge(act: node["n"] || context[:act])
            when "scene" then context.merge(scene: node["n"] || context[:scene])
            when *SECTION_DIVS then context.merge(section: node["type"])
            else context
            end
          when "sp", "hisSp"
            label = node.at_xpath("./h:spOpener/t:speaker | ./t:speaker", NS)
            context.merge(speaker: label && collapse(text_of(label)), who: node["who"])
          when "envelope" then context.merge(section: "envelope")
          else context
          end
        end

        def author_note?(node)
          AUTHOR_NOTES.include?(node["resp"]) && node["type"] != "transposition_lines"
        end

        def emit(node, name, context, out)
          text = collapse(name == "row" ? row_text(node) : text_of(node))
          type = case name
                 when "l", "p" then nil
                 when "hisStage" then "stage"
                 else name
                 end
          out << Block.new(text: text, type: type, context: context.compact) unless text.empty?
          node.xpath(".//t:note", NS).each do |note|
            next unless author_note?(note)

            note_text = collapse(text_of(note))
            next if note_text.empty?

            out << Block.new(text: note_text, type: "note", context: context.merge(place: note["place"]).compact)
          end
        end

        def row_text(row)
          row.xpath("./t:cell", NS).map { |cell| collapse(text_of(cell)) }.join(" | ")
        end

        # The reading text of one block's subtree (see the class note).
        def text_of(node)
          buffer = +""
          collect(node, buffer)
          buffer
        end

        def collect(node, buffer)
          node.children.each do |child|
            if child.text? || child.cdata?
              buffer << child.text
            elsif child.element?
              name = child.name
              next if DROPPED.include?(name) || name == "note"

              if name == "lb" then buffer << " "
              else collect(child, buffer)
              end
            end
          end
        end
      end
    end
  end
end
