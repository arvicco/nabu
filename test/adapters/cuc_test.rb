# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # Nabu::Adapters::Cuc — the Copenhagen Ugaritic Corpus over the
  # text-fabric family at the tf/0.4.0 pin: document = tablet (KTU or RIH
  # number), passage = column + line, text = {sign}{after} with upstream's
  # word dividers, language at line grain (uga / xhu / akk / und), tokens
  # at word grain over the per-sign lanes. Fixtures are byte-verbatim
  # tf/0.4.0 slices of twelve tablets — see test/fixtures/cuc/README.md for
  # the trim recipe and why each tablet was chosen — plus the WHOLE
  # tablet.tf of both releases (test/fixtures/cuc/census/), the urn
  # stability census.
  class CucTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("cuc")
    CENSUS = File.join(FIXTURES, "census")

    def conformance_adapter
      Nabu::Adapters::Cuc.new
    end

    def conformance_workdir
      FIXTURES
    end

    def conformance_expected_source_id
      "cuc"
    end

    # -- registry / manifest --------------------------------------------------

    def test_registry_resolves_cuc
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["cuc"]
      refute_nil entry, "cuc must be registered in config/sources/"
      assert entry.wired, "a live source re-pinned in place stays wired"
      assert_equal "manual", entry.sync_policy
      assert_equal "cuc", entry.adapter_class.manifest.id
    end

    def test_manifest_is_nc_with_the_british_spelled_licence_header_verbatim
      manifest = Nabu::Adapters::Cuc.manifest
      assert_equal "nc", manifest.license_class, "CC BY-NC 4.0 in every .tf header → nc"
      assert_includes manifest.license,
                      "@licence=Creative Commons Attribution-NonCommercial 4.0 International License"
      assert_includes manifest.license, "http://creativecommons.org/licenses/by-nc/4.0/"
      assert_equal "text-fabric", manifest.parser_family
    end

    def test_the_pin_is_the_tf_040_directory
      assert_equal ["tf/0.4.0", "README.md"], Nabu::Adapters::Cuc::SPARSE_PATHS
      dataset = Nabu::Adapters::TextFabric::Dataset.new(File.join(FIXTURES, "tf", "0.4.0"))
      header = dataset.feature("otext").meta
      assert_equal "0.4.0", header["version"]
      assert_equal "{sign}{after}", header["fmt:text-orig-full"], "the divider now rides after the sign"
      assert_equal "tablet,column,line_label", header["sectionFeatures"]
    end

    # -- census (otype.tf rides the fixture WHOLE — the census of record) -----

    def test_the_whole_otype_census
      dataset = Nabu::Adapters::TextFabric::Dataset.new(File.join(FIXTURES, "tf", "0.4.0"))
      counts = dataset.type_ranges.keys.to_h { |type| [type, dataset.type_count(type)] }
      assert_equal({ "sign" => 177_132, "alias" => 3, "boundary" => 1_417, "column" => 534,
                     "line" => 9_554, "tablet" => 456, "word" => 33_012 }, counts,
                   "456 tablets = upstream README's '456 texts' (366 KTU + 90 RIH II)")
    end

    # -- urn scheme and its stability across the re-pin ------------------------

    def test_every_tablet_held_at_the_previous_pin_keeps_its_urn
      held = tablet_names("tablet-0.2.8.tf")
      current = tablet_names("tablet-0.4.0.tf")
      assert_equal 279, held.size
      assert_empty held - current, "no held tablet was renamed or dropped upstream"
      held.each do |name|
        number = name[/\AKTU (\d+\.\d+)\z/, 1]
        refute_nil number, "every held name is KTU-shaped"
        assert_equal "ktu-#{number}", Nabu::Adapters::Cuc.urn_tail(name),
                     "the tf/0.2.8 urn of #{name} is unchanged"
      end
    end

    def test_every_name_at_the_pin_mints_a_unique_urn
      names = tablet_names("tablet-0.4.0.tf")
      assert_equal 456, names.size
      tails = names.map { |name| Nabu::Adapters::Cuc.urn_tail(name) }
      refute_includes tails, nil, "every name is KTU- or RIH-shaped"
      assert_equal tails.size, tails.uniq.size
      assert_equal(15, names.count { |name| name.start_with?("RIH ") })
    end

    def test_rih_names_mint_the_dotted_shape_without_the_editions_brackets
      assert_equal "rih-83.20C", Nabu::Adapters::Cuc.urn_tail("RIH 83/20C")
      assert_equal "rih-84.14A", Nabu::Adapters::Cuc.urn_tail("RIH 84/14[A]")
      assert_equal "rih-84.30B", Nabu::Adapters::Cuc.urn_tail("RIH 84/[30B]")
      assert_equal "rih-86.03", Nabu::Adapters::Cuc.urn_tail("RIH 86/[03]")
      assert_equal "rih-2001.01", Nabu::Adapters::Cuc.urn_tail("RIH 2001/01")
      assert_nil Nabu::Adapters::Cuc.urn_tail("RS 24.244"), "any other shape is drift, never guessed"
    end

    # -- discover -------------------------------------------------------------

    def test_discover_yields_one_ref_per_tablet_with_text
      refs = conformance_adapter.discover(FIXTURES).to_a
      assert_equal %w[
        urn:nabu:cuc:ktu-1.111 urn:nabu:cuc:ktu-1.152 urn:nabu:cuc:ktu-1.21 urn:nabu:cuc:ktu-1.24
        urn:nabu:cuc:ktu-1.54 urn:nabu:cuc:ktu-1.73 urn:nabu:cuc:ktu-2.54 urn:nabu:cuc:ktu-3.12
        urn:nabu:cuc:ktu-9.452 urn:nabu:cuc:rih-83.20C urn:nabu:cuc:rih-84.14A
      ], refs.map(&:id)
      assert_equal "RIH 84/14[A]", refs.find { |r| r.id.end_with?("rih-84.14A") }.metadata["tablet"]
    end

    def test_a_tablet_without_lines_is_skipped_by_rule_and_counted
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 1, skips.skipped_by_rule, "KTU 1.150 is one synthetic slot and no line at this release"
      assert_equal 0, skips.unrecognized
      assert_includes skips.notes.join, "KTU 1.150"
    end

    def test_discover_yields_nothing_from_a_workdir_without_the_pinned_dataset
      Dir.mktmpdir do |dir|
        assert_empty conformance_adapter.discover(dir).to_a
        assert_equal 0, conformance_adapter.discovery_skips(dir).skipped_by_rule
      end
    end

    # -- text: {sign}{after} --------------------------------------------------

    def test_line_text_carries_upstreams_word_dividers
      passage = passage_at("urn:nabu:cuc:ktu-1.24", "urn:nabu:cuc:ktu-1.24:I.1")
      assert_equal "ašr . nkl w ib .", passage.text,
                   "text-orig-full = {sign}{after}; the divider is the after-material of a space slot"
    end

    def test_leading_gap_positions_and_breaks_render_as_shipped
      assert_equal "   w kbdt . t", passage_at("urn:nabu:cuc:ktu-1.73", "urn:nabu:cuc:ktu-1.73:I.12").text
      assert_equal "bn . x[…]", passage_at("urn:nabu:cuc:rih-83.20C", "urn:nabu:cuc:rih-83.20C:II.1").text
    end

    # -- the edition's restorations, marked (emen.tf) ---------------------------

    def test_restored_signs_are_shown_in_square_brackets
      assert_equal "šmm . aṯḫlm . in ṯ[l]nd", passage_at("urn:nabu:cuc:ktu-1.111", "urn:nabu:cuc:ktu-1.111:I.8").text
      assert_equal "ild . tṯbd . km[rbnd]", passage_at("urn:nabu:cuc:ktu-1.111", "urn:nabu:cuc:ktu-1.111:I.9").text
      assert_equal "rtm[…]", passage_at("urn:nabu:cuc:ktu-9.452", "urn:nabu:cuc:ktu-9.452:I.1").text
    end

    def test_a_restoration_bracket_never_encloses_bare_lacuna_spaces
      assert_equal "[um]       km . rʿy . ht . alk",
                   passage_at("urn:nabu:cuc:ktu-1.21", "urn:nabu:cuc:ktu-1.21:II.6").text
      assert_equal "   w kbdt . t", passage_at("urn:nabu:cuc:ktu-1.73", "urn:nabu:cuc:ktu-1.73:I.12").text,
                   "a run of restored blank positions is tablet layout, not a restored reading"
    end

    def test_signs_the_scribe_omitted_are_shown_in_angle_brackets
      assert_equal "ʿ . l kṯrt . ⟨l bnt⟩  hll [sn]nt",
                   passage_at("urn:nabu:cuc:ktu-1.24", "urn:nabu:cuc:ktu-1.24:I.15").text
    end

    # The index's own tokenizer reads the marked and the unmarked line to
    # the same words: no word the index found before is lost or split.
    def test_the_marks_leave_every_indexed_word_as_it_was
      passages = conformance_adapter.discover(FIXTURES).flat_map { |ref| conformance_adapter.parse(ref).passages }
      plain = passages.map do |passage|
        Nabu::Normalize.passage_form(passage.text.delete("[]⟨⟩"), language: passage.language, urn: passage.urn)
      end
      refute_equal plain, passages.map(&:text_normalized), "the fixture carries marked lines"
      tokens = Nabu::Store::Fts5Tokens.new
      assert_equal tokens.streams(plain), tokens.streams(passages.map(&:text_normalized))
    end

    def test_whitespace_only_lines_are_skipped_and_recorded
      assert_equal ["I.7", "I.8"], parse_urn("urn:nabu:cuc:ktu-2.54").metadata["empty_lines"]
      assert_equal ["I.5"], parse_urn("urn:nabu:cuc:ktu-1.54").metadata["empty_lines"]
      refute parse_urn("urn:nabu:cuc:ktu-1.24").metadata.key?("empty_lines")
    end

    # -- language: word grain upstream, line grain here -----------------------

    def test_a_hurrian_tablet_is_xhu_on_document_and_passages
      document = parse_urn("urn:nabu:cuc:ktu-1.54")
      assert_equal "xhu", document.language, "language.tf says Hurrian for every word of KTU 1.54"
      assert(document.all? { |passage| passage.language == "xhu" })
      assert_equal "Hurrian", document.metadata["tablet_language"]
      assert_equal ["xhu"], document.metadata["languages"]
    end

    def test_a_mixed_tablet_carries_each_lines_own_language
      document = parse_urn("urn:nabu:cuc:ktu-1.73")
      languages = document.passages.map(&:language)
      assert_equal (%w[akk] * 7) + (%w[uga] * 11), languages, "lines 1-7 Akkadian, 8-18 Ugaritic"
      assert_equal "uga", document.language, "the majority of the assigned words (29 uga, 20 akk)"
      assert_equal %w[akk uga], document.metadata["languages"]
      assert_equal "Akkadian and Ugaritic", document.metadata["tablet_language"]
    end

    def test_lines_with_no_assigned_language_in_a_two_language_tablet_are_undetermined
      document = parse_urn("urn:nabu:cuc:ktu-1.111")
      assert_equal (%w[und] * 13) + (%w[uga] * 11), document.passages.map(&:language),
                   "upstream leaves lines 1-13 unassigned: 'Hurrian and Ugaritic' never says which word"
      assert_equal "uga", document.language
      assert_equal ["uga"], document.metadata["languages"], "und is not a claim and stays out of the facet"
    end

    def test_an_ugaritic_tablet_stays_uga
      document = parse_urn("urn:nabu:cuc:ktu-1.24")
      assert_equal "uga", document.language
      assert(document.all? { |passage| passage.language == "uga" })
    end

    # -- citation --------------------------------------------------------------

    def test_passage_urns_cite_column_and_line_label
      assert_equal "urn:nabu:cuc:ktu-1.24:I.1", parse_urn("urn:nabu:cuc:ktu-1.24").passages.first.urn
      assert_equal "urn:nabu:cuc:rih-83.20C:II.1", parse_urn("urn:nabu:cuc:rih-83.20C").passages.first.urn
    end

    def test_a_fragment_column_strips_whitespace_in_the_urn_only
      passage = passage_at("urn:nabu:cuc:ktu-1.152", "urn:nabu:cuc:ktu-1.152:fragm.b.4")
      assert_equal "fragm. b", passage.annotations["column"]
      assert_equal 4, passage.annotations["line"]
      refute passage.annotations.key?("line_label"), "line_label equals the line number — not repeated"
    end

    # -- line features and boundaries -----------------------------------------

    def test_line_features_ride_annotations_verbatim
      passage = passage_at("urn:nabu:cuc:ktu-9.452", "urn:nabu:cuc:ktu-9.452:I.2")
      assert_equal "obv.", passage.annotations["surface"]
      assert_equal "True", passage.annotations["surface_cert"]
      assert_equal "Recto", passage.annotations["surface_source"], "the RIH II edition's own label"
      assert_equal "relative", passage.annotations["numbering"]
    end

    def test_boundaries_ride_the_line_they_follow_or_precede
      ruling = passage_at("urn:nabu:cuc:ktu-1.24", "urn:nabu:cuc:ktu-1.24:I.39")
      assert_equal [{ "kind" => "ruling", "source" => "---------------", "position" => "after" }],
                   ruling.annotations["boundaries"]
      opening = passage_at("urn:nabu:cuc:ktu-9.452", "urn:nabu:cuc:ktu-9.452:I.1")
      assert_equal [{ "kind" => "break", "source" => "………………", "position" => "before" }],
                   opening.annotations["boundaries"], "no preceding line: rides the line it precedes"
    end

    def test_boundaries_touching_no_line_ride_document_metadata
      loose = parse_urn("urn:nabu:cuc:ktu-1.21").metadata["boundaries"]
      refute_empty loose
      assert(loose.all? { |b| b == { "kind" => "break", "source" => "…" } })
    end

    # -- tokens ----------------------------------------------------------------

    def test_tokens_carry_word_features_and_the_per_sign_lanes
      token = passage_at("urn:nabu:cuc:ktu-1.24", "urn:nabu:cuc:ktu-1.24:I.1").annotations["tokens"].first
      assert_equal "ašr", token["form"]
      assert_equal "lexical", token["type"]
      assert_equal ".", token["trailer"]
      assert_equal "𐎟", token["utrailer"]
      signs = token["signs"]
      assert_equal([%w[a 𐎀], %w[š 𐎌], %w[r 𐎗], [" ", " "], [" ", " "]], signs.map { |s| [s["sign"], s["usign"]] })
      assert_equal(%w[False False True], signs.first(3).map { |s| s["cert"] })
      assert_equal({ "sign" => " ", "usign" => " ", "after" => ".", "uafter" => "𐎟", "type" => "sep" }, signs[3],
                   "the divider rides the slot it follows, in both scripts")
    end

    # -- tablet metadata and mined axes ---------------------------------------

    def test_ras_ibn_hani_texts_carry_their_citation_and_findspot
      rih = parse_urn("urn:nabu:cuc:rih-83.20C")
      assert_equal "RIH 83/20C", rih.title
      assert_equal "RIH 83/20C", rih.metadata["rih"]
      assert_equal "RIH II", rih.metadata["edition"]
      assert_equal "Ras Ibn Hani", rih.metadata["findspot"]
      refute rih.metadata.key?("ktu_category"), "a RIH-named tablet has no KTU division"

      ktu_named = parse_urn("urn:nabu:cuc:ktu-9.452")
      assert_equal "RIH 80/04", ktu_named.metadata["rih"], "a Ras Ibn Hani text named by its KTU number"
      assert_equal "Ras Ibn Hani", ktu_named.metadata["findspot"]
      assert_equal "KTU 9", ktu_named.metadata["ktu_category"]
    end

    def test_ktu_tablets_carry_their_catalogue_division_and_no_findspot
      metadata = parse_urn("urn:nabu:cuc:ktu-2.54").metadata
      assert_equal "KTU 2", metadata["ktu_category"]
      refute metadata.key?("findspot"), "KTU spans Ugarit, Ras Ibn Hani and other places — never guessed"
    end

    def test_a_superseded_ktu_number_rides_the_tablet_holding_its_text
      metadata = parse_urn("urn:nabu:cuc:ktu-3.12").metadata
      assert_equal [{ "alias" => "KTU 2.19", "target" => "KTU 3.12", "source" => "2.19 [= now KTU³ 3.12]" }],
                   metadata["catalogue_aliases"]
    end

    # -- idempotency ----------------------------------------------------------

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = cuc_source
      first = Nabu::Store::Loader.new(db: catalog, source: source)
                                 .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      assert_equal 11, first.added
      assert_equal 0, first.errored

      counts = [catalog[:documents].count, catalog[:passages].count]
      revisions = catalog[:documents].select_hash(:urn, :revision)
      Nabu::Store::Loader.new(db: catalog, source: source)
                         .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision),
                   "unchanged tablets must not fake content revisions"
    end

    private

    # The tablet names of a WHOLE tablet.tf census file, read through the
    # family's own .tf reader.
    def tablet_names(file)
      Nabu::Adapters::TextFabric::Feature.load(File.join(CENSUS, file)).each_pair.map { |_node, name| name }
    end

    def parse_urn(urn)
      adapter = conformance_adapter
      ref = adapter.discover(FIXTURES).find { |r| r.id == urn }
      refute_nil ref, "expected #{urn} in the discover set"
      adapter.parse(ref)
    end

    def passage_at(document_urn, passage_urn)
      passage = parse_urn(document_urn).find { |p| p.urn == passage_urn }
      refute_nil passage, "expected #{passage_urn} in #{document_urn}"
      passage
    end

    def cuc_source
      Nabu::Store::Source.create(
        slug: "cuc", name: "CUC (Copenhagen Ugaritic Corpus)",
        adapter_class: "Nabu::Adapters::Cuc", license_class: "nc"
      )
    end
  end
end
