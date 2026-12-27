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
  ILIAD = "urn:cts:greekLit:tlg0012.tlg001"

  def latin_refs
    Nabu::Adapters::PerseusLatin.new.discover(File.join(VERSIONS, "latinLit")).to_a
  end

  def greek_refs
    Nabu::Adapters::Perseus.new(translations: true).discover(File.join(VERSIONS, "greekLit")).to_a
  end

  def parsed(urn)
    adapter = Nabu::Adapters::Perseus.new(translations: true)
    adapter.parse(adapter.discover(File.join(VERSIONS, "greekLit")).find { |ref| ref.id == urn })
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

  # == Translations by different translators are different texts
  #
  # Two English editions of one work are, upstream, almost always two
  # translators (128 of the 129 Greek works with more than one, census
  # 2026-12-26): their shared citation labels name different English, so
  # the coverage rule (which reads equal labels as one text) does not
  # weigh one against the other. Each translator's highest edition loads.

  # Plutarch, Moralia (tlg0007.tlg067): eng3 is Babbitt's Loeb, eng4 Simon
  # Ford's — not "eng4 plus an intro", though their labels nearly match.
  def test_a_lower_translation_by_another_translator_loads_beside_the_highest
    ids = greek_refs.map(&:id)
    assert_includes ids, "urn:cts:greekLit:tlg0007.tlg067.perseus-eng4"
    assert_includes ids, "urn:cts:greekLit:tlg0007.tlg067.perseus-eng3"
  end

  # Epictetus (tlg0557.tlg003a): Long (eng3) and Higginson (eng4) cite by
  # different schemes, and each is its own translation.
  def test_a_translation_by_another_translator_loads_whatever_its_citation_scheme
    ids = greek_refs.map(&:id)
    assert_includes ids, "urn:cts:greekLit:tlg0557.tlg003a.perseus-eng4"
    assert_includes ids, "urn:cts:greekLit:tlg0557.tlg003a.perseus-eng3"
  end

  # The Iliad: Butler (eng4, the standing urn) and Murray (eng3), both cut
  # by book and card. Murray's card 1.1 is his own English.
  def test_murrays_iliad_loads_beside_butlers_with_its_own_text
    ids = greek_refs.map(&:id)
    assert_includes ids, "#{ILIAD}.perseus-eng4"
    assert_includes ids, "#{ILIAD}.perseus-eng3"
    murray = parsed("#{ILIAD}.perseus-eng3")
    first = murray.passages.first
    assert_equal "#{ILIAD}.perseus-eng3:1.1", first.urn
    assert_match(/\AThe wrath sing, goddess, of Peleus' son, Achilles/, first.text)
  end

  # Each translation names its translator, read from its TEI header, so a
  # reader can tell the two English Iliads apart.
  def test_each_translation_carries_its_translator
    assert_equal "Augustus Taber Murray", parsed("#{ILIAD}.perseus-eng3").metadata["translator"]
    assert_equal "Samuel Butler", parsed("#{ILIAD}.perseus-eng4").metadata["translator"]
    assert_equal "Frank Cole Babbitt", parsed("urn:cts:greekLit:tlg0007.tlg067.perseus-eng3").metadata["translator"]
  end

  def test_an_original_language_edition_carries_no_translator
    ref = latin_refs.find { |candidate| candidate.id == "#{LIVY}.perseus-lat5" }
    refute Nabu::Adapters::PerseusLatin.new.parse(ref).metadata.key?("translator")
  end

  # Aristotle's Analytics in First1KGreek: Ross (grc2) cites the two works
  # as books 1 and 2, Bekker (grc1) as priora and posteriora. Every grc1
  # label is new, but its text is the text already held — a relabelling.
  def test_a_lower_edition_holding_the_same_text_under_other_labels_stays_out
    workdir = File.join(Nabu::TestSupport.fixtures("first1k"), "versions", "greekLit")
    ids = Nabu::Adapters::First1kGreek.new.discover(workdir).map(&:id)
    assert_equal ["urn:cts:greekLit:tlg0086.tlg001.1st1K-grc2"], ids
  end

  # Upstream files Ezra (eng3) and Nehemiah (eng4) — the Septuagint's one
  # book 2 Esdras — as two editions of tlg0527.tlg018, both the World
  # English Bible, both cited chapter.verse: every Ezra label is a
  # Nehemiah label, but none of its text is held. Another text under the
  # same labels loads beside the standing edition.
  def test_another_text_under_the_same_labels_loads_beside_the_highest
    ids = greek_refs.map(&:id)
    assert_includes ids, "urn:cts:greekLit:tlg0527.tlg018.perseus-eng4"
    assert_includes ids, "urn:cts:greekLit:tlg0527.tlg018.perseus-eng3"
    ezra = parsed("urn:cts:greekLit:tlg0527.tlg018.perseus-eng3")
    assert ezra.passages.first.text.start_with?("Now in the first year of Cyrus king of Persia"),
           ezra.passages.first.text
  end

  def test_discover_is_deterministic
    assert_equal latin_refs.map(&:id), latin_refs.map(&:id)
    assert_equal greek_refs.map(&:id).sort, greek_refs.map(&:id)
  end
end
