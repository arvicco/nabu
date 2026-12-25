# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::Brinton: the five native-text volumes of Brinton's Library
# of Aboriginal American Literature in their Project Gutenberg HTML editions.
# Fixtures: each edition trimmed to its head, two or three units of text and
# translation, and the Gutenberg licence end; the plain-text twin of the
# Güegüence (its head) as the rejected grain.
class BrintonTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("brinton")
  PREFIX = "urn:nabu:brinton:"

  def adapter = Nabu::Adapters::Brinton.new(pause: 0)
  def conformance_adapter = adapter
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "brinton"

  def parsed(urn)
    ref = adapter.discover(FIXTURES).find { |candidate| candidate.id == urn }
    refute_nil ref, "no ref #{urn}"
    adapter.parse(ref)
  end

  def keys(document) = document.passages.map { |p| p.urn.delete_prefix("#{document.urn}:") }

  def test_manifest_is_open_with_the_gutenberg_terms_quoted
    manifest = adapter.manifest
    assert_equal "open", manifest.license_class
    assert_match(/for the use of anyone anywhere at no cost/, manifest.license)
    assert_equal "brinton-html", manifest.parser_family
  end

  def test_discover_yields_each_unit_with_its_english_sibling
    ids = adapter.discover(FIXTURES).map(&:id)
    expected = %w[rig-veda.i rig-veda.ii nahuatl-poetry.i nahuatl-poetry.ii annals maya.mani maya.chumayel
                  gueguence].flat_map { |id| ["#{PREFIX}#{id}", "#{PREFIX}#{id}-en"] }
    assert_equal expected.sort, ids.sort
  end

  def test_the_plain_text_twin_is_a_rule_skip
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_match(%r{40559/40559-0\.txt: skipped by rule}, skips.notes.first)
  end

  def test_a_rig_veda_hymn_keeps_verses_and_gloss_apart_from_the_english
    hymn = parsed("#{PREFIX}rig-veda.i")
    assert_equal "nci", hymn.language
    assert_equal %w[1 2 3 4 5 6 g1 g2 g3 g4 g5 g6], keys(hymn)
    assert hymn.passages.first.text.start_with?("Vitzilopuchi, yaquetlaya, yyaconay")
    assert_equal "gloss", hymn.passages.last.annotations["layer"]
    english = parsed("#{PREFIX}rig-veda.i-en")
    assert_equal "eng", english.language
    assert_equal %w[1 2 3 4 5 6], keys(english)
    assert english.passages.first.text.start_with?("Huitzilopochtli is first in rank")
    assert_equal "translation", english.metadata["kind"]
  end

  def test_a_nahuatl_song_pairs_stanza_by_stanza_without_the_numbers
    song = parsed("#{PREFIX}nahuatl-poetry.i")
    english = parsed("#{PREFIX}nahuatl-poetry.i-en")
    assert_equal keys(song), keys(english)
    assert_equal "1", keys(song).first
    assert song.passages.first.text.start_with?("Ninoyolnonotza, campa nicuiz yectli")
    assert english.passages.first.text.start_with?("I am wondering where I may gather")
    assert_equal "songs", song.metadata["genre"]
  end

  def test_the_annals_read_parras_letters_and_drop_the_page_numbers
    annals = parsed("#{PREFIX}annals")
    assert_equal "cak", annals.language
    first = annals.passages.first
    assert first.text.start_with?("VAE XTINUꜯIBAH HALAL QUITZIH HE NABEY Ka tata ka mama"), first.text[0, 60]
    texts = annals.passages.map(&:text).join(" ")
    assert_includes texts, "laꜫabex", "the tresillo image reads ꜫ"
    refute_match(/\[\d+\]/, texts, "page numbers are apparatus")
    heading = annals.passages.find { |p| p.annotations["heading"] }
    assert heading.text.start_with?("Qui ꜭhacbal ꜭa ka mama"), "the cuatrillo image reads ꜭ"
    assert_equal keys(annals), keys(parsed("#{PREFIX}annals-en"))
  end

  def test_the_maya_chronicles_pair_by_anchor_and_carry_table_rows
    mani = parsed("#{PREFIX}maya.mani")
    assert_equal "yua", mani.language
    assert_equal %w[1 2 3], keys(mani)
    assert mani.passages.first.text.start_with?("Lai u tzolan katun lukci ti cab")
    refute_includes mani.passages.first.text, "Notes"
    chumayel = parsed("#{PREFIX}maya.chumayel")
    assert_equal "intro", keys(chumayel).first
    assert_includes chumayel.passages.map(&:text).join(" "), "Can ahau lae."
    assert_equal keys(chumayel), keys(parsed("#{PREFIX}maya.chumayel-en"))
  end

  def test_the_gueguence_pairs_speeches_by_page_with_speaker_and_direction
    play = parsed("#{PREFIX}gueguence")
    english = parsed("#{PREFIX}gueguence-en")
    assert_equal "nah", play.language
    assert_equal keys(play), keys(english)
    first = play.passages.first
    assert_equal "6.1", keys(play).first
    assert_equal "Matateco Dio mispiales, Señor Gobernador Tastuanes.", first.text
    assert_equal "Alguacil", first.annotations["speaker"]
    assert_equal "Se da principio bailando, y habla el", first.annotations["direction"]
    assert_equal "I pray God to protect you, Governor Tastuanes.", english.passages.first.text
    assert_equal "Alg", english.passages.first.annotations["speaker"]
  end

  def test_dates_carry_their_class
    assert_equal({ "not_before" => 1571, "not_after" => 1604 },
                 parsed("#{PREFIX}annals").metadata["date"].slice("not_before", "not_after"))
    assert_equal "composition", parsed("#{PREFIX}annals").metadata.dig("date", "class")
    assert_equal "artifact", parsed("#{PREFIX}rig-veda.i").metadata.dig("date", "class")
  end

  def test_mirror_urls_follow_the_collection_layout
    assert_equal "https://gutenberg.pglaf.org/2/0/7/7/20775/20775-h/20775-h.htm",
                 Nabu::Adapters::Brinton.mirror_url(20_775)
  end

  def test_fetch_takes_the_five_html_editions_from_the_mirror
    Dir.mktmpdir do |dir|
      Nabu::Adapters::Brinton::BOOKS.each do |book|
        stub_request(:get, Nabu::Adapters::Brinton.mirror_url(book.ebook))
          .to_return(status: 200, body: File.binread(File.join(FIXTURES, book.ebook.to_s, "#{book.ebook}-h.htm")),
                     headers: { "Last-Modified" => "Tue, 01 Jan 2019 00:00:00 GMT" })
      end
      adapter.fetch(dir)
      assert_equal 16, adapter.discover(dir).count
      assert_equal 0, adapter.discovery_skips(dir).skipped_by_rule
    end
  end
end
