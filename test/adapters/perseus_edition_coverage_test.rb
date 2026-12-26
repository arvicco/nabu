# frozen_string_literal: true

require "test_helper"

# Which editions of one work and language the Perseus reader family loads
# (Perseus#kept_editions). The highest version always loads; a lower one
# loads too when it holds books no loaded edition holds — mostly its own
# text, cited the same way. Fixtures: trimmed real files under
# test/fixtures/perseus/versions/ (README "Edition-coverage samples").
class PerseusEditionCoverageTest < Minitest::Test
  VERSIONS = File.join(Nabu::TestSupport.fixtures("perseus"), "versions")
  LIVY = "urn:cts:latinLit:phi0914.phi001"

  def latin_refs
    Nabu::Adapters::PerseusLatin.new.discover(File.join(VERSIONS, "latinLit")).to_a
  end

  def greek_refs
    Nabu::Adapters::Perseus.new(translations: true).discover(File.join(VERSIONS, "greekLit")).to_a
  end

  # Livy upstream: lat5 holds books 31-45 (here 31 and 43), lat4 books 1-30
  # and 43-45 (here 1 and 43), lat2 books 1-45 (here 1, 6 and 31). The
  # highest keeps its standing urn; lat2 adds books 1 and 6 and loads;
  # lat4 then adds nothing a loaded edition lacks and stays out.
  def test_a_lower_edition_holding_books_the_highest_lacks_loads_beside_it
    assert_equal ["#{LIVY}.perseus-lat2", "#{LIVY}.perseus-lat5"], latin_refs.map(&:id)
  end

  def test_the_chooser_takes_the_edition_that_adds_most_before_a_higher_one
    refute_includes latin_refs.map(&:id), "#{LIVY}.perseus-lat4",
                    "lat4 adds only book 1, which lat2 also holds; lat2 adds books 1 and 6"
  end

  def test_the_kept_lower_edition_parses_with_its_own_urn_and_books
    ref = latin_refs.find { |candidate| candidate.id == "#{LIVY}.perseus-lat2" }
    document = Nabu::Adapters::PerseusLatin.new.parse(ref)
    books = document.passages.map { |passage| passage.urn.delete_prefix("#{ref.id}:").split(".").first }.uniq
    assert_equal %w[1 6 31], books
    assert_equal "lat", document.language
  end

  # Plutarch, Moralia (tlg0007.tlg067): eng3 is eng4 plus one "intro"
  # section. One passage of three is not a text of its own.
  def test_a_lower_edition_adding_only_a_minor_share_stays_out
    ids = greek_refs.map(&:id)
    assert_includes ids, "urn:cts:greekLit:tlg0007.tlg067.perseus-eng4"
    refute_includes ids, "urn:cts:greekLit:tlg0007.tlg067.perseus-eng3"
  end

  # Epictetus (tlg0557.tlg003a): eng4 cites section.sentence, eng3 sentence
  # alone — their labels do not compare, so eng3 is not read as new text.
  def test_a_lower_edition_cited_by_another_scheme_stays_out
    ids = greek_refs.map(&:id)
    assert_includes ids, "urn:cts:greekLit:tlg0557.tlg003a.perseus-eng4"
    refute_includes ids, "urn:cts:greekLit:tlg0557.tlg003a.perseus-eng3"
  end

  # Aristotle's Analytics in First1KGreek: Ross (grc2) cites the two works
  # as books 1 and 2, Bekker (grc1) as priora and posteriora. Every grc1
  # label is new, but its text is the text already held — a relabelling.
  def test_a_lower_edition_holding_the_same_text_under_other_labels_stays_out
    workdir = File.join(Nabu::TestSupport.fixtures("first1k"), "versions", "greekLit")
    ids = Nabu::Adapters::First1kGreek.new.discover(workdir).map(&:id)
    assert_equal ["urn:cts:greekLit:tlg0086.tlg001.1st1K-grc2"], ids
  end

  def test_discover_is_deterministic
    assert_equal latin_refs.map(&:id), latin_refs.map(&:id)
    assert_equal greek_refs.map(&:id).sort, greek_refs.map(&:id)
  end
end
