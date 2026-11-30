# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Coptic Scriptorium adapter tests (P17-1): the corpora repo's TT layer at
# the pinned release tag. Includes the shared AdapterConformance suite
# against the checked-in fixtures (five documents across four corpora — see
# test/fixtures/coptic-scriptorium/README.md). No network: fetch runs
# against a local git repo carrying the pinned tag.
class CopticScriptoriumTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("coptic-scriptorium")

  DOCUMENT_URNS = %w[
    urn:nabu:coptic-scriptorium:ap.100.monbeg
    urn:nabu:coptic-scriptorium:ap.4.monbeg
    urn:nabu:coptic-scriptorium:besa.food.monbbb
    urn:nabu:coptic-scriptorium:besa.vigilance.monbba
    urn:nabu:coptic-scriptorium:helias.martyrdom.sobhy_ed:0-15
    urn:nabu:coptic-scriptorium:lives.aphou.paths_ed:0-61
    urn:nabu:coptic-scriptorium:nt.1cor.sahidica_ed
    urn:nabu:coptic-scriptorium:nt.acts.bohairic
    urn:nabu:coptic-scriptorium:nt.mark.sahidica
    urn:nabu:coptic-scriptorium:nt.phlm.sahidica
    urn:nabu:coptic-scriptorium:ot.gen.coptot
    urn:nabu:coptic-scriptorium:ot.hab.bohairic_ed
    urn:nabu:coptic-scriptorium:ot.jonah.coptot_ed
    urn:nabu:coptic-scriptorium:papyri_info.tm82127.cpr_2_237
    urn:nabu:coptic-scriptorium:pistissophia.1.petermann:1-13
    urn:nabu:coptic-scriptorium:shenoute.abraham.monbya:21-27
    urn:nabu:coptic-scriptorium:shenoute.considering.amelineau:1-2
    urn:nabu:coptic-scriptorium:shenoute.those.monbgl:111
    urn:nabu:coptic-scriptorium:theodosiusalex.michael.budge_al_ed:9-30
    urn:nabu:coptic-scriptorium:urn:cts:copticMag:kyprianos.ocrum_st_18.kypt344
    urn:nabu:coptic-scriptorium:urn:cts:copticMag:kyprianos.tm98063.kypt340
  ].freeze

  def conformance_adapter
    Nabu::Adapters::CopticScriptorium.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "coptic-scriptorium"
  end

  # The documented search-form derivation (conventions §9): the upstream
  # norm layer at word grain, recomputable from the stored row.
  def conformance_search_source(passage)
    Nabu::Adapters::CopticTtParser.search_source(passage.text, passage.annotations)
  end

  # --- manifest -------------------------------------------------------------

  def test_manifest_identifies_the_source_with_the_nc_posture
    manifest = Nabu::Adapters::CopticScriptorium.manifest
    assert_equal "coptic-scriptorium", manifest.id
    assert_equal "v6.3.1", Nabu::Adapters::CopticScriptorium::RELEASE_TAG, "the Summer 2026 bug-fix release pin"
    assert_includes manifest.name, "v6.3.1"
    assert_equal "nc", manifest.license_class
    assert_equal "https://github.com/CopticScriptorium/corpora", manifest.upstream_url
    assert_equal "coptic-tt", manifest.parser_family
    assert_includes manifest.license, "academic use only"
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_mints_one_ref_per_document_with_chapter_files_merged_to_books
    refs = conformance_adapter.discover(FIXTURES).to_a
    assert_equal DOCUMENT_URNS, refs.map(&:id)
    assert(refs.all? { |r| r.metadata["language"] == "cop" })
  end

  def test_discover_reads_per_document_license_overrides_the_p10_4_mechanism
    overrides = conformance_adapter.discover(FIXTURES).to_h { |r| [r.id, r.metadata["license_override"]] }
    assert_equal "attribution", overrides.fetch("urn:nabu:coptic-scriptorium:besa.food.monbbb")
    assert_equal "attribution", overrides.fetch("urn:nabu:coptic-scriptorium:ap.4.monbeg")
    assert_equal "attribution", overrides.fetch("urn:nabu:coptic-scriptorium:papyri_info.tm82127.cpr_2_237")
    # the dual-origin winner (P17-10): public domain text + CC-BY 4.0 annotations
    assert_equal "attribution", overrides.fetch("urn:nabu:coptic-scriptorium:ot.hab.bohairic_ed")
    # the Wells NT stays at the source's own nc class — no override
    assert_nil overrides.fetch("urn:nabu:coptic-scriptorium:nt.mark.sahidica")
    assert_nil overrides.fetch("urn:nabu:coptic-scriptorium:nt.phlm.sahidica")
    assert_nil overrides.fetch("urn:nabu:coptic-scriptorium:nt.1cor.sahidica_ed")
    # P18-1 additions: CC-BY-SA (sahidic OT) and CC-BY (helias OCR corpus)
    assert_equal "attribution", overrides.fetch("urn:nabu:coptic-scriptorium:ot.gen.coptot")
    assert_equal "attribution", overrides.fetch("urn:nabu:coptic-scriptorium:helias.martyrdom.sobhy_ed:0-15")
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty conformance_adapter.discover(dir).to_a
    end
  end

  def test_discover_excludes_the_upstream_duplicate_treebank_collections_by_rule
    Dir.mktmpdir do |dir|
      # real bytes, placed under an excluded collection dir AND a live one
      %w[coptic-treebank/coptic.treebank_TT doc-papyri/doc.papyri_TT].each do |sub|
        FileUtils.mkdir_p(File.join(dir, sub))
        FileUtils.cp(File.join(FIXTURES, "doc-papyri", "doc.papyri_TT", "cpr.2.237.tt"),
                     File.join(dir, sub, "cpr.2.237.tt"))
      end
      adapter = conformance_adapter
      assert_equal ["urn:nabu:coptic-scriptorium:papyri_info.tm82127.cpr_2_237"],
                   adapter.discover(dir).map(&:id)
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.skipped_by_rule
      assert_predicate skips, :clean?
    end
  end

  def test_discovery_skips_are_clean_over_the_fixture_set
    skips = conformance_adapter.discovery_skips(FIXTURES)
    # the one rule-skip is Habakkuk's shadowed bohairic.ot zip member (P17-10)
    assert_equal 1, skips.skipped_by_rule
    assert_predicate skips, :clean?
  end

  # --- P17-10: the dual-origin defect (owner crash: unzip exit 9) ------------
  #
  # ot.hab.bohairic_ed is the ONE work urn upstream mints from two origins:
  # the standalone bohairic-habakkuk corpus (v6.2.0, gold) AND the
  # bohairic.ot_TT.zip members (v6.0.0, automatic). Everywhere else the
  # standalone editions carry distinct `_ed` urns (nt.mark.sahidica_ed vs
  # nt.mark.sahidica). The census (the early backlog's P17-10) found the two
  # origins byte-DIFFERENT — different releases of the same edition — so the
  # standalone corpus wins by precedence and the zip members are skipped by
  # rule, never doubled into one document.

  def test_discover_applies_standalone_over_zip_precedence_for_a_dual_origin_urn
    ref = conformance_adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:ot.hab.bohairic_ed" }
    refute_nil ref
    chunks = ref.metadata.fetch("chunks")
    assert(chunks.all? { |c| c["path"] }, "the standalone (loose) edition must win over the bible-zip member")
    assert(chunks.none? { |c| c["zip"] }, "shadowed zip members must never enter the document group")
  end

  def test_parse_of_the_dual_origin_document_uses_the_standalone_gold_edition
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:ot.hab.bohairic_ed" }
    document = adapter.parse(ref)
    # the census pin: the two origins are NOT byte-identical — the loose
    # corpus is the v6.2.0 gold re-release, the zip member the v6.0.0
    # automatic snapshot. Precedence must surface the gold edition.
    assert_equal "6.2.0", document.metadata["version_n"]
    assert_equal "gold", document.metadata["tagging"]
    assert_equal 2, document.size # trimmed fixture: Habakkuk 1:1-2, once each
    assert_equal "urn:nabu:coptic-scriptorium:ot.hab.bohairic_ed:01.1", document.first.urn
  end

  def test_parse_reads_each_chunk_from_its_own_origin_even_in_a_mixed_group
    # The mechanical guarantee behind the crash fix: even if precedence ever
    # regressed and a group mixed origins, every chunk must be read from its
    # OWN origin (chunk["zip"]/chunk["path"]) — never from document_ref.path,
    # which points at the first chunk's file (unzip exit 9 on a loose .tt).
    loose = File.join(FIXTURES, "bohairic-habakkuk", "bohairic.habakkuk_TT", "bohairic.Habakkuk_01.tt")
    zip = File.join(FIXTURES, "bohairic.ot", "bohairic.ot_TT.zip")
    ref = Nabu::DocumentRef.new(
      source_id: "coptic-scriptorium", id: "urn:nabu:coptic-scriptorium:ot.hab.bohairic_ed",
      path: loose,
      metadata: { "language" => "cop", "title" => "Bohairic Habakkuk",
                  "chunks" => [{ "path" => loose }, { "zip" => zip, "member" => "35_Habacuc_01.tt" }] }
    )
    document = conformance_adapter.parse(ref)
    # both origins parsed (2 verses each), duplicate citations b2-suffixed —
    # and structurally NO unzip against the loose .tt file
    assert_equal 4, document.size
    assert_equal "urn:nabu:coptic-scriptorium:ot.hab.bohairic_ed:01.1:b2", document.passages[2].urn
  end

  def test_parse_quarantines_an_unreadable_zip_member_instead_of_aborting_the_sync
    loose = File.join(FIXTURES, "bohairic-habakkuk", "bohairic.habakkuk_TT", "bohairic.Habakkuk_01.tt")
    ref = Nabu::DocumentRef.new(
      source_id: "coptic-scriptorium", id: "urn:nabu:coptic-scriptorium:ot.hab.bohairic_ed",
      path: loose,
      metadata: { "language" => "cop", "title" => "Bohairic Habakkuk",
                  "chunks" => [{ "zip" => loose, "member" => "35_Habacuc_01.tt" }] } # a .tt is not a zipfile
    )
    error = assert_raises(Nabu::ParseError) { conformance_adapter.parse(ref) }
    assert_match(/unreadable zip member/, error.message)
  end

  def test_discover_raises_fetch_error_for_an_unreadable_zip_archive
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "bohairic.ot"))
      File.write(File.join(dir, "bohairic.ot", "bohairic.ot_TT.zip"), "not a zipfile\n")
      error = assert_raises(Nabu::FetchError) { conformance_adapter.discover(dir).to_a }
      assert_match(/unreadable zip archive/, error.message)
    end
  end

  # --- the license rule table (survey §3) --------------------------------------

  def test_license_classification_follows_the_censused_terms
    classify = Nabu::Adapters::CopticScriptorium.method(:license_class_of)
    assert_equal "attribution", classify.call("<a href='https://creativecommons.org/licenses/by/4.0/'>CC-BY 4.0</a>")
    assert_equal "attribution", classify.call("CC-BY-SA")
    assert_equal "attribution", classify.call("Text is in public domain. Annotations are CC-BY 4.0")
    assert_equal "nc", classify.call("(c)2000-2006 by J Warren Wells, for academic use only.")
    assert_equal "nc", classify.call("CC BY-NC-SA 4.0")
    assert_equal "nc", classify.call("all rights reserved") # unknown terms → most restrictive, never skipped
    assert_nil classify.call(nil) # the 3-doc license-less skip rule (book.bartholomew)
    assert_nil classify.call("  ")
  end

  # --- parse ------------------------------------------------------------------

  def test_parse_merges_zip_chapter_files_into_a_book_document
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:nt.mark.sahidica" }
    document = adapter.parse(ref)
    assert_equal "cop", document.language
    # two chapter members since P18-1: Mark_01 vv1-12 + Mark_07 vv1-16
    assert_equal 28, document.size
    assert_equal "urn:nabu:coptic-scriptorium:nt.mark.sahidica:1.1", document.first.urn
    assert_equal "urn:nabu:coptic-scriptorium:nt.mark.sahidica:7.16", document.passages.last.urn
    assert document.first.text.start_with?("ⲧⲁⲣⲭⲏ ⲙⲡⲉⲩⲁⲅⲅⲉⲗⲓⲟⲛ")
  end

  # --- P18-1: the meta-line whitespace variant + the copticMag urn --------------

  def test_parse_a_space_equals_header_document_end_to_end
    # helias_martyrdom_part1: `msItem_title ="…"` made the file unrecognized
    # ("no usable TT meta header") until the P18-1 regex widening. Part files
    # carry their own range-suffixed cts urns (the shenoute precedent) — one
    # document per part, no merge.
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:helias.martyrdom.sobhy_ed:0-15" }
    refute_nil ref, "the space-equals header file must be recognized at discover"
    document = adapter.parse(ref)
    assert_equal 8, document.size
    assert_equal "Martyrdom of Helias", document.metadata["msItem_title"]
  end

  def test_parse_an_ordinal_mode_space_equals_document
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find do |r|
      r.id == "urn:nabu:coptic-scriptorium:theodosiusalex.michael.budge_al_ed:9-30"
    end
    document = adapter.parse(ref)
    assert_equal 5, document.size
    assert_equal "translation-ordinal", document.first.annotations["addressing"]
  end

  def test_coptic_mag_documents_keep_the_full_cts_urn_as_their_tail
    # The copticMag namespace is deliberately NOT stripped: the live catalog
    # already minted urn:nabu:coptic-scriptorium:urn:cts:copticMag:kyprianos.
    # tm99995.kyp_t_53 at the first sync — urns are FROZEN once used, so the
    # whole magical-papyri corpus keeps the full CTS urn as its tail rather
    # than moving one loaded document's identity.
    adapter = conformance_adapter
    urn = "urn:nabu:coptic-scriptorium:urn:cts:copticMag:kyprianos.ocrum_st_18.kypt344"
    ref = adapter.discover(FIXTURES).find { |r| r.id == urn }
    refute_nil ref
    document = adapter.parse(ref)
    assert_equal 7, document.size
    assert_equal "#{urn}:1.7", document.passages.last.urn
  end

  def test_parse_handles_the_single_chapter_book_edge_case
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:nt.phlm.sahidica" }
    document = adapter.parse(ref)
    assert_equal 25, document.size
    assert_equal "urn:nabu:coptic-scriptorium:nt.phlm.sahidica:1.25", document.passages.last.urn
  end

  def test_parse_carries_document_metadata_including_the_rosters
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:nt.mark.sahidica" }
    document = adapter.parse(ref)
    assert_includes document.metadata["people"], "John the Baptist"
    assert_equal "Sahidic Coptic", document.metadata["dialect"]
    assert_equal "urn:nabu:coptic-scriptorium:nt.mark.sahidica", document.urn
  end

  # The mining law's places half: the header's "places" roster is the
  # entity annotation of places the TEXT names (Jonah's Jaffa/Nineveh/
  # Tarshish), never the manuscript's origin — so it rides the
  # place_mentioned facet (the diccas precedent), one value per name,
  # and upstream's "none" claims nothing. The origin stays origPlace/
  # placeName's (the timeline lane and the place facet).
  def test_mentioned_places_ride_the_place_mentioned_facet_never_the_origin
    adapter = conformance_adapter
    jonah = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:ot.jonah.coptot_ed" }
    meta = adapter.parse(jonah).metadata
    assert_equal({ "values" => %w[Jaffa Nineveh Tarshish] }, meta.dig("facets", "place_mentioned"))
    assert_equal "Jaffa; Nineveh; Tarshish", meta["places"], "the roster itself stays verbatim"
    none = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:ap.100.monbeg" }
    refute adapter.parse(none).metadata["facets"].key?("place_mentioned"),
           "places='none' is upstream's absence — no mention invented"
  end

  # P104-1 (the aggressive-mining law, owner-ruled 2026-09-26): the header's Trismegistos number rode
  # metadata unminted — now a "tm:<n>" related edge per the P25-1 scheme
  # rule, joining the papyri/elephantine TM key space; upstream's
  # "none" (and any non-numeric value) claims nothing.
  def test_trismegistos_numbers_mint_tm_related_edges
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:besa.food.monbbb" }
    assert_equal ["tm:108395"], adapter.parse(ref).metadata["related"]
    unnumbered = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:ap.100.monbeg" }
    refute adapter.parse(unnumbered).metadata.key?("related"),
           "Trismegistos='none' is upstream's absence — no edge invented"
    prefixed = adapter.discover(FIXTURES)
                      .find { |r| r.id == "urn:nabu:coptic-scriptorium:helias.martyrdom.sobhy_ed:0-15" }
    assert_equal ["tm:114340"], adapter.parse(prefixed).metadata["related"],
                 "the TM-prefixed header shape mints too"
  end

  # The four censused header shapes (482 headers, 2026-09-26), as a pure
  # extraction check — the HTML-anchor shape has no fixture document, so
  # the real censused string pins it here.
  def test_tm_number_extraction_shapes
    extract = Nabu::Adapters::CopticScriptorium.method(:tm_number)
    assert_equal "108394", extract.call("108394")
    assert_equal "107926", extract.call("<a href='www.trismegistos.org/text/107926'>107926</a>")
    assert_equal "114340", extract.call("TM114340")
    assert_nil extract.call("none")
    assert_nil extract.call(nil)
  end

  def test_reference_producer_records_under_the_source_name
    assert_predicate Nabu::Adapters::CopticScriptorium, :reference_edges?
    producer = Nabu::Adapters::CopticScriptorium.reference_producer(catalog: nil, journal: nil)
    assert_equal "coptic-scriptorium", producer.producer
  end

  # --- the CoNLL-U FEATS join ---------------------------------------------------
  #
  # Each TT chunk's CoNLL-U twin (same basename under the corpus's
  # *_CONLLU dir, or a *_CONLLU.zip member — sahidic.ot) lends its UD FEATS
  # to the aligned tokens; the per-document tally says which chunks joined.

  def test_a_loose_conllu_twin_joins_ud_feats_onto_the_tokens
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:besa.food.monbbb" }
    twins = ref.metadata.fetch("chunks").map { |c| c["conllu"] }
    assert_equal [File.join(FIXTURES, "besa-letters", "besa.letters_CONLLU", "on_lack_of_food.conllu")], twins
    document = adapter.parse(ref)
    u2 = document.first.annotations["tokens"].find { |t| t["id"] == "u2" }
    assert_equal "Definite=Def|Number=Plur|Person=2|PronType=Prs", u2["feats"]
    assert_equal({ "joined" => 1 }, document.metadata["conllu_feats"])
  end

  def test_a_zipped_conllu_twin_joins_too
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:ot.gen.coptot" }
    document = adapter.parse(ref)
    article = document.first.annotations["tokens"].find { |t| t["id"] == "u2" }
    assert_equal "Definite=Def|Gender=Fem|Number=Sing|PronType=Art", article["feats"]
    assert_equal({ "joined" => 1 }, document.metadata["conllu_feats"])
  end

  def test_a_chunk_without_a_twin_is_counted_absent
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:nt.mark.sahidica" }
    document = adapter.parse(ref)
    assert_equal({ "absent" => 2 }, document.metadata["conllu_feats"])
    assert(document.passages.flat_map { |p| p.annotations["tokens"] }.none? { |t| t.key?("feats") })
  end

  def test_parse_besa_keeps_diplomatic_text_and_mints_norm_derived_search_form
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:besa.food.monbbb" }
    document = adapter.parse(ref)
    assert_equal 2, document.size
    passage = document.first
    assert_equal "urn:nabu:coptic-scriptorium:besa.food.monbbb:1.1", passage.urn
    assert passage.text.start_with?("ⲉⲧⲉⲧ︤ⲛ︥ϣ︤ⲡ︥ϩⲓⲥⲉ") # strokes kept — the witness's spelling
    # queries hit the regularized layer: the norm-derived search form is
    # stroke-free and word-grain (folded through the ONE boundary)
    assert passage.text_normalized.start_with?("ⲉ ⲧⲉⲧⲛ ϣⲡϩⲓⲥⲉ")
    assert_equal "On Lack of Food", document.title
  end

  def test_parse_cpr_flags_ordinal_addressing_and_keeps_the_papyri_crossref
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:coptic-scriptorium:papyri_info.tm82127.cpr_2_237" }
    document = adapter.parse(ref)
    assert_equal 9, document.size
    assert_equal "translation-ordinal", document.first.annotations["addressing"]
    assert_equal "http://papyri.info/ddbdp/cpr;2;237", document.metadata["source"]
  end

  def test_gold_lemmas_reach_the_index_key_and_automatic_ones_do_not
    adapter = conformance_adapter
    by_id = adapter.discover(FIXTURES).to_h { |r| [r.id, r] }
    gold = adapter.parse(by_id.fetch("urn:nabu:coptic-scriptorium:besa.food.monbbb"))
    assert(gold.first.annotations["tokens"].any? { |t| t["lemma"] })
    automatic = adapter.parse(by_id.fetch("urn:nabu:coptic-scriptorium:nt.phlm.sahidica"))
    assert(automatic.first.annotations["tokens"].none? { |t| t["lemma"] })
    assert(automatic.first.annotations["tokens"].any? { |t| t["lemma_auto"] })
  end

  # --- fetch (local git only, no network) ---------------------------------------

  def test_fetch_clones_at_the_pinned_release_tag
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_tagged_repo(upstream)
      workdir = File.join(root, "canonical")
      adapter = conformance_adapter
      adapter.define_singleton_method(:repo_url) { upstream }
      report = adapter.fetch(workdir)
      assert File.file?(File.join(workdir, "README.md"))
      tagged = Nabu::Shell.run("git", "-C", upstream, "rev-parse",
                               "#{Nabu::Adapters::CopticScriptorium::RELEASE_TAG}^{commit}").strip
      assert_equal tagged, report.sha, "fetch must land on the pinned tag, not the moving default branch"
    end
  end

  private

  # A local upstream: commit 1 tagged with the pinned release tag, commit 2
  # ahead of it on the default branch (master moves between releases —
  # the pin must not follow it).
  def make_tagged_repo(dir)
    FileUtils.mkdir_p(dir)
    run = ->(*argv) { Nabu::Shell.run("git", "-C", dir, *argv) }
    Nabu::Shell.run("git", "init", "--quiet", dir)
    run.call("config", "user.email", "test@example.invalid")
    run.call("config", "user.name", "Test")
    File.write(File.join(dir, "README.md"), "corpora\n")
    run.call("add", ".")
    run.call("commit", "--quiet", "-m", "release")
    run.call("tag", Nabu::Adapters::CopticScriptorium::RELEASE_TAG)
    File.write(File.join(dir, "README.md"), "corpora, moved on\n")
    run.call("add", ".")
    run.call("commit", "--quiet", "-m", "post-release drift")
  end
end
