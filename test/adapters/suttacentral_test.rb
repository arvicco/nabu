# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# SuttaCentral adapter tests (P26-1; lzh scope P32-1): bilara-data, branch
# `published` — the whole Tipiṭaka in roman-script Pali (root/pli/ms, the
# Mahāsaṅgīti edition) plus the Patna Dhammapada (root/pra/pts) plus the
# Literary Chinese Āgamas (root/lzh/sct, the SuttaCentral Taisho edition,
# language `lzh`), with English translations as `-en` sibling documents
# keyed by THE SAME segment ids (the ORACC/Damaskini precedent). The
# fixtures pin: the frozen urn grain (document per file stem, passage per
# segment), the range-stem citation rule, the per-publication license gate
# (138/140 CC0 + 1 PD + 1 CC BY-SA 3.0 — the pdhp outlier →
# license_override "attribution", P10-4; the lzh publications scpub39/
# scpub20 are plain CC0), the translator-priority pick on double-covered
# stems, the sandbox/orphan/alternate skip census, and the root ↔ -en
# suffix-equality alignment. No network: fetch runs against a local fixture
# git repo whose branch is named `published`.
class SuttacentralTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("suttacentral")

  ROOT_URNS = %w[
    urn:nabu:suttacentral:dhp21-32
    urn:nabu:suttacentral:kp1
    urn:nabu:suttacentral:pdhp1-13
    urn:nabu:suttacentral:sa158
    urn:nabu:suttacentral:sa7
    urn:nabu:suttacentral:sn1.45
    urn:nabu:suttacentral:sn35.24
    urn:nabu:suttacentral:sn46.70
    urn:nabu:suttacentral:t1536.12
    urn:nabu:suttacentral:thi-ap2
  ].freeze

  # Roots the fixture tree carries WITHOUT an English file: the abhidhamma
  # root honestly stays sibling-less (patton translates only ma/sa/ea19
  # today); the sidecar-census roots were snapshotted without their
  # translations (only their sidecar shape matters).
  SIBLINGLESS = %w[
    urn:nabu:suttacentral:t1536.12 urn:nabu:suttacentral:sa7 urn:nabu:suttacentral:sn1.45
    urn:nabu:suttacentral:kp1 urn:nabu:suttacentral:thi-ap2
  ].freeze
  ALL_URNS = (ROOT_URNS + (ROOT_URNS - SIBLINGLESS).map { |u| "#{u}-en" }).sort.freeze

  def conformance_adapter
    Nabu::Adapters::Suttacentral.new(translations: true)
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "suttacentral"
  end

  # --- manifest ---------------------------------------------------------------

  def test_manifest_identifies_the_suttacentral_source
    manifest = Nabu::Adapters::Suttacentral.manifest
    assert_equal "suttacentral", manifest.id
    assert_match(/Public Domain/, manifest.license, "the root text's own grant, verbatim")
    assert_match(/CC0/, manifest.license, "the translations' blanket grant")
    assert_equal "open", manifest.license_class
    assert_equal "https://github.com/suttacentral/bilara-data", manifest.upstream_url
    assert_equal "bilara-json", manifest.parser_family
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_mints_one_ref_per_root_file_plus_en_siblings
    refs = conformance_adapter.discover(FIXTURES).to_a
    assert_equal ALL_URNS, refs.map(&:id), "sorted; -en siblings interleave after their roots"
    assert(refs.all? { |r| r.source_id == "suttacentral" })
  end

  def test_discover_without_translations_yields_roots_only
    refs = Nabu::Adapters::Suttacentral.new.discover(FIXTURES).to_a
    assert_equal ROOT_URNS, refs.map(&:id)
  end

  def test_discover_skips_the_upstream_sandbox_file
    refs = conformance_adapter.discover(FIXTURES).to_a
    assert_nil refs.find { |r| r.id.include?("xplayground") },
               "root/pli/ms/xplayground is upstream's own sandbox " \
               "(\"Do not commit this file…\"), never a document"
    skips = conformance_adapter.discovery_skips(FIXTURES)
    assert skips.clean?
    assert_equal 3, skips.skipped_by_rule,
                 "the sandbox file + the losing suddhaso alternate + the rootless lzh-iti83 " \
                 "variant file are censused rule skips"
  end

  def test_discover_reads_language_from_the_root_tree
    by_id = Nabu::Adapters::Suttacentral.new.discover(FIXTURES).to_h { |r| [r.id, r.metadata] }
    assert_equal "pli", by_id.fetch("urn:nabu:suttacentral:sn35.24")["language"]
    assert_equal "pra", by_id.fetch("urn:nabu:suttacentral:pdhp1-13")["language"],
                 "the Patna Dhammapada root is tagged pra by upstream — never relabeled pli"
    assert_equal "lzh", by_id.fetch("urn:nabu:suttacentral:sa158")["language"],
                 "the Chinese Āgamas (root/lzh/sct) are in scope since P32-1"
    assert_equal "lzh", by_id.fetch("urn:nabu:suttacentral:t1536.12")["language"]
  end

  def test_double_covered_stems_resolve_by_translator_priority
    ref = conformance_adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:suttacentral:dhp21-32-en" }
    assert_equal "sujato", ref.metadata["translator"],
                 "dhp21-32 has both sujato and suddhaso — the frozen TRANSLATOR_PRIORITY picks sujato"
    assert ref.path.include?("/sujato/")
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty conformance_adapter.discover(dir).to_a
    end
  end

  # --- the per-publication license gate (P10-4 override) ----------------------

  def test_the_pdhp_outlier_translation_carries_the_attribution_override
    document = parse_urn("urn:nabu:suttacentral:pdhp1-13-en")
    assert_equal "attribution", document.license_override,
                 "scpub69 is CC BY-SA 3.0 — the one non-open publication (censused 138 CC0 " \
                 "+ 1 PD + 1 BY-SA) — so its documents override the source's open class"
    assert_equal "scpub69", document.metadata["publication"]
  end

  def test_cc0_translations_and_roots_carry_no_override
    assert_nil parse_urn("urn:nabu:suttacentral:sn35.24-en").license_override,
               "scpub4 is CC0 — inherits the source class"
    assert_nil parse_urn("urn:nabu:suttacentral:sn35.24").license_override
    assert_nil parse_urn("urn:nabu:suttacentral:pdhp1-13").license_override,
               "the pra ROOT is an ancient text (the scpub64 doctrine); only the " \
               "translation carries the BY-SA grant"
  end

  def test_an_unmappable_publication_license_stops_discovery_loudly
    with_fixture_copy do |dir|
      rewrite_publication_license(dir, "scpub4", "Some Proprietary License v2")
      error = assert_raises(Nabu::FetchError) { conformance_adapter.discover(dir).to_a }
      assert_match(/Some Proprietary License v2/, error.message)
      assert_match(/scpub4/, error.message)
    end
  end

  def test_without_publication_metadata_en_siblings_ride_the_blanket_grant
    # The ORACC precedent verbatim: gate only where the metadata file exists —
    # the base class also runs discover against .attic, which holds only the
    # files upstream DROPPED (no _publication.json). Attic texts were gated
    # while they were live.
    with_fixture_copy do |dir|
      FileUtils.rm(File.join(dir, "_publication.json"))
      adapter = conformance_adapter
      refs = adapter.discover(dir).to_a
      assert_equal ALL_URNS, refs.map(&:id), "retention never breaks discovery"
      document = adapter.parse(refs.find { |r| r.id.end_with?("sn35.24-en") })
      assert_nil document.license_override
      assert_nil document.metadata["publication"]
    end
  end

  def test_a_translation_without_a_publication_rides_the_repo_cc0_blanket
    with_fixture_copy do |dir|
      publications = JSON.parse(File.read(File.join(dir, "_publication.json")))
      publications.delete("scpub4")
      File.write(File.join(dir, "_publication.json"), JSON.generate(publications))
      adapter = conformance_adapter
      document = adapter.parse(adapter.discover(dir).find { |r| r.id.end_with?("sn35.24-en") })
      assert_nil document.license_override,
                 "LICENSE.md's blanket CC0 covers translation trees without their own record"
      assert_nil document.metadata["publication"]
    end
  end

  # --- parse: roots -----------------------------------------------------------

  def test_parse_yields_the_sutta_with_upstream_citations
    document = parse_urn("urn:nabu:suttacentral:sn35.24")
    assert_equal "pli", document.language
    assert_equal 12, document.size, "13 segments minus the empty sn35.24:1.5 (skip by rule)"
    assert_equal "urn:nabu:suttacentral:sn35.24:1.1",
                 document.find { |p| p.text.start_with?("“Sabbappahānāya") }.urn
    assert_equal "Saṁyutta Nikāya 35.24 — 3. Sabbavagga — Pahānasutta", document.title
  end

  def test_root_documents_carry_basket_and_collection_facets
    document = parse_urn("urn:nabu:suttacentral:sn35.24")
    assert_equal({ "value" => "sutta", "raw" => "sutta" }, document.metadata.dig("facets", "basket"))
    assert_equal({ "value" => "sn", "raw" => "sn" }, document.metadata.dig("facets", "collection"))
    assert_equal "ms", document.metadata["edition"]

    pdhp = parse_urn("urn:nabu:suttacentral:pdhp1-13")
    assert_equal({ "value" => "pdhp", "raw" => "pdhp" }, pdhp.metadata.dig("facets", "collection"))
    assert_equal "pts", pdhp.metadata["edition"]
  end

  # --- the lzh shelf (P32-1 scope flip; root/lzh/sct) -------------------------

  def test_lzh_root_parses_at_segment_grain_with_upstream_citations
    document = parse_urn("urn:nabu:suttacentral:sa158")
    assert_equal "lzh", document.language
    assert_equal 10, document.size, "all 10 segments non-blank (2 empty segments corpus-wide in lzh)"
    assert_equal "雜阿含經 — (一五八)", document.title, "heading block 0.1–0.2, edge whitespace stripped"
    assert_equal "urn:nabu:suttacentral:sa158:1.1",
                 document.find { |p| p.text == "如是我聞。" }.urn,
                 "segment ids minus the redundant stem prefix — the same citation rule as the Pali shelf"
  end

  def test_lzh_roots_carry_sct_edition_and_basket_facets
    sa = parse_urn("urn:nabu:suttacentral:sa158")
    assert_equal "sct", sa.metadata["edition"]
    assert_equal({ "value" => "sutta", "raw" => "sutta" }, sa.metadata.dig("facets", "basket"))
    assert_equal({ "value" => "sa", "raw" => "sa" }, sa.metadata.dig("facets", "collection"))

    abhidhamma = parse_urn("urn:nabu:suttacentral:t1536.12")
    assert_equal({ "value" => "abhidhamma", "raw" => "abhidhamma" },
                 abhidhamma.metadata.dig("facets", "basket"))
    assert_equal({ "value" => "sg", "raw" => "sg" }, abhidhamma.metadata.dig("facets", "collection"))
  end

  def test_lzh_root_pairs_with_pattons_en_sibling_under_the_cc0_publication
    translation = parse_urn("urn:nabu:suttacentral:sa158-en")
    assert_equal "eng", translation.language
    assert_equal "translation", translation.metadata["kind"]
    assert_equal "patton", translation.metadata["translator"],
                 "patton's Āgama files stop being orphans the moment their lzh roots mint"
    assert_equal "scpub20", translation.metadata["publication"]
    assert_nil translation.license_override, "scpub20 is CC0 — inherits the source's open class"
    root_suffixes = parse_urn("urn:nabu:suttacentral:sa158").map { |p| p.urn[/[^:]+\z/] }
    assert_equal root_suffixes, translation.map { |p| p.urn[/[^:]+\z/] },
                 "sa158 aligns 1:1 — same 10 segment ids on both sides"
    assert_equal "Thus have I heard:", translation.find { |p| p.urn.end_with?(":1.1") }.text,
                 "edge whitespace stripped, as on the Pali shelf"
  end

  def test_an_lzh_root_without_an_english_file_stays_sibling_less
    refs = conformance_adapter.discover(FIXTURES).to_a
    assert(refs.any? { |r| r.id == "urn:nabu:suttacentral:t1536.12" })
    assert_nil refs.find { |r| r.id == "urn:nabu:suttacentral:t1536.12-en" },
               "no patton file for the abhidhamma root — an honest one-sided document"
  end

  # --- parse: -en siblings ----------------------------------------------------

  def test_en_sibling_shares_the_root_citation_suffixes
    original = parse_urn("urn:nabu:suttacentral:sn35.24")
    translation = parse_urn("urn:nabu:suttacentral:sn35.24-en")
    assert_equal "eng", translation.language
    assert_equal "translation", translation.metadata["kind"]
    original_suffixes = original.map { |p| p.urn.delete_prefix("#{original.urn}:") }
    translation_suffixes = translation.map { |p| p.urn.delete_prefix("#{translation.urn}:") }
    assert_equal %w[0.1 0.2 0.3 1.1 1.2 1.3 1.4 1.6 1.7 1.8 1.9],
                 original_suffixes & translation_suffixes,
                 "shared upstream segment ids align 1:1 — the Query::Parallel contract"
    # The honest asymmetry, both directions (upstream reality, pinned): the
    # translation expands the root's EMPTY 1.5 ellipsis segment, and leaves
    # the closing "Dutiyaṁ." (1.10) untranslated. Span grouping renders both
    # as one-sided rows, never a false pair.
    assert_includes translation_suffixes, "1.5"
    refute_includes original_suffixes, "1.5"
    assert_includes original_suffixes, "1.10"
    refute_includes translation_suffixes, "1.10"
    assert_equal "The ear … nose …", translation.find { |p| p.urn.end_with?(":1.5") }.text
    assert_equal "Linked Discourses 35.24 — 3. All — Giving Up", translation.title
    assert_equal "This is the principle for giving up the all.”",
                 translation.find { |p| p.urn.end_with?(":1.9") }.text
  end

  def test_range_stem_sibling_alignment_uses_full_segment_ids
    translation = parse_urn("urn:nabu:suttacentral:dhp21-32-en")
    passage = translation.find { |p| p.urn.end_with?("dhp21:1") }
    assert_equal "Heedfulness is the state free of death;", passage.text,
                 "sujato's rendering (the priority pick), cited by the per-verse segment id"
  end

  # --- the sidecar trees: variant / reference / comment -----------------------

  def test_a_segment_carrying_all_three_sidecars_joins_them_by_segment_id
    passage = parse_urn("urn:nabu:suttacentral:sn46.70").find { |p| p.urn.end_with?(":1.1") }
    assert_equal({
                   "variants" => "anabhiratisaññā → anabhiratasaññā (bj)",
                   "refs" => "ms14S5_687, msdiv251, vri27.160",
                   "vri" => ["vri27.160"],
                   "comments" => "Defined at <a href='https://suttacentral.net/an10.60/en/sujato#11.1'>" \
                                 "AN 10.60:11.1</a> as non-attachment."
                 }, passage.annotations,
                 "variant/, reference/ and comment/en/sujato/ all key sn46.70:1.1 — upstream strings, " \
                 "edge whitespace stripped as on the segment text, inline markup verbatim")
  end

  def test_sidecars_land_only_on_segments_that_carry_data
    document = parse_urn("urn:nabu:suttacentral:sn46.70")
    by_citation = document.to_h { |p| [p.urn.delete_prefix("#{document.urn}:"), p.annotations] }
    assert_equal({ "variants" => "Anabhiratisutta → sabbaloke anabhiratasuttāni (bj)" }, by_citation["0.3"],
                 "the heading segment carries a variant but no ref/comment — only that key")
    assert_equal({}, by_citation["0.1"])
    assert_equal({}, by_citation["1.2"])
  end

  def test_pts_and_vri_concordance_rides_refs
    passage = parse_urn("urn:nabu:suttacentral:sn35.24").find { |p| p.urn.end_with?(":1.1") }
    assert_equal "dr18.18, ms13S4_65, msdiv24, pts-vp-pli4.16, sya18.20, vri26.15", passage.annotations["refs"]
    assert_equal "Sabbappahānāya → sabbaṁ pahānāya (sya-all, km, mr)", passage.annotations["variants"]
  end

  # --- the PTS / VRI concordance (folded out of the reference string) ---------

  def test_a_segment_knows_its_pts_page_and_vri_reference
    passage = parse_urn("urn:nabu:suttacentral:sn35.24").find { |p| p.urn.end_with?(":1.1") }
    assert_equal ["PTS.S.4.16"], passage.annotations["pts"],
                 "pts-vp-pli4.16 in an SN file = SN iv 16, spelled as CBETA N's cref anchors"
    assert_equal ["vri26.15"], passage.annotations["vri"]
    assert_includes passage.annotations["refs"], "pts-vp-pli4.16", "the verbatim string stays beside the keys"
  end

  def test_sn_volume_one_meets_cbeta_on_the_first_edition
    passage = parse_urn("urn:nabu:suttacentral:sn1.45").find { |p| p.urn.end_with?(":1.1") }
    assert_equal %w[PTS.S.1.33 PTS-ed2.S.1.69], passage.annotations["pts"],
                 "SN I has two PTS editions; CBETA N follows Feer's 1884 ed1 (checked), ed2 stays explicit"
    refute passage.annotations.key?("vri"), "sn1.45 carries no VRI token"
  end

  def test_a_single_volume_book_cites_page_only
    passage = parse_urn("urn:nabu:suttacentral:kp1").find { |p| p.urn.end_with?(":2.1") }
    assert_equal ["PTS.Khp.1"], passage.annotations["pts"]
    assert_equal ["vri47.1"], passage.annotations["vri"]
    vri_only = parse_urn("urn:nabu:suttacentral:kp1").find { |p| p.urn.end_with?(":4.1") }
    assert_equal({ "refs" => "ms18Kh_4, vri47.2", "vri" => ["vri47.2"] }, vri_only.annotations)
  end

  def test_the_apadana_page_folds_its_volume
    passage = parse_urn("urn:nabu:suttacentral:thi-ap2").find { |p| p.urn.end_with?(":5.1") }
    assert_equal ["PTS.Ap.514"], passage.annotations["pts"], "Ap II continues Ap I's pagination"
  end

  def test_reference_strings_without_pts_or_vri_tokens_mint_neither_key
    passage = parse_urn("urn:nabu:suttacentral:dhp21-32").find { |p| p.urn.end_with?(":dhp24:1") }
    assert_equal ["refs"], passage.annotations.keys - ["variants"]
    sa = parse_urn("urn:nabu:suttacentral:sa158")
    assert(sa.none? { |p| p.annotations.key?("pts") || p.annotations.key?("vri") }, "Taishō lines only")
  end

  def test_a_blank_upstream_comment_mints_no_comments_key
    passage = parse_urn("urn:nabu:suttacentral:sn35.24").find { |p| p.urn.end_with?(":1.4") }
    assert_equal({}, passage.annotations,
                 "sujato's sn35.24 comment file keys 1.4 with an EMPTY string (821 such corpus-wide) " \
                 "— nothing to carry, so no key")
  end

  def test_range_stem_sidecars_join_on_the_full_per_verse_segment_id
    document = parse_urn("urn:nabu:suttacentral:dhp21-32")
    passage = document.find { |p| p.urn.end_with?(":dhp24:1") }
    assert_equal "satīmato → satimato (bj, sya-all, mr)", passage.annotations["variants"]
    assert_equal "vnp24, vns24, cck25.16, mc0.20, ms18Dh_26", passage.annotations["refs"]
    assert_equal(6, document.count { |p| p.annotations.key?("variants") })
    assert_equal(12, document.count { |p| p.annotations.key?("refs") })
  end

  def test_lzh_roots_join_their_taisho_references
    document = parse_urn("urn:nabu:suttacentral:sa158")
    assert_equal "t99.44b1, t99.44b2", document.find { |p| p.urn.end_with?(":2.2") }.annotations["refs"]
    assert_equal(6, document.count { |p| p.annotations.key?("refs") })
  end

  def test_sidecar_data_keyed_to_a_blank_root_segment_is_counted_never_guessed
    document = parse_urn("urn:nabu:suttacentral:sa7")
    assert_nil document.find { |p| p.urn.end_with?(":5.1") },
               "sa7:5.1 is an EMPTY root segment — skipped by rule, so no passage"
    assert_equal({ "refs" => 1 }, document.metadata["sidecar_unjoined"],
                 "its Taishō ref (t99.2.1c20) has no passage to land on: counted on the document, " \
                 "never re-homed onto a neighbour")
    assert_equal "t99.2.1c20", document.find { |p| p.urn.end_with?(":6.1") }.annotations["refs"],
                 "the neighbour keeps only its OWN upstream ref"
  end

  def test_fully_joined_sidecars_record_no_unjoined_census
    %w[sn46.70 sn35.24 dhp21-32 sa158].each do |stem|
      assert_nil parse_urn("urn:nabu:suttacentral:#{stem}").metadata["sidecar_unjoined"], stem
    end
  end

  def test_a_rootless_sidecar_file_mints_nothing
    refs = conformance_adapter.discover(FIXTURES).to_a
    assert_nil refs.find { |r| r.id.include?("lzh-iti83") },
               "variant/lzh/sct/…/lzh-iti83 has no root in the published tree — never a document"
  end

  def test_roots_without_sidecar_files_carry_no_sidecar_keys
    %w[pdhp1-13 t1536.12].each do |stem|
      document = parse_urn("urn:nabu:suttacentral:#{stem}")
      assert(document.all? { |p| p.annotations.empty? }, "#{stem} has no sidecar files in the fixture tree")
    end
  end

  def test_en_siblings_never_carry_sidecar_data
    %w[sn46.70-en sn35.24-en dhp21-32-en sa158-en].each do |stem|
      document = parse_urn("urn:nabu:suttacentral:#{stem}")
      assert(document.all? { |p| p.annotations.empty? }, "#{stem}: sidecars join roots only")
    end
  end

  def test_sidecar_join_is_idempotent
    first = parse_urn("urn:nabu:suttacentral:sn46.70").map(&:to_h)
    second = parse_urn("urn:nabu:suttacentral:sn46.70").map(&:to_h)
    assert_equal first, second
  end

  def test_a_tree_without_sidecar_dirs_parses_with_zero_annotation_diff
    with_fixture_copy do |dir|
      %w[variant reference comment].each { |tree| FileUtils.rm_rf(File.join(dir, tree)) }
      adapter = conformance_adapter
      adapter.discover(dir).each do |ref|
        document = adapter.parse(ref)
        assert(document.all? { |p| p.annotations.empty? }, "#{ref.id}: no sidecar tree, no keys")
        with_sidecars = parse_urn(ref.id)
        assert_equal with_sidecars.map(&:text), document.map(&:text), "#{ref.id}: text untouched"
        assert_equal with_sidecars.map(&:urn), document.map(&:urn)
        assert_equal with_sidecars.metadata.except("sidecar_unjoined"), document.metadata,
                     "#{ref.id}: sidecar paths never leak; only the sidecar census key differs"
      end
    end
  end

  def test_a_malformed_sidecar_quarantines_its_root
    with_fixture_copy do |dir|
      File.write(File.join(dir, "variant/pli/ms/sutta/sn/sn46/sn46.70_variant-pli-ms.json"), "[1, 2]")
      adapter = conformance_adapter
      ref = adapter.discover(dir).find { |r| r.id == "urn:nabu:suttacentral:sn46.70" }
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/sn46\.70_variant-pli-ms\.json/, error.message)
    end
  end

  # --- fetch (local fixture repo, branch `published`; no network) -------------

  def test_fetch_clones_the_published_branch_then_pulls
    graph = File.read(File.join(FIXTURES, "parallels", "parallels.json"))
    stub_request(:get, Nabu::Adapters::Suttacentral::PARALLELS_URL)
      .to_return(status: 200, body: graph)
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_git_repo(upstream)
      workdir = File.join(root, "work")
      adapter = suttacentral_pointing_at(upstream, graph_pin: Digest::SHA256.hexdigest(graph))

      report = adapter.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert_equal git(upstream, "rev-parse", "HEAD"), report.sha
      assert_equal "published", git(workdir, "rev-parse", "--abbrev-ref", "HEAD"),
                   "the sync is pinned to upstream's published branch, never master"
      assert_equal report.sha, adapter.fetch(workdir).sha
    end
  end

  def test_fetch_wraps_shell_failure_in_fetch_error
    Dir.mktmpdir do |root|
      adapter = suttacentral_pointing_at(File.join(root, "does-not-exist"))
      assert_raises(Nabu::FetchError) { adapter.fetch(File.join(root, "work")) }
    end
  end

  # --- the parallels graph rider (P32-6) --------------------------------------

  def test_declares_the_parallels_graph_reference_producer
    assert Nabu::Adapters::Suttacentral.reference_edges?,
           "the sc-data parallels graph mints kind=reference edges after each sync"
    producer = Nabu::Adapters::Suttacentral.reference_producer(catalog: nil, journal: nil)
    assert_instance_of Nabu::SuttacentralParallels, producer
  end

  def test_fetch_lands_the_sha_pinned_parallels_graph_beside_the_clone
    graph = File.read(File.join(FIXTURES, "parallels", "parallels.json"))
    stub = stub_request(:get, Nabu::Adapters::Suttacentral::PARALLELS_URL)
           .to_return(status: 200, body: graph)
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_git_repo(upstream)
      workdir = File.join(root, "work")
      adapter = suttacentral_pointing_at(upstream, graph_pin: Digest::SHA256.hexdigest(graph))

      report = adapter.fetch(workdir)
      assert_equal graph, File.read(File.join(workdir, "parallels", "parallels.json"))
      assert_match(/parallels graph/, report.notes)
      assert_match(/8b3bcaf6/, report.notes, "the sc-data commit pin is provenance, surfaced")
      assert_equal git(upstream, "rev-parse", "HEAD"), report.sha,
                   "the source pin stays the bilara-data HEAD — the graph rides notes only"
    end
    assert_requested(stub)
  end

  # The 2026-12-26 abort: the commit-pinned graph answered 503 once and the
  # whole source went unsynced; the same address answered 200 within the hour.
  def test_one_transient_503_on_the_parallels_graph_no_longer_aborts_the_fetch
    graph = File.read(File.join(FIXTURES, "parallels", "parallels.json"))
    stub = stub_request(:get, Nabu::Adapters::Suttacentral::PARALLELS_URL)
           .to_return({ status: 503 }, { status: 200, body: graph })
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_git_repo(upstream)
      workdir = File.join(root, "work")
      adapter = suttacentral_pointing_at(upstream, graph_pin: Digest::SHA256.hexdigest(graph))

      adapter.fetch(workdir)
      assert_equal graph, File.read(File.join(workdir, "parallels", "parallels.json"))
    end
    assert_requested(stub, times: 2)
  end

  def test_three_503s_on_the_parallels_graph_abort_with_the_fetch_error_naming_the_tries
    stub_request(:get, Nabu::Adapters::Suttacentral::PARALLELS_URL).to_return(status: 503)
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_git_repo(upstream)
      adapter = suttacentral_pointing_at(upstream, graph_pin: "0" * 64)
      error = assert_raises(Nabu::FetchError) { adapter.fetch(File.join(root, "work")) }
      assert_match(/parallels graph fetch failed/, error.message)
      assert_match(/HTTP 503/, error.message)
      assert_match(/3 tries/, error.message)
    end
  end

  def test_fetch_aborts_on_a_parallels_graph_pin_mismatch
    stub_request(:get, Nabu::Adapters::Suttacentral::PARALLELS_URL)
      .to_return(status: 200, body: "[]")
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_git_repo(upstream)
      adapter = suttacentral_pointing_at(upstream, graph_pin: "0" * 64)
      error = assert_raises(Nabu::FetchError) { adapter.fetch(File.join(root, "work")) }
      assert_match(/parallels graph/, error.message)
      assert_match(/pin/, error.message)
    end
  end

  # --- registry round-trip ----------------------------------------------------

  def test_registry_resolves_suttacentral_and_manifest_agrees
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["suttacentral"]
    refute_nil entry, "suttacentral must be registered in config/sources/"
    assert_equal Nabu::Adapters::Suttacentral, entry.adapter_class
    assert entry.wired, "live (owner sign-off 2026-07-18: synced, parallel siblings eyeballed, flipped)"
    assert_equal "auto", entry.sync_policy # promoted 2026-10-13: actively-edited upstream rides the sync --all sweep
    assert entry.translations, "-en siblings are the point — the ORACC precedent"
    assert_equal Nabu::Adapters::Suttacentral.manifest, entry.manifest
  end

  private

  def parse_urn(urn)
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == urn }
    refute_nil ref, "expected discover to yield #{urn}"
    adapter.parse(ref)
  end

  def with_fixture_copy(&)
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")).reject { |p| p.end_with?("README.md", "manifest.yml") },
                     dir)
      yield dir
    end
  end

  def rewrite_publication_license(dir, key, license_type)
    path = File.join(dir, "_publication.json")
    publications = JSON.parse(File.read(path))
    publications[key]["license"] = { "license_type" => license_type,
                                     "license_abbreviation" => false, "license_url" => "" }
    File.write(path, JSON.generate(publications))
  end

  def suttacentral_pointing_at(upstream, graph_pin: nil)
    adapter = graph_pin ? Nabu::Adapters::Suttacentral.new(graph_pin: graph_pin) : Nabu::Adapters::Suttacentral.new
    adapter.define_singleton_method(:repo_url) { upstream }
    adapter
  end

  # A local stand-in for bilara-data: the branch must be named `published`
  # (the adapter pins its clone/fetch to it).
  def make_git_repo(dir)
    FileUtils.mkdir_p(File.join(dir, "root/pli/ms/sutta"))
    git(dir, "init", "-q", "-b", "published")
    File.write(File.join(dir, "root/pli/ms/sutta/x1_root-pli-ms.json"),
               JSON.generate({ "x1:1.1" => "evaṁ me sutaṁ" }))
    git(dir, "add", ".")
    git(dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
