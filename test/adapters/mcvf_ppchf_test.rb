# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# McvfPpchf adapter tests: MCVF 2.0 and the Penn-BFM Parsed Corpus of
# Historical French (Santorini et al. 2021, CC BY-NC-SA 4.0) on the
# penn-psd family's :ppchf profile. Fixture: nine real .psd files (one
# whole, eight tree-trimmed) across both corpus directories — the
# duplicated Cassidorus copy in each — the three sources pages trimmed to
# their records, the in-repo grant and READMEs, and one specimen per
# rejected grain (an MCVF 1.0 parsed file, the annotation manual, a
# BFM-edition PPCHF file).
class McvfPpchfTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("mcvf-ppchf")
  PREFIX = "urn:nabu:mcvf-ppchf:"
  LEGER = "#{PREFIX}0980-leger-penn-v".freeze
  CHIEVRES = "#{PREFIX}1194-chievres-mcvf-p".freeze
  AUCASSIN = "#{PREFIX}122x-aucassin-mcvf-m".freeze
  CASSIDORUS = "#{PREFIX}127x-cassidorus-penn-p".freeze
  FROISSART = "#{PREFIX}1369-froissart-1-mcvf-p".freeze
  CNNA = "#{PREFIX}146x-cnna-mcvf-p".freeze
  BAYART = "#{PREFIX}1527-bayart-penn-p".freeze
  VALOIS = "#{PREFIX}158x-valois-autograph-mcvf-p".freeze
  ALL = [LEGER, CHIEVRES, AUCASSIN, CASSIDORUS, FROISSART, CNNA, BAYART, VALOIS].freeze

  def conformance_adapter = Nabu::Adapters::McvfPpchf.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "mcvf-ppchf"

  def adapter = Nabu::Adapters::McvfPpchf.new

  def document(urn)
    ref = adapter.discover(FIXTURES).find { |r| r.id == urn } || flunk("discover must yield #{urn}")
    adapter.parse(ref)
  end

  # --- manifest + identity ------------------------------------------------------

  def test_manifest_records_the_verbatim_nc_grant
    manifest = adapter.manifest
    assert_equal "nc", manifest.license_class
    assert_includes manifest.license, "Attribution-NonCommercial-ShareAlike 4.0 International"
    assert_equal "penn-psd", manifest.parser_family
    assert_equal "https://github.com/beatrice57/mcvf-plus-ppchf", manifest.upstream_url
  end

  def test_discover_yields_one_document_per_new_text_sorted_by_file_name
    assert_equal ALL, adapter.discover(FIXTURES).map(&:id)
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a, "the pre-fetch state yields nothing" }
  end

  def test_the_duplicated_cassidorus_is_one_document_read_from_the_later_revision
    refs = adapter.discover(FIXTURES).select { |r| r.id == CASSIDORUS }
    assert_equal 1, refs.size, "one text, one document"
    assert_includes refs.first.path, "/data/MCVF_2.0_2021/parsed-files/", "the copy upstream revised last"
  end

  def test_passage_censuses_and_citations
    counts = adapter.discover(FIXTURES).to_h { |ref| [ref.id, adapter.parse(ref).size] }
    assert_equal({ LEGER => 5, CHIEVRES => 7, AUCASSIN => 8, CASSIDORUS => 6, FROISSART => 4, CNNA => 11,
                   BAYART => 10, VALOIS => 7 }, counts)
    leger = document(LEGER)
    assert_equal "#{LEGER}:I.5", leger.first.urn, "the ID's PAGE.N after the comma"
    assert_equal "Domine deu devemps lauder et a sos sancz honor porter;", leger.first.text
    assert_equal "0980-LEGER-PENN-V,I.5", leger.first.annotations.fetch("id")
    assert leger.first.annotations.fetch("tree").start_with?("((IP-MAT ")
  end

  def test_titles_come_from_the_sources_pages
    assert_equal "Aucassin et Nicolette", document(AUCASSIN).title
    assert_equal "Froissart, froissart-1", document(FROISSART).title, "one record names all eight volumes"
    assert_equal "Leger", document(LEGER).title
  end

  # --- the :ppchf surface (the splitting and unification marks) -------------------

  def test_split_and_elision_marks_rejoin_on_the_surface
    valois = document(VALOIS).find { |p| p.urn.end_with?(":70.16") }
    assert_includes valois.text, "il ma sanblé", "(CL m#) glues: the original lacks the apostrophe"
    forms = valois.annotations.fetch("tokens").filter_map { |t| t["form"] }
    assert_includes forms, "m#", "the token keeps the form verbatim"
    assert_equal "C'EST D'AUCASIN ET DE NICOLETE", document(AUCASSIN).first.text,
                 "an elided form glues to the next word"
    bayart = document(BAYART).find { |p| p.urn.end_with?(":8.13") }
    assert bayart.text.start_with?("Si s'en trouverra-il peu"), "the hyphen split off \"trouverra-il\" closes up"
    zero = document(AUCASSIN).find { |p| p.annotations.fetch("tokens").any? { |t| t["form"] == "@0" } }
    assert_includes zero.text, " u ceval", "o@/u@ + @0: the added zero never renders"
  end

  def test_unified_words_read_apart_and_parentheses_render
    cnna = document(CNNA)
    unified = cnna.find { |p| p.urn.end_with?(":42.1022") }
    assert_includes unified.annotations.fetch("tokens").filter_map { |t| t["form"] }, "puis=que"
    assert_includes unified.text, "Et aussi, puis que vous estes bien garie", "puis=que reads as written: puis que"
    valois = document(VALOIS).find { |p| p.urn.end_with?(":71.43") }
    assert_equal "(je dis: si ele estoit ausi mauvesse comme ele est bonne)", valois.text,
                 "(PON <paren>) / (PON <$$paren>) glue inward"
    coded = cnna.find { |p| p.annotations.fetch("tokens").include?({ "code" => "paren" }) }
    refute_includes coded.text, "(", "a (CODE <paren>) is a marker on the code lane, never text"
  end

  def test_the_silent_end_of_sentence_leaf_never_renders
    eos = document(CHIEVRES).find { |p| p.annotations.fetch("tokens").any? { |t| t["form"] == "EOS" } }
    assert_equal "ains doivent les armes remanoir a leur oirs", eos.text
  end

  # --- the mined axes --------------------------------------------------------------

  def test_language_follows_the_registry_bands_of_the_file_name_date
    assert_equal "fro", document(LEGER).language
    assert_equal "frm", document(FROISSART).language, "1369 sits inside frm's band (1330–1600)"
    assert_equal "frm", document(CNNA).language
    assert_equal "frm", document(VALOIS).language, "158x: 1580–1589, inside frm (1330–1600)"
    assert_equal "frm", document(BAYART).language, "1527"
    assert_equal "fro", Nabu::Adapters::McvfPpchf.language_for(1329)
    assert_equal "frm", Nabu::Adapters::McvfPpchf.language_for(1330), "the registry's Old/Middle French seam"
    assert_equal "fr", Nabu::Adapters::McvfPpchf.language_for(1600)
  end

  def test_the_file_name_dates_every_text_and_the_record_prose_rides_verbatim
    assert_equal({ "not_before" => 1220, "not_after" => 1229, "raw" => "122x (file name)", "class" => "composition" },
                 document(AUCASSIN).metadata["date"], "x: the decade")
    assert_equal({ "not_before" => 980, "not_after" => 980, "raw" => "0980 (file name)", "class" => "composition" },
                 document(LEGER).metadata["date"])
    aucassin = document(AUCASSIN).metadata
    assert_equal "last quarter 12th c. or 1st half 13 c. (BFM)", aucassin["date_composition"]
    assert_match(/\Aend 13th c\. \(BFM\), "de la derniere parti du XIIIe siècle"/, aucassin["date_manuscript"],
                 "entities decoded")
    assert_equal "Unnamed manuscript", aucassin["base_manuscript"]
    assert_match(/\ARoques, Mario, ed\. 1936\. Aucassin et Nicolette/, aucassin["edition"])
    assert_equal 10_201, aucassin["words"]
    assert_equal ["aucassin"], aucassin["bfm_catalog"], "the BFM catalogue id the Notes link"
    assert_equal "Paris 1527", document(BAYART).metadata["base_edition"]
  end

  # The sources page says Aucassin's print edition "is also the basis for
  # BFM's online edition, aucassin", an id the record links: the document
  # declares itself the same text as the held BFM text. A record that says
  # nothing of the kind declares nothing.
  def test_a_record_on_the_bfm_print_edition_declares_the_same_text
    assert_equal "urn:nabu:bfm:aucassin", document(AUCASSIN).metadata["same_text"]
    assert_nil document(LEGER).metadata["same_text"]
    assert_nil document(BAYART).metadata["same_text"]
    adapter = Nabu::Adapters::McvfPpchf.new
    note = "The print edition is also the basis for BFM's online edition, roland."
    assert_nil adapter.send(:same_text, { "notes" => note, "bfm_catalog" => ["other"] }),
               "an id the record does not link declares nothing"
    assert_nil adapter.send(:same_text, { "notes" => "The MCVF uses a different edition than BFM's online " \
                                                     "edition, YvainKu.", "bfm_catalog" => ["YvainKu"] }),
               "a different edition is a second witness"
  end

  def test_file_name_fields_ride_every_document
    metadata = document(AUCASSIN).metadata
    assert_equal "data/MCVF_2.0_2021/parsed-files/122x-aucassin-mcvf-m.psd", metadata["file"]
    assert_equal "MCVF 2.0 (2021)", metadata["corpus"]
    assert_equal "mcvf", metadata["provenance"]
    assert_equal "aucassin", metadata["text_id"]
    assert_equal "m", metadata["form_code"]
    assert_equal "mixed", metadata["form"]
    assert_equal "PPCHF 1.0 (2021)", document(LEGER).metadata["corpus"]
    assert_equal "vers assonant", document(LEGER).metadata["form"]
  end

  def test_a_shared_record_with_a_range_reaches_every_volume_and_keeps_its_word_sum_raw
    froissart = document(FROISSART).metadata
    assert_equal "between 1369 and 1400", froissart["date_composition"]
    assert_match(/\A221,079 \(27,251/, froissart["words_raw"])
    refute froissart.key?("words")
  end

  def test_the_dates_project_through_the_structured_metadata_lane
    assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["mcvf-ppchf"]
  end

  # --- the Valois letters' own dates ------------------------------------------

  def test_a_letter_s_date_marker_dates_its_opening_passage
    passages = document(VALOIS)
    opening = passages.first
    assert_equal({ "not_before" => 1573, "not_after" => 1573, "raw" => "1573, [fin mai]" },
                 opening.annotations.fetch("letter_date"))
    assert_equal "A LUDOVIC DE GONZAGUE, DUC DE NEVERS", opening.annotations.fetch("letter_addressee")
    refute opening.annotations.key?("letter_place"), "this letter's marker names no place"
    assert(passages.drop(1).none? { |p| p.annotations.key?("letter_date") }, "one date per letter, on its opening")
  end

  def test_letter_dates_read_their_years_and_place_from_upstream_s_markers
    date = ->(raw) { Nabu::Adapters::McvfPpchf.letter_date(raw) }
    # Values verbatim from 158x-valois-autograph-mcvf-p.psd's date_content markers.
    assert_equal [1574, 1574, "Lyon"], date.call("[1574,_fin_août-début_septembre,_Lyon]").values_at(0, 1, 2)
    assert_equal [1578, 1579, nil], date.call("[1578,_automne-1579]").values_at(0, 1, 2)
    assert_equal [1581, 1581, "Bordeaux"], date.call("1581,_[21_mars],_Bordeaux").values_at(0, 1, 2)
    assert_equal [1581, 1581, "Cadillac"], date.call("[1581,_fin_février,_Cadillac]_I").values_at(0, 1, 2)
    assert_equal [1578, 1578, "Le Port-Sainte-Marie"],
                 date.call("[1578,_fin_de_l'année,_Le_Port-Sainte-Marie]").values_at(0, 1, 2)
    assert_equal [1581, 1582, nil], date.call("[1581,_fin_de_l'année-début_1582]").values_at(0, 1, 2)
    assert_equal [nil, nil, "Nérac"], date.call("[l581,_24-26_novembre,_Nérac]").values_at(0, 1, 2),
                 "upstream's l581 is not read as a year: raw only, counted, never rowed"
  end

  def test_the_letter_dates_project_at_passage_grain
    spec = Nabu::Store::TimelineBuilder::PassageDates::REGISTRY.fetch("mcvf-ppchf")
    assert_equal({ axis_source: "mcvf-ppchf-letters", key: "letter_date", place_key: "letter_place",
                   shape: :bounds }, spec)
  end

  def test_a_psd_without_a_sources_record_falls_back_to_its_file_name
    Dir.mktmpdir do |work|
      dir = File.join(work, "data", "MCVF_2.0_2021", "parsed-files")
      FileUtils.mkdir_p(dir)
      FileUtils.cp(File.join(FIXTURES, "data", "MCVF_2.0_2021", "parsed-files", "1194-chievres-mcvf-p.psd"), dir)
      document = adapter.parse(adapter.discover(work).first)
      assert_equal "1194-chievres-mcvf-p", document.title
      assert_equal 1194, document.metadata.dig("date", "not_before")
      refute document.metadata.key?("edition")
    end
  end

  # --- the BFM alignment: no second copy ----------------------------------------------

  def test_bfm_edition_files_are_aligned_to_the_held_bfm_text_never_minted
    refute(adapter.discover(FIXTURES).any? { |r| r.id.include?("-bfm-") })
    assert_equal({ "data/PPCHF_1.0_2021/parsed-files/0842-strasbBfm-bfm-p.psd" => "urn:nabu:bfm:strasbBfm" },
                 Nabu::Adapters::McvfPpchf.bfm_alignments(FIXTURES))
  end

  # --- discovery census: the rejected grains ------------------------------------------

  def test_rejected_grains_skip_by_rule_with_their_reasons
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized
    notes = skips.notes.join("\n")
    assert_match(/0842-strasbBfm-bfm-p\.psd: .*held as urn:nabu:bfm:strasbBfm/, notes)
    assert_match(%r{PPCHF_1\.0_2021/parsed-files/127x-cassidorus-penn-p\.psd: .*MCVF_2\.0_2021}, notes)
    assert_match(%r{MCVF_1\.0_2009/.*gendron\.psd: .*superseded}, notes)
    assert_match(%r{MCVF_1\.0_2009/README_MCVF_1\.0_2009\.rst: .*superseded}, notes)
    assert_match(%r{doc/annotation-french/known-issues\.html: .*annotation manual}, notes)
    assert_equal 5, skips.skipped_by_rule, "bfm specimen + the duplicate copy + 2 MCVF 1.0 files + the manual page"
  end

  def test_strays_are_counted_never_dropped
    Dir.mktmpdir do |work|
      FileUtils.cp_r(File.join(FIXTURES, "data"), work)
      parsed = File.join(work, "data", "PPCHF_1.0_2021", "parsed-files")
      File.write(File.join(parsed, ".DS_Store"), "junk")
      File.write(File.join(parsed, "notes.psd"), "( (CODE <x>))")
      skips = adapter.discovery_skips(work)
      assert_equal 1, skips.unrecognized, "a .psd off the file-name convention is unrecognized, review"
      assert_match(/\.DS_Store: /, skips.notes.join("\n"))
      assert_equal ALL.size, adapter.discover(work).count
    end
  end

  # --- store: idempotent double-load ------------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "mcvf-ppchf", name: "MCVF + PPCHF",
                                        adapter_class: "Nabu::Adapters::McvfPpchf", license_class: "nc")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 8, first.added
    assert_equal 0, first.errored
    assert_equal 58, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 0, second.errored
    assert_equal 8, second.skipped, "a byte-identical reload skips every document"
    assert_equal 58, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry + fetch --------------------------------------------------------

  def test_registry_resolves_the_source_wired_and_manual
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["mcvf-ppchf"]
    refute_nil entry, "mcvf-ppchf must be registered in config/sources/"
    assert_equal Nabu::Adapters::McvfPpchf, entry.adapter_class
    assert_equal Nabu::Adapters::McvfPpchf.manifest, entry.manifest
    assert entry.wired, "wired since its verified first sync (2026-12-24)"
    assert_equal "manual", entry.sync_policy
  end

  def test_fetch_clones_the_sparse_cone_and_the_tree_is_discoverable
    Dir.mktmpdir("nabu-mcvf-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.mkdir_p(upstream)
      %w[data doc LICENSE.rst README.rst].each { |entry| FileUtils.cp_r(File.join(FIXTURES, entry), upstream) }
      Nabu::Shell.run("git", "init", "-q", upstream)
      git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
      git.call("add", ".")
      git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-m", "seed")

      mcvf = adapter
      mcvf.define_singleton_method(:repo_url) { upstream }
      workdir = File.join(root, "canonical")
      report = mcvf.fetch(workdir)
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert_equal ALL.size, mcvf.discover(workdir).count
      refute File.exist?(File.join(workdir, "data", "MCVF_1.0_2009")), "the superseded release stays outside the cone"
      refute File.exist?(File.join(workdir, "doc", "annotation-french")), "so does the manual"
      assert File.file?(File.join(workdir, "doc", "sources", "mcvf_sources_contents.html"))
    end
  end
end
