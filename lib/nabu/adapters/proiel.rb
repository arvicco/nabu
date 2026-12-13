# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The PROIEL Treebank adapter (architecture §3, packet P3-4): a thin
    # composition of the ProielParser family with the proiel-treebank repo
    # layout (one flat directory of per-source *.xml files). It owns what the
    # streaming parser deliberately does not: repo walking, source-level
    # metadata resolution (title/language read cheaply from each file's
    # <source> header), and fetch.
    #
    # == One DocumentRef per source file
    #
    # The repo ships one file per work (cic-off.xml, wulf-gothic.xml, …); each
    # is one document. The urn is minted from the file's own <source id> —
    # urn:nabu:proiel:<source-id> — NOT the filename, so a rename upstream does
    # not silently fork a document's identity. ref.id == parse(ref).urn (the
    # conformance identity the sync circuit breaker relies on) because the
    # parser mints the document urn from that same id.
    #
    # == fetch: one subtree of the Syntacticus release
    #
    # The PROIEL family (PROIEL, TOROT, ISWOC) is released together in ONE
    # repository, syntacticus/syntacticus-treebank-data, each treebank a
    # subdirectory of the release tag (proiel/, torot/, iswoc/ — and
    # menotec/, which Nabu takes from its own portal instead). Each adapter
    # fetches its own subtree at the pinned tag (UPSTREAM_REF, SUBTREE),
    # projected to the root of canonical/<slug>/ (GitFetch class note), so
    # the held layout — one flat directory of per-source *.xml — and every
    # path-keyed reader of it stay as they were. The sibling subtrees are
    # never materialized: one treebank, one source (no double load). A new
    # release is a re-pin of UPSTREAM_REF; sync_policy is manual.
    #
    # Earlier the three were cloned from their own per-project repositories
    # (RELOCATED_FROM), whose history is unrelated to the release
    # repository's; the first sync after the re-point is the declared,
    # one-time relocation of the held clone (GitFetch class note): files the
    # release no longer carries are atticked (here proiel.xsd, which the
    # release keeps at its root), byte-identical files stay in place, and
    # the move passes the breaker only through the declaration — PROIEL
    # removes no document, so it declares none.
    #
    # == The 20230428 release against the held 20180408 export
    #
    # Dry parse of both trees (2026-12-13): the same twelve texts, 51,321 →
    # 51,621 sentences. Sentence ids are stable: 51,318 urns recur (17 of
    # them with a changed text, 6,606 with re-annotated tokens), 3 are
    # withdrawn and 303 added — mostly in cic-att (3,686 → 3,925) and
    # cic-off (565 → 619), a few in caes-gal, greek-nt and hdt. The release
    # README lists the same twelve texts.
    #
    # == License
    #
    # CC BY-NC-SA 4.0 — the release README ("freely available under a
    # Creative Commons Attribution-NonCommercial-ShareAlike 4.0 License")
    # and every per-source <source>/<license> header agree. license_class
    # nc so query/export filters never over-share.
    class Proiel < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "proiel",
        name: "PROIEL Treebank",
        license: "CC BY-NC-SA 4.0 (release README and every per-source header)",
        license_class: "nc",
        upstream_url: "https://github.com/syntacticus/syntacticus-treebank-data",
        parser_family: "proiel"
      )

      # The release tag every PROIEL-family adapter is pinned to.
      UPSTREAM_REF = "20230428"
      # This treebank's directory in the release repository.
      SUBTREE = "proiel"
      # The per-project repository the held clone was made from.
      RELOCATED_FROM = "https://github.com/proiel/proiel-treebank"

      def self.manifest
        MANIFEST
      end

      # Walk <workdir>/*.xml (sorted), one DocumentRef per treebank source file.
      # Files without a readable <source> element are skipped defensively (the
      # repo carries the odd non-treebank .xml — e.g. schema/build artifacts —
      # that must not error discover). Returns an Enumerator without a block.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        document_refs(workdir).each(&block)
      end

      # Delegate to the ProielParser with the urn/language/title discover
      # resolved from the source header.
      def parse(document_ref)
        ProielParser.new.parse(
          document_ref.path,
          urn: document_ref.id,
          language: document_ref.metadata["language"],
          title: document_ref.metadata["title"]
        )
      end

      # Clone or non-destructively pull this treebank's subtree of the
      # release tag into +workdir+ via the shared git path
      # (Adapter#git_fetch! → Nabu::GitFetch: subtree projection, the
      # declared relocation, attic + pre-merge mass-deletion breaker),
      # returning a Nabu::FetchReport pinning the upstream commit. No
      # network in tests: exercised against local git repositories. A Shell
      # failure aborts the sync as Nabu::FetchError; a tripped breaker as
      # Nabu::SyncAborted (+force+ overrides).
      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   ref: upstream_ref, subtree: upstream_subtree,
                   relocation: Nabu::GitFetch::Relocation.new(from: relocated_from))
      end

      private

      # The upstream repo URL. Resolved through the overridable #manifest (not
      # the lexical MANIFEST constant) so a subclass whose manifest names
      # another repository fetches THAT one. Split out — like the three
      # readers below, which resolve the subclass's own constants — so fetch
      # tests can point a singleton at local git tmpdirs (the Perseus/UD test
      # pattern), keeping fetch off the network.
      def repo_url
        manifest.upstream_url
      end

      def upstream_ref = self.class::UPSTREAM_REF

      def upstream_subtree = self.class::SUBTREE

      def relocated_from = self.class::RELOCATED_FROM

      def document_refs(workdir)
        Dir.glob(File.join(workdir, "*.xml")).filter_map do |path|
          header = peek_source(path)
          next unless header

          Nabu::DocumentRef.new(
            # source_id follows the (possibly subclassed) manifest — "torot" for
            # the TOROT sibling — while the urn namespace stays the literal
            # "proiel": TOROT's source ids share the PROIEL id-space, so both
            # corpora mint under one namespace on purpose (see Torot's header).
            source_id: manifest.id,
            id: "urn:nabu:proiel:#{header[:id]}",
            path: File.expand_path(path),
            metadata: { "language" => header[:language], "title" => header[:title] }
          )
        end.sort_by(&:id)
      end

      # Cheap Reader peek at a file's <source> header: id + language attributes
      # and the source <title> text, stopping at the first <div> (the header is
      # near the top, so a treebank file is read only a few KB in). Returns nil —
      # skip the file — when no <source> is found or the XML is malformed. Never
      # DOMs the multi-MB body.
      def peek_source(path)
        id = language = title = nil
        in_source = false
        capture_title = false
        File.open(path, "r") do |io|
          reader = Nokogiri::XML::Reader(io, path)
          reader.each do |node|
            case node.node_type
            when Nokogiri::XML::Reader::TYPE_ELEMENT
              case node.name
              when "source"
                in_source = true
                id = node.attribute("id")
                language = node.attribute("language")
              when "title"
                capture_title = true if in_source && title.nil?
              when "div"
                break
              end
            when Nokogiri::XML::Reader::TYPE_TEXT, Nokogiri::XML::Reader::TYPE_CDATA
              if capture_title
                title = node.value.to_s.strip
                capture_title = false
              end
            end
          end
        end
        id.nil? ? nil : { id: id, language: language, title: title }
      rescue Nokogiri::XML::SyntaxError
        nil
      end
    end
  end
end
