# frozen_string_literal: true

require "test_helper"

# config/work_dates.yml (Nabu::WorkDates): the cited work-level composition
# dates. A row is refused without a citation, with an unknown basis, a
# malformed work urn, year 0 or an inverted envelope — and the shipped
# table loads clean, every row cited.
class WorkDatesTest < Minitest::Test
  def table(rows) = Nabu::WorkDates.new("works" => rows)

  def row(**over)
    { "not_before" => -63, "not_after" => -63, "basis" => "delivered", "citation" => "OCD4" }
      .merge(over.transform_keys(&:to_s))
  end

  def test_a_row_without_a_citation_is_refused
    error = assert_raises(Nabu::WorkDates::ConfigError) do
      table("urn:cts:latinLit:phi0474.phi013" => row(citation: " "))
    end
    assert_match(/carries no citation/, error.message)
  end

  def test_malformed_rows_are_refused
    { "urn:cts:latinLit:phi0474.phi013.perseus-lat2" => row,
      "urn:cts:latinLit:phi0474.phi013" => row(basis: "printed") }.each do |urn, spec|
      assert_raises(Nabu::WorkDates::ConfigError) { table(urn => spec) }
    end
    assert_raises(Nabu::WorkDates::ConfigError) { table("urn:cts:latinLit:phi0001.phi001" => row(not_before: 0)) }
    assert_raises(Nabu::WorkDates::ConfigError) do
      table("urn:cts:latinLit:phi0001.phi001" => row(not_before: -19, not_after: -29))
    end
  end

  # The CSEL editions number some works and textgroups with a letter
  # (Augustine's Contra Fortunatum is stoa0040.stoa024b, Cyprian's group
  # stoa0104a): a work urn may end either part in one letter, and its
  # prefix still never reaches the unlettered work beside it.
  def test_a_lettered_work_number_is_a_work_urn
    dates = table("urn:cts:latinLit:stoa0040.stoa024b" => row, "urn:cts:latinLit:stoa0104a.stoa001" => row)
    assert_equal "urn:cts:latinLit:stoa0040.stoa024b.", dates.rows.first.prefix
    assert_equal %w[lat lat], dates.rows.map(&:language)
    assert_raises(Nabu::WorkDates::ConfigError) { table("urn:cts:latinLit:stoa0040.stoa024bc" => row) }
  end

  def test_the_language_is_the_namespaces
    dates = table("urn:cts:greekLit:tlg0085.tlg002" => row, "urn:cts:latinLit:phi0690.phi003" => row)
    assert_equal %w[grc lat], dates.rows.map(&:language)
    assert_equal "urn:cts:greekLit:tlg0085.tlg002.", dates.rows.first.prefix
  end

  # The guard: the shipped table loads, and no row lacks a citation.
  def test_the_shipped_table_cites_every_row
    Nabu::WorkDates.reset!
    dates = Nabu::WorkDates.default
    refute_nil dates
    assert_operator dates.rows.size, :>=, 50
    dates.rows.each { |each| refute_empty each.citation.strip, each.urn }
    catiline = dates.lookup("urn:cts:latinLit:phi0474.phi013")
    aeneid = dates.lookup("urn:cts:latinLit:phi0690.phi003")
    assert_equal [-63, -63], [catiline.not_before, catiline.not_after]
    assert_equal [-29, -19], [aeneid.not_before, aeneid.not_after]
  ensure
    Nabu::WorkDates.reset!
  end

  # The table reaches past the first 96 works into the dated canon: the
  # Latin and Greek works a standard handbook dates, each row cited.
  def test_the_shipped_table_dates_the_major_canon
    Nabu::WorkDates.reset!
    dates = Nabu::WorkDates.default
    assert_operator dates.rows.size, :>=, 250
    expect = {
      "urn:cts:greekLit:tlg0014.tlg018" => [-330, -330], # Demosthenes, On the Crown
      "urn:cts:greekLit:tlg0026.tlg003" => [-330, -330], # Aeschines, Against Ctesiphon
      "urn:cts:latinLit:phi0914.phi0011" => [-27, -25], # Livy, book 1
      "urn:cts:latinLit:phi0474.phi034" => [-45, -45], # Cicero, Pro rege Deiotaro
      "urn:cts:latinLit:stoa0058.stoa001" => [523, 524], # Boethius, Consolation
      "urn:cts:greekLit:tlg0526.tlg001" => [93, 94] # Josephus, Jewish Antiquities
    }
    expect.each do |urn, years|
      row = dates.lookup(urn)
      refute_nil row, urn
      assert_equal years, [row.not_before, row.not_after], urn
    end
  ensure
    Nabu::WorkDates.reset!
  end

  # The re-reading of 2026-12-28 against the handbooks opened as full texts:
  # the production years of Greek drama read in Christ, the imperial Latin
  # rows in Schanz-Hosius, and the works no handbook fixes (the Historia
  # Augusta, Curtius, the Metamorphoses of Apuleius) dated as the envelope
  # of the views the handbook reports. Only rows no opened source dates stay
  # unverified, and their number does not grow.
  def test_the_reread_rows_and_the_disputed_works
    Nabu::WorkDates.reset!
    dates = Nabu::WorkDates.default
    persians = dates.lookup("urn:cts:greekLit:tlg0085.tlg002")
    assert_equal %w[verified C], [persians.verification.status, persians.verification.source]
    ecclesiazusae = dates.lookup("urn:cts:greekLit:tlg0019.tlg010")
    assert_equal [-392, -389, "disputed"], [ecclesiazusae.not_before, ecclesiazusae.not_after,
                                            ecclesiazusae.verification.status]
    hadrian = dates.lookup("urn:cts:latinLit:phi2331.phi001")
    assert_equal [284, 395, "disputed"], [hadrian.not_before, hadrian.not_after, hadrian.verification.status]
    assert_equal(30, dates.rows.count { |each| each.urn.start_with?("urn:cts:latinLit:phi2331.") })
    %w[urn:cts:latinLit:phi0860.phi001 urn:cts:latinLit:phi1212.phi002 urn:cts:latinLit:phi0660.phi001].each do |urn|
      refute_nil dates.lookup(urn), urn
    end
    unverified = dates.rows.select { |each| each.verification&.status == "unverified" }
    assert_operator unverified.size, :<=, 13, unverified.map(&:urn).join(" ")
  ensure
    Nabu::WorkDates.reset!
  end

  def test_siblings_name_a_tabled_work_and_end_any_pattern_with_a_star
    work = { "urn:cts:latinLit:phi0690.phi003" => row }
    assert_raises(Nabu::WorkDates::ConfigError) do
      Nabu::WorkDates.new("works" => work, "siblings" => { "urn:cts:latinLit:phi0690.phi001" => ["urn:nabu:x:y"] })
    end
    assert_raises(Nabu::WorkDates::ConfigError) do
      Nabu::WorkDates.new("works" => work, "siblings" => { "urn:cts:latinLit:phi0690.phi003" => ["urn:nabu:x*y"] })
    end
    dates = Nabu::WorkDates.new("works" => work.merge("urn:cts:greekLit:tlg0085.tlg002" => row),
                                "siblings" => { "urn:cts:latinLit:phi0690.phi003" => ["urn:nabu:mqdq:VERG-aene"] })
    assert_equal ["urn:nabu:mqdq:VERG-aene"], dates.lookup("urn:cts:latinLit:phi0690.phi003").siblings
    assert_equal %w[urn:nabu:glaux:0085-002* urn:nabu:diorisis:0085:002],
                 dates.lookup("urn:cts:greekLit:tlg0085.tlg002").siblings, "the Greek siblings by TLG number"
  end
end
