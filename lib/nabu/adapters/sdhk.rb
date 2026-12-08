# frozen_string_literal: true

require_relative "sprakbanken_shelf"

module Nabu
  module Adapters
    # The medieval charters of Svenskt Diplomatariums huvudkartotek (SDHK,
    # the Swedish National Archives' main card index of the medieval
    # diplomas) in Språkbanken Text's edition: five Korp XML files on the
    # open download shelf, one per language — sdhk-latin (8,087 charters,
    # 832–1526), sdhk-svenska (3,592, 1208–1512), sdhk-tyska (397,
    # 1312–1424), sdhk-norska (93, 1285–1501) and sdhk-ovrigt (157, other
    # languages and bilingual charters). Texts as Riksarkivet transcribed
    # them, the editors' brackets and lacuna dots kept.
    #
    # == Identity (FROZEN minting)
    #
    # Document = one charter, urn = urn:nabu:sdhk:<SDHK number> (upstream's
    # text @id — unique across all five parts, censused 2026-12-08). Passage
    # = one sentence, cited by its ordinal in the charter (the files have no
    # paragraph layer). The opaque sentence @id rides the "sentence_id"
    # annotation.
    #
    # == Scope: four parts load, sdhk-ovrigt skips by rule
    #
    # sdhk-ovrigt is fetched (the asset stays whole) but every charter in it
    # skips at discover: 107 of its 157 charters carry no language label at
    # all (read: Latin, Swedish, Danish, later Swedish regests of lost
    # letters), the other 50 carry 16 labels, most of them two languages at
    # once ("latin + svenska (översättning)", "danska?", "svenska el.
    # danska"). No per-charter language can be read from the file, and a
    # document's language is a claim. Counted in discovery_skips with each
    # charter's label.
    #
    # == Language and lect
    #
    # Per part: lat, sv, de, no (upstream's own language_codes lat/swe/deu/
    # nor). Upstream's per-charter label rides "language_label" verbatim
    # ("svenska, översättning" marks a later Swedish translation of a Latin
    # act — 42 Swedish charters and one German; "norska?" an uncertain
    # reading).
    # Every charter is dated, so date-band inference stages them — lat:med /
    # lat:ren, sv:old, no:old (to 1350; later Norwegian charters stay bare:
    # the registry has no Middle Norwegian stage). The German part mixes
    # Middle Low German (the Hanseatic towns, most of it) and High German
    # (the Teutonic Order, the Bohemian chancery) under one label, so a
    # config/lect_overrides.yml row holds it at West Germanic rather than
    # let the de bands stage Low German as Early New High German — that row
    # machine-postures the source's lect layer (no declaration).
    #
    # == Dating and place
    #
    # Every charter carries datefrom/dateto (YYYYMMDD; a three-digit year's
    # YYYMMDD for the 9th century) → the year envelope, :structured, no
    # class (the act's own date); a translation-labelled charter's date is
    # the act's, not the text's → class composition. Upstream's display
    # date ("8340515", "84604") rides raw. The place of issue rides "place"
    # verbatim (9,092 of 12,169 loaded charters; "(Dorpat)" hedges kept).
    #
    # == Kind
    #
    # source_kind legal (config/kind_map.yml): SDHK's "brev" are the
    # diplomas of medieval Sweden — grants, sales, pledges, wills, privileges
    # and verdicts, beside missives the index files alike; upstream carries
    # no per-charter type.
    #
    # == License
    #
    # CC-BY-4.0 on each part's Språkbanken metadata record
    # (github.com/spraakbanken/metadata, yaml/corpus/sdhk-*.yaml, downloads
    # → license), read 2026-12-08; the records credit Riksarkivet's SDHK as
    # the origin.
    #
    # == Reconciliation (dry parse of the five files, 2026-12-08)
    #
    # 12,326 charters upstream = 12,169 documents + 157 skipped by rule
    # (sdhk-ovrigt). Sentence counts per part in test/fixtures/sdhk/README.md.
    class Sdhk < Nabu::Adapter
      include SprakbankenShelf

      PARTS = %w[sdhk-latin sdhk-svenska sdhk-tyska sdhk-norska sdhk-ovrigt].freeze

      LANGUAGES = { "sdhk-latin" => "lat", "sdhk-svenska" => "sv", "sdhk-tyska" => "de",
                    "sdhk-norska" => "no" }.freeze

      SKIPPED_PART = "sdhk-ovrigt"

      SPARV_KEY = "id"

      URN_PREFIX = "urn:nabu:sdhk:"

      TRANSLATION = /översättning/i

      MANIFEST = Nabu::SourceManifest.new(
        id: "sdhk",
        name: "SDHK medieval charters — Latin, Swedish, German and Norwegian (Riksarkivet via " \
              "Språkbanken Text)",
        license: "CC-BY-4.0 (each part's Språkbanken metadata record, github.com/spraakbanken/metadata; " \
                 "origin Riksarkivet's Svenskt Diplomatariums huvudkartotek)",
        license_class: "attribution",
        upstream_url: SprakbankenShelf::BASE_URL,
        parser_family: "sparv"
      )

      def self.manifest
        MANIFEST
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        LANGUAGES.each_key do |part|
          path = find_part(workdir, part) or next
          part_texts(path).each_with_index do |text, index|
            id = text.attrs.fetch("id")
            yield Nabu::DocumentRef.new(
              source_id: manifest.id, id: "#{URN_PREFIX}#{id}", path: path,
              metadata: { "part" => part, "index" => index, "sdhk" => id }
            )
          end
        end
      end

      def discovery_skips(workdir)
        path = find_part(workdir, SKIPPED_PART) or return DiscoverySkips.new
        notes = part_texts(path).map do |text|
          label = text.attrs["lang"] ? "language label #{text.attrs['lang'].inspect}" : "no language label"
          "#{SKIPPED_PART}/#{text.attrs['id']}: skipped by rule — #{SKIPPED_PART}, the other-language and " \
            "bilingual charters (#{label})"
        end
        DiscoverySkips.new(skipped_by_rule: notes.size, notes: notes)
      end

      def parse(document_ref)
        part = document_ref.metadata.fetch("part")
        language = LANGUAGES.fetch(part)
        text = part_texts(document_ref.path).fetch(document_ref.metadata.fetch("index"))
        meta = metadata(part, text)
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, title: title(text, meta),
          canonical_path: document_ref.path, metadata: meta
        )
        text.sentences.each_with_index do |sentence, sequence|
          annotations = sentence.id ? { "sentence_id" => sentence.id } : {}
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{sentence.ordinal}", language: language,
            text: Normalize.nfc(sentence.text), annotations: annotations, sequence: sequence
          )
        end
        raise ParseError, "#{document_ref.path}: SDHK #{text.attrs['id']} parsed to zero sentences" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      def metadata(part, text)
        attrs = text.attrs
        meta = { "sdhk" => attrs.fetch("id"), "part" => part, "facets" => { "part" => { "value" => part } } }
        label = attrs["lang"].to_s.strip
        meta["language_label"] = Normalize.nfc(label) unless label.empty?
        place = attrs["place"].to_s.strip
        meta["place"] = Normalize.nfc(place) unless place.empty?
        date = dating(text, translation: label.match?(TRANSLATION))
        meta["date"] = date if date
        meta
      end

      def dating(text, translation:)
        from = SprakbankenShelf.year(text.datefrom)
        to = SprakbankenShelf.year(text.dateto)
        return nil unless from && to

        date = { "not_before" => from, "not_after" => to, "raw" => text.date || "#{text.datefrom}–#{text.dateto}" }
        date["class"] = "composition" if translation
        date
      end

      def title(text, meta)
        years = [meta.dig("date", "not_before"), meta.dig("date", "not_after")].compact.uniq
        details = [years.empty? ? nil : years.join("–"), meta["place"]].compact
        suffix = details.empty? ? "" : " (#{details.join(', ')})"
        "SDHK #{text.attrs.fetch('id')}#{suffix}"
      end
    end
  end
end
