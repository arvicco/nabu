# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::Dfhg: the Digital Fragmenta Historicorum Graecorum —
# Müller's FHG as six git repositories (dfhg-project/volume_1 …
# volume_5_2), one EpiDoc file per historian; each fragment record a
# witness + quotation + Müller's Latin translation + commentary.
#
# Fixtures (whole real files, retrieved 2026-12-13; test/fixtures/dfhg/
# README.md): Acusilaus (vol. 1 — fragment 1 under three witnesses, a
# Latin quotation), Aristagoras of Miletus (vol. 2 — a witness-only
# record), Anaxis of Boeotia (vol. 2 — a name-only historian, skipped by
# rule) with its flat-XML twin (the rejected grain), Dionysius of
# Halicarnassus (vol. 2 — extant-text paragraphs outside the volume's
# span), C. Acilius Glabrio (vol. 3 — a dotted file name) and Grégoire
# Magistros (vol. 5 part 2 — Langlois' French, no Greek original).
class DfhgTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  KLASS = Nabu::Adapters::Dfhg
  FIXTURES = Nabu::TestSupport.fixtures("dfhg")

  ACUSILAUS = "urn:nabu:dfhg:fhg.1.acusilaus"
  ARISTAGORAS = "urn:nabu:dfhg:fhg.2.aristagoras_milesius"
  ANAXIS = "urn:nabu:dfhg:fhg.2.anaxis_boeotus"
  DIONYSIUS = "urn:nabu:dfhg:fhg.2.dionysius_halicarnassensis"
  GLABRIO = "urn:nabu:dfhg:fhg.3.c_acilius_glabrio"
  GREGOIRE = "urn:nabu:dfhg:fhg.5-2.gregoire_magistros_duc_de_la_mesopotamie"

  FETCH_REPOS = %w[volume_1 volume_5_2].freeze

  def conformance_adapter = KLASS.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "dfhg"

  def adapter = KLASS.new

  def ref_for(urn)
    adapter.discover(FIXTURES).find { |ref| ref.id == urn } || flunk("no ref #{urn}")
  end

  def parsed(urn) = adapter.parse(ref_for(urn))

  def passage(document, urn) = document.passages.find { |p| p.urn == urn } || flunk("no passage #{urn}")

  # -- manifest + roster ------------------------------------------------------

  def test_manifest_is_cc_by_sa_attribution
    manifest = KLASS.manifest
    assert_equal "attribution", manifest.license_class
    assert_match(/CC BY-SA 4\.0/, manifest.license)
    assert_equal "dfhg-epidoc", manifest.parser_family
  end

  def test_the_roster_is_the_six_volume_repositories
    assert_equal %w[volume_1 volume_2 volume_3 volume_4 volume_5_1 volume_5_2], KLASS::REPOS
    assert_equal "https://github.com/dfhg-project/volume_5_2", KLASS.upstream_repo_urls.last
  end

  # -- discovery: the EpiDoc grain only ---------------------------------------

  def test_discover_takes_one_epidoc_file_per_historian_across_the_volumes
    ids = adapter.discover(FIXTURES).map(&:id)
    assert_equal [ACUSILAUS, ANAXIS, ARISTAGORAS, DIONYSIUS, GLABRIO, GREGOIRE], ids
    refute(adapter.discover(FIXTURES).any? { |ref| ref.path.include?("/data/xml/") },
           "the flat XML export is the rejected grain")
  end

  def test_the_flat_xml_twin_is_counted_as_a_rule_skip
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_equal ["volume_2/data/xml/ANAXIS_BOEOTUS.xml: flat XML export (the rejected grain)"], skips.notes
  end

  def test_a_name_only_historian_is_skipped_by_rule_never_quarantined
    error = assert_raises(Nabu::DocumentSkipped) { adapter.parse(ref_for(ANAXIS)) }
    assert_equal KLASS::NAME_ONLY, error.reason
  end

  # -- identity ---------------------------------------------------------------

  def test_the_document_id_is_the_headers_lofts_author_urn
    document = parsed(GLABRIO)
    assert_equal "urn:cite:lofts:fhg.3.c_acilius_glabrio", document.metadata["lofts_urn"],
                 "C._ACILIUS_GLABRIO.xml: dots dropped, downcased"
    assert_equal "fhg.5-2.gregoire_magistros_duc_de_la_mesopotamie",
                 KLASS.author_id(ref_for(GREGOIRE).path), "volume_5_2 → 5-2"
  end

  def test_a_header_that_disagrees_with_its_path_quarantines
    Dir.mktmpdir do |dir|
      target = File.join(dir, "volume_1", "data", "epidoc_xml")
      FileUtils.mkdir_p(target)
      xml = File.read(File.join(FIXTURES, "volume_1", "data", "epidoc_xml", "ACUSILAUS.xml"))
      File.write(File.join(target, "ACUSILAUS.xml"),
                 xml.sub("cRef=\"urn:cite:lofts:fhg.1.acusilaus\"", "cRef=\"urn:cite:lofts:fhg.1.acusilas\""))
      error = assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
      assert_match(/fhg\.1\.acusilas/, error.message)
    end
  end

  # -- records: fragments, witnesses, the translation layer -------------------

  def test_one_fragment_under_three_witnesses_takes_witness_ordinals
    document = parsed(ACUSILAUS)
    base = "urn:nabu:dfhg:fhg.1.acusilaus.acusilai_fragmenta.genealogiae:1"
    first, second, third = [base, "#{base}:w2", "#{base}:w3"].map { |urn| passage(document, urn) }
    assert_equal "Plato Sympos. p. 178. B (quem locum Stobaeus excerpsit in Eclog. phys. 1, p. 22):",
                 first.annotations["witness"]
    assert_equal "Scholiastes Theocriti iin argumento Idyllii XIII:", second.annotations["witness"]
    assert_match(/\ADamascius περὶ αῤχῶν/, third.annotations["witness"])
    assert_equal(%w[1 1 1], [first, second, third].map { |p| p.annotations["fragment"] })
    assert_equal ["urn:lofts:fhg.1.acusilaus.acusilai_fragmenta.genealogiae:1"],
                 [first, second, third].map { |p| p.annotations["lofts_urn"] }.uniq
  end

  def test_a_greek_quotation_carries_muellers_latin_translation
    document = parsed(ACUSILAUS)
    fragment = passage(document, "urn:nabu:dfhg:fhg.1.acusilaus.acusilai_fragmenta.genealogiae:1:w2")
    assert_equal "grc", fragment.language
    assert_equal "Ἡσίοδος Χάους καὶ Γῆς (Ἔρωτα υἱὸν λέγει) ... Ἀκουσίλαος Νυκτὸς καὶ Αἰθέρος.", fragment.text
    assert_equal "Hesiodus Amorem Chai et Terrae, Acusilaus Noctis et Aetheris filium esse dicit.",
                 fragment.annotations["translation"]
    assert_equal({ "record" => "fragment", "section" => "ACUSILAI FRAGMENTA", "work" => "ΓΕΝΕΑΛΟΓΙΑΙ",
                   "page" => "100" },
                 fragment.annotations.slice("record", "section", "work", "page"))
  end

  def test_the_translation_rides_the_registered_translation_key
    layers = parsed(ACUSILAUS).passages.flat_map do |p|
      Nabu::TranslationKeys.layers(p.annotations, Nabu::TranslationKeys.specs_for("dfhg"))
    end
    assert_includes layers,
                    ["translation", "Hesiodus Amorem Chai et Terrae, Acusilaus Noctis et Aetheris filium esse dicit."]
  end

  def test_a_latin_witness_quotes_in_latin
    narcissus = parsed(ACUSILAUS).passages.find { |p| p.text.start_with?("Narcissus flos") }
    assert_equal "lat", narcissus.language
    refute narcissus.annotations.key?("translation"), "Müller translates only the Greek"
  end

  def test_a_witness_only_record_mints_its_witness_as_the_text
    record = parsed(ARISTAGORAS).passages.find { |p| p.annotations["fragment"] == "10" }
    assert_equal "Diogenes L. Prooem. §II de Aegyptiorum philosophia theologica.", record.text
    assert record.annotations["text_is_witness"]
    refute record.annotations.key?("witness"), "the witness is the text, not repeated"
    assert_equal "Vide fragm. 7 Hecataei Abderitae.", record.annotations["commentary"]
  end

  def test_extant_text_paragraphs_are_records_with_their_translation
    document = parsed(DIONYSIUS)
    first = document.passages.first
    assert_equal "urn:nabu:dfhg:fhg.2.dionysius_halicarnassensis.ex_historia_dionysii_halicarnassensis.e_libro_xii:i",
                 first.urn
    assert_equal({ "record" => "extant_text", "paragraph" => "I", "book" => "ΕΚ ΒΙΒΛ. ΙΒʹ" },
                 first.annotations.slice("record", "paragraph", "book"))
    assert_match(/\AὍτι λιμοῦ κατὰ τὴν Ῥώμην/, first.text)
    assert_match(/\AFame per urbem saeviente/, first.annotations["translation"])
    assert_equal 5, document.metadata["extant_text_records"]
  end

  def test_a_french_rendering_without_an_original_is_the_text_flagged
    document = parsed(GREGOIRE)
    assert_equal 1, document.passages.size
    record = document.passages.first
    assert_equal "fra", record.language
    assert_equal "fra", document.language
    assert_match(/\ALettre 46e adressée à Sarkis/, record.text)
    assert record.annotations["text_is_translation"]
    refute record.annotations.key?("translation")
  end

  def test_the_page_is_the_closing_page_break
    pages = parsed(GLABRIO).passages.map { |p| p.annotations["page"] }
    assert_equal %w[97 97 98 98 98 98 98], pages, "fr. 1–2 precede <pb n=\"97\"/>, fr. 3–7 precede <pb n=\"98\"/>"
  end

  # -- languages --------------------------------------------------------------

  def test_language_of_reads_script_then_french_marks
    assert_equal "grc", KLASS.language_of("Καίτοι Χάρων ὁ Λαμψακηνὸς (Plut.)")
    assert_equal "lat", KLASS.language_of("(In Serum regione est) sinus et gens hominum Attacorûm"),
                 "Müller's circumflexed Latin genitive is not French"
    assert_equal "lat", KLASS.language_of("Jam quum periplo (Carte de la mer Noire publiee au depot des cartes)"),
                 "two French function words in a quoted title stay Latin"
    assert_equal "fra", KLASS.language_of("Lettre adressée à Sarkis")
  end

  # -- metadata: dates, volume, counts ----------------------------------------

  def test_document_metadata_carries_the_volume_and_its_span
    metadata = parsed(ACUSILAUS).metadata
    assert_equal({ "author" => "ACUSILAUS", "volume" => "Volumen primum", "edition_year" => "1841",
                   "editor" => "Karl Müller", "fragment_records" => 39 },
                 metadata.slice("author", "volume", "edition_year", "editor", "fragment_records"))
    assert_equal({ "not_before" => -600, "not_after" => -101, "basis" => "volume", "class" => "composition" },
                 metadata["date"].except("raw"))
    assert_equal "Available under a Creative Commons Attribution-ShareAlike 4.0 International License",
                 metadata["license"]
  end

  def test_volume_two_whole_histories_and_volume_five_stay_undated
    refute parsed(DIONYSIUS).metadata.key?("date"), "Dionysius stands outside volume 2's span"
    assert_equal "1848", parsed(DIONYSIUS).metadata["edition_year"]
    refute parsed(GREGOIRE).metadata.key?("date"), "volume 5 states no span"
    assert_equal "1873", parsed(GREGOIRE).metadata["edition_year"]
  end

  def test_the_source_registers_in_the_dating_lanes
    dates = Nabu::Store::TimelineBuilder::MetadataDates
    assert_equal :structured, dates::SHAPES["dfhg"]
    assert_equal %w[edition_year], dates::EDITION_FALLBACK["dfhg"]
  end

  # -- idempotency ------------------------------------------------------------

  def test_loading_the_fixtures_twice_changes_nothing
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "dfhg", name: "DFHG", adapter_class: KLASS.name,
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(KLASS.new, workdir: FIXTURES)
    assert_equal [5, 1], [first.added, first.skipped_by_rule]
    passages = db[:passages].count
    assert_equal 63, passages
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(KLASS.new, workdir: FIXTURES)
    assert_equal [0, 5], [second.added, second.skipped]
    assert_equal passages, db[:passages].count
  ensure
    db&.disconnect
  end

  # -- fetch (local git only, no network) -------------------------------------

  def test_fetch_sparse_clones_every_volume_into_its_own_subdir
    Dir.mktmpdir("nabu-dfhg-fetch") do |root|
      upstreams = build_upstreams(root)
      work = File.join(root, "canonical")
      dfhg = pointing_at(upstreams)

      report = dfhg.fetch(work)

      expected = upstreams.values.to_h { |up| [up, git(up, "rev-parse", "HEAD")] }
      assert_equal expected, report.repos, "one ledger pin per repo, keyed by repo url"
      upstreams.each_key do |repo|
        assert File.file?(File.join(work, repo, "data", "epidoc_xml", "ACUSILAUS.xml"))
        assert File.file?(File.join(work, repo, "README.md")), "the licence provenance rides the cone"
        refute File.exist?(File.join(work, repo, "data", "xml")), "the flat export stays outside the cone"
        refute File.exist?(File.join(work, repo, "lofts_cite_urns.csv")), "the concordance stays outside"
      end
      assert_equal upstreams.size, dfhg.discover(work).count
      assert_equal report.repos, dfhg.fetch(work).repos, "second call: the pull path"
    end
  end

  def test_fetch_wraps_shell_failure_in_fetch_error
    Dir.mktmpdir do |root|
      dfhg = pointing_at(Hash.new(File.join(root, "does-not-exist")))
      assert_raises(Nabu::FetchError) { dfhg.fetch(File.join(root, "work")) }
    end
  end

  private

  def build_upstreams(root)
    source = File.read(File.join(FIXTURES, "volume_1", "data", "epidoc_xml", "ACUSILAUS.xml"))
    FETCH_REPOS.to_h do |repo|
      upstream = File.join(root, "upstream-#{repo}")
      FileUtils.mkdir_p(File.join(upstream, "data", "epidoc_xml"))
      FileUtils.mkdir_p(File.join(upstream, "data", "xml"))
      Nabu::Shell.run("git", "init", "-q", upstream)
      File.write(File.join(upstream, "data", "epidoc_xml", "ACUSILAUS.xml"), source)
      File.write(File.join(upstream, "data", "xml", "ACUSILAUS.xml"), "<DFHG/>")
      File.write(File.join(upstream, "lofts_cite_urns.csv"), "LOFTS urns,CITE urns\n")
      File.write(File.join(upstream, "README.md"), "readme")
      git(upstream, "add", ".")
      git(upstream, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
      [repo, upstream]
    end
  end

  def pointing_at(upstreams)
    dfhg = KLASS.new
    repos = upstreams.is_a?(Hash) && !upstreams.empty? ? upstreams.keys : FETCH_REPOS
    dfhg.define_singleton_method(:repos) { repos }
    dfhg.define_singleton_method(:repo_url_for) { |repo| upstreams[repo] }
    dfhg
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
