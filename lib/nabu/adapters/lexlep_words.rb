# frozen_string_literal: true

require "json"
require "strscan"

require_relative "wiki_template_parser"
require_relative "lexlep"
require_relative "source_read"
require_relative "../fetch/wiki_fetch"
require_relative "../normalize"

module Nabu
  module Adapters
    # The LexLep dictionary adapter (P29-3): the wiki's Word pages — its
    # "Dictionary of Attested Forms", the etymological lexicon of the
    # language remains documented in the inscriptions — as the Lepontic /
    # Cisalpine Gaulish dictionary shelf row. Census via api.php
    # categoryinfo 2026-07-18: 628 Word pages (the packet brief's "202"
    # was the MORPHEME category — the morphemic lexicon, journaled v2).
    #
    # A SIBLING source of `lexlep`, not the same slug: content_kind is a
    # closed per-adapter routing (:passages OR :dictionary, architecture
    # §11 — the aes/aed and mw/mw-sigla precedent), so the wiki's two
    # content grains are two registry rows sharing the WikiFetch +
    # WikiTemplateParser machinery and one licensing posture (see
    # Adapters::Lexlep for all license layers verbatim; class nc,
    # relabel-on-reply).
    #
    # == The entry shape
    #
    # entry_id/key_raw/headword = the page title verbatim — LexLep titles
    # ARE the attested forms, Leiden markers and all ("aes", ")ae?(",
    # "a?"); entry language = the page's own language param (Cisalpine
    # Gaulish → xcg, Celtic → cel, unknown → und — per-entry, the honest
    # grain; the shelf's cover language is xlp (Lepontic)). The body
    # carries the template's grammatical lanes (type, stem class, number/
    # case/gender, morphemic and phonemic analyses flattened from their
    # {{m}}/{{p}} templates) and the scrubbed Commentary — where the
    # etymology prose lives ("*ai̯ > ae, abbreviation of a longer name
    # like *Aesonios? (Lejeune 1971: 126)"). gloss = the meaning param.
    #
    # == The Morpheme grain (2026-12-26)
    #
    # Category:Morpheme (203 pages by api.php that day; no title shared
    # with Category:Word) rides the same shelf: one entry per {{morpheme}}
    # page — morpheme type and function, the phonemic analysis, the PIE
    # and Proto-Celtic reconstructions and the Commentary in the body;
    # gloss = the meaning param, else the function ("dat. pl. (cons.
    # stem)"). A title in both categories would keep its Word entry and
    # mint the morpheme as "<title> (morpheme)".
    #
    # == Rejected grain
    #
    # A page in a crawled category without that category's entity block is
    # skipped by rule at discover and counted in discovery_skips: the
    # wiki's "unknown" hub page (Category:Word, "This page is needed to
    # link to in the case of incomplete data" — it holds only queries).
    # Census 2026-12-26: Word 628 = 627 entries + that page; Morpheme 203.
    #
    # The class is also the shelf machinery of the TIR sibling (TirWords):
    # the wiki-specific values are constants read through +self.class+.
    class LexlepWords < Nabu::Adapter
      WORD_CATEGORY = "Word"
      MORPHEME_CATEGORY = "Morpheme"
      # Crawled category → the entity template its pages carry.
      CATEGORIES = { WORD_CATEGORY => "word", MORPHEME_CATEGORY => "morpheme" }.freeze
      WIKI = Lexlep

      DICTIONARY_SLUG = "lexlep-words"
      LANGUAGE = "xlp" # Lepontic (ISO 639-3 xlp; "lep" is Lepcha — review-pinned)
      TITLE = "Lexicon Leponticum — Dictionary of Attested Forms"

      # The grammatical params rendered into the body, in display order.
      GRAMMAR_PARAMS = [
        ["type_word", nil], ["stem_class", "stem class"], ["number", nil],
        ["case", nil], ["gender", nil], ["field_semantic", "semantic field"]
      ].freeze

      # The reconstructions both templates may carry, rendered after the
      # meaning (flattened: their values hold ''italic'' markup).
      ETYMON_PARAMS = [["from_pie", "From PIE"], ["from_protocelt", "From Proto-Celtic"]].freeze

      # Holder's Alt-celtischer Sprachschatz ({{bib|AcS}}, scrubbed to
      # "AcS") cited in the Commentary prose as "AcS <vol>: <col>" — the
      # print-column anchors the define desk bridges to the held scans
      # (config/scan_anchors.yml, unit: column). Census 2026-11-02: 74
      # {{bib|AcS}} references on 60 Word pages → 81 citations (I 37 ·
      # II 37 · III 6 · one volume-less). Upstream's spellings: the
      # canonical "AcS II: 1440 f.", ranges ("I: 1267–1270"), locus lists
      # under a running volume ("I: 282, 832 f.", "I: 1247–1250, II: 1779
      # f., 1788 f."), a colon-less "I 53", a dot "II. 665", a lower-case
      # "ii: 1751", a bold-wrapped locus ("'III 516'" once scrubbed), and
      # one volume-less "AcS: 1489 f." (minted as cited — no volume is
      # guessed, so no scan anchor claims it). One citation per cited
      # column (urn_raw the locus as cited under its volume, label the
      # anchor key "AcS II: 1779"); a range anchors at its first column.
      ACS = /\bAcS\b/
      ACS_LOCUS = /
        \s*'*
        (?:(?<volume>[IVXivx]{1,4})(?=[\s:.])\.?\s*)?   # roman volume, any case
        :?\s*'*
        (?<locus>(?<column>\d{1,4})(?:\s*[–-]\s*\d{1,4})?(?:\s+ff?\.)?)
        '*
      /x
      ACS_NEXT = /,\s*/

      MANIFEST = Nabu::SourceManifest.new(
        id: "lexlep-words",
        name: "Lexicon Leponticum — Dictionary of Attested Forms (Univ. Vienna)",
        license: Lexlep::MANIFEST.license,
        license_class: "nc",
        upstream_url: "https://lexlep.univie.ac.at",
        parser_family: "wiki-template"
      )

      def self.manifest
        MANIFEST
      end

      # Entries, not passages (architecture §11) — SyncRunner/Rebuild load
      # through Store::DictionaryLoader.
      def self.content_kind = :dictionary

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "api.php", zip_url: "#{self::WIKI::API_URL}?action=query&meta=siteinfo&format=json",
          metadata_url: nil, state_subdir: ".", state_file: Nabu::WikiFetch::STATE_FILE
        )]
      end

      def initialize(delay: Nabu::WikiFetch::DELAY)
        super()
        @delay = delay
      end

      # One ref per Word/Morpheme page, sorted — id "<slug>:<title>"
      # (titles are the wiki's unique page names; stable across syncs).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir).fetch(:refs).sort_by(&:id).each(&block)
      end

      def discovery_skips(workdir)
        notes = census(workdir).fetch(:skips)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size, notes: notes)
      end

      def parse(document_ref)
        envelope = read_envelope(document_ref.path)
        template = CATEGORIES.fetch(document_ref.metadata.fetch("category", WORD_CATEGORY))
        params = parser.template_params(envelope["wikitext"], template)
        raise ParseError, "#{document_ref.path}: no {{#{template}}} template block" if params.nil?

        document = Nabu::DictionaryDocument.new(
          slug: dictionary_slug, language: self.class::LANGUAGE, title: self.class::TITLE,
          canonical_path: document_ref.path
        )
        document << build_entry(document_ref, envelope, template, params)
        document
      rescue ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::WikiFetch.sync!(
          api_url: self.class::WIKI::API_URL, categories: CATEGORIES.keys,
          dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
          delay: @delay, progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        Nabu::FetchReport.new(
          sha: result.sha, fetched_at: Time.now,
          notes: "pages: #{result.fetched} fetched, #{result.cached} cached (#{result.member_count} entries)",
          repos: { self.class::WIKI::API_URL => result.sha }
        )
      rescue Nabu::WikiFetch::Error => e
        raise Nabu::FetchError, "#{dictionary_slug} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def parser
        @parser ||= WikiTemplateParser.new
      end

      def dictionary_slug = self.class::DICTIONARY_SLUG

      # The refs and the skip-by-rule notes of one discover pass. A page
      # whose envelope cannot be read is yielded (parse quarantines it); a
      # readable page without its category's entity block is skipped.
      def census(workdir)
        refs = []
        skips = []
        taken = {}
        CATEGORIES.each do |category, template|
          Dir.glob(File.join(workdir, Nabu::WikiFetch::PAGES_DIRNAME, category, "*.json")).each do |path|
            path = File.expand_path(path)
            if entity_block_absent?(path, template)
              rel = File.join(Nabu::WikiFetch::PAGES_DIRNAME, category, File.basename(path))
              skips << "#{rel}: skipped by rule — no {{#{template}}} block (a hub or project page)"
              next
            end
            refs << page_ref(path, category, taken)
          end
        end
        { refs: refs, skips: skips }
      end

      def entity_block_absent?(path, template)
        wikitext = JSON.parse(SourceRead.utf8_file(path, label: dictionary_slug))["wikitext"]
        wikitext.is_a?(String) && parser.template_params(wikitext, template).nil?
      rescue JSON::ParserError, Errno::ENOENT, Nabu::ParseError
        false
      end

      def page_ref(path, category, taken)
        title = Nabu::WikiFetch.decode_title(File.basename(path, ".json"))
        key = taken.key?(title) ? "#{title} (#{category.downcase})" : title
        taken[key] = true
        Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{dictionary_slug}:#{key}", path: path,
          metadata: { "dictionary" => dictionary_slug, "category" => category, "entry_id" => key }
        )
      end

      def read_envelope(path)
        envelope = JSON.parse(SourceRead.utf8_file(path, label: dictionary_slug))
        raise ParseError, "#{path}: page envelope has no wikitext" unless envelope["wikitext"].is_a?(String)

        envelope
      rescue JSON::ParserError, Errno::ENOENT => e
        raise ParseError, "#{path}: unreadable page envelope: #{e.message}"
      end

      def build_entry(document_ref, envelope, template, params)
        headword = Nabu::Normalize.nfc(envelope.fetch("title"))
        entry_id = Nabu::Normalize.nfc(document_ref.metadata.fetch("entry_id", headword))
        language = entry_language(params)
        wikitext = envelope["wikitext"]
        morpheme = template == "morpheme"
        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: headword, language: language,
          headword: headword, headword_folded: folded(headword, language),
          gloss: morpheme ? morpheme_gloss(params) : gloss(params),
          body: morpheme ? morpheme_body(headword, wikitext, params) : body(headword, wikitext, params),
          citations: acs_citations(commentary(wikitext))
        )
      end

      # The Holder "AcS" citations of the Commentary (see the constants).
      # The scanner reads a locus after each "AcS", then keeps reading
      # ", <locus>" continuations under the running volume.
      def acs_citations(text)
        return [] if text.nil?

        scanner = StringScanner.new(text)
        citations = []
        while scanner.skip_until(ACS)
          volume = nil
          while scanner.scan(ACS_LOCUS)
            volume = scanner[:volume].upcase if scanner[:volume]
            citations << acs_citation(volume, scanner[:column], scanner[:locus])
            checkpoint = scanner.pos
            next if scanner.skip(ACS_NEXT) && scanner.check(ACS_LOCUS)

            scanner.pos = checkpoint
            break
          end
        end
        citations.uniq(&:urn_raw)
      end

      def acs_citation(volume, column, locus)
        prefix = volume ? "AcS #{volume}:" : "AcS:"
        Nabu::DictionaryCitation.new(urn_raw: Nabu::Normalize.nfc("#{prefix} #{locus}"), cts_work: nil,
                                     citation: volume ? "#{volume}: #{column}" : column,
                                     label: "#{prefix} #{column}")
      end

      # The page's language param; a list ("Raetic, Etruscan" on TIR
      # morphemes) is the entry's under its FIRST named language.
      def entry_language(params)
        first = params["language"].to_s.split(",").first.to_s.strip
        self.class::WIKI::LANGUAGE_MAP.fetch(first, "und")
      end

      # The conventions-§9 fold; a marker-only title that folds away keeps
      # its verbatim form as the lookup key (never an empty fold).
      def folded(headword, language)
        folded = Nabu::Normalize.search_form(headword, language: language)
        folded.empty? ? headword : folded
      end

      # The meaning param, unwrapped only when the WHOLE value sits in one
      # pair of matching quotes ("'gift' (?)" keeps its inner marks).
      def gloss(params)
        value = present(params["meaning"]) or return nil
        Nabu::Normalize.nfc(value.gsub(/\A(["'])(.*)\1\z/m, '\2').strip)
      end

      # A morpheme's meaning, else its grammatical function — flattened
      # (both may hold ''italic'' markup: "nom. sg. (''o''-stem)").
      def morpheme_gloss(params)
        value = present(params["meaning"]) || present(params["function"]) or return nil
        flattened = parser.plain(value).gsub(/\A(["'])(.*)\1\z/m, '\2').strip
        flattened.empty? ? nil : Nabu::Normalize.nfc(flattened)
      end

      def body(headword, wikitext, params)
        lines = [grammar_line(params), lemma_line(params), language_line(params),
                 analysis_line(params, "analysis_morphemic", "Morphemic analysis"),
                 analysis_line(params, "analysis_phonemic", "Phonemic analysis"),
                 meaning_line(params), *etymon_lines(params), commentary(wikitext)].compact
        lines.empty? ? headword : Nabu::Normalize.nfc(lines.join("\n"))
      end

      def morpheme_body(headword, wikitext, params)
        lines = [morpheme_line(params), language_line(params),
                 analysis_line(params, "analysis_phonemic", "Phonemic analysis"),
                 meaning_line(params), *etymon_lines(params), commentary(wikitext)].compact
        lines.empty? ? headword : Nabu::Normalize.nfc(lines.join("\n"))
      end

      def grammar_line(params)
        parts = GRAMMAR_PARAMS.filter_map do |key, label|
          value = present(params[key]) or next
          label ? "#{label}: #{value}" : value
        end
        parts.empty? ? nil : parts.join(" · ")
      end

      def morpheme_line(params)
        parts = []
        type = present(params["type_morpheme"])
        parts << "#{type} morpheme" if type
        function = present(params["function"])
        parts << "function: #{parser.plain(function)}" if function
        parts.empty? ? nil : parts.join(" · ")
      end

      # TIR's lemma param (the stem the attested form belongs to, "esimn-").
      def lemma_line(params)
        value = present(params["lemma"]) or return nil
        "Lemma: #{value}"
      end

      def language_line(params)
        value = present(params["language"]) or return nil
        adaptation = present(params["language_adaptation"])
        adaptation ? "Language: #{value} (adapted from #{adaptation})" : "Language: #{value}"
      end

      def analysis_line(params, key, label)
        raw = present(params[key]) or return nil
        flattened = parser.plain(raw)
        flattened.empty? || flattened == "unknown" ? nil : "#{label}: #{flattened}"
      end

      def meaning_line(params)
        value = present(params["meaning"]) or return nil
        "Meaning: #{value}"
      end

      def etymon_lines(params)
        ETYMON_PARAMS.filter_map do |key, label|
          value = present(params[key]) or next
          flattened = parser.plain(value)
          flattened.empty? ? nil : "#{label}: #{flattened}"
        end
      end

      def commentary(wikitext)
        section = parser.section(wikitext, "Commentary") or return nil
        scrubbed = parser.plain(parser.flatten_markup(section))
        scrubbed.empty? ? nil : scrubbed
      end

      def present(value)
        value = value.to_s.strip
        value.empty? || value == WikiTemplateParser::UNKNOWN ? nil : value
      end
    end
  end
end
