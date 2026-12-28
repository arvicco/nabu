# frozen_string_literal: true

require "nokogiri"
require_relative "source_read"

module Nabu
  module Adapters
    # The Perseus adapter (architecture §3, packet P2-3): a thin composition of
    # the EpidocParser parser family with PerseusDL canonical-repo layout
    # knowledge. It owns three things the parser deliberately does not:
    #
    #   1. Repo walking — data/<textgroup>/<work>/<tg>.<work>.<edition>.xml,
    #      selecting the ORIGINAL-language edition (grc for greekLit, lat for
    #      latinLit) and skipping translations (perseus-eng*). The acceptance
    #      rule is data-driven — `#edition_slug_pattern` names which edition
    #      slugs count — so sibling corpora with other slug families (First1K's
    #      1st1K-grcN / opp-grcN) subclass and override just that one method.
    #      With `translations: true` (P7-4, per-source registry opt-in routed
    #      through SourceRegistry::Entry#build_adapter) the walk ALSO accepts
    #      English translations (`#translation_slug_pattern`, perseus-eng<n>),
    #      selected highest-version-per-work-and-translator independently of
    #      the original (#translation_lines), as ordinary documents: language "eng", their own edition urns — the
    #      shared CTS citation scheme is what makes passage-level alignment
    #      (…perseus-grc2:1.1 ↔ …perseus-eng4:1.1) free downstream.
    #   2. Metadata resolution — titles/urns from the work-level __cts__.xml
    #      (CTS namespace), which the streaming parser never reads; plus the
    #      textgroup groupname (author), the teiHeader editors and imprint
    #      date, and the urn's own CTS ids (#edition_metadata).
    #   3. fetch — a git clone/pull of the vendored upstream snapshot.
    #
    # == Namespace / class design (the one non-obvious decision here)
    #
    # PerseusDL ships two sibling repos — canonical-greekLit and
    # canonical-latinLit — identical in structure, differing only in the CTS
    # namespace embedded in every urn (greekLit vs latinLit) and the
    # original-language slug (grc vs lat). Rather than duplicate the adapter, it
    # is parameterized by that namespace.
    #
    # This concrete class IS the greekLit adapter: `Perseus.manifest` and
    # `Perseus.new.manifest` both return the "perseus-greek" manifest, and
    # `Perseus.new` takes no required arguments — which is exactly what
    # SourceRegistry needs (`entry.adapter_class.new`, `entry.adapter_class.manifest`).
    #
    # latinLit will arrive later as a one-line sibling SUBCLASS:
    #
    #   class PerseusLatin < Perseus
    #     NAMESPACE = "latinLit"
    #   end
    #
    # The class methods key off `self::NAMESPACE` and the initializer defaults to
    # `self.class::NAMESPACE`, so the subclass inherits all behaviour and only
    # its manifest/urn namespace shift. Direct instantiation with an explicit
    # `Perseus.new(namespace: "latinLit")` also works for ad-hoc use, but the
    # registry path (no-arg .new + class-level .manifest) is the supported one.
    class Perseus < Nabu::Adapter
      # The CTS namespace this concrete class serves. Subclasses override.
      NAMESPACE = "greekLit"

      # Original-language edition slug per CTS namespace. Translations
      # (perseus-eng*) are skipped unless the adapter was built with
      # `translations: true`.
      LANGUAGES = { "greekLit" => "grc", "latinLit" => "lat", "angLit" => "ang",
                    "farsiLit" => "fas" }.freeze

      # The language tag translation passages carry (BCP-47). English only:
      # that is what PerseusDL ships at scale (786 perseus-eng files in
      # canonical-greekLit; the scattered fre/ger files belong to other slug
      # families and stay out). Folding for eng is the generic rule (P6-4).
      TRANSLATION_LANGUAGE = "eng"

      # Translation bodies live in div[@type="translation"] (785 of 786
      # upstream eng files); the lone edition-typed outlier is accepted by the
      # fallback. Ordered: the shape actually shipped first.
      TRANSLATION_DIVISION_TYPES = %w[translation edition].freeze
      # const: the share of an edition's four-word runs that must be new
      # for a text under already-held labels to count as another text
      # (#parallel_score), not a corpus claim.
      PARALLEL_SHARE = 0.8

      # Static manifests per namespace (architecture §5). CC BY-SA 4.0 →
      # license_class "attribution".
      MANIFESTS = {
        "greekLit" => Nabu::SourceManifest.new(
          id: "perseus-greek",
          name: "Perseus Digital Library — canonical Greek literature",
          license: "CC BY-SA 4.0",
          license_class: "attribution",
          upstream_url: "https://github.com/PerseusDL/canonical-greekLit",
          parser_family: "epidoc"
        ),
        "latinLit" => Nabu::SourceManifest.new(
          id: "perseus-latin",
          name: "Perseus Digital Library — canonical Latin literature",
          license: "CC BY-SA 4.0",
          license_class: "attribution",
          upstream_url: "https://github.com/PerseusDL/canonical-latinLit",
          parser_family: "epidoc"
        ),
        # P95-4 (the long-tail sweep): one work — Beowulf, Klaeber 1922,
        # with the aligned English translation (the parallel-doc case the
        # repo exists for). License read 2026-09-04: the repo README
        # carries the standard PerseusDL grant ("Unless otherwise
        # indicated ... CC BY-SA 3.0 US"). No __cts__.xml upstream —
        # titles fall back to the urn tail, honestly.
        # P95-4: classical Persian — Hafez's Divan with aligned English
        # (and an unserved German) translation. Same repo grant as angLit.
        # Slug family perseus-far<n> vs house code "fas" — the subclass
        # overrides edition_slug_pattern (the First1K seam).
        "farsiLit" => Nabu::SourceManifest.new(
          id: "perseus-farsilit",
          name: "Perseus Digital Library — canonical Persian literature (Hafez)",
          license: "CC BY-SA 3.0 US (repo README verbatim: \"Unless otherwise indicated, all " \
                   "contents of this repository are licensed under a Creative Commons " \
                   "Attribution-ShareAlike 3.0 United States License\")",
          license_class: "attribution",
          upstream_url: "https://github.com/PerseusDL/canonical-farsiLit",
          parser_family: "epidoc"
        ),
        "angLit" => Nabu::SourceManifest.new(
          id: "perseus-anglit",
          name: "Perseus Digital Library — canonical Old English literature (Beowulf)",
          license: "CC BY-SA 3.0 US (repo README verbatim: \"Unless otherwise indicated, all " \
                   "contents of this repository are licensed under a Creative Commons " \
                   "Attribution-ShareAlike 3.0 United States License\")",
          license_class: "attribution",
          upstream_url: "https://github.com/PerseusDL/canonical-angLit",
          parser_family: "epidoc"
        )
      }.freeze

      # The CTS metadata namespace used by every __cts__.xml.
      CTS_NS = { "ti" => "http://chs.harvard.edu/xmlns/cts" }.freeze
      private_constant :CTS_NS

      def self.manifest
        MANIFESTS.fetch(self::NAMESPACE)
      end

      # +translations+ (P7-4): when true, discover also yields the highest
      # perseus-eng<n> edition per work and parse reads translation divs. The
      # default (false) is provably inert — see #classify_edition. No-arg
      # construction stays the registry contract; the flag arrives via
      # SourceRegistry::Entry#build_adapter for opted-in sources only.
      def initialize(namespace: self.class::NAMESPACE, translations: false)
        super()
        @namespace = namespace
        @translations = translations
      end

      # Instance manifest tracks the instance's namespace (which defaults to,
      # and for the registry path always equals, the class namespace).
      def manifest
        MANIFESTS.fetch(@namespace)
      end

      # Walk <workdir>/data/<tg>/<work>/ for original-language editions,
      # yielding a Nabu::DocumentRef per work and language — the highest
      # edition version, plus any lower one holding books it lacks
      # (#kept_editions). Deterministically sorted by urn. Returns an Enumerator
      # when called without a block (the adapter contract's lazy shape).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        edition_refs(workdir).each(&block)
      end

      # Delegate to the EpidocParser, feeding it the urn/language/title that
      # discover resolved from the repo layout and __cts__.xml. Translation
      # refs (language "eng") anchor on div[@type="translation"] with an
      # edition-typed fallback; originals keep the parser's default — so a
      # flag-off adapter never constructs a non-default parser call.
      #
      # == Superseded attic copies
      #
      # An edition upstream retired lives on in the attic and loads as a
      # retired document. When such a copy does not parse while its work
      # holds a live edition of the same language, the text it carried is
      # served by that successor: the copy is SKIPPED BY RULE
      # (Nabu::DocumentSkipped, naming the successor), never a quarantine
      # repeated on every sync. The five copies of the 2026-12-26 census
      # (Cicero translations whose eng2 successor is the same translation
      # re-encoded: phi0474.phi051, phi053 and phi055 perseus-eng1, div
      # citation declared over a body cited by milestones; phi056 and phi057
      # perseus-eng1, repeated letter citations) now parse — the parser's
      # milestone retry and the numbering rule — and load as retained
      # documents; the rule stays for a copy that still fails. A live file
      # that does not parse, or an attic copy whose work holds no live
      # edition of its language, still quarantines.
      def parse(document_ref)
        language = document_ref.metadata["language"]
        options = language == TRANSLATION_LANGUAGE ? { division_types: TRANSLATION_DIVISION_TYPES } : {}
        options[:page_split] = page_split if page_split
        document = EpidocParser.new.parse(
          document_ref.path,
          urn: document_ref.id,
          language: language,
          title: document_ref.metadata["title"],
          **options
        )
        with_metadata(document, edition_metadata(document_ref))
      rescue Nabu::ParseError => e
        successor = live_successor(document_ref) or raise
        raise Nabu::DocumentSkipped.new(
          "#{File.basename(document_ref.path)}: superseded attic copy that does not parse " \
          "(#{e.message.delete_prefix("#{document_ref.path}: ").split('; ').first}); the live #{successor} holds " \
          "the work in #{language}",
          reason: "superseded attic copy"
        )
      end

      # The pages a leaf may run over before it is cited page by page
      # (EpidocParser page_split:, TeiPageSplit); nil — the Perseus trees
      # cite every leaf whole.
      def page_split = nil

      # The edition's catalog + header metadata (aggressive mining):
      #
      # - author: the textgroup __cts__.xml <ti:groupname> (English
      #   preferred, else the first — the CTS catalog's ONE spelling across
      #   every edition of the group: "Homer", "Homeric Hymns", "New
      #   Testament"); absent that file, the TEI titleStmt <author>.
      # - editors: the TEI titleStmt <editor> names, verbatim, in order.
      # - translator: on a translation only, who made it
      #   (#translator_names), "; "-joined — what tells two English
      #   editions of one work apart.
      # - source_date: the sourceDesc imprint <date> of the printed edition
      #   the encoding follows ("1908-1920") — MetadataDates projects it as
      #   an edition-class row (date_class "edition"), never the work's
      #   dating; the work's composition era arrives only through the
      #   TLG concordance lane (TimelineBuilder::TlgConcordanceDates).
      # - cts_textgroup / cts_work: the urn's own ids decoded
      #   ("tlg0012" / "tlg0012.tlg001") — the keys the in-library
      #   glaux/diorisis concordance joins on.
      # - work: the work title discover resolved (the document title).
      # - the printed edition (#printed_edition): edition_title,
      #   edition_statement, edition_pub_place, edition_publisher,
      #   edition_volume, edition_series, edition_series_volume — or,
      #   where the header names neither place nor publisher,
      #   edition_description (the __cts__.xml line, verbatim).
      #
      # The header carries no origin place (pubPlace is the PRINTING
      # place) — places stay unplaced, declared in config/postures/.
      def edition_metadata(document_ref)
        textgroup, work = cts_ids(document_ref.id)
        header = tei_header(document_ref.path)
        {
          "author" => groupname(document_ref.path) || header[:author],
          "editors" => header[:editors],
          "translator" => translation?(document_ref) ? Array(header[:translators]).join("; ") : nil,
          "source_date" => header[:source_date],
          "cts_textgroup" => textgroup,
          "cts_work" => work,
          "work" => document_ref.metadata["title"]
        }.merge(printed_edition(document_ref, header[:printed] || {}))
          .compact.reject { |_, value| value.respond_to?(:empty?) && value.empty? }
      end

      # Bring the vendored upstream snapshot up to date via the shared
      # non-destructive git path (Nabu::GitFetch through Adapter#git_fetch!,
      # P5-2): fetch objects, run the mass-deletion breaker on the pending
      # deletions, attic upstream-deleted files, ff-merge — returning a
      # Nabu::FetchReport pinning the resulting HEAD sha (architecture §3).
      # No network in tests: exercised against local fixture git repos. A
      # Shell failure (bad remote, non-ff history, ...) aborts the sync as a
      # Nabu::FetchError; a tripped breaker as Nabu::SyncAborted with the
      # canonical tree byte-unchanged (+force+ overrides).
      #
      # When +progress+ is given, git is asked for `--progress` and its output
      # is streamed line by line to the callback (a clone of the multi-GB
      # PerseusDL repo is minutes of otherwise-silent work); when nil, the quiet
      # Shell.run path — the one conformance exercises — is used unchanged.
      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: manifest.upstream_url, workdir: workdir, progress: progress, force: force)
      end

      private

      # A ref in any language but the namespace original is a translation
      # (only an adapter built with translations: true discovers any).
      def translation?(document_ref) = translation_language?(document_ref.metadata["language"])

      def translation_language?(language) = @translations && language != LANGUAGES[@namespace]

      ATTIC_SEGMENT = "#{File::SEPARATOR}#{Nabu::Adapter::ATTIC_DIRNAME}#{File::SEPARATOR}".freeze
      private_constant :ATTIC_SEGMENT

      # The file name of the live edition of +ref+'s work and language that
      # supersedes a retained (attic) +ref+, or nil (a live ref, or no live
      # edition of that language in the work's live folder).
      def live_successor(ref)
        return nil unless ref.metadata[Nabu::Adapter::RETAINED_KEY]

        live_dir = File.dirname(ref.path.sub(ATTIC_SEGMENT, File::SEPARATOR))
        return nil if live_dir == File.dirname(ref.path)

        language = ref.metadata["language"]
        Dir.glob(File.join(live_dir, "*.xml")).filter_map do |path|
          name = File.basename(path).match(FILENAME) or next
          version, edition_language = classify_edition(name[:edition])
          [version_key(version), File.basename(path)] if version && edition_language == language
        end.max&.last
      end

      def with_metadata(document, metadata)
        return document if metadata.empty?

        copy = Nabu::Document.new(urn: document.urn, language: document.language, title: document.title,
                                  canonical_path: document.canonical_path,
                                  metadata: document.metadata.merge(metadata),
                                  license_override: document.license_override)
        document.passages.each { |passage| copy << passage }
        copy
      end

      # "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2" → ["tlg0012", "tlg0012.tlg001"].
      def cts_ids(urn)
        textgroup, work, = urn.split(":").last.split(".")
        [textgroup, work && "#{textgroup}.#{work}"]
      end

      # The textgroup-level __cts__.xml sits one directory above the work.
      def groupname(edition_path)
        cts_path = File.join(File.dirname(edition_path, 2), "__cts__.xml")
        return nil unless File.file?(cts_path)

        names = Nokogiri::XML(File.read(cts_path)).xpath("//ti:textgroup/ti:groupname", CTS_NS)
        english = names.find { |name| name.attribute("lang")&.value == "eng" }
        clean_text((english || names.first)&.text)
      end

      # The teiHeader alone, DOM-parsed from the bytes before <text> (an
      # edition can run to many MB; the header is small): the titleStmt
      # author and editors and the sourceDesc imprint date.
      HEADER_CHUNK = 65_536
      TEXT_START = /<text[\s>]/
      private_constant :HEADER_CHUNK, :TEXT_START

      def tei_header(path)
        slice = header_slice(path)
        return {} if slice.nil?

        doc = Nokogiri::XML(slice)
        doc.remove_namespaces!
        {
          author: clean_text(doc.at_xpath("//fileDesc/titleStmt/author")&.text),
          editors: doc.xpath("//fileDesc/titleStmt/editor").filter_map { |node| clean_text(node.text) }.uniq,
          translators: translator_names(doc),
          source_date: clean_text(doc.at_xpath("//sourceDesc//imprint/date")&.text),
          printed: header_imprint(doc)
        }
      end

      # Where a translation file names its translator, in the order asked.
      # Census over the 786 perseus-eng files of perseus-greek and the 155
      # of perseus-latin, 2026-12-26: the titleStmt <editor
      # role="translator"> answers for 780 and 141; the printed edition's
      # <editor role="translator"> in sourceDesc for the other 6 Greek; a
      # titleStmt <editor> of another role (or none) for 11 Latin files —
      # in a translation file the persons it names as editors are the
      # translators (Livy's Loeb, Foster and his successors, role
      # "editor"; Heseltine's Petronius, Bostock and Riley's Pliny, no role). No
      # file uses a respStmt for it; the titleStmt <author> is the
      # ancient author. 3 Latin files (Ovid, perseus-eng2) state no one.
      TRANSLATOR_PATHS = [
        "//fileDesc/titleStmt/editor[@role='translator']",
        "//sourceDesc//editor[@role='translator']",
        "//fileDesc/titleStmt/editor"
      ].freeze
      private_constant :TRANSLATOR_PATHS

      def translator_names(doc)
        TRANSLATOR_PATHS.each do |xpath|
          names = doc.xpath(xpath).filter_map { |node| clean_text(node.text) }.uniq
          return names unless names.empty?
        end
        []
      end

      # The printed edition's record, keyed for the document metadata.
      # The header's sourceDesc biblStruct/monogr is the structured
      # record (place and publisher apart; the FIRST imprint, as the
      # imprint date above — a later one is a reprint), and it answers
      # whenever it names a place or a publisher (1,601 of perseus-greek's
      # 1,612 files, census 2026-12-26). Otherwise the work's __cts__.xml
      # description of this edition is carried whole as
      # edition_description: a prose catalogue line ("… Kaibel, Georg,
      # editor. Leipzig: Teubner, 1887-1892.") whose parts are never
      # split by guesswork. PTA overrides this (its own header shape).
      def printed_edition(document_ref, imprint)
        return imprint if imprint["edition_pub_place"] || imprint["edition_publisher"]

        description = cts_edition_description(document_ref)
        description ? imprint.merge("edition_description" => description) : imprint
      end

      VOLUME_SCOPE = "biblScope[@unit='volume' or @type='volume']"
      private_constant :VOLUME_SCOPE

      def header_imprint(doc)
        struct = doc.at_xpath("//sourceDesc//biblStruct[monogr]")
        return {} if struct.nil?

        monogr = struct.at_xpath("monogr")
        imprint = monogr.at_xpath("imprint")
        {
          "edition_title" => clean_text(monogr.at_xpath("title[not(@type='sub')]")&.text),
          "edition_statement" => clean_text(monogr.at_xpath("edition")&.text),
          "edition_pub_place" => joined_text(imprint&.xpath("pubPlace")),
          "edition_publisher" => joined_text(imprint&.xpath("publisher")),
          "edition_volume" => clean_text(monogr.at_xpath(VOLUME_SCOPE)&.text),
          "edition_series" => clean_text(struct.at_xpath("series/title")&.text),
          "edition_series_volume" => clean_text(struct.at_xpath("series/#{VOLUME_SCOPE}")&.text)
        }.compact
      end

      # "London; New York" — every value in document order, each once.
      def joined_text(nodes)
        values = Array(nodes).filter_map { |node| clean_text(node.text) }.uniq
        values.empty? ? nil : values.join("; ")
      end

      # The <ti:description> of this edition (or translation) in the
      # work-level __cts__.xml, nil when absent.
      def cts_edition_description(document_ref)
        path = File.join(File.dirname(document_ref.path), "__cts__.xml")
        return nil unless File.file?(path)

        edition = File.basename(document_ref.path, ".xml").split(".").last
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "perseus work"))
        node = doc.xpath("//ti:edition | //ti:translation", CTS_NS)
                  .find { |candidate| candidate["urn"].to_s.end_with?(".#{edition}") }
        clean_text(node&.at_xpath("ti:description", CTS_NS)&.text)
      end

      def header_slice(path)
        slice = +""
        File.open(path, "r:UTF-8") do |io|
          while (chunk = io.read(HEADER_CHUNK))
            slice << chunk
            cut = slice.index(TEXT_START)
            return slice[0, cut] if cut
          end
        end
        nil
      end

      def clean_text(text)
        return nil if text.nil?

        value = Nabu::Normalize.nfc(text.strip.gsub(/\s+/, " "))
        value.empty? ? nil : value
      end

      # One discoverable edition before ref construction. +language+ is the
      # passage language the edition will carry: the namespace original, or
      # TRANSLATION_LANGUAGE for an accepted translation.
      Candidate = Data.define(:textgroup, :work, :edition, :version, :language, :path)
      private_constant :Candidate

      def edition_refs(workdir)
        best_editions(workdir).map { |candidate| candidate_ref(candidate) }.sort_by(&:id)
      end

      def candidate_ref(candidate)
        urn = "urn:cts:#{@namespace}:#{candidate.textgroup}.#{candidate.work}.#{candidate.edition}"
        Nabu::DocumentRef.new(
          source_id: manifest.id,
          id: urn,
          path: candidate.path,
          metadata: {
            "title" => resolve_title(File.dirname(candidate.path), fallback: urn.split(":").last),
            "language" => candidate.language
          }
        )
      end

      # All accepted editions, grouped per work AND language — the eng pick
      # never competes with the original's (a work keeps its grc2 even when
      # eng4 > 2, and vice versa) — each group reduced by #kept_editions.
      def best_editions(workdir)
        candidates(workdir)
          .group_by { |candidate| [candidate.textgroup, candidate.work, candidate.language] }
          .flat_map { |_work, group| kept_editions(group) }
      end

      # == Which editions of one work and language load (the coverage rule)
      #
      # The highest version always loads: its urn is the work's standing
      # one. A lower version loads beside it when it holds text no loaded
      # edition holds — upstream sometimes splits a work's books across
      # editions (Livy, merged into one work in 2026: lat5 holds books
      # 31-45, lat2 books 1-45, lat3 and lat4 books 1-30 in part).
      # Coverage is read on the parsed passages, at the top citation level
      # (the book): an edition adds the top-level units no loaded edition
      # carries. Among the lower editions the one adding most units (then
      # most passages, then the higher version) is weighed first, so one
      # edition holding the missing books loads rather than several
      # partial ones. A lower edition loads only when
      #   - it parses (an edition that quarantines covers nothing, so a
      #     work whose highest version is unreadable still loads a lower
      #     one that reads),
      #   - it cites by as many levels as the loaded editions (labels of
      #     another scheme do not compare), and
      #   - at least half its passages lie in the units it adds — a whole
      #     edition reloaded for one preface or a few variant line labels
      #     would only answer twice for the text already held — and
      #   - at least half the text of those units is not already held:
      #     the same text under other labels (Bekker's Analytics cited
      #     priora/posteriora beside Ross's 1/2; Galen's chapters beside
      #     the same edition by paragraph) is a relabelling, not new text.
      #     Compared on the search form's runs of four words.
      # Census over the held perseus-latin, perseus-greek and
      # first1k-greek trees, 2026-12-26: 8 works gain 12 editions.
      #
      # Translations are weighed per translator first (#translation_lines):
      # two translations of one work by different hands are two texts, so
      # each translator's editions are weighed only against each other.
      def kept_editions(group)
        memo = {}
        coverage_of = ->(candidate) { memo.fetch(candidate) { memo[candidate] = edition_coverage(candidate) } }
        standing = group.max_by { |candidate| version_key(candidate.version) }
        translation_lines(group).flat_map do |line|
          next covering_editions(line, coverage_of) if line.include?(standing)

          # Another translator's line loads only what parses: an edition
          # that quarantines holds no text, and the work's own text is held.
          readable = line.select { |candidate| coverage_of.call(candidate) }
          readable.empty? ? [] : covering_editions(readable, coverage_of)
        end
      end

      # == Translations by different translators (the translation lines)
      #
      # Upstream's several English editions of one work are, nearly always,
      # several translators: 128 of the 129 Greek works with more than one
      # (136 extra files) and all 6 Latin ones (7 extra), census 2026-12-26
      # — Butler's and Murray's Iliad, Ford's and Babbitt's Moralia,
      # Higginson's and Long's Epictetus. Their shared citation labels name
      # different English, so "the higher edition supersedes the lower" is
      # false for them. A translation group (any language but the
      # namespace original) is split into lines, one per translator
      # (#translator_of); each line keeps its highest edition plus what the
      # coverage rule adds within it. The original-language rule is
      # untouched. An edition that states no translator cannot be shown to
      # differ: it joins the line of the work's highest edition, and when
      # the highest states none the whole group is one line — the rule as
      # it stood (no multi-edition work is in that case in the census).
      # The attic keeps the rule as it stood too: its translations are the
      # retired per-book copies of works upstream merged (Livy's
      # phi00121…phi00145, Tacitus' Histories), whose translators all hold
      # the merged live work — a second copy would be the same English.
      def translation_lines(group)
        return [group] if group.size == 1 || !translation_language?(group.first.language)
        return [group] if group.first.path.include?(ATTIC_SEGMENT)

        highest = group.max_by { |candidate| version_key(candidate.version) }
        standing = translator_of(highest)
        return [group] if standing.nil?

        group.group_by { |candidate| translator_of(candidate) || standing }.values
      end

      # The translator(s) a translation file states, joined ("; "), or nil
      # (#translator_names). Two editions are one translator's when these
      # strings are equal — the comparison the search rule repeats on the
      # stored "translator" metadata (CatalogJoin, "A lower live edition
      # yields to a higher one").
      def translator_of(candidate)
        names = tei_header(candidate.path)[:translators]
        names.nil? || names.empty? ? nil : names.join("; ")
      end

      def covering_editions(group, coverage_of)
        # max_by, as before the rule: two slug families can share a version
        # number (First1K's 1st1K-grc1 beside opp-grc1), and the standing
        # pick must not change.
        highest = group.max_by { |candidate| version_key(candidate.version) }
        return [highest] if group.size == 1

        held = HeldText.new([], nil, Set.new)
        anchor = coverage_of.call(highest)
        held = held.adding(anchor) if anchor
        pending = (group - [highest]).filter_map do |candidate|
          (coverage = coverage_of.call(candidate)) && [candidate, coverage]
        end
        kept = [highest]
        while (pick = next_addition(pending, held))
          kept << pick.first
          held = held.adding(pick.last)
          pending.delete(pick)
        end
        kept
      end

      # One edition's parsed coverage: top-level citation unit => the
      # search-form texts of its passages, and the citation depth. nil when
      # the edition does not parse.
      Coverage = Data.define(:units, :depth) do
        def passages = units.values.sum(&:size)
      end

      # What the loaded editions of a work hold: their top-level units,
      # their citation depth, and their text as runs of four words.
      HeldText = Data.define(:units, :depth, :runs) do
        def adding(coverage)
          HeldText.new(units | coverage.units.keys, depth || coverage.depth,
                       runs | WordRuns.of(coverage.units.values.flatten))
        end
      end

      # The set of four-word runs (a shorter text whole) of +texts+.
      module WordRuns
        def self.of(texts)
          texts.each_with_object(Set.new) do |text, runs|
            words = text.split
            next runs << words.join(" ") if words.size < 4

            words.each_cons(4) { |run| runs << run.join(" ") }
          end
        end
      end
      private_constant :Coverage, :HeldText, :WordRuns

      def edition_coverage(candidate)
        ref = candidate_ref(candidate)
        units = Hash.new { |hash, unit| hash[unit] = [] }
        depth = 0
        parse(ref).passages.each do |passage|
          citation = passage.urn.delete_prefix("#{ref.id}:")
          units[citation.split(".", 2).first] << passage.text_normalized.to_s
          depth = [depth, citation.count(".") + 1].max
        end
        Coverage.new(units: units.to_h, depth: depth)
      rescue Nabu::ParseError
        nil
      end

      # The pending [candidate, coverage] that adds most, or nil when none
      # passes the rule (#kept_editions).
      def next_addition(pending, held)
        additions = pending.filter_map do |entry|
          score = addition_score(entry.last, held)
          score && [entry, [*score, version_key(entry.first.version)]]
        end
        additions.max_by(&:last)&.first
      end

      # [units added, passages added] when +coverage+ adds text to +held+
      # by the rule, else nil.
      def addition_score(coverage, held)
        fresh = coverage.units.keys - held.units
        return nil if held.depth && coverage.depth != held.depth
        return parallel_score(coverage, held) if fresh.empty?

        texts = coverage.units.values_at(*fresh).flatten
        return nil if texts.size * 2 < coverage.passages

        runs = WordRuns.of(texts)
        return nil if runs.count { |run| !held.runs.include?(run) } * 2 < runs.size

        [fresh.size, texts.size]
      end

      # An edition every label of which the loaded editions already carry,
      # but whose text they do not: another text filed under the same work
      # (upstream files Ezra and Nehemiah — the Septuagint's one book 2
      # Esdras — as two editions of tlg0527.tlg018, both cited chapter.verse).
      # It loads when at least PARALLEL_SHARE of its runs of four words are
      # not held: a revision or a re-encoding of held text never comes near.
      # Census over the held perseus-greek, perseus-latin and first1k-greek
      # trees, 2026-12-27: of 61 editions weighed this way two pass — Ezra
      # (89% new; Ezra 2 and Nehemiah 7 share the list of returnees) and
      # Galen's De venereis in Kühn beside the excerpt Oribasius preserves
      # (92%) — and the next stands at 69%.
      def parallel_score(coverage, held)
        runs = WordRuns.of(coverage.units.values.flatten)
        return nil if runs.empty?
        return nil if runs.count { |run| !held.runs.include?(run) } < runs.size * PARALLEL_SHARE

        [0, coverage.passages]
      end

      # Filename shape: <tg>.<work>.<edition-slug>.xml — slugs never contain
      # dots, so the three components split cleanly. Whether a slug is an
      # original-language edition we ingest (and its version token) is decided
      # by `#edition_slug_pattern`; anything else (translations, other langs) is
      # filtered out here.
      FILENAME = /\A(?<textgroup>[^.]+)\.(?<work>[^.]+)\.(?<edition>[^.]+)\.xml\z/
      private_constant :FILENAME

      def candidates(workdir)
        Dir.glob(File.join(workdir, "data", "*", "*", "*.xml")).filter_map do |path|
          name = File.basename(path).match(FILENAME)
          next unless name

          version, language = classify_edition(name[:edition])
          next unless version

          Candidate.new(
            textgroup: name[:textgroup],
            work: name[:work],
            edition: name[:edition],
            version: version,
            language: language,
            path: File.expand_path(path)
          )
        end
      end

      # [version token, passage language] if +slug+ is an edition this adapter
      # ingests, else nil. The original-language gate (perseus-<lang>) runs
      # first and is the ONLY probe when translations are off — the flag-off
      # filter is character-for-character the pre-P7-4 one, which is the
      # structural half of the frozen-urn argument. The translation probe only
      # exists behind the flag.
      def classify_edition(slug)
        match = slug.match(edition_slug_pattern)
        return [match[:version], LANGUAGES.fetch(@namespace)] if match
        return nil unless @translations

        match = slug.match(translation_slug_pattern)
        match && [match[:version], TRANSLATION_LANGUAGE]
      end

      # Which edition slugs count as original-language, with a named :version
      # capture. Perseus ingests exactly perseus-<lang><n> (grc/lat). Subclasses
      # over other slug families (First1K) override this alone.
      def edition_slug_pattern
        lang = LANGUAGES.fetch(@namespace)
        families = ["perseus", *STRAY_EDITION_FAMILIES.fetch(@namespace, [])].join("|")
        /\A(?:#{families})-#{lang}(?<version>\d+)\z/
      end

      # P118-R4 (the held-but-dark audit): original-language edition slug
      # families outside perseus-<lang> that this repo ships as a work's
      # ONLY edition — censused 2026-10-11: greekLit "cypria" (Proclus'
      # Cypria summary, tlg4036.tlg023, the Homer Multitext edition). opp-*
      # is First1K's family and stays out. Subclasses that override
      # #edition_slug_pattern never see these.
      STRAY_EDITION_FAMILIES = { "greekLit" => %w[cypria].freeze }.freeze
      private_constant :STRAY_EDITION_FAMILIES

      # Which slugs count as ingestible translations when the flag is on:
      # exactly perseus-eng<n> (all 786 upstream eng version tokens are pure
      # digits; other languages and slug families stay excluded). Subclasses
      # inherit this unchanged — the flag defaults off everywhere, so First1K
      # and PerseusLatin behavior only shifts if a source opts in.
      def translation_slug_pattern
        /\Aperseus-#{TRANSLATION_LANGUAGE}(?<version>\d+)\z/
      end

      # Comparable key for highest-version selection: numeric part first, then
      # any letter suffix, so grc2 < grc2a (grc2a wins). Handles Perseus's
      # pure-numeric tokens ("2" => [2, ""]) and First1K's letter-suffixed ones
      # ("2a" => [2, "a"]) uniformly.
      def version_key(token)
        digits, letter = token.match(/\A(?<digits>\d+)(?<letter>[a-z]?)\z/).captures
        [digits.to_i, letter]
      end

      # Title from the work-level __cts__.xml, preferring the English <ti:title>
      # and falling back to the first. Missing/empty metadata → the caller's
      # fallback (upstream has works with no __cts__.xml at all; that must not
      # fail discover — fixture README §"Upstream structure notes").
      #
      # A tiny targeted DOM parse is acceptable HERE: __cts__.xml files are
      # <2 KB metadata, not editions — the opposite of the parser's streaming
      # rule, which exists for the multi-MB TEI editions.
      def resolve_title(work_dir, fallback:)
        cts_path = File.join(work_dir, "__cts__.xml")
        return fallback unless File.file?(cts_path)

        titles = Nokogiri::XML(File.read(cts_path)).xpath("//ti:work/ti:title", CTS_NS)
        english = titles.find { |title| title.attribute("lang")&.value == "eng" }
        text = (english || titles.first)&.text&.strip
        text.nil? || text.empty? ? fallback : text
      end
    end
  end
end
