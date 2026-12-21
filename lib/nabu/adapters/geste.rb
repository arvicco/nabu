# frozen_string_literal: true

require_relative "geste_tei_parser"

module Nabu
  module Adapters
    # Geste — "un corpus de chansons de geste", dir. Jean-Baptiste Camps
    # (École nationale des chartes, with Elena Albarran, Alice Cochet and
    # Lucence Ing; 2016–), the git repository github.com/Jean-Baptiste-Camps/
    # Geste (Zenodo concept DOI 10.5281/zenodo.1744918; the last push
    # 2021-09-14). Old French epic in TEI P5: digitized editions (ed_*) and
    # fresh manuscript transcriptions (transcr_*) of Floovant, Gui de
    # Bourgogne, Otinel, Aspremont, Fierabras, the Lorrain cycle (Garin le
    # Lorrain, Gerbert de Metz, Hervis de Mes, Anseïs de Metz), Girart de
    # Vienne, Aymeri de Narbonne, the Mort Aymeri, Huon de Bordeaux, Doon de
    # la Roche, Florence de Rome, the Reine Sebile, the Siège d'Antioche —
    # lemmatized with POS and morphology. GesteTeiParser reads the files.
    #
    # == Delivery grains (the repository tree at HEAD, censused 2026-12-21)
    #
    # - xml_gold/*.xml — 26 files whose linguistic annotation upstream has
    #   reviewed ("annotation linguistique revue", README): TAKEN, one
    #   document each; their tokens index on the source's gold default.
    # - xml_silver/*.xml — 8 files with the annotation unreviewed: TAKEN,
    #   their passages declaring lemma_tier silver wherever they carry
    #   lemmas (the files read at census carry @lemma="" or none — the
    #   silver label is upstream's, the lemmas mostly not yet there). One of
    #   them, ed_OtinG.xml, is an earlier unnumbered working copy of the
    #   Guessard Otinel that ed_OtinG_pos.xml carries numbered and
    #   tokenized (both root xml:id "ed_OtinG"): SKIPPED by rule as
    #   superseded while its successor is present.
    # - xml_src/*.xml — 6 working documents, the sources of the gold
    #   transcriptions (README: "documents de travail"): SKIPPED by rule.
    # - tsv/*.tsv (26) and txt/**/*.txt (the abbr-graphem / allogr / norm /
    #   token exports, 51) — the same texts serialized again by upstream's
    #   XSLT: SKIPPED by rule.
    # - odd/, dtd/, css/, xsl/, doc/ — the encoding model, the entity DTD
    #   the transcriptions load, stylesheets, transformations and the
    #   annotation documentation: no text grain.
    #
    # Reconciliation: README names the three canonical folders; the tree
    # holds 26 + 8 TEI files there = 34 = 33 documents taken + 1 superseded
    # copy. Upstream advertises no line or token total (the Zenodo v02
    # record lists only release notes).
    #
    # == Identity
    #
    # urn:nabu:geste:<file stem> — the stem is upstream's own id and file
    # name ("ed_GarLorrBe2", "transcr_Otin_A"), unique across both folders;
    # the root xml:id is NOT used (ed_HuonG.xml carries "ed_GuiBourgG", a
    # copy slip upstream). Passages: <urn>:<l/@n>.
    #
    # == Axes
    #
    # - Language: every passage is fro (Old French). The header's dominant
    #   <language @ident> (fro, or xno for the Anglo-Norman witnesses and
    #   the Hatton Antioche fragments) rides as the "language" facet, and a
    #   lect facet rule stages the xno ones.
    # - Dates: the composition date the header types dateComposition
    #   (mostly the DEAF's dating, @resp kept), else an untyped <creation>
    #   origDate (the Otinel edition: Guessard and Michelant's dating) —
    #   the WORK's era, class "composition"; the manuscript date rides
    #   "manuscript_date", metadata only.
    # - Places: the typed lieuComposition rides raw as "composition_place";
    #   when it names ONE region (PLACE_FOLDS) that region is the "place" —
    #   a scripta localization standing in for the place of composition
    #   (the ppchy precedent). Dialect-trait mixes ("traits champ. et pic"),
    #   compass points ("Sud-Est", "Est") and "anglo-normand" name no
    #   place, declared.
    # - Works: TEI/@corresp is the Jonas number (IRHT's repertory of
    #   medieval French texts) — "jonas" metadata; the work registry files
    #   the editions and transcriptions of one poem under it.
    #
    # == License
    #
    # README (read 2026-12-21): "Les textes médiévaux sont du domaine
    # public." (Public Domain Mark 1.0) and "Le reste est mis à disposition
    # selon une licence Creative Commons Attribution - Partage dans les
    # Mêmes Conditions 4.0 International (CC BY-SA 4.0)."; every file's
    # <availability> carries the same two <licence>s → attribution.
    class Geste < Nabu::Adapter
      SLUG = "geste"
      URN_PREFIX = "urn:nabu:#{SLUG}:".freeze
      LANGUAGE = "fro"

      # Taken folders → the annotation status upstream's README gives them.
      FOLDERS = { "xml_gold" => "gold", "xml_silver" => "silver" }.freeze

      # A working copy → the file that supersedes it (skipped only while
      # the successor is present).
      SUPERSEDED = { "xml_silver/ed_OtinG.xml" => "xml_silver/ed_OtinG_pos.xml" }.freeze

      SKIP_GRAINS = [
        [["xml_src/*.xml"], "working source file(s) of the transcriptions (xml_src)"],
        [["tsv/*.tsv"], "tsv export(s) of the annotated texts"],
        [["txt/**/*.txt"], "plain-text export(s) (txt/abbr-graphem, allogr, norm, token)"]
      ].freeze

      # The lieuComposition labels that name one region (DEAF abbreviations
      # and plain names, censused over all 34 headers 2026-12-21) → the
      # region; "?" keeps the cataloguer's doubt.
      PLACE_FOLDS = {
        "pic." => "Picardie", # DEAF: picard — Florence de Rome
        "Picardie" => "Picardie", # Huon de Bordeaux
        "champ.sept." => "Champagne", # DEAF: champenois septentrional — Gerbert de Metz
        "champ.mérid." => "Champagne", # DEAF: champenois méridional — Girart de Vienne
        "Lorraine" => "Lorraine", # Doon de la Roche
        "Lorr. ?" => "Lorraine?", # DEAF, doubted — Hervis de Mes
        "flandr." => "Flandre", # DEAF: flandrien — Anseïs de Metz
        "Sicile?" => "Sicile?" # the Aspremont editors' doubted Sicily
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Geste — un corpus de chansons de geste (dir. J.-B. Camps)",
        license: "Medieval texts domaine public (Public Domain Mark 1.0); encoding and linguistic annotation " \
                 "CC BY-SA 4.0 — the repository README and every file's <licence>",
        license_class: "attribution",
        upstream_url: "https://github.com/Jean-Baptiste-Camps/Geste",
        parser_family: "geste-tei",
        credit: "Geste: un corpus de chansons de geste, dir. Jean-Baptiste Camps, avec la collab. d'Elena " \
                "Albarran, Alice Cochet & Lucence Ing, Paris, 2016-…, doi:10.5281/zenodo.1744918, CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      def self.parallel_parse? = true

      # The region a lieuComposition label names, or nil.
      def self.place_for(label)
        PLACE_FOLDS[label.to_s.strip]
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      # One ref per taken TEI file: gold, then silver, by file name.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        FOLDERS.each do |folder, annotation|
          Dir.glob(File.join(workdir, folder, "*.xml")).each do |path| # Dir.glob sorts
            relative = File.join(folder, File.basename(path))
            next if superseded?(workdir, relative)

            yield ref_for(path, relative, annotation)
          end
        end
      end

      def discovery_skips(workdir)
        skipped = 0
        notes = []
        SKIP_GRAINS.each do |globs, label|
          count = globs.sum { |glob| Dir.glob(File.join(workdir, glob)).count { |path| File.file?(path) } }
          next if count.zero?

          skipped += count
          notes << "#{count} #{label} skipped by rule"
        end
        superseded = SUPERSEDED.keys.count { |relative| superseded?(workdir, relative) }
        if superseded.positive?
          skipped += superseded
          notes << "#{superseded} superseded copy (ed_OtinG.xml — ed_OtinG_pos.xml carries the edition) skipped by rule"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: 0, notes: notes)
      end

      def parse(document_ref)
        result = parser.text(document_ref.path)
        document = build_document(document_ref, result.meta)
        silver = document_ref.metadata["annotation"] == "silver"
        result.lines.each do |line|
          annotations = line.annotations
          annotations = annotations.merge("lemma_tier" => "silver") if silver && annotations.key?("tokens")
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{line.citation}", language: LANGUAGE,
                                        text: line.text, annotations: annotations, sequence: document.size)
        end
        raise ParseError, "#{document_ref.path}: no verse lines in <body>" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      # Split out so the fetch test can point a singleton at a local repo.
      def repo_url = manifest.upstream_url

      def parser
        @parser ||= GesteTeiParser.new
      end

      def superseded?(workdir, relative)
        successor = SUPERSEDED[relative]
        successor && File.file?(File.join(workdir, relative)) && File.file?(File.join(workdir, successor))
      end

      def ref_for(path, relative, annotation)
        Nabu::DocumentRef.new(
          source_id: SLUG, id: "#{URN_PREFIX}#{File.basename(path, '.xml')}", path: File.expand_path(path),
          metadata: { "file" => relative, "annotation" => annotation }
        )
      end

      def build_document(document_ref, header)
        meta = document_ref.metadata.slice("file", "annotation")
        meta.merge!(header.slice("type", "jonas", "editors", "title_sub", "manuscript", "manuscript_date",
                                 "composition_place", "languages", "licences"))
        meta["date"] = composition_date(header["composition_date"]) if header["composition_date"]
        place = self.class.place_for(header["composition_place"])
        meta["place"] = place if place
        dominant = header["languages"]&.first&.fetch("ident")
        meta["facets"] = { "language" => { "value" => dominant } } if dominant
        title = [header["title"], header["title_sub"]].compact.join(" — ")
        Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: title.empty? ? nil : title,
                           canonical_path: document_ref.path, metadata: meta)
      end

      # The header's composition dating → the timeline's structured date,
      # its own labeled class; the basis names the file's typing and resp.
      def composition_date(date)
        typed = date["type"] == "dateComposition" ? "dateComposition" : "untyped creation date"
        detail = [date["resp"], date["cert"] && "cert #{date['cert']}"].compact.join(", ")
        { "not_before" => date["not_before"], "not_after" => date["not_after"], "raw" => date["raw"],
          "class" => "composition", "basis" => detail.empty? ? typed : "#{typed} (#{detail})" }.compact
      end
    end
  end
end
