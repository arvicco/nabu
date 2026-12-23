# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# MordvinFolkPoetry adapter tests: the eight volumes of Mordwinische
# Volksdichtung as EMERALD-FELT text files — marked-up songs (proofread
# or not) and the volumes' OCR. Fixtures are line ranges cut verbatim from
# four of the eight files (test/fixtures/mordvin-folk-poetry/README.md).
class MordvinFolkPoetryTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("mordvin-folk-poetry")
  KLASS = Nabu::Adapters::MordvinFolkPoetry
  BASE = "urn:nabu:mordvin-folk-poetry"

  def conformance_adapter = KLASS.new
  def conformance_workdir = FIXTURES
  def adapter = KLASS.new

  def document(id)
    @documents ||= adapter.discover(FIXTURES).to_h { |ref| [ref.id, adapter.parse(ref)] }
    @documents.fetch("#{BASE}:#{id}")
  end

  def test_manifest_records_the_non_commercial_mark
    manifest = KLASS.manifest
    assert_equal "nc", manifest.license_class
    assert_match(/license="NC"/, manifest.license)
    assert_match(/Paasonen/, manifest.license)
  end

  def test_one_volume_document_per_file_and_one_per_marked_up_song
    ids = adapter.discover(FIXTURES).map(&:id)
    assert_equal %w[sust161 sust161.t1 sust161.t24 sust178 sust77 sust77.t1 sust77.t2 sust77.t44 sust91]
      .map { |id| "#{BASE}:#{id}" }.sort, ids.sort
  end

  def test_the_readme_is_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
  end

  def test_a_proofread_song_of_volume_one_keeps_transcription_cyrillic_and_german
    song = document("sust77.t1")
    assert_equal "Das Leben einst und jetzt", song.title
    assert_equal "myv", song.language
    assert_equal "corrected-ocr", song.metadata["text_nature"]
    assert_equal "18981210", song.metadata["datefrom"]
    assert_equal "Кирёнизэ::ḱiŕo-ńize͔", song.metadata["author"]
    assert_match(/\AE:Bag: с\. Багана/, song.metadata["place"])
    first = song.passages.first
    assert_equal "mastor mastor mastor-ava\nmastor-ava mastoroń ḱiŕd́i", first.text
    assert_equal "Мастор мастор Масторава Масторава Масторонь кирди!", first.annotations["text"]
    assert_equal "Die Erde, die Erde, die Erdmutter,\ndie Erdmutter, die Herrscherin über die Erde!",
                 first.annotations["text_deu"]
    assert_equal({ "sent_id" => "MYV-SUST-77-1:1", "pgno" => "1" },
                 first.annotations.slice("sent_id", "pgno"))
    assert_equal 14, song.size
  end

  def test_volume_five_reads_the_multi_line_header_and_skips_footnote_comments
    song = document("sust161.t1")
    assert_equal "Nischke-pas, der Himmelsgott", song.title
    assert_match(/\Av́äzofka \(Vjazovka\)/, song.metadata["place"])
    assert_nil song.metadata["datefrom"], "??1903, ??1911 is not a stated year"
    first = song.passages.first
    assert_equal "moro: ḱeze͔ŕeń vjazovskoj malaj babań", first.text
    assert_equal({ "pgno" => "2", "text_deu" => "Lied der alten (einstigen) Mal aj-Alten aus dem Dorfe Vjazovka" },
                 first.annotations)
    refute(song.passages.any? { |p| p.text.include?("Dem.") })
  end

  def test_placeholder_titles_and_places_are_not_kept
    song = document("sust161.t24")
    assert_equal "Mordwinische Volksdichtung, sust161.t24", song.title
    assert_nil song.metadata["place"]
  end

  def test_the_unclosed_last_song_spills_its_trailing_ocr_back_to_the_volume
    song = document("sust161.t24")
    assert_equal "śijadi͔ sonʒo bojar f́iĺa laƞks śeĺḿeze͔", song.passages.last.text
    volume = document("sust161")
    assert(volume.passages.any? { |p| p.language == "de" && p.text.include?("Bojaren Filja") })
  end

  def test_an_unproofread_song_is_ocr_split_into_language_runs_with_its_page
    song = document("sust77.t44")
    assert_equal "machine-ocr", song.metadata["text_nature"]
    assert_equal({ "datefrom" => "18990210", "place" => "E:Ba" }, song.metadata.slice("datefrom", "place"))
    assert(song.passages.all? { |p| p.annotations["page"] == "171" })
    assert_match(/\Aıo\. mad'i·ń udį·ń anna polaj/, song.passages.first.text)
    assert_equal "myv", song.passages.first.language
    german = song.passages.find { |p| p.text.start_with?("Als er zurückkam") } || flunk("German run missing")
    assert_equal "de", german.language
  end

  def test_volume_four_pages_carry_their_printed_number_and_moksha
    volume = document("sust91")
    assert_equal "mdf", volume.language
    assert_equal "machine-ocr", volume.metadata["text_nature"]
    page8 = volume.passages.find { |p| p.text.start_with?("aśkə̑tś sakšnat") } || flunk("page 8 missing")
    assert_equal({ "page" => "8" }, page8.annotations)
    assert_equal "mdf", page8.language
  end

  def test_volume_eight_sits_on_the_mordvin_family_node
    assert_equal "urj-mdv", document("sust178").language
    assert_equal "VIII", document("sust178").metadata["volume"]
  end

  def test_fetch_clones_only_the_texts_cone
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_repo(upstream)
      workdir = File.join(root, "canonical")
      a = adapter
      a.define_singleton_method(:repo_url) { upstream }
      a.fetch(workdir)
      assert File.file?(File.join(workdir, KLASS::DIR, "erz_SUST_77.txt"))
      refute File.exist?(File.join(workdir, "emerald", "dictionaries"))
    end
  end

  private

  def make_repo(dir)
    run = ->(*argv) { Nabu::Shell.run("git", "-C", dir, *argv) }
    Nabu::Shell.run("git", "init", "--quiet", dir)
    run.call("config", "user.email", "test@example.invalid")
    run.call("config", "user.name", "Test")
    FileUtils.mkdir_p(File.join(dir, "emerald", "dictionaries"))
    File.write(File.join(dir, "emerald", "dictionaries", "x.xml"), "<r/>\n")
    FileUtils.cp_r(File.join(FIXTURES, "emerald", "fieldwork-and-early-literary-texts"), File.join(dir, "emerald"))
    run.call("add", ".")
    run.call("commit", "--quiet", "-m", "init")
  end
end
