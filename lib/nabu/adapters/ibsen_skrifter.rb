# frozen_string_literal: true

require_relative "../manual_drop"
require_relative "../zip_reader"
require_relative "his_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # Henrik Ibsens skrifter — the scholarly edition of Ibsen's writings
    # (Centre for Ibsen Studies, University of Oslo; the book edition in 16
    # volumes 2005–2010, the digital edition HISe at www.ibsen.uio.no): the
    # plays, the poems and the letters in the edition's main texts
    # ("hovedtekst", the files named <id>ht.xml), encoded in the HIS dialect
    # of TEI P5 (Adapters::HisTeiParser).
    #
    # == Acquisition (ManualDrop — docs/manual/ibsen-skrifter.md)
    #
    # The edition's site serves pages and EPUBs, not its XML; the XML is
    # published as one deposit on DataverseNO (doi:10.18710/475UNT, the
    # whole HISe framework, 235.6 MB) and the main-text set arrives as one
    # archive, Corpus.zip. The archive IS the canonical asset: `nabu sync
    # ibsen-skrifter` takes it from incoming/ibsen-skrifter/, validates it
    # (zip magic + at least one Corpus/<Drama|Letters|Poems>/<id>.xml
    # member), moves it into canonical/ibsen-skrifter/ with the sha-stamped
    # `.manual-fetch.json`, and every parse reads the zip in place
    # (Nabu::ZipReader — nothing extracted, nothing materialized).
    #
    # == Grains (census of the archive as received, 2026-12-10: 54 entries)
    #
    # - Corpus/Drama/<id>ht.xml — 38 files, one play (or one version of a
    #   play: Catilina, Fru Inger, Gildet paa Solhoug, Hærmændene, Kjæmpehøien
    #   and Olaf Liljekrans come in their 1st/2nd/3rd versions, each its own
    #   file) per file. TAKEN, one document each: urn:nabu:ibsen-skrifter:<id>
    #   (the file's own id, "Noht", "PGht" — the edition's main-text ids).
    # - Corpus/Letters/B<years>ht.xml — 4 files (1844–1871, 1871–1879,
    #   1880–1889, 1890–1905) holding 2,428 letters, each a <text
    #   rend="letter" corresp="<letter id>"> keyed to the header's
    #   HIS:letterinfo. Document = ONE LETTER, urn …:<letter id>
    #   ("B18440520PL"): the letter is the unit the edition publishes and
    #   dates; the period file is a container.
    # - Corpus/Poems/Diktht.xml — 1 file: nine collections (the editors'
    #   period groups 1844–50, 1850–71, 1871–1906, Blandede Digtninger in its
    #   1850 fair copy and in first prints, the unprinted, Digte 1871 and its
    #   later additions …) holding 262 poems. Document = ONE POEM, urn
    #   …:<poem id> ("DSvanen"); a poem printed in instalments continues in
    #   further divs whose @corresp names the id and reads as one document.
    #   The collections' contents tables and the edition's title and
    #   first-line registers are the editors' apparatus: not text.
    # - Directory entries (4), Corpus/.DS_Store and the __MACOSX/ AppleDouble
    #   members (6) — macOS archive furniture, skipped by rule and counted.
    #   Any other member is unrecognized.
    #
    # Reconciliation (the whole archive through this adapter, 2026-12-10):
    # 43 content files = 38 + 4 + 1 → 38 plays + 2,428 letters + 262 poems
    # = 2,728 documents; 7 junk members skipped by rule; 0 unrecognized.
    #
    # == Passages
    #
    # urn:nabu:ibsen-skrifter:<document id>:<n>, n the block's 1-based
    # ordinal in the document (the edition carries no line or paragraph
    # numbers of its own; the file text is stable per release). A block is a
    # verse line, a paragraph, a stage direction, a heading, a cast-list
    # entry, a title-page part, a letter's dateline / salute / signature /
    # address line, Ibsen's own footnote after its host — HisTeiParser's
    # class note has the rules. Annotations: "type" (nil for l and p),
    # "act", "scene", "speaker" (the speech label as printed), "who"
    # (sp@who, the cast id), "section" (envelope / postscript / letterpart /
    # attachment), "place" (a footnote's placement).
    #
    # Declared coarseness: the critical and textual apparatus (the
    # commentary links, the editors' notes, the rejected readings and struck
    # text of the manuscripts), page and column breaks of every witness and
    # the metrical encoding (versetype/met/rhyme attributes) are dropped —
    # the reading text is the edition's main text, nothing else. Passages
    # take their document's language; the few marked quotations in another
    # language (one <foreign> in the plays, one German envelope) stay inside
    # their host.
    #
    # == Mined axes
    #
    # - Kind: metadata ibsen_kind drama / letter / poem — the archive's own
    #   three directories (config/kind_map.yml).
    # - Dates (typed upstream dates, no class):
    #   plays — the base witness (the first sourceDesc witness, the text the
    #   edition prints): its typed @when days (Norma's two instalments,
    #   1851-06-01/08) as an envelope; else the edition's base-text statement
    #   "tekstgrunnlag: 1. utg. 1866"; else the years written in the
    #   witness's date (a manuscript's "[1864/65]", "Senest 26. september
    #   1850");
    #   letters — the header's origDate: @when (day, month or year) as a
    #   one-year envelope, @notBefore/@notAfter as the window; "date_when"
    #   rides verbatim;
    #   poems — the editors' dating that closes the poem's contents-table
    #   label ("Svanen [1851]", "Langt borte [Digte, 1875]"); else the
    #   earliest dated header witness keyed to the poem (a first print's
    #   day, a manuscript's docDate — keyed by "<poem id>_<witness>" ids or
    #   a manuscript's msItem @corresp); else the collection's own imprint
    #   date (Digte, 1871); else the editors' period in the collection id
    #   ("D1871-1906ht" → 1871–1906).
    # - Places: a letter's place of writing (origPlace) is the "place" claim
    #   (title-cased from the header's capitals; "place_raw" verbatim and the
    #   edition's name-register id as "place_register_id"); a print's
    #   publication place rides "imprint_place" and a manuscript's holding
    #   library "repository"/"shelfmark" — never a place claim.
    # - Persons: a letter's "sender" and "recipient" (verbatim, with the
    #   register ids "recipient_ref").
    # - Language: the text's xml:lang — "da-no" (the edition's own tag for
    #   the Dano-Norwegian written language) as the document code, and the
    #   letters Ibsen wrote in German, French, Italian, English, Swedish,
    #   Hungarian and Danish under their ISO 639-1 codes (LANGUAGES).
    #
    # == Licence
    #
    # The edition's home page, under "Lisens" (read 2026-12-10): "Ibsens
    # tekster: CC BY-NC 4.0" (the editors' introductions: CC BY-NC-ND 4.0 —
    # not part of this archive); every file's header repeats "© cc by-nc
    # 4.0", and the DataverseNO deposit is CC BY-NC 4.0 → nc. Credit:
    # Henrik Ibsens skrifter, Universitetet i Oslo.
    class IbsenSkrifter < Nabu::Adapter
      SLUG = "ibsen-skrifter"
      ARCHIVE = "Corpus.zip"
      DEPOSIT_DOI = "https://doi.org/10.18710/475UNT"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Henrik Ibsens skrifter — Ibsen's plays, poems and letters",
        license: "CC BY-NC 4.0 — the edition's statement at https://www.ibsen.uio.no/ under " \
                 "\"Lisens\": \"Ibsens tekster: CC BY-NC 4.0\" (every file's header: \"© cc by-nc " \
                 "4.0\"; the DataverseNO deposit #{DEPOSIT_DOI}: CC BY-NC 4.0); non-commercial use " \
                 "with credit to Henrik Ibsens skrifter, Universitetet i Oslo",
        license_class: "nc",
        upstream_url: "https://www.ibsen.uio.no/",
        parser_family: "his-tei",
        credit: "Henrik Ibsens skrifter, Universitetet i Oslo (Centre for Ibsen Studies), " \
                "CC BY-NC 4.0 — www.ibsen.uio.no"
      )

      CONTENT_MEMBER = %r{\ACorpus/(Drama|Letters|Poems)/([^/]+)\.xml\z}
      JUNK_MEMBER = %r{\A__MACOSX/|(?:\A|/)\.DS_Store\z}
      KINDS = { "Drama" => "drama", "Letters" => "letter", "Poems" => "poem" }.freeze
      AUTHOR = "Henrik Ibsen"

      # The edition's xml:lang tags → the library's codes: "da-no" is kept
      # as the edition writes it (the Dano-Norwegian written language; the
      # lect posture names the registry node it awaits); the other letters'
      # ISO 639-2/B tags fold to the ISO 639-1 codes the registry anchors.
      LANGUAGES = {
        "da-no" => "da-no", "dan" => "da", "ger" => "de", "fre" => "fr", "ita" => "it",
        "eng" => "en", "swe" => "sv", "hun" => "hu"
      }.freeze
      DEFAULT_LANGUAGE = "da-no"
      # Ibsen's life, 1828–1906: the bound a letter's typed year must meet.
      LIFE = (1828..1906)

      P = HisTeiParser

      def self.manifest = MANIFEST

      # A ManualDrop source has no fetch URL to drift against; the probe
      # HEADs the edition's site for liveness only.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "henrik ibsens skrifter", zip_url: MANIFEST.upstream_url, metadata_url: nil,
          state_subdir: "", liveness_only: true
        )]
      end

      def self.drop_dir(workdir)
        File.expand_path(File.join("..", "..", "incoming", SLUG), workdir)
      end

      def self.manual_acquisition
        @manual_acquisition ||= ManualDrop::Spec.new(
          slug: SLUG,
          upstream_url: "the edition's XML deposit #{DEPOSIT_DOI} (DataverseNO, CC BY-NC 4.0; the " \
                        "edition itself is #{MANIFEST.upstream_url})",
          steps: [
            "Get the edition's main-text XML: the play files (Brht.xml, PGht.xml …), the four " \
            "letters files (B1844-1871ht.xml …) and the poems file (Diktht.xml)",
            "Pack them as Corpus.zip with the tree Corpus/Drama/, Corpus/Letters/, Corpus/Poems/ " \
            "(an archive received in that shape is dropped as received)"
          ],
          files: [
            ManualDrop::FileSpec.new(
              name: ARCHIVE,
              description: "the main-text archive: Corpus/<Drama|Letters|Poems>/<id>.xml",
              required: true, sniff: ->(path) { zip_complaint(path) }
            )
          ],
          refresh_hint: "A fresher release drops the same way; the sha pin makes an identical " \
                        "re-drop a no-op."
        )
      end

      def self.zip_complaint(path)
        reader = SourceRead.zip_file(path)
        return nil if reader.entries.any? { |e| member_class(member_name(e)) == :content }

        "no Corpus/<Drama|Letters|Poems>/<id>.xml member inside"
      rescue Nabu::ZipReader::Error => e
        "not a readable zip (#{e.message})"
      end

      # :content / :junk / :directory / :unrecognized for one member name.
      def self.member_class(name)
        return :directory if name.end_with?("/")
        return :junk if name.match?(JUNK_MEMBER)
        return :content if name.match?(CONTENT_MEMBER)

        :unrecognized
      end

      def self.member_name(entry) = entry.name.b.dup.force_encoding(Encoding::UTF_8).scrub

      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        result = Nabu::ManualDrop.sync!(
          spec: self.class.manual_acquisition, drop_dir: self.class.drop_dir(workdir),
          dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now,
                        notes: result.not_modified ? "already up to date (held manual ingest)" : nil)
      end

      # One ref per play, per letter and per poem, members in name order.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        zip = File.join(workdir, ARCHIVE)
        return unless File.file?(zip)

        content_members(zip).each do |name, entry|
          kind, stem = CONTENT_MEMBER.match(name).captures
          unit_ids(zip, kind, stem, entry).each do |id|
            block.call(Nabu::DocumentRef.new(
                         source_id: SLUG, id: "urn:nabu:#{SLUG}:#{id}", path: File.expand_path(zip),
                         metadata: { "member" => name, "kind" => KINDS.fetch(kind), "unit" => id }
                       ))
          end
        end
      end

      def discovery_skips(workdir)
        zip = File.join(workdir, ARCHIVE)
        return Nabu::Adapter::DiscoverySkips.new unless File.file?(zip)

        junk = []
        stray = []
        reader_for(zip).entries.each do |entry|
          name = self.class.member_name(entry)
          case self.class.member_class(name)
          when :junk then junk << name
          when :unrecognized then stray << name
          end
        end
        unkeyed = unkeyed_poems(zip)
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: junk.size, unrecognized: stray.size + unkeyed,
          notes: junk.map { |n| "macOS archive furniture: #{n}" } +
                 stray.map { |n| "unrecognized archive member: #{n}" } +
                 (unkeyed.zero? ? [] : ["#{unkeyed} poem div(s) with neither xml:id nor corresp"])
        )
      end

      def parse(document_ref)
        member = document_ref.metadata.fetch("member")
        id = document_ref.metadata.fetch("unit")
        xml = xml_for(document_ref.path, member)
        case document_ref.metadata.fetch("kind")
        when "drama" then drama_document(document_ref, xml)
        when "letter" then letter_document(document_ref, xml, id)
        else poem_document(document_ref, xml, id)
        end
      rescue Nabu::ZipReader::Error, Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.id}: #{e.message}"
      end

      private

      # [[name, entry], …] for the content members, sorted by name.
      def content_members(zip)
        reader_for(zip).entries.filter_map do |entry|
          name = self.class.member_name(entry)
          [name, entry] if self.class.member_class(name) == :content
        end.sort_by(&:first)
      end

      def unit_ids(zip, kind, stem, _entry)
        case kind
        when "Drama" then [stem]
        when "Letters" then P.letters(xml_for(zip, "Corpus/#{kind}/#{stem}.xml")).map(&:id)
        else P.poems(xml_for(zip, "Corpus/#{kind}/#{stem}.xml")).map(&:id)
        end
      end

      def unkeyed_poems(zip)
        content_members(zip).sum do |name, _|
          name.start_with?("Corpus/Poems/") ? P.unkeyed_poems(xml_for(zip, name)) : 0
        end
      end

      def reader_for(zip)
        @readers ||= {}
        @readers[zip] ||= SourceRead.zip_file(zip)
      end

      # The parsed member, two kept: discover and parse walk the members in
      # order, so the letters and poems files parse once per pass.
      def xml_for(zip, member)
        @xml ||= {}
        key = [zip, member]
        return @xml[key] if @xml.key?(key)

        entry = reader_for(zip).entries.find { |e| self.class.member_name(e) == member } or
          raise Nabu::ParseError, "#{member}: vanished between discover and parse"
        text = SourceRead.utf8_member(reader_for(zip), entry, label: zip)
        @xml.shift while @xml.size >= 2
        @xml[key] = P.load(text, label: member)
      end

      def language_of(xml_lang)
        LANGUAGES.fetch(xml_lang.to_s, DEFAULT_LANGUAGE)
      end

      # -- plays ------------------------------------------------------------

      def drama_document(ref, xml)
        text = xml.at_xpath("/t:TEI/t:text", P::NS)
        language = language_of(text["xml:lang"])
        witness = xml.xpath("//t:sourceDesc/t:p/*[not(self::t:listBibl)] | //t:sourceDesc/*[not(self::t:p)]",
                            P::NS).first
        header = ->(path) { xml.at_xpath(path, P::NS)&.then { |n| P.collapse(n.text) } }
        title = header["//t:titleStmt/t:title[@level='a'][@type='main']"]
        base_text = header["//t:titleStmt/t:title[@level='s'][@type='sub']"]
        metadata = {
          "ibsen_kind" => "drama", "his_id" => ref.metadata["unit"], "xml_lang" => text["xml:lang"],
          "work_title" => title,
          "edition_volume" => header["//t:titleStmt/t:title[@level='s'][@type='main']"],
          "base_text" => base_text,
          "witness_id" => witness&.[]("xml:id"),
          "witness_edition" => witness&.at_xpath(".//t:edition", P::NS)&.then { P.collapse(_1.text) },
          "publisher" => witness&.at_xpath(".//t:publisher", P::NS)&.then { P.collapse(_1.text) },
          "imprint_place" => witness&.at_xpath(".//t:pubPlace", P::NS)&.then { P.collapse(_1.text) },
          "repository" => witness&.at_xpath(".//t:msIdentifier/t:repository", P::NS)&.then { P.collapse(_1.text) },
          "shelfmark" => witness&.at_xpath(".//t:msIdentifier/t:idno", P::NS)&.then { P.collapse(_1.text) },
          "date" => drama_date(witness, base_text)
        }
        build(ref, language, "#{AUTHOR}, #{title}", metadata, P.blocks(text))
      end

      def drama_date(witness, base_text)
        if witness
          typed = witness.xpath(".//t:date | .//t:docDate | .//t:origDate", P::NS)
                         .flat_map { |d| %w[when notBefore notAfter].filter_map { |a| d[a] } }
          years = typed.filter_map { |value| P.year_of(value) }
          return envelope(years, "base text #{typed.uniq.join(', ')}") unless years.empty?
        end
        if (year = base_text.to_s[/utg\.?\s*(\d{4})/, 1])
          return envelope([year.to_i], "base text: #{base_text}")
        end
        return nil unless witness

        _, text_years = P.witness_years(witness)
        dates = witness.xpath(".//t:date | .//t:docDate", P::NS).map { |d| P.collapse(d.text) }
        envelope(text_years, "base witness #{dates.join('; ')}")
      end

      # -- letters ----------------------------------------------------------

      def letter_document(ref, xml, id)
        letter = units(ref, xml) { P.letters(xml) }[id] or
          raise Nabu::ParseError, "#{ref.id}: letter vanished between discover and parse"
        data = letter_info(ref, xml)[id] || {}
        place = data["place"]
        metadata = {
          "ibsen_kind" => "letter", "his_id" => id, "xml_lang" => letter.xml_lang,
          "letters_file" => ref.metadata["member"],
          "sender" => data["senders"], "recipient" => data["recipients"],
          "recipient_ref" => data["recipient_refs"],
          "date_when" => data["date_when"], "date_text" => data["date_text"],
          "date" => letter_date(data), "date_rejected" => rejected_letter_date(data),
          "place" => place && title_case(place), "place_raw" => place,
          "place_register_id" => data["place_ref"],
          "repository" => data["repository"], "shelfmark" => data["shelfmark"]
        }
        build(ref, language_of(letter.xml_lang), letter_title(data), metadata, P.blocks(letter.node))
      end

      def letter_info(ref, xml)
        @letter_info ||= {}
        key = [ref.path, ref.metadata["member"]]
        @letter_info.delete(@letter_info.keys.first) while @letter_info.size >= 2 && !@letter_info.key?(key)
        @letter_info[key] ||= P.letter_info(xml)
      end

      # A typed year outside Ibsen's life (LIFE) is an upstream slip
      # (B18910226PeHa's when="1991-02-26" under "26. februar 1891"): the
      # typed value is rejected (kept raw as date_rejected, see
      # #rejected_letter_date) and the year the header writes in words
      # answers instead when it falls inside the life.
      def letter_date(data)
        when_ = data["date_when"]
        from = data["date_not_before"]
        to = data["date_not_after"]
        if (rejected = rejected_letter_date(data))
          written = P.text_years(data["date_text"]).select { |year| LIFE.cover?(year) }
          return envelope(written, "#{data['date_text']} (typed #{rejected} rejected)")
        end
        if when_ && (year = P.year_of(when_))
          return { "not_before" => year, "not_after" => year, "raw" => "#{data['date_text']} (#{when_})" }
        end
        return nil unless P.year_of(from) || P.year_of(to)

        { "not_before" => P.year_of(from) || P.year_of(to), "not_after" => P.year_of(to) || P.year_of(from),
          "raw" => "#{data['date_text']} (#{[from, to].compact.join(' – ')})" }
      end

      # The typed origDate values joined, when any year falls outside LIFE.
      def rejected_letter_date(data)
        typed = [data["date_when"], data["date_not_before"], data["date_not_after"]].compact
        return nil if typed.all? { |value| LIFE.cover?(P.year_of(value).to_i) }

        typed.join(" – ")
      end

      def letter_title(data)
        senders = Array(data["senders"]).map { |n| title_case(n) }
        recipients = Array(data["recipients"]).map { |n| title_case(n) }
        from = senders.empty? ? AUTHOR : senders.join(" and ")
        head = recipients.empty? ? "Letter from #{from}" : "#{from} to #{recipients.join(' and ')}"
        [head, data["date_text"]].compact.reject(&:empty?).join(", ")
      end

      # "POUL LIEUNGH" → "Poul Lieungh" (the header writes names and places
      # in capitals; the raw value rides beside it).
      def title_case(name)
        name.split(/(?<=[\s\-(.])/).map { |part| part.sub(/\p{L}+/, &:capitalize) }.join
      end

      # -- poems ------------------------------------------------------------

      def poem_document(ref, xml, id)
        poem = units(ref, xml) { P.poems(xml) }[id] or
          raise Nabu::ParseError, "#{ref.id}: poem vanished between discover and parse"
        collection = poem.collection
        label = P.contents_label(collection, id)
        witnesses = P.witnesses(xml, id)
        head = poem.divs.first.at_xpath("./t:head", P::NS)
        title = head ? P.collapse(P.blocks(head).map(&:text).join(" ")) : label.to_s.sub(/\s*\[[^\]]*\]\z/, "")
        metadata = {
          "ibsen_kind" => "poem", "his_id" => id, "xml_lang" => poem.xml_lang,
          "poem_title" => title, "collection" => collection["xml:id"],
          "collection_title" => collection_title(collection), "contents_label" => label,
          "instalments" => (poem.divs.size if poem.divs.size > 1),
          "witnesses" => witnesses.filter_map { |w| w["xml:id"] },
          "date" => poem_date(witnesses, label, collection)
        }
        build(ref, language_of(poem.xml_lang), "#{AUTHOR}, #{title}", metadata, P.blocks(poem.divs))
      end

      def collection_title(collection)
        part = collection.at_xpath("./t:front/t:titlePage//t:titlePart[@type='main']", P::NS)
        part && P.collapse(P.blocks(part).map(&:text).join(" "))
      end

      def poem_date(witnesses, label, collection)
        # The editors' own dating closes their contents-table label
        # ("Svanen [1851]", "Prolog [ved … julen 1855]", "Langt borte
        # [Digte, 1875]") — it ranks first: a posthumous first print (the
        # 1909 Efterladte Skrifter) must not date a poem of the 1850s.
        bracket = label.to_s[/\[([^\[\]]*)\]\z/, 1]
        bracket_years = P.text_years(bracket)
        return envelope(bracket_years, "contents table #{label}") unless bracket_years.empty?

        years = witnesses.flat_map do |witness|
          typed, written = P.witness_years(witness)
          typed.empty? ? written : typed
        end
        return envelope([years.min], "earliest dated witness #{years.min}") unless years.empty?

        imprint = collection.at_xpath("./t:front//h:hisDocImprint/t:date", P::NS)
        if imprint && !(imprint_years = P.text_years(imprint.text)).empty?
          return envelope(imprint_years, "collection imprint #{P.collapse(imprint.text)}")
        end

        period = collection["xml:id"].to_s.match(/\AD(\d{4})-(\d{2,4})ht\z/)
        return nil unless period

        envelope(P.text_years("#{period[1]}-#{period[2]}"), "collection period #{collection['xml:id']}")
      end

      # -- shared -----------------------------------------------------------

      # {id => unit} of one letters or poems member, enumerated once per
      # parsed member (the memo follows the two-member parse cache).
      def units(ref, xml)
        @units ||= {}
        key = [ref.path, ref.metadata["member"]]
        @units.delete(@units.keys.first) while @units.size >= 2 && !@units.key?(key)
        cached = @units[key]
        return cached[1] if cached && cached[0].equal?(xml)

        @units[key] = [xml, yield.to_h { |unit| [unit.id, unit] }]
        @units[key][1]
      end

      def envelope(years, raw)
        return nil if years.empty?

        { "not_before" => years.min, "not_after" => years.max, "raw" => raw }
      end

      def build(ref, language, title, metadata, blocks)
        document = Nabu::Document.new(
          urn: ref.id, language: language, title: title, canonical_path: ref.path,
          metadata: metadata.reject { |_, v| v.nil? || v == "" || v == [] }
        )
        raise Nabu::DocumentSkipped, "#{ref.id}: no reading text" if blocks.empty?

        blocks.each_with_index do |block, index|
          annotations = { "type" => block.type }.merge(block.context.transform_keys(&:to_s))
          document << Nabu::Passage.new(
            urn: "#{ref.id}:#{index + 1}", language: language,
            text: SourceRead.nfc(block.text, language: language, source: SLUG),
            sequence: index + 1, annotations: annotations.compact
          )
        end
        document
      end
    end
  end
end
