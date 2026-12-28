# frozen_string_literal: true

require "test_helper"
require "nabu/query/saved_set"

# A saved result set's pure half: the hit addresses and the total read off a
# command's own output, the command line a citation quotes, and the
# difference between the saved run and today's.
class SavedSetQueryTest < Minitest::Test
  SavedSet = Nabu::Query::SavedSet

  SEARCH_OUT = <<~OUT
    urn:cts:latinLit:phi0448.phi001.perseus-lat2:1.1.1 [lat]  · Classical Latin · 52–51 BCE (composition)
      from: Gallic War — Julius Caesar
      [Gallia] est omnis divisa in partes tres, quarum…
    urn:cts:latinLit:phi0836.phi002.perseus-lat6:1.pr [lat]
      …nusquam quidem non [est], urn:not:a:hit siquidem…
    2 hits (snippet shows the text as stored; matching is fold-aware)
  OUT

  CONCORD_OUT = <<~OUT
    Μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος          urn:cts:greekLit:tlg0012.tlg001.cllg-grc1:1.1 [grc]
    μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος          urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1 [grc]
    2 lines of 192 matching passages (KWIC; keyword in pristine text; corpus order)
  OUT

  LEMMA_OUT = <<~OUT
    lemma ἄειδω [grc] — first attested 8th c. BCE (composition)
    dictionaries (nabu define for the full entry):
      lsj: ἀείδω — sing  urn:nabu:dict:lsj:n1587
    lemma: 3,072 attestations · 22 dated centuries (0.0s)
  OUT

  def test_search_hits_are_the_lines_opening_with_an_address_and_the_total_is_the_footer
    addresses, total = SavedSet.extract("search", SEARCH_OUT)
    assert_equal %w[urn:cts:latinLit:phi0448.phi001.perseus-lat2:1.1.1
                    urn:cts:latinLit:phi0836.phi002.perseus-lat6:1.pr], addresses
    assert_equal 2, total
  end

  def test_a_search_with_no_matches_totals_zero_and_a_count_reads_its_own_line
    assert_equal [[], 0], SavedSet.extract("search", "no matches\nnote: something\n")
    assert_equal [[], 245_212], SavedSet.extract("search", "245212 passages match (every match counted)\n")
  end

  def test_concord_takes_each_lines_address_and_the_total_of_matching_passages
    addresses, total = SavedSet.extract("concord", CONCORD_OUT)
    assert_equal 2, addresses.size
    assert_equal "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1", addresses.last
    assert_equal 192, total
  end

  def test_lemma_takes_every_address_and_its_attestation_count
    addresses, total = SavedSet.extract("lemma", LEMMA_OUT)
    assert_equal ["urn:nabu:dict:lsj:n1587"], addresses
    assert_equal 3072, total
  end

  def test_colour_escapes_never_reach_an_address
    addresses, = SavedSet.extract("search", "\e[1murn:a:b:1\e[0m [lat]\n1 hit (x)\n")
    assert_equal ["urn:a:b:1"], addresses
  end

  def test_the_command_line_quotes_what_needs_quoting_and_names_every_filter
    line = SavedSet.command_line("search", ["Gallia est omnis divisa"], [%w[--source perseus-latin], %w[--limit 5]])
    assert_equal 'nabu search "Gallia est omnis divisa" --source perseus-latin --limit 5', line
    assert_equal "nabu search --lemma λέγω --gold-only",
                 SavedSet.command_line("search", [], [%w[--lemma λέγω], ["--gold-only"]])
  end

  def record(addresses:, total:, state: "aaaa")
    SavedSet::Record.new(name: "n", command: "search", arguments: ["q"], options: { "limit" => 5 },
                         command_line: "nabu search q --limit 5", saved_on: "2026-12-27", nabu_version: "1.0",
                         state_id: state, state_since: "2026-12-20", total: total, addresses: addresses)
  end

  def test_the_same_hits_on_the_same_state_are_unchanged
    change = SavedSet.compare(record(addresses: %w[urn:a urn:b], total: 2), addresses: %w[urn:a urn:b], total: 2,
                                                                            state_id: "aaaa")
    assert change.unchanged?
    assert_empty change.added
    assert_empty change.gone
  end

  def test_added_and_gone_addresses_and_both_totals_are_listed
    change = SavedSet.compare(record(addresses: %w[urn:a urn:b], total: 2), addresses: %w[urn:b urn:c urn:d],
                                                                            total: 3, state_id: "bbbb")
    refute change.unchanged?
    assert_equal %w[urn:c urn:d], change.added
    assert_equal %w[urn:a], change.gone
    assert_equal [2, 3], [change.total_before, change.total_after]
    assert_equal %w[aaaa bbbb], [change.state_before, change.state_after]
  end

  def test_a_new_order_alone_is_a_change
    change = SavedSet.compare(record(addresses: %w[urn:a urn:b], total: 2), addresses: %w[urn:b urn:a], total: 2,
                                                                            state_id: "aaaa")
    refute change.unchanged?
    assert change.reordered?
  end

  def test_a_record_round_trips_through_its_hash
    saved = record(addresses: %w[urn:a], total: 1)
    assert_equal saved, SavedSet::Record.from_h(saved.to_h)
    assert_equal "q", saved.to_h["arguments"].first
  end

  def test_the_citation_names_the_set_the_command_the_total_the_state_and_the_date
    line = SavedSet.citation(record(addresses: %w[urn:a], total: 1))
    assert_match(/result set "n"/, line)
    assert_match(/nabu search q --limit 5/, line)
    assert_match(/1 hit\b/, line)
    assert_match(/library state aaaa \(2026-12-20\)/, line)
    assert_match(/saved 2026-12-27/, line)
    assert_match(/Nabu 1\.0/, line)
  end

  def test_the_total_is_named_in_the_commands_own_words
    assert_equal "1 hit", SavedSet.hits(1)
    assert_equal "192 matching passages", SavedSet.hits(192, "concord")
    assert_equal "3,072 attestations", SavedSet.hits(3072, "lemma")
  end
end
