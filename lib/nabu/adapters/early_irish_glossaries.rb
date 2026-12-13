# frozen_string_literal: true

require "digest"
require "nokogiri"

module Nabu
  module Adapters
    # The Early Irish Glossaries Database — the TEI archive of Paul Russell,
    # Pádraic Moran and Sharon Arbuthnot's Early Irish Glossaries Project
    # (Cambridge, 2006–2009; database version 3.3, 2023), deposited on Zenodo
    # as "Early Irish Glossaries Database: XML archive" (doi
    # 10.5281/zenodo.8262354, 2023-08-18, CC BY 4.0). The medieval Irish
    # glossaries — Sanas Cormaic (Cormac's Glossary), O'Mulconry's Glossary
    # (De origine scoticae linguae), Dúil Dromma Cetta and the shorter Loman
    # and Irsan — "compiled from the seventh or eighth century onwards", each
    # transcribed from its manuscript versions.
    #
    # == Canonical artifact and grains
    #
    # Eighteen TEI files, one per manuscript version (upstream's texts page:
    # "five texts, with 18 manuscript versions in total"), each FileFetched
    # from its Zenodo file URL into its own folder (<siglum>/<siglum>.xml)
    # and sha256-PINNED (the deposit is immutable; a new version is a
    # re-pin decision). Upstream also serves PDF renderings in a separate
    # Zenodo archive and the same XML on the project site — the PDFs are a
    # rendering of the same text and are not taken; no grain inside the TEI
    # is rejected.
    #
    # == Document and passage
    #
    # Document = one glossary version, urn:nabu:early-irish-glossaries:<siglum>
    # (the root div's xml:id — Y, H1a, H1b, K, B, L, La, M, D1–D4,
    # OM1–OM4, Loman, Irsan). Passage = one entry (<p xml:id="Y.1234">,
    # headword + explanation), urn <document>:<entry number> — the xml:id
    # minus its siglum: "Y.1234" → …:Y:1234, Y's additional entries
    # "YAdd.1301" → …:Y:Add.1301, upstream's inserted and joint numbers
    # verbatim ("Y.292a", "OM2.5-6", "OM1.632.1"). Entries ride in file
    # order (Y interleaves its additions). The annotation "citation" gives
    # the reader's form: "Corm. Y 1234" for Sanas Cormaic, "O'Mulc. OM1 12"
    # for O'Mulconry, the bare siglum for the rest ("D1 44", "Loman 3") —
    # the numbering is the database's own; whether it matches a printed
    # edition's (Meyer's for Y, Stokes's for OM1) is not stated upstream.
    #
    # == Text
    #
    # The entry as the TEI reads it, markup rendered: <w>, <add>, <ex>,
    # <corr>, <unclear>, <sic>, <i> inline; <supplied> in ⟨…⟩, a scribal
    # <del> in ⟦…⟧ (the stgall-priscian marks); every <gap> as […] with its
    # extent and reason in "gaps"; <note> (the editors' English) leaves the
    # text for "notes"; <cb n="…"> (manuscript column/page breaks) rides
    # "column_breaks"; <lb/> and <space/> are whitespace. Upstream's ao
    # ligature is a DTD entity whose replacement text is a placeholder
    # ("AO-LIG", "ÁO-LIG"); it renders as the letter it names, ꜵ (U+A735)
    # and ꜵ́ — the only character substitution made.
    #
    # == Tokens (gold — the project's own hand mark-up)
    #
    # Every <w> outside a note becomes a token {form, lang}; a headword
    # (<w type="hw">) adds "headword" => true and its @lemma — the
    # project's normalized (eDIL-style) headword, a homonym index split off
    # ("adrad 1" → lemma adrad, homonym 1). Word languages map upstream's
    # langUsage declarations: unmarked words are Irish (sga); lat, grc, non
    # keep their codes; "heb" (Hebrew in Latin script) → hbo; "cym" (Welsh
    # or Brittonic) → cym; "eng", declared "Old English", → ang; the private
    # "qpi", declared "Pictish", → xpi. No part of speech or morphology is
    # marked.
    #
    # == Language
    #
    # Documents sga: upstream's langUsage says "Irish (mostly Old and
    # Middle)"; sga is the registry's parent of mga, the coarsest node
    # covering both — the late manuscripts' spellings ride the text
    # verbatim. A passage whose every word is marked Latin (O'Mulconry's
    # Latin prologue) is lat.
    #
    # == Dating and places
    #
    # Composition class, upstream's own statement ("compiled from the
    # seventh or eighth century onwards") → not_before 600, open-ended. The
    # TEI carries no manuscript dates, so the witnesses' copying dates are
    # not minted. The msIdentifier names only the holding library (Dublin,
    # Oxford, London — present locations, metadata "repository"); no
    # origin is stated.
    #
    # == Upstream defects (as served)
    #
    # H1a.xml's title reads "version H1b" — the siglum comes from the root
    # div, the upstream title rides "title_upstream". Y's msIdentifier names
    # TCD 1337 (H.3.18) where the texts page gives the Yellow Book of Lecan
    # as TCD 1318 (H.2.16); the TEI is carried verbatim. No entry carries
    # @corresp — the cross-version concordance lives in the site's
    # database, not in the archive, so no passage links are minted.
    #
    # == Counts (dry parse of the full archive, 2026-12-13)
    #
    # 18 documents / 9,825 entries (Y 1,300 · H1a 1,244 · H1b 1,336 · K
    # 1,309 · B 694 · L 20 · La 220 · M 650 · D1 646 · D2 374 · D3 74 · D4
    # 95 · OM1 879 · OM2 133 · OM3 270 · OM4 114 · Loman 235 · Irsan 232; sga
    # 9,822 · lat 3; 73,617 tokens, 9,818 headwords with a lemma).
    # Upstream: "a shorter version (c. 700 entries) and a longer version
    # (c. 1300 entries)" of Sanas Cormaic — B 694, Y 1,300; H1a/H1b/K
    # (3,889 entries) are headword-only by upstream's design ("at present
    # headwords only are given for H¹a, H¹b and K").
    class EarlyIrishGlossaries < Nabu::Adapter
      RECORD_URL = "https://zenodo.org/records/8262354"
      URN_PREFIX = "urn:nabu:early-irish-glossaries:"

      # siglum => citation prefix (nil: the siglum alone), in the database's
      # own order (texts page: longest version of each text first).
      VERSIONS = {
        "Y" => "Corm.", "H1a" => "Corm.", "H1b" => "Corm.", "K" => "Corm.",
        "B" => "Corm.", "L" => "Corm.", "La" => "Corm.", "M" => "Corm.",
        "D1" => nil, "D2" => nil, "D3" => nil, "D4" => nil,
        "OM1" => "O'Mulc.", "OM2" => "O'Mulc.", "OM3" => "O'Mulc.", "OM4" => "O'Mulc.",
        "Loman" => nil, "Irsan" => nil
      }.freeze

      # sha256 of each file as deposited (Zenodo md5s verified), 2026-12-13.
      PINS = {
        "Y" => "522ed71257772bfd2417039bc0d03be7ee10099926cdfef71e4bdf71d0d215d7",
        "H1a" => "827faad6a52ef3ab96abc1bd975bfeb1de04871ea57a0651fdeeee8ca585c7bb",
        "H1b" => "082af1bf464ec83b6369eada489ddeace1252909bf12e4052888a8a3be02e303",
        "K" => "6dbafe37638ba3880b74e1988cce24a6cafb578bb6811bd33a9b946b224d26f2",
        "B" => "ae3ef66dc0fc40a46152da05d7016e5a68ceb151e4bca6d53080451ed1edfc57",
        "L" => "25e04ae53095ba87d2a80585f4f980e6663dbfd7133bf3d6f2547c9bbaf03ca5",
        "La" => "ede867bc9c24be1d4c99d29569354cc963041dc0f4f40827ace19c5ebb4612a7",
        "M" => "2ab51882832d1c9a7136c3a3502ed358cffca15c490891072fdd97eb42a149b8",
        "D1" => "bc499b3a3c87521e6c12ec60b1dd63830df433d5f77ceb97d6d973e968a98413",
        "D2" => "a4a5dbb262bf5557008979231e4d3419913500510aadb7573a725963546fcadc",
        "D3" => "f32cdd2c173240e55db58bb02f2ec6f117d26384739104d671683575c1af6237",
        "D4" => "26cfc9153e8cb698ffe64db0fdc9cd6e427832b447e70427271c5ed6904655dd",
        "OM1" => "7bf97affcf8ec4c4c80d00769b7055fef602cf35ea9e1a8a47bb05b93ec7f8e6",
        "OM2" => "4d2e5c28b68a9be49f940fc437e5b2f303d3cb9b63225385d84e9e541fb6d424",
        "OM3" => "5ce50e8a157f186deeb4d2abf535b0916c872febe0ae3d96b4ed3ebe5f0cfa3f",
        "OM4" => "d2cc4584b7207ad13be4029094bd0a4f38490d2692fd3233cbfcbd824e84848a",
        "Loman" => "5c8460a4b912f8fed475bfb16d1e4b6d989e082597f23384ed37200926891675",
        "Irsan" => "d1c52e8b050acf97479fa6ebc86b6cf330fb7c8fcbb9801a28792dfa4084f72b"
      }.freeze

      # The three longer-version witnesses upstream gives headwords only.
      SAMPLED = %w[H1a H1b K].freeze

      IRISH = "sga"
      LATIN = "lat"
      SCRIPT = "Latn"
      # upstream @xml:lang → house code (the langUsage declarations).
      WORD_LANGUAGES = { "lat" => "lat", "grc" => "grc", "non" => "non", "heb" => "hbo", "cym" => "cym",
                         "eng" => "ang", "qpi" => "xpi" }.freeze
      # The DTD entities' placeholder replacement texts → the ao ligature.
      AO_LIGATURE = { "ÁO-LIG" => "ꜵ́", "AO-LIG" => "ꜵ" }.freeze
      HOMONYM = /\A(.+?)\s+(\d+)\z/

      DATE = {
        "not_before" => 600, "not_after" => nil, "class" => "composition",
        "raw" => "compiled from the seventh or eighth century onwards (upstream: \"These inter-related texts, " \
                 "compiled from the seventh or eighth century onwards, comprise several thousand headwords\")"
      }.freeze
      EDITION = "Paul Russell, Pádraic Moran, Sharon Arbuthnot, Early Irish Glossaries Database, version 3.3 " \
                "(2023), www.asnc.cam.ac.uk/irishglossaries/ — XML archive, Zenodo doi 10.5281/zenodo.8262354"

      MANIFEST = Nabu::SourceManifest.new(
        id: "early-irish-glossaries",
        name: "Early Irish Glossaries Database — XML archive (Russell, Moran, Arbuthnot; Zenodo 8262354)",
        license: "CC BY 4.0 (Zenodo record 8262354 license field cc-by-4.0); the project's downloads page: " \
                 "\"Any use of the text should be appropriately acknowledged.\" Credit: Paul Russell, Pádraic " \
                 "Moran, Sharon Arbuthnot, Early Irish Glossaries Database, version 3.3 (2023), " \
                 "doi:10.5281/zenodo.8262354.",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "eig-tei"
      )

      def self.manifest = MANIFEST

      def self.file_url(siglum) = "https://zenodo.org/api/records/8262354/files/#{siglum}.xml/content"

      # One HEAD per version file against its own folder's FileFetch state;
      # the sha256 pins are the real drift guard.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        VERSIONS.keys.map do |siglum|
          Nabu::Adapter::HttpProbeTarget.new(label: "#{siglum}.xml", zip_url: file_url(siglum), metadata_url: nil,
                                             state_subdir: siglum, state_file: Nabu::FileFetch::STATE_FILE)
        end
      end

      # +versions+/+pins+ exist for the WebMock'd fetch tests.
      def initialize(versions: VERSIONS.keys, pins: PINS)
        super()
        @versions = versions
        @pins = pins
      end

      # One DocumentRef per version file present (<siglum>/<siglum>.xml as
      # fetched, or <siglum>.xml flat), in the database's order.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        VERSIONS.each_key do |siglum|
          path = [File.join(workdir, siglum, "#{siglum}.xml"), File.join(workdir, "#{siglum}.xml")]
                 .find { |candidate| File.file?(candidate) } or next
          yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{siglum}",
                                      path: File.expand_path(path), metadata: { "siglum" => siglum })
        end
      end

      def parse(document_ref)
        siglum = document_ref.metadata.fetch("siglum")
        tei = Nokogiri::XML(SourceRead.utf8_file(document_ref.path, label: "early-irish-glossaries"), &:noent)
        tei.remove_namespaces!
        div = tei.at_xpath("//text/body/div") or raise Nabu::ParseError, "#{document_ref.path}: no body div"
        unless div["id"] == siglum
          raise Nabu::ParseError, "#{document_ref.path}: root div #{div['id'].inspect} is not #{siglum}"
        end

        build_document(tei, div, siglum: siglum, urn: document_ref.id, path: document_ref.path)
      end

      # Every version two-phase (the open-etruscan choreography): all
      # prepare with the tree untouched, the pins verify, the breaker sees
      # the combined doomed set, then all complete.
      def fetch(workdir, progress: nil, force: false)
        fetches = @versions.to_h do |siglum|
          [siglum, Nabu::FileFetch.new(url: self.class.file_url(siglum), dir: File.join(workdir, siglum),
                                       filename: "#{siglum}.xml",
                                       attic_dir: File.join(workdir, ATTIC_DIRNAME, siglum), progress: progress)]
        end
        fetches.each_value(&:prepare!)
        verify_pins!(fetches)
        guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
        fetches.each_value(&:complete!)
        combined = Digest::SHA256.hexdigest(fetches.map { |siglum, fetch| "#{siglum} #{fetch.sha}\n" }.join)
        FetchReport.new(sha: combined, fetched_at: Time.now,
                        notes: [attic_notes(fetches.values.flat_map(&:atticked))].compact)
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "early-irish-glossaries fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pins!(fetches)
        fetches.each do |siglum, fetch|
          expected = @pins.fetch(siglum)
          next if fetch.sha == expected

          raise Nabu::FetchError,
                "early-irish-glossaries: #{siglum}.xml drifted — fetched sha256 #{fetch.sha} != pinned " \
                "#{expected}; the deposit is frozen (Zenodo 8262354) — review upstream and re-pin (owner decision)"
        end
      end

      # -- document ------------------------------------------------------------

      def build_document(tei, div, siglum:, urn:, path:)
        upstream_title = text_of(tei.at_xpath("//titleStmt/title"))
        glossary = upstream_title.sub(/,\s*version\s+\S+\z/, "")
        title = glossary == siglum ? siglum : "#{glossary}, version #{siglum}"
        document = Document.new(urn: urn, language: IRISH, title: Normalize.nfc(title), canonical_path: path,
                                metadata: document_metadata(tei, siglum, glossary, title, upstream_title))
        div.xpath("p").each_with_index do |entry, sequence|
          document << entry_passage(entry, siglum: siglum, urn: urn, sequence: sequence)
        end
        document
      end

      def document_metadata(tei, siglum, glossary, title, upstream_title)
        ms = tei.at_xpath("//sourceDesc/msDesc/msIdentifier")
        parts = %w[settlement repository idno msName].map { |tag| text_of(ms&.at_xpath(tag)) }
        meta = { "siglum" => siglum, "glossary" => glossary,
                 "manuscript" => parts.reject(&:empty?).join(", "),
                 "repository" => parts.first(2).reject(&:empty?).join(", "),
                 "shelfmark" => parts[2], "date" => DATE.dup, "script" => SCRIPT, "edition" => EDITION }
        meta["ms_name"] = parts[3] unless parts[3].empty?
        bibl = text_of(tei.at_xpath("//sourceDesc/bibl"))
        meta["printed_edition"] = bibl unless bibl.empty?
        meta["title_upstream"] = upstream_title unless upstream_title == title
        meta["sampled"] = true if SAMPLED.include?(siglum)
        meta.transform_values { |value| value.is_a?(String) ? Normalize.nfc(value) : value }
      end

      # -- one entry -------------------------------------------------------------

      def entry_passage(entry, siglum:, urn:, sequence:)
        id = entry["id"].to_s
        number = id.delete_prefix(siglum).delete_prefix(".")
        raise Nabu::ParseError, "entry #{id.inspect} outside version #{siglum}" if number.empty? || number == id

        collected = { gaps: [], notes: [], breaks: [] }
        text = squeeze(render(entry, collected))
        raise Nabu::ParseError, "entry #{id}: renders to empty text" if text.empty?

        tokens = entry.xpath(".//w[not(ancestor::note)]").filter_map { |word| token(word) }
        annotations = entry_annotations(id, siglum, tokens, collected)
        Passage.new(urn: "#{urn}:#{number}", language: language_of(tokens), text: Normalize.nfc(text),
                    annotations: annotations, sequence: sequence)
      end

      def entry_annotations(id, siglum, tokens, collected)
        prefix = VERSIONS[siglum]
        notes = { "entry_id" => id, "citation" => [prefix, id.sub(".", " ")].compact.join(" ") }
        headwords = tokens.select { |token| token["headword"] }.map { |token| token["form"] }
        notes["headwords"] = headwords unless headwords.empty?
        notes["gaps"] = collected[:gaps] unless collected[:gaps].empty?
        notes["notes"] = collected[:notes] unless collected[:notes].empty?
        notes["column_breaks"] = collected[:breaks] unless collected[:breaks].empty?
        notes["tokens"] = tokens unless tokens.empty?
        deep_nfc(notes)
      end

      # lat only when every word is marked Latin; otherwise Irish.
      def language_of(tokens)
        !tokens.empty? && tokens.all? { |token| token["lang"] == LATIN } ? LATIN : IRISH
      end

      def token(word)
        form = squeeze(plain(word))
        return nil if form.empty?

        token = { "form" => form }
        lemma = word["lemma"].to_s.strip
        unless lemma.empty?
          if (match = HOMONYM.match(lemma))
            token["lemma"] = match[1]
            token["homonym"] = match[2]
          else
            token["lemma"] = lemma
          end
        end
        token["lang"] = word_language(word)
        token["headword"] = true if word["type"] == "hw"
        token
      end

      def word_language(word)
        code = word["lang"].to_s.strip
        return IRISH if code.empty?

        WORD_LANGUAGES.fetch(code) { raise Nabu::ParseError, "unmapped word language #{code.inspect}" }
      end

      # -- markup rendering --------------------------------------------------------

      def render(node, collected)
        node.children.map do |child|
          next ao(child.text) if child.text?
          next "" unless child.element?

          case child.name
          when "supplied" then "⟨#{render(child, collected)}⟩"
          when "del" then "⟦#{render(child, collected)}⟧"
          when "gap"
            collected[:gaps] << [child["extent"], ("(#{child['reason']})" if child["reason"])].compact.join(" ")
            "[…]"
          when "note"
            collected[:notes] << squeeze(plain(child))
            " "
          when "cb"
            collected[:breaks] << child["n"].to_s
            " "
          when "lb", "space" then " "
          else render(child, collected)
          end
        end.join
      end

      # A word's plain letters: deletions and gaps drop, everything else
      # unwraps.
      def plain(node)
        node.children.map do |child|
          next ao(child.text) if child.text?
          next "" unless child.element?
          next "" if %w[del gap note].include?(child.name)
          next " " if %w[cb lb space].include?(child.name)

          plain(child)
        end.join
      end

      def ao(text) = AO_LIGATURE.reduce(text) { |acc, (placeholder, letter)| acc.gsub(placeholder, letter) }

      def squeeze(text) = text.gsub(/\s+/, " ").strip

      def text_of(node) = node ? squeeze(node.text) : ""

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
