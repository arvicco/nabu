# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# digilibLT in CapiTainS TEI (github.com/lascivaroma/digiliblt): the
# second, small digilibLT lane. It takes ONLY the texts the lemmatized
# `digiliblt` lane cannot carry — the 18 absent from CIRCSE's archives plus
# the clean copy of dlt000079 — by a declared list keyed on the digilibLT
# id; every other edition is skipped by rule. Editions parse through the
# cllg-tei family (citeStructure trees). Fixtures: trimmed real files,
# test/fixtures/digiliblt-tei/README.md.
class DigilibltTeiTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("digiliblt-tei")

  PLACENTINUS = "urn:cts:latinLit:dlt000571.dlt000571.digilibLT-lat1"
  BRUXELLENSIA = "urn:cts:latinLit:tlg4096.tlg004.digilibLT-lat1"
  PACATUS = "urn:cts:latinLit:stoa0217a.stoa001.digilibLT-lat1"
  CASSIUS = "urn:cts:latinLit:stoa0077a.stoa001.digilibLT-lat1"
  SCAURUS = "urn:cts:latinLit:dlt000441.dlt001.digilibLT-lat1"

  def conformance_adapter
    Nabu::Adapters::DigilibltTei.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "digiliblt-tei"
  end

  def adapter
    @adapter ||= Nabu::Adapters::DigilibltTei.new
  end

  def refs
    @refs ||= adapter.discover(FIXTURES).to_h { |ref| [ref.id, ref] }
  end

  def parsed(urn)
    adapter.parse(refs.fetch(urn))
  end

  def passages(urn)
    parsed(urn).passages.to_h { |passage| [passage.urn.delete_prefix("#{urn}:"), passage] }
  end

  # -- manifest --------------------------------------------------------------

  def test_manifest
    manifest = Nabu::Adapters::DigilibltTei.manifest
    assert_equal "digiliblt-tei", manifest.id
    assert_equal "nc", manifest.license_class
    assert_equal "https://github.com/lascivaroma/digiliblt", manifest.upstream_url
    assert_equal "cllg-tei", manifest.parser_family
    assert_match(/Attribution-NonCommercial-ShareAlike 4\.0/, manifest.license)
  end

  # -- the declared selection -----------------------------------------------------

  def test_the_declared_list_is_the_eighteen_unheld_texts_plus_the_clean_dlt000079
    accepted = Nabu::Adapters::DigilibltTei::ACCEPTED
    assert_equal 19, accepted.size
    unheld = %w[159 160 231 233 299 384 387 441 571 584 588 589 590 597 656 657 659 660].map { |n| "dlt000#{n}" }
    assert_equal (unheld + ["dlt000079"]).sort, accepted.keys.sort
    assert_match(/damaged/, accepted.fetch("dlt000079"))
  end

  def test_discover_yields_only_the_declared_texts_by_their_cts_urns
    assert_equal [BRUXELLENSIA, CASSIUS, PACATUS, PLACENTINUS, SCAURUS].sort, refs.keys.sort
    assert_equal "dlt000571", refs.fetch(PLACENTINUS).metadata["digiliblt_id"]
    assert_equal "dlt000079", refs.fetch(CASSIUS).metadata["digiliblt_id"]
  end

  def test_a_text_held_in_the_lemmatized_lane_is_a_counted_skip_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_predicate skips, :clean?
    assert_equal 2, skips.skipped_by_rule
    note = skips.notes.join("\n")
    assert_match(/2 editions held in the lemmatized lane/, note)
    assert_match(/dlt000013/, note)
  end

  # phi1363.phi002's header idno says DLT000024 (Asper's Ars), but the text
  # is digilibLT's dlt000570 (σχήματα λόγου) — upstream's source file
  # carries the wrong idno. The correction table rights the dedup key.
  def test_a_mis_stamped_idno_is_corrected_before_the_dedup
    note = adapter.discovery_skips(FIXTURES).notes.join("\n")
    assert_match(/dlt000570/, note)
    refute_match(/dlt000024/, note)
  end

  # -- parse -----------------------------------------------------------------

  def test_the_itinerarium_cites_its_chapters_by_verbatim_n
    cited = passages(PLACENTINUS)
    assert_equal %w[1S 1R 2S 2R], cited.keys
    assert_match(/\APrecedente beato Antonino martyre, ex eo quod a civitate Placentina egressus sum/,
                 cited.fetch("1S").text)
    assert_equal "lat", parsed(PLACENTINUS).language
  end

  def test_the_hermeneumata_cite_section_colon_page_by_self_closing_milestones
    assert_equal ["fragment:p.393col.aGoetz", "fragment:p.393col.bGoetz", "glossarium:p.398col.a2Goetz"],
                 passages(BRUXELLENSIA).keys
  end

  def test_the_panegyric_cites_its_chapters
    assert_equal %w[1 2 3], passages(PACATUS).keys
    assert_match(/\ASi quis umquam fuit, imperator Auguste/, passages(PACATUS).fetch("1").text)
  end

  def test_the_clean_de_medicina_parses
    cited = passages(CASSIUS)
    assert_equal %w[index pr.1], cited.keys
    assert_match(/DE MEDICINA CASSII FELICIS/, cited.fetch("index").text)
  end

  # The whole of Ps.-Scaurus sits inside one editorial <del> (digilibLT's
  # bracketed expunction): kept as text, never reduced to its heading.
  def test_an_editorial_expunction_stays_in_the_text
    text = passages(SCAURUS).fetch("1").text
    assert_match(/\Ade oratione eiusque partibus Terentius Scaurus de ordinatione partium orationis\./, text)
    assert_operator text.length, :>, 400
  end

  # -- metadata (the aggressive-mining law) -----------------------------------

  def test_metadata_from_the_tei_header_and_cts_catalog
    meta = parsed(PLACENTINUS).metadata
    assert_equal "Itinerarium Antonini Placentini recensio prior", meta["work"]
    assert_equal "Anonymus", meta["author"]
    assert_equal "dlt000571", meta["digiliblt_id"]
    assert_equal "Geography|Religion", meta["genre"]
    assert_match(/Milani/, meta["edition"])
    assert_match(/not in the lemmatized lane/, meta["selection"])
  end

  def test_the_author_falls_back_to_the_cts_groupname
    assert_equal "Cassius Felix", parsed(CASSIUS).metadata["author"]
    assert_equal "Drepanius, Latinus Pacatus", parsed(PACATUS).metadata["author"]
    assert_equal "Dositheus (Ps.)", parsed(BRUXELLENSIA).metadata["author"]
  end

  def test_a_stated_year_range_is_the_composition_envelope
    assert_equal({ "not_before" => 560, "not_after" => 570, "raw" => "560-570", "class" => "composition" },
                 parsed(PLACENTINUS).metadata["date"])
  end

  def test_a_century_coded_creation_date_is_a_century_envelope
    assert_equal({ "not_before" => 301, "not_after" => 400, "raw" => "0399", "class" => "composition" },
                 parsed(BRUXELLENSIA).metadata["date"])
  end

  def test_the_title_year_dates_the_panegyric
    assert_equal({ "not_before" => 389, "not_after" => 389, "raw" => "a. 389 p. Chr.", "class" => "composition" },
                 parsed(PACATUS).metadata["date"])
  end

  def test_an_undated_uncategorized_text_claims_neither
    meta = parsed(CASSIUS).metadata
    refute meta.key?("date")
    refute meta.key?("genre")
  end

  # -- idempotency ---------------------------------------------------------------

  def test_two_parses_are_identical
    first = parsed(PLACENTINUS)
    second = adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == PLACENTINUS })
    assert_equal(first.passages.map { |p| [p.urn, p.text] }, second.passages.map { |p| [p.urn, p.text] })
    assert_equal first.metadata, second.metadata
  end

  # -- fetch: sparse git cone (local git, no network) -------------------------------

  def test_fetch_clones_the_data_cone_through_the_non_destructive_git_path
    Dir.mktmpdir("nabu-digiliblt-tei-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.cp_r(FIXTURES, upstream)
      FileUtils.mkdir_p(File.join(upstream, "sources"))
      File.write(File.join(upstream, "sources", "dlt000001.xml"), "<TEI/>\n")
      Nabu::Shell.run("git", "init", "-q", upstream)
      Nabu::Shell.run("git", "-C", upstream, "add", ".")
      Nabu::Shell.run("git", "-C", upstream, "-c", "user.email=test@test", "-c", "user.name=test",
                      "commit", "-q", "-m", "seed")
      tei = adapter
      tei.define_singleton_method(:repo_url) { upstream }
      work = File.join(root, "canonical")
      report = tei.fetch(work)
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      refute File.exist?(File.join(work, "sources")), "the source-TEI directory stays outside the cone"
      assert File.file?(File.join(work, "LICENSE.md"))
      assert_equal refs.keys.sort, tei.discover(work).map(&:id).sort
    end
  end
end
