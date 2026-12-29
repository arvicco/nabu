# frozen_string_literal: true

require_relative "sprakbanken_shelf"

module Nabu
  module Adapters
    # Early Modern and 18th-century Swedish from Språkbanken Text's open
    # download shelf (sprakbanken.se/nedladdningar), eleven Korp XML files
    # over the sparv family:
    #
    #   fsv-nysvenskbibel     Gustav Vasa's Bible 1541: Luke, Mark (2 texts)
    #   fsv-nysvenskdalin     Dalin, Then Swänska Argus 1732–1734 (1)
    #   fsv-nysvenskkronikor  Olaus Petri's chronicle (whole + styles A, B),
    #                         Peder Swart, Per Brahe — 1530–1585 (5)
    #   fsv-nysvensklagar     two chapters of the 1734 law (2)
    #   fsv-nysvenskovrigt    letters, diaries, memoirs, a novel, comedies,
    #                         a description of the Lapland marches —
    #                         1519–1778 (11)
    #   vasabrev              Konung Gustaf den förstes registratur
    #                         1521–1525, OCR of the 1861/1864 edition (2)
    #   vasabibel-nt          the New Testament of the 1541 Bible collated
    #                         with the 1526 text, OCR of Lindqvist's 1941
    #                         edition (1)
    #   tankebok              Stockholm town court book 1626: draft, fair
    #                         copy, notarial version (3)
    #   bellman               C. M. Bellman's collected works (19)
    #   lag1734               the law of 1734: code, foreword, judges'
    #                         rules, two chapters (5)
    #   forarbeten1734        the law commission's preparatory works
    #                         1686–1736 (8 volumes)
    #
    # == Scope decision: a source of its own, not an extension of fornsvenska
    #
    # The five fsv-nysvensk* parts come from the same Fornsvenska textbanken
    # project as the held `fornsvenska`, but fornsvenska's lect claim is a
    # whole-source Old Swedish rule (every part → sv:old) and its URNs are
    # frozen; adding Early Modern parts there would break the claim. They
    # sit here with the other post-1526 Språkbanken corpora, one source per
    # language era: the stage comes per document from its date (posture
    # dates), never from the source.
    #
    # == Identity (FROZEN minting)
    #
    # Document = one <text>, urn = urn:nabu:nysvenska:<part>:<title slug>
    # (the ren/rundata ASCII slugify, -b2 belt within a part). The part
    # rides the urn because two parts digitize the same law chapter
    # ("Giftermåls balk (1734)" in fsv-nysvensklagar AND lag1734 — two
    # digitizations, both kept, the house never deduplicates). Passage =
    # one sentence, cited <paragraph>.<sentence> (upstream's sentence grain;
    # a run of sentences outside any paragraph — Bellman's page-level lines
    # — opens its own paragraph ordinal). Annotations: the opaque sentence
    # @id, Bellman's printed page, the town book's marginal heading.
    #
    # == Dating (all 59 texts dated)
    #
    # Upstream's own datefrom/dateto per text (YYYYMMDD, or a bare YYYY in
    # lag1734) → the year envelope, no class; upstream's display date rides
    # raw. Where upstream gives none:
    #   - bellman: the author's life years in the author attribute
    #     ("Bellman, Carl Michael (1740–1795)") → class composition;
    #   - lag1734 (2 undated chapters) → 1734, the law the corpus is;
    #     forarbeten1734 (vols 2, 3 undated) → 1686–1736, the span the
    #     series' own dated volumes state — both class composition.
    # vasabibel-nt carries year 1526 (the collated 1526 text) while the text
    # printed is the 1541 Bible's New Testament (upstream's description) →
    # 1526–1541, class composition; the 1941 edition year rides "edition".
    #
    # == Language, lect, kind, place
    #
    # sv on every document; posture dates — the registry's sv:old
    # [1225, 1526] / sv:early [1526, 1732] bands stage each text by its own
    # dating, post-1732 texts stay bare sv. Kind: the part folds in
    # config/kind_map.yml (fsv-nysvenskovrigt is a miscellany and makes no
    # claim). Place: only the town book names one — Stockholm, from
    # upstream's title "Stockholms stads tänkebok".
    #
    # == Coarse, declared
    #
    # vasabrev and vasabibel-nt are uncorrected OCR of printed editions:
    # the editors' matter rides inline — no markup separates it. What the
    # editions' own formulae identify is MARKED (annotation "editorial",
    # the text kept as stored; census of the two files, 2026-12-28):
    #   vasabrev      running-head  the year heads "1521 ." and "Gustaf I:s
    #                               Registr." (594)
    #                 page          a bare page number (643)
    #                 date-heading  "<Place> den <day> <Month> ." (204)
    #                 source-note   the editors' provenance and seal notes,
    #                               by their opening formula: "Efter en /
    #                               originalet / det …", "Aftryckt",
    #                               "Tryckt i", "Äfven tryckt", "Sigillet",
    #                               "Originalet", "Dateringen" (58)
    #   vasabibel-nt  introduction  Lindqvist's 1941 introduction: every
    #                               sentence before the first "Förspråk på
    #                               thet Nyia Testamentet ." (1,108)
    #                 page          ") 8 (" page markers and bare numbers (917)
    # Still unmarked: the 1861 regests (a heading in the editors' Swedish
    # before each letter, no formula of its own), Lindqvist's apparatus
    # lines and the back matter. The <w> attributes (automatic posset/lemma/lex/
    # SALDO/dependency annotation from modern-Swedish models) are not
    # ingested: a candidate set is not attestation.
    #
    # == License
    #
    # CC-BY-4.0 on every part's metadata record (github.com/spraakbanken/
    # metadata, yaml/corpus/<id>.yaml, downloads → license), read
    # 2026-12-08.
    #
    # == Reconciliation (dry parse of the eleven files, 2026-12-08)
    #
    # 59 texts upstream = 59 documents, 0 skipped; see
    # test/fixtures/nysvenska/README.md for the per-part sentence counts.
    class Nysvenska < Nabu::Adapter
      include SprakbankenShelf

      PARTS = %w[fsv-nysvenskbibel fsv-nysvenskdalin fsv-nysvenskkronikor fsv-nysvensklagar
                 fsv-nysvenskovrigt vasabrev vasabibel-nt tankebok bellman lag1734 forarbeten1734].freeze

      SPARV_KEY = "title"

      LANGUAGE = "sv"

      URN_PREFIX = "urn:nabu:nysvenska:"

      # Corpus-level dating for the texts upstream leaves undated.
      PART_DATES = {
        "lag1734" => [1734, 1734, "the law of 1734 (corpus-level: every text of lag1734 is of that law)"],
        "forarbeten1734" => [1686, 1736, "1686–1736 (corpus-level: the span the series' dated volumes state)"]
      }.freeze

      # Upstream's year is the collated 1526 text; the text printed is the
      # 1541 Bible's New Testament (the corpus description).
      DATE_OVERRIDES = {
        "vasabibel-nt" => [1526, 1541, "1526 (the collated text) – 1541 (the Bible printed)"]
      }.freeze

      PLACES = { "tankebok" => "Stockholm" }.freeze

      # The editors' matter the editions' formulae identify (class note),
      # part => [[kind, pattern] …], first match wins.
      EDITORIAL_MARKS = {
        "vasabrev" => [
          ["running-head", /\A1[45]\d\d \.\z/], ["running-head", /\AGustaf I\b/],
          ["page", /\A\d{1,3}\z/],
          ["date-heading", /\A[A-ZÅÄÖ][\p{L}-]+ den \d{1,2} [A-ZÅÄÖ]\p{L}+ \.\z/],
          ["source-note", /\AEfter (?:en|eu|on|originalet|»|det|bilag)\b/],
          ["source-note", /\A(?:Aftryckt |Tryckt i |Äfven tryckt|Sigillet|Originalet|Originalot|Dateringen)/]
        ],
        "vasabibel-nt" => [["page", /\A\) \d+ \(\z/], ["page", /\A\d{1,3}\z/]]
      }.freeze

      # The first sentence after Lindqvist's introduction (class note).
      INTRODUCTION_ENDS = { "vasabibel-nt" => "Förspråk på thet Nyia Testamentet ." }.freeze

      LIFE_YEARS = /\((\d{4})\s*[–-]\s*(\d{4})\)/

      EDITION_KEYS = %w[published publisher year].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "nysvenska",
        name: "Early Modern Swedish — Språkbanken Text's historical corpora (Vasa letters, chronicles, " \
              "Bellman, the 1734 law)",
        license: "CC-BY-4.0 (each corpus's Språkbanken metadata record, github.com/spraakbanken/metadata)",
        license_class: "attribution",
        upstream_url: SprakbankenShelf::BASE_URL,
        parser_family: "sparv"
      )

      def self.manifest
        MANIFEST
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        PARTS.each do |part|
          path = find_part(workdir, part) or next
          slugs = Hash.new(0)
          part_texts(path).each_with_index do |text, index|
            slug = self.class.slug_for(text.title)
            slugs[slug] += 1
            slug = "#{slug}-b#{slugs[slug]}" unless slugs[slug] == 1
            yield Nabu::DocumentRef.new(
              source_id: manifest.id, id: "#{URN_PREFIX}#{part}:#{slug}", path: path,
              metadata: { "part" => part, "index" => index, "title" => text.title }
            )
          end
        end
      end

      def parse(document_ref)
        part = document_ref.metadata.fetch("part")
        text = part_texts(document_ref.path).fetch(document_ref.metadata.fetch("index"))
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, title: Normalize.nfc(text.title.strip),
          canonical_path: document_ref.path, metadata: metadata(part, text)
        )
        introduction = introduction_size(part, text)
        text.sentences.each_with_index do |sentence, sequence|
          sentence_text = Normalize.nfc(sentence.text)
          mark = sequence < introduction ? "introduction" : editorial_mark(part, sentence_text)
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{sentence.citation}", language: LANGUAGE,
            text: sentence_text, annotations: annotations(sentence, mark), sequence: sequence
          )
        end
        raise ParseError, "#{document_ref.path}: #{text.title.inspect} parsed to zero sentences" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      # How many sentences of +text+ precede its introduction's end (0 when
      # the part has none or the anchor sentence is not there).
      def introduction_size(part, text)
        anchor = INTRODUCTION_ENDS[part] or return 0
        text.sentences.index { |sentence| Normalize.nfc(sentence.text) == anchor } || 0
      end

      def editorial_mark(part, text)
        EDITORIAL_MARKS.fetch(part, []).find { |_kind, pattern| text.match?(pattern) }&.first
      end

      def annotations(sentence, mark = nil)
        annotations = {}
        annotations["editorial"] = mark if mark
        annotations["sentence_id"] = sentence.id if sentence.id
        annotations["page"] = sentence.page if sentence.page
        marginal = sentence.paragraph_attrs["marginal"].to_s.strip
        annotations["marginal"] = Normalize.nfc(marginal) unless marginal.empty?
        annotations
      end

      def metadata(part, text)
        meta = { "part" => part, "facets" => { "part" => { "value" => part } } }
        date = dating(part, text)
        meta["date"] = date if date
        author = text.attrs["author"].to_s.strip
        meta["author"] = Normalize.nfc(author) unless author.empty?
        edition = text.attrs.slice(*EDITION_KEYS)
        meta["edition"] = edition unless edition.empty?
        meta["place"] = PLACES[part] if PLACES.key?(part)
        meta
      end

      def dating(part, text)
        if (override = DATE_OVERRIDES[part])
          return envelope(*override, klass: "composition")
        end

        from = SprakbankenShelf.year(text.datefrom)
        to = SprakbankenShelf.year(text.dateto)
        return envelope(from, to, text.date || "#{text.datefrom}–#{text.dateto}") if from && to

        life = LIFE_YEARS.match(text.attrs["author"].to_s)
        if life
          return envelope(Integer(life[1], 10), Integer(life[2], 10), Normalize.nfc(text.attrs["author"].strip),
                          klass: "composition")
        end

        PART_DATES[part] && envelope(*PART_DATES[part], klass: "composition")
      end

      def envelope(not_before, not_after, raw, klass: nil)
        date = { "not_before" => not_before, "not_after" => not_after, "raw" => raw }
        date["class"] = klass if klass
        date
      end
    end
  end
end
