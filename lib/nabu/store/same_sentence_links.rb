# frozen_string_literal: true

require "digest"
require "json"
require "yaml"

require_relative "indexer"
require_relative "sentence_identity"

module Nabu
  module Store
    # The same-sentence link (migration 057): groups of GOLD sentences held
    # in DIFFERENT sources of the SAME language whose normalized text is
    # identical AND which are the same text. A collector corpus takes over
    # hand-annotated sentences from older treebanks the library also holds
    # (GLAUx absorbed PROIEL, AGDT, Gorman, Pedalion and Harrington trees;
    # ud's Greek and Gothic PROIEL treebanks are conversions of proiel), so
    # the same sentence is held two or three times. Nothing is deduplicated
    # across sources: every source keeps and shows its own copy, and search
    # and per-source counts read every copy. What this table serves is
    # LIBRARY-WIDE gold totals and the published gold-lemma frequency
    # tables, which count a linked sentence ONCE — under its primary copy
    # (lemma_rollup's *_once columns, the site census, the nabu-data
    # frequency builders).
    #
    # == What a gold sentence is
    #
    # A live passage carrying at least one passage_lemmas row of tier gold
    # (fulltext.sqlite3) — the Indexer's own marking, so a source-level gold
    # tier and GLAUx's per-sentence declaration ("lemma_tier" => "gold" on
    # its analysis="manual" sentences) both count, and an automatic GLAUx
    # sentence never links.
    #
    # == The key: the stored search fold, punctuation dropped
    #
    # The passage's stored search form (passages.text_search — the
    # language's own fold, minted once at the adapter boundary: NFC, case,
    # diacritics, the language's extra rules), then every punctuation and
    # symbol character (\p{P}, \p{S}, plus the modifier-letter apostrophe
    # some Greek editions use for elision) replaced by a space and runs of
    # whitespace collapsed. Treebanks differ in punctuation (PROIEL
    # tokenizes none of it; GLAUx and UD keep it), never in the words. The
    # group is (language, sha256 of the key): the passage's language code,
    # falling back to its document's — two codes for one language (lat vs
    # la) stay apart, exactly as their folds do.
    #
    # == The same text: identity, not the string
    #
    # An identical key is necessary, never sufficient. Within one key
    # group, copies link only when they are the same TEXT — one work in one
    # witness — as Store::SentenceIdentity establishes from the held data
    # (treebank sentence ids, CTS works, letter numbers, hymn and spell
    # citations, composite titles) and config/same_sentence.yml declares
    # where the data cannot (its class note has the rule and the
    # evidence). Copies sharing an identity token form one component; a
    # key group can split into several, and a copy whose identity nothing
    # establishes stands alone. Two manuscripts of one work (Marianus and
    # Zographensis, a Qumran scroll and the Leningrad codex) and one formula
    # in two works (an Iliad line in the Odyssey, a notarial formula in two
    # charters) are therefore never linked: each is its own attestation.
    # Such a cross-source match is still RECORDED (linked = false, every
    # copy counted), and the report gives it apart from the short ones.
    #
    # == The length floor
    #
    # A component links only when its key holds at least MIN_WORDS words.
    # Short formulas recur independently inside one text too ("λέγει αὐτῷ
    # ὁ Ἰησοῦς", "et dixit eis", "ταῦτα εἰπών"), so an identical one- to
    # four-word sentence is weak evidence even within one work. Short
    # cross-source matches are still RECORDED (linked = false, every copy
    # counted), so the report shows what the floor leaves double-counted.
    # One exemption: copies that share a cuneiform TABLET (SentenceIdentity
    # "tablet:<P-number>" — an Oracc single-tablet edition and the MTAAC
    # annotation of that tablet) link at any length. The match is then
    # made inside one witness read twice, where an identical short line is
    # the same line ("iti min-eš₃-ta"); an Ur III account is mostly lines
    # of one to four words, so the floor would leave nearly every such
    # line counted twice. The rare line repeated within one tablet counts
    # max(copies per source), the rule below.
    # Words are the whitespace tokens of the text as written that carry a
    # letter or a digit (word_count): a script written without spaces
    # measures as one word and never links — deliberate coarseness (no gold
    # corpus in such a script is held twice today); a hyphenated
    # transliteration (Sumerian, Egyptian) measures each hyphen-joined word
    # as one, though the search fold splits its signs apart.
    #
    # == The primary copy: a declared precedence
    #
    # config/same_sentence.yml lists sources from origin treebank to
    # collector (proiel over ud's copy of PROIEL over glaux); unlisted
    # sources rank below the listed ones in slug order. Within a component
    # the copies of the top-ranked source all count. A lower-ranked
    # source's copies are discounted up to the largest copy count already
    # counted, its extra copies stay counted (lowest passage ids are matched
    # first): the component counts max(copies per source) sentences, so a
    # source that holds a sentence twice its rival holds once keeps one
    # counted copy.
    #
    # A source the config lists under +editions+ holds one text in several
    # collections of its own (ud's treebanks: UD_Ancient_Greek-Perseus and
    # UD_Ancient_Greek-PROIEL both hold Herodotus). Its copies are counted
    # per EDITION — the document urn less its last segment, the treebank
    # and not its split file — each edition ranked after the one before
    # it inside the source (slug order of the urn), so the rule above
    # reads max(copies per edition): a sentence in both treebanks is one.
    # An unlisted source's copies count together whatever their documents
    # (a Bible's parallel verses in two books are two sentences). Only a
    # cross-source group is read, so a text held twice in one source and
    # nowhere else stays counted twice (deliberate coarseness: no such
    # gold text is known).
    #
    # == Cost
    #
    # One keyset-paged pass over the gold rows of passage_lemmas (passage_id
    # index), one primary-key hop per gold passage for its text, one Ruby
    # fold + sha256 per passage into a connection-scoped temp table, then a
    # grouped query on that table: linear in the gold sentences, no pairwise
    # compare. Only the members of cross-source groups are read for their
    # identity (one batched join per page; the document metadata and the
    # annotation fields only for the sources whose rules read them), and
    # rows are written only for them.
    #
    # Derived by construction: f(catalog + fulltext + config) — rebuilt
    # wholesale at the head of every lemma-rollup rebuild (full and
    # incremental rebuild, builders:refresh, rake builders:same_sentence).
    # A sync re-derives its source's rollup rows against the standing links.
    module SameSentenceLinks
      TABLE = :same_sentence_links
      MIN_WORDS = 5
      CONFIG_PATH = File.expand_path("../../../config/same_sentence.yml", __dir__)

      FULLTEXT_ALIAS = :same_sentence_fulltext
      KEYS_TABLE = :same_sentence_keys
      PAGE = 5_000
      KEY_STRIP = /[\p{P}\p{S}ʼ]/
      COLUMNS = %i[passage_id source_id language group_key words gold_lemmas linked counted].freeze

      Summary = Data.define(:groups, :linked_sentences, :discounted_sentences, :short_groups, :distinct_groups,
                            :seconds)
      ReportRow = Data.define(:language, :groups, :linked_sentences, :discounted_sentences,
                              :discounted_words, :discounted_gold_lemmas, :short_groups, :short_sentences,
                              :distinct_groups, :distinct_sentences)

      module_function

      def available?(catalog) = catalog.table_exists?(TABLE)

      # The declared source precedence (an ordered slug list).
      def load_precedence(path = CONFIG_PATH)
        return [] unless File.file?(path)

        Array(YAML.safe_load_file(path)&.fetch("precedence", nil)).map(&:to_s)
      end

      # The sources counted per edition (an unordered slug list).
      def load_editions(path = CONFIG_PATH)
        return [] unless File.file?(path)

        Array(YAML.safe_load_file(path)&.fetch("editions", nil)).map(&:to_s)
      end

      # A copy's edition: its document urn less the last segment when its
      # source is counted per edition, else nil (the source's copies count
      # together).
      def edition(source, document, editions)
        return nil unless editions.include?(source)

        document.to_s.sub(/:[^:]*\z/, "")
      end

      # The group key text of a stored search form.
      def key_text(folded)
        folded.to_s.gsub(KEY_STRIP, " ").split.join(" ")
      end

      # The words of a passage as written: its whitespace tokens that carry
      # a letter or a digit. A transliteration's hyphen-joined signs and
      # bracketed determinatives stay one word ("{d}en-lil2-le" is one), a
      # free-standing punctuation token is none. +key+ (the key text)
      # answers for a passage with no stored text.
      def word_count(text, key)
        tokens = text.to_s.split
        return key.split.size if tokens.empty?

        tokens.count { |token| token.match?(/[\p{L}\p{N}]/) }
      end

      # Wholesale drop-and-reproject. +precedence+ and +identity+ (a
      # SentenceIdentity::Table) nil read the config.
      #
      # The links are decided first, then replace the old ones in one
      # transaction in the catalogue's write window (BuilderWrite). An
      # index that was read and holds no cross-source copy is a legitimate
      # empty table; no index to read (no file, no lemma table) where links
      # were built keeps them and fails.
      def rebuild!(catalog:, fulltext_path:, precedence: nil, identity: nil, editions: nil)
        started = clock
        return empty_summary(started) unless available?(catalog)

        ranks = rank_table(catalog, precedence || load_precedence)
        identity ||= SentenceIdentity.load_table
        editions ||= load_editions
        catalog.synchronize do
          read = false
          rows = []
          if attachable?(fulltext_path)
            with_keys(catalog, fulltext_path) do
              read = lemma_table?(catalog)
              rows = link_rows(catalog, ranks, identity, editions)
            end
          end
          write_links!(catalog, rows, allow_empty: read)
          read ? summarize(catalog, started) : empty_summary(started)
        end
      end

      # Gold passage_lemmas rows of discounted copies — what a library-wide
      # gold-lemma total subtracts to count each linked sentence once.
      def discounted_gold_lemmas(catalog)
        return 0 unless available?(catalog)

        catalog[TABLE].where(counted: false).sum(:gold_lemmas).to_i
      end

      # The measure, per language: linked groups and sentences, discounted
      # copies with their words and gold lemma rows (no longer
      # double-counted), the short cross-source matches the length floor
      # leaves unlinked, and the matches of floor length that are not one
      # text (other works or other witnesses — every copy counted).
      def report(catalog)
        return [] unless available?(catalog)

        stats = Hash.new { |hash, key| hash[key] = Hash.new(0) }
        catalog[TABLE].group(:language, bucket, :counted)
                      .select(:language, Sequel.as(bucket, :bucket), :counted, Sequel.function(:count).*.as(:n),
                              Sequel.function(:sum, :words).as(:words),
                              Sequel.function(:sum, :gold_lemmas).as(:lemmas))
                      .each { |row| tally_report(stats[row[:language]], row) }
        catalog[TABLE].group(:language, bucket)
                      .select(:language, Sequel.as(bucket, :bucket),
                              Sequel.function(:count, :group_key).distinct.as(:groups))
                      .each { |row| stats[row[:language]][:"#{row[:bucket]}_groups"] = row[:groups] }
        stats.keys.sort.map { |language| report_row(language, stats[language]) }
      end

      def report_lines(catalog)
        report(catalog).map do |row|
          "#{row.language}: #{row.groups} group(s), #{row.linked_sentences} linked sentences, " \
            "#{row.discounted_sentences} copies counted once — #{row.discounted_words} words / " \
            "#{row.discounted_gold_lemmas} gold lemma rows no longer double-counted; " \
            "below the #{MIN_WORDS}-word floor (not linked): #{row.short_groups} short group(s), " \
            "#{row.short_sentences} sentences; not one text (not linked): #{row.distinct_groups} group(s), " \
            "#{row.distinct_sentences} sentences"
        end
      end

      # -- the build ------------------------------------------------------

      def rank_table(catalog, precedence)
        listed = precedence.each_with_index.to_h
        slugs = catalog[:sources].select_hash(:id, :slug)
        ordered = slugs.sort_by { |_id, slug| [listed.fetch(slug, listed.size), slug] }
        ordered.each_with_index.to_h { |(id, _slug), rank| [id, rank] }
      end

      # ATTACH the fulltext file, fill the connection-scoped key table from
      # every live gold passage, run the block, drop and detach after.
      def with_keys(catalog, fulltext_path)
        catalog.run(Sequel.lit("ATTACH DATABASE ? AS #{FULLTEXT_ALIAS}", fulltext_path.to_s))
        catalog.drop_table?(KEYS_TABLE)
        catalog.create_table(KEYS_TABLE, temp: true) do
          Integer :passage_id, primary_key: true
          Integer :source_id, null: false
          String :language, null: false
          String :group_key, null: false
          Integer :words, null: false
          Integer :gold_lemmas, null: false
          index %i[language group_key]
        end
        fill_keys!(catalog) if lemma_table?(catalog)
        yield
      ensure
        catalog.drop_table?(KEYS_TABLE)
        catalog.run("DETACH DATABASE #{FULLTEXT_ALIAS}")
      end

      def fill_keys!(catalog)
        last = 0
        loop do
          page = gold_page(catalog, last)
          break if page.empty?

          last = page.last[:passage_id]
          lemmas = page.to_h { |row| [row[:passage_id], row[:n]] }
          catalog[KEYS_TABLE].import(%i[passage_id source_id language group_key words gold_lemmas],
                                     key_rows(catalog, lemmas))
        end
      end

      # The next page of gold passages after +last+, with their gold row
      # counts (passage_id index order).
      def gold_page(catalog, last)
        catalog[Sequel[FULLTEXT_ALIAS][Indexer::LEMMA_TABLE]]
          .where(tier: Indexer::GOLD_TIER)
          .where(Sequel[:passage_id] > last)
          .group(:passage_id).order(:passage_id).limit(PAGE)
          .select(:passage_id, Sequel.function(:count).*.as(:n)).all
      end

      def key_rows(catalog, lemmas)
        language = Sequel.function(:coalesce, Sequel[:passages][:language], Sequel[:documents][:language])
        catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                          .where(Sequel[:passages][:id] => lemmas.keys, Sequel[:passages][:withdrawn] => false,
                                 Sequel[:documents][:withdrawn] => false)
                          .exclude(language => nil)
                          .select(Sequel[:passages][:id], Sequel[:documents][:source_id], language.as(:language),
                                  Sequel[:passages][:text_search], Sequel[:passages][:text])
                          .map do |row|
          text = key_text(row[:text_search])
          [row[:id], row[:source_id], row[:language], Digest::SHA256.hexdigest(text)[0, 32],
           word_count(row[:text], text), lemmas.fetch(row[:id])]
        end
      end

      # Every member of a cross-source group, group by group, decided.
      def link_rows(catalog, ranks, identity, editions)
        groups = catalog[KEYS_TABLE].group(:language, :group_key)
                                    .having(Sequel.function(:count, :source_id).distinct > 1)
                                    .select(:language, :group_key)
        members = catalog[KEYS_TABLE].join(groups.as(:g), language: :language, group_key: :group_key)
                                     .select(Sequel[KEYS_TABLE].*)
                                     .order(Sequel[KEYS_TABLE][:language], Sequel[KEYS_TABLE][:group_key],
                                            Sequel[KEYS_TABLE][:passage_id])
                                     .all
        facts = copy_facts(catalog, members.map { |row| row[:passage_id] }, identity, editions)
        members.chunk_while { |a, b| a.values_at(:language, :group_key) == b.values_at(:language, :group_key) }
               .flat_map { |group| decide(group, ranks, facts) }
      end

      # The decided rows replace the old ones in one transaction.
      def write_links!(catalog, rows, allow_empty:)
        BuilderWrite.replace!(catalog, builder: "same-sentence links", rows: -> { catalog[TABLE] },
                                       allow_empty: allow_empty) do
          catalog[TABLE].delete
          catalog[TABLE].import(COLUMNS, rows)
        end
      end

      # passage id => [its identity tokens (SentenceIdentity), its edition],
      # read a page at a time; one document's metadata is parsed once. The
      # published tables' re-decision over the stored links reads them
      # through this too.
      def copy_facts(catalog, ids, identity, editions)
        metadata = {}
        ids.each_slice(PAGE).with_object({}) do |slice, out|
          identity_facts(catalog, slice).each do |row|
            parsed = metadata[row[:document_id]] ||= parse_metadata(row[:metadata_json])
            copy = SentenceIdentity::Copy.new(source: row[:source], document: row[:document], title: row[:title],
                                              metadata: parsed, passage: row[:passage],
                                              div_title: row[:div_title], newdoc_id: row[:newdoc_id])
            out[row[:id]] = [SentenceIdentity.tokens(copy, identity), edition(row[:source], row[:document], editions)]
          end
        end
      end

      # What the identity rules read: the passage and document urns, the
      # document title and source, and — only for the sources whose rules
      # read them — the document metadata and two annotation fields.
      def identity_facts(catalog, ids)
        slug = Sequel[:sources][:slug]
        annotation = lambda do |field|
          Sequel.case([[{ slug => SentenceIdentity::ANNOTATION_SOURCES },
                        Sequel.function(:json_extract, Sequel[:passages][:annotations_json], "$.#{field}")]], nil)
        end
        metadata = Sequel.case([[{ slug => SentenceIdentity::METADATA_SOURCES }, Sequel[:documents][:metadata_json]]],
                               nil)
        catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                          .join(:sources, id: Sequel[:documents][:source_id])
                          .where(Sequel[:passages][:id] => ids)
                          .select(Sequel[:passages][:id], Sequel[:passages][:urn].as(:passage),
                                  Sequel[:documents][:id].as(:document_id), Sequel[:documents][:urn].as(:document),
                                  Sequel[:documents][:title], slug.as(:source), metadata.as(:metadata_json),
                                  annotation.call("div_title").as(:div_title),
                                  annotation.call("newdoc_id").as(:newdoc_id))
                          .all
      end

      def parse_metadata(json)
        parsed = json.nil? ? {} : JSON.parse(json)
        parsed.is_a?(Hash) ? parsed : {}
      rescue JSON::ParserError
        {}
      end

      # One key group's rows, component by component: the copies that are
      # one text (SentenceIdentity) decide together, a lone copy stands
      # apart.
      def decide(group, ranks, facts)
        components(group, facts).flat_map do |component, exemplar|
          decide_component(component, ranks, exemplar: exemplar)
        end
      end

      # One key group's components (SentenceIdentity): [rows, exemplar?]
      # each, every row carrying its +:edition+. +facts+ as copy_facts.
      def components(group, facts)
        lists = group.map { |row| facts.fetch(row[:passage_id], [[], nil])[0] }
        roots = SentenceIdentity.components(lists)
        group.each_index.group_by { |index| roots[index] }.values.map do |indexes|
          rows = indexes.map { |index| group[index].merge(edition: facts.dig(group[index][:passage_id], 1)) }
          [rows, SentenceIdentity.exemplar?(indexes.map { |index| lists[index] })]
        end
      end

      # One component's rows: linked when it spans sources and is long
      # enough — or is one tablet's line (+exemplar+, the floor waived:
      # class note); then copies counted per the precedence rule.
      def decide_component(component, ranks, exemplar: false)
        linked = component.map { |row| row[:source_id] }.uniq.size > 1 &&
                 (exemplar || component.first[:words] >= MIN_WORDS)
        count_copies(component, ranks, linked: linked).map do |row, counted|
          [row[:passage_id], row[:source_id], row[:language], row[:group_key], row[:words],
           row[:gold_lemmas], linked, counted]
        end
      end

      # The precedence rule over one component: [row, counted?] per row,
      # holder by holder (a source, or a source's edition) in rank order.
      # A holder's copies are discounted up to the largest copy count a
      # higher holder already counted; an unlinked component counts all.
      def count_copies(component, ranks, linked: true)
        holders = component.group_by { |row| [row[:source_id], row[:edition].to_s] }
                           .sort_by { |(source_id, edition), _| [ranks.fetch(source_id), edition] }
        counted_so_far = 0
        holders.flat_map do |_holder, copies|
          discount = linked ? [copies.size, counted_so_far].min : 0
          counted_so_far = [counted_so_far, copies.size].max
          copies.each_with_index.map { |row, index| [row, index >= discount] }
        end
      end

      def summarize(catalog, started)
        linked = catalog[TABLE].where(linked: true)
        unlinked = catalog[TABLE].where(linked: false)
        Summary.new(groups: linked.distinct.select(:language, :group_key).count,
                    linked_sentences: linked.count,
                    discounted_sentences: linked.where(counted: false).count,
                    short_groups: unlinked.where(Sequel[:words] < MIN_WORDS).distinct
                                          .select(:language, :group_key).count,
                    distinct_groups: unlinked.where(Sequel[:words] >= MIN_WORDS).distinct
                                             .select(:language, :group_key).count,
                    seconds: clock - started)
      end

      # A row's report bucket: linked, short (below the floor) or distinct
      # (floor length, not one text).
      def bucket
        Sequel.case([[{ linked: true }, "linked"], [Sequel[:words] < MIN_WORDS, "short"]], "distinct")
      end

      def tally_report(stats, row)
        stats[:"#{row[:bucket]}_sentences"] += row[:n]
        return unless row[:bucket] == "linked" && !row[:counted]

        stats[:discounted_sentences] += row[:n]
        stats[:discounted_words] += row[:words].to_i
        stats[:discounted_gold_lemmas] += row[:lemmas].to_i
      end

      def report_row(language, stats)
        ReportRow.new(language: language, groups: stats[:linked_groups], linked_sentences: stats[:linked_sentences],
                      discounted_sentences: stats[:discounted_sentences],
                      discounted_words: stats[:discounted_words],
                      discounted_gold_lemmas: stats[:discounted_gold_lemmas],
                      short_groups: stats[:short_groups], short_sentences: stats[:short_sentences],
                      distinct_groups: stats[:distinct_groups], distinct_sentences: stats[:distinct_sentences])
      end

      def empty_summary(started)
        Summary.new(groups: 0, linked_sentences: 0, discounted_sentences: 0, short_groups: 0, distinct_groups: 0,
                    seconds: clock - started)
      end

      def attachable?(path) = !path.nil? && File.file?(path.to_s)

      def lemma_table?(catalog)
        catalog[Sequel[FULLTEXT_ALIAS][:sqlite_master]].where(type: "table", name: Indexer::LEMMA_TABLE.to_s).any?
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :rank_table, :with_keys, :fill_keys!, :gold_page, :key_rows, :write_links!,
                           :identity_facts, :parse_metadata, :decide, :decide_component,
                           :summarize, :bucket, :tally_report, :report_row, :empty_summary, :attachable?,
                           :lemma_table?, :clock
    end
  end
end
