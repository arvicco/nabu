# frozen_string_literal: true

require_relative "mam_osis_parser"

module Nabu
  module Adapters
    # MAM — Miqra according to the Masorah: Seth (Avi) Kadish's edition of
    # the Hebrew Bible, prepared at Hebrew Wikisource on the Aleppo Codex and
    # related manuscripts with the full range of Masoretic scholarship.
    # A SECOND Masoretic edition beside the Leningrad text the library holds
    # as oshb (the WLC) and bhsa (the BHS) — a different witness, never
    # merged: its own consonants, vowels and accents where Aleppo and
    # Leningrad differ, its own paragraphing (petuḥot/setumot), its own
    # ketiv/qere presentation. It joins the ot and psalms alignment works as
    # its own leg and the hebrew-bible text identity (config/same_sentence.yml).
    #
    # == The delivery grains (upstream, MAM-basics @ 66e86d98, 2026-12-20)
    #
    # The data lives in the MAM-basics repository (the older MAM-OSIS and
    # MAM-parsed repositories are redirect hosts since 2026-09). It ships
    # MAM in several product trees: MAM-parsed/plus (the full Wikisource
    # parse, JSON), MAM-simple (JSON in three versifications), MAM-OSIS
    # (mapm.osis.xml, the SWORD/STEPBible export, no parashot, no marked
    # qere), MAM-for-Sefaria (CSV) and MAM-morphhb (MAPM.xml). The adapter
    # takes MAM-morphhb/MAPM.xml: OSIS (the oshb family's format), BHS
    # numbering (the WLC grid, so the alignment hub's book map and verse
    # numbers are oshb's), the qere marked, the Torah's parashot and Psalms'
    # five books as sections. The other trees are the same text in other
    # shapes and are not fetched (the sparse cone below).
    #
    # Reconciliation against upstream's own counts: MAPM.xml declares 39
    # books, 929 chapters and 23,211 verses (its own div / chapter / verse
    # milestones, counted 2026-12-20) → 39 documents / 23,211 passages. The
    # WLC's 23,213 is two more: MAM's text has no Joshua 21:36–37, which BHS
    # numbers (upstream's own variant note at Josh 21:35 says so).
    #
    # == Identity (FROZEN minting)
    #
    # Document = book, urn:nabu:mam:<OSIS book code downcased> — the same
    # stems oshb mints (gen, exod, 1sam, ezra, neh …); passage urns
    # <doc-urn>:<chapter>.<verse>. Discovery reads the book codes off the
    # file's own <div type="book" osisID> lines, in file order, sorted by urn.
    #
    # == License (verbatim, MAM-morphhb/LICENSE.md and DATA-LICENSES.md, read 2026-12-20)
    #
    # "All of the material is available under the CC-BY-SA 4.0 license …
    # Attribution in English and all languages other than Hebrew shall be to
    # 'Hebrew Wikisource' (or an equivalent translation) with a direct link
    # to the following page: Miqra according to the Masorah
    # (https://en.wikisource.org/wiki/User:Dovi/Miqra_according_to_the_Masorah#beginning)."
    # DATA-LICENSES.md maps MAM-morphhb/ to "MAM's CC-BY-SA 4.0"; the
    # repository's GPL-3.0 LICENSE covers its code only → class attribution.
    #
    # == The per-language NFC exemption
    #
    # MAM's bytes keep their mark order and joiners (CGJ before a second
    # vowel, the dual-cantillation combined text): hbo/arc are never NFC-
    # normalized (Normalize::NFC_EXEMPT_LANGUAGES; the parser's class note).
    #
    # == fetch
    #
    # Adapter#git_fetch! with a sparse cone of the one product directory plus
    # DATA-LICENSES.md: the repository is ~550 MB, the cone ~8 MB.
    class Mam < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "mam",
        name: "Miqra according to the Masorah (MAM)",
        license: "CC BY-SA 4.0 (\"'Miqra according to the Masorah' … was prepared by Seth (Avi) Kadish " \
                 "from materials that he originally developed at Hebrew Wikisource, with major technical " \
                 "assistance from Erel Segal-Halevi and Benjamin Denckla. All of the material is available " \
                 "under the CC-BY-SA 4.0 license\" — MAM-morphhb/LICENSE.md). Attribution: Hebrew Wikisource, " \
                 "Miqra according to the Masorah, " \
                 "https://en.wikisource.org/wiki/User:Dovi/Miqra_according_to_the_Masorah#beginning",
        license_class: "attribution",
        upstream_url: "https://github.com/bdenckla/MAM-basics",
        parser_family: "mam-osis"
      )

      BOOK_FILE = File.join("MAM-morphhb", "MAPM.xml")
      SPARSE_PATHS = ["MAM-morphhb", "DATA-LICENSES.md"].freeze
      BOOK_DIV = /<div type="book" osisID="([^"]+)"/

      def self.manifest
        MANIFEST
      end

      # One DocumentRef per <div type="book"> of MAPM.xml, sorted by urn; all
      # share the one file (the parser streams to its book). Returns an
      # Enumerator without a block (the adapter contract's lazy shape).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        document_refs(workdir).each(&block)
      end

      def parse(document_ref)
        MamOsisParser.new.parse(document_ref.path, book: document_ref.metadata.fetch("book"),
                                                   urn: document_ref.id)
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      # Split out so fetch tests can point a singleton at a local git tmpdir
      # (the house pattern), keeping fetch off the network.
      def repo_url
        manifest.upstream_url
      end

      def document_refs(workdir)
        path = File.join(workdir, BOOK_FILE)
        return [] unless File.file?(path)

        books = SourceRead.utf8_lines(path, label: "mam").filter_map { |line| line[BOOK_DIV, 1] }
        books.map do |book|
          Nabu::DocumentRef.new(source_id: manifest.id, id: "urn:nabu:mam:#{book.downcase}",
                                path: File.expand_path(path), metadata: { "book" => book })
        end.sort_by(&:id)
      end
    end
  end
end
