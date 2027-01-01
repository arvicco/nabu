# frozen_string_literal: true

require "nokogiri"

require_relative "../fetch/file_fetch"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # gloss-vibe: Gloss-ViBe, the Vienna Bede — Bernhard Bauer's digital
    # edition (Graz, GAMS object o:glossvibe.bvi, issued 2023; Horizon 2020
    # Marie Skłodowska-Curie grant 101019035) of Vienna, Österreichische
    # Nationalbibliothek, Cod. 15298 (olim Suppl. 2698): four folios of
    # Bede's De temporum ratione, chapters VII–XXII, in one Insular hand of
    # the late 8th to early 9th century, with the Latin and Old Irish glosses
    # written on them, and the parallel glosses of three other manuscripts
    # on the same words — Angers, BM 477 (Latin and Old Breton), Karlsruhe,
    # BLB Aug. perg. 167 (Latin and Old Irish) and St Gallen 251 (Latin).
    # The Bede text is transcribed line by line from the facsimile,
    # abbreviations expanded; every gloss word is lemmatized (the Latin
    # ones linked to LiLa), parsed and translated.
    #
    # == Upstream and grains (read 2026-12-31)
    #
    # ONE TEI file, https://gams.uni-graz.at/o:glossvibe.bvi/TEI_SOURCE
    # (1,349,189 B): the teiHeader, a <facsimile> of eight surfaces (the
    # line zones of the page images — not text, not taken) and the body:
    # 13 chapter <div>s. The GAMS object's other datastreams (the page
    # images over IIIF, the HTML view) are renderings, never requested.
    #
    #   chapter (<div type="chapter">)    THE DOCUMENT — 13, the Vienna codex's
    #                                     text and glosses (urn:…:VII)
    #   its parallel glosses              a second document per chapter — 13
    #                                     (urn:…:VII-parallel)
    #   Bede line (leaf <ab>)             a passage, cited l<n> in the chapter
    #   gloss (<gloss xml:id>)            a passage, cited by upstream's id
    #   parallel gloss (<rdg xml:id>)     a passage of the chapter's parallel
    #                                     document, cited by upstream's id
    #   gloss word (<w>)                  annotations "tokens"
    #
    # == The Irish glosses are held already (the twin decision)
    #
    # The Old Irish glosses of this manuscript are held as corph
    # urn:nabu:corph:0058 ("Vienna Bede Minor Glosses", 73 sentences, the
    # CorPH text after Thesaurus Palaeohibernicus), and the Karlsruhe
    # Bede's as urn:nabu:corph:0022. Gloss-ViBe's Irish is the same gloss
    # text in a new edition — not the same edition, so it cannot be a
    # declared "same_text" twin (Query::DeclaredTwins folds only second
    # holdings of one edition), and two unrelated holdings of one Irish
    # text are refused. So only what is new is taken: the Bede text, the
    # Latin glosses, the Latin and Old Breton parallel glosses, and the
    # Irish glosses corph does not hold.
    #
    # The rule, per Irish-labelled unit (ana "#sga", alone or with "#la"):
    # - a Vienna gloss naming its CorPH sentence (<ref type="CorPH">S0058-2
    #   </ref>; 71 glosses, 71 of corph 0058's 73 sentences) is HELD — left,
    #   listed on the chapter's "held_elsewhere" as
    #   urn:nabu:corph:0058:S0058-2; a parallel gloss on it names that
    #   sentence as "parallel_to_held";
    # - BVi.01c16.12 carries no reference but is S0058-12 word for word
    #   ("is do árrachtu grene hitá in céin naili", compared 2026-12-31;
    #   HELD_UNREFERENCED) — held the same way;
    # - the other 8 Irish glosses without a reference are absent from corph
    #   0058 (corph's two unreferenced sentences are S0058-12 and "felire",
    #   S0058-48, which no Vienna gloss reads; a live search found none of
    #   the eight) — NEW, taken as sga passages;
    # - the 21 Irish readings are all the Karlsruhe witness's (BCr), whose
    #   Irish glosses are corph 0022 (three compared: BCr.31d54 "da llae for
    #   óenlittir" = S0022-64, BCr.32a12 "félire" = S0022-65, BCr.32a16
    #   "túas i nochtur" = S0022-67) — HELD, listed with their witness.
    #
    # Also left, by rule and counted on the chapter's "not_taken": the
    # signes de renvoi (reference marks, no text), the scribal corrections
    # of the Bede text (carried on the chapter's "corrections" with their
    # target instead) and the marginal numbers and unlabeled marks (a
    # gloss with no language label).
    #
    # == Text
    #
    # CelticLeiden's policy: <choice> reads its <expan> (the abbreviation
    # and its mark drop), <supplied> prints in square brackets, <gap/> as
    # "[…]", a self-closed <g/> contributes nothing; a <w> is one word (the
    # pretty-printer's whitespace inside it is not word division); <note>,
    # <ref>, nested glosses and readings are never text. A Bede line is its
    # leaf <ab> (the #line abs, the table cells, the later hand's shelfmark
    # line on fol. 1r); a gloss is its <lem> (or its own content); a
    # reading its <rdg>.
    #
    # == Layers and axes
    #
    # Gloss and reading passages carry "tokens" (form, lemma — homograph
    # numbers "_1" kept verbatim, stripped at the lemma index — lemma_ref,
    # pos, msd), "translation" (the English of <note type="translation">),
    # "glossing" (the Latin equivalent of <note type="glossing">), "target"
    # (the Jones-edition anchor, Jon_297_25a = p. 297, l. 25) and
    # "latin_lemma" (the Bede words the gloss sits on), "gloss_type" and
    # "subtype", the folio/column/edition page and the IIIF crop
    # ("facsimile"). Upstream's "???" (meaning not known) in a translation
    # or glossing note is an absence and mints nothing. A reading names its
    # witness and the gloss it parallels ("parallel_to"). Every passage
    # carries "folio", "column" and "edition_page" (Jones's CCSL edition)
    # where the file has them. Date — the manuscript's, upstream's "Late
    # 8th to early 9th century." → 767–833 (the pomic reading of the same
    # phrase), on the chapter documents only: the file's witness list
    # names Angers, Karlsruhe and St Gallen and dates none of them, so the
    # parallel documents carry no date (their "date_scope" says why)
    # rather than the Vienna codex's. Place — none: upstream's origPlace is "Unknown, but
    # 'somehow connected with the Karlsruhe Bede'"; Vienna is the holding
    # library ("repository"). Language — lat for the Bede text and the
    # Latin glosses (the numeral glosses too), obt for the Old Breton
    # readings ("#obt", "#la #obt"), sga for the new Irish glosses.
    #
    # == Counts (dry parse of the full file, 2026-12-31)
    #
    # 26 documents (13 chapters, 13 parallel documents) / 942 passages
    # (re-counted 2027-01-01): 714 Bede lines; 102 Vienna glosses (94
    # Latin, 8 Irish); 126 parallel glosses (118 Latin, 8 Old Breton —
    # Angers 74, Karlsruhe 36, St Gallen 16). Held and left: 72 Vienna
    # Irish glosses (corph 0058) and 21 Karlsruhe Irish readings (corph
    # 0022). Not taken: 42 signes de renvoi, 53 corrections, 15 numbers,
    # 20 unlabeled. Reconciliation with the file's 304 <gloss> elements:
    # 102 taken + 72 held + 130 not taken. The project names no other
    # count.
    #
    # == License
    #
    # In-file: <licence n="text" target="https://creativecommons.org/
    # licenses/by/4.0">Creative Commons BY 4.0</licence> (and the same for
    # the facsimile) → attribution.
    class GlossVibe < Nabu::Adapter
      SLUG = "gloss-vibe"
      URN_PREFIX = "urn:nabu:#{SLUG}:".freeze
      OBJECT_URL = "https://gams.uni-graz.at/o:glossvibe.bvi"
      FILE_URL = "#{OBJECT_URL}/TEI_SOURCE".freeze
      FILENAME = "glossvibe.bvi.xml"
      TEI = "http://www.tei-c.org/ns/1.0"
      XML_NS = "http://www.w3.org/XML/1998/namespace"

      MANUSCRIPT = "Vienna, Österreichische Nationalbibliothek, Cod. 15298 (olim Suppl. 2698)"
      REPOSITORY = "Vienna, Österreichische Nationalbibliothek"
      WORK = "Bede, De temporum ratione"
      EDITION = "Bernhard Bauer, Gloss-ViBe: the Vienna Bede (GAMS o:glossvibe.bvi, 2023)"
      DATE = { "not_before" => 767, "not_after" => 833,
               "raw" => "Late 8th to early 9th century." }.freeze
      CORPH_DOCUMENT = "urn:nabu:corph:0058"
      # The Karlsruhe Bede's Irish glosses (the BCr witness).
      CORPH_KARLSRUHE = "urn:nabu:corph:0022"
      # Vienna Irish glosses the file gives no CorPH reference for, found
      # in corph 0058 by comparison (the class comment).
      HELD_UNREFERENCED = { "BVi.01c16.12" => "S0058-12" }.freeze
      # A chapter's parallel glosses (the other manuscripts' readings) are
      # their own document, <chapter id>-parallel: the file dates only the
      # Vienna codex.
      PARALLEL_SUFFIX = "-parallel"
      PARALLEL_TITLE = " — parallel glosses of other manuscripts"

      # A gloss's or reading's language label → the passage language (an
      # Irish-labelled unit not held in corph reads sga).
      IRISH = "#sga"
      # Upstream's mark for a meaning or reading not known.
      UNKNOWN = "???"
      # Textless gloss subtypes, counted by name on "not_taken" (any other
      # gloss without a language label counts as "unlabeled").
      MARKS = %w[signe_de_renvoi number].freeze
      LANGUAGES = { "#la" => "lat", "#Numeral" => "lat", "#obt" => "obt", "#la #obt" => "obt",
                    "#sga" => "sga", "#la #sga" => "sga" }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Gloss-ViBe — the Vienna Bede (Bernhard Bauer, Graz GAMS)",
        license: "CC BY 4.0 — the file's own <licence n=\"text\"> (Creative Commons BY 4.0, text and " \
                 "facsimile). Credit: Bernhard Bauer, Gloss-ViBe, University of Graz (GAMS o:glossvibe.bvi, " \
                 "2023); Horizon 2020 MSCA grant 101019035",
        license_class: "attribution",
        upstream_url: OBJECT_URL,
        parser_family: "glossvibe-tei"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: FILE_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      def initialize
        super
        @corpus = {}
      end

      def discover(workdir)
        return enum_for(:discover, workdir) unless block_given?

        path = File.expand_path(File.join(workdir, FILENAME))
        return unless File.file?(path)

        corpus_for(path).each_key do |chapter|
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{chapter}", path: path,
                                      metadata: { "chapter" => chapter })
        end
      end

      def parse(document_ref)
        chapter = corpus_for(document_ref.path)[document_ref.metadata.fetch("chapter")] or
          raise Nabu::ParseError, "#{document_ref.path}: no chapter #{document_ref.id}"

        document = Document.new(urn: document_ref.id, language: "lat", title: chapter[:title],
                                canonical_path: document_ref.path, metadata: chapter[:metadata])
        chapter[:units].each_with_index do |unit, sequence|
          document << Passage.new(urn: "#{document_ref.id}:#{unit[:id]}", language: unit[:language],
                                  text: unit[:text], annotations: unit[:annotations], sequence: sequence)
        end
        document
      end

      # The living edition is fetched whole; a changed body is an update
      # (no hard pin — GAMS serves the current state of the object).
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::FileFetch.new(url: FILE_URL, dir: workdir, filename: FILENAME,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def corpus_for(path)
        @corpus[path] ||= Reader.new(path).chapters
      end

      # One pass over the body in document order: the folio, column and
      # Jones page run across chapter boundaries.
      class Reader
        def initialize(path)
          @path = path
          @xml = Nokogiri::XML(SourceRead.utf8_file(path, label: SLUG), &:strict)
          @ns = { "t" => TEI }
          @state = { "folio" => nil, "column" => nil, "edition_page" => nil }
          @chapters = {}
        rescue Nokogiri::XML::SyntaxError => e
          raise Nabu::ParseError, "#{path}: #{e.message}"
        end

        def chapters
          body = @xml.at_xpath("//t:text/t:body", @ns) or raise Nabu::ParseError, "#{@path}: no <body>"
          @anchors = body.xpath(".//t:seg[@type='gloss_anchor'][@xml:id]", @ns).to_h do |seg|
            [xml_id(seg), squash(read(seg))]
          end
          @witnesses = @xml.xpath("//t:listWit/t:witness", @ns).to_h do |wit|
            [wit.attribute_with_ns("id", XML_NS).value, squash(wit.text)]
          end
          walk(body)
          raise Nabu::ParseError, "#{@path}: no chapter <div>" if @chapters.empty?

          @chapters
        end

        private

        def walk(node)
          node.element_children.each do |child|
            case child.name
            when "pb", "cb" then milestone(child)
            when "div" then child["type"] == "chapter" ? chapter(child) : walk(child)
            when "ab" then leaf?(child) ? line(child) : walk(child)
            when "gloss" then gloss(child)
            else walk(child)
            end
          end
        end

        def milestone(node)
          if node.name == "cb"
            @state["column"] = node["n"]
          elsif node["type"] == "edition"
            @state["edition_page"] = node["n"]
          else
            @state["folio"] = node["n"]
            @state["column"] = nil
          end
        end

        def chapter(div)
          id = div.attribute_with_ns("id", XML_NS)&.value or raise Nabu::ParseError, "#{@path}: chapter without id"
          title = "Vienna Bede, c. #{squash(div['n'])}"
          @current = { title: Normalize.nfc(title), units: [], lines: 0, metadata: chapter_metadata(div, id) }
          @parallel = { title: Normalize.nfc("#{title}#{PARALLEL_TITLE}"), units: [],
                        metadata: parallel_metadata(div, id) }
          @chapters[id] = @current
          walk(div)
          finish_chapter
          finish_parallel(id)
          @current = @parallel = nil
        end

        def chapter_metadata(div, id)
          {
            "chapter" => squash(div["n"]), "work" => WORK, "manuscript" => MANUSCRIPT, "repository" => REPOSITORY,
            "date" => DATE.dup,
            "date_scope" => "the Vienna codex's alone: the parallel glosses of other manuscripts on this " \
                            "chapter are #{URN_PREFIX}#{id}#{PARALLEL_SUFFIX}, undated in the file",
            "script" => "Latn", "edition" => EDITION,
            "held_elsewhere" => [], "corrections" => [], "not_taken" => Hash.new(0)
          }
        end

        def parallel_metadata(div, id)
          {
            "chapter" => squash(div["n"]), "work" => WORK, "parallel_to_document" => "#{URN_PREFIX}#{id}",
            "date_scope" => "none: the file's witness list (Angers, Karlsruhe, St Gallen) states no date for " \
                            "these manuscripts, and the Vienna codex's date is not theirs",
            "script" => "Latn", "edition" => EDITION
          }
        end

        # The chapter's parallel glosses as their own document, the
        # manuscripts they come from in the witness list's order; no
        # document when the chapter has none.
        def finish_parallel(id)
          return if @parallel[:units].empty?

          named = @parallel[:units].map { |unit| unit[:annotations]["witness_id"] }.uniq
          @parallel[:metadata]["manuscripts"] = @witnesses.filter_map { |wit, name| name if named.include?(wit) }
          @parallel[:metadata] = deep_nfc(@parallel[:metadata])
          @chapters["#{id}#{PARALLEL_SUFFIX}"] = @parallel
        end

        def finish_chapter
          meta = @current[:metadata]
          meta["folios"] = @current[:units].filter_map { |unit| unit[:annotations]["folio"] }.uniq
          meta["edition_pages"] = @current[:units].filter_map { |unit| unit[:annotations]["edition_page"] }.uniq
          meta["not_taken"] = meta["not_taken"].to_h
          %w[held_elsewhere corrections not_taken folios edition_pages].each do |key|
            meta.delete(key) if meta[key].empty?
          end
          @current[:metadata] = deep_nfc(meta)
        end

        # An <ab> holding no <ab>: a line of the Bede text.
        def leaf?(abx) = abx.at_xpath("./t:ab", @ns).nil?

        def line(abx)
          text = squash(read(abx))
          unless text.empty? || @current.nil?
            @current[:lines] += 1
            annotations = place_notes
            anchors = abx.xpath(".//t:seg[@type='gloss_anchor']", @ns).filter_map { |seg| xml_id(seg) }
            annotations["anchors"] = anchors unless anchors.empty?
            push("l#{@current[:lines]}", "lat", text, annotations)
          end
          abx.xpath(".//t:gloss", @ns).each { |inner| gloss(inner) if inner.ancestors("gloss").empty? }
          # A page or column break inside a line takes effect after it.
          abx.xpath(".//t:pb | .//t:cb", @ns).each { |mark| milestone(mark) }
        end

        def gloss(node)
          return if @current.nil?

          meta = @current[:metadata]
          id = xml_id(node)
          ana = node["ana"].to_s.strip
          if ana.include?(IRISH) && (held = corph_sentence(node))
            meta["held_elsewhere"] << { "gloss" => id, "language" => ana, "corph" => held }
          elsif node["subtype"] == "correction"
            meta["corrections"] << { "target" => node["target"].to_s.delete_prefix("#"), "text" => squash(read(node)) }
            meta["not_taken"]["correction"] += 1
          elsif (language = LANGUAGES[ana]) && id
            emit_gloss(node, id, language)
          else
            meta["not_taken"][MARKS.include?(node["subtype"]) ? node["subtype"] : "unlabeled"] += 1
          end
          readings(node)
        end

        def emit_gloss(node, id, language)
          lem = node.at_xpath("./t:app/t:lem", @ns)
          body = lem || node
          text = squash(read(body))
          return @current[:metadata]["not_taken"]["empty"] += 1 if text.empty?

          annotations = place_notes.merge(gloss_notes(node, id))
          tokens = tokens(body)
          annotations["tokens"] = tokens unless tokens.empty?
          push(id, language, text, annotations)
        end

        def gloss_notes(node, id)
          target = node["target"].to_s.delete_prefix("#")
          notes = { "gloss_type" => node["type"], "subtype" => node["subtype"],
                    "target" => target.empty? ? nil : target,
                    "latin_lemma" => @anchors[target], "facsimile" => node["facs"],
                    "thesaurus" => node.at_xpath("./t:ref[@type='Thesaurus']", @ns)&.text&.then { squash(_1) } }
          notes.merge(notes_for(node, id)).compact.reject { |_key, value| value.respond_to?(:empty?) && value.empty? }
        end

        # <note type="translation|glossing" target="#id"> anywhere inside
        # the gloss's own app (the notes sit beside the lem or the rdg).
        def notes_for(node, id)
          notes = node.xpath(".//t:note[@target='##{id}']", @ns)
          { "translation" => note_text(notes.find { |note| note["type"] == "translation" }),
            "glossing" => note_text(notes.find { |note| note["type"] == "glossing" }) }.compact
        end

        # The CorPH sentence a Vienna gloss is (its own reference, or the
        # compared HELD_UNREFERENCED row), as a corph passage urn; nil when
        # corph does not hold it.
        def corph_sentence(node)
          ref = node.at_xpath("./t:ref[@type='CorPH']", @ns)&.text&.then { squash(_1) }
          ref ||= HELD_UNREFERENCED[xml_id(node)]
          ref && "#{CORPH_DOCUMENT}:#{ref}"
        end

        def readings(node)
          held = node["ana"].to_s.include?(IRISH) ? corph_sentence(node) : nil
          node.xpath("./t:app/t:rdg", @ns).each do |rdg|
            id = xml_id(rdg)
            ana = rdg["ana"].to_s.strip
            if ana.include?(IRISH)
              @current[:metadata]["held_elsewhere"] << { "reading" => id, "language" => ana, "corph" => CORPH_KARLSRUHE,
                                                         "witness" => rdg["wit"].to_s.delete_prefix("#") }
              next
            end
            language = LANGUAGES[ana]
            unless language && id
              @current[:metadata]["not_taken"]["reading"] += 1
              next
            end
            text = squash(read(rdg))
            next @current[:metadata]["not_taken"]["empty"] += 1 if text.empty?

            push(id, language, text, reading_notes(node, rdg, id, held), into: @parallel)
          end
        end

        def reading_notes(gloss, rdg, id, held)
          wit = rdg["wit"].to_s.delete_prefix("#").delete_suffix(".")
          target = gloss["target"].to_s.delete_prefix("#")
          notes = place_notes.merge(
            "witness" => @witnesses[wit] || wit, "witness_id" => wit, "parallel_to" => xml_id(gloss),
            "parallel_to_held" => held,
            "gloss_type" => rdg["type"], "subtype" => rdg["subtype"],
            "target" => target.empty? ? nil : target, "latin_lemma" => @anchors[target], "facsimile" => rdg["facs"]
          )
          notes["translation"] = note_text(gloss.xpath(".//t:note[@target='##{id}'][@type='translation']", @ns).first)
          tokens = tokens(rdg)
          notes["tokens"] = tokens unless tokens.empty?
          notes.compact.reject { |_key, value| value.respond_to?(:empty?) && value.empty? }
        end

        def tokens(node)
          node.xpath(".//t:w", @ns).reject { |w| w.ancestors("note").any? }.filter_map do |w|
            form = words(w)
            next if form.empty?

            { "form" => form, "lemma" => w["lemma"], "lemma_ref" => w["lemmaRef"], "pos" => w["pos"],
              "msd" => w["msd"] }.reject { |_key, value| value.to_s.strip.empty? }
          end
        end

        # A note's text, or nil for upstream's "???" (meaning not known —
        # an absence, never a translation).
        def note_text(note)
          return nil if note.nil?

          text = squash(read(note))
          text.empty? || text == UNKNOWN ? nil : text
        end

        def place_notes
          { "folio" => @state["folio"], "column" => @state["column"],
            "edition_page" => @state["edition_page"] }.compact
        end

        def push(id, language, text, annotations, into: @current)
          into[:units] << { id: id, language: language, text: Normalize.nfc(text),
                            annotations: deep_nfc(annotations) }
        end

        # -- text (the CelticLeiden policy) ---------------------------------

        SKIP = %w[note ref gloss rdg abbr am sic orig facsimile zone lb pb cb desc].freeze
        private_constant :SKIP

        def read(node)
          out = +""
          node.children.each do |child|
            if child.text?
              out << child.text
            elsif child.element?
              out << element_text(child)
            end
          end
          out
        end

        def element_text(child)
          case child.name
          when *SKIP then ""
          when "choice" then read(child.at_xpath("./t:corr | ./t:reg | ./t:expan", @ns) || child)
          when "supplied" then "[#{read(child)}]"
          when "gap" then "[…]"
          when "g" then child.children.empty? ? "" : read(child)
          when "w" then words(child)
          when "app" then read(child.at_xpath("./t:lem", @ns) || child)
          else read(child)
          end
        end

        # A word's text: whitespace inside a <w> (or an anchor seg) is the
        # pretty-printer's, never word division.
        def words(node) = read(node).gsub(/[[:space:]]+/, "")

        def squash(text) = text.to_s.gsub(/[[:space:]]+/, " ").strip

        def xml_id(node) = node.attribute_with_ns("id", XML_NS)&.value

        def deep_nfc(value)
          case value
          when String then Normalize.nfc(value)
          when Hash then value.transform_values { |v| deep_nfc(v) }
          when Array then value.map { |v| deep_nfc(v) }
          else value
          end
        end
      end
      private_constant :Reader
    end
  end
end
