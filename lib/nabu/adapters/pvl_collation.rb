# frozen_string_literal: true

require_relative "pvl_collation_parser"

module Nabu
  module Adapters
    # pvl-collation: the interlinear collation of the Rus' Primary Chronicle
    # (Povestʹ vremennyx let) — David J. Birnbaum's pvl.xml
    # (github.com/djbpitt/pvl-collatex; pvl.obdurodon.org), the line-level
    # alignment of Donald Ostrowski's interlinear edition: the chronicle
    # line by line in nine manuscripts, three printed editions and
    # Ostrowski's critical text, corrigenda applied to 2017-12-09.
    #
    # == The document and the passage
    #
    # One document per WITNESS — urn:nabu:pvl-collation:<siglum>, the
    # file's own siglum lowercased — and one passage per block the witness
    # reads, cited by Ostrowski's column and line (urn …:lav:0.1; a block
    # spanning two lines keeps upstream's label, …:11.13/14). Every
    # witness cites the SAME lines, so config/works.yml files all thirteen
    # under one work ("pvl", role edition — each cites the work's own
    # lines, never a line of its own) and `nabu align pvl 0.1` lines the
    # chronicle up across them.
    #
    # The witnesses (the file's sigla; README "Witnesses in input order"):
    # the manuscripts Lav (Laurentian), Tro (Trinity), Rad (Radziwiłł), Aka
    # (Academy), Ipa (Hypatian), Xle (Khlebnikov) and the Novgorod First
    # Chronicle copies Kom (Commission), NAk (Academy) and Tol (Tolstoy);
    # the editions Bych (Bychkov, 1872), Shakh (Shakhmatov, 1916) and Likh
    # (Likhachev, 1950); and Ost, Ostrowski's paradosis (2003).
    #
    # == Upstream's delivery grains (the repository at commit 9da3132,
    # 2017-12-11, frozen since — censused 2026-12-21)
    #
    # - pvl.xml — THE DATA, the one file fetched (9,630,034 B).
    # - pvl.rnc / pvl.xpr — its schema and the editor's project file.
    # - collatePvlPullParser.py, compare_exact-near.py, test.py — the
    #   CollateX tooling.
    # - output_exact.txt, output_near.txt, comparison.txt,
    #   comparison-analysis.xlsx, 2017-11-30_comparison-analysis.txt — the
    #   tooling's outputs over pvl.xml (derived).
    # - README.md.
    # Only pvl.xml is fetched (a pinned single-file fetch), so the other
    # grains never reach canonical/. Inside pvl.xml the grains are the
    # block (8,239 — the passage) and the witness element (the document);
    # a witness element without text (<omitted/>, <end/>, <textEnd/>, or
    # written empty) is no passage — counted per document in metadata
    # "absent_blocks".
    #
    # == Reconciliation (upstream's own figures: the elements per siglum)
    #
    # 8,239 blocks. Elements = passages + textless: Lav 8,198 = 7,675 +
    # 523 · Tro 733 = 539 + 194 · Rad 8,198 = 7,291 + 907 · Aka 8,196 =
    # 7,333 + 863 · Ipa 8,239 = 7,550 + 689 · Xle 8,239 = 7,150 + 1,089 ·
    # Kom 2,975 = 2,961 + 14 · NAk 2,316 = 2,298 + 18 · Tol 2,800 = 2,785 +
    # 15 · Bych 8,139 = 8,120 + 19 · Shakh 7,563 = 7,558 + 5 · Likh 8,143 =
    # 8,124 + 19 · Ost 7,550 = 7,539 + 11 — 13 documents, 76,923 passages.
    # Two readings carry an editor's English note keyed in Cyrillic inside
    # the witness text (Rad 17.5 "пагес миссинг ор дамагед тhроугh 19,3" —
    # "pages missing or damaged through 19,3"; NAk 121.24 "… бегинс ат
    # 165,1]") — upstream's bytes, kept verbatim.
    #
    # == Dates and places (the aggressive-mining law)
    #
    # The file states no date or place for any witness. The chronicle's own
    # composition era and locus are attributed exactly as the held Hypatian
    # codex's PVL section carries them (litopys): era_band 1110–1118, "the
    # 1110s redaction (attributed)", place Kyiv — declared, never
    # upstream's claim. The manuscripts' own dates are not in the asset.
    #
    # == License
    #
    # The repository carries no licence file; the project site
    # (pvl.obdurodon.org, "Maintained by: David J. Birnbaum") marks its
    # pages "Creative Commons BY-NC-SA 3.0 Unported License" (the badge
    # linked to creativecommons.org/licenses/by-nc-sa/3.0/) → nc. The
    # modern editions' columns (Likhachev's, Ostrowski's) ride under the
    # same class, credited.
    class PvlCollation < Nabu::Adapter
      COMMIT = "9da3132d2a21040ea1530601395a9adb2ed4f8db"
      REPO_URL = "https://github.com/djbpitt/pvl-collatex"
      SITE_URL = "http://pvl.obdurodon.org/"
      URL = "https://raw.githubusercontent.com/djbpitt/pvl-collatex/#{COMMIT}/pvl.xml".freeze
      FILENAME = "pvl.xml"
      URN_PREFIX = "urn:nabu:pvl-collation:"
      LANGUAGE = "orv"
      WORK_TITLE = "Povestʹ vremennyx let"

      MANIFEST = Nabu::SourceManifest.new(
        id: "pvl-collation",
        name: "The Primary Chronicle (Povestʹ vremennyx let) — interlinear collation of nine manuscripts " \
              "and four editions (David J. Birnbaum, after Donald Ostrowski)",
        license: "CC BY-NC-SA 3.0 Unported — the project site pvl.obdurodon.org (maintained by David J. " \
                 "Birnbaum): \"Creative Commons BY-NC-SA 3.0 Unported License\", linked to " \
                 "creativecommons.org/licenses/by-nc-sa/3.0/; the repository djbpitt/pvl-collatex has no " \
                 "licence file. Credit: David J. Birnbaum, pvl-collatex; the interlinear edition of " \
                 "Donald Ostrowski et al.",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "pvl-collation"
      )

      Witness = Data.define(:siglum, :name, :kind)
      WITNESSES = [
        Witness.new(siglum: "Lav", name: "Laurentian copy", kind: "manuscript"),
        Witness.new(siglum: "Tro", name: "Trinity copy", kind: "manuscript"),
        Witness.new(siglum: "Rad", name: "Radziwiłł copy", kind: "manuscript"),
        Witness.new(siglum: "Aka", name: "Academy copy", kind: "manuscript"),
        Witness.new(siglum: "Ipa", name: "Hypatian copy", kind: "manuscript"),
        Witness.new(siglum: "Xle", name: "Khlebnikov copy", kind: "manuscript"),
        Witness.new(siglum: "Kom", name: "Novgorod First Chronicle, Commission copy", kind: "manuscript"),
        Witness.new(siglum: "NAk", name: "Novgorod First Chronicle, Academy copy", kind: "manuscript"),
        Witness.new(siglum: "Tol", name: "Novgorod First Chronicle, Tolstoy copy", kind: "manuscript"),
        Witness.new(siglum: "Bych", name: "Bychkov's edition (1872)", kind: "edition"),
        Witness.new(siglum: "Shakh", name: "Shakhmatov's edition (1916)", kind: "edition"),
        Witness.new(siglum: "Likh", name: "Likhachev's edition (1950)", kind: "edition"),
        Witness.new(siglum: "Ost", name: "Ostrowski's paradosis (2003)", kind: "paradosis")
      ].freeze

      # The attributed composition era and locus (class note; the litopys
      # PVL section's values).
      ERA_BAND = { "not_before" => 1110, "not_after" => 1118,
                   "raw" => "Повѣсть временныхъ лѣтъ — the 1110s redaction (attributed)" }.freeze
      PLACE = "Kyiv"

      def self.manifest = MANIFEST

      # One HEAD on the pinned raw URL against the FileFetch state.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      def self.urn(siglum) = "#{URN_PREFIX}#{siglum.downcase}"

      # One ref per witness, when the file is present.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        WITNESSES.each do |witness|
          yield Nabu::DocumentRef.new(source_id: MANIFEST.id, id: self.class.urn(witness.siglum),
                                      path: File.expand_path(path), metadata: { "siglum" => witness.siglum })
        end
      end

      def parse(document_ref)
        siglum = document_ref.metadata.fetch("siglum")
        witness = WITNESSES.find { |row| row.siglum == siglum } or
          raise Nabu::ParseError, "#{document_ref.id}: unknown siglum #{siglum.inspect}"
        result = collation(document_ref.path)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: "#{witness.name} (#{siglum}) — #{WORK_TITLE}",
          metadata: document_metadata(witness, result)
        )
        result.readings.fetch(siglum).each do |reading|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{reading.citation}", language: LANGUAGE,
                                        text: reading.text, sequence: document.size,
                                        annotations: reading.annotations)
        end
        raise Nabu::ParseError, "#{document_ref.path}: no reading of #{siglum}" if document.empty?

        document
      end

      # One FileFetch single-file sync of the commit-pinned file.
      def fetch(workdir, progress: nil, force: false)
        result = Nabu::FileFetch.sync!(
          url: URL, dir: workdir, filename: FILENAME,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now,
                        notes: result.not_modified ? "already up to date" : nil)
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "pvl-collation fetch failed into #{workdir}: #{e.message}"
      end

      private

      # The parsed collation, memoized per file: the thirteen witnesses of
      # one sync share one pass over the 9.6 MB file.
      def collation(path)
        @collation = [path, PvlCollationParser.new.parse(path)] unless @collation&.first == path
        @collation.last
      end

      def document_metadata(witness, result)
        {
          "siglum" => witness.siglum,
          "witness" => witness.name,
          "witness_kind" => witness.kind,
          "work" => WORK_TITLE,
          "blocks" => result.blocks,
          "absent_blocks" => result.absent[witness.siglum],
          "era_band" => ERA_BAND.dup,
          "place" => PLACE,
          "site" => SITE_URL,
          "commit" => COMMIT
        }
      end
    end
  end
end
