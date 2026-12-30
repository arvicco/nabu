# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # Nabu::Query::TermFrequency (P42-2): the fts5vocab df probe behind the
  # ubiquitous-term guard. Same rig as the search tests — fresh in-memory
  # catalog, separate fulltext connection, real Indexer rebuild — so the
  # probe reads the very index shape production reads. The one departure:
  # the readonly test builds a FILE-backed index, because two connections
  # to "sqlite::memory:" are two different databases.
  class TermFrequencyTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @source = Nabu::Store::Source.create(
        slug: "open", name: "Open", adapter_class: "TestAdapter", license_class: "open"
      )
    end

    def teardown
      @fulltext.disconnect
    end

    def make_passage(document, urn:, text:, sequence:, language: "lat")
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        content_sha_raw: "x", revision: 1
      )
    end

    def seed_corpus(catalog: @catalog, fulltext: @fulltext)
      doc = Nabu::Store::Document.create(
        source_id: @source.id, urn: "urn:d:1", title: "Doc", language: "lat",
        content_sha256: "x", revision: 1
      )
      3.times { |i| make_passage(doc, urn: "urn:d:1:a#{i}", text: "aurora nox", sequence: i) }
      make_passage(doc, urn: "urn:d:1:rara", text: "aurora rara", sequence: 3)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
    end

    def probe(fulltext: @fulltext)
      Nabu::Query::TermFrequency.new(fulltext: fulltext)
    end

    def vocabulary_reads
      reads = []
      @fulltext.loggers << Logger.new(StringIO.new).tap do |logger|
        logger.formatter = proc { |_, _, _, message| reads << message if message.include?("passages_fts_vocab` WHERE") }
      end
      reads
    end

    # -- the candidate ceiling ---------------------------------------------

    def test_single_term_ceiling_is_its_document_frequency
      seed_corpus
      assert_equal 4, probe.candidate_ceiling(["aurora"]), "aurora appears in 4 passages"
      assert_equal 1, probe.candidate_ceiling(["rara"])
    end

    # The multi-term rule (the packet's design point 4): the candidate set a
    # ranked query must score is the rows matching the WHOLE query (implicit
    # AND), which is bounded by the rarest term's df — a rare term ANDed with
    # a ubiquitous one makes ranking cheap again.
    # The vocabulary counts a term's documents by reading its whole posting
    # list (καί: 0.2 s on the live index), and one search asks twice — the
    # rank guard, then the snippet's rarest-first order. The probe asks the
    # index once per term.
    def test_a_term_is_read_from_the_vocabulary_once
      seed_corpus
      frequency = probe
      reads = []
      @fulltext.loggers << Logger.new(StringIO.new).tap do |logger|
        logger.formatter = proc { |_, _, _, message| reads << message if message.include?("passages_fts_vocab` WHERE") }
      end
      assert_equal 3, frequency.candidate_ceiling(["aurora nox"]), "nox, the rarer, in 3"
      assert_equal({ "aurora" => 4, "rara" => 1 }, frequency.document_frequencies(%w[aurora rara]))
      assert_equal 3, reads.size, "aurora, nox, rara — each once"
    end

    def test_multi_term_ceiling_is_the_minimum_df
      seed_corpus
      assert_equal 1, probe.candidate_ceiling(["aurora rara"]),
                   "rows matching BOTH terms are at most min(df) = df(rara)"
    end

    # Query-fold variants are ORed in the MATCH, so the union's upper bound
    # is the sum of the per-variant bounds.
    def test_variant_ceilings_sum
      seed_corpus
      assert_equal 5, probe.candidate_ceiling(%w[aurora rara]),
                   "ORed variants bound the union: 4 + 1"
    end

    # Variants that share their rarest term match inside that one term's
    # postings: the union is bounded by its df counted once, not once per
    # variant (a reading that re-spells one word of "mtshan nyid mdor bsdus"
    # doubled mdor's 25,152 past the guard's threshold on the live index).
    def test_variants_sharing_their_rarest_term_count_it_once
      seed_corpus
      assert_equal 1, probe.candidate_ceiling(["aurora rara", "nox rara"]),
                   "both variants lie inside rara's one posting"
      assert_equal 3, probe.candidate_ceiling(["aurora nox", "nox"]), "nox's 3, once"
      assert_equal 4, probe.candidate_ceiling(["aurora nox", "rara"]), "different rarest terms still sum: 3 + 1"
    end

    # -- fail-open bounds ---------------------------------------------------

    def test_unknown_token_bounds_its_variant_at_zero
      seed_corpus
      assert_equal 0, probe.candidate_ceiling(["aurora zzznever"]),
                   "a term absent from the vocabulary caps the AND at zero"
    end

    def test_fts_syntax_tokens_fail_open_to_zero
      seed_corpus
      # A quoted phrase or prefix star never matches a vocabulary term
      # verbatim, so the probe under-counts to 0 and the guard stays off —
      # power queries keep today's ranked behavior exactly.
      assert_equal 0, probe.candidate_ceiling(['"aurora nox"'])
      assert_equal 0, probe.candidate_ceiling(["auror*"])
    end

    def test_empty_variant_contributes_zero
      seed_corpus
      assert_equal 0, probe.candidate_ceiling([""])
    end

    # -- the capped read (a guard's question: above the cap or not?) --------

    # The vocabulary counts a word's documents by reading its whole posting
    # list: on the live index "the" took 2.1 s and "of" 1.6 s, to tell the
    # rank guard what it only needs to know as "more than 50,000". Under a
    # cap the word's matches are counted up to cap + 1 instead (5 ms on the
    # live index), and the vocabulary is not read.
    def test_a_capped_read_counts_up_to_one_past_the_cap_without_the_vocabulary
      seed_corpus
      frequency = probe
      reads = vocabulary_reads
      assert_equal 3, frequency.candidate_ceiling(["aurora"], cap: 2), "4 holders, counted to cap + 1"
      assert_equal 1, frequency.candidate_ceiling(["rara"], cap: 2), "under the cap the count is exact"
      assert_equal 1, frequency.candidate_ceiling(["aurora rara"], cap: 2), "the rarest word still bounds the AND"
      assert_empty reads, "the capped read never asks the vocabulary"
    end

    # A capped count is kept as what it is: a larger cap, or an exact read,
    # reads the word again; a smaller cap reuses it.
    def test_a_capped_count_is_reused_only_where_it_answers
      seed_corpus
      frequency = probe
      assert_equal 2, frequency.candidate_ceiling(["aurora"], cap: 1)
      assert_equal 2, frequency.candidate_ceiling(["aurora"], cap: 0), "still past the smaller cap"
      assert_equal 4, frequency.candidate_ceiling(["aurora"], cap: 10), "a larger cap reads again"
      assert_equal 4, frequency.candidate_ceiling(["aurora"]), "exact once read whole"
    end

    def test_document_frequencies_take_the_cap
      seed_corpus
      assert_equal({ "aurora" => 2, "rara" => 1 }, probe.document_frequencies(%w[aurora rara], cap: 1))
    end

    # A quoted phrase misses the vocabulary (the uncapped read bounds it at
    # 0, test above), which let a phrase of two common words ("of the",
    # millions of holders) rank every holder: 26 s on the live index. Under
    # a cap the phrase's own matches are counted up to cap + 1.
    def test_a_capped_read_counts_a_quoted_phrase
      seed_corpus
      assert_equal 3, probe.candidate_ceiling(['"aurora nox"'], cap: 5), "three passages hold the phrase"
      assert_equal 3, probe.candidate_ceiling(['"aurora nox"'], cap: 2), "counted to cap + 1"
      assert_equal 0, probe.candidate_ceiling(['"nox aurora"'], cap: 5), "the order is the phrase's"
      assert_equal 0, probe.candidate_ceiling(['"aurora'], cap: 5), "a broken phrase fails open"
      assert_equal 0, probe.candidate_ceiling(["auror*"], cap: 5), "a prefix stays open"
    end

    # A word the tokenizer reads otherwise than it is typed (a capital, an
    # apostrophe: the Wylie a-chung of "'di") missed the vocabulary and so
    # let its query rank every match: "'di skad bdag gis thos pa dus gcig na",
    # nine syllables each in more than 50,000 passages, took 2.2 s to
    # rank. Under a cap it is counted as the index reads it — the same
    # reading the search's own literal retry gives it.
    def test_a_capped_read_counts_a_word_as_the_tokenizer_reads_it
      seed_corpus
      assert_equal 0, probe.candidate_ceiling(["Aurora"]), "uncapped: the vocabulary holds no capital"
      assert_equal 3, probe.candidate_ceiling(["Aurora"], cap: 2)
      assert_equal 3, probe.candidate_ceiling(["'aurora nox"], cap: 5), "the apostrophe is no letter to the index"
    end

    # -- the exact counts of many words at once -------------------------------

    # The sign card counts every spelled value of a sign: on the live
    # index d, an and der (10, 8 and 4 million holders) took 2.2 s read
    # one after another from the vocabulary. A word with more holders than
    # the share floor is counted in forked shares of the index's rows,
    # each share's matches on its own connection; the answer is the
    # vocabulary's, word for word. A word the index reads otherwise than
    # it is typed (a capital) keeps the vocabulary's reading: no holder.
    def test_exact_frequencies_counted_in_forked_shares_are_the_vocabulary_counts
      Dir.mktmpdir("nabu-vocab") do |dir|
        path = File.join(dir, "fulltext.sqlite3")
        writer = Nabu::Store.connect_fulltext(path)
        seed_corpus(fulltext: writer)
        writer.disconnect

        readonly = Nabu::Store.connect_fulltext(path, readonly: true)
        begin
          words = ["aurora", "rara", "nox", "Aurora", "absens", ""]
          one = probe(fulltext: readonly).exact_frequencies(words, workers: 1)
          asked = []
          readonly.loggers << Logger.new(StringIO.new).tap do |logger|
            logger.formatter = proc do |_, _, _, message|
              asked << message[/term` = '([^']*)'/, 1] if message.include?("passages_fts_vocab` WHERE")
            end
          end
          many = probe(fulltext: readonly).exact_frequencies(words, workers: 3, share_floor: 1, shares: 2)
          refute_includes asked, "aurora", "a word past the floor is counted in the shares, not the vocabulary"
          refute_includes asked, "nox"
          assert_includes asked, "rara", "a word at the floor is read from the vocabulary"
          assert_equal({ "aurora" => 4, "rara" => 1, "nox" => 3, "Aurora" => 0, "absens" => 0, "" => 0 }, one)
          assert_equal one, many, "the forked shares give the vocabulary's counts"
          assert_equal words, many.keys, "in the order asked"
        ensure
          readonly.disconnect
        end
      end
    end

    # An index in memory cannot be opened again by a forked worker: the
    # words are read from the vocabulary in this process.
    def test_exact_frequencies_of_an_index_in_memory_read_the_vocabulary
      seed_corpus
      reads = vocabulary_reads
      assert_equal({ "aurora" => 4, "nox" => 3 }, probe.exact_frequencies(%w[aurora nox], share_floor: 1))
      assert_equal 2, reads.size
    end

    def test_exact_frequencies_are_nil_when_the_fts_table_is_absent
      bare = Nabu::Store.connect_fulltext("sqlite::memory:")
      assert_nil probe(fulltext: bare).exact_frequencies(["aurora"])
    ensure
      bare&.disconnect
    end

    # -- feature detection --------------------------------------------------

    # A fulltext db with no passages_fts at all (nothing was ever indexed):
    # the vocab table cannot be created over a missing base — the probe says
    # "unknown", never raises, and the caller skips the guard.
    def test_probe_is_nil_when_the_fts_table_is_absent
      bare = Nabu::Store.connect_fulltext("sqlite::memory:")
      assert_nil probe(fulltext: bare).candidate_ceiling(["aurora"])
    ensure
      bare&.disconnect
    end

    # -- the MCP posture: a READONLY handle ---------------------------------

    # The MCP server opens the fulltext db with SQLITE_OPEN_READONLY (P8-1).
    # The vocab table lives in the connection's TEMP schema — a pure reader
    # of the existing FTS index, no file-schema write — so the probe must
    # work there too, with no reindex and no writable handle.
    def test_probe_works_on_a_readonly_handle
      Dir.mktmpdir("nabu-vocab") do |dir|
        path = File.join(dir, "fulltext.sqlite3")
        writer = Nabu::Store.connect_fulltext(path)
        seed_corpus(fulltext: writer)
        writer.disconnect

        readonly = Nabu::Store.connect_fulltext(path, readonly: true)
        begin
          assert_equal 4, probe(fulltext: readonly).candidate_ceiling(["aurora"]),
                       "the temp-schema vocab table needs no write access to the file"
        ensure
          readonly.disconnect
        end
      end
    end
  end
end
