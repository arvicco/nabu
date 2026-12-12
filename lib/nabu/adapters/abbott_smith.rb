# frozen_string_literal: true

require_relative "abbott_smith_tei_parser"

module Nabu
  module Adapters
    # Abbott-Smith: G. Abbott-Smith, A Manual Greek Lexicon of the New
    # Testament (New York: Scribner's, 1922) — the library's first New
    # Testament lexicon, in the TEI edition of the translatable-exegetical-
    # tools project (github.com/translatable-exegetical-tools/Abbott-Smith;
    # marked up 2012–2017 from the archive.org scan, v1.0 2017-02-03 "The
    # lexicon is complete"). A dictionary shelf (content_kind
    # :dictionary) on the crosswire-tei parser (AbbottSmithTeiParser —
    # what an entry yields is documented there), beside LSJ: the
    # lexicon-tei family reads Perseus P4 <entryFree> and nothing of this
    # P5 shape, so the shelf takes the lexica adapter's form, not its
    # parser.
    #
    # Language grc, the house Ancient Greek tag; the lect resolves to the
    # Koine stage (grc:koi) by the config/lect_overrides.yml row — the
    # book's own scope is the language of the New Testament, "the common
    # speech" of its preface.
    #
    # == Upstream / grains (verified 2026-12-13, master 8c00cb24)
    #
    # ACCEPTED: abbott-smith.tei.xml (5,698,817 B), "the main file in
    # this repository" (README). REJECTED by rule, each counted with its
    # note: abbott-smith.tei_lemma.xml (the same 6,153 <entry> elements
    # with @n split into @lemma/@strong — a twin), gnt2asLookups.js (a
    # MorphGNT-lemma → headword lookup table, project tooling), the
    # releases/ tree (the superseded partial releases v0.1–v0.15, 50 to
    # ~2,000 entries each, as .xml and .zip, and the SWORD module's OSIS
    # conversion of an early release) and manualgreeklexic00abborich.pdf
    # (the archive.org scan the markup was made from). Within the accepted
    # file, the 257 Appendix A principal-parts rows are skipped by rule
    # (parser note).
    #
    # Census of the accepted file (dry parse 2026-12-13): 5,896 body
    # entries = 6,153 <entry> elements − 257 Appendix A rows, every one
    # keyed by a unique @n; 5,441 carry a Strong's number, 3,389 a
    # Septuagint Hebrew/Aramaic equivalent, 387 no <gloss>; 45,148
    # references, 37,346 onto the 27 SBLGNT books. With the 17 rejected
    # files (twin 1, lookup table 1, releases/v* 12, SWORD 2, PDF 1) the
    # tree is accounted for. Upstream advertises no final total; its 2013
    # v0.5 changelog counted "Total entries: 5,726", before the markup
    # was completed in 2017.
    #
    # == License
    #
    # README, verbatim: "The lexicon (abbott-smith.tei.xml), including the
    # marked up version in this repository, is in the public domain." (the
    # PDF scan's own restrictions apply to the PDF only, which is never
    # read) → license_class "open".
    class AbbottSmith < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "abbott-smith",
        name: "Abbott-Smith, A Manual Greek Lexicon of the New Testament (1922) — TEI edition",
        license: "Public domain (README: \"The lexicon (abbott-smith.tei.xml), including the marked up " \
                 "version in this repository, is in the public domain.\")",
        license_class: "open",
        upstream_url: "https://github.com/translatable-exegetical-tools/Abbott-Smith",
        parser_family: "crosswire-tei"
      )

      DICTIONARY_SLUG = "abbott-smith"
      TEI_PATH = "abbott-smith.tei.xml"
      TITLE = "A Manual Greek Lexicon of the New Testament (Abbott-Smith 1922)"

      # [glob, why] — every other data file upstream serves.
      REJECTED = [
        ["abbott-smith.tei_lemma.xml", "the same entries with @n split into @lemma/@strong (a twin)"],
        ["gnt2asLookups.js", "a MorphGNT-lemma to headword lookup table (project tooling, not lexicon text)"],
        ["releases/v*/*.{xml,zip}", "a superseded partial pre-1.0 release"],
        ["releases/sword/*.{xml,zip}", "the SWORD module's OSIS conversion of an early release"],
        ["manualgreeklexic00abborich.pdf", "the archive.org page scan the markup was made from"]
      ].freeze

      def self.manifest
        MANIFEST
      end

      def self.content_kind = :dictionary

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, TEI_PATH)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{TEI_PATH}",
          path: File.expand_path(path), metadata: { "dictionary" => DICTIONARY_SLUG }
        )
      end

      def discovery_skips(workdir)
        notes = REJECTED.flat_map do |glob, why|
          Dir.glob(glob, base: workdir).sort.map { |rel| "#{rel}: skipped by rule — #{why}" }
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size, notes: notes)
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: DICTIONARY_SLUG, language: "grc", title: TITLE, canonical_path: document_ref.path
        )
        AbbottSmithTeiParser.new.entries(document_ref.path).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "abbott-smith: #{document_ref.id}: #{e.message}"
      end

      private

      def repo_url
        manifest.upstream_url
      end
    end
  end
end
