# frozen_string_literal: true

require "stringio"
require_relative "penn_psd_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # IPCHG — the Indiana Parsed Corpus of Historical (High) German
    # (Christopher D. Sapp and the Indiana University team; Sapp et al.,
    # LREC-COLING 2024): one text per city or region per half-century of
    # High German prose 1050–1950, every sentence parsed in the Penn
    # historical-corpora scheme (constituency trees with traces and
    # function tags, case/number/person morphology on the tags). The word
    # forms, and where the source corpus has them the lemmas and POS, come
    # from the Bochum reference corpora (ReM for Middle High German, ReF
    # for Early New High German) and the Deutsches Textarchiv (New High
    # German); the syntax is IPCHG's own. Sermons, psalm and gospel
    # translations, prayers and saints' lives dominate the Middle High
    # German slice; chronicles, law books, medicine, travel, pamphlets and
    # prose romances the early modern; philosophy, drama, science and
    # pedagogy the modern (Nietzsche's Zarathustra, Wedekind's Frühlings
    # Erwachen, Max Weber's Wissenschaft als Beruf).
    #
    # == Upstream's delivery grains (census of main @41db43ac, 2026-11-29)
    #
    # The git repo holds README.md, LICENSE.md and three period
    # directories, texts-MHG (1050–1350), texts-ENHG (1350–1650) and
    # texts-NHG (1650–1950), of Penn-bracketed .txt files named
    # "<year>_<text>_<region>.ver<version>.txt"
    # (1050_rheinauer_alemannic.ver0_8.txt):
    # - a period directory's top-level .txt → THE DOCUMENT GRAIN,
    #   urn:nabu:ipchg:<year>_<text>_<region> — the file name with its
    #   version suffix off, so a re-annotation (ver0_8 → ver0_9) keeps the
    #   urn. 146 files: 43 MHG, 57 ENHG, 46 NHG.
    # - the superseded versions upstream keeps in texts-MHG/ver0_7a/ (15)
    #   and texts-ENHG/version0_7a/ (39) → REJECTED, skipped by rule: an
    #   older annotation of a text whose current version sits one level up.
    # - one top-level file IS such a superseded copy: texts-NHG/
    #   1650_probstein_austria.ver0_7a.txt repeats texts-ENHG/
    #   1650_probstein_austria.ver0_7b.txt (same text, same 487 trees,
    #   older annotation). Among top-level files sharing a urn the highest
    #   version is the document; the others skip by the same rule.
    # - README.md (the version history) and LICENSE.md → read for the
    #   manifest, skipped by rule. Anything else (outside the dot-entries:
    #   the git dir, the attic) counts UNRECOGNIZED until reviewed.
    # Reconciliation: 145 documents + 55 superseded (54 in the version
    # directories + the one top-level duplicate) + 2 documentation files
    # = the 202 files of the tree; the README's own grain statement is the
    # three periods, and the corpus page (ipchg.iu.edu/corpus/
    # corpus_structure.html) advertises 43 MHG texts, 61 ENHG (four still
    # to come from the Deutsches Textarchiv) and 63 NHG as the plan of
    # about 167 — 43 + 56 + 46 are in the repo now (1650 probstein counted
    # once, in ENHG where its current version sits).
    #
    # Whole-repo dry parse (2026-11-29): 145 documents (43 gmh, 102 de),
    # 59,229 passages, 0 errors; 1,458,257 word and punctuation tokens
    # (926,887 lemmatized), 86,998 empty categories, 116,450 code-lane
    # markers; ~27 s single-process. The 145 files carry 59,234 tree IDs:
    # 59,229 passages + 1 tree set aside + 2 trees of only CODE leaves
    # (1830_treuerdiener .310, .314: "{COMM}") + 2 ID-only blocks whose
    # tree sits just before them without its ID (1557_moscovia .45b,
    # 1578_gespansten .130 — the tree is recorded among the 5
    # "unidentified_trees", never given the detached ID).
    #
    # == Text: the penn-psd family's :ipchg profile
    #
    # The leaves are "form=lemma" (form-only where the text is still
    # unlemmatized — most of ENHG), "@" joins orthographic words, a few
    # files keep the old (META <,>) spelling of (CODE <,>), and a handful
    # of trees lost their ID; the family parser's :ipchg profile (its
    # class notes) covers all of it. Surface: the word forms in the
    # diplomatic spelling of the source corpus (ſ, superscript vowels,
    # combining abbreviation marks; the README's ver0_8 note: "replaced
    # ascii characters in some MHG texts with more accurate UTF
    # characters" — one file, 1195_lucidarius_alemannic.ver0_8(ascii),
    # still says otherwise in its name), held verbatim, NFC.
    #
    # == Upstream defects, set aside by rule and recorded
    #
    # Before the family parser sees a file, it is cut at every line that
    # opens a tree (a "(" in column 0 — every top-level block starts so):
    # - text before a tree's opening paren (1199_schlierbach_efranc opens
    #   "1199_( (CODE …" — a stray "1199_") is dropped from the parse and
    #   recorded as metadata "stray_text" [{text, after: <the preceding
    #   ID, absent at the file head>}];
    # - a cut whose parentheses do not close exactly at its end (1199_
    #   schleizer_rheinfrk tree 34 closes one paren early, leaving its
    #   (ID …) outside) or that the family parser refuses mints no passage,
    #   keeps its ordinal, and is recorded as metadata "set_aside_trees"
    #   [{id, reason}] (the ycoe rule). Its text is not guessed at;
    # - a tree citation used twice in one file (five ENHG files: 1370_
    #   ewigweisheit .312, 1465_verbotene .21, 1483_koelhoff .260, 1523_
    #   butzer .34b, 1528_grundliche .34) keeps its ID on the first tree;
    #   the later takes "-2" (the pcmep rule), recorded as metadata
    #   "repeated_ids".
    #
    # == Mined axes
    #
    # - Date: the file-name year — the corpus's own dating, by which each
    #   text fills its half-century slot (1199, 1349, 1449 stand for "late
    #   twelfth", "first half of the fourteenth" …) — as the :structured
    #   one-year envelope, the icepahc precedent. Declared coarse: the
    #   slot year, not a researched composition date. Where the trees' IDs
    #   name another year (1199_schleizer's IDs say 1150, 1846_DreiSommer's
    #   1856, 1673_catechismus's 1672) it rides as "id_year".
    # - Kind: the genre segment of the trees' ID ("1050_Rheinauer_
    #   Rel-prayer_Alemannic.,1" → Rel-prayer; the site: "Religious genres
    #   are prefixed with 'Rel-' and literary genres with 'Lit-'") →
    #   metadata "genre", folded in config/kind_map.yml. The ID prefix
    #   every tree of the text carries (the most frequent one where an
    #   annotation pass left two) rides verbatim as "text_id"; its title
    #   segment is the document title (the corpus's own short name —
    #   Rheinauer, JungPhysiologus, Zarathustra).
    # - Dialect: the region segment of that ID (Alemannic, EFranc,
    #   Hess-Thur, Cologne, Nuremberg …; the file name's region where the
    #   ID lacks one) → metadata "region", facet dialect. The corpus's ten
    #   High German dialect areas plus the Low German north; the registry
    #   carries no German dialect nodes, so nothing stages on it.
    # - Lect: the period directory is upstream's language-stage claim:
    #   texts-MHG → gmh (no registry stages below the anchor), texts-ENHG
    #   and texts-NHG → de, staged by date-band inference off the year
    #   (de:early 1350–1650, de:new 1650–1900; 1650 is the seam and the
    #   four post-1900 texts stay the bare anchor's open end).
    # - Place: none — the region labels are dialect areas (lect claims),
    #   not places of writing.
    #
    # == License (attribution — the house BY-SA class)
    #
    # LICENSE.md, verbatim in MANIFEST.license: "CC BY-AT 4.0" — no such
    # licence exists; the corpus page links that label to
    # creativecommons.org/licenses/by-sa/4.0, and the text grants use "for
    # any scientific or commercial purposes" with attribution and
    # same-licence redistribution: CC BY-SA 4.0 → attribution (the house
    # class for BY-SA, the tla-hf/aranese precedent).
    #
    # == fetch / sync policy
    #
    # Whole-repo GitFetch (11 MB of text; nothing outside the grains to
    # cone away). Upstream re-annotates file by file (ver0_7a → ver0_9) —
    # git tracks it; sync_policy manual.
    class Ipchg < Nabu::Adapter
      SLUG = "ipchg"
      REPO_URL = "https://github.com/cdsapp/IPCHG-Corpus"
      URN_PREFIX = "urn:nabu:ipchg:"
      # Period directory → [period label, language].
      PERIODS = { "texts-MHG" => %w[MHG gmh], "texts-ENHG" => %w[ENHG de], "texts-NHG" => %w[NHG de] }.freeze
      DOCUMENTATION = %w[README.md LICENSE.md].freeze
      FILE = /\A(?<year>\d{4})_(?<name>.+)\.v(?:er)?(?<version>\d[^.]*)\.txt\z/
      VERSION = /\A(\d+)_?(\d+)([a-z]*)/
      ID_NODE = /\(ID\s+([^\s()]+)\)/
      TEXT_ID = /\A(?<year>\d{4})_(?<title>.+)_(?<genre>[^_]+)_(?<region>[^_]+?)\.?\z/
      SET_ASIDE_BLOCK = "( (CODE <SET_ASIDE>))\n\n"

      LICENSE_STATEMENT = "Our versions of the texts are made available here under the same CC BY-AT 4.0 " \
                          "license. You are free to use the texts for any scientific or commercial purposes " \
                          "as long as you attribute to the Indiana Parsed Corpus of Historical (High) German " \
                          "and link to this website. If you redistribute the data you must make it available " \
                          "under the same license."
      SOURCE_STATEMENT = "All texts are adapted from the ReM, ReF, and DTA corpora under Creative Commons " \
                         "attribution and share-alike licenses (CC BY-AT 4.0)."

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "IPCHG — Indiana Parsed Corpus of Historical (High) German",
        license: "CC BY-SA 4.0. LICENSE.md, verbatim: \"#{SOURCE_STATEMENT}\" \"#{LICENSE_STATEMENT}\" The " \
                 "corpus page (https://ipchg.iu.edu/corpus/licenses.html) links the label \"CC BY-AT 4.0\" " \
                 "to https://creativecommons.org/licenses/by-sa/4.0/deed.en. Read 2026-11-29",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "penn-psd",
        credit: "Christopher D. Sapp et al., Indiana Parsed Corpus of Historical (High) German (IPCHG), " \
                "https://ipchg.iu.edu — word forms from ReM, ReF and the Deutsches Textarchiv"
      )

      def self.manifest = MANIFEST

      # "0_8c" → [0, 8, "c"]; nil for a shape outside the censused ones.
      def self.version_key(version)
        match = VERSION.match(version) or return nil

        [match[1].to_i, match[2].to_i, match[3]]
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        current(workdir).each_value do |file|
          block.call(Nabu::DocumentRef.new(
                       source_id: SLUG, id: "#{URN_PREFIX}#{file[:stem]}",
                       path: File.expand_path(file[:rel], workdir),
                       metadata: { "file" => file[:rel], "stem" => file[:stem], "year" => file[:year],
                                   "version" => file[:version], "period" => file[:period],
                                   "language" => file[:language], "file_region" => file[:region] }.compact
                     ))
        end
      end

      def discovery_skips(workdir)
        skipped = []
        unknown = []
        kept = current(workdir).values.to_set { |file| file[:rel] }
        tree_files(workdir).each do |rel|
          next if kept.include?(rel)

          if (note = skip_note(workdir, rel)) then skipped << "#{rel}: #{note}"
          else unknown << "#{rel}: not a corpus file — unrecognized, review"
          end
        end
        DiscoverySkips.new(skipped_by_rule: skipped.size, unrecognized: unknown.size, notes: skipped + unknown)
      end

      def parse(document_ref)
        text = SourceRead.utf8_file(document_ref.path, label: SLUG)
        prepared, extras = prepare(text)
        metadata = document_metadata(document_ref, prepared).merge(extras)
        PennPsdParser.new.parse(
          StringIO.new(prepared), urn: document_ref.id, language: document_ref.metadata.fetch("language"),
                                  title: metadata.delete("title") || document_ref.metadata.fetch("stem"),
                                  canonical_path: document_ref.path, conventions: :ipchg, metadata: metadata
        )
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL

      # -- discovery ---------------------------------------------------------

      # urn stem => the current top-level file (highest version), sorted.
      def current(workdir)
        candidates = PERIODS.keys.flat_map { |dir| top_level(workdir, dir) }
        candidates.group_by { |file| file[:stem] }
                  .transform_values { |files| files.max_by { |file| file[:key] } }
                  .sort.to_h
      end

      def top_level(workdir, dir)
        path = File.join(workdir, dir)
        return [] unless File.directory?(path)

        Dir.children(path).sort.filter_map do |name|
          next unless File.file?(File.join(path, name)) && (file = file_record(dir, name))

          file
        end
      end

      def file_record(dir, name)
        match = FILE.match(name) or return nil
        key = self.class.version_key(match[:version]) or return nil

        period, language = PERIODS.fetch(dir)
        { rel: "#{dir}/#{name}", stem: "#{match[:year]}_#{match[:name]}", year: match[:year].to_i,
          version: match[:version], key: key, period: period, language: language,
          region: match[:name][/_([^_.]+)\z/, 1] }
      end

      def skip_note(workdir, rel)
        return "the corpus's documentation (version history, licence) — read for the manifest" \
          if DOCUMENTATION.include?(rel)

        dir, rest = rel.split("/", 2)
        return nil unless PERIODS.key?(dir) && rest&.end_with?(".txt")
        return "a superseded version kept in #{File.dirname(rest)}/ — the current one sits in #{dir}/" \
          if rest.include?("/")

        file = file_record(dir, rest) or return nil
        winner = current(workdir).fetch(file[:stem])
        "a superseded version of #{file[:stem]} — the current one is #{winner[:rel]}"
      end

      # Every file under the workdir, relative, minus dot-entries (the git
      # dir, the attic).
      def tree_files(workdir)
        return [] unless Dir.exist?(workdir)

        Dir.glob("**/*", base: workdir).sort.select { |rel| File.file?(File.join(workdir, rel)) }
      end

      # -- the tree pass (class notes, "Upstream defects") -----------------------

      # [text for the family parser, metadata extras].
      def prepare(text)
        out = +""
        set_aside = []
        stray = []
        previous = nil
        text.split(/^(?=\()/).each do |chunk|
          lead = chunk[/\A[^(]*/]
          unless lead.strip.empty?
            stray << { "text" => lead.strip, "after" => previous }.compact
            chunk = chunk.delete_prefix(lead)
          end
          id = chunk[ID_NODE, 1]
          previous = id if id
          if (reason = chunk_error(chunk))
            set_aside << { "id" => id, "reason" => reason }.compact
            out << SET_ASIDE_BLOCK
          else
            out << chunk
          end
        end
        out, repeated = number_repeats(out)
        extras = {}
        extras["stray_text"] = stray unless stray.empty?
        extras["set_aside_trees"] = set_aside unless set_aside.empty?
        extras["repeated_ids"] = repeated unless repeated.empty?
        [out, extras]
      end

      # A citation (the ID after its comma) the file uses more than once
      # keeps its ID on the first tree; later trees take "-2", "-3"… in file
      # order (the pcmep rule), so the urns stay unique and stable. Returns
      # the text and the repeated citations.
      def number_repeats(text)
        seen = Hash.new(0)
        text = text.gsub(ID_NODE) do
          id = Regexp.last_match(1)
          tail = id.split(",", 2).last
          seen[tail] += 1
          seen[tail] == 1 ? Regexp.last_match(0) : "(ID #{id}-#{seen[tail]})"
        end
        [text, seen.select { |_tail, count| count > 1 }.keys]
      end

      # nil when the cut is one balanced tree the family parser reads.
      def chunk_error(chunk)
        return nil if chunk.strip.empty?

        depth = 0
        chunk.each_char.with_index do |char, index|
          depth += 1 if char == "("
          depth -= 1 if char == ")"
          return "a closing parenthesis without its opening one" if depth.negative?
          next unless depth.zero? && char == ")"
          return "text after the tree closes: #{chunk[(index + 1)..].strip[0, 60]}" \
            unless chunk[(index + 1)..].strip.empty?

          return parser_error(chunk)
        end
        "unbalanced parentheses (the tree never closes)"
      end

      def parser_error(chunk)
        PennPsdParser.new.parse(StringIO.new(chunk), urn: "urn:nabu:probe", language: "gmh",
                                                     canonical_path: "tree", conventions: :ipchg)
        nil
      rescue ParseError => e
        return nil if e.message.include?("surface-empty")

        e.message.sub(/\Atree: (?:tree block #\d+(?: \(document order\))?: )?/, "")
      end

      # -- mined metadata ----------------------------------------------------------

      def document_metadata(document_ref, prepared)
        meta = document_ref.metadata
        year = meta.fetch("year")
        metadata = { "file" => meta.fetch("file"), "version" => meta.fetch("version"),
                     "period" => meta.fetch("period"), "year" => year,
                     "date" => { "not_before" => year, "not_after" => year, "raw" => "#{year} (file name)" } }
        metadata.merge(text_id_metadata(prepared, meta))
      end

      # The dominant ID prefix and what it names (class notes).
      def text_id_metadata(prepared, meta)
        prefixes = prepared.scan(ID_NODE).map { |(id)| id.split(",", 2).first }.tally
        return { "region" => meta["file_region"] }.compact if prefixes.empty?

        text_id = prefixes.max_by { |prefix, count| [count, prefix] }.first
        result = { "text_id" => text_id }
        result["text_ids"] = prefixes.sort.to_h if prefixes.size > 1
        match = TEXT_ID.match(text_id)
        return result.merge("region" => meta["file_region"]).compact unless match

        genre = match[:genre]
        region = match[:region]
        genre, region = region, genre if genre.casecmp?(meta["file_region"].to_s)
        result.merge("title" => match[:title], "genre" => genre, "region" => region,
                     "id_year" => (match[:year].to_i == meta.fetch("year") ? nil : match[:year].to_i)).compact
      end
    end
  end
end
