# frozen_string_literal: true

require_relative "bartholomae_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # Christian Bartholomae, *Altiranisches Wörterbuch* (Strassburg: K. J.
    # Trübner, 1904) in the edition of the Corpus Avesticum Berolinense
    # (CAB, Alberto Cantera, Freie Universität Berlin), "CAB edition v6.9":
    # the library's first Avestan dictionary. Avestan (Gathic and Young
    # Avestan) and Old Persian headwords in Bartholomae's transliteration,
    # German articles of 1904, and CAB's draft English glosses as a second,
    # separately labelled layer. Parser family aiw-json (BartholomaeParser).
    #
    # == Upstream (read 2026-12-13)
    #
    # https://cab.geschkult.fu-berlin.de/dictionaries/Bartholomae_Dictionary.html
    # — ONE static page, 20,027,659 bytes (Last-Modified 2026-12-01, ETag,
    # sha256 49fbf526…adefb20), served without login. Its
    # <script id="aiw-data" type="application/json"> holds the whole
    # dictionary as one JSON array (19,974,609 bytes): 7,959 articles, each
    # with the lemma, grammar, German meaning, the article's attestation
    # paragraph, sub-paragraphs and notes as HTML, the print's pages, CAB's
    # glossary spellings and — on 6,751 of them — an English translation
    # ("translationStatus": "draft", "translationSource": "CAB-editorial").
    # The rest of the page is the viewer's CSS and JavaScript.
    #
    # == Grains + reconciliation
    #
    # The page is the one grain: ONE document (a dictionary shelf), one
    # entry per article. No other grain is served for the dictionary (the
    # site's manuscripts and corpus are other material). Dry parse of the
    # full page 2026-12-13: 7,959 articles → 7,959 entries (ave 7,654, peo
    # 305), 0 errors, 6,751 carrying the English layer — the article count
    # the page's own data holds, which matches the desk census of
    # 2026-12-10.
    #
    # Language tags (`li`, census 2026-12-13): j 6,331 · g 603 · jg 528 ·
    # p 305 · jgp 75 · gj 44 · jp 34 and small combinations; the Gathic /
    # Young Avestan distinction is per article and mixed in one book, so it
    # rides as the aiw_language annotation and no stage is claimed.
    #
    # Bartholomae's columns: the AIW is cited by column ("AirWb. 1234"); the
    # page field CAB carries (aiw_pages, 1–1880) holds those numbers, and
    # every entry carries the citation form.
    #
    # == Transliteration and lookups from text
    #
    # Headwords are in Bartholomae's transliteration (ϑ δ γ x ŋ ə ā …,
    # y and v for the glides). The held Avestan text (titus-avestan, the
    # Geldner-based TITUS edition) writes the same letters with Hoffmann's
    # conventions (ii and uu for the glides, ṣ̌ for š, t̰), and it is
    # inflected text. Under the generic fold (marks stripped, lower-cased)
    # the shared letters meet (ϑ δ γ ŋ ə, ā→a, ṣ̌ and š→s, t̰→t), so a
    # stem typed in either spelling matches when it has no glide; a glide
    # word (TITUS vairiiō, Bartholomae vairya-) and every inflected form do
    # not. CAB's glossary spellings, which are Hoffmann-style, ride each
    # entry's body and annotations (cab_glossary) for the reader.
    #
    # == Licence (read 2026-12-13)
    #
    # The site footer and its disclaimer page
    # (/exist/apps/cab/pages/misc/disclaimer.html), verbatim: "Corpus
    # Avesticum Berolinense © 2018 by Alberto Cantera is licensed under
    # Creative Commons Attribution-NonCommercial-ShareAlike 4.0
    # International". The dictionary page states nothing else. The 1904
    # print is public domain; the encoding and the English glosses are
    # CAB's work under that notice → class nc. robots.txt answers 404 (no
    # rules).
    #
    # == fetch / sync policy
    #
    # Single-file HTTP via Nabu::FileFetch (conditional GET on
    # Last-Modified, sha256 pin in .file-fetch.json, attic + mass-deletion
    # guard) — the CDSL mold. Upstream re-cuts the page by edition version
    # → sync_policy manual.
    class Bartholomae < Nabu::Adapter
      URL = "https://cab.geschkult.fu-berlin.de/dictionaries/Bartholomae_Dictionary.html"
      FILENAME = "Bartholomae_Dictionary.html"
      DICTIONARY_SLUG = "bartholomae"
      LANGUAGE = "ave"
      TITLE = "Altiranisches Wörterbuch (Bartholomae, 1904; CAB edition) — Avestan and Old Persian–German"

      MANIFEST = Nabu::SourceManifest.new(
        id: "bartholomae",
        name: "Bartholomae — Altiranisches Wörterbuch (1904), Corpus Avesticum Berolinense edition",
        license: "CC BY-NC-SA 4.0 (class nc). Site-wide notice, verbatim (cab.geschkult.fu-berlin.de, " \
                 "read 2026-12-13): \"Corpus Avesticum Berolinense © 2018 by Alberto Cantera is licensed " \
                 "under Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International\". The " \
                 "1904 print is public domain; the encoding and the draft English glosses are CAB's work",
        license_class: "nc",
        upstream_url: URL,
        parser_family: "aiw-json",
        credit: "Corpus Avesticum Berolinense (Alberto Cantera, Freie Universität Berlin) — after " \
                "Christian Bartholomae, Altiranisches Wörterbuch (Strassburg, 1904)"
      )

      class << self
        def manifest = MANIFEST

        # Entries, not passages — SyncRunner/Rebuild load through
        # Store::DictionaryLoader (architecture §11).
        def content_kind = :dictionary

        # The probe HEADs the page: reachability + Last-Modified drift vs
        # the .file-fetch.json pin.
        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: FILENAME, zip_url: URL, metadata_url: nil,
            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
          )]
        end
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = Dir.glob(File.join(workdir, "**", FILENAME)).min or return
        yield Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{FILENAME}",
          path: File.expand_path(path), metadata: { "dictionary" => DICTIONARY_SLUG }
        )
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        html = SourceRead.utf8_file(document_ref.path, label: manifest.id)
        BartholomaeParser.new.entries(html, label: document_ref.id).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::FileFetch.sync!(
          url: URL, dir: workdir, filename: FILENAME,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: attic_notes(result.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{manifest.id} fetch failed into #{workdir}: #{e.message}"
      end
    end
  end
end
