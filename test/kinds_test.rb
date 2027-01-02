# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Kinds (P99-1 — owner-ruled 2026-09-13): the kind-axis config seam. Two files —
# config/kind_classes.yml (the RULED 26-head class list + crosswalks)
# and config/kind_map.yml (per-source folds: exact map, prefix_map,
# range_map, source_kind) — loaded with validation, plus the §4b
# normalization pipeline (strip trailing markers, split composites,
# exact → prefix → range lookup, multi-target, unmapped emission).
class KindsTest < Minitest::Test
  CLASSES = <<~YAML
    version: 1
    classes:
      funerary:
        desc: "Texts for and about the dead."
        subs: [epitaph, mummy-label]
        crosswalk: {lcgft: gf2014026316}
      legal:
        desc: "Law and its instruments."
        subs: [contract, law, court, petition, treaty]
      letter:
        desc: "Correspondence."
      hymn-prayer:
        desc: "Addressing the divine."
      magic:
        desc: "Incantations, curses, amulets."
      divination:
        desc: "Omens and their sciences."
      historiography:
        desc: "Annals, chronicles, king-lists."
      literary:
        desc: "Literature as literature; the bare head is upstream's own unspecified claim."
        subs: [narrative, poetry, drama]
      literary/poetry:
        desc: "Verse as verse."
      literary/narrative:
        desc: "Told stories."
        subs: [novel]
      literary/drama:
        desc: "Text written for performance."
      exegesis:
        desc: "Commentary on scripture."
      unknown:
        desc: "Upstream's own 'cannot determine'."
  YAML

  MAP = <<~'YAML'
    split: ["|", ";"]
    strip: ["?"]
    sources:
      edr:
        facet: genre
        map:
          "sepulcralis": funerary/epitaph
          "ignoratur": unknown
      cdli:
        facet: genre
        map:
          "Legal": legal
          "Prayer/Incantation": [hymn-prayer, magic/incantation]
      ebl:
        facet: genre
        prefix_map:
          "CANONICAL/Divination": divination
          "ARCHIVAL/Letter": letter
      tlhdig:
        facet: cth
        range_map:
          "291-298": legal/law
          "531-582": divination
      okhc:
        source_kind: historiography/annals
      kanripo:
        metadata: class
        map:
          "KR2": historiography
      aozora:
        metadata: ndc
        regex_map:
          '\bK?9\d1\b': literary/poetry
          '\bK?9\d3\b': literary/narrative/novel
      dta:
        metadata: subgenre
        map:
          "Drama": literary/drama
      elephantine:
        facet: genre
        map:
          "note": legal
        deliberate:
          "vertical format": "physical layout, not a genre"
      sefaria:
        metadata: categories
        map:
          "Talmud": exegesis
      papyri-ddbdp:
        walk: hgv-keywords
        map:
          "Quittung": legal
  YAML

  def load_kinds(classes: CLASSES, map: MAP)
    Dir.mktmpdir do |dir|
      cpath = File.join(dir, "kind_classes.yml")
      mpath = File.join(dir, "kind_map.yml")
      File.write(cpath, classes)
      File.write(mpath, map)
      return Nabu::Kinds.load(classes_path: cpath, map_path: mpath)
    end
  end

  def kinds = @kinds ||= load_kinds

  # -- loading + validation --------------------------------------------------

  def test_classes_and_sources_load
    assert_includes kinds.class_names, "funerary"
    assert_includes kinds.class_names, "unknown"
    assert_equal %w[epitaph mummy-label], kinds.classes["funerary"].subs
    assert_equal "gf2014026316", kinds.classes["funerary"].crosswalk["lcgft"]
    assert_equal %w[aozora cdli dta ebl edr elephantine kanripo okhc papyri-ddbdp sefaria tlhdig],
                 kinds.sources.sort
    assert_equal "genre", kinds.facet_for("edr")
    assert_equal "historiography/annals", kinds.source_kind("okhc")
    assert_nil kinds.source_kind("edr")
  end

  # -- the owner-ruled (2026-09-18) tree: slash-keyed sub-classes + head extraction ------------

  def test_slash_keyed_sub_classes_carry_their_own_desc_under_a_declared_head
    assert_includes kinds.class_names, "literary/narrative"
    assert_equal %w[novel], kinds.classes["literary/narrative"].subs
    refute_includes kinds.heads, "literary/narrative", "heads collapse to first segments"
    assert_includes kinds.heads, "literary"
  end

  def test_a_sub_class_without_its_head_is_a_config_error
    bad = CLASSES.sub(/^  literary:\n    desc:[^\n]*\n    subs: \[narrative, poetry, drama\]\n/, "")
    error = assert_raises(Nabu::Kinds::ConfigError) { load_kinds(classes: bad) }
    assert_match(%r{literary/}, error.message)
  end

  def test_a_three_segment_target_validates_against_its_head
    assert_equal ["literary/narrative/novel"], kinds.normalize("aozora", "NDC 913"),
                 "the tree is optionally deeper than two — the head still validates"
  end

  # -- deliberate not-genre declarations (P101) ------------------------

  def test_a_deliberate_value_folds_to_nothing
    assert_empty kinds.normalize("elephantine", "vertical format"),
                 "a reviewed not-genre value is a non-claim, never unmapped noise"
    assert_empty kinds.normalize("elephantine", "Vertical Format"),
                 "deliberate matching folds case like the exact map"
    assert_equal %w[legal], kinds.normalize("elephantine", "note | vertical format"),
                 "a composite keeps its genre fragments and drops the declared one"
  end

  def test_deliberate_declarations_surface_for_the_census
    rows = kinds.deliberate_declarations
    assert_includes rows, ["elephantine", "vertical format", "physical layout, not a genre"]
  end

  def test_a_map_target_with_an_undeclared_head_is_a_config_error
    bad = MAP.sub("funerary/epitaph", "sepulchral/epitaph")
    error = assert_raises(Nabu::Kinds::ConfigError) { load_kinds(map: bad) }
    assert_match(/sepulchral/, error.message)
    assert_match(/edr/, error.message, "the error names the offending source")
  end

  def test_a_malformed_range_key_is_a_config_error
    bad = MAP.sub('"291-298"', '"291..298"')
    assert_raises(Nabu::Kinds::ConfigError) { load_kinds(map: bad) }
  end

  def test_a_source_rule_without_facet_or_source_kind_is_a_config_error
    bad = MAP.sub(/^\s*facet: cth\n/, "")
    assert_raises(Nabu::Kinds::ConfigError) { load_kinds(map: bad) }
  end

  # -- normalization (§4b) ---------------------------------------------------

  def test_exact_map_and_sub_grain
    assert_equal ["funerary/epitaph"], kinds.normalize("edr", "sepulcralis")
    assert_equal ["unknown"], kinds.normalize("edr", "ignoratur")
  end

  def test_trailing_uncertainty_marker_strips
    assert_equal ["funerary/epitaph"], kinds.normalize("edr", "sepulcralis?")
    assert_equal ["legal"], kinds.normalize("cdli", "Legal ?"),
                 "cdli's space-before-? shape strips to the exact value"
  end

  def test_exact_lookup_falls_back_case_insensitively
    assert_equal ["legal"], kinds.normalize("cdli", "legal"),
                 "cdli carries both 'Administrative' and 'administrative' upstream"
  end

  def test_composites_split_and_multi_target_expands
    assert_equal ["funerary/epitaph", "unknown"],
                 kinds.normalize("edr", "sepulcralis | ignoratur")
    assert_equal ["hymn-prayer", "magic/incantation"],
                 kinds.normalize("cdli", "Prayer/Incantation"),
                 "a ruled split maps one upstream value to two classes"
  end

  def test_prefix_map_matches_path_vocabularies
    assert_equal ["divination"], kinds.normalize("ebl", "CANONICAL/Divination/Celestial")
    assert_equal ["divination"], kinds.normalize("ebl", "CANONICAL/Divination")
    assert_equal ["letter"], kinds.normalize("ebl", "ARCHIVAL/Letter")
  end

  def test_range_map_folds_numeric_facets
    assert_equal ["legal/law"], kinds.normalize("tlhdig", "295")
    assert_equal ["divination"], kinds.normalize("tlhdig", "582")
    assert_equal ["unmapped"], kinds.normalize("tlhdig", "832"),
                 "a CTH number outside every ruled range is honestly unmapped"
  end

  def test_unmapped_fragments_emit_beside_mapped_ones
    assert_equal ["unmapped"], kinds.normalize("edr", "cetera")
    assert_equal ["funerary/epitaph", "unmapped"],
                 kinds.normalize("edr", "sepulcralis; cetera"),
                 "a half-mapped composite keeps the honest bucket"
  end

  def test_duplicate_targets_dedupe
    assert_equal ["funerary/epitaph"],
                 kinds.normalize("edr", "sepulcralis | sepulcralis?")
  end

  def test_unknown_source_normalizes_to_nothing
    assert_empty kinds.normalize("perseus", "anything"),
                 "a source with no rule contributes no rows — its posture speaks instead"
  end

  # -- metadata rules + regex_map (P100-1) -----------------------------------

  def test_metadata_rule_declares_its_fields
    assert_equal ["class"], kinds.rule_for("kanripo").metadata
    assert_equal ["subgenre"], kinds.rule_for("dta").metadata
    assert_nil kinds.facet_for("kanripo"), "a metadata rule is not a facet rule"
    assert_equal ["historiography"], kinds.normalize("kanripo", "KR2"),
                 "normalization is source-agnostic about where the value came from"
  end

  def test_regex_map_collects_every_matching_pattern
    assert_equal ["literary/poetry"], kinds.normalize("aozora", "NDC 911")
    assert_equal ["literary/poetry"], kinds.normalize("aozora", "NDC K921"),
                 "the children's-literature K prefix and any middle digit both ride the pattern"
    assert_equal ["literary/narrative/novel"], kinds.normalize("aozora", "NDC 913")
    assert_equal %w[literary/poetry literary/narrative/novel],
                 kinds.normalize("aozora", "NDC 911 913"),
                 "a value matching several patterns is multi-label"
    assert_equal ["unmapped"], kinds.normalize("aozora", "NDC 596")
  end

  def test_a_rule_must_declare_exactly_one_source_shape
    bad = MAP.sub(/^(\s*)metadata: class\n/) do
      "#{Regexp.last_match(1)}metadata: class\n#{Regexp.last_match(1)}facet: genre\n"
    end
    assert_raises(Nabu::Kinds::ConfigError) { load_kinds(map: bad) }
  end

  def test_walk_rules_declare_a_known_walker
    assert_equal "hgv-keywords", kinds.rule_for("papyri-ddbdp").walk
    bad = MAP.sub("walk: hgv-keywords", "walk: no-such-walker")
    error = assert_raises(Nabu::Kinds::ConfigError) { load_kinds(map: bad) }
    assert_match(/no-such-walker/, error.message)
  end

  def test_a_malformed_regex_is_a_config_error
    bad = MAP.sub('\bK?9\d1\b', "NDC [9")
    assert_raises(Nabu::Kinds::ConfigError) { load_kinds(map: bad) }
  end

  # -- open vocabularies: uncovered values mint nothing -----------------------
  #
  # A subject-heading facet (eebo-tcp's LCSH TERMs) is an OPEN vocabulary:
  # tens of thousands of distinct values, overwhelmingly topical. Filing
  # every topical heading as `unmapped` would drown the curation worklist
  # and claim a gap where there is none; `vocabulary: open` declares that
  # an uncovered value folds to NOTHING — and reports it as uncovered so
  # the census can count it (never silent).

  OPEN_MAP = <<~'YAML'
    split: ["|"]
    strip: ["?"]
    sources:
      eebo:
        facet: subject
        vocabulary: open
        regex_map:
          '\ASermons, English\b': hymn-prayer
          '-- Poetry\.?( --|\z)': literary/poetry
        deliberate:
          "Broadsides": "physical format, not a genre"
      edr:
        facet: genre
        map:
          "sepulcralis": funerary/epitaph
  YAML

  def open_kinds = @open_kinds ||= load_kinds(map: OPEN_MAP)

  def test_an_open_vocabulary_folds_uncovered_values_to_nothing
    assert open_kinds.open?("eebo")
    refute open_kinds.open?("edr"), "closed is the default"
    assert_equal ["hymn-prayer"], open_kinds.normalize("eebo", "Sermons, English -- 17th century.")
    assert_equal ["literary/poetry"], open_kinds.normalize("eebo", "Great Britain -- History -- Poetry.")
    assert_empty open_kinds.normalize("eebo", "Great Britain -- Politics and government -- 1660-1688."),
                 "an uncovered topical heading mints nothing — never the unmapped bucket"
  end

  def test_fold_reports_uncovered_fragments_for_the_census
    fold = open_kinds.fold("eebo", "Ireland -- History.")
    assert_empty fold.paths
    assert_equal ["Ireland -- History."], fold.uncovered, "the uncovered value is counted, not dropped"
    mixed = open_kinds.fold("eebo", "Sermons, English | Plague")
    assert_equal ["hymn-prayer"], mixed.paths
    assert_equal ["Plague"], mixed.uncovered
  end

  def test_open_vocabulary_deliberate_values_are_reviewed_not_uncovered
    fold = open_kinds.fold("eebo", "Broadsides")
    assert_empty fold.paths
    assert_empty fold.uncovered, "a declared not-genre value is a reviewed non-claim, not an open-vocabulary miss"
  end

  def test_closed_vocabularies_keep_the_unmapped_bucket_and_report_no_uncovered
    fold = open_kinds.fold("edr", "cetera")
    assert_equal ["unmapped"], fold.paths
    assert_empty fold.uncovered, "a closed vocabulary's miss is the unmapped bucket, already counted"
  end

  def test_fold_of_an_unruled_source_is_empty
    fold = open_kinds.fold("perseus", "anything")
    assert_empty fold.paths
    assert_empty fold.uncovered
  end

  def test_a_class_name_may_not_carry_a_colon
    bad = CLASSES.sub("  unknown:\n", "  \"uncovered:x\":\n    desc: \"shadow\"\n  unknown:\n")
    error = assert_raises(Nabu::Kinds::ConfigError) { load_kinds(classes: bad) }
    assert_match(/colon/, error.message, "the colon is reserved for the uncovered census rows")
  end

  def test_vocabulary_must_be_open_or_closed
    bad = OPEN_MAP.sub("vocabulary: open", "vocabulary: ajar")
    error = assert_raises(Nabu::Kinds::ConfigError) { load_kinds(map: bad) }
    assert_match(/vocabulary/, error.message)
  end

  def test_a_whole_source_declaration_cannot_be_open
    bad = OPEN_MAP.sub("facet: subject\n", "source_kind: literary\n").sub(/^\s+regex_map:\n(.*\n){2}/, "")
                  .sub(/^\s+deliberate:\n.*\n/, "")
    error = assert_raises(Nabu::Kinds::ConfigError) { load_kinds(map: bad) }
    assert_match(/source_kind/, error.message)
  end

  # -- the shipped config ----------------------------------------------------

  def test_the_shipped_config_loads_and_carries_the_ruled_30_heads
    shipped = Nabu::Kinds.load(
      classes_path: File.expand_path("../config/kind_classes.yml", __dir__),
      map_path: File.expand_path("../config/kind_map.yml", __dir__)
    )
    heads = shipped.heads - ["unknown"]
    assert_equal 30, heads.size,
                 "the 26 original heads restructured (owner ruling 2026-09-18): the six literature " \
                 "families live under `literary`; periodical + sermon ruled 2026-10-19; theology, " \
                 "oratory, catechesis, paratext + hagiography ruled 2026-11-07; philosophy ruled " \
                 "2026-11-13; revelation ruled 2026-12-21 — 30 heads + unknown"
    %w[funerary dedicatory honorific building boundary mark royal
       administrative legal letter lexical scholarly school
       scripture exegesis hymn-prayer ritual magic divination
       literary historiography periodical sermon
       theology oratory catechesis paratext hagiography philosophy revelation].each do |head|
      assert_includes heads, head
    end
    { "theology" => %w[treatise apologetics polemic controversial erotapokriseis],
      "paratext" => %w[preface dedication testimonium index],
      "hagiography" => %w[vita martyrdom encomium],
      "oratory" => [], "catechesis" => [],
      "philosophy" => %w[dialogue treatise commentary doxography] }.each do |head, subs|
      assert_equal subs, shipped.classes[head].subs, "#{head}: the ruled sub grain"
      refute_empty shipped.classes[head].desc, head
    end
    assert_equal ["philosophy"], shipped.normalize("cllg-freed", "Phil."),
                 "the TLG philosophers take the 2026-11-13 head"
    assert_equal ["theology"], shipped.normalize("cllg-freed", "Scr. Eccl.")
    assert_equal %w[philosophy oratory], shipped.normalize("cllg-freed", "Phil.|Rhet."),
                 "composite epithets fold per fragment"
    assert_equal ["oratory"], shipped.normalize("cllg-freed", "Sophista")
    %w[literary/narrative literary/poetry literary/drama
       literary/essay literary/diary literary/wisdom].each do |sub|
      assert_includes shipped.class_names, sub,
                      "the demoted families keep their names, descs and crosswalks as sub-classes"
    end
    assert_includes shipped.class_names, "unknown"
    assert_operator shipped.sources.size, :>=, 10,
                    "the initial map covers the genre-bearing census sources"
    assert_equal ["literary"], shipped.normalize("cdli", "Literary"),
                 "upstream's own literature catch-all folds to the bare head"
    assert_equal ["administrative/note"], shipped.normalize("elephantine", "note")
    assert_equal ["unknown"], shipped.normalize("cdli", "fake (modern)")
  end

  # P104-1 (the aggressive-mining law): the okhc blanket source_kind graduates to
  # the corpus-field fold — the 1.2M-doc shelf splits into honest kinds.
  def test_shipped_okhc_folds_the_corpus_field
    shipped = shipped_kinds
    assert_nil shipped.source_kind("okhc"), "the blanket declaration retired at P104-1"
    assert_equal %w[corpus], shipped.metadata_for("okhc")
    assert_equal ["literary"], shipped.normalize("okhc", "Korean Literary Collections")
    assert_equal ["historiography/annals"],
                 shipped.normalize("okhc", "The Records of Daily Reflections (Ilseongnok)")
    assert_equal ["historiography"], shipped.normalize("okhc", "History of the Three Kingdoms (Samguk sagi)")
    assert_equal ["administrative"], shipped.normalize("okhc", "Gaksadeungnok")
    assert_equal ["letter"], shipped.normalize("okhc", "AKS Hangeul Letters (한국고문서자료관 / 조선시대 한글편지)")
    assert_empty shipped.normalize("okhc", "GongU Madang"),
                 "a platform label is a reviewed non-claim, never unmapped noise"
    assert_empty shipped.normalize("okhc", "AKS Old Korean Books (옛한글 원문정보)")
  end

  # classical-modern: the 97 works fold by their Siku Quanshu 部類 seat
  # through the SAME heads the held kanripo fold rules (經部 → scripture,
  # 史部 → historiography, the Masters → literary/wisdom, 兵家 →
  # scholarly …); the translation siblings share the book key.
  def test_shipped_classical_modern_folds_the_book_field
    shipped = shipped_kinds
    assert_equal %w[book], shipped.metadata_for("classical-modern")
    assert_equal ["historiography"], shipped.normalize("classical-modern", "史记")
    assert_equal ["historiography/chronicle"], shipped.normalize("classical-modern", "资治通鉴")
    assert_equal ["scripture"], shipped.normalize("classical-modern", "论语")
    assert_equal ["literary/wisdom"], shipped.normalize("classical-modern", "庄子")
    assert_equal ["scholarly"], shipped.normalize("classical-modern", "孙子兵法")
    assert_equal ["scholarly/medicine"], shipped.normalize("classical-modern", "黄帝内经")
    assert_equal ["literary/narrative"], shipped.normalize("classical-modern", "搜神记")
    assert_equal ["legal"], shipped.normalize("classical-modern", "睡虎地秦墓竹简")
    assert_equal ["school"], shipped.normalize("classical-modern", "三字经")
  end

  # P152: the sefaria Second Temple shelf — Ben Sira files under
  # "Second Temple -- Apocrypha" (deuterocanon, the ruled prefix), while
  # Megillat Ta'anit's bare "Second Temple" path is the Hasmonean feast-day
  # chronicle and folds exactly, ahead of the prefix.
  def test_shipped_sefaria_second_temple_folds
    shipped = shipped_kinds
    assert_equal ["scripture"], shipped.normalize("sefaria", "Second Temple -- Apocrypha")
    assert_equal ["historiography/chronicle"], shipped.normalize("sefaria", "Second Temple")
    assert_equal ["exegesis"], shipped.normalize("sefaria", "Tanakh -- Rishonim on Tanakh -- Rashi -- Torah"),
                 "the exact map never shadows the prefix ladder"
  end

  # P152: PPCHY's sources-page Genre — upstream's own four-way form label.
  def test_shipped_ppchy_folds_the_sources_page_genre
    shipped = shipped_kinds
    assert_equal %w[genre], shipped.metadata_for("ppchy")
    assert_equal ["letter"], shipped.normalize("ppchy", "Letter")
    assert_equal ["literary/poetry"], shipped.normalize("ppchy", "Verse")
    assert_equal ["literary"], shipped.normalize("ppchy", "Prose"), "a form label — the bare head, declared coarse"
    assert_empty shipped.normalize("ppchy", "Vernacular"), "a register label, reviewed — never unmapped noise"
  end

  # MCVF/PPCHF: the file name's form letter (m/p/r/v) — a form, so verse
  # folds to poetry and prose is reviewed as deliberate.
  def test_shipped_mcvf_ppchf_folds_the_file_name_form_letter
    shipped = shipped_kinds
    assert_equal %w[form_code], shipped.metadata_for("mcvf-ppchf")
    %w[r v m].each { |code| assert_equal ["literary/poetry"], shipped.normalize("mcvf-ppchf", code) }
    assert_empty shipped.normalize("mcvf-ppchf", "p"), "prose is a form, not a kind — reviewed, never unmapped"
  end

  # P160: the cgpg title fold — CgpgTitleGenre's heads (real carve-plan
  # titles in, the adapter's head out) fold exactly; the heads with no
  # ruled class stay in the counted unmapped bucket, by design.
  CGPG_FOLDS = {
    "Expositio in prophetam Habacuc" => ["exegesis"],
    "Fragmenta in Lucam (in catenis)" => ["exegesis"],
    "In Proverbia (catena-epitome, CPG 7432; Procopian authorship of the epitome doubted)" => ["exegesis"],
    "Amphilochia (Migne main series: prooemium + quaestiones I-CCCXXI+, truncated)" => ["exegesis"],
    "Commentarius in Psychogoniam Platonicam (on the soul-generation in Plato's Timaeus)" => ["exegesis"],
    "Epistula ecclesiae Smyrnensis de martyrio sancti Polycarpi" => ["letter"],
    "Orationes (homiliae et panegyrici) I-XX (collectio Combefis)" => ["sermon/homily"],
    "Oratio in praesentationem Deiparae" => ["sermon"],
    "Carmen compunctorium (anacreonticum de extremo iudicio)" => ["literary/poetry"],
    "Epitome historiarum (lib. 13-18) - only lib. 13-15 in this volume" => ["historiography"],
    "Excerpta de legationibus" => ["historiography"],
    "De expugnatione Thessalonicae" => ["historiography"],
    "De annis ab orbe condito (Chronicon breve, from Adam to 1453)" => ["historiography/chronicle"],
    "Annales" => ["historiography/chronicle"],
    "Exapostilaria anastasima (cum theotokiis)" => ["ritual/chant"],
    "De sacra liturgia (chs. ~78-100 of the dialogue)" => ["ritual/liturgy"],
    "Oracula (cum vaticinio prosaico appendice)" => ["divination/oracle"],
    "Tomus synodalis anni 1351" => ["legal/law"],
    "Novellae constitutiones" => ["legal/law"],
    "Synecdemus" => ["administrative/list"],
    "De omnifaria doctrina (Didaskalia pantodape)" => ["scholarly"],
    "De legum nominibus (glossary of Roman-law terms and Latin legal loanwords)" => ["lexical/glossary"],
    "Institutio regia (Paideia basilike, ad Constantinum Ducam porphyrogenitum)" => ["literary/wisdom"],
    "Characteres Gregorii Theologi, Basilii Magni, Chrysostomi et Gregorii Nysseni" => ["literary/essay"]
  }.freeze
  # The 2026-11-07 heads take the bulk of the former unmapped-by-design
  # block: real carve-plan titles (none sits in the fixture's plan slice).
  CGPG_RULED_2026_11_07 = {
    "Vita Clementis Ohridensis (the long life, BHG 355)" => ["hagiography/vita"],
    "Excerpta e Vita S. Basilii iunioris (BHG 263)" => ["hagiography/vita"],
    "Historia martyrii XV martyrum Tiberiopolitanorum (BHG 1199)" => ["hagiography/martyrdom"],
    "Martyrium Ignatii Antiocheni (martyrium Antiochenum, 'Colbertinum')" => ["hagiography/martyrdom"],
    "Encomium Gregorii Palamae" => ["hagiography/encomium"],
    "Ex laudatione martyris Demetrii narratio (on the 904 capture of Thessalonica)" => ["hagiography/encomium"],
    "Narratio de imagine Edessena" => ["hagiography"],
    "Apologia secunda" => ["theology/apologetics"],
    "Fragmentum apologiae (apud Eusebium, HE 4.3)" => ["theology/apologetics"],
    "Legatio sive Supplicatio pro Christianis" => ["theology/apologetics"],
    "Oratio ad Graecos" => ["theology/apologetics"],
    "Ad Autolycum" => ["theology/apologetics"],
    "Irrisio gentilium philosophorum" => ["theology/apologetics"],
    "Adversus iconoclastas" => ["theology/polemic"],
    "Antirrhetici contra Gregoram" => ["theology/polemic"],
    "Refutatio (dialogus) contra Ioannem Argyropulum" => ["theology/polemic"],
    "De iis quorum Latini incusantur (Allocutio cuidam ex suis familiaribus)" => ["theology/polemic"],
    "Dialogus cum Tryphone" => ["theology"],
    "De operatione daemonum dialogus (Timotheus; now held spurious)" => ["theology"],
    "Quaestiones et responsiones ad orthodoxos" => ["theology/erotapokriseis"],
    "Responsa ad Gabrielem Pentapolitanum (questions and answers on liturgical and canonical matters)" =>
      ["theology/erotapokriseis"],
    "Expositio rectae fidei" => ["theology/treatise"],
    "De resurrectione" => ["theology/treatise"],
    "De essentia et operatione Dei" => ["theology/treatise"],
    "Confessio fidei ('He teleutaia gnome tou patriarchou', Florence, 9 June 1439)" => ["catechesis"],
    "Occisorum Thessalonicae monodia" => ["oratory"],
    "Oratio in imperatorem Alexium I Comnenum" => ["oratory"]
  }.freeze
  CGPG_UNMAPPED = [
    "Fragmenta",
    "Prooemium (to an exposition of the Psalms)",
    "Narratio (de origine haereseos iconomachorum)",
    "De cerimoniis aulae Byzantinae (lib. 1.1-92)",
    "De administrando imperio",
    "Tactica (cum pinace et prooemio)"
  ].freeze

  # The blbooks title fold: BlbooksTitleGenre's heads off real BL cone
  # titles fold onto the ruled classes; "Satire" stays unmapped by design.
  BLBOOKS_FOLDS = {
    "The Roman Actor; a tragædie [in five acts and in verse]" => ["literary/drama"],
    "North-ward Hoe. Sundry times acted by the children of Paules." => ["literary/drama"],
    "Messiah. An Oratorio. As perform'd at the theatre in York, etc" => ["literary/drama"],
    "Poems on religious and moral subjects" => ["literary/poetry"],
    "Ro. vrbis excidium [In verse.]" => ["literary/poetry"],
    "Two Hymns on the Nativity of Christ" => ["hymn-prayer/hymn"],
    "An Epistle [in verse] to the Right Honourable Charles Earl of Dorset" => ["letter/literary"],
    "A Tale of a Tub" => ["literary/narrative"],
    "An Essay on Criticism ... The sixth edition, corrected" => ["literary/essay"],
    "A Sermon, preached before the University of Cambridge" => ["sermon"]
  }.freeze

  def test_shipped_blbooks_folds_the_title_heads
    shipped = shipped_kinds
    assert_equal "genre", shipped.facet_for("blbooks")
    BLBOOKS_FOLDS.each do |title, want|
      assert_equal want, shipped.normalize("blbooks", Nabu::Adapters::BlbooksTitleGenre.head(title)), title
    end
    assert_equal ["unmapped"], shipped.normalize("blbooks", "Satire"), "verse or prose unstated — by design"
  end

  def test_shipped_cgpg_folds_the_title_heads
    shipped = shipped_kinds
    assert_equal "genre", shipped.facet_for("cgpg")
    CGPG_FOLDS.merge(CGPG_RULED_2026_11_07).each do |title, want|
      assert_equal want, shipped.normalize("cgpg", Nabu::Adapters::CgpgTitleGenre.head(title)), title
    end
    CGPG_UNMAPPED.each do |title|
      assert_equal ["unmapped"], shipped.normalize("cgpg", Nabu::Adapters::CgpgTitleGenre.head(title)),
                   "#{title}: no ruled head — unmapped by design"
    end
    Nabu::Adapters::Cgpg::VOLUMES.each_value do |entry|
      assert_equal 1, shipped.normalize("cgpg", entry[:genre]).size if entry[:genre]
      refute_includes shipped.normalize("cgpg", entry[:genre]), "unmapped" if entry[:genre]
    end
  end

  # P153: Ganjoor's section labels — the divan's FORM sections fold, work
  # and chapter titles stay uncovered (vocabulary: open).
  def test_shipped_ganjoor_folds_the_form_sections
    shipped = shipped_kinds
    assert_equal %w[form], shipped.metadata_for("ganjoor")
    assert_equal ["literary/poetry/lyric"], shipped.normalize("ganjoor", "غزلیات")
    assert_equal ["literary/poetry"], shipped.normalize("ganjoor", "رباعیات")
    assert_equal ["literary/poetry"], shipped.normalize("ganjoor", "قصاید"), "never praise by default"
    assert_empty shipped.normalize("ganjoor", "دفتر اول"), "a work/chapter title mints nothing"
  end

  # P153: the Baley deposits — one known work per deposit, folded per work.
  def test_shipped_baley_manuscripts_folds_each_deposit_work
    shipped = shipped_kinds
    assert_equal %w[work], shipped.metadata_for("baley-manuscripts")
    assert_equal ["literary/poetry"], shipped.normalize("baley-manuscripts", "shijing")
    assert_equal ["literary/wisdom"], shipped.normalize("baley-manuscripts", "laozi")
    assert_equal ["historiography"], shipped.normalize("baley-manuscripts", "jinteng")
    assert_equal ["literary"], shipped.normalize("baley-manuscripts", "shaner"), "declared coarse"
    Nabu::Adapters::BaleyManuscripts::DEPOSITS.each_key do |work|
      refute_empty shipped.normalize("baley-manuscripts", work), "#{work}: every deposit folds"
    end
  end

  # EDCS: the dump's inscr_type genus labels, one genre facet row each.
  def test_shipped_edcs_folds_the_genus_labels
    shipped = shipped_kinds
    assert_equal "genre", shipped.facet_for("edcs")
    assert_equal ["funerary/epitaph"], shipped.normalize("edcs", "tituli sepulcrales")
    assert_equal ["mark/maker"], shipped.normalize("edcs", "tituli fabricationis")
    assert_equal ["boundary/milestone"], shipped.normalize("edcs", "miliaria")
    assert_empty shipped.normalize("edcs", "inscriptiones christianae"), "a cult context, declared deliberate"
    assert_empty shipped.normalize("edcs", "reges"), "a person category, declared deliberate"
    ["tituli sacri", "tituli possessionis", "tituli operum", "tituli honorarii", "carmina", "signacula",
     "diplomata militaria", "leges", "termini", "defixiones", "senatus consulta"].each do |label|
      refute_empty shipped.normalize("edcs", label), "#{label}: every censused label folds"
    end
  end

  # EDB: the EAGLE typeins term + the metre claim, both flat metadata fields.
  def test_shipped_edb_folds_the_typeins_terms_and_the_metre
    shipped = shipped_kinds
    assert_equal %w[genre metre], shipped.metadata_for("edb")
    assert_equal ["funerary/epitaph"], shipped.normalize("edb", "Sepulcralis")
    assert_equal ["mark/graffito", "hymn-prayer/prayer"],
                 shipped.normalize("edb", "tit. a viatore scriptus devotionis causa")
    assert_equal ["literary/poetry"], shipped.normalize("edb", "Metrical")
    assert_empty shipped.normalize("edb", "Non-Metrical"), "a form claim of absence, declared deliberate"
    ["Ignoratur", "tit. dedicatorius", "Akklamation", "tit. in artis operib. inscr.", "Honorific inscription",
     "Weihinschrift", "Bauinschrift", "Terminatio agrorum"].each do |term|
      refute_empty shipped.normalize("edb", term), "#{term}: every censused term folds"
      refute_equal ["unmapped"], shipped.normalize("edb", term)
    end
  end

  # The OpenITI MAKHZAN Ottoman manuscripts: the TSV's Genre column, case-folded.
  def test_shipped_makhzan_folds_the_tsv_genres
    shipped = shipped_kinds
    assert_equal %w[genre], shipped.metadata_for("makhzan")
    assert_equal ["literary/narrative/tale"], shipped.normalize("makhzan", "popular story")
    assert_equal ["scholarly/medicine"], shipped.normalize("makhzan", "Medicine"), "either case"
    assert_equal %w[exegesis literary/poetry], shipped.normalize("makhzan", "Commentary, Poetry")
    assert_empty shipped.normalize("makhzan", "Miscellany"), "a codex form, declared deliberate"
    ["Sufism", "cosmology", "hagiography/biography", "Hagiography", "History", "Biography, Poetry", "Literature",
     "commentary", "Legal works", "medicine", "Astrology", "Encyclopedias", "agriculture", "Grammar",
     "Grammar, Dictionaries, Linguistics"].each do |genre|
      refute_empty shipped.normalize("makhzan", genre), "#{genre}: every censused genre folds"
    end
  end

  # OttomanOCR-search: the per-work fold over metadata "work" (upstream's
  # genre field says only "book/printed material" / "periodicals").
  def test_shipped_ottoman_ocr_folds_every_work_by_its_id
    shipped = shipped_kinds
    assert_equal %w[work], shipped.metadata_for("ottoman-ocr")
    assert_equal ["literary/diary/travelogue"], shipped.normalize("ottoman-ocr", "evliyaelebisey05evliuoft")
    assert_equal ["legal/law"], shipped.normalize("ottoman-ocr", "Kanunnamei_Ali_Osman")
    assert_equal ["legal"], shipped.normalize("ottoman-ocr", "Behcetu_l-Fetava"), "a fetvâ collection"
    assert_equal ["literary/poetry"], shipped.normalize("ottoman-ocr", "esariziyapasa")
    assert_equal ["lexical/word-list"], shipped.normalize("ottoman-ocr", "kamus__turki")
    assert_equal ["periodical/journal"], shipped.normalize("ottoman-ocr", "public-amed-43703963A-43703963A")
    Nabu::Adapters::OttomanOcr::COMPOSITION.each_key do |work|
      refute_empty shipped.normalize("ottoman-ocr", work), "#{work}: every composition-dated work folds"
    end
  end

  # P104-1: the ETCSL composition-number taxonomy (c.0–c.6) folds through
  # a frozen prefix map — the Sumerian literary canon's first genre view.
  def test_shipped_etcsl_folds_the_composition_number_blocks
    shipped = shipped_kinds
    assert_equal %w[etcsl_no], shipped.metadata_for("etcsl")
    assert_equal ["administrative/list"], shipped.normalize("etcsl", "0.2.11")
    assert_equal ["literary/narrative/myth"], shipped.normalize("etcsl", "1.8.2.1")
    assert_equal ["historiography"], shipped.normalize("etcsl", "2.1.1"),
                 "the Sumerian King List block is historiography, not royal praise"
    assert_equal ["hymn-prayer/lament"], shipped.normalize("etcsl", "2.2.2")
    assert_equal ["royal"], shipped.normalize("etcsl", "2.4.2.01")
    assert_equal ["letter"], shipped.normalize("etcsl", "3.1.1")
    assert_equal ["hymn-prayer"], shipped.normalize("etcsl", "4.80.1")
    assert_equal ["literary/wisdom"], shipped.normalize("etcsl", "5.3.2")
    assert_equal ["literary/wisdom/proverb"], shipped.normalize("etcsl", "6.1.01")
  end

  # P104-1: the openiti BookSUBJ fold — the subject facet's recurring
  # Arabic library-taxonomy heads through regex rules (multi-label by
  # design); the misc buckets stay deliberately unmapped. The theology
  # buckets, unmapped until the 2026-11-07 head, fold to it (coarse) and
  # the refutation shelves to its polemic sub.
  def test_shipped_openiti_folds_the_book_subjects
    shipped = shipped_kinds
    assert_equal "subject", shipped.facet_for("openiti")
    assert_equal ["literary/poetry"], shipped.normalize("openiti", "جاهلي :: دواوين الشعر العربي")
    assert_equal ["historiography"], shipped.normalize("openiti", "التراجم والطبقات")
    assert_equal ["exegesis"], shipped.normalize("openiti", "علوم القرآن")
    assert_equal ["scripture"], shipped.normalize("openiti", "متون الحديث")
    assert_equal ["legal"], shipped.normalize("openiti", "الفقه الشافعي :: كتب الفقه الإسلامي")
    assert_equal ["literary/wisdom"],
                 shipped.normalize("openiti", "كتب الأخلاق والسلوك :: كتب متفرقة في الأخلاق والسلوك")
    assert_equal ["theology"], shipped.normalize("openiti", "العقيدة")
    assert_equal ["theology"], shipped.normalize("openiti", "كتب العقائد والملل :: مواضيع عقدية")
    assert_equal ["theology"], shipped.normalize("openiti", "الفرق والملل :: كتب العقائد والملل")
    assert_equal ["theology/polemic"], shipped.normalize("openiti", "كتب الردود :: كتب العقائد والملل"),
                 "a refutation shelf takes the polemic sub, never the bare head beside it"
    assert_equal ["theology/polemic"], shipped.normalize("openiti", "ردود علماء المسلمين على الوهابية والمخالفين")
    assert_equal ["unmapped"], shipped.normalize("openiti", "كتب متنوعة"),
                 "the misc buckets stay deliberately unmapped — the sefaria Kabbalah stance"
  end

  # P104-1: the kanripo KR-Catalog 部類 graduation — the coarse P100-1
  # class rule becomes per-subclass folds fed by the kr-subclass walker
  # ("KR1a 易類" values: code + the catalog's own label).
  def test_shipped_kanripo_folds_the_subclass_taxonomy
    shipped = shipped_kinds
    assert_equal "kr-subclass", shipped.walk_for("kanripo")
    assert_equal ["scripture"], shipped.normalize("kanripo", "KR1a 易類")
    assert_equal ["lexical"], shipped.normalize("kanripo", "KR1j 小學類")
    assert_equal ["historiography/chronicle"], shipped.normalize("kanripo", "KR2b 編年類")
    assert_equal ["administrative"], shipped.normalize("kanripo", "KR2f 詔令奏議類")
    assert_equal %w[scholarly/astronomy scholarly/mathematics],
                 shipped.normalize("kanripo", "KR3f 天文算法類").sort
    assert_equal ["divination"], shipped.normalize("kanripo", "KR3g 術數類")
    assert_equal ["literary/narrative"], shipped.normalize("kanripo", "KR3l 小說家類")
    assert_equal ["literary"], shipped.normalize("kanripo", "KR4d 別集類-宋")
    assert_equal ["scripture"], shipped.normalize("kanripo", "KR5c 洞神部")
    assert_equal ["historiography"], shipped.normalize("kanripo", "KR2a"),
                 "a bare code (label missing from the frozen catalog) folds via the class fallback"
  end

  # P105-6: the fold round over the worklist head (census 2026-09-26,
  # 4,048 unmapped values / 14,695 docs) — one representative pin per
  # extended source; the standing stay-visible rulings (openiti theology
  # buckets, tlhdig 758-829) are untouched.
  def test_shipped_p105_fold_round_covers_the_worklist_head
    shipped = shipped_kinds
    { %w[papyri-ddbdp Befehl] => ["administrative"],
      ["papyri-ddbdp", "Exercice épistolaire"] => ["school"],
      %w[papyri-ddbdp Bittschrift] => ["legal/petition"],
      ["papyri-ddbdp", "Vermessung (?)"] => ["administrative"],
      %w[papyri-ddbdp Liturgie] => ["administrative"],
      ["elephantine", "documentary | contract"] => %w[administrative legal/contract],
      %w[edh prayer] => ["hymn-prayer/prayer"],
      ["edr", "honorarius aut sepulcralis"] => ["unknown"],
      ["edr", "cetera magica"] => ["magic"],
      %w[iip acclamation] => ["honorific"],
      ["iip", "label.weight"] => ["mark/label"],
      %w[isicily unassigned] => ["unknown"],
      ["ogham", "Unable to determine"] => ["unknown"],
      ["oracc", "Seal inscription"] => ["mark/ownership"],
      %w[oracc Hymn-Prayer] => ["hymn-prayer"],
      %w[dta Psychologie] => ["scholarly"],
      %w[dta Erbauungsliteratur] => ["literary/wisdom"],
      ["aozora", "NDC 388"] => ["literary/narrative/tale"],
      ["aozora", "NDC K949"] => ["literary"],
      ["aozora", "NDC 222"] => ["historiography"],
      ["cdli", "Other (see subgenre)"] => ["unknown"] }.each do |(slug, value), want|
      assert_equal want, shipped.normalize(slug, value).sort, "#{slug} #{value.inspect}"
    end
    assert_empty shipped.normalize("papyri-ddbdp", "Datum"),
                 "a bare dating formula is a reviewed non-claim"
    assert_empty shipped.normalize("aozora", "NDC 751"),
                 "applied-arts NDC shelving is a reviewed non-claim"
    assert_empty shipped.normalize("oracc", "Clay tablet inscription"),
                 "an object description is a reviewed non-claim"
  end

  # The 2026-12 Oracc CC0 wave: the genre labels its catalogues (and its
  # declared project genres) bring that the map did not cover.
  def test_shipped_oracc_folds_the_2026_12_wave_genres
    shipped = shipped_kinds
    { ["oracc", "Astronomical Diary"] => ["scholarly/astronomy"],
      %w[oracc Metrological] => %w[lexical scholarly/mathematics],
      ["oracc", "Lexical & Mathematical"] => %w[lexical scholarly/mathematics],
      ["oracc", "Emesal Liturgy"] => %w[hymn-prayer/lament ritual/liturgy],
      %w[oracc Medical] => ["scholarly/medicine"],
      ["oracc", "royal inscription"] => ["royal"] }.each do |(slug, value), want|
      assert_equal want, shipped.normalize(slug, value).sort, "#{slug} #{value.inspect}"
    end
  end

  # The genres the Babylonian archives, the rest of the Astronomical
  # Diaries and the Emesal liturgies bring that the map did not cover.
  def test_shipped_oracc_folds_the_babylonian_archive_and_liturgy_genres
    shipped = shipped_kinds
    { ["oracc", "lunar text"] => ["scholarly/astronomy"],
      ["oracc", "planetary text"] => ["scholarly/astronomy"],
      ["oracc", "Goal-year text"] => ["scholarly/astronomy"],
      %w[oracc Liturgy] => %w[hymn-prayer ritual/liturgy],
      %w[oracc Receipt] => ["administrative/receipt"],
      ["oracc", "Scholarly or scientific"] => ["scholarly"],
      ["oracc", "Official or display"] => ["unknown"],
      %w[oracc plan] => ["administrative"] }.each do |(slug, value), want|
      assert_equal want, shipped.normalize(slug, value).sort, "#{slug} #{value.inspect}"
    end
  end

  # The genres the small Oracc text residue brings that the map did not
  # cover, and the genres the adapter declares for its genre-less projects.
  def test_shipped_oracc_folds_the_small_residue_genres
    shipped = shipped_kinds
    { ["oracc", "Royal/Monumental"] => ["royal"],
      ["oracc", "Royal/Momumental"] => ["royal"],
      ["oracc", "Building Inscription"] => %w[building royal],
      ["oracc", "technical procedure"] => ["scholarly/recipe"],
      %w[oracc Colophon] => ["mark/ownership"],
      %w[oracc Prayer] => ["hymn-prayer/prayer"],
      ["oracc", "Extispicy Omen"] => ["divination/extispicy"] }.each do |(slug, value), want|
      assert_equal want, shipped.normalize(slug, value).sort, "#{slug} #{value.inspect}"
    end
  end

  # P116 R4 (owner-ruled 2026-10-10): the Bactrian corpus's own
  # six-genre CONTENTS list folds onto the ruled heads through the genre
  # facet (census 2026-10-10, 123 docs: 70 letters / 32 dated / 8
  # lists / 5 uncertain-date / 5 Buddhist / 3 uncertain-type).
  def test_shipped_titus_bactrian_folds_the_corpus_genres
    shipped = shipped_kinds
    assert_equal "genre", shipped.facet_for("titus-bactrian")
    { "Letters" => ["letter"],
      "Lists and accounts" => ["administrative"],
      "Dated documents" => ["legal"],
      "Documents and fragments of uncertain date" => ["legal"],
      "Buddhist texts" => ["hymn-prayer"],
      "Fragments of documents of uncertain type" => ["unknown"] }.each do |genre, want|
      assert_equal want, shipped.normalize("titus-bactrian", genre), genre
    end
  end

  # Ruled 2026-10-12: the ticha work_type and kdsp genre vocabularies fold
  # onto the ruled heads (census the same day — ticha 93 docs over four
  # values, kdsp 262 ELTeC novels over five), and the same sitting's aozora
  # tail round (917 humor/satire → literary; the folklore trio joins the
  # 382/386 ethnography shape; the recurring subject shelves join the
  # deliberate block).
  def test_shipped_ticha_kdsp_and_the_aozora_tail_round
    shipped = shipped_kinds
    assert_equal "work_type", shipped.facet_for("ticha")
    { "manuscript" => ["legal"], "arte" => ["lexical/grammar"],
      "catecismo" => ["catechesis"], "miscelaneo" => ["unknown"] }.each do |value, want|
      assert_equal want, shipped.normalize("ticha", value), value
    end
    assert_equal ["catechesis"], shipped.normalize("bim-sahcoba", "catechism"),
                 "the Basque catechisms follow the ticha correction (2026-11-07)"
    assert_equal "genre", shipped.facet_for("kdsp")
    { "roman" => ["literary/narrative/novel"], "povest" => ["literary/narrative/tale"],
      "novela" => ["literary/narrative/tale"], "črtica" => ["literary/narrative"],
      "drugo" => ["unknown"] }.each do |value, want|
      assert_equal want, shipped.normalize("kdsp", value), value
    end
    assert_equal ["literary"], shipped.normalize("aozora", "NDC 917")
    assert_equal ["scholarly"], shipped.normalize("aozora", "NDC 384")
    assert_empty shipped.normalize("aozora", "NDC 361"),
                 "sociology shelving is a reviewed non-claim"
  end

  # The 2026-10-18 genre-fold round: tamilex's work facet (21 works; the
  # facet carries the devotional canons' sub-work titles and the epics'
  # per-chapter titles, so the fold is prefix rules on the work name),
  # elektire's genre facet (the portal's 23 knjizevna_vrsta term slugs,
  # census 205 works) and eltec-srp as a whole-source novel declaration —
  # the first literary source_kind.
  def test_shipped_tamilex_elektire_and_eltec_srp_folds
    shipped = shipped_kinds
    assert_equal "work", shipped.facet_for("tamilex")
    { "Kuṟuntokai" => ["literary/poetry/love"],
      "Aiṅkuṟunūṟu." => ["literary/poetry/love"],
      "Puṟanāṉūṟu" => ["literary/poetry/praise"],
      "Maturaikkāñci" => ["literary/poetry/praise"],
      "Tirukkuṟaḷ" => ["literary/wisdom"],
      "Tolkāppiyam Collatikāram" => ["lexical/grammar"],
      "Naṉṉūl Eḻuttatikāram 213" => ["lexical/grammar"],
      "Tivākaram" => ["lexical/word-list"],
      "Cilappatikāram. Vañciṉamālai" => ["literary/narrative/epic"],
      "Peruṅkatai 1.33 — mālaip pulampal" => ["literary/narrative/epic"],
      "Tiruvāymoḻi" => ["hymn-prayer/hymn"],
      "Periya Tirumoḻi" => ["hymn-prayer/hymn"],
      "Aṟputat Tiruvvantāti" => ["hymn-prayer/hymn"],
      "Paripāṭal" => ["hymn-prayer/hymn", "literary/poetry"] }.each do |work, want|
      assert_equal want, shipped.normalize("tamilex", work).sort, work
    end
    assert_equal "genre", shipped.facet_for("elektire")
    { "roman" => ["literary/narrative/novel"], "pripovijest" => ["literary/narrative/tale"],
      "zbirka-pjesama" => ["literary/poetry"], "ep" => ["literary/narrative/epic"],
      "komedija" => ["literary/drama"], "pastorala" => ["literary/drama"],
      "putopis" => ["literary/diary/travelogue"], "feljtoni" => ["literary/essay"],
      "pisma" => ["letter/literary"], "basna" => ["literary/narrative/fable"] }.each do |slug, want|
      assert_equal want, shipped.normalize("elektire", slug), slug
    end
    assert_equal "literary/narrative/novel", shipped.source_kind("eltec-srp")
    assert_equal "administrative", shipped.source_kind("damos")
  end

  # Every census value of the round folds to a ruled class (no unmapped
  # remainder): the full elektire slug census and every distinct tamilex
  # work value read from canonical/ on 2026-10-18.
  def test_genre_fold_round_leaves_no_census_value_unmapped
    shipped = shipped_kinds
    %w[zbirka-pjesama roman pripovijest drama zbirka-pripovijesti komedija drama-jednocinka
       spjev pastorala feljtoni poema putopis operni-libreto eseji ep tragedija
       tragikomedija-melodrama bajka prikazanje igrokaz maskereta pisma basna].each do |slug|
      folded = shipped.normalize("elektire", slug)
      refute_empty folded, slug
      refute_includes folded, Nabu::Kinds::UNMAPPED, slug
    end
    ["Akanāṉūṟu", "Naṟṟiṇai", "Kalittokai", "Patiṟṟuppattu", "Neṭunalvāṭai", "Malaipaṭukaṭām",
     "Naṉṉul Eḻuttatikāram", "Tolkāppiyam Eḻuttatikāram", "Puṟapporuḷveṇpāmālai",
     "Tamiḻneṟi Viḷakkam", "Taṇṭiyalaṅkāravurai", "Cilapparikāram. Ūrcūḻvari.", "Peruṅkatai",
     "Periyāḻvār Tirumoḻi", "Nācciyār Tirumoḻi", "Tiruccantaviruttam", "Perumāḷ Tirumoḻi",
     "Iraṇṭān Tiruvantāti", "Mutaṟṟiruvantāti", "Mūṉṟān Tiruvantāti", "Tiruviruttam",
     "Nāṉmukaṉ Tiruvantāti", "Periyatiruvantāti", "Tirumālai", "Tiruppāvai", "Tiruneṭuntāṇṭakam",
     "Tirukkuṟuntāṇṭakam", "Tiruppallāṇṭu", "Kaṇṇinuṇ Ciṟuttāmpu", "Tiruppaḷḷiyeḻucci",
     "Amalaṉ Āti Pirāṉ", "Tiruvāciriyam", "Periya Tirumaṭal", "Ciṟiya Tirumaṭal",
     "Irāmāṉuca Nūṟṟantāti", "Tiruvāymoli", "Tiruvāvmoḻi", "Tiruveḻukūṟṟirukkai", "Tiruvittam",
     "Kayilaipāti Kāḷattipāti Antāti", "Tiruviraṭṭaimaṇimālai",
     "Tiruvalaṅkāṭṭu orāvatu mūtta Tiruppatikam", "Aruḷicceyt Tiru Ātiyulā."].each do |work|
      folded = shipped.normalize("tamilex", work)
      refute_empty folded, work
      refute_includes folded, Nabu::Kinds::UNMAPPED, work
    end
  end

  # GRETIL's genre ladder (the teiHeader keywords term on all 784 files,
  # mined into metadata "genre"): every census value folds to a ruled
  # class or a reviewed non-claim — none lands unmapped.
  GRETIL_LADDER_CENSUS = [
    "Sanskrit -- Religious Literature -- Buddhist", "Sanskrit -- Śāstra -- Philosophy -- Buddhist",
    "Sanskrit -- Poetry -- Kāvya", "Sanskrit -- Śāstra -- Philosophy -- Vedānta",
    "Sanskrit -- Religious Literature -- Śaiva", "Sanskrit -- Śāstra -- Philosophy -- Śaiva",
    "Sanskrit -- Religious Literature -- Vaiṣṇava", "Sanskrit -- Poetry -- Alaṃkāra",
    "Sanskrit -- Śāstra -- Āyurveda", "Sanskrit -- Purāṇa", "Sanskrit -- Śāstra -- Philosophy -- Sāṃkhya",
    "Sanskrit -- Veda -- Upaniṣad", "Sanskrit -- Śāstra -- Jyotiḥśāstra",
    "Sanskrit -- Śāstra -- Dharma -- Smṛti", "Sanskrit -- Śāstra -- Philosophy -- Nyāya",
    "Sanskrit -- Poetry -- Drama", "Sanskrit -- Veda -- Vedāṅga -- Gṛhyasūtra",
    "Sanskrit -- Śāstra -- Philosophy -- Mīmāṃsā", "Sanskrit -- Poetry -- Narrative Literature",
    "Sanskrit -- Poetry -- Subhāṣita", "Sanskrit -- Śāstra -- Grammar",
    "Sanskrit -- Śāstra -- Dharmaśāstra -- Sūtra", "Sanskrit -- Śāstra -- Philosophy -- Yoga",
    "Sanskrit -- Veda -- Saṃhitā", "Sanskrit -- Śāstra -- Kāmaśāstra",
    "Sanskrit -- Śāstra -- Philosophy -- Vaiśeṣika", "Sanskrit -- Poetry -- Chandas",
    "Sanskrit -- Epic -- Mahābhārata", "Sanskrit -- Veda -- Vedāṅga -- Śrautasūtra",
    "Sanskrit -- Veda -- Vedāṅga -- Pariśiṣṭa", "Sanskrit -- Veda -- Brāhmaṇa",
    "Sanskrit -- Śāstra -- Philosophy", "Sanskrit -- Epic -- Rāmāyaṇa",
    "Sanskrit -- Veda -- Vedāṅga -- Prātiśākhya", "Sanskrit -- Poetry -- Historical",
    "Sanskrit -- Śāstra -- Philosophy -- Advaita", "Sanskrit -- Poetry -- Nāṭya",
    "Sanskrit -- Śāstra -- Lexikography", "Sanskrit -- Religious Literature -- Jaina",
    "Sanskirt -- Religious Literature -- Śaiva", "Sanskrit -- Śāstra -- Arthaśāstra",
    "Sanskrit -- Epics -- Rāmāyaṇa", "Sanskrit -- later works -- 20th century",
    "Sanskrit -- Śāstra -- Dharma -- Nibandha", "Sanskrit -- Veda -- Āraṇyaka",
    "Manipravalam -- Vyākhyānas", "Tibetan -- Translation", "Tibetan"
  ].freeze

  def test_shipped_gretil_genre_ladder_fold
    shipped = shipped_kinds
    assert_equal ["genre"], shipped.metadata_for("gretil")
    { "Sanskrit -- Veda -- Upaniṣad" => ["scripture"],
      "Sanskrit -- Religious Literature -- Buddhist" => ["scripture"],
      "Sanskrit -- Śāstra -- Philosophy -- Buddhist" => ["literary/wisdom"],
      "Sanskrit -- Poetry -- Kāvya" => ["literary/poetry"],
      "Sanskrit -- Poetry -- Alaṃkāra" => ["literary/essay/criticism"],
      "Sanskrit -- Śāstra -- Āyurveda" => ["scholarly/medicine"],
      "Sanskrit -- Śāstra -- Dharma -- Smṛti" => ["legal/law"],
      "Sanskrit -- Veda -- Vedāṅga -- Gṛhyasūtra" => ["ritual"],
      "Sanskrit -- Epic -- Mahābhārata" => ["literary/narrative/epic"],
      "Sanskrit -- Śāstra -- Jyotiḥśāstra" => ["divination/astrology", "scholarly/astronomy"],
      "Manipravalam -- Vyākhyānas" => ["exegesis"] }.each do |value, want|
      assert_equal want, shipped.normalize("gretil", value).sort, value
    end
    assert_empty shipped.normalize("gretil", "Tibetan"), "a language shelf is a reviewed non-claim"
    GRETIL_LADDER_CENSUS.each do |value|
      refute_includes shipped.normalize("gretil", value), Nabu::Kinds::UNMAPPED, value
    end
  end

  # The ndl-kotenseki NDC fold (the bib join's ndc facet): the census
  # sample's codes, one class each, the subject-only remainder unmapped.
  def test_ndl_kotenseki_ndc_codes_fold_one_class_each
    shipped = shipped_kinds
    {
      "813.2" => ["lexical"], "221" => ["historiography"], "288.4" => ["historiography"],
      "291.36" => ["scholarly"], "911.12" => ["literary/poetry"], "921" => ["literary/poetry"],
      "913.6" => ["literary/narrative"], "991" => ["literary"], "210.46" => ["historiography"],
      "148" => ["divination"], "322" => ["legal"], "386" => ["scholarly"], "123.83" => ["scripture"],
      "490.9" => ["scholarly/medicine"], "375.9" => ["school"]
    }.each { |code, want| assert_equal want, shipped.normalize("ndl-kotenseki", code), code }
    %w[180 181 150 337.2 701.1 702.1 385 816 901].each do |code|
      assert_equal [Nabu::Kinds::UNMAPPED], shipped.normalize("ndl-kotenseki", code), code
    end
  end

  # The nb-no genre fold (the item record's subject.genres, an OPEN
  # vocabulary): the census sample's form headings fold, the occasion /
  # editorial headings are deliberate, an unruled heading mints nothing.
  def test_nb_no_genre_headings_fold_and_unruled_ones_mint_nothing
    shipped = shipped_kinds
    {
      "Likprekener" => ["sermon/funeral-sermon"], "ABC-bøker" => ["school"], "Sagaer" => ["literary/narrative"],
      "Forordninger" => ["legal/law"], "Krøniker" => ["historiography/chronicle"]
    }.each { |heading, want| assert_equal want, shipped.normalize("nb-no", heading), heading }
    assert_empty shipped.normalize("nb-no", "Leilighetstrykk"), "an occasion, declared deliberate"
    assert_empty shipped.normalize("nb-no", "Biografier"), "unruled in an open vocabulary: nothing"
  end

  # eebo-tcp's first kind wave: the LCSH subject facet as an OPEN
  # vocabulary — form headings and form subdivisions fold onto ruled
  # heads; topical, name and about-the-form headings mint nothing.
  EEBO_FOLDS = {
    "Sermons, English -- 17th century." => ["sermon"],
    "Fast-day sermons." => ["sermon"],
    "Sermons, American -- 17th century." => ["sermon"],
    "Funeral sermons -- 17th century." => ["sermon/funeral-sermon"],
    "Church of England -- Sermons." => ["sermon"],
    "Great Britain -- History -- Civil War, 1642-1649 -- Sermons -- Early works to 1800." => ["sermon"],
    "Ballads, English -- 17th century." => ["literary/poetry"],
    "Political ballads and songs -- England -- 17th century." => ["literary/poetry"],
    "Elegiac poetry, English -- 17th century." => ["literary/poetry"],
    "English poetry -- Early modern, 1500-1700." => ["literary/poetry"],
    "Songs, English." => ["literary/poetry"],
    "Charles -- II, -- King of England, 1630-1685 -- Poetry." => ["literary/poetry"],
    "English drama -- Restoration, 1660-1700." => ["literary/drama"],
    "Masques -- Early works to 1800." => ["literary/drama"],
    "Political satire, English -- Early works to 1800." => ["literary"],
    "Prayers -- Early works to 1800." => ["hymn-prayer/prayer"],
    "Church of England -- Prayer-books and devotions." => ["hymn-prayer/prayer"],
    "Hymns, English -- Early works to 1800." => ["hymn-prayer/hymn"],
    "Europe -- History -- 1648-1715 -- Periodicals." => ["periodical"],
    "England -- Proclamations -- Early works to 1800." => ["legal/law"],
    "Proclamations -- Great Britain." => ["legal/law"],
    "Trials (Treason) -- England -- Early works to 1800." => ["legal/court"],
    "Great Britain -- History -- Civil War, 1642-1649 -- Treaties -- Early works to 1800." => ["legal/treaty"],
    "Society of Friends -- Pastoral letters and charges." => ["letter"],
    "Bible. -- N.T. -- Revelation -- Commentaries -- Early works to 1800." => ["exegesis"],
    "Latin language -- Grammar -- Early works to 1800." => ["lexical/grammar"],
    "English language -- Dictionaries -- Early works to 1700." => ["lexical"],
    "Medicine -- Early works to 1800." => ["scholarly/medicine"],
    "Medicine -- Formulae, receipts, prescriptions -- Early works to 1800." =>
      %w[scholarly/medicine scholarly/recipe],
    "Cookery -- Early works to 1800." => ["scholarly/recipe"],
    "Astronomy -- Early works to 1800." => ["scholarly/astronomy"],
    "Geometry -- Early works to 1800." => ["scholarly/mathematics"],
    "Navigation -- Early works to 1800." => ["scholarly"],
    "Astrology -- Early works to 1800." => ["divination/astrology"],
    "Prophecies -- Early works to 1800." => ["divination/oracle"],
    "Great Britain -- Biography." => ["historiography"],
    "Voyages and travels -- Early works to 1800." => ["literary/diary/travelogue"],
    "Fables -- Early works to 1800." => ["literary/narrative/fable"],
    "Proverbs, English." => ["literary/wisdom/proverbs"],
    "Dialogues, English -- Early works to 1800." => ["literary/wisdom/dialogue"],
    "Epitaphs -- England -- Early works to 1800." => ["funerary/epitaph"],
    # the 2026-11-07 heads: controversy, apologetics, catechisms and creeds
    "Church of England -- Controversial literature." => ["theology/controversial"],
    "Catholic Church -- Controversial literature -- Early works to 1800." => ["theology/controversial"],
    "Society of Friends -- Controversial literature." => ["theology/controversial"],
    "Catholic Church -- Controversial literature -- Humor." => ["theology/controversial"],
    "Society of Friends -- Apologetic works." => ["theology/apologetics"],
    "Church of England -- Apologetic works -- Early works to 1800." => ["theology/apologetics"],
    "Apologetics -- Early works to 1800." => ["theology/apologetics"],
    "Apologetics." => ["theology/apologetics"],
    "Catechisms, English." => ["catechesis"],
    "Catechisms, English -- Early works to 1800." => ["catechesis"],
    "Catechisms, Welsh -- Early works to 1800." => ["catechesis"],
    "Church of England -- Catechisms -- Early works to 1800." => ["catechesis"],
    "Church of England -- Catechisms. -- English." => ["catechesis"],
    "Creeds." => ["catechesis"],
    "Church of England -- Creeds -- Early works to 1800." => ["catechesis"],
    "Church of England -- Creeds -- Poetry -- Early works to 1800." => %w[catechesis literary/poetry],
    # the ripple round: doctrinal theology, speeches, saints' lives and martyrs
    "Theology, Doctrinal." => ["theology/treatise"],
    "Theology, Doctrinal -- Early works to 1800." => ["theology/treatise"],
    "Speeches, addresses, etc., English -- Early works to 1800." => ["oratory"],
    "Society of Friends -- Speeches, addresses, etc. -- Early works to 1800." => ["oratory"],
    "Christian saints -- Biography -- Early works to 1800." => ["hagiography"],
    "Saints -- Legends -- Early works to 1800." => ["hagiography"],
    "Christian saints -- Prayer-books and devotions -- English -- Early works to 1800." =>
      ["hymn-prayer/prayer"], # devotions TO the saints: the prayer claim, never a life
    "Martyrs -- England -- Early works to 1800." => ["hagiography/martyrdom"],
    "Martyrs -- Poetry -- Early works to 1800." => %w[hagiography/martyrdom literary/poetry]
  }.freeze

  # Topical, name, and ABOUT-the-form headings: no rule covers them.
  EEBO_UNCOVERED = [
    "Great Britain -- Politics and government -- 1642-1649.",
    "Broadsides -- England -- London -- 17th century.",
    "Sermons -- History and criticism -- England -- 17th century.",
    "Smallwood, Allan, 1608-1686. -- Sermon preached at Carlisle, Aug. 17, 1664.",
    "Prayers -- Law and legislation -- Scotland -- Early works to 1800.",
    "Prayer.",
    "Navigation acts, 1649-1696 -- Early works to 1800.",
    "Medicine -- England -- Controversial literature.",
    "Astrology -- Humor -- Early works to 1800.",
    "Proverbs in the Bible.",
    # the 2026-11-07 rules' refusals: a book ABOUT the form, a parody of it, a
    # name-title heading for one catechism, and the sacrament of penance
    "Catholic Church -- Controversial literature -- History and criticism.",
    "Catechisms, English -- Humor -- Early works to 1800.",
    "Westminster Assembly (1643-1652). -- Shorter catechism.",
    "Confession -- Catholic Church -- Early works to 1800.",
    "Goodwin, Thomas, 1600-1680. -- Apologeticall narration.",
    # bare "Saints" heads Puritan treatises on the elect as often as lives
    "Saints -- Early works to 1800.",
    "Saints -- Cult -- Early works to 1800."
  ].freeze

  def test_shipped_eebo_subject_fold_is_an_open_vocabulary
    shipped = shipped_kinds
    assert shipped.open?("eebo-tcp")
    assert_equal "subject", shipped.facet_for("eebo-tcp")
    EEBO_FOLDS.each { |heading, want| assert_equal want, shipped.normalize("eebo-tcp", heading).sort, heading }
    EEBO_UNCOVERED.each do |heading|
      fold = shipped.fold("eebo-tcp", heading)
      assert_empty fold.paths, heading
      assert_equal [heading], fold.uncovered, heading
    end
  end

  # The hmml genre tail (the mining-law sweep, census 2026-11-04 of the
  # 18,892-record slice: 87 distinct labels, 70 carrying an AAT/LCGFT
  # id): every label folds, is declared not-genre, or stays a NAMED
  # uncovered value — none silent.
  HMML_TAIL = {
    # corrected onto the 2026-11-07 heads (were exegesis / historiography / uncovered)
    "Apologetic writings" => ["theology/apologetics"], "Catechisms" => ["catechesis"],
    "Orations" => ["oratory"], "Hagiographies" => ["hagiography"], "Tafsīr" => ["exegesis"],
    "Calendars" => ["ritual/festival"], "Pontificals" => ["ritual/liturgy"],
    "Processionals" => ["ritual/liturgy"], "Martyrologies" => %w[hagiography ritual/liturgy],
    "Sacramentaries" => ["ritual/liturgy"], "Religious rules and constitutions" => ["legal/law"],
    "Bulls and briefs (non-papal)" => ["legal/law"], "Bulls (papal)" => ["legal/law"],
    "Laws" => ["legal/law"], "Papal documents" => ["legal"], "Indulgences" => ["legal"],
    "Charters" => ["legal"], "Petitions" => ["legal/petition"], "Trial proceedings" => ["legal/court"],
    "Journals" => ["literary/diary"], "Travel literature" => ["literary/diary"],
    "Novels" => ["literary/narrative"], "Adab literature" => ["literary"], "Satires" => ["literary"],
    "Songs (musical compositions)" => ["hymn-prayer/hymn"], "Government records" => ["administrative"],
    "Minutes" => ["administrative/register"], "Land surveys" => ["administrative/register"],
    "Land registers" => ["administrative/register"], "Rhetorical works" => ["scholarly"],
    "Geographical works" => ["scholarly"], "Research notes" => ["scholarly"],
    "Medical records" => ["scholarly/medicine"], "Genealogies" => ["historiography"],
    "Concordances" => ["lexical"]
  }.freeze
  HMML_NOT_GENRE = ["Fragments", "Notebooks", "Compendiums", "Palimpsests", "Scrolls", "Music manuscripts",
                    "Commonplace books", "Maps", "Drawings"].freeze
  HMML_UNCOVERED = %w[Indexes Hadith].freeze

  def test_shipped_hmml_genre_fold_covers_the_whole_census
    shipped = shipped_kinds
    HMML_TAIL.each { |label, want| assert_equal want, shipped.normalize("hmml-reading-room", label).sort, label }
    HMML_NOT_GENRE.each do |label|
      fold = shipped.fold("hmml-reading-room", label)
      assert_empty fold.paths, label
      assert_empty fold.uncovered, "#{label} is a declared not-genre value"
    end
    HMML_UNCOVERED.each do |label|
      assert_equal [label], shipped.fold("hmml-reading-room", label).uncovered, label
    end
  end

  # The 2026-11-07 heads, korpus16: the fourteen books once declared
  # deliberate for want of a class (the catechisms, the 1562 Articuli
  # confession, the 1564 church order) fold onto catechesis. The fixture
  # carries none of these books (its complete books are TM 1555 and
  # TPs 1579), so the pins read the siglum rule itself.
  KORPUS16_CATECHESIS = ["TC 1550", "TC 1555", "TAr 1562", "TO 1564", "KB 1566", "TC 1567", "TC 1574",
                         "TC 1575", "DC 1579", "DC 1580", "DC 1584", "DC 1585", "TfC 1595", "ZK 1595"].freeze

  def test_shipped_korpus16_catechisms_confession_and_church_order_fold_to_catechesis
    shipped = shipped_kinds
    KORPUS16_CATECHESIS.each do |siglum|
      assert_equal ["catechesis"], shipped.normalize("korpus16", siglum), siglum
      refute(shipped.deliberate_declarations.any? { |slug, value, _| slug == "korpus16" && value == siglum },
             "#{siglum}: a ruled class now holds it — no longer a deliberate non-claim")
    end
    assert_equal ["school"], shipped.normalize("korpus16", "TA 1550"),
                 "the primer with the small catechism inside stays a primer"
    assert_equal ["hymn-prayer/prayer"], shipped.normalize("korpus16", "TM 1555")
  end

  # The ripple of the 2026-11-07 heads into folds that took the nearest
  # head while no class existed: scat's saints' lives (historiography by
  # the biography precedent), Ephrem's prose refutation of Mani
  # (literary/essay), the Noscemus academic oration (literary/essay).
  def test_shipped_corrections_onto_the_2026_11_07_heads
    shipped = shipped_kinds
    assert_equal "hagiography/vita", shipped.source_kind("scat")
    assert_equal ["theology/polemic"], shipped.normalize("etcbc-syriac", "Eprx")
    assert_equal ["oratory"], shipped.normalize("noscemus", "Oration")
  end

  # The revelation head (ruled 2026-12-21): apocalypses, revelation
  # dialogues and visionary ascents. The Nag Hammadi revelation tractates
  # (unmapped for want of a head), the Pseudepigrapha's apocalypses (once
  # under scripture), the Sibylline Oracles (once divination/oracle) and the
  # four Syriac apocalypses (once deliberate non-claims) move to it; the
  # canonical apocalypses stay scripture.
  SHENESET_REVELATION = %w[
    apocryphon-of-james apocryphon-of-john book-of-thomas-the-contender gospel-of-the-egyptians
    sophia-of-jesus-christ dialogue-of-the-savior apocalypse-of-adam apocalypse-of-paul
    apocalypse-of-peter first-apocalypse-of-james second-apocalypse-of-james
    concept-of-our-great-power discourse-on-the-eighth-and-ninth asclepius paraphrase-of-shem
    second-treatise-of-the-great-seth zostrianos melchizedek marsanes allogenes hypsiphrone
    trimorphic-protennoia
  ].freeze
  OCP_REVELATION = %w[1En 2Bar 3Bar 4Ezra ApDan ApEzra Esdl Sedrach VisEl VisKenaz SibOr].freeze
  SYRIAC_REVELATION = %w[ApBar ApDn PsE PsM].freeze

  def test_shipped_revelation_head_takes_the_apocalypses
    shipped = shipped_kinds
    assert_equal %w[apocalypse dialogue ascent], shipped.classes["revelation"].subs
    refute_empty shipped.classes["revelation"].desc
    SHENESET_REVELATION.each { |work| assert_equal ["revelation"], shipped.normalize("sheneset", work), work }
    OCP_REVELATION.each { |work| assert_equal ["revelation"], shipped.normalize("ocp", work), work }
    SYRIAC_REVELATION.each do |book|
      assert_equal ["revelation"], shipped.normalize("etcbc-syriac", book), book
      refute(shipped.deliberate_declarations.any? { |slug, value, _| slug == "etcbc-syriac" && value == book },
             "#{book}: a ruled class now holds it — no longer a deliberate non-claim")
    end
    %w[TAbr Mois T12P Jub 6Ezra].each do |work|
      assert_equal ["scripture"], shipped.normalize("ocp", work), "#{work}: a testament or rewritten Bible stays"
    end
    assert_equal ["divination/oracle"], shipped.normalize("cgpg", "Oracula"), "Leo the Wise's oracles stay oracles"
    assert_equal ["scripture"], shipped.normalize("etcbc-syriac", "Daniel"), "the canon stays scripture"
    assert_equal ["letter"], shipped.normalize("sheneset", "eugnostos")
  end

  # The two single-work Perseus sources: no genre field upstream (no
  # textClass), each the edition and translation of one known work — a
  # whole-source declaration replaces the old pending posture.
  def test_shipped_single_work_perseus_sources_declare_their_kind
    shipped = shipped_kinds
    assert_equal "literary/narrative/epic", shipped.source_kind("perseus-anglit")
    assert_equal "literary/poetry/lyric", shipped.source_kind("perseus-farsilit")
  end

  # The learned disciplines the TLG canon names: music, mechanics and
  # alchemy are sub-classes of scholarly, the philologists' commentary is
  # exegesis, and First1KGreek walks the TLG concordance like Perseus.
  def test_shipped_technical_labels_fold_onto_their_named_sub_classes
    shipped = shipped_kinds
    { "Mus." => "scholarly/music", "Mech." => "scholarly/mechanics", "Alchem." => "scholarly/alchemy",
      "Philol." => "exegesis", "Scr. Rerum Nat." => "scholarly" }.each do |label, path|
      assert_equal [path], shipped.normalize("cllg-freed", label), label
    end
    assert_equal "tlg-concordance", shipped.walk_for("first1k-greek")
  end

  # The six sources loaded on 2027-01-01, each folded onto the ruled taxonomy
  # (the values are upstream's own, as the adapters carry them).
  def test_shipped_folds_of_the_six_sources_loaded_on_new_years_day
    shipped = shipped_kinds
    assert_equal "scripture", shipped.source_kind("coptot")
    assert_equal "scholarly/commentary", shipped.source_kind("gloss-vibe")
    assert_equal %w[summary], shipped.metadata_for("middle-turkic")
    assert_equal ["scripture"], shipped.normalize("middle-turkic", "A Karaim translation of the Torah and the Haftarah")
    assert_equal ["scripture"], shipped.normalize("middle-turkic", "The Book of Job in Hebrew along with a " \
                                                                   "parallel translation into Karaim")
    assert_equal ["divination/oracle"], shipped.normalize("middle-turkic", "A fortune-telling book in " \
                                                                           "Khwarezmian Turkic.")
    assert_equal ["literary/narrative"], shipped.normalize("middle-turkic", "An Islamized version of the " \
                                                                            "Oguzname written in verses.")
    { "novella" => "literary/narrative/tale", "travel account" => "literary/diary/travelogue",
      "lyric poetry" => "literary/poetry/lyric" }.each do |label, path|
      assert_equal [path], shipped.normalize("it-wikisource", label), label
    end
    { "Satuja" => "literary/narrative/tale", "Tarinoita" => "literary/narrative",
      "Tapojen_kuvauksia" => "ritual" }.each do |label, path|
      assert_equal [path], shipped.normalize("tartu-livonian", label), label
    end
  end

  # Every one of middle-turkic's twelve Karaim Bible summaries, the
  # fortune-telling book and the Oguzname is folded — the fourteen documents
  # the 2027-01-01 load holds, nothing unmapped.
  def test_shipped_middle_turkic_fold_covers_every_held_summary
    shipped = shipped_kinds
    map = YAML.safe_load_file(File.expand_path("../config/kind_map.yml", __dir__))
              .dig("sources", "middle-turkic", "map")
    assert_equal 13, map.size, "twelve Bible texts over eleven summaries, K1057, ONUk"
    map.each_key { |summary| refute_includes shipped.normalize("middle-turkic", summary), "unmapped" }
    assert_equal(11, map.count { |_, path| path == "scripture" })
  end

  def shipped_kinds
    Nabu::Kinds.load(
      classes_path: File.expand_path("../config/kind_classes.yml", __dir__),
      map_path: File.expand_path("../config/kind_map.yml", __dir__)
    )
  end
end
