# frozen_string_literal: true

require_relative "papygreek_parser"

module Nabu
  module Adapters
    # The PapyGreek Treebanks — Greek documentary papyri and ostraca
    # (ca. 300 BCE–700 CE) annotated by hand for lemma, morphology and
    # dependency syntax under the AGDT 2.0 guidelines, in two layers: the
    # original spelling and the editors' regularization (Digital Grammar of
    # Greek Documentary Papyri, University of Helsinki; Vierros, Henriksson,
    # Yordanova and the annotators each file names). The texts are the
    # papyri.info (IDP) editions; every tree was annotated in Arethusa and
    # reviewed by the project's review board (README) — the trees are the
    # hand annotation, so lemma tier gold (the default). A thin composition
    # of the agdt-xml family (PapygreekParser); the adapter owns identity,
    # the metadata mining and the fetch.
    #
    # == Identity
    #
    # document urn  urn:nabu:papygreek:<file name less .xml>, e.g.
    #               urn:nabu:papygreek:p.giss.apoll.1 (upstream's own
    #               name, document_meta @name — the papyri.info series and
    #               number; unique across the release)
    # passage urn   <document urn>:<sentence @id>
    #
    # == The link to the held papyri
    #
    # Every file carries the Trismegistos and HGV numbers of its papyrus
    # (document_meta @tm_id, @hgv_id; a papyrus edited as two texts lists
    # both, space-separated). The TM numbers ride metadata "related" as
    # "tm:<n>" reference edges — the scheme papyri-ddbdp's editions carry,
    # so a PapyGreek tree and the DDbDP edition of the same papyrus meet at
    # the Trismegistos hub; tm_nr / hgv ride verbatim. The same-sentence
    # link is not declared: papyri-ddbdp's passages are edition LINES and
    # not gold, and no other held gold source carries these trees (GLAUx's
    # hand-annotated sentences are the AGDT, Gorman, Pedalion, PROIEL and
    # Harrington trees), so no copy of a PapyGreek sentence is held twice.
    #
    # == Dating and places
    #
    # document_meta's date_not_before / date_not_after (signed years, the
    # IDP/HGV envelope) are the document's own writing date — no class;
    # one-sided where upstream gives one bound (44 files lack the first, 31
    # the second). place_name is the IDP region label, "Egypt: U15" (an
    # Upper/Lower Egyptian nome number), "Egypt: Eastern Desert", "Jordan":
    # the country before the colon is the place claim, the label rides
    # verbatim as place_label (the nome number is a region code, never
    # resolved here — the TM edge reaches the DDbDP edition's own HGV place,
    # declared coarseness); 46 files leave it empty.
    #
    # == Kind
    #
    # Each hand's text type (EVWRIT's categories, three levels) is mined:
    # "genre" joins the distinct "<HYPERCATEGORY>: <category>" labels with
    # " | " (config/kind_map.yml folds them); the hands with their text
    # types and persons (PapyGreek person ids, TM person ids, roles) ride
    # metadata "hands".
    #
    # == Upstream count reconciliation (v3.0, 2026-12-13)
    #
    # README: "Text count 558 · Sentence count 4557 · Token count 65702";
    # documentary/ serves 558 files under 44 series directories, the only
    # delivery grain (README, LICENSE beside it). Dry parse of all 558
    # through this adapter: 558 documents / 4,554 passages, 0 errors — the
    # three sentences short hold placeholder nodes only (no surface);
    # 65,699 tokens ride the passages (the other 3 are those sentences'),
    # 2,074 of them artificial, 55,057 carrying a lemma (gold).
    #
    # == License (provenance facts)
    #
    # README: "The treebanks are licensed under a CC BY-SA 4.0 License (see
    # LICENSE file)"; LICENSE is the CC BY-SA 4.0 legal code
    # ("Attribution-ShareAlike 4.0 International") → class attribution.
    class Papygreek < Adapter
      REPO_URL = "https://github.com/papygreek/papygreek-treebanks"
      RELEASE_TAG = "v3.0"
      TEXTS = "documentary"
      LANGUAGE = "grc"
      PRODUCER = "papygreek"

      MANIFEST = Nabu::SourceManifest.new(
        id: "papygreek",
        name: "PapyGreek Treebanks — Greek documentary papyri (orig and reg layers)",
        license: "CC BY-SA 4.0 (README, verbatim: \"The treebanks are licensed under a CC BY-SA 4.0 License " \
                 "(see LICENSE file)\"; LICENSE: \"Attribution-ShareAlike 4.0 International\")",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "agdt-xml"
      )

      def self.manifest = MANIFEST

      # The Trismegistos concordance edges (metadata "related" "tm:<n>").
      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        LibraryReferences.new(catalog: catalog, journal: journal, producer: PRODUCER)
      end

      # The document date envelope (class note), or nil.
      def self.date_for(meta)
        not_before, not_after = meta.values_at("date_not_before", "date_not_after").map { |v| year(v) }
        return nil if not_before.nil? && not_after.nil?

        raw = [meta["date_not_before"], meta["date_not_after"]].map(&:to_s).reject(&:empty?).uniq.join("–")
        { "not_before" => not_before, "not_after" => not_after, "raw" => raw }.compact
      end

      def self.year(value)
        value.to_s.match?(/\A-?\d+\z/) ? Integer(value, 10) : nil
      end
      private_class_method :year

      # The "<HYPERCATEGORY>: <category>" labels of the hands, distinct, in
      # hand order; a hand without a category names none.
      def self.genre_labels(hands)
        hands.filter_map do |hand|
          type = hand["text_type"] || {}
          next if type["category"].to_s.empty?

          [type["hypercategory"], type["category"]].compact.join(": ")
        end.uniq
      end

      # One DocumentRef per file, sorted by urn.
      def discover(workdir, &)
        return enum_for(:discover, workdir) unless block_given?

        Dir.glob(File.join(workdir, TEXTS, "*", "*.xml")).map do |path|
          DocumentRef.new(source_id: manifest.id, id: "urn:nabu:papygreek:#{File.basename(path, '.xml')}",
                          path: File.expand_path(path))
        end.sort_by(&:id).each(&)
      end

      def parse(document_ref)
        path = document_ref.path
        header = PapygreekParser.header(path)
        raise ParseError, "#{path}: xml:lang #{header.lang.inspect}, not Ancient Greek" unless header.lang == LANGUAGE

        meta = header.document_meta
        PapygreekParser.new.parse(path, urn: document_ref.id, language: LANGUAGE,
                                        title: meta["name"].to_s.delete_suffix(".xml"),
                                        metadata: metadata(header, meta))
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, ref: RELEASE_TAG)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL

      def metadata(header, meta)
        tm = meta["tm_id"].to_s.split.grep(/\A\d+\z/).uniq
        label = meta["place_name"].to_s.strip
        genres = self.class.genre_labels(header.hands)
        {
          "papygreek_id" => header.text_id,
          "series" => meta["series_name"],
          "series_type" => meta["series_type"],
          "tm_nr" => meta["tm_id"],
          "hgv" => meta["hgv_id"],
          "related" => (tm.map { |id| "tm:#{id}" } unless tm.empty?),
          "date" => self.class.date_for(meta),
          "place" => (label.split(":").first.strip unless label.empty?),
          "place_label" => (label unless label.empty?),
          "genre" => (genres.join(" | ") unless genres.empty?),
          "hands" => header.hands,
          "annotators" => header.annotators.map { |a| annotator_line(a) }.uniq,
          "annotation_format" => header.version && "aldt #{header.version}"
        }.compact
      end

      def annotator_line(annotator)
        detail = [annotator["layer"], annotator["date"]].compact.join(", ")
        [annotator["name"], annotator["role"]].compact.join(" — ") + (detail.empty? ? "" : " (#{detail})")
      end
    end
  end
end
