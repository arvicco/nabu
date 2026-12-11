# frozen_string_literal: true

require "json"
require "nokogiri"

require_relative "ambuda_tei_parser"

module Nabu
  module Adapters
    # Ambuda (ambuda.org) — the volunteer-run online Sanskrit library: its
    # TEI export of every text in the library (ambuda-xml.zip, 344 TEI files
    # + metadata.json, the 2026-05-12 build), read through the ambuda-tei
    # family (the grain, citation and layer rules live on the parser's class
    # note); the adapter owns identity, the licence law, header + catalogue
    # mining, and the fetch.
    #
    # == Delivery grains (the downloads page, ambuda.org/texts/downloads/)
    #
    # - ambuda-xml.zip (7,749,659 B) — TAKEN: one TEI file per text, the
    #   export every other format is derived from, with metadata.json (the
    #   catalogue: author, collections, source edition, licence, proofing
    #   status, parent text) inside it.
    # - ambuda-text.zip — the plain-text twin "derived by transforming our
    #   XML files": rejected (a lossy rendering of the same bytes).
    # - metadata.json — the same file the xml zip carries: read from there.
    # - tei-headers.xml — the headers alone, one teiCorpus: rejected (the
    #   full files carry them).
    # - the per-text reader pages, PDF and EPUB exports: rejected (renderings).
    # The GitHub organization (github.com/ambuda-org) holds the application
    # code and 2022 seed snapshots (texts/, gretil/, dcs/ — the DCS parse
    # data Ambuda once showed, held here through the dcs source), not the
    # current library: the zip is the bulk route.
    #
    # Rejected grains pinned in the fixture tree count as skipped by rule
    # (*.txt twins, tei-headers.xml); so do the texts in another language
    # than Sanskrit — the two Hindi documents of the build, a modern Hindi
    # translation of the Rāmarakṣā hymn and Devadatta Śāstrī's Hindi
    # commentary on Kṣemendra's Cārucaryā (modern-language apparatus, not
    # the library's Sanskrit text). Reconciliation (2026-12-11): the zip
    # holds 344 TEI files, metadata.json lists 344 texts (341 Sanskrit by
    # its language field + one whose field carries the author's name — the
    # TEI says sa), so 342 documents + 2 skipped by rule = 344; the site's
    # "341 texts" is the language field's count.
    #
    # == Identity
    #
    # urn:nabu:ambuda:<slug> — the file stem, which is Ambuda's own text
    # slug (the TEI's <text xml:id>, the website path /texts/<slug>, the
    # metadata.json key).
    #
    # == The licence law (per text)
    #
    # 1. The file's own <licence target> wins: the three GRETIL-converted
    #    files keep GRETIL's CC BY-NC-SA 4.0 → nc.
    # 2. Else the file's <availability> or the catalogue's license field
    #    names CC0 1.0 → open (Ambuda's proofed texts: "Distributed by
    #    Ambuda under a Creative Commons CC0 1.0 Universal Licence").
    # 3. Else the site's statement (the downloads page: "Generally, any text
    #    that provides a non-null source is in the public domain") — the
    #    texts are pre-modern Sanskrit, admitted with credit to Ambuda: the
    #    source class, attribution.
    #
    # == Mined (aggressive-mining policy)
    #
    # Catalogue + header: author (the catalogue's, else the header's),
    # collections (Ambuda's shelf slugs → config/kind_map.yml), the print
    # edition (sourceDesc bibl, else the catalogue's source record; the
    # print year stays inside the edition string — no composition date
    # exists in the asset), proofing status (p0 = unproofed OCR, marked),
    # provenance note, the digitizer (principal), the commented text
    # (parent_slug → commentary_on). No composition date, no place field.
    class Ambuda < Nabu::Adapter
      SLUG = "ambuda"
      ZIP_URL = "https://ambuda.org/texts/downloads/ambuda-xml.zip"
      METADATA_FILE = "metadata.json"
      # Workdir entries that are not export members (see #entries).
      FURNITURE = [METADATA_FILE, "README.md", "manifest.yml"].freeze
      URN_PREFIX = "urn:nabu:ambuda:"
      LANGUAGE = "san-Deva"
      SANSKRIT = "sa"
      HEADERS_FILE = "tei-headers.xml"
      TODO = /\ATODO\b/
      LANGUAGE_TAG = /\A[a-z]{2,3}(?:-|\z)/
      PROOFING = { "p0" => "unproofed", "p1" => "proofed once", "p2" => "proofed twice" }.freeze
      SITE_STATEMENT = "Generally, any text that provides a non-null source is in the public domain. " \
                       "(ambuda.org/texts/downloads/)"
      CC0 = /CC0/

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Ambuda — the online Sanskrit library (TEI export)",
        license: "Per text: CC0 1.0 where Ambuda states it (its proofed texts: \"Distributed by Ambuda under " \
                 "a Creative Commons CC0 1.0 Universal Licence\"); the three GRETIL-converted files keep " \
                 "GRETIL's CC BY-NC-SA 4.0; the rest under the site's statement \"Generally, any text that " \
                 "provides a non-null source is in the public domain\" — pre-modern Sanskrit texts, public " \
                 "domain, admitted with credit to Ambuda (ambuda.org)",
        license_class: "attribution",
        upstream_url: "https://ambuda.org/texts/downloads/",
        parser_family: "ambuda-tei",
        credit: "Ambuda (ambuda.org) — digitization and proofreading by its volunteers"
      )

      def self.manifest = MANIFEST

      # Parallel replay (audited): #parse streams one TEI file through a
      # fresh parser; discover's catalogue read rides the ref metadata.
      def self.parallel_parse? = true

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "ambuda-xml.zip", zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        scan(workdir).fetch(:refs).each(&block)
      end

      def discovery_skips(workdir)
        result = scan(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: result.fetch(:skipped).size,
                                          unrecognized: result.fetch(:unrecognized).size,
                                          notes: result.fetch(:skipped) + result.fetch(:unrecognized))
      end

      def parse(document_ref)
        meta = document_ref.metadata
        AmbudaTeiParser.new.parse(
          document_ref.path, urn: document_ref.id, language: LANGUAGE, title: meta.fetch("title"),
                             metadata: meta.fetch("document"), license_override: meta["license_override"]
        )
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::ZipFetch.sync!(
          url: ZIP_URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
          progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        notes = [result.not_modified ? "not modified (304)" : "ambuda-xml.zip unpacked",
                 attic_notes(result.atticked)].compact.join("; ")
        Nabu::FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: notes)
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "ambuda fetch failed into #{workdir}: #{e.message}"
      end

      private

      # One pass over the workdir's top level: refs, rule skips, unrecognized.
      def scan(workdir)
        catalogue = read_catalogue(workdir)
        result = { refs: [], skipped: [], unrecognized: [] }
        result[:unrecognized] << "#{METADATA_FILE} missing — no catalogue metadata" if catalogue.nil?
        entries(workdir).each { |path| classify(path, catalogue || {}, result) }
        result[:refs].sort_by!(&:id)
        result
      end

      # Dotfiles (the ZipFetch state, the attic), the catalogue, and a fixture
      # tree's README.md and manifest.yml (its provenance note and sentinel
      # manifest; the zip carries neither) are not export members.
      def entries(workdir)
        Dir.children(workdir).reject { |name| name.start_with?(".") || FURNITURE.include?(name) }
                             .sort
                             .map { |name| File.join(workdir, name) }
                             .select { |path| File.file?(path) }
      end

      def classify(path, catalogue, result)
        name = File.basename(path)
        if name.end_with?(".txt")
          result[:skipped] << "#{name}: the plain-text twin of the TEI export — skipped by rule"
        elsif name == HEADERS_FILE
          result[:skipped] << "#{name}: the headers-only teiCorpus — skipped by rule"
        elsif name.end_with?(".xml")
          classify_tei(path, catalogue, result)
        else
          result[:unrecognized] << "#{name}: not an Ambuda export file"
        end
      end

      def classify_tei(path, catalogue, result)
        slug = File.basename(path, ".xml")
        header = header_document(path)
        return result[:unrecognized] << "#{File.basename(path)}: no <text> element" if header.nil?

        entry = catalogue[slug] || {}
        language = language_of(header, entry)
        unless language == SANSKRIT
          return result[:skipped] << "#{File.basename(path)}: language #{language.inspect}, not Sanskrit " \
                                     "(a modern translation or commentary) — skipped by rule"
        end

        result[:refs] << ref_for(slug, path, header, entry)
      rescue Nokogiri::XML::SyntaxError, Nabu::ParseError => e
        result[:unrecognized] << "#{File.basename(path)}: unreadable header (#{e.message})"
      end

      def read_catalogue(workdir)
        path = File.join(workdir, METADATA_FILE)
        return nil unless File.file?(path)

        JSON.parse(Nabu::Adapters::SourceRead.utf8_file(path, label: SLUG))
            .fetch("texts").to_h { |text| [text.fetch("slug"), text] }
      rescue JSON::ParserError, KeyError => e
        raise Nabu::ParseError, "#{path}: unreadable catalogue: #{e.message}"
      end

      # <text>/@xml:lang when it is a language tag, else the catalogue's
      # language when it is one, else Sanskrit (the library's language). Two
      # upstream slips are absorbed: a <text> with no xml:lang (27 files)
      # and an author's name in the language slot (shrivyasayogicaritam:
      # xml:lang and the catalogue both read "सोमनाथः").
      def language_of(header, entry)
        [header[:lang], entry["language"]].each do |tag|
          tag = tag.to_s
          return tag.split("-").first if tag.match?(LANGUAGE_TAG)
        end
        SANSKRIT
      end

      def ref_for(slug, path, header, entry)
        licence = licence_for(header, entry)
        Nabu::DocumentRef.new(
          source_id: SLUG, id: "#{URN_PREFIX}#{slug}", path: File.expand_path(path),
          metadata: { "title" => title_for(slug, header, entry),
                      "license_override" => licence[:klass] == MANIFEST.license_class ? nil : licence[:klass],
                      "document" => document_metadata(slug, header, entry, licence) }.compact
        )
      end

      def title_for(slug, header, entry)
        header[:title] || presence(entry["title"]) || slug
      end

      def licence_for(header, entry)
        target = header[:licence_target]
        return { klass: licence_class_for_target(target), basis: "the file's TEI licence", statement: target } if target

        stated = [header[:availability], entry["license"]].compact.find { |text| text.match?(CC0) }
        return { klass: "open", basis: "Ambuda's CC0 statement", statement: stated } if stated

        { klass: MANIFEST.license_class, basis: "the site's statement", statement: SITE_STATEMENT }
      end

      def licence_class_for_target(target)
        case target
        when /by-nc/i then "nc"
        when /publicdomain|cc0/i then "open"
        else "attribution"
        end
      end

      def document_metadata(slug, header, entry, licence)
        status = entry["status"]
        {
          "author" => author_for(header, entry),
          "collection" => Array(entry["collections"]).reject(&:empty?),
          "edition" => header[:edition] || catalogue_edition(entry["source"]),
          "alternate_titles" => Array(entry["alternate_titles"]),
          "proofing" => PROOFING[status],
          "ocr_uncorrected" => status == "p0" ? true : nil,
          "provenance" => header[:provenance],
          "digitizer" => header[:digitizer],
          "commentary_on" => entry["parent_slug"] && "#{URN_PREFIX}#{entry['parent_slug']}",
          "ambuda_slug" => slug,
          "license" => licence[:statement],
          "license_basis" => licence[:basis]
        }.reject { |_key, value| value.nil? || (value.respond_to?(:empty?) && value.empty?) }
      end

      def author_for(header, entry)
        name = entry.dig("author", "name")
        name = header[:author] if name.nil? || name.empty?
        return nil if name.nil? || name.empty? || name == "(missing)"

        Normalize.nfc(name)
      end

      # The catalogue's source record as one line: "title; editor; publisher,
      # place year" — "TODO" placeholders dropped.
      def catalogue_edition(source)
        return nil unless source.is_a?(Hash)

        parts = %w[title author editor].filter_map { |key| clean(source[key]) }
        imprint = [clean(source["publisher"]), clean(source["publisher_place"])].compact.join(", ")
        imprint = [imprint, clean(source["publication_year"])].compact.reject(&:empty?).join(" ")
        line = (parts + [imprint]).reject(&:empty?).join("; ")
        line.empty? ? nil : Normalize.nfc(line)
      end

      def clean(value)
        value = value.to_s.strip
        value.empty? || value.match?(TODO) ? nil : value
      end

      def presence(value)
        value = value.to_s.strip
        value.empty? ? nil : Normalize.nfc(value)
      end

      # -- the header peek -----------------------------------------------

      HEADER_CHUNK = 65_536
      TEXT_START = /<text[\s>]/n
      private_constant :HEADER_CHUNK, :TEXT_START

      # The file up to the end of its <text> start tag, the header read as a
      # small DOM (the body — up to 23 MB for the Mahābhārata — is never
      # read here). Bytes are cut at ASCII markup boundaries and decoded
      # through the belt. nil when the file has no <text> (not a text).
      def header_document(path)
        slice = +"".b
        Nabu::Adapters::SourceRead.binary_file(path) do |io|
          while (chunk = io.read(HEADER_CHUNK))
            slice << chunk
            cut = slice.index(TEXT_START)
            close = cut && slice.index(">", cut)
            next unless close

            head = Nabu::Adapters::SourceRead.utf8(slice[0, cut], label: "#{path}: teiHeader")
            tag = Nabu::Adapters::SourceRead.utf8(slice[cut..close], label: "#{path}: <text>")
            return header_fields(head, tag)
          end
        end
        nil
      end

      def header_fields(head, tag)
        doc = Nokogiri::XML("#{head}</TEI>")
        doc.remove_namespaces!
        lang = tag[/xml:lang="([^"]*)"/, 1]
        {
          lang: lang,
          title: text_of(doc.at_xpath("//titleStmt/title[@type='main']") || doc.at_xpath("//titleStmt/title") ||
                         doc.at_xpath("//fileDesc/title")),
          author: text_of(doc.at_xpath("//titleStmt/author") || doc.at_xpath("//fileDesc/author")),
          digitizer: text_of(doc.at_xpath("//titleStmt/principal")),
          availability: text_of(doc.at_xpath("//publicationStmt/availability")),
          licence_target: doc.at_xpath("//availability/licence/@target")&.value,
          provenance: text_of(doc.at_xpath("//notesStmt/note")),
          edition: header_edition(doc)
        }
      end

      def header_edition(doc)
        bibl = doc.at_xpath("//sourceDesc/bibl")
        return nil if bibl.nil?

        parts = bibl.element_children.filter_map do |child|
          value = text_of(child)
          value unless value.nil? || value.match?(TODO)
        end
        parts.empty? ? nil : parts.join("; ")
      end

      def text_of(node)
        return nil if node.nil?

        text = Normalize.nfc(node.text.strip.gsub(/\s+/, " "))
        text.empty? || text.match?(TODO) ? nil : text
      end
    end
  end
end
