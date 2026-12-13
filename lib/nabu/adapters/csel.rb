# frozen_string_literal: true

require "nokogiri"
require_relative "perseus"

module Nabu
  module Adapters
    # CSEL — the Latin Church Fathers in the Vienna Corpus Scriptorum
    # Ecclesiasticorum Latinorum editions, as Open Greek and Latin's
    # machine-corrected EpiDoc (github.com/OpenGreekAndLatin/csel-dev;
    # University of Leipzig, 2014–): the public-domain CSEL volumes
    # (1866–1934 prints) split into CTS works. The repo is the Perseus
    # CapiTainS layout — data/<tg>/<work>/<tg>.<work>.<edition>.xml with
    # textgroup and work __cts__.xml, urns urn:cts:latinLit:<tg>.<work>.
    # opp-lat<n> — so this is a Perseus SUBCLASS on the First1K seam:
    # discover/fetch (Nabu::GitFetch), the __cts__/teiHeader readers and
    # the EpidocParser composition are inherited; this class adds the
    # slug family, the every-edition rule, the per-file licence law, the
    # volume-grain skip and the series-volume mining.
    #
    # == Grains (census over the clone at 2813e3a52b, 2026-02-19 — HEAD on 2026-12-13)
    #
    # Upstream serves two grains of the same text:
    #
    # - data/: 271 work-level TEI editions (opp-lat<n>) over 264 works and
    #   67 textgroups (authors), ~108 MB — the CTS-split, corrected files.
    #   THE DOCUMENT = ONE EDITION FILE. Every edition is taken, not the
    #   highest version: the seven works shipping two files carry two
    #   different texts, never a revision and its predecessor — Boethius'
    #   Isagoge commentary editio prima / editio secunda (opp-lat2/3), the
    #   Piacenza Itinerarium and its recensio altera, Sedulius' De verbi
    #   incarnatione and the Carmina ad Sedulium spectantia filed under one
    #   work id, Sedulius' two letters to Macedonius, Salvian's letters
    #   (CSEL 8) beside the appendix of letters to Eucherius (CSEL 31),
    #   Claudius Marius Victor's Alethia beside Gagny's interpolated
    #   version, Augustine's De natura et gratia beside the excerpts of it
    #   printed with Orosius — so a Perseus max pick would silently drop
    #   seven texts.
    # - Volumes/: 81 volume-level TEI files (CSEL01.xml … with their page
    #   figures, ~292 MB) — whole printed volumes, the older encoding the
    #   README says the data/ tree was split and corrected from. Rejected
    #   (the work files carry the same text, corrected): #fetch clones the
    #   sparse cone [data, README.md] so the grain never materializes in
    #   canonical/, and a tree that does carry it (a full clone, the
    #   fixture's pinned specimen) has every volume file counted as a rule
    #   skip in #discovery_skips.
    #
    # Reconciliation against upstream's own count (the 271 data/ editions
    # the repository serves — no catalog total is published): a dry parse
    # of the full clone yields 271 accepted + 0 licence skips, and the 81
    # volume files as rule skips. Residue 0.
    #
    # == The licence law (per file)
    #
    # Every file's own publicationStmt carries the grant; the census over
    # all 271 headers (2026-12-13) found one wording in all of them:
    # <licence target="https://creativecommons.org/licenses/by-sa/4.0/">
    # "Available under a Creative Commons Attribution-ShareAlike 4.0
    # International License" → attribution. A file whose header carries a
    # different or no licence target is skipped by rule and counted (none
    # at census) — never ingested under the source's class by assumption.
    #
    # == Overlap with held sources (both kept — different editions)
    #
    # - perseus-latin: 20 work ids recur in canonical-latinLit. Perseus
    #   serves only its own perseus-lat<n> editions of five of them
    #   (Augustine's letters, Boethius' Consolatio, Jerome's letters,
    #   Minucius Felix' Octavius, Tertullian's De spectaculis); the other
    #   15 are Tertullian works whose latinLit file is an opp-lat1 the
    #   perseus-latin slug rule does not take. The urns never collide (the
    #   edition tokens differ), and the `cts` sibling family pairs the
    #   witnesses of one work for --parallel.
    # - corpus-corporum: its texts are Migne's Patrologia Latina; a
    #   title-word census against its 5,276 headers finds a PL witness for
    #   roughly 160 of the 271 editions (Tertullian, Lactantius, Lucifer of
    #   Cagliari, Eucherius almost entire) — the older print beside CSEL's
    #   critical one.
    # - josephus-latin: the Cassiodoran Contra Apionem there is Boysen's
    #   CSEL 37, the same print as tlg0526.tlg003 here (corrected there).
    #
    # == Mining (the aggressive-mining policy)
    #
    # Inherited: author (textgroup groupname), editors, work, the
    # sourceDesc imprint year (source_date → date class edition), CTS ids.
    # Added: "csel_volume" (the series biblScope, "9.1") and "edition" (the
    # edition's __cts__ <ti:description>, the printed volume verbatim). The
    # asset carries NO composition date and no author floruit anywhere —
    # neither the __cts__ records (title/label/description only) nor the
    # headers (whose only dates are the 2014 encoding and the print
    # imprint) — so the edition class is the only dating claimed. The
    # header's pubPlace is the PRINTING place; nothing is placed.
    class Csel < Perseus
      NAMESPACE = "latinLit"
      LANGUAGE = "lat"

      LICENCE_TARGET = "https://creativecommons.org/licenses/by-sa/4.0/"

      MANIFEST = Nabu::SourceManifest.new(
        id: "csel",
        name: "Open Greek and Latin — Corpus Scriptorum Ecclesiasticorum Latinorum (CSEL)",
        license: "CC BY-SA 4.0 (each file's own teiHeader, verbatim: \"Available under a Creative " \
                 "Commons Attribution-ShareAlike 4.0 International License\")",
        license_class: "attribution",
        upstream_url: "https://github.com/OpenGreekAndLatin/csel-dev",
        parser_family: "epidoc"
      )

      VOLUME_GLOB = File.join("Volumes", "**", "*.xml")
      private_constant :VOLUME_GLOB

      # The work-level tree and the README (the corpus statement); the
      # 292 MB Volumes/ grain stays upstream.
      SPARSE_PATHS = ["data", "README.md"].freeze

      def self.manifest
        MANIFEST
      end

      def manifest
        MANIFEST
      end

      def discovery_skips(workdir)
        unlicensed = census(workdir)[:unlicensed]
        volumes = Dir.glob(File.join(workdir, VOLUME_GLOB)).map { |path| File.basename(path, ".xml") }.sort
        notes = []
        unless unlicensed.empty?
          notes << "#{unlicensed.size} edition#{'s' unless unlicensed.size == 1} without the CC BY-SA 4.0 " \
                   "licence in the header: #{sample(unlicensed)}"
        end
        unless volumes.empty?
          notes << "#{volumes.size} volume-level file#{'s' unless volumes.size == 1} under Volumes/ (the whole " \
                   "printed volume; its works are served from data/): #{sample(volumes)}"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: unlicensed.size + volumes.size, notes: notes)
      end

      def edition_metadata(document_ref)
        super.merge(
          "csel_volume" => series_volume(document_ref.path),
          "edition" => edition_description(document_ref)
        ).compact
      end

      # Nabu::GitFetch through Adapter#git_fetch!, the sparse cone only.
      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url = manifest.upstream_url

      def sample(names)
        "#{names.sort.first(5).join(', ')}#{', …' if names.size > 5}"
      end

      # Every licensed edition, no highest-version pick (see the class note).
      def best_editions(workdir)
        census(workdir)[:accepted]
      end

      # The urn namespace is the work's own: its __cts__.xml urn, stamped
      # on the edition div too. latinLit for 270 files; the one
      # translation of a Greek work (Josephus' Contra Apionem in the
      # Cassiodoran Latin, tlg0526.tlg003) is filed under greekLit, the
      # CTS convention for a version of a Greek work — so its urn is
      # urn:cts:greekLit:…opp-lat1 and the `cts` sibling family pairs it
      # with perseus-greek's Greek and English editions.
      def edition_refs(workdir)
        super.map do |ref|
          namespace = work_namespace(File.dirname(ref.path))
          next ref if namespace.nil? || namespace == NAMESPACE

          ref.with(id: ref.id.sub("urn:cts:#{NAMESPACE}:", "urn:cts:#{namespace}:"))
        end.sort_by(&:id)
      end

      def work_namespace(work_dir)
        path = File.join(work_dir, "__cts__.xml")
        return nil unless File.file?(path)

        urn = Nokogiri::XML(SourceRead.utf8_file(path, label: "csel work")).at_xpath("/ti:work/@urn", CTS)&.value
        urn&.split(":")&.dig(2)
      end

      def census(workdir)
        @census ||= {}
        @census[workdir] ||= begin
          licensed, unlicensed = candidates(workdir).partition { |candidate| licensed?(candidate.path) }
          { accepted: licensed, unlicensed: unlicensed.map { |candidate| File.basename(candidate.path, ".xml") } }
        end
      end

      def edition_slug_pattern
        /\Aopp-lat(?<version>\d+)\z/
      end

      def licensed?(path)
        slice = header_slice(path)
        return false if slice.nil?

        slice.scan(/<licence\b[^>]*\btarget="([^"]+)"/).flatten.uniq == [LICENCE_TARGET]
      end

      # The CSEL volume number: the sourceDesc series <biblScope unit="volume">.
      def series_volume(path)
        slice = header_slice(path) or return nil

        series = slice[%r{<series>(.*?)</series>}m, 1] or return nil
        clean_text(series[%r{<biblScope\b[^>]*unit="volume"[^>]*>([^<]*)</biblScope>}, 1])
      end

      # The work __cts__.xml's <ti:description> of this edition.
      def edition_description(document_ref)
        path = File.join(File.dirname(document_ref.path), "__cts__.xml")
        return nil unless File.file?(path)

        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "csel work"))
        node = doc.xpath("//ti:edition", CTS).find { |edition| edition["urn"] == document_ref.id }
        clean_text(node&.at_xpath("ti:description", CTS)&.text)
      end

      CTS = { "ti" => "http://chs.harvard.edu/xmlns/cts" }.freeze
      private_constant :CTS
    end
  end
end
