# frozen_string_literal: true

require_relative "slavic_wikisource_html"

module Nabu
  module Adapters
    # cs-wikisource (P116-3, under the owner-ruled Wikisource posture): the premodern Czech shelf of
    # the Czech Wikisource (Wikizdroje). The wiki has NO epoch category
    # tree (censused 2026-10-10: no century/period categories exist), so
    # the cone is CENSUSED WORKS, prefix-expanded — the zh-wikisource
    # shape:
    #
    # - Rýmovaná kronika česká tak řečeného Dalimila — the Dalimil chronicle
    #   (early 14th c.), Jireček's edition (Praha: Matice česká, 1877):
    #   the root + 112 subpages (the chronicle's own Předmluva, the
    #   chapters, and the editor's Úvod, which skips as apparatus).
    # - Bible kralická (1613) — the Kralice Bible in the 1613 print's own
    #   Brethren orthography (9 books + Předmluva hosted).
    # - Bible kralická (1918) — the complete Kralice text (66 books) in the
    #   1918 New York reprint's modernized orthography (no deuterocanon);
    #   the "(1613, moderní pravopis)" tree supplies the deuterocanonical
    #   books from the 1613 print in modern spelling (Maccabees I–II also
    #   held in the 1613 orthography — two spellings, both declared).
    # - Labyrint světa a ráj srdce — Komenský, the 1663 text.
    # - Harant z Polžic, Cesta z Království Českého… (1608; Praha 1854–55).
    # - Hospodine, pomiluj ny! — keys to the 1959 Český kancionál; composed
    #   in the 10th–11th century, it is held whatever its edition (the
    #   family rule's pre-modern exception, PRE_MODERN_WORKS), its first
    #   load waiting on the fetch that renders it.
    #
    # The Textinfo ZDROJ/VYDÁNO statement rides verbatim (base_edition)
    # and, as "source_date", feeds the edition-year fallback of the date
    # lane (MetadataDates :structured + EDITION_FALLBACK — date_class
    # "edition", never a composition claim); a pre-1500 work's census row
    # (COMPOSITION) dates it first, as "date", class composition. Language ces — declared coarse: Old Czech
    # (Dalimil) through Early Modern Czech (Komenský); the stage claims
    # need a cs anchor + stages that nabu-lects does not yet carry.
    class CsWikisource < SlavicWikisourceHtml
      API_URL = "https://cs.wikisource.org/w/api.php"
      STATE_FILE = ".cs-wikisource-fetch.json"
      URN_PREFIX = "urn:nabu:cs-wikisource:"
      LANGUAGE = "ces"

      CONE = {
        categories: {},
        prefixes: [
          "Rýmovaná kronika česká tak řečeného Dalimila",
          "Bible kralická (1613)",
          "Bible kralická (1613, moderní pravopis)",
          "Bible kralická (1918)",
          "Labyrint světa a ráj srdce",
          "Cesta z Království Českého do Benátek, odtud do země Svaté, země Judské a dále do " \
          "Egypta, a potom na horu Oreb, Sinai a Sv. Kateřiny v Pusté Arábii"
        ],
        titles: ["Bible kralická", "Hospodine, pomiluj ny!"]
      }.freeze

      VERSIONS_TEMPLATE = /\{\{\s*Rozcestník\s*[|}]/i
      # Registrum: Harant's alphabetical register — an index, not prose.
      APPARATUS_SEGMENT = /\A(Úvod|Poznámky|Rejstřík|Obsah|Registrum.*)\z/
      EDITION_FIELDS = %w[ZDROJ VYDÁNO].freeze
      # Textinfo's AUTOR and TITUL — the parent work of a ČÁST page.
      AUTHOR_FIELDS = %w[AUTOR].freeze
      WORK_FIELD = "TITUL"
      # census: the works composed before SlavicWikisourceHtml::PRE_MODERN_BEFORE
      # the cone holds (2027-01-01: the hymn, 1 page; Dalimil, 112 pages —
      # the Kralice Bible, Komenský and Harant are 1579–1663). The Czech
      # pages state no composition date — Textinfo has no such field and the
      # categories name none — only their edition (ZDROJ/VYDÁNO: the hymn
      # the 1959 Český kancionál, Dalimil Jireček's 1877 print), so each
      # row carries the work's composition date, labelled composition, and
      # the edition year stays the fallback of every other page. Keyed on
      # the title's root (a part page takes its work's date).
      COMPOSITION = {
        "Hospodine, pomiluj ny!" => {
          "not_before" => 901, "not_after" => 1100,
          "raw" => "the 10th–11th century — the oldest Czech sacred song, first written down in 1397 " \
                   "(keyed here from the 1959 Český kancionál)"
        },
        "Rýmovaná kronika česká tak řečeného Dalimila" => {
          "not_before" => 1301, "not_after" => 1325,
          "raw" => "the early 14th century — the chronicle's account ends in 1314 (keyed here from " \
                   "Jireček's 1877 edition)"
        }
      }.freeze
      # Pre-modern works whose pages state no composition date (the
      # edition rule's exception, SlavicWikisourceHtml::PRE_MODERN_BEFORE).
      PRE_MODERN_WORKS = COMPOSITION.transform_values { |date| date.fetch("raw") }.freeze
      EXCLUDED_TITLES = {
        "Bible kralická (1918)" => "the edition root: the title leaf plus a section transclusion " \
                                   "({{#lst:}}) of the moderní-pravopis deuterocanon, which is held " \
                                   "as its own pages — a duplicate"
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "cs-wikisource",
        name: "Czech Wikisource — censused premodern works (Dalimil · Bible kralická · Komenský · Harant)",
        license: "Hosted texts PD; the transcription layer Creative Commons Attribution-ShareAlike " \
                 "4.0 (cs.wikisource.org footer verbatim, verified 2026-10-10) → attribution, " \
                 "credit the Wikisource contributors",
        license_class: "attribution",
        upstream_url: "https://cs.wikisource.org/",
        parser_family: "wikisource-html",
        credit: "Czech Wikisource (cs.wikisource.org) contributors, CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      private

      def extra_metadata(envelope)
        wikitext = envelope.fetch("wikitext")
        statement = %w[VYDÁNO ZDROJ].filter_map do |field|
          value = header_field(wikitext, field)
          value = display_text(value) if value
          value unless value.nil? || value.empty?
        end.join(" · ")
        composed = COMPOSITION[envelope.fetch("title").split("/").first]
        {
          "date" => composed&.merge("class" => "composition"),
          "source_date" => (Nabu::Normalize.nfc(statement) unless statement.empty?)
        }.compact
      end
    end
  end
end
