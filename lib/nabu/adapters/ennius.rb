# frozen_string_literal: true

require_relative "lila_fragments_conllu_parser"

module Nabu
  module Adapters
    # Quintus Ennius opera omnia — every surviving fragment of Ennius
    # (239–169 BCE), the father of Roman poetry, as CIRCSE published it in
    # the LiLa knowledge base (github.com/CIRCSE/QuintusEnniusOperaOmnia;
    # Iurescia, Moretti, Ruffolo, Passarotti). The text is the one
    # reproduced in the MA thesis "I frammenti di Ennio. Analisi
    # computerizzata e tipologica delle varianti"; it "was lemmatized and
    # PoS tagged leveraging the annotation provided in the MA thesis" and
    # linked to the LiLa Lemma Bank at CIRCSE (README) — hand annotation,
    # so lemma tier gold (the default; sources.yml declares nothing). No
    # dependency trees. A thin composition of the digiliblt-conllu family
    # (LilaFragmentsConlluParser); the adapter owns identity, the author,
    # the dating and the sparse fetch.
    #
    # == Identity
    #
    # document urn  urn:nabu:ennius:<docId> — upstream's own header id
    #               (annales, tragoediarumFragmenta, comoediarumFragmenta,
    #               fabulisIncerti, satura, varia), one per subcorpus file
    # passage urn   <document urn>:<fragment number> — the corpus's own
    #               running fragment number as upstream writes it ("001" …
    #               "763"; Annales 001–442, tragedies 443–646, comedies
    #               647–650, uncertain plays 651–699, Satura 700–718, Varia
    #               720–763). The README names no edition behind the
    #               numbering; the citation ("Liber 1, Fr. 032") rides each
    #               passage.
    #
    # == Upstream count reconciliation (master 1ad7f23b, 2026-07-02; read 2026-12-13)
    #
    # The README advertises six subcorpora: Annales 442 fragments / 4,166
    # tokens, Tragoediarum Fragmenta 204 / 2,860, Comoediarum Fragmenta
    # 4 / 35, E fabulis incerti nominis 49 / 398, Satura 19 / 677, Varia
    # 45 / 1,340 — 763 fragments, 9,476 tokens — and names the 13 fragments
    # it EXCLUDED as notices, loose quotations or spurious (005, 007, 011,
    # 178, 236, 237, 257, 281, 505, 506, 709, 719, 750). Its token counts
    # are the files' token lines including the multiword ranges (9,476
    # exactly). Dry parse of all six files through this adapter: 6
    # documents / 750 passages (= 763 − 13: Annales 434, tragedies 202,
    # comedies 4, uncertain plays 49, Satura 18, Varia 43) from 886
    # sentence blocks, 9,265 words (7,935 lemma-bearing: the 1,328
    # punctuation marks and two words upstream leaves `_` carry none), 0
    # errors. The ttl/ RDF (seven files, the
    # same texts as LiLa triples) is a rejected grain, outside the sparse
    # cone and skipped by rule wherever present.
    #
    # == Dating and kind
    #
    # The asset carries no date; every work dates by its author's life,
    # 239–169 BCE (OCD⁴), class composition — the work's era. The kind
    # folds by docId (config/kind_map.yml). The held mqdq source carries
    # the same poems as verse text (ENN-*, Skutsch's Annales) without
    # lemmas; no same-sentence link applies (mqdq is not a gold source).
    #
    # == License (provenance facts)
    #
    # The repository README: "This resource is licensed under a Creative
    # Commons Attribution-NonCommercial-ShareAlike 4.0 International
    # License"; the corpus RDF (ttl/Ennius_corpus.ttl) names the same
    # licence by its Wikidata item (Q42553662) → class nc. No LICENSE file
    # is served. Cite: Passarotti, Iurescia, Moretti, "New Resources for
    # Epics: Ennius in Linguistic Linked Open Data", Digital Humanities
    # Quarterly (in press).
    class Ennius < Adapter
      REPO_URL = "https://github.com/CIRCSE/QuintusEnniusOperaOmnia"
      SPARSE_PATHS = ["conllu_documents", "README.md"].freeze
      TEXTS = "conllu_documents"
      RDF = "ttl"
      LANGUAGE = "lat"
      URN_PREFIX = "urn:nabu:ennius:"
      AUTHOR = "Quintus Ennius"
      DATE = { "not_before" => -239, "not_after" => -169, "raw" => "Quintus Ennius (239–169 BCE)",
               "class" => "composition" }.freeze
      HEADER_FIELD = /^# (docId|docTitle)=(.*)$/
      private_constant :HEADER_FIELD

      MANIFEST = Nabu::SourceManifest.new(
        id: "ennius",
        name: "Quintus Ennius opera omnia (CIRCSE, LiLa)",
        license: "CC BY-NC-SA 4.0 (repository README, verbatim: \"This resource is licensed under a Creative " \
                 "Commons Attribution-NonCommercial-ShareAlike 4.0 International License\"). Credit CIRCSE, " \
                 "Università Cattolica del Sacro Cuore, Milan — LiLa: Linking Latin (ERC 769994)",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "digiliblt-conllu"
      )

      def self.manifest = MANIFEST

      # One DocumentRef per conllu file, id = its header docId (a peek), sorted.
      def discover(workdir, &)
        return enum_for(:discover, workdir) unless block_given?

        Dir.glob(File.join(workdir, TEXTS, "*.conllu")).map { |path| ref(path) }.sort_by(&:id).each(&)
      end

      def discovery_skips(workdir)
        rdf = Dir.glob(File.join(workdir, RDF, "*.ttl"))
        return Adapter::DiscoverySkips.new if rdf.empty?

        note = "#{rdf.size} LiLa RDF file#{'s' unless rdf.size == 1} (ttl/ — the same texts as triples; " \
               "the conllu files are the document grain)"
        Adapter::DiscoverySkips.new(skipped_by_rule: rdf.size, notes: [note])
      end

      def parse(document_ref)
        work = document_ref.metadata["work"]
        LilaFragmentsConlluParser.new.parse(
          document_ref.path, urn: document_ref.id, language: LANGUAGE,
                             title: [AUTHOR, work].compact.join(" — "),
                             metadata: { "author" => AUTHOR, "date" => DATE }
        )
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL

      def ref(path)
        header = SourceRead.binary_file(path) { |io| io.read(1024) }.to_s.force_encoding(Encoding::UTF_8).scrub
        fields = header.scan(HEADER_FIELD).to_h
        id = fields["docId"].to_s.strip
        id = File.basename(path, ".conllu") if id.empty?
        DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{id}", path: File.expand_path(path),
                        metadata: { "work" => fields["docTitle"]&.strip })
      end
    end
  end
end
