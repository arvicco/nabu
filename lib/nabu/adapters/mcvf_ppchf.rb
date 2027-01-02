# frozen_string_literal: true

require "nokogiri"
require_relative "penn_psd_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # MCVF and PPCHF — the two hand-parsed corpora of Old and Middle French
    # in the Penn historical-corpora scheme, curated together by Beatrice
    # Santorini (github.com/beatrice57/mcvf-plus-ppchf):
    # - MCVF ("Modéliser le changement: les voies du français"), version
    #   2.0 (2021; eds. France Martineau, Paul Hirschbühler, Anthony Kroch,
    #   Yves Charles Morin): 843,427 words, the Chanson de Roland (c. 1100)
    #   to the autograph letters of Marguerite de Valois (1570s–1590s) —
    #   Brendan, the Leis Willelme, Marie de France's Lais, Yvain, Clari,
    #   the Queste, Aucassin et Nicolette, Joinville, eight volumes of
    #   Froissart's first book, the Prise d'Alexandrie, the Quinze joies
    #   du mariage, the Cent nouvelles nouvelles, Commynes;
    # - PPCHF, the Penn-BFM Parsed Corpus of Historical French, version 1.0
    #   (2021; eds. Anthony Kroch, Beatrice Santorini): 762,814 words, the
    #   Strasbourg Oaths (842) to the Histoire de Bayart (1527) — 323,040
    #   words keyed at Penn (Saint Léger, Alexis, Robert de Boron in verse
    #   and prose, the three Eustache le Moine, the Pseudo-Turpin, the
    #   Somme le roi, Cassidorus, Perceforest, Lefèvre d'Étaples' 1523 New
    #   Testament, Bayart) and 439,774 parsed over the Base de français
    #   médiéval's online editions.
    # Every sentence carries hand-corrected part-of-speech tags and a
    # hand-made constituency tree (no lemmas); "All of the parsed files in
    # MCVF v2.0 and in PPCHF have been brought to the same level of
    # consistency" (README).
    #
    # == Upstream's delivery grains (census of the repo tree at 9ee148c0,
    #    2026-06-14; README_*.rst and doc/sources/filename-conventions.html)
    #
    # - data/MCVF_2.0_2021/parsed-files/*.psd (28) and
    #   data/PPCHF_1.0_2021/parsed-files/*.psd (38) → THE DOCUMENT GRAIN,
    #   one file = one text (or one volume: Froissart is cut in eight,
    #   Eneas and the Dialogues of Gregory in two),
    #   urn:nabu:mcvf-ppchf:<file stem>. The stem is upstream's own
    #   convention: "<date of composition, or best estimate; x = the
    #   decade>-<text id>-<provenance bfm|mcvf|penn>-<form p|r|v|m>"; every
    #   tree's ID opens with it, upper-cased.
    # - the 25 "-bfm-" PPCHF files → SKIPPED BY RULE, ALIGNED: their text
    #   is the BFM online edition's ("we retain the names of the BFM files
    #   (the text's identifiers in the BFM catalog)"), which the library
    #   already holds as urn:nabu:bfm:<text id> — the bfm source's own urn
    #   for the same id (all 25 checked against canonical/bfm/xml
    #   2026-12-24; "Quant Menelaus ot Troie asise" opens both
    #   1155-eneas1-bfm-r and urn:nabu:bfm:eneas1:d1.l1). A second copy of
    #   that text is not minted. The rule is expressed three ways: the
    #   provenance segment "bfm" of the file name decides it (never a
    #   list); each skip note names its urn:nabu:bfm:<id>; and
    #   McvfPpchf.bfm_alignments(workdir) returns the file → urn map for
    #   the layer that will carry these trees onto bfm's passages (bfm
    #   cuts verse by line, PPCHF by sentence, so the join is a token
    #   alignment, not an id lookup — work beyond an adapter).
    # - 127x-cassidorus-penn-p.psd sits in BOTH corpus directories (a Penn
    #   text, filed under PPCHF, with a revised copy under MCVF 2.0 — the
    #   MCVF copy carries the later correction, commit 2024-01-21, against
    #   the PPCHF copy's 2023-04-07): ONE document, read from the copy
    #   DUPLICATE_TAKEN names; the other copy skipped by rule.
    # - doc/sources/{mcvf,penn,bfm}_sources_contents.html — the per-text
    #   source record (Filename / Edition / Date of composition / Base
    #   manuscript or edition / Date of manuscript / Notes / Number of
    #   words): MINED, never a document. The frames, lists and index pages
    #   beside them ride the cone unread.
    # - data/MCVF_1.0_2009/ (the 2009 release on three CDs: XML-annotated,
    #   POS-tagged .pdd and parsed .psd parts) → REJECTED, superseded by
    #   2.0 ("The texts reflect corrections and revisions … continuing past
    #   the end of the MCVF grant period"); outside the sparse cone,
    #   counted when present. This includes the three Classical-period
    #   parsed texts 2.0 dropped (Duplessis, Gendron, Morin: "missing since
    #   they did not go through the correction and revision process") and
    #   the 1.0 XML part's texts absent from 2.0 (Montaigne, Ronsard,
    #   Bougainville, Louis XI …) — declined here: unrevised, in another
    #   encoding (XML-tag CODE leaves, unrevised splits), and the parsed
    #   three carry no date in their records.
    # - doc/annotation-french/ — the annotation manual: REJECTED
    #   (documentation; read for the :ppchf profile); outside the cone.
    # - .DS_Store files inside parsed-files/: skipped by rule. The README
    #   files are read for the manifest, not grains.
    # Reconciliation (the tree at 9ee148c0): 66 parsed files = 28 MCVF +
    # 38 PPCHF (25 -bfm- + 13 Penn-keyed) → 40 documents (28 MCVF + 12
    # Penn-keyed PPCHF texts, Cassidorus counted once) + 26 skipped by rule
    # (25 -bfm- files + the second Cassidorus copy); no other file sits in
    # parsed-files/. A dry parse of eight of the documents (10.7 MB, 2026-12-24)
    # gave 20,480 passages, 0 errors — about 1,900 passages per MB, so
    # roughly 70,000 passages over the 37.4 MB the 40 documents hold. Upstream's word counts: MCVF 843,427 (the README's
    # 2.0 figure is the 1.0 figure verbatim; 2.0 dropped three texts and
    # gained the Cassidorus copy, so the 2.0 files alone will not sum to
    # it), PPCHF 762,814 (the sources pages' per-text counts).
    #
    # == Text: the penn-psd family's :ppchf profile
    #
    # Forms only, no lemma; the French splitting marks of the guidelines
    # (pos-splitting.html: "@" split sites, "#" for the apostrophe the
    # original lacks, "=" unification of words written apart) rejoined on
    # the surface, the forms verbatim in the tokens lane; the tree verbatim.
    # (CODE …) leaves — page and line markers, the {TMP:…} annotator
    # queries the known-issues page keeps "as warnings to users of the
    # unsure nature of the parse", the Valois letters' TEI-like
    # date_content / addressee_content / source_content markers — ride
    # the code lane at their positions.
    #
    # == Mined axes
    #
    # - Date: the file-name date — upstream's "date of composition (or
    #   best estimate)", the corpus's own uniform claim per text — as a
    #   :structured envelope, class composition ("116x" → 1160–1169). The
    #   record's Date of composition and Date of manuscript prose ride
    #   verbatim (date_composition, date_manuscript). The Valois letters
    #   (1573–1596 by the record) carry each letter's own date, place and
    #   addressee in marker blocks before it (date_content /
    #   addressee_content, 132 letters): mined onto the letter's OPENING
    #   passage as letter_date {not_before, not_after, raw} (the years the
    #   marker names; "[l581,…]", upstream's slip for a year, stays raw
    #   only), letter_place (the marker's last segment when it names a
    #   place) and letter_addressee, and projected at passage grain
    #   (TimelineBuilder::PassageDates, axis source mcvf-ppchf-letters).
    # - Lect: the code of the registry band the file-name date falls in —
    #   fro to 1329, frm 1330–1599, fr from 1600 (nabu-lects: fro [842,
    #   1330], frm [1330, 1600]). The registry's seam follows the French
    #   philological convention (the Dictionnaire du Moyen Français's
    #   1330–1500), so Froissart, the Prise d'Alexandrie and the Perceforest
    #   are Middle French here as they are to their editors. A decade code
    #   is read at its opening year (133x → 1330).
    # - Kind: the form letter (p prose, r rhymed verse, v "vers assonant",
    #   m mixed) → form_code + form, folded in config/kind_map.yml.
    # - Title / edition / manuscript / notes / words: the sources page's
    #   record, entities decoded, whitespace folded, NFC; the BFM catalogue
    #   ids the Notes link (catalog.bfm-corpus.org/<id>) → bfm_catalog —
    #   the record says whether that BFM text is the same edition or not.
    #   When it is the same ("The print edition is also the basis for BFM's
    #   online edition, <id>", the id among the links), the document
    #   declares "same_text" urn:nabu:bfm:<id>: a second holding of one
    #   edition, which gives way on a page of hits where the BFM text
    #   answers (Query::DeclaredTwins).
    # - Place: no record carries a place of writing.
    #
    # == License
    #
    # LICENSE.rst and all three READMEs (verbatim, 2026-12-24): "The files
    # in this repository are distributed under Creative Commons License
    # Attribution-NonCommercial-ShareAlike 4.0 International CC BY-NC-SA
    # 4.0" → class nc. GitHub's licence field reads NOASSERTION; the
    # in-file grant governs.
    #
    # == fetch / sync policy
    #
    # Sparse GitFetch over the two current corpus directories, doc/sources,
    # LICENSE.rst and README.rst (the superseded 1.0 release and the manual
    # stay upstream). Upstream still corrects annotation (last push
    # 2026-06-14) — git tracks it; sync_policy manual.
    class McvfPpchf < Nabu::Adapter
      SLUG = "mcvf-ppchf"
      REPO_URL = "https://github.com/beatrice57/mcvf-plus-ppchf"
      URN_PREFIX = "urn:nabu:mcvf-ppchf:"
      BFM_URN_PREFIX = "urn:nabu:bfm:"
      CORPORA = { "MCVF_2.0_2021" => "MCVF 2.0 (2021)", "PPCHF_1.0_2021" => "PPCHF 1.0 (2021)" }.freeze
      PARSED = "parsed-files"
      SPARSE_PATHS = (CORPORA.keys.map { |dir| "data/#{dir}" } + ["doc/sources", "LICENSE.rst", "README.rst"]).freeze
      SOURCES_PAGES = %w[mcvf penn bfm].map { |name| "doc/sources/#{name}_sources_contents.html" }.freeze
      STEM = /\A(\d{3}[\dx])-(.+)-(bfm|mcvf|penn)-([mprv])\z/
      FORMS = { "p" => "prose", "r" => "rhymed verse", "v" => "vers assonant", "m" => "mixed" }.freeze
      BFM = "bfm"
      # A stem filed in both corpus directories → the directory whose copy
      # is read (class notes: the later revision).
      DUPLICATE_TAKEN = { "127x-cassidorus-penn-p" => "MCVF_2.0_2021" }.freeze
      REJECTED = {
        "data/MCVF_1.0_2009" => "the MCVF 1.0 (2009) release — superseded by the revised 2.0",
        "doc/annotation-french" => "the annotation manual — documentation, not corpus text"
      }.freeze
      # Registry band seams (nabu-lects fro [842, 1330], frm [1330, 1600]).
      MIDDLE_FRENCH_FROM = 1330
      FRENCH_FROM = 1600
      FIELDS = { "Edition" => "edition", "Date of composition" => "date_composition",
                 "Base manuscript" => "base_manuscript", "Base edition" => "base_edition",
                 "Date of manuscript" => "date_manuscript", "Notes" => "notes" }.freeze
      BFM_CATALOG = %r{catalog\.bfm-corpus\.org/([A-Za-z0-9_]+)}
      # The Notes sentence that names the BFM text built on the same print
      # edition ("The print edition is also the basis for BFM's online
      # edition, aucassin."); "uses a different edition than BFM's online
      # edition" names a second witness and declares nothing.
      SAME_PRINT_EDITION = /The print edition is also the basis for BFM's online edition,\s*([A-Za-z0-9_]+)/

      LICENSE_STATEMENT = "The files in this repository are distributed under Creative Commons License " \
                          "Attribution-NonCommercial-ShareAlike 4.0 International CC BY-NC-SA 4.0"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "MCVF 2.0 and PPCHF 1.0 — parsed corpora of Old and Middle French (Penn scheme)",
        license: "CC BY-NC-SA 4.0 (in-repo LICENSE.rst and READMEs, verbatim: \"#{LICENSE_STATEMENT}\"; " \
                 "read 2026-12-24). Cite: Martineau, Hirschbühler, Kroch & Morin, eds. 2021. MCVF Corpus, " \
                 "parsed, version 2.0; Kroch & Santorini, eds. 2021. Penn-BFM Parsed Corpus of Historical " \
                 "French, version 1.0",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "penn-psd",
        credit: "France Martineau, Paul Hirschbühler, Anthony Kroch and Yves Charles Morin (MCVF 2.0); " \
                "Anthony Kroch and Beatrice Santorini (PPCHF 1.0); syntactic annotation by Beatrice " \
                "Santorini, Alexandra Simonenko and Ann Taylor"
      )

      def self.manifest = MANIFEST

      # The lect code of the registry band +year+ falls in (class notes).
      def self.language_for(year)
        if year < MIDDLE_FRENCH_FROM then "fro"
        elsif year < FRENCH_FROM then "frm"
        else "fr"
        end
      end

      # "122x" → [1220, 1229]; "0842" → [842, 842].
      def self.year_bounds(code)
        return [code.to_i] * 2 unless code.end_with?("x")

        decade = code.delete_suffix("x").to_i * 10
        [decade, decade + 9]
      end

      # file (relative to workdir) → the bfm document urn holding its text:
      # every "-bfm-" parsed file (class notes).
      def self.bfm_alignments(workdir)
        new.send(:parsed_files, workdir).each_with_object({}) do |(rel, match), map|
          map[rel] = "#{BFM_URN_PREFIX}#{match[2]}" if match && match[3] == BFM
        end
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        records = sources_records(workdir)
        accepted(workdir).each do |rel, match|
          stem = match[0]
          block.call(Nabu::DocumentRef.new(
                       source_id: SLUG, id: "#{URN_PREFIX}#{stem}", path: File.expand_path(rel, workdir),
                       metadata: { "stem" => stem, "file" => rel, "record" => record_for(records, match) }.compact
                     ))
        end
      end

      def discovery_skips(workdir)
        skipped = []
        unknown = []
        parsed_files(workdir).each do |rel, match|
          next unknown << "#{rel}: not a <date>-<text>-<provenance>-<form>.psd file — unrecognized, review" \
            if match.nil? && rel.end_with?(".psd")
          next skipped << "#{rel}: not a parsed-text file" if match.nil?

          note = skip_note(rel, match)
          skipped << "#{rel}: #{note}" if note
        end
        REJECTED.each do |dir, why|
          Dir.glob("**/*", File::FNM_DOTMATCH, base: File.join(workdir, dir)).sort.each do |rel|
            skipped << "#{dir}/#{rel}: #{why}" if File.file?(File.join(workdir, dir, rel))
          end
        end
        DiscoverySkips.new(skipped_by_rule: skipped.size, unrecognized: unknown.size, notes: skipped + unknown)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        match = STEM.match(meta.fetch("stem"))
        record = meta["record"] || {}
        metadata = document_metadata(meta.fetch("file"), match, record)
        letters = letter_markers(document_ref.path)
        PennPsdParser.new.parse(
          document_ref.path, urn: document_ref.id, language: self.class.language_for(metadata["date"]["not_before"]),
                             title: title_for(record, match), conventions: :ppchf, metadata: metadata,
                             annotate: (->(id) { letters.fetch(id, {}) } unless letters.empty?)
        )
      end

      # A letter's date marker (date_content, verbatim) → [not_before,
      # not_after, place, raw]: the years it names (none read → nil
      # bounds), its last comma segment when that names a place (an
      # upper-case word that is no date; a trailing letter numeral such as
      # "_I" dropped), the marker with Penn's "_" read as a space.
      def self.letter_date(value)
        raw = value.tr("_", " ").strip
        years = raw.scan(/(?<![\p{L}\d])1\d{3}(?!\d)/).map(&:to_i)
        place = raw.delete("[]").split(",").drop(1).last.to_s.strip.sub(/\s+[IVX]+\z/, "")
        place = nil unless place.match?(/\A\p{Lu}/) && !place.match?(/\d/)
        [years.min, years.max, place, raw]
      end

      DATE_MARKER = /<date_content="([^"]*)"/
      ADDRESSEE_MARKER = /<addressee_content="([^"]*)"/
      TREE_ID = /\(ID ([^)\s]+)\)/

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      # verbatim tree ID → the letter annotations of the first tree after
      # each date marker ({} for a file without letters — every text but
      # the Valois letters).
      def letter_markers(path)
        text = SourceRead.utf8_file(path, label: SLUG)
        return {} unless text.include?("date_content")

        pending = nil
        text.each_line.with_object({}) do |line, out|
          if (date = line[DATE_MARKER, 1])
            pending = letter_annotations(date)
          elsif pending && (addressee = line[ADDRESSEE_MARKER, 1])
            pending["letter_addressee"] = addressee.tr("_", " ").strip
          elsif pending && (id = line[TREE_ID, 1])
            out[id] = pending
            pending = nil
          end
        end
      end

      def letter_annotations(value)
        low, high, place, raw = self.class.letter_date(value)
        { "letter_date" => { "not_before" => low, "not_after" => high, "raw" => raw }.compact,
          "letter_place" => place }.compact
      end

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL

      # [relative path, STEM match or nil] for every file in the corpus
      # directories' parsed-files/, sorted by file name then corpus.
      def parsed_files(workdir)
        files = CORPORA.keys.flat_map { |corpus| corpus_files(workdir, corpus) }
        files.sort_by { |rel, _| [File.basename(rel), rel] }
      end

      def corpus_files(workdir, corpus)
        dir = File.join(workdir, "data", corpus, PARSED)
        return [] unless File.directory?(dir)

        Dir.children(dir).sort.select { |name| File.file?(File.join(dir, name)) }.map do |name|
          stem = name.delete_suffix(".psd")
          ["data/#{corpus}/#{PARSED}/#{name}", name.end_with?(".psd") ? STEM.match(stem) : nil]
        end
      end

      def accepted(workdir)
        parsed_files(workdir).select { |rel, match| match && skip_note(rel, match).nil? }
      end

      # Why a well-named parsed file is not a document, or nil.
      def skip_note(rel, match)
        if match[3] == BFM
          "the BFM online edition's text (BFM id #{match[2]}), held as #{BFM_URN_PREFIX}#{match[2]} — " \
            "aligned, not a second copy (its trees wait for a layer onto those passages)"
        elsif (taken = DUPLICATE_TAKEN[match[0]]) && !rel.start_with?("data/#{taken}/")
          "a second copy of #{match[0]}, read from data/#{taken}/ (the later revision)"
        end
      end

      # stem => record; a record naming "A, ... B" reaches every stem whose
      # text id shares A's and B's text-id stem (Froissart's eight volumes).
      def sources_records(workdir)
        SOURCES_PAGES.each_with_object({ exact: {}, ranges: [] }) do |page, records|
          path = File.join(workdir, page)
          next unless File.file?(path)

          SourceRead.utf8_file(path, label: SLUG).split(/^(?=<a name=")/).each do |chunk|
            record = record_fields(chunk)
            next unless record["Filename"]

            names = record["Filename"].split(",").map { |name| name.strip.delete_prefix("... ").strip }
            names.each { |name| records[:exact][name] = record.merge("_shared" => names.size > 1) }
            records[:ranges] << [range_stem(names), record] if record["Filename"].include?("...")
          end
        end
      end

      def range_stem(names)
        ids = names.filter_map { |name| STEM.match(name)&.[](2) }
        ids.first.to_s[/\A(.*-)\d+\z/, 1]
      end

      def record_for(records, match)
        records[:exact][match[0]] ||
          records[:ranges].find { |base, _| base && match[2].start_with?(base) }&.last&.merge("_shared" => true)
      end

      def record_fields(chunk)
        body = chunk.gsub(/<!--.*?-->/m, "")
        fields = body.scan(%r{<font color="darkred">([^<]*):</font>(.*?)(?=<font color="darkred">|</blockquote>|\z)}m)
                     .to_h { |label, text| [label.gsub(/\s+/, " ").strip, clean(text)] }
        title = body[%r{<h4>(.*?)</h4>}m, 1]
        fields["_title"] = clean(title) if title
        fields["_bfm_catalog"] = body.scan(BFM_CATALOG).flatten.uniq
        fields
      end

      # Tags out, entities decoded, whitespace collapsed, NFC.
      def clean(html)
        text = Nokogiri::HTML.fragment(html.gsub(/<br\s*>/i, " ")).text.gsub(/\s+/, " ").strip
        Nabu::Normalize.nfc(text)
      end

      def title_for(record, match)
        title = record["_title"]
        return match[0] if title.nil? || title.empty?

        record["_shared"] ? "#{title}, #{match[2]}" : title
      end

      def document_metadata(rel, match, record)
        corpus = rel.split("/")[1]
        low, high = self.class.year_bounds(match[1])
        metadata = { "file" => rel, "corpus" => CORPORA.fetch(corpus), "text_id" => match[2],
                     "provenance" => match[3], "form_code" => match[4], "form" => FORMS.fetch(match[4]),
                     "date" => { "not_before" => low, "not_after" => high, "raw" => "#{match[1]} (file name)",
                                 "class" => "composition" } }
        FIELDS.each { |label, key| metadata[key] = record[label] if record[label] && !record[label].empty? }
        metadata.merge!(word_count(record["Number of words"]))
        metadata["bfm_catalog"] = record["_bfm_catalog"] if record["_bfm_catalog"]&.any?
        same = same_text(metadata)
        metadata["same_text"] = same if same
        metadata
      end

      # The held BFM text this record names as built on the same print
      # edition — only an id the record's own BFM links carry (class notes,
      # Query::DeclaredTwins) — or nil.
      def same_text(metadata)
        id = metadata["notes"].to_s[SAME_PRINT_EDITION, 1]
        "#{BFM_URN_PREFIX}#{id}" if id && Array(metadata["bfm_catalog"]).include?(id)
      end

      def word_count(raw)
        return {} if raw.nil? || raw.empty?
        return { "words" => Integer(raw.delete(","), 10) } if raw.match?(/\A[\d,]+\z/)

        { "words_raw" => raw }
      end
    end
  end
end
