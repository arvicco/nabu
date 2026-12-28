# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The bomm-tei parser family: the lemmatised TEI of R. Anthony Lodge's
    # edition of the accounts of the consuls of Montferrand (1273–1319) as
    # the BOMM repository ships it (xml/Montferrand_pos.xml). One
    # <group>/<text xml:id="CC155"> per surviving register; inside a
    # register's <body>, the account entries are <item xml:id="CC1.1">
    # (the edition's own numbering) and every word is a <w> carrying its
    # DOM lemma in @lemma ("ęser", "que2" — DOM homograph numbers kept).
    #
    # A UNIT is an entry (<item xml:id>) or a heading (<head>) that holds
    # words of the text — the registers' own Occitan headings ("Aiso fo
    # remudat en l altra part"); the editor's French headings ("DÉPENSES",
    # "Comptes de l'année 1274–1275") hold no <w> and are no unit. The
    # unit's text is its words and punctuation in order: an editor's <note>
    # is left out, and so are the editor's own additions, <date resp="editor"> (the normalized
    # date, "février 1274 n. st.") and <add resp="editor">; a <gap> is
    # written "[…]". Struck words stay: <del>, and the passages the scribe
    # crossed out that the edition gives as <note ana="biffé"> (written
    # between ⟦ ⟧); restored ones (<supplied>) stay as the edition prints
    # them.
    class BommTeiParser
      Register = Data.define(:id, :title, :units, :dates, :heads)
      Unit = Data.define(:id, :kind, :text, :tokens, :dates)

      GAP = "[…]"
      # Punctuation written against the word before it.
      CLOSING = /\A[.,;:!?)\]»]+\z/
      APOSTROPHE = /\A['’]\z/
      OPENING = /\A(?:['’(\[«])\z/
      STRUCK = "biffé"
      EDITORIAL = %w[date add].freeze
      # The entries (every <item xml:id>; an id-less <item> only when it
      # neither holds nor sits in one — some id-less items group numbered
      # entries) and the word-bearing headings outside them.
      UNITS = ".//item[@id] | .//item[not(@id)][not(.//item[@id])][not(ancestor::item[@id])] | " \
              ".//head[.//w][not(ancestor::item)]"
      private_constant :GAP, :CLOSING, :APOSTROPHE, :OPENING, :STRUCK, :EDITORIAL, :UNITS

      # The registers of +xml+ (the whole Montferrand_pos.xml), in file order.
      def registers(xml, name:)
        doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
        doc.remove_namespaces!
        texts = doc.xpath("/TEI/text/group/text[@id]")
        raise Nabu::ParseError, "#{name}: no <group>/<text> registers" if texts.empty?

        texts.map { |text| register(text) }
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{name}: malformed XML — #{e.message}"
      end

      private

      def register(text)
        body = text.at_xpath("./body")
        counts = Hash.new(0)
        nodes = body ? body.xpath(UNITS) : []
        units = nodes.filter_map { |node| unit(node, unit_id(node, counts)) }
        Register.new(
          id: text["id"], title: squeeze(text.at_xpath("./front//titlePart")&.text),
          units: units, dates: units.flat_map(&:dates),
          heads: body ? body.xpath(".//head[not(.//w)]").map { |head| squeeze(head.text) } : []
        )
      end

      # An entry's id is the edition's own (xml:id "CC1.1"); the fifteen
      # entries without one (the sums, "Soma …", and a few numbered lines)
      # take their @n ("n3.452"); a heading takes its ordinal among the
      # register's word-bearing headings (h1, h2 …). A repeat gets ".b2".
      def unit_id(node, counts)
        base = if node.name == "head" then "h#{counts[:head] += 1}"
               elsif node["id"] then node["id"]
               elsif node["n"] then "n#{node['n']}"
               else "i#{counts[:item] += 1}"
               end
        seen = counts[base] += 1
        seen == 1 ? base : "#{base}.b#{seen}"
      end

      def unit(node, id)
        pieces = []
        tokens = []
        dates = []
        walk(node, pieces, tokens, dates)
        text = join(pieces)
        return nil if text.empty?

        Unit.new(id: id, kind: node.name == "item" ? "entry" : "heading", text: text, tokens: tokens,
                 dates: dates)
      end

      def walk(node, pieces, tokens, dates)
        node.element_children.each do |child|
          case child.name
          when "w" then word(child, pieces, tokens)
          when "pc" then pieces << [:pc, squeeze(child.text)]
          when "gap" then pieces << [:w, GAP]
          when "note" then struck(child, pieces, tokens, dates) if child["ana"] == STRUCK
          when *EDITORIAL
            next dates << date(child) if child.name == "date" && child["resp"] == "editor"
            next if child["resp"] == "editor"

            walk(child, pieces, tokens, dates)
          else walk(child, pieces, tokens, dates)
          end
        end
      end

      # A struck passage (<note ana="biffé">, words the scribe crossed out)
      # stays in the text between ⟦ ⟧, its words lemmatised like the rest;
      # any other note is the editor's and is left out.
      def struck(node, pieces, tokens, dates)
        inner = []
        walk(node, inner, tokens, dates)
        inner << [:w, squeeze(node.text)] if inner.empty?
        pieces << [:w, "⟦#{join(inner)}⟧"]
      end

      def word(node, pieces, tokens)
        form = squeeze(node.text)
        return if form.empty?

        pieces << [:w, form]
        token = { "form" => form }
        lemma = node["lemma"].to_s.strip
        token["lemma"] = lemma unless lemma.empty?
        token["gloss_ref"] = node["lemmaRef"].delete_prefix("#") if node["lemmaRef"]
        tokens << token
      end

      # { "when"/"not_before"/"not_after", "raw" } of an editor's date.
      def date(node)
        { "when" => node["when"], "not_before" => node["notBefore"], "not_after" => node["notAfter"],
          "raw" => squeeze(node.text) }.compact
      end

      # Words space-separated; closing punctuation against the word before;
      # an apostrophe (the elision mark, "d ' Erbers" upstream) and an
      # opening bracket against both neighbours or the word after.
      def join(pieces)
        glue = true
        pieces.each_with_object(+"") do |(kind, value), out|
          next if value.empty?

          pc = kind == :pc
          out << " " unless glue || (pc && value.match?(CLOSING)) || (pc && value.match?(APOSTROPHE))
          out << value
          glue = pc && value.match?(OPENING)
        end
      end

      def squeeze(value)
        value.to_s.gsub(/\s+/, " ").strip
      end
    end
  end
end
