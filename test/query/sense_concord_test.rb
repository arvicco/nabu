# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::SenseConcord (`nabu concord --sense`): concordance lines
  # for a word in ONE dictionary sense, the keyword being the very token
  # that cites the sense. Real dcs fixtures end to end (the chapters, the
  # dcs-senses shelf, the sense facet pairs under the SHIPPED facet_map
  # rule). Fixture census used here: Su. 35 sentence 2612 cites 25349
  # (length) through āyāma four times and then once through parimāṇa
  # (token 108, parimāṇau), and 27121 (thumb) through aṅguṣṭha and aṅguli.
  class SenseConcordTest < Minitest::Test
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("dcs")
    ANGULA = "urn:nabu:dcs:5:3363:2612"

    def setup
      @catalog = class_template_db do |db|
        source = Nabu::Store::Source.create(slug: "dcs", name: "DCS", adapter_class: "Nabu::Adapters::Dcs",
                                            license_class: "attribution")
        Nabu::Store::Loader.new(db: db, source: source, ledger: nil)
                           .load_from(Nabu::Adapters::Dcs.new, workdir: FIXTURES)
        Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                     .load_from(Nabu::Adapters::DcsLexiconLane.new, workdir: FIXTURES)
        Nabu::Store::PassageFacetBuilder.rebuild!(catalog: db, facet_map: facet_map)
      end
    end

    def facet_map
      @facet_map ||= Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    end

    def concord = Nabu::Query::SenseConcord.new(catalog: @catalog, facet_map: facet_map)

    def test_a_sense_by_name_gives_its_line_with_the_citing_token_as_keyword
      page = concord.page("finger")
      assert_equal %w[59344], page.senses.map(&:id)
      assert_equal "the length of breadth of a finger used as a linear measure", page.senses.first.gloss
      line = only(page.lines)
      assert_equal ANGULA, line.row.urn
      assert_equal "aṅgula", line.lemma
      assert line.row.located, "the citing token is found in the passage as written"
      assert_equal "dcs", line.row.source
      assert_equal "attribution", line.row.license_class
      assert_equal [1, false], [page.total, page.bounded]
    end

    # The token grain: the passage cites 25349 first through āyāma, but a
    # lemma asks for the parimāṇa token, so that is the keyword.
    def test_a_lemma_picks_its_own_token_inside_the_passage
      line = only(concord.page("25349", lemma: "parimāṇa").lines)
      assert_equal "parimāṇa", line.lemma
      assert_match(/\Aparimāṇau/, line.row.keyword)
      assert_equal "āyāma", only(concord.page("25349").lines).lemma, "no lemma: the first citing token"
    end

    def test_a_passage_citing_the_sense_through_another_word_is_counted_apart
      page = concord.page("27121", lemma: "aṅguṣṭha")
      assert_equal 1, page.total
      empty = concord.page("25349", lemma: "aṅguli")
      assert_empty empty.lines
      assert_equal 0, empty.total
      assert_equal({ "āyāma" => 1, "parimāṇa" => 1 }, empty.others, "the words the sense is cited through")
    end

    # Past the pool the lemma's total is a floor, and the page says how
    # many of the sense's passages were read.
    def test_a_lemma_total_past_the_pool_is_a_floor
      page = concord.page("59344", lemma: "aṅgula", pool: 0)
      assert_equal [true, 0, 1], [page.bounded, page.read, page.passages]
      full = concord.page("59344", lemma: "aṅgula")
      assert_equal [false, 1, 1, 1], [full.bounded, full.read, full.passages, full.total]
    end

    def test_a_name_naming_several_senses_is_refused_with_their_ids
      error = assert_raises(Nabu::Query::Senses::Error) { concord.page("%") }
      assert_match(/names \d+ senses — give one id/, error.message)
      assert_match(/59344 finger/, error.message)
    end

    def test_no_such_sense_is_an_empty_page
      page = concord.page("zzzz-no-such-sense")
      assert_empty page.senses
      assert_empty page.lines
      assert_equal 0, page.total
    end

    def test_offset_and_limit_page_the_lines
      assert_empty concord.page("59344", offset: 1).lines
      assert_equal 1, concord.page("59344", limit: 1).lines.size
    end

    def test_an_unbuilt_index_is_an_honest_error
      @catalog[:passage_facets].delete
      @catalog[:passage_facet_values].delete
      error = assert_raises(Nabu::Query::Senses::Error) { concord.page("59344") }
      assert_match(/sense index is not built yet/, error.message)
    end

    # Concord#token_line: the n-th written occurrence of the token's form
    # is the keyword, so a word written twice in two senses shows the
    # token that cites the sense asked for.
    def test_token_line_finds_the_nth_occurrence
      kwic = Nabu::Query::Concord.new(catalog: @catalog, fulltext: nil)
      hit = Nabu::Query::SenseConcord::Hit.new(urn: ANGULA, text: "rāmo vanaṃ gacchati rāmo gṛhaṃ gacchati",
                                               language: "san", license_class: "attribution")
      first = kwic.token_line(hit, %w[gacchati], occurrence: 0, width: 40)
      second = kwic.token_line(hit, %w[gacchati], occurrence: 1, width: 40)
      assert_equal "rāmo vanaṃ", first.left.strip
      assert_equal "rāmo vanaṃ gacchati rāmo gṛhaṃ", second.left.strip
      assert_equal "gacchati", second.keyword
      refute kwic.token_line(hit, %w[nāsti], occurrence: 0, width: 40).located
    end

    private

    def only(items)
      assert_equal 1, items.size, items.inspect
      items.first
    end
  end
end
