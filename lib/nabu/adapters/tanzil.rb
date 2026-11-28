# frozen_string_literal: true

require "digest"
require "nokogiri"

require_relative "quranic_corpus_suras"
require_relative "source_read"

module Nabu
  module Adapters
    # The Tanzil Quran Text (Uthmani, version 1.1; Tanzil Project,
    # tanzil.net): the whole Quran in the Uthmani orthography of the Medina
    # Mushaf tradition — fully vocalized, with the Quranic annotation signs
    # (small high letters, the dagger alef, pause marks) — as the Tanzil
    # project's specialists produce, verify and monitor it. The most widely
    # reused digital Quran text; the Quranic Arabic Corpus (quranic-corpus)
    # is keyed to it. Language ara, lect ara:cla.
    #
    # == License (the file's own copyright block, read first-hand 2026-11-28)
    #
    # "Tanzil Quran Text (Uthmani, Version 1.1) / Copyright (C) 2007-2026
    # Tanzil Project / License: Creative Commons Attribution 3.0 … TERMS OF
    # USE: - Permission is granted to copy and distribute verbatim copies of
    # this text, but CHANGING IT IS NOT ALLOWED. - This Quran text can be
    # used in any website or application, provided that its source (Tanzil
    # Project) is clearly indicated, and a link is made to tanzil.net to
    # enable users to keep track of changes. - This copyright notice shall
    # be included in all verbatim copies of the text, and shall be
    # reproduced appropriately in all files derived from or containing
    # substantial portion of this text."
    #
    # Honoured by construction: the canonical file is the unmodified
    # download, notice intact (parse refuses a file without it); the passage
    # text is upstream's verse text BYTE-FOR-BYTE — this source is on
    # Normalize::NFC_EXEMPT_SOURCES (owner ruling 2026-11-28), because NFC
    # reorders shadda before its vowel and would rewrite 5,748 of the 6,236
    # verses; the manifest credit names Tanzil Project with the tanzil.net
    # link and carries the terms. Class attribution: the licence is CC BY
    # 3.0 and its no-change clause is met by the verbatim store; the derived
    # search form (text_normalized) is an index key, never presented as the
    # text. The translations tanzil.net also serves are non-commercial and
    # are not taken.
    #
    # == Upstream / grains (verified 2026-11-28)
    #
    # The download page builds one file per (text type × output format):
    # quranType uthmani, uthmani-min, simple, simple-plain, simple-min,
    # simple-clean; outType xml, txt, txt-2, sql — plus the quran-data.xml
    # metadata and the translations. ACCEPTED: one GET of quranType=uthmani,
    # outType=xml (served as quran-uthmani.xml, 1,516,178 bytes, LF, no Last-Modified): the
    # copyright comment, then <quran> → 114 <sura index name> → 6,236 <aya
    # index text [bismillah]>. The other text types are reductions of this
    # same text (marks stripped, orthography simplified) and the other
    # formats restate it — not fetched; the translations are out of scope.
    # Inside the file: sura → document, aya → passage, and the bismillah
    # attribute (the basmala heading the first verse of 112 suras: every
    # sura but 1, where it IS verse 1, and 9, which has none) → that
    # passage's "bismillah" annotation, verbatim (not declared a searchable
    # annotation layer: it is the formula verse 1:1 already holds, and
    # indexing it would repeat that one hit 112 times). Anything beside the one
    # file in the workdir is counted unrecognized (#discovery_skips).
    #
    # == Identity — aligned to the Quranic Arabic Corpus
    #
    # The quranic-corpus scheme exactly (that morphology is keyed to this
    # very text): one document per sura, urn:nabu:tanzil:<sura>; one
    # passage per verse, <doc-urn>:<verse> — Q 2:255 is
    # urn:nabu:tanzil:2:255, beside urn:nabu:quranic-corpus:2:255. The
    # numbering is the Kufan count (6,236), the one corpus-coranicum's Cairo
    # text also follows. Language ara, as corpus-coranicum stores its Arabic
    # script. Titles, the transliterated / English sura names and the
    # Meccan / Medinan label come from the Tanzil sura metadata
    # (QuranicCorpusSuras, the project's own quran-data.xml), which also
    # gives the verse count each sura must run 1..N against; the Arabic sura
    # name rides as metadata sura_name_ar, verbatim from the file.
    #
    # == Reconciliation (whole-file census, 2026-11-28)
    #
    # 114 suras, 6,236 ayat, every sura contiguous from 1 and equal to the
    # metadata's count; 112 bismillah attributes (suras 95 and 97 write
    # theirs with a shadda on the ba). NFC would alter 5,748 of the 6,236
    # verse texts. The first sync must land exactly 114 documents / 6,236
    # passages, 0 skipped, 0 unrecognized.
    #
    # == fetch
    #
    # One FileFetch of the download URL. The file is byte-stable between
    # requests (two GETs on 2026-11-28, identical), but the notice's
    # copyright year names the year of download ("2007-2026"), so the pin
    # is TEXT_SHA256 — the sha256 of the bytes from <quran> to the end, the
    # text itself — verified BEFORE the tree mutates, beside a check that
    # the notice still carries the licence terms; a changed text or notice
    # is refused loudly. The whole file (notice included) is what lands.
    # Nothing is materialized beside it. sync_policy manual.
    class Tanzil < Nabu::Adapter
      FILENAME = "quran-uthmani.xml"
      FILE_URL = "https://tanzil.net/pub/download/index.php?quranType=uthmani&outType=xml&agree=true"

      # The sha256 of the text — the file's bytes from <quran> to the end
      # (class note, "fetch"), measured 2026-11-28.
      TEXT_SHA256 = "6fb1ae4c25439a9541ae3bab662d4522faed6b48116d0322dd90d06432758891"
      TEXT_START = "<quran>"

      # The notice must keep these (the licence and its no-change term).
      NOTICE_TERMS = [
        "Tanzil Quran Text (Uthmani, Version 1.1)",
        "License: Creative Commons Attribution 3.0",
        "Permission is granted to copy and distribute verbatim copies",
        "CHANGING IT IS NOT ALLOWED"
      ].freeze

      LANGUAGE = "ara"
      URN_PREFIX = "urn:nabu:tanzil:"
      WORK = "Quran"

      # The data shapes tanzil.net serves (xml, txt, sql, zip) — what the
      # discovery census accounts for.
      CONTENT_PATTERN = /\.(?:txt|xml|sql|zip|json)\z/i

      LICENSE = "Creative Commons Attribution 3.0 — the file's own copyright block, verbatim (read " \
                "2026-11-28): \"Tanzil Quran Text (Uthmani, Version 1.1) Copyright (C) 2007-2026 Tanzil " \
                "Project License: Creative Commons Attribution 3.0 … Permission is granted to copy and " \
                "distribute verbatim copies of this text, but CHANGING IT IS NOT ALLOWED. This Quran text " \
                "can be used in any website or application, provided that its source (Tanzil Project) is " \
                "clearly indicated, and a link is made to tanzil.net to enable users to keep track of " \
                "changes. This copyright notice shall be included in all verbatim copies of the text, and " \
                "shall be reproduced appropriately in all files derived from or containing substantial " \
                "portion of this text.\" Stored verbatim (per-source NFC exemption); the canonical file " \
                "keeps the notice; the translations are not carried"

      MANIFEST = Nabu::SourceManifest.new(
        id: "tanzil",
        name: "Tanzil Quran Text — Uthmani, version 1.1 (Tanzil Project)",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://tanzil.net",
        parser_family: "tanzil-xml",
        credit: "Tanzil Quran Text (Uthmani, version 1.1), Copyright (C) 2007-2026 Tanzil Project, " \
                "https://tanzil.net — CC BY 3.0, verbatim copy; check updates at https://tanzil.net/updates/"
      )

      def self.manifest = MANIFEST

      # The probe HEADs the download: reachability + drift vs the
      # .file-fetch.json pin.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: FILE_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +text_sha256+ exists for the WebMock'd fetch tests — real syncs keep
      # the frozen pin.
      def initialize(text_sha256: TEXT_SHA256)
        super()
        @text_sha256 = text_sha256
        @suras = {}
      end

      # One DocumentRef per sura, in file order (= sura order).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.expand_path(File.join(workdir, FILENAME))
        return unless File.file?(path)

        suras(path).each_key { |sura| yield sura_ref(path, sura) }
      end

      # Every content-shaped tree file (CONTENT_PATTERN) other than the
      # download is unrecognized; fetch bookkeeping (state file, attic) is
      # not content.
      def discovery_skips(workdir)
        return DiscoverySkips.new unless File.directory?(workdir)

        strays = Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir)
                    .select { |rel| File.file?(File.join(workdir, rel)) && CONTENT_PATTERN.match?(rel) }
                    .reject { |rel| bookkeeping?(rel) }.sort
        DiscoverySkips.new(unrecognized: strays.size,
                           notes: strays.map { |rel| "unexpected file beside the Tanzil text: #{rel}" })
      end

      def parse(document_ref)
        sura = document_ref.metadata.fetch("sura")
        label = "tanzil #{document_ref.id}"
        node = suras(document_ref.path).fetch(sura) { raise Nabu::ParseError, "#{label}: sura #{sura} not in the file" }
        ayas = node.xpath("aya")
        check_verses!(sura, ayas.map { |aya| integer(aya["index"], label) }, label)
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: document_ref.metadata.fetch("title"),
                                      metadata: document_metadata(sura, node["name"]))
        ayas.each { |aya| document << passage(document_ref.id, aya, document.size, label) }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{label}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = FileFetch.new(url: FILE_URL, dir: workdir, filename: FILENAME,
                              attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "tanzil fetch failed into #{workdir}: #{e.message}"
      end

      private

      # The verse text exactly as upstream gives it: SourceRead.nfc with the
      # source named is the boundary, and the per-source exemption returns
      # the bytes untouched.
      def passage(doc_urn, aya, sequence, label)
        text = SourceRead.nfc(aya["text"].to_s, language: LANGUAGE, source: manifest.id)
        bismillah = aya["bismillah"]
        Nabu::Passage.new(
          urn: "#{doc_urn}:#{integer(aya['index'], label)}", language: LANGUAGE, text: text, sequence: sequence,
          annotations: bismillah ? { "bismillah" => bismillah } : {}
        )
      end

      def document_metadata(sura, arabic_name)
        _verses, name, english, type = QuranicCorpusSuras::TABLE.fetch(sura)
        { "sura" => sura, "work" => WORK, "sura_name" => name, "sura_name_en" => english,
          "sura_name_ar" => arabic_name, "revelation_type" => type }
      end

      # The verses of +sura+ must run 1..N, N its Tanzil metadata count.
      def check_verses!(sura, numbers, label)
        expected = QuranicCorpusSuras::TABLE.fetch(sura).first
        return if numbers == (1..expected).to_a

        raise Nabu::ParseError,
              "#{label}: sura #{sura}: verses #{numbers.first}..#{numbers.last}, expected 1..#{expected}"
      end

      def sura_ref(path, sura)
        _verses, name, english, = QuranicCorpusSuras::TABLE.fetch(sura) do
          raise Nabu::ParseError, "tanzil #{path}: sura #{sura} is not one of the 114"
        end
        Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{URN_PREFIX}#{sura}", path: path,
          metadata: { "sura" => sura, "title" => "Sura #{sura} — #{name} (#{english})" }
        )
      end

      # {sura number => its <sura> node}, in file order, the notice checked
      # first; memoized per path (discover and every sura's parse read the
      # one file). A repeated sura number is a ParseError.
      def suras(path)
        @suras[path] ||= begin
          text = SourceRead.utf8_file(path, label: "tanzil")
          check_notice!(text, label: "tanzil #{path}", error: Nabu::ParseError)
          xml = Nokogiri::XML(text, &:strict)
          xml.xpath("/quran/sura").each_with_object({}) do |node, out|
            sura = integer(node["index"], "tanzil #{path}")
            raise Nabu::ParseError, "tanzil #{path}: sura #{sura} appears twice" if out.key?(sura)

            out[sura] = node
          end
        end
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "tanzil #{path}: #{e.message}"
      end

      def integer(value, label)
        Integer(value.to_s, 10)
      rescue ArgumentError
        raise Nabu::ParseError, "#{label}: index #{value.inspect} is not a number"
      end

      # The copyright comment ahead of the text must carry the licence terms
      # (the notice is kept with the text — class note).
      def check_notice!(text, label:, error:)
        notice = text[/<!--(.*?)-->/m, 1].to_s
        missing = NOTICE_TERMS.reject { |term| notice.include?(term) }
        return if missing.empty?

        raise error, "#{label}: the copyright notice lacks #{missing.map(&:inspect).join(', ')}"
      end

      def bookkeeping?(rel)
        [FILENAME, Nabu::FileFetch::STATE_FILE].include?(rel) || rel.split("/").first == ATTIC_DIRNAME
      end

      # A 304 repeats the stored pin (nothing touched); any fetched body
      # must carry the notice and the pinned text.
      def verify_pin!(fetch)
        return if fetch.not_modified?

        body = fetch.body
        check_notice!(body.dup.force_encoding(Encoding::UTF_8).scrub, label: "tanzil: #{FILENAME}",
                                                                      error: Nabu::FetchError)
        start = body.index(TEXT_START) || raise(Nabu::FetchError, "tanzil: #{FILENAME} holds no #{TEXT_START}")
        sha = Digest::SHA256.hexdigest(body[start..])
        return if sha == @text_sha256

        raise Nabu::FetchError,
              "tanzil: #{FILENAME} drifted — text sha256 #{sha} != pinned #{@text_sha256}; " \
              "review upstream (tanzil.net/updates) before any re-pin"
      end
    end
  end
end
