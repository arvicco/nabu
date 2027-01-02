# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "yaml"

# The consolidated core-layer posture record (P61-0, the D59-f wave-1
# frame): config/postures/ nests per-layer declarations under each
# source (lect: today's 60 rows migrated verbatim; dating:/places:/
# script: arm in the P61-1 sweep). The lect layer keeps the P59-4
# contract byte-for-byte: machine grains (rules/overrides files) stay the
# single source of truth, declarations hold judgment only, shadowing
# refused, pending names its candidate. The existence check per layer
# lives here; dating/places/script existence arms once the sweep
# declares them.
class PosturesTest < Minitest::Test
  POSTURES_PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "postures")
  RULES_PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_facet_rules.yml")
  OVERRIDES_PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml")
  SOURCES_PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "sources")

  def postures
    @postures ||= Nabu::Postures.load(POSTURES_PATH)
  end

  # P71-0 (owner-ruled overlay-merge): a local/config/postures.yml merges
  # over the project file — per (slug, layer), the local declaration wins.
  def test_load_merges_an_overlay_pair_per_slug_and_layer
    Dir.mktmpdir do |dir|
      project = File.join(dir, "project.yml")
      local = File.join(dir, "local.yml")
      File.write(project, <<~YAML)
        sources:
          alpha:
            lect: {posture: identity}
            dating: {posture: undatable}
      YAML
      File.write(local, <<~YAML)
        sources:
          alpha:
            dating: {posture: dated, note: "local instrument dates it"}
          beta:
            lect: {posture: identity}
      YAML
      merged = Nabu::Postures.load([project, local])
      assert_equal "identity", merged.declared("alpha", layer: "lect").posture,
                   "project-only layers survive the merge"
      assert_equal "dated", merged.declared("alpha", layer: "dating").posture,
                   "the local declaration wins its (slug, layer)"
      assert_equal "identity", merged.declared("beta", layer: "lect").posture
    end
  end

  # P185: the shipped record is the split tree (config/postures/<slug>.yml,
  # each file keeping the `sources:` wrapper) — it loads like the monolith
  # did, and still overlays a single-file local/config/postures.yml.
  def test_load_reads_a_split_directory_and_overlays_a_local_file
    Dir.mktmpdir do |dir|
      tree = File.join(dir, "postures")
      FileUtils.mkdir_p(tree)
      File.write(File.join(tree, "_header.yml"), "# the record\n")
      File.write(File.join(tree, "alpha.yml"), "sources:\n  alpha:\n    lect: {posture: identity}\n    " \
                                               "dating: {posture: undatable}\n")
      File.write(File.join(tree, "beta.yml"), "sources:\n  beta:\n    lect: {posture: dates}\n")
      local = File.join(dir, "local.yml")
      File.write(local, "sources:\n  alpha:\n    dating: {posture: dated}\n")
      merged = Nabu::Postures.load([tree, local])
      assert_equal "identity", merged.declared("alpha", layer: "lect").posture
      assert_equal "dated", merged.declared("alpha", layer: "dating").posture
      assert_equal "dates", merged.declared("beta", layer: "lect").posture
    end
  end

  def test_a_split_file_whose_slug_mismatches_its_name_is_refused
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "alpha.yml"), "sources:\n  alfa:\n    lect: {posture: identity}\n")
      error = assert_raises(Nabu::ValidationError) { Nabu::Postures.load(dir) }
      assert_match(/alpha\.yml.*"alfa"/, error.message)
    end
  end

  def test_the_shipped_record_is_split_and_the_monolith_is_gone
    assert File.directory?(POSTURES_PATH), "config/postures/ is the shipped record"
    refute_path_exists File.join(Nabu::Config::PROJECT_ROOT, "config", "postures.yml"),
                       "no double structure: the monolith left with the split"
  end

  def test_config_postures_paths_pair_the_tree_with_the_local_file
    config = Nabu::Config.new(canonical_dir: "/r/canonical", db_dir: "/r/db", local_dir: "/r/local",
                              sources_path: "/r/config/sources", config_path: "/r/config/nabu.yml")
    assert_equal ["/r/config/postures", "/r/local/config/postures.yml"], config.postures_paths
  end

  def rules
    @rules ||= Nabu::LectRules.load(RULES_PATH)
  end

  def overrides
    @overrides ||= YAML.safe_load_file(OVERRIDES_PATH)["sources"]
  end

  # Passage-serving sources: kind "source" entries whose adapter serves
  # passages (dictionary/notes/language shelves resolve at their own
  # grains) — plus the local library shelf, which mints documents.
  def passage_slugs
    @passage_slugs ||= begin
      registry = Nabu::SourceRegistry.load(SOURCES_PATH)
      slugs = []
      registry.each_source do |entry|
        kind = entry.kind || "source"
        next unless kind == "source" || entry.slug == "local-library"

        klass = begin
          Object.const_get(entry.adapter_class_name)
        rescue NameError
          nil
        end
        slugs << entry.slug if entry.slug == "local-library" ||
                               (klass && klass.content_kind == :passages)
      end
      slugs
    end
  end

  # --- the lect layer: the P59-4 contract, unchanged through the move ---

  def test_every_passage_serving_source_has_a_lect_posture
    refute_nil postures, "config/postures/ must exist — it is the judgment record"
    coverage = postures.lect_coverage(rules: rules, overrides: overrides)
    missing = passage_slugs.reject { |slug| coverage.key?(slug) }
    assert_empty missing,
                 "sources with NO lect posture (machine or declared): #{missing.join(', ')} — " \
                 "run `nabu layer suggest <slug>`, then wire a rule/override or declare a row " \
                 "(identity is an honest answer) in config/postures/"
  end

  # --- the P61-1 sweep: every layer, every source — ARMED ----------------

  def test_every_passage_serving_source_declares_dating_places_and_script
    %w[dating places script].each do |layer|
      coverage = postures.layer_coverage(layer)
      missing = passage_slugs.reject { |slug| coverage.key?(slug) }
      assert_empty missing,
                   "sources with NO #{layer} posture: #{missing.join(', ')} — run " \
                   "`nabu layer suggest <slug>`, then declare (undatable/unplaced/implied " \
                   "are honest answers) in config/postures/"
    end
  end

  # P100-4: the kind axis joins the armed sweep — every
  # passage-serving source is either kind_map-ruled (machine
  # "classified") or declares its judgment (unclassified is an honest
  # answer; pending names its candidate).
  def test_every_passage_serving_source_has_a_kind_posture
    kinds = Nabu::Kinds.load(
      classes_path: File.expand_path("../config/kind_classes.yml", __dir__),
      map_path: File.expand_path("../config/kind_map.yml", __dir__)
    )
    coverage = postures.kind_coverage(ruled_slugs: kinds.sources)
    missing = passage_slugs.reject { |slug| coverage.key?(slug) }
    assert_empty missing,
                 "sources with NO kind posture (machine or declared): #{missing.join(', ')} — " \
                 "add a config/kind_map.yml rule or declare kind: {posture: unclassified} " \
                 "(honest) / pending (naming its candidate) in config/postures/"
  end

  def test_kind_declarations_never_shadow_kind_map_rules
    kinds = Nabu::Kinds.load(
      classes_path: File.expand_path("../config/kind_classes.yml", __dir__),
      map_path: File.expand_path("../config/kind_map.yml", __dir__)
    )
    assert_empty postures.kind_shadowing(ruled_slugs: kinds.sources),
                 "a declared kind row duplicates a kind_map rule — delete the declaration"
  end

  def test_lect_declarations_never_shadow_machine_postures
    assert_empty postures.shadowing(rules: rules, overrides: overrides),
                 "a declared lect row duplicates a rules/overrides posture — delete the " \
                 "declaration (machine files are the single source of truth)"
  end

  # --- every layer: vocabulary, real sources, pending discipline --------

  def test_declarations_use_each_layers_ruled_vocabulary_and_name_real_sources
    slugs = Nabu::SourceRegistry.load(SOURCES_PATH).then do |registry|
      list = []
      registry.each_source { |entry| list << entry.slug }
      list
    end
    postures.declarations.each do |declaration|
      vocabulary = Nabu::Postures::LAYERS.fetch(declaration.layer)
      assert_includes vocabulary, declaration.posture,
                      "#{declaration.slug}/#{declaration.layer}: unknown posture " \
                      "#{declaration.posture.inspect} (ruled set: #{vocabulary.join('/')})"
      assert_includes slugs, declaration.slug,
                      "#{declaration.slug}: declared but not in config/sources/ (a ghost row)"
    end
  end

  # The Austronesian cognate shelves' lect notes once claimed PAn/PMP
  # "land on" map:pro / poz:pro while nothing mapped them: a note may name
  # those stages as landing only when the dataset's varieties map does.
  def test_austronesian_shelf_notes_claim_no_proto_landing_the_varieties_map_lacks
    require "nabu/adapters/lexibank_datasets"
    { "acd" => Nabu::Adapters::Acd, "mcd" => Nabu::Adapters::Mcd, "tlopo" => Nabu::Adapters::Tlopo }
      .each do |slug, adapter|
        note = postures.declarations.find { |d| d.slug == slug && d.layer == "lect" }.note
        mapped = adapter::DATASET.varieties.values
        { "map-pro" => "map:pro", "poz-pro" => "poz:pro" }.each do |code, stage|
          next if mapped.include?(code)

          refute_match(/(land|ride)s? on #{Regexp.escape(stage)}|#{Regexp.escape(stage)}[^.;]*\(the 2026-11-13 sitting/,
                       note, "#{slug}: nothing maps #{code}, so the note may not say it lands on #{stage}")
        end
      end
  end

  def test_pending_rows_carry_the_candidate_as_a_note_on_every_layer
    postures.declarations.select { |d| d.posture == "pending" }.each do |declaration|
      refute_nil declaration.note,
                 "#{declaration.slug}/#{declaration.layer}: a pending posture must name its " \
                 "candidate — pending without a note is just a silence with paperwork"
    end
  end

  def test_unknown_layer_keys_are_refused_loudly
    Dir.mktmpdir do |dir|
      path = File.join(dir, "postures.yml")
      File.write(path, "sources:\n  gretil:\n    vibe: {posture: good}\n")
      error = assert_raises(Nabu::Error) { Nabu::Postures.load(path) }
      assert_match(/vibe/, error.message, "a typo'd layer key must never silently vanish")
    end
  end

  # --- the migration fact: the P59-4 record survived the move -----------

  def test_the_lect_migration_kept_the_p59_4_census
    lect = postures.declarations.select { |d| d.layer == "lect" }
    by_posture = lect.group_by(&:posture).transform_values(&:size)
    assert_equal 557, lect.size,
                 "the P59-4 declarations survive the move (61 at migration; itant retired P61-3," \
                 "oracc retired P62-2, etcsl/ccmh/freising/coptic-scriptorium retired P64-6, " \
                 "titus-avestan retired P66-1, osta+fornsvenska retired P77-r8, achemenet " \
                 "added-then-retired P77-r18→owner ruling 2026-08-18 — each when a machine grain took over: " \
                 "the shadowing rule, working; disco ADDED P77-4; P78 ADDED SEVEN — sillok+sjw+" \
                 "the goryeosa family three+viet-wikisource all codemap on the kanripo lzh " \
                 "precedent, ko-wikisource-mk identity okm; itkc ADDED P78-7 — codemap; " \
                 "corpus-corporum ADDED P80-1/2 — identity, the D57-f mixed-Latin class; ref " \
                 "ADDED P80-5 — pending on the de:early nabu-lects mint, the fornsvenska " \
                 "add-then-retire shape, RETIRED same phase — nabu-lects PR #5 merged and " \
                 "the ref-enhg rule machine-postures it; P80-6 ADDS the small-languages pack as identity — " \
                 "lo-congres/aranese bare oci, cv-sardinian bare srd, salom bare lad; " \
                 "bdcamoes ADDED P80-7 — identity por; ctilc ADDED P80-8 — identity cat; " \
                 "P81-r2 (owner-ruled 2026-08-21, nabu-lects PR #6) RETIRES lo-congres (oci-dialect rule) and " \
                 "aranese (oc/aranes override) — the add-then-retire shape again, 70→68; " \
                 "menota ADDED P82-1 — pending on the language-facet rule (nor/dan need " \
                 "registry decisions) — and cme ADDED P82-2 — identity enm (the aspr/iswoc " \
                 "germanic mold): 68→70; the 2026-08-24 ruling RETIRES menota (nabu-lects v1.1.0 minted " \
                 "no/da, the menota-dan rule + onw override machine-posture it): 70→69; " \
                 "eebo-tcp ADDED P83-1 — identity en, TRUE today; the en:early mint is " \
                 "APPROVED (nabu-lects PR #9, [1500, 1700]) and its date-band staging " \
                 "lands at the merge sweep, not here: 69→70; P84-7 ADDS " \
                 "corpus-oudnederlands (odt) + corpus-gysseling (dum) as identity: 70→72; " \
                 "dacon ADDED P88-A4 — pending on the nwc nabu-lects mint (P88-B3) — and " \
                 "classical-modern ADDED P88-A2 — codemap, the kanripo lzh precedent: 72→74; " \
                 "seal ADDED P89-3 — identity akk (a real anchor; the period-mixed OB/OA/MB " \
                 "refinement is a future date-band story): 74→75; titus-osco-umbrian ADDED " \
                 "P90-2 as pending on the xum mint, RETIRED TO IDENTITY at the same gate " \
                 "(the mint merged and reached canonical 2026-08-31 — the add-then-retire " \
                 "shape within ONE phase): 75→76; okhc ADDED P91-1 — codemap, the sillok " \
                 "lzh mold over the Korean label table: 76→77; dharma-khmer ADDED P92-1 as " \
                 "pending on the aggregated SEA nabu-lects mint (the titus-osco-umbrian " \
                 "xum shape — flips to identity when the mint reaches canonical): 77→78; " \
                 "P92-2 ADDS the three DHARMA siblings (campa/nusantara/pyu) on the same " \
                 "pending — the whole family flips together at the mint's merge: 78→81; " \
                 "P92-3 ADDS obi-burmese on the same mint (obr): 81→82; P92-4 ADDS " \
                 "dharma-javanese-texts (kaw/osn): 82→83; P92-5 ADDS ojw (kaw, the lexicon): " \
                 "83→84; the P92 GATE retires ALL SEVEN pendings to identity — v1.6.0 and the " \
                 "v1.6.1 first-sync census mint both merged and reached canonical 2026-09-02 " \
                 "(the xum add-then-retire shape at family scale, twice in one gate); " \
                 "dta ADDED P94-2 — identity de (the print corpus; date-band inference stages its pre-1650 " \
                 "tail via date-band INFERENCE, the document grain — no facet rule, so the " \
                 "declaration stays): 84→85; P95 ADDS FOUR — prilit (dates, the goo300k/imp " \
                 "sl-bands mold), diccas (identity ara), perseus-anglit (identity ang, the aspr " \
                 "mold), perseus-farsilit (identity fas, bare fa anchor): 85→89; " \
                 "scripta-bulgarica ADDED P107-8 — identity bul, declared whole-source " \
                 "coarse (the Old→Middle Bulgarian span; per-text chu-recension refinement " \
                 "a recorded future look): 89→90; iedc ADDED P107-2 — identity, eleven " \
                 "mapped ISO codes across the Islamicate-East belt: 90→91; P107-3 ADDS " \
                 "skjaervo-khotanese + shkz — identity: 91→93; P107-4/7 ADD atmo + " \
                 "altaica-shm — identity: 93→95; kouigenji ADDED P108-3 — pending on " \
                 "the jpn:emj mint (p108-japonic-stages), the titus-osco-umbrian " \
                 "shape: 95→96; kokubunken ADDED P108-4 — identity (jpn + ojp): 96→97; " \
                 "honkoku ADDED P108-5 — identity jpn honest-coarse: 97→98; " \
                 "westoldturkic ADDED P108-7 — identity trk collective: 98→99; " \
                 "P109 ADDS FOUR — hittite-glossed (identity hit), ndl-kotenseki (identity " \
                 "jpn, declared coarse), ja-wikisource (identity jpn+ojp; the era-band jpn " \
                 "staging is a NAMED candidate awaiting a ruling), zh-wikisource (codemap, " \
                 "the kanripo lzh precedent + bare zho for the Ming 總譯): 99→103; " \
                 "P110 completes the P108 add-then-retire — kouigenji (pending) and " \
                 "kokubunken (identity) RETIRED to the jpn → jpn:emj overrides " \
                 "(the p108-japonic-stages mint merged; the shadowing rule) and ADDS " \
                 "aclt (identity hlu, the hieroglyphic tradition): 103→102; " \
                 "titus-tocharian-a ADDED P114-1a — identity xto (a real anchor; " \
                 "the bilinguals' Sanskrit sub-lines ride bare san) and " \
                 "titus-pahlavi ADDED — identity pal, declared coarse (the titus " \
                 "family's grant-gated Middle Persian books): 102→104; " \
                 "titus-bactrian ADDED — identity xbc (a real anchor, declared coarse): 104→105; " \
                 "titus-manichaica ADDED — identity pal/xpr/sog/oui per lane (all real anchors): 105→106; " \
                 "titus-khotanese ADDED — identity kho (a real anchor, declared coarse): 106→107; " \
                 "titus-sogdian ADDED — identity sog per lane (script-coded lanes, declared coarse): 107→108; " \
                 "prague-bible-1488 ADDED P116-1 — pending on the cs:old mint (the aggregated " \
                 "Slavic nabu-lects package; no cs node exists yet): 108→109; korba ADDED " \
                 "P116-1 — pending on pl:mid date-band staging (same mint; no pl node): 109→110; " \
                 "the Slavic mint landing (2026-10-11) RETIRES prague-bible-1488 to the cs → cs:old " \
                 "override (the shadowing rule) and flips korba to identity (date-band inference " \
                 "stages it onto pl:mid, the dta shape — the declaration stays): 119→118; " \
                 "dharma-deccan ADDED P118-2 — pending on the tel/kan anchor mint (nothing " \
                 "Telugu or Kannada exists in nabu-lects; the dacon shape) and dharma-tamil " \
                 "ADDED P118-1 — pending on the same mint's tam node (the dharma-khmer " \
                 "shape): 127→129; " \
                 "P118-4 ADDS siddham (identity san, declared coarse) and dharma-mdt (PENDING " \
                 "on the tel/tam anchors of the aggregated Indic nabu-lects mint): 129→131; " \
                 "P118-3 ADDS kannada-texts + prakrit-texts as PENDING on the hub-side kan / " \
                 "pka mints (no node exists in nabu-lects): 131→133; " \
                 "the Indic registry package landing (merged 2026-10-11, canonical-synced " \
                 "2026-10-12) RETIRES all five P118 pendings to identity — te/kn/pka minted, " \
                 "ta re-parented, the tam/tel/kan codemap rows live (the add-then-retire " \
                 "shape, five at once); titus-tocharian-b ADDED — identity txb (a real " \
                 "anchor; the login-gated B corpus on the titus-tocharian-a family) and " \
                 "ban-wikisource ADDED P120-2 — pending on the ban/sas nodes of the " \
                 "nabu-lects mint (kaw resolves on the held node): 133→135; " \
                 "P120-3 ADDS gu/ms/th-wikisource as PENDING on the hub-side gu/ms/th " \
                 "anchor mints (no Gujarati, Malay or Tai node exists): 135→138; " \
                 "the SEA/Gujarat package landing (merged + canonical-synced 2026-10-12) " \
                 "RETIRES all four P120 pendings to identity — the add-then-retire shape " \
                 "at family scale, count unchanged at 138; the same sitting's ruling lands " \
                 "the bg-charter-recension facet rule, so bg-wikisource's lect declaration " \
                 "retires under the shadowing rule: 138→137; " \
                 "tamilex ADDED P121-3 — identity ta (tam-Latn through the held codemap row; " \
                 "no Tamil stage exists, declared coarse): 137→138; " \
                 "sii-clean ADDED P122-3 — identity (tam/san/tel/kan -Latn on the held " \
                 "dharma-family codemap rows): 138→139; " \
                 "madurai ADDED P122-3 — identity ta (Tamil-script tam through the held " \
                 "codemap row, declared coarse — the tamilex shape): 139→140; " \
                 "shabados ADDED P122-3 — PENDING on the aggregated nabu-lects mint (no pa " \
                 "anchor, no guru script row, no bra-Guru/fas-Guru codemap rows exist): 140→141; " \
                 "bu-ajami ADDED P124-1 — PENDING on the aggregated nabu-lects Africa mint (no " \
                 "ha/mnk/fuf/wo node exists): 141→142; africa-pd ADDED P124-1 — PENDING on the " \
                 "same mint's sw anchor (Velten's reader; the other nine works claim real " \
                 "prose-language anchors): 142→143; old-nubian-ud ADDED P125 — PENDING on the " \
                 "nabu-lects Old Nubian package (the nub family + onw anchor; nothing Nubian " \
                 "exists in the canonical registry yet): 143→144; stgall-priscian ADDED P126 — " \
                 "dates (every page dated 850–851: lat pages stage to lat:med, the bare sga " \
                 "node stays sga — the corph shape): 144→145; ig-cyprus ADDED P130 — PENDING on " \
                 "the aggregated nabu-lects mint (an ecy anchor + a Cypriot-Greek grc stage): " \
                 "145→146; damos ADDED P130 — identity gmy: 146→147; ig-cyprus + ociana added " \
                 "and MACHINE-POSTURED the same day (the mint merged + canonical-synced, then " \
                 "the ociana-script facet rule and the ig-cyprus grc override shadow both " \
                 "declarations): 147→148→146; senie ADDED — PENDING on the aggregated " \
                 "Baltic–Finnic–Basque nabu-lects package (no lv anchor exists): 146→147; " \
                 "bim-sahcoba ADDED — PENDING on the same package's eu anchor + stages: 147→148; " \
                 "vks ADDED — PENDING on the same package's fi anchor + fi:old: 148→149; " \
                 "lasla ADDED — PENDING on a lat:cla approximation override (the perseus-latin " \
                 "shape — a corpus-level reading of Plautus-to-Juvenal Latin, not the corpus's " \
                 "own definition, so it waits on a ruling): 149→150; " \
                 "gretil-legacy ADDED — identity, per-file pka/pra/awa/bra/mar tags on held " \
                 "nodes (pra declared coarse; the Malayalam file quarantines pending the ml " \
                 "mint): 150→151; " \
                 "obimd ADDED — codemap och → zho:old (the oracle bones, Old Chinese's " \
                 "earliest stratum; no Shang stage minted): 151→152; lotsawa-house ADDED — " \
                 "identity xct (the Tibetan pages, declared coarse) + the translation " \
                 "languages: 152→153; " \
                 "vakk ADDED — dates (et:old by date band; the et anchor + stage already " \
                 "canonical): 153→154; " \
                 "P140 ADDS te/cy/jv/su/br-wikisource as PENDING on the phase's aggregated " \
                 "nabu-lects package (te:cls, cy:emod, the jv/su anchors, the jav/sun/bre aliases): 154→159; " \
                 "wilkens-oui ADDED — identity oui (the Old Uyghur dictionary; a real anchor, " \
                 "no stages): 159→160; " \
                 "sigla ADDED — PENDING on a lab (Linear A) anchor + the lina script row " \
                 "(nothing Linear A exists in nabu-lects): 160→161; " \
                 "the P140 cone package landing (merged + canonical-synced 2026-10-22) RETIRES " \
                 "te-wikisource to the te:cls override (the shadowing rule) and flips " \
                 "cy to dates, jv/su/br to codemap: 161→160; " \
                 "memis ADDED — dates (medieval-to-new Latin inscriptions banded by their " \
                 "own origDate; the edr precedent): 160→161; " \
                 "extrabiblical ADDED (same phase) — PENDING on an obm (Moabite) anchor, an Iron Age " \
                 "epigraphic hbo stage and the contested Deir Alla ruling: 161→162; " \
                 "tipitaka-lk ADDED — identity (pli roots + si translation siblings): 162→163; " \
                 "the Iron Age Hebrew package landing (nabu-lects obm + hbo:epi, merged + " \
                 "canonical-synced 2026-10-27) RETIRES extrabiblical — the Mesha Stele's obm " \
                 "resolves to its anchor and the extrabiblical-book facet rule stages the rest " \
                 "(the shadowing rule; Balaam and the Qumran scrolls deliberately bare): 163→162; " \
                 "corpus-oudfries ADDED — identity ofs (a real anchor; the East/West Old " \
                 "Frisian split rides the dialect facet, unstaged): 162→163; " \
                 "the South Asia / Greek-dialect package landing (nabu-lects grc att/ion/dor/aeo, " \
                 "canonical-synced 2026-10-27) RETIRES glaux — the glaux-dialect-* compose rules " \
                 "refine its date-banded stages onto the dialect varieties (the shadowing rule): 162→161; " \
                 "the same package's sinh script row RETIRES tipitaka-lk — the pli → pli~sinh " \
                 "override claims the Pāli's Sinhala surface (the shadowing rule): 161→160; " \
                 "menotec RETIRES — the menotec-treebank facet rule places the six Norwegian " \
                 "codices on no:old and the Codex Regius on isl:old (the shadowing rule): 161→160; " \
                 "theatre-classique ADDED — identity fra (the fr anchor through the held codemap " \
                 "row; fr carries no stages, declared coarse): 160→161; " \
                 "jaschke-1881 ADDED P150 — identity eng (the reference-shelf posture: a " \
                 "dictionary ABOUT Tibetan, object_language xct in metadata): 161→162; " \
                 "lzh-collection ADDED — codemap lzh → zho/lit (the kanripo precedent): 162→163; " \
                 "ppchy ADDED P152 — PENDING on a yi (Yiddish) anchor (nothing Yiddish exists in " \
                 "nabu-lects; the West/East dialect facet waits on the mint): 163→164; " \
                 "cgpg ADDED P153 — dates (the per-volume century labels band 25 of 33 volumes " \
                 "into grc:byz): 164→165; " \
                 "ganjoor ADDED P153 — identity fas (codemap → the bare fa anchor; the registry " \
                 "holds no Persian stages) + ara for the Arabic sections: 165→166; " \
                 "comenius ADDED P153 — dates (cs stages to cs:mid by the 1619–1660 title-page " \
                 "dates; the Dutch Bazuine bare nl): 166→167; " \
                 "paramara ADDED P153 — identity san (the siddham posture, declared coarse): 167→168; " \
                 "etcbc-syriac ADDED P153 — identity syc (the peshitta posture; etcbc-targum is " \
                 "machine-postured by its arc → arc:mid/jud override, no declaration): 168→169; " \
                 "typikon-bible ADDED P153 — PENDING on a nabu-lects Romanian package (a ro anchor + " \
                 "an Old Romanian stage; nothing Romanian exists in the registry): 169→170; " \
                 "hexapla ADDED P153 — identity per column (grc/hbo/lat, the Secunda hbo-Grek): " \
                 "170→171; " \
                 "bdrc-transcriptions ADDED P153 — identity xct (the derge/lotsawa precedent, " \
                 "declared coarse): 171→172; " \
                 "baley-manuscripts ADDED P153 — codemap och → zho:old (the obimd precedent; the " \
                 "Western Han witnesses declared coarse): 172→173; " \
                 "aio ADDED P154 — dates (the Greek docs band by the page Date field into " \
                 "grc:cla/grc:koi; the -en translations bare eng): 173→174; " \
                 "the Pacific/Vietnamese–Tai/Mongolic/Tangut/Yiddish + Romanian registry mint " \
                 "(merged + canonical-synced 2026-11-02) RETIRES ppchy (the yi → yi~latn override " \
                 "and the ppchy-dialect compose rules) and typikon-bible (the ron-Cyrl → " \
                 "ro:old~cyrl override) — the add-then-retire shape, the shadowing rule: 174→172; " \
                 "ebible-pacific ADDED P154 — codemap (cha → ch; haw/pon identity on the mint's " \
                 "anchors): 172→173; " \
                 "osbct ADDED P154 — identity pli (the suttacentral posture, roman-script Pāḷi): 173→174; " \
                 "tianyige ADDED P154 — codemap lzh → zho/lit (the kanripo precedent): 174→175; " \
                 "suda-translations ADDED P154 — identity en (the SOL's modern English " \
                 "translations; the Greek is the First1K witness's claim): 175→176; " \
                 "hmml-reading-room ADDED P154 — identity (syc/gez/amh/ara/ara-Syrc per incipit, " \
                 "declared coarse): 176→177; " \
                 "pta ADDED P154 — dates (the per-work dct:created spans band the patristic editions " \
                 "into grc:koi / grc:byz, the cgpg shape): 177→178; grand-tour ADDED P155 — identity de " \
                 "(1652–1702 German, past de:early's 1650 — the dta precedent keeps it bare): 178→179; " \
                 "evans-tcp + ecco-tcp ADDED P155 — identity en (the eebo-tcp posture; en:early " \
                 "date-bands the pre-1700 Evans prints, the late-modern re-pin follows its mint): 179→181; " \
                 "armepic ADDED — PENDING bare xcl (the date-band axm staging of the Artsakh " \
                 "inscriptions is a named candidate awaiting a ruling): 181→182; " \
                 "wenhai ADDED P156 — identity txg (the Tangut rhyme dictionary; a real anchor, " \
                 "no stages): 182→183; " \
                 "the 2026-11-04 ruling RETIRES armepic — the xcl override pins the corpus to " \
                 "grabar (the editors' own description; no date-band axm staging; the " \
                 "shadowing rule): 183→182; " \
                 "glt ADDED — PENDING bare grc (a grc → grc:byz approximation override, the " \
                 "lasla shape: Byzantine liturgical Greek with post-Byzantine services in the " \
                 "same register — a corpus-level reading awaiting a ruling): 182→183; " \
                 "cantus ADDED — identity lat (the chant inventories' liturgical Latin; lat/ecc and a " \
                 "witness-date staging are named candidates, declared coarse): 183→184; " \
                 "divinum-officium ADDED — PENDING bare lat (the stageless lat/ecc Ecclesiastical " \
                 "Latin register is a named candidate awaiting a ruling): 184→185; " \
                 "divinum-officium RETIRED same phase — the lat → lat/ecc override machine-postures " \
                 "it (the gregobase row set the stageless-register precedent in the same wave; " \
                 "the add-then-retire shape): 185→184; " \
                 "glt + lasla RETIRED — their pending candidates adopted as the grc → grc:byz and " \
                 "lat → lat:cla approximation overrides (the perseus-latin shape; the shadowing " \
                 "rule): 184→182; " \
                 "ganjoor RETIRES — the ganjoor-poet facet rule completes the fa:early/fa:cls " \
                 "staging the date band began (the shadowing rule): 182→181; " \
                 "statutes-realm ADDED P160-7 — dates (en stages to en:early / en:late by the " \
                 "acts' session envelopes): 181→182; socinian-letters ADDED P160 — dates (the " \
                 "six letter languages staged by the sent-date band): 182→183; noscemus ADDED " \
                 "P160 — dates (bare lat; date-band inference stages the imprint years onto " \
                 "lat:ren / lat:new, the memis shape): 183→184; " \
                 "leme ADDED P160 — identity, per-entry headword languages (English shelves bare en: " \
                 "the shelf-grain ladder cannot date-band, and a source-wide en:early row would " \
                 "mislabel the 1700–1755 lexicons): 184→185; leme MOVES identity → dates — the " \
                 "shelf-grain date-band rule stages its English shelves by their own lexicon_year " \
                 "(en:early / en:late), the other shelf languages identity: dates 28→29, identity 136→135; " \
                 "formulae-open ADDED P164 — dates (bare lat; date-band inference stages the charters' " \
                 "own dateline envelopes onto lat:med, the memis shape): 185→186; " \
                 "llct1 ADDED P164 — dates (bare lat; every charter's own year 714–869 date-bands " \
                 "onto lat:med): 186→187; " \
                 "mongolic-pd ADDED P164 — identity, the reference-shelf posture (rus/eng/fra/deu " \
                 "prose; mnc/cmg/xwo ride object_language): 187→188; " \
                 "shiratori-shm ADDED P164 — identity, xng document + per-koma script-mix claims " \
                 "(jpn/lzh/zho/eng, all real anchors): 188→189; " \
                 "mnc-wikisource ADDED P164 — identity, bare mnc (script and romanization alike) " \
                 "+ the works' lzh/zho Chinese layers: 189→190; " \
                 "blbooks ADDED P165 — identity (Language_1 onto en/fr/lat/it/de/es/nl; bare by " \
                 "the edition-class exclusion): 190→191; " \
                 "dbnl ADDED P165 — identity, the header langUsage per title (nld/lat/fra…; Dutch " \
                 "dated by 1500 claimed dum; nl carries no stages): 191→192; " \
                 "nb-no ADDED P165 — codemap, the item record's own MARC codes (edition-class " \
                 "prints never date-stage): 192→193; " \
                 "wellcome ADDED P165 — identity, each volume's first MARC code mapped to 639-3 " \
                 "(edition-class print years never stage): 193→194; titus-old-prussian ADDED — " \
                 "identity prg (a real anchor, declared coarse; the German lanes mint no passages): 194→195; " \
                 "cllg-sc ADDED — identity grc + lat " \
                 "(the Apostolic-Fathers-to-Cabasilas span, 7 of 368 works dated): 195→196; " \
                 "cllg-freed ADDED — dates (the TLG canon's century datings band the works onto " \
                 "grc:hom/cla/koi/byz): 196→197; " \
                 "cantus RETIRED — the lat → lat/ecc override machine-postures it (ruled 2026-11-12, " \
                 "the gregobase stageless-register precedent; the shadowing rule): 197→196; " \
                 "titus-old-frisian ADDED — identity ofs (the bare " \
                 "Old Frisian anchor; the East/West split stays registry prose): 196→197; " \
                 "delpher-newspapers ADDED — dates (dc:language per issue; the French gazettes " \
                 "band onto fr:cls by issue date, Dutch bare — nl has no stages): 197→198; " \
                 "pleias-french-books ADDED — identity fra (edition-class print years never " \
                 "stage; the print-year staging is an escalated ruling): 198→199; " \
                 "the lexibank-cldf wave 1 ADDS eight dictionary shelves — acd/dyenindoeuropean/" \
                 "mcd/saenkoromance/sagartst/tlopo/uralex identity on their family anchors " \
                 "(map/ine/poz-mic/roa/sit/poz-oce/urj), csd PENDING on a sio anchor mint: 199→207; " \
                 "the big registry sitting (nabu-lects PR #48, merged + canonical-synced 2026-11-13) " \
                 "RETIRES csd's pending to identity (sio + sio:pro minted — the add-then-retire shape) " \
                 "and RETIRES westoldturkic's declaration (the WOT/EAH/LAH overrides machine-posture " \
                 "it; the shadowing rule): 207→206; " \
                 "jv-wikisource's declaration RETIRED (the jv~java repair's jav-Java → jv~latn " \
                 "override machine-postures it; the shadowing rule): 206→205; " \
                 "dtucph-sp ADDED — PENDING on an smp (Samaritan Hebrew) anchor under hbo (nothing " \
                 "Samaritan-Hebrew exists in nabu-lects; bare hbo held meanwhile): 205→206; " \
                 "pgp-geniza ADDED — PENDING on the jrb (Judeo-Arabic) anchor mint (no node exists; " \
                 "the Hebrew/Aramaic/Arabic tags ride bare held codes): 206→207; " \
                 "the Hebrew-wave registry package (nabu-lects PR #50, merged + canonical-synced " \
                 "2026-11-17) RETIRES dtucph-sp's declaration (the hbo → smp override " \
                 "machine-postures it; the shadowing rule, the add-then-retire shape) and " \
                 "flips pgp-geniza's pending to identity (the jrb anchor landed): 207→206; " \
                 "niupepa ADDED — codemap mri → mi (the ebible-pacific cha → ch precedent; mi carries " \
                 "no stages, declared coarse): 206→207; " \
                 "etcbc-syrnt ADDED — identity syc (the Syriac New Testament; the peshitta / etcbc-syriac " \
                 "posture): 207→208; " \
                 "syriac-htr-gt ADDED — identity syc (the Vienna HTR Winter School ground truth of two Syriac " \
                 "NT manuscripts; the peshitta posture): 208→209; " \
                 "digar-corpora ADDED — identity et (the DIGAR book corpus; edition-class print " \
                 "years never stage, the blbooks posture): 209→210; " \
                 "the lexibank-cldf wave 2 (nc) ADDS three dictionary shelves — kitchensemitic " \
                 "identity sem, peirosst and zhangrgyalrong identity sit: 210→213; " \
                 "pcmep ADDED — PENDING bare enm (date-band enm stages on the corpus's own " \
                 "Helsinki/PPCME2 periodization are the named candidate; no enm stage exists): 213→214; " \
                 "hrcak-marulana ADDED — identity, per-PDF 639-2 codes (hrv/lat/ita/eng…; the Latin " \
                 "declared coarse, no lat:ren rule source-wide): 214→215; " \
                 "med-headwords ADDED — identity enm (the MED editors' headword list; a dictionary " \
                 "shelf carrying no per-entry date or dialect): 215→216; " \
                 "dbbe ADDED — dates (the occurrences' copying dates band into grc:byz; the " \
                 "undated types stay bare grc): 216→217; " \
                 "dio-epidoc ADDED — dates (the DI inscriptions' lat/deu stage by their own origDate " \
                 "band, the memis shape; gml bare, no stages): 217→218; " \
                 "hab-edoc ADDED — identity, the per-edition codes of HabEdoc::EDITIONS (lat/de/gml/it/" \
                 "fr/grc; edition-class print years never stage): 218→219; " \
                 "wiktionary-trk-oat ADDED — PENDING bare trk-oat (Wiktionary's Old Anatolian " \
                 "Turkish code; the candidate is a codemap row onto ota's early edge or an " \
                 "early-Ottoman stage): 219→220; " \
                 "turkic-pd ADDED — identity, the reference-shelf posture (lat/fra/deu prose; " \
                 "qwm/otk/xqa ride object_language): 220→221; " \
                 "savelyevturkic and robbeetstriangulation ADDED — pending on the qwm (Cuman) " \
                 "nabu-lects mint, both shelves' Codex Cumanicus rows; trk / tut identity " \
                 "otherwise: 221→223; " \
                 "tr-wikisource ADDED — identity otk (the Orkhon inscriptions' runiform lines, the " \
                 "Old Turkic anchor; the Turkish translation an annotation layer): 223→224; " \
                 "makhzan ADDED — identity ota (the OpenITI MAKHZAN Ottoman manuscripts, copied " \
                 "1438–1869 inside the stageless ota band): 224→225; " \
                 "the Turkic registry package (canonical-synced 2026-11-28: trk-kip/trk-kcu/qwm/kdr/zkh, " \
                 "ota:old + its trk-oat codemap row) flips savelyevturkic to identity (qwm live) and " \
                 "wiktionary-trk-oat to codemap (trk-oat → ota:old), and RETIRES robbeetstriangulation's " \
                 "declaration (the okm → okm:lmk override machine-postures it; the shadowing rule): 225→224; " \
                 "pcmep RETIRES — the pcmep-period facet rule stages its M1/M2/M3 bands onto the " \
                 "registry's enm:m1–m3 (the shadowing rule): 224→223; " \
                 "edcs ADDED — dates (the SDAM EDCS dump's lat/grc inscriptions stage by their own " \
                 "dating envelope, the edh/edr shape): 223→224; " \
                 "ottoman-ocr ADDED — dates ota (the OttomanOCR-search printed books, composed " \
                 "1477–1910; the Kanunname falls in ota:old, the rest stay on the bare anchor): 224→225; " \
                 "e-rara ADDED — identity (the pre-1800 Swiss-held Latin/Greek prints claim their " \
                 "record's first language code; edition-class print years never stage): 225→226; " \
                 "edb ADDED — dates (the Christian inscriptions of Rome, lat/grc staged by their own " \
                 "origDate envelope, the edh/edr/edcs shape): 226→227; " \
                 "ircyr, irt, usep, ashli ADDED — dates (the epidoc-inscription family: Greek and Latin " \
                 "inscriptions stage by their own origDate envelope, the edh/edr shape; Punic, Etruscan, " \
                 "Phoenician and Aramaic ride their bare anchors): 227→231; " \
                 "icepahc ADDED — dates (the native Icelandic Parsed Historical Corpus: isl staged " \
                 "onto isl:old/mid/mod by each text's file-name year; the 1350 seam texts stay bare): 231→232; " \
                 "ycoe + ycoep ADDED — identity ang (the York parsed corpora of Old English prose and " \
                 "verse; the registry holds no Old English stage or dialect node): 232→234; " \
                 "rea ADDED — identity (goh/osx, the texts' own language labels; no Old High German " \
                 "dialect or stage node exists to stage finer): 234→235; " \
                 "wulfila ADDED — identity got (the Gothic Bible; the registry's got node carries no stages): " \
                 "235→236; saga-corpus ADDED — identity isl (the sagas in modernized spelling, dated only by " \
                 "their editions' imprint years, which never stage): 236→237; " \
                 "ipchg ADDED — dates (the period directory's gmh/de claim; de staged onto " \
                 "de:early/de:new by each text's file-name year, the seam and post-1900 texts bare): " \
                 "237→238; paths-colophons ADDED — identity cop (the PAThs colophons; upstream marks " \
                 "no dialect, the four wholly Greek colophons bare grc): 238→239; drat ADDED — identity " \
                 "(each item's first-listed language on held anchors: grc/cop/egy-Egyd/egy/lat): 239→240; " \
                 "rea + ycoe RETIRED — the registry gained the Old High German and Old English stages and " \
                 "dialects and facet rules now stage both (the shadowing rule): 240→238; mqdq ADDED — " \
                 "dates (Musisque Deoque's Latin verse staged by its era-class envelope onto lat:cla / " \
                 "lat:late; the Republican and 6th–7th-century classes straddle bands and stay bare): 238→239; " \
                 "adl ADDED — identity (the Archive of Danish Literature's FRI volumes, bare da: modern " \
                 "Danish by authors born 1731–1912, past the da:old band): 239→240; farpahc ADDED — " \
                 "PENDING bare fao (the Faroese Parsed Historical Corpus; no Faroese node exists in " \
                 "nabu-lects — the candidate is a fao anchor with the fo codemap alias): 240→241; " \
                 "sks ADDED — identity (Søren Kierkegaards Skrifter, bare da: Kierkegaard's Danish of " \
                 "1829–1855, past the da:old band): 241→242; nysvenska ADDED — " \
                 "dates (sv staged onto sv:old / sv:early by each text's own dating, post-1732 texts " \
                 "bare); sdhk is override-postured (its de → gmw row; the shadowing rule): 242→243; " \
                 "memo ADDED — identity " \
                 "(the MeMo novels 1870–1899, bare da on the card's own claim; the Norwegian authors' " \
                 "written Danish norm declared coarse, nationality a facet): 243→244; ibsen-skrifter " \
                 "ADDED — PENDING bare da-no (Henrik Ibsens skrifter, the edition's own tag for " \
                 "Dano-Norwegian; no Dano-Norwegian node exists in nabu-lects — the candidate is a " \
                 "nb:dano stage with the da-no codemap row): 244→245; bokselskap ADDED — " \
                 "pending (nor on every edition; the nb/nn standards and a per-edition language-form " \
                 "claim are the candidates — nothing upstream names one): 245→246; kaufman-pmed " \
                 "ADDED — PENDING bare myn (the Preliminary Mayan Etymological Dictionary; no Mayan " \
                 "node exists in nabu-lects — the candidate is the myn family package): 246→247; " \
                 "manx-texts ADDED — pending (bare gv; no Manx node exists in nabu-lects — the candidate " \
                 "is a gv anchor under mga with the glv codemap alias): 247→248; " \
                 "belgu ADDED — identity (bare otk on every find of the Belgü runic catalogue): 248→249; " \
                 "rkts-kanjur ADDED — identity xct (the Lhasa and Lithang Kanjur, the derge-kangyur " \
                 "posture): 249→250; " \
                 "ambuda ADDED — identity (san-Deva, Ambuda's Sanskrit library; no stage field upstream, " \
                 "the Prakrit speeches bare pra): 250→251; " \
                 "oic-htr ADDED — identity non (the OICEN HTR manuscripts; \"Old Icelandic/Norse\" is the " \
                 "deposit's whole claim, the Norwegian codices among them declared coarse): 251→252; " \
                 "calfa-inscriptions ADDED — identity (the Divan inscriptions, bare xcl: the learned " \
                 "written register at corpus grain, the armepic reading): 252→253; " \
                 "comma ADDED — dates (CoMMA HTR: lat staged by the witness date band, French emitted " \
                 "fro/frm by the same date): 253→254; " \
                 "birchbark ADDED — pending (bare orv on the gramoty.ru letters; an Old Novgorodian " \
                 "dialect node under orv and a region rule are the candidates): 254→255; " \
                 "nrich-geumseokmun ADDED — codemap lzh → zho/lit (the sillok mold: the Korean " \
                 "inscriptions' readings; their Hangul lines and the -ko translations ko): 255→256; " \
                 "theot ADDED — identity gez (THEOT's Ethiopic OT manuscript transcriptions; the registry " \
                 "node, no stages): 256→257; " \
                 "arak29-bible ADDED — identity xcl (the Classical Armenian Bible, the registry's founding " \
                 "text for xcl): 257→258; " \
                 "dsbc ADDED — pending (san-Latn on every text; a Buddhist Hybrid Sanskrit node and a " \
                 "per-text language-form claim are the candidates — nothing upstream names one): 258→259; " \
                 "birchbark RETIRED — the orv-birchbark-novgorod rule machine-postures it once the " \
                 "registry carries orv/novg (the shadowing rule): 259→258; " \
                 "gne dictionary shelves ADD four — pwg/pw/ap90 identity san (whole-language dictionaries, " \
                 "Vedic-to-classical scope, bare anchor), bhsd PENDING on the Buddhist Hybrid Sanskrit " \
                 "node (the dsbc candidate); gra is machine-postured by its san → san:ved override (no " \
                 "declaration): 258→259; " \
                 "gne dictionary shelves ADD four — pwg/pw/ap90 identity san (whole-language dictionaries, " \
                 "Vedic-to-classical scope, bare anchor), bhsd PENDING on the Buddhist Hybrid Sanskrit " \
                 "node (the dsbc candidate); gra is machine-postured by its san → san:ved override (no " \
                 "declaration): 259→263; the Sanskrit–Sanskrit pair skd/vcp ADDED — identity san: 259→260; " \
                 "wiktionary-la ADDED — identity lat (every period of Latin under one code): 290→291; " \
                 "bartholomae ADDED — identity (ave and peo per entry; the Gathic/Young split per article): 291→292; " \
                 "mhdbdb ADDED — identity gmh (every text's own langUsage; no de:early stage claimed): 300→301; " \
                 "bokselskap RETIRED — its lat → lat/ecc override (the two Nidaros liturgical books) " \
                 "machine-postures it (the shadowing rule); the nor editions stay bare no: 301→300; " \
                 "dfhg ADDED — dates (the Greek historians staged by each volume's stated span): 300→301; " \
                 "cuc RETIRED — its override row stages akk on akk:mb/peri and machine-postures it " \
                 "(the shadowing rule): 301→300; dge, pomic, pts-ped and the two Latin WordNets ADDED — " \
                 "identity (grc; sga/mga by the registry bands; pli; lat): 300→305; latinnow ADDED — " \
                 "pending on the Palaeohispanic anchors (xib/xce/txr/xls, xaq): 305→306; doec ADDED — " \
                 "identity (bare ang, the York corpora's posture): 306→307; mam, stepbible-tahot (hbo, the arc " \
                 "verses by range — the oshb/bhsa stance) and betamasaheft-manuscripts (gez/amh per " \
                 "quotation) ADDED — identity: 307→310; latinnow leaves " \
                 "pending for dates — the registry gained the Palaeohispanic anchors: 310; glossga ADDED — " \
                 "identity (grc, the Graeco-Arabic glossary's headword language): 310→311; " \
                 "old-serbian-diac (pending), pvl-collation, cab-corpus and openampd " \
                 "(identity) ADDED: 311→315; titus-manichaica (pal → pal/man), eebo-tcp (roa → xno) " \
                 "and old-serbian-diac (srp → sr:old) RETIRE — their override rows machine-posture " \
                 "them, the registry having minted the nodes 2026-12-21: 315→312; lnb-newspapers " \
                 "ADDED — dates (de, staged de:new by the issues' years): 312→313; dacon (identity) " \
                 "RETIRES — the dacon-newar-* rules place its texts on the Newar ladder the registry " \
                 "minted 2026-12-23: 313→312; " \
                 "bl-syriac-manuscripts ADDED — identity (syc and ara-Syrc per quotation): 312→313; kw-wikisource " \
                 "ADDED — identity per work (oco/cnx/kw, the registry's Cornish nodes): 313→314; okinawa-go-jiten " \
                 "ADDED — identity ryu (the Shuri dictionary of 1963, bare Okinawan anchor): 314→315; ecg ADDED — " \
                 "dates (Georgian/Armenian by the registry bands, the rest staged by date): 315→316; " \
                 "mitra-parallel ADDED — codemap (lzh → zho/lit; san and xct bare): 316→317; kytexts (yux), " \
                 "nivkh-corpus (niv) and leeainu (ain; Sakhalin rows → ain-sak) ADDED — identity — and " \
                 "northperulex ADDED — pending on a South American package (sai + the isolate anchors): " \
                 "317→321; forty-six Wiktionary " \
                 "shelves ADDED (Ethiopic, Sabaic, Old Khmer, Irish, Welsh, six reconstruction rungs, the " \
                 "isolates and the Uralic languages) — 31 identity, 15 codemap: 321→367; vnsk ADDED — " \
                 "dates (fi, staged fi:emod by the texts' years): 367→368; agricola ADDED — " \
                 "dates (fi, staged fi:old by the works' years): 368→369; skvr ADDED — identity " \
                 "(the place key sets krl/olo/lud/vep/fi, Ingria urj-fin declared coarse) and erab ADDED — " \
                 "codemap (et, the South Estonian parishes vro → et/vro): 369→371; liv4ever " \
                 "ADDED — identity (bare liv): 371→372; giellalt-corpus ADDED — identity (each file's own " \
                 "Sámi, Meänkieli or Kven anchor): 372→373; hgds ADDED — dates " \
                 "(hu, staged hu:old/hu:mid by the codices' dates): 373→374; omagyar ADDED — dates " \
                 "(hu, the minor texts, letters and New Testaments by their dates): 374→375; " \
                 "inel-kamas ADDED — identity xas (the Kamas corpus, one language): 375→376; " \
                 "inel-enets ADDED — identity enf/enh per text (the coma's own codes): 376→377; " \
                 "inel-nganasan ADDED — identity nio (dialects stay a facet): 377→378; " \
                 "paasonen-mw, mordvin-folk-poetry and erzya-nt-1821 ADDED — identity (myv, mdf and the " \
                 "Mordvin group where a volume marks neither): 378→381; lnb-newspapers RETIRED — its " \
                 "de → de/balt override (Baltic German, staged by each issue's year) machine-postures " \
                 "it, the registry having minted the variety 2026-12-23 (the shadowing rule): 381→380; " \
                 "cab-manuscripts RETIRED — its Pazand row in config/lect_overrides.yml " \
                 "machine-postures it: 380→379; classical-tibetan ADDED — identity xct (the soas-tibetan " \
                 "ruling, all five texts): 379→380; " \
                 "mcvf-ppchf ADDED — identity (fro/frm per text by the " \
                 "registry band of its file-name date): 380→381; " \
                 "freem ADDED — identity (fra, frm for the 15th-century " \
                 "prints): 381→382; " \
                 "bialek-annals ADDED — identity otb: 382→383; " \
                 "seven Uralic Wiktionary shelves ADDED (Livvi, " \
                 "Komi-Permyak, South and Ume Sámi, Hill Mari, Nganasan — identity; Central Mansi — " \
                 "codemap): 383→390; " \
                 "hachidaishu ADDED — dates (jpn, the eight " \
                 "anthologies staged by their compilation envelopes through the date band): 390→391; " \
                 "etrulab ADDED — identity (ett, lat for the Latin epitaphs): 391→392; " \
                 "linear-a-accounting ADDED — identity eng (the edition's English records): 392→393; " \
                 "llyfr-ancr ADDED — identity wlm: 393→394; " \
                 "gutorglyn ADDED — identity wlm: 394→395; " \
                 "meroitic-griffith ADDED — identity xmr: 395→396; " \
                 "engishiki ADDED — codemap (kanbun, lzh → zho/lit): 396→397; " \
                 "titus-old-church-slavonic ADDED — identity chu (the Kiev and Prague leaves): 397→398; " \
                 "alim ADDED — dates (bare lat; the charters' years, the works' centuries → lat:med): 398→399; " \
                 "marcion-crum ADDED — identity cop (Crum's dialect sigla mined per entry): 399→400; " \
                 "jenner-khmer ADDED — identity okz (the two books split the period by shelf): 400→401; " \
                 "twelve Wiktionary shelves ADDED (Middle Mongol, Phoenician, Punic, Bactrian, " \
                 "Luwian, Classical Mandaic, Parthian, Lycian, Sogdian, Khotanese, Polabian, " \
                 "Slovincian — identity): 401→413; " \
                 "kw-wikisource RETIRED (machine-postured by the kw → kw:late override): 413→412; " \
                 "nivkh-corpus RETIRED (machine-postured by the niv-dialect rule): 412→411; " \
                 "hmml-reading-room RETIRED (machine-postured by its ota-Syrc / tr-Syrc " \
                 "override rows): 411→410; " \
                 "bl-syriac-manuscripts RETIRED (machine-postured by its ota-Syrc override row): 410→409; " \
                 "cremma-medieval ADDED — dates (fro for the 13th–14th-c. manuscripts, frm for the " \
                 "15th, by the README's century per manuscript): 409→410; " \
                 "corpus-thomisticum ADDED — dates (bare lat; Thomas's lifetime → lat:med): 410→411; " \
                 "celt ADDED — dates (the Irish anchor per header; la/en/fr banded by the dates): 411→412; " \
                 "rhyddiaith ADDED — identity wlm: 412→413; " \
                 "koenigsfelden ADDED — dates (lat staged by each charter's date; the German gmh before 1350, " \
                 "else de staged onto de:early): 413→414; " \
                 "four HTRomance sets ADDED — dates (htromance-french fro/frm by century, htromance-latin " \
                 "bare lat, htromance-spain osp/es/ca/an and htromance-italian it/vec per manuscript): 414→418; " \
                 "my-wikisource ADDED — identity (obr for Pagan/Pinya/Ava, my after): 414→415; " \
                 "langas ADDED — pending (the Quechua corpus waits on a qwc node; gn and tpn need nothing " \
                 "new): 414→415; " \
                 "popolwuj ADDED — identity quc: 414→415; " \
                 "brinton ADDED — identity (nci, cak, yua, nah per book): 415→416; " \
                 "neopunic-jongeling ADDED — pending on a Neo-Punic stage under xpu: 414→415; " \
                 "e-ndp ADDED — dates (bare lat; each register's span → lat:med): 414→415; " \
                 "castilian-htr ADDED — identity osp: 415→416; " \
                 "oedt ADDED — identity ang (the Old English treebank): 414→415; " \
                 "neopunic-jongeling RETIRED (machine-postured by its xpu → xpu:neo override): 426→425; " \
                 "ciham-liber ADDED — dates (fro/frm by century, bare lat for Trevet): 425→426; " \
                 "ciham-fabliaux ADDED — dates (fro): 426→427; " \
                 "iforal, gallicorpora-manuscripts, gallicorpora-incunabula and cremma-medii-aevi ADDED — " \
                 "dates (iforal lat, or roa-opt/pt per charter by its year; the two Gallicorpora sets " \
                 "fro/frm by each item's date; cremma-medii-aevi bare lat): 427→431; " \
                 "polyglotta-tlb ADDED — codemap (the aligned Buddhist versions by column): 431→432; " \
                 "cag-tei ADDED — dates (grc koi/byz by the commentator's era): 432→433; " \
                 "shorto-mkcd ADDED — codemap (mkh-pro → aav:pro): 433→434; " \
                 "twenty-eight Wiktionary reconstruction shelves ADDED — 16 codemap onto existing " \
                 ":pro stages, 12 pending on the registry nodes they wait for: 434→462; " \
                 "wiktionary-ryu ADDED — identity ryu: 462→463; " \
                 "zkt-wikisource ADDED — identity zkt (the Khitan inscriptions): 463→464; " \
                 "syriac-verbs ADDED — identity syc (the verb paradigms): 464→465; " \
                 "barhebraeus ADDED — identity syc (the Chronography): 465→466; " \
                 "arukh ADDED — identity heb, declared coarse (the Talmud dictionary): 466→467; " \
                 "bardic ADDED — identity ghc (the bardic catalogue): 467→468; " \
                 "tamilex-lexicon ADDED — identity ta via tam-Latn (the TAMILEX lexicon): 468→469; " \
                 "thirty-three Wiktionary shelves of attested languages ADDED — 32 identity on their " \
                 "registry anchors, oty codemap onto ta:old: 469→502; " \
                 "hattic-slots ADDED — identity xht (the Hattic basic-vocabulary slots): 502→503; " \
                 "six Wiktionary shelves on the second 2026-12-26 registry package ADDED — 5 identity on " \
                 "their new anchors, sem-srb codemap onto sem-osa: 503→509; " \
                 "ginza ADDED — identity myz (the Left Ginza, the critical text): 509→510; " \
                 "pramana-jaina ADDED — identity pka/pmh (the Śvetāmbara canon): 510→511; " \
                 "calfa-inscriptions, madurai and tamilex left for machine-postured rules: 511→508; " \
                 "wiktionary-mul ADDED — identity mul (the Translingual sign entries, no lect): 508→509; " \
                 "newar-wikisource and pracalit-htr-gt ADDED — dates (the Newar ladder): 509→511; " \
                 "iospe ADDED — dates (the Black Sea inscriptions, grc/lat staged by date): 514→515; " \
                 "ainu-ud ADDED — identity ain (the first Ainu texts) and corpus-masoreticum ADDED — " \
                 "identity hbo (the Masorah notes): 515→517; " \
                 "ainu-ud RETIRED (machine-postured by its ainu-ud-dialect rule): 517→516; " \
                 "or-wikisource ADDED — dates (Middle Odia by the date band): 516→517; " \
                 "cherokee-nt ADDED — identity chr (the 1860 New Testament in the syllabary): 510→511; " \
                 "twenty-nine Wiktionary reconstruction shelves ADDED — codemap onto the :pro stages " \
                 "of the 2026-12-28 registry package: 511→540; " \
                 "kabc-bj ADDED — codemap (lzh → zho/lit; the hyangga staged oko by passage): 540→541; " \
                 "madras-lexicon ADDED — identity ta (the Tamil Lexicon, Tamil script): 541→542; " \
                 "antwerp-deeds ADDED — identity dum (the Antwerp aldermen's deeds): 542→543; " \
                 "middle-dutch-witnesses ADDED — dates (dum and nl by each witness's date): 543→544; " \
                 "ccmh ADDED — identity chu (its source-wide chu/cro override removed): 544→545; " \
                 "it-wikisource ADDED — dates (Old Italian by the date band): 545→546; " \
                 "middle-turkic ADDED — pending on the kdr:mid (Middle Karaim) nabu-lects mint: 546→547; " \
                 "tartu-livonian ADDED — identity liv (the Tartu Livonian corpus): 547→548; " \
                 "gloss-vibe ADDED — dates (the Vienna Bede: lat, obt, sga by the codex date): 548→549; " \
                 "telamon ADDED — dates (the Greek inscriptions of Bulgaria, grc staged by date): 549→550; " \
                 "eltec-srp-ijk ADDED — identity srp (the ijekavian ELTeC-plus prose, the eltec-srp shape): 550→551; " \
                 "diplomatarium-norvegicum ADDED — pending on the da:early (Early Modern Danish) " \
                 "nabu-lects mint: 551→552; " \
                 "five Digital Dictionaries of South Asia shelves ADDED — platts pending on an Urdu " \
                 "anchor, steingass/molesworth/gundert codemap (fas → fa, mar → mr, mal → ml), " \
                 "paia-sadda-mahannavo identity pra: 552→557; " \
                 "crm14 ADDED — identity dum (the 14th-century Middle Dutch charters): 557→558"
    # The epigraphic-belt registry package (merged + canonical-synced
    # 2026-10-18, the add-then-retire shape within one phase) retires both
    # P130 pendings, and the ociana-script rule + the ig-cyprus override
    # machine-posture both sources the same day (the shadowing rule):
    # identity 118 (damos stays declared), pending 2→0. Zero pendings.
    # senie, bim-sahcoba and vks join as pending on the Baltic–Finnic–Basque
    # package's lv:old, eu:arch/eu:old and fi:old. lasla joins as the one
    # pending (its lat:cla approximation candidate awaits a ruling).
    # gretil-legacy joins as identity (119). obimd joins codemap
    # (och → zho:old): 13→14; lotsawa-house joins identity: 119→120;
    # vakk joins dates: 18→19; the five wave-3 cones join as pending on
    # the phase's aggregated package: 1→6. wilkens-oui joins identity
    # (oui, the Old Uyghur dictionary): 120→121; sigla joins as pending
    # on a lab (Linear A) anchor: 6→7. The package's merge (2026-10-22)
    # retires the five: te leaves the census (override-postured),
    # cy joins dates (emod band inference): 19→20, jv/su/br join
    # codemap (the new aliases): 14→17, pending 7→2 (lasla, sigla).
    # The Linear A package's merge (2026-10-22, same day) retires sigla's
    # pending: the lab anchor landed, sigla joins identity: 121→122,
    # pending 2→1 (lasla alone again). memis joins dates (the
    # inscriptions' own origDate bands): 20→21. extrabiblical joins as
    # pending on the obm anchor + epigraphic hbo stage + the Deir Alla
    # ruling: pending 1→2 (lasla, extrabiblical). tipitaka-lk joins
    # identity (pli + the si translation siblings): 122→123.
    # corpus-oudfries joins identity (ofs, Old Frisian): 123→124. glaux
    # retires (the glaux-dialect-* compose rules machine-posture it):
    # identity 123→122. tipitaka-lk retires (the pli~sinh override
    # machine-postures it): identity 122→121. menotec retires (the
    # menotec-treebank rule machine-postures it): identity 122→121.
    # theatre-classique joins identity (fra → fr, no fr stages): 121→122.
    # jaschke-1881 joins identity (eng prose, the reference-shelf
    # posture; object_language xct in metadata): 122→123.
    # lzh-collection joins codemap (lzh → zho/lit, the kanripo precedent): 17→18.
    # ppchy joins as pending on a yi anchor mint: 1→2 (lasla, ppchy).
    # cgpg joins dates (century labels → the grc:byz band): 21→22;
    # ganjoor joins identity (fas → fa, no Persian stages; ara sections): 123→124;
    # comenius joins dates (cs → cs:mid by its title-page dates): 22→23;
    # paramara joins identity (san, the siddham posture): 124→125;
    # etcbc-syriac joins identity (syc, the peshitta posture): 125→126;
    # typikon-bible joins pending on a Romanian registry mint: 2→3.
    # hexapla joins identity (per-column grc/hbo/lat): 126→127;
    # bdrc-transcriptions joins identity (xct, declared coarse): 127→128;
    # baley-manuscripts joins codemap (och → zho:old, the obimd precedent): 18→19.
    # aio joins dates (the page Date field → grc:cla/grc:koi; eng translations bare): 23→24.
    # The 2026-11-02 registry mint retires ppchy and typikon-bible to their
    # overrides (+ the ppchy-dialect compose rules): pending 3→1 (lasla alone).
    # ebible-pacific joins codemap (cha → ch; haw/pon identity): 19→20.
    # osbct joins identity (pli, the suttacentral posture): 128→129.
    # tianyige joins codemap (lzh → zho/lit, the kanripo precedent): 20→21.
    # suda-translations joins identity (en, the SOL's English translations): 129→130.
    # hmml-reading-room joins identity (per-incipit syc/gez/amh/ara/ara-Syrc): 130→131.
    # pta joins dates (the dct:created spans → grc:koi/grc:byz, the cgpg shape): 24→25.
    # grand-tour joins identity (de, post-1650 German stays bare): 131→132.
    # evans-tcp + ecco-tcp join identity (en, the eebo-tcp posture): 132→134.
    # armepic joins pending (bare xcl; the date-band axm staging is a named candidate): 1→2.
    # wenhai joins identity (txg, the Tangut rhyme dictionary): 134→135.
    # The 2026-11-04 ruling retires armepic's pending — the xcl override
    # machine-postures it (the shadowing rule): pending 2→1 (lasla alone).
    # glt joins pending (bare grc; the grc:byz approximation override awaits a ruling): 1→2.
    # cantus joins identity (lat, the chant inventories' liturgical Latin): 135→136.
    # divinum-officium joins pending (bare lat; the stageless lat/ecc register is the
    # named candidate): 2→3 — and retires the same phase to the lat/ecc override
    # (the gregobase precedent; the add-then-retire shape): 3→2.
    # glt + lasla retire (their candidates adopted as approximation overrides,
    # the shadowing rule): pending 2→0 — the pending ledger empties for the
    # first time since the posture law landed.
    # ganjoor retires identity — the ganjoor-poet facet rule machine-postures it
    # (the shadowing rule): 136→135.
    # statutes-realm joins dates (the acts' session envelopes → en:early/en:late): 25→26.
    # socinian-letters joins dates (per-document lat/fra/deu/pol/nld/ita staged by
    # the sent-date band — lat:new, de:early/new, pl:mid, fr:cls from 1600): 26→27.
    # noscemus joins dates (bare lat, staged lat:ren / lat:new by imprint year): 27→28.
    # leme joins identity (per-entry headword languages, English shelves bare en): 135→136.
    # leme moves to dates — the dictionary shelf grain stages its English shelves by
    # lexicon_year onto en:early / en:late: dates 28→29, identity 136→135.
    # formulae-open joins dates (bare lat, staged lat:med by the charters' own
    # dateline envelopes): 29→30.
    # llct1 joins dates (bare lat; the charters' own years 714–869 → lat:med): 30→31.
    # mongolic-pd joins identity (the reference-shelf posture: rus/eng/fra/deu prose,
    # mnc/cmg/xwo in metadata object_language): 135→136.
    # shiratori-shm joins identity (xng, per-koma jpn/lzh/zho/eng): 136→137.
    # mnc-wikisource joins identity (bare mnc + the works' lzh/zho layers): 137→138.
    # blbooks joins identity (bare codes deliberately: the only date is the print
    # year, class edition, which the inference law excludes — the cone holds
    # reprints and ancient texts beside first editions): 138→139.
    # dbnl joins identity (langUsage nld/lat/fra…, dum by date; nl has no stages): 139→140.
    # nb-no joins codemap (the record's MARC codes; edition-class prints never stage): 21→22.
    # wellcome joins identity (the volume's first MARC code → 639-3): 140→141.
    # titus-old-prussian joins identity (prg, the bare Old Prussian anchor): 141→142.
    # cllg-sc joins identity (bare grc + lat; the patristic span is undated upstream
    # but for 7 works, and edition-class years never stage): 142→143.
    # cllg-freed joins dates (the TLG canon centuries band onto grc:hom/cla/koi/byz): 31→32.
    # cantus leaves identity (the lat → lat/ecc override machine-postures it,
    # ruled 2026-11-12 — the shadowing rule): 143→142.
    # titus-old-frisian joins identity (ofs, the bare Old Frisian anchor): 142→143.
    # delpher-newspapers joins dates (the issue day bands the French gazettes onto
    # fr:cls; Dutch stays bare nl — no stages): 32→33. pleias-french-books joins
    # identity (bare fra; the imprint year is class edition, the blbooks
    # posture): 143→144.
    # The lexibank-cldf wave 1 joins as dictionary shelves: acd, dyenindoeuropean,
    # mcd, saenkoromance, sagartst, tlopo and uralex identity on their family
    # anchors (map/ine/poz-mic/roa/sit/poz-oce/urj): 144→151; csd pending on a
    # sio (Siouan) anchor mint — the pending ledger reopens: 0→1.
    # The big sitting (PR #48, canonical-synced 2026-11-13) closes it again:
    # csd pending → identity (sio + sio:pro live), and westoldturkic's
    # identity declaration retires to its overrides — identity 151+1-1=151,
    # pending 1→0.
    # dtucph-sp joins pending on an smp (Samaritan Hebrew) anchor mint, and
    # pgp-geniza on the jrb (Judeo-Arabic) one — the pending ledger reopens: 0→2.
    # The Hebrew-wave package (PR #50, canonical-synced 2026-11-17) closes it
    # again: pgp-geniza's pending flips to identity (jrb live): 151→152, and
    # dtucph-sp's retires to its hbo → smp override (the shadowing rule):
    # pending 2→0.
    # niupepa joins codemap (mri → mi, the ebible-pacific precedent): 21→22.
    # etcbc-syrnt joins identity (syc, the peshitta posture): 152→153.
    # syriac-htr-gt joins identity (syc, the peshitta posture): 153→154.
    # digar-corpora joins identity (et; the print year is class edition, the
    # blbooks posture): 154→155.
    # The lexibank-cldf wave 2 (nc) joins identity: kitchensemitic (sem),
    # peirosst and zhangrgyalrong (sit): 155→158.
    # pcmep joins pending on date-band enm stages (the corpus's own M1/M2/M3
    # periodization; enm carries no stages): pending 0→1.
    # hrcak-marulana joins identity (per-PDF 639-2 codes; the Latin declared
    # coarse): 158→159.
    # med-headwords joins identity (enm, the MED headword list): 159→160.
    # dbbe joins dates (the occurrences band into grc:byz by copying date): 33→34.
    # dio-epidoc joins dates (lat/deu staged by origDate band): 34→35.
    # hab-edoc joins identity (the per-edition EDITIONS codes): 160→161.
    # wiktionary-trk-oat joins pending on a trk-oat registry row (ota's early
    # edge, or an early-Ottoman stage): pending 1→2.
    # turkic-pd joins identity (the reference-shelf posture: lat/fra/deu prose,
    # qwm/otk/xqa in metadata object_language): 161→162.
    # savelyevturkic and robbeetstriangulation join pending on the qwm
    # (Cuman) anchor mint: pending 2→4.
    # tr-wikisource joins identity (bare otk, the Orkhon runiform lines): 162→163.
    # makhzan joins identity (ota; the registry's ota carries no stages): 163→164.
    # The Turkic package (canonical-synced 2026-11-28) closes the Turkic pendings:
    # savelyevturkic flips to identity (qwm live): 164→165; wiktionary-trk-oat
    # flips to codemap (trk-oat → ota:old): 22→23; robbeetstriangulation retires
    # to its okm → okm:lmk override (the shadowing rule). pcmep retires to the
    # pcmep-period facet rule (enm:m1–m3 live): pending 4→0.
    # edcs joins dates (lat/grc staged by each record's dating envelope): 36→37
    # (makhzan had already moved identity → dates: 35→36, 165→164).
    # ottoman-ocr joins dates (ota staged by composition date): 37→38.
    # e-rara joins identity (the record's first language code; the print year is
    # class edition, the blbooks posture): 164→165.
    # edb joins dates (lat/grc staged by each record's origDate envelope): 38→39.
    # ircyr, irt, usep, ashli join dates (the epidoc-inscription family's
    # Greek/Latin staged by origDate envelope): 39→43.
    # icepahc joins dates (isl staged onto isl:old/mid/mod by the file-name year): 43→44.
    # ycoe and ycoep join identity (bare ang — the registry has no Old English
    # stage or dialect node; period and dialect ride metadata): 165→167.
    # rea joins identity (goh/osx are the texts' own language labels): 167→168.
    # wulfila (bare got, no stages) and saga-corpus (bare isl — modernized
    # spelling, edition-class dates only) join identity: 168→170.
    # ipchg joins dates (gmh bare; de staged onto de:early/de:new by the
    # file-name year): 44→45. pceec2 is machine-postured by its period rules.
    # paths-colophons joins identity (bare cop — no dialect field upstream;
    # the wholly Greek colophons bare grc): 170→171.
    # drat joins identity (the items' first-listed languages, held anchors): 171→172.
    # rea and ycoe leave identity for their facet rules: 172→170.
    # mqdq joins dates (lat staged by the era-class envelope): 45→46.
    # adl joins identity (bare da, modern Danish): 170→171.
    # farpahc joins pending on a fao (Faroese) anchor mint — no Faroese node
    # exists in nabu-lects; the documents carry bare fao: pending 0→1.
    # sks joins identity (bare da, Kierkegaard's Danish): 171→172.
    # nysvenska joins dates (sv staged by each text's dating): 46→47.
    # memo joins identity (bare da, the MeMo novels 1870–1899): 172→173.
    # farpahc leaves pending for identity — the registry gained the Faroese
    # anchor fao: pending 1→0, identity 173→174.
    # ibsen-skrifter joins pending on an nb:dano (Dano-Norwegian) stage mint —
    # the documents carry the edition's bare da-no: pending 0→1.
    # bokselskap joins pending on the nb/nn mint and a per-edition
    # language-form claim (nor → no on every edition): pending 1→2.
    # kaufman-pmed joins pending on the Mayan family mint (myn + its branches
    # and pro stage; nothing Mayan exists in nabu-lects): pending 1→2; manx-texts
    # joins pending on a gv (Manx) anchor mint: 2→3.
    # manx-texts leaves pending for identity — the registry gained the Manx
    # anchor gv: pending 5→4, identity 181→182.
    # kaufman-pmed leaves pending for identity — the registry gained the Mayan
    # family myn (the shelf language) and emy, myn-chl, kek (the varieties
    # map): pending 4→3, identity 182→183.
    # birchbark leaves the declarations — the orv-birchbark-novgorod rule
    # machine-postures it (Old Novgorodian on the Novgorod-land letters):
    # pending 3→2.
    # wiktionary-la joins identity (lat, every period under one code):
    # identity 197→198.
    # bartholomae joins identity (ave/peo per entry, no stage claimed):
    # identity 198→199.
    # The dictionary and small-text wave of 2026-12-13 and the registry
    # mint it followed: nine new identity declarations (the Latin
    # Wiktionary shelf, Bartholomae, Georges, Bailly, COMETA, the Würzburg
    # glosses, the Irish glossaries, the Perseus reference works, the
    # Castilian Bibles, Matenagirk, MANROTO), one dated declaration (the
    # Irish glossaries' composition span), five shelves moved from pending
    # to the shared code table, Classical Nahuatl to identity and
    # Edgerton's dictionary to a machine rule: pending 9 → 2.
    # mhdbdb joins identity (gmh, every text's own langUsage): identity 208→209.
    # bokselskap leaves the declarations — its lat → lat/ecc override (the
    # two Nidaros liturgical books) machine-postures it: pending 2→1.
    # dfhg joins dates (grc staged by each volume's stated composition span;
    # only volume 3 falls inside one band): 49→50.
    # cuc leaves the declarations — its override row stages akk on akk:mb/peri
    # and machine-postures it: identity 209→208. dge (grc), pomic (sga/mga by
    # the registry bands), pts-ped (pli) and the CIRCSE and Exeter Latin
    # WordNets (lat) join identity: 208→213. latinnow joins as pending on the
    # Palaeohispanic anchors its release names: pending 1→2.
    # doec joins identity (bare ang, the ycoe/ycoep posture): 213→214.
    # mam, stepbible-tahot and betamasaheft-manuscripts join identity: 214→217.
    # latinnow leaves pending for dates — the registry gained xib, xce, txr,
    # xls and xaq (2026-12-18); its lat and grc stage by the date-band
    # inference: pending 2→1, dates 50→51.
    # glossga joins identity (grc, the Graeco-Arabic glossary's headword
    # language; no one Greek stage fits its works): 217→218.
    # old-serbian-diac joins as pending on an Old Serbian stage under sr
    # (pending 1→2); pvl-collation (orv), cab-corpus and openampd join
    # identity: 218→221.
    # titus-manichaica and eebo-tcp leave identity, old-serbian-diac leaves
    # pending — override rows onto the 2026-12-21 registry nodes (pal/man,
    # xno, sr:old) machine-posture all three: identity 221→219, pending 2→1.
    # lnb-newspapers joins dates (de on every issue; the issues of 1802–1900
    # stage onto de:new by their years, the delpher-newspapers shape): 51→52.
    # dacon leaves identity — the dacon-newar-* century rules onto the
    # registry's nwx and new machine-posture it: identity 219→218.
    # bl-syriac-manuscripts joins identity (syc and ara-Syrc per quotation): 219→220.
    # kw-wikisource joins identity (each work's registry node — oco, cnx, kw;
    # Late Cornish declared coarse): 219→220.
    # okinawa-go-jiten joins identity (ryu, the Shuri dictionary of 1963 on
    # the bare Okinawan anchor): 219→220.
    # ecg joins dates (Georgian dated inside the Old Georgian band reads oge,
    # Armenian xcl/axm by the registry bands; later Georgian stages onto
    # ka:mid by date): 52→53.
    # mitra-parallel joins codemap (the aligned corpus's lzh side → zho/lit,
    # the cbeta precedent; its san and xct sides stand bare): 41→42.
    # kytexts (yux) and nivkh-corpus (niv) join identity: 219→221.
    # kytexts (yux), nivkh-corpus (niv) and leeainu (ain) join identity: 219→222;
    # northperulex joins pending on a South American package (sai + isolate anchors): 1→2.
    # Forty-six Wiktionary shelves join: 31 on their registry anchor
    # (identity), 15 through the shared code table (gle/cym/eus/hun onto
    # the two-letter anchors, vro/mns-nor/yrk-tun onto varieties, eight
    # reconstruction rungs onto their :pro stages): identity 224→255,
    # codemap 42→57.
    # vnsk joins dates (fi on every text; 1810–1880 stages onto fi:emod by
    # the texts' years, the vks shape): 53→54. agricola joins dates (fi on
    # every work; 1543–1552 stages onto fi:old): 54→55.
    # skvr joins identity (the place key sets the code): 255→256; erab joins
    # codemap (et, its South Estonian parishes vro → et/vro): 57→58.
    # liv4ever joins identity (bare liv — modern written Livonian): 256→257.
    # giellalt-corpus joins identity (each file's own Sámi, Meänkieli or Kven
    # anchor; the historical folders declared coarse): 257→258.
    # hgds joins dates (hu on every codex; hu:old to 1526, hu:mid after, by
    # each codex's printedDate): 55→56; omagyar joins dates likewise (the
    # minor texts, letters and New Testaments): 56→57.
    # inel-kamas joins identity (xas, every text of the corpus Kamas): 258→259.
    # inel-enets joins identity (enf/enh per text, both real anchors): 259→260.
    # inel-nganasan joins identity (nio; Avam/Vadeyev ride as a facet): 260→261.
    # lnb-newspapers leaves dates — its de → de/balt override row
    # (stage_by_date: true) machine-postures it: 57→56.
    # cab-manuscripts leaves identity (its Pazand override row machine-postures
    # it): 264→263.
    # classical-tibetan joins identity (xct, the soas-tibetan ruling): 263→264.
    # mcvf-ppchf joins identity (fro/frm per text, chosen by
    # the registry band its file-name date falls in): 264→265.
    # freem joins identity (fra → fr; the 15th-century prints frm): 265→266.
    # bialek-annals joins identity (otb): 266→267.
    # Seven Uralic Wiktionary shelves join: olo, koi, sma, sju, mrj and nio on
    # their registry anchors (identity): 267→273; mns-cen through the codemap
    # row onto mns/cen: 58→59.
    # hachidaishu joins dates (jpn; jpn:emj for the six Heian anthologies,
    # jpn:lmj for the Shinkokinshū, the Senzaishū's 1183–1188 bare): 56→57.
    # etrulab joins identity (ett; lat for the 20 Latin epitaphs): 273→274.
    # linear-a-accounting joins identity (eng, the edition's English records): 274→275.
    # llyfr-ancr joins identity (wlm, Middle Welsh): 275→276.
    # gutorglyn joins identity (wlm, fifteenth-century verse): 276→277.
    # meroitic-griffith joins identity (xmr, the registry anchor): 277→278.
    # engishiki joins codemap (lzh → zho/lit, the kanripo precedent): 59→60.
    # titus-old-church-slavonic joins identity (bare chu; the Prague leaves'
    # Czech recension unminted, declared coarse): 273→274.
    # alim joins dates (bare lat; the charters' own years and the works'
    # centuries band onto lat:med): 57→58.
    # marcion-crum joins identity (cop; Crum's dialect sigla ride each entry
    # onto the registry's Coptic dialect nodes): 279→280.
    # jenner-khmer joins identity (okz, the bare Old Khmer anchor; the
    # pre-Angkorian / Angkorian split rides the two shelves): 280→281.
    # Twelve Wiktionary shelves join identity on their registry anchors (xng,
    # phn, xpu, xbc, xlu, myz, xpr, xlc, sog, kho, pox, zlw-slv): 281→293.
    # kw-wikisource leaves identity (machine-postured by its kw → kw:late
    # override): 293→292. northperulex moves pending → identity once its
    # members' registry nodes exist (the shelf language sai declared
    # coarse): identity 292→293, pending 2→1.
    # nivkh-corpus leaves identity (machine-postured by the niv-dialect
    # rule onto the three Nivkh varieties): 293→292.
    # hmml-reading-room leaves identity (machine-postured by the ota-Syrc
    # and tr-Syrc override rows of its Turkish Garshuni items): 292→291.
    # bl-syriac-manuscripts leaves identity (machine-postured by the
    # ota-Syrc override row of its Turkish Garshuni quotation): 291→290.
    # cremma-medieval joins dates (fro/frm per manuscript by its century): 58→59.
    # corpus-thomisticum joins dates (bare lat; the works given to Thomas carry
    # his lifetime, banded onto lat:med): 59→60.
    # celt joins dates (the Irish anchor per header; Latin, English and the
    # rest banded by each header's composition dates): 60→61.
    # rhyddiaith joins identity (wlm, Middle Welsh prose manuscripts): 290→291.
    # koenigsfelden joins dates (lat and de staged by each charter's date; gmh before 1350): 61→62.
    # The 2026-12-25 registry package: engishiki leaves codemap (machine-postured
    # by its lzh → zho/kanbun override) and titus-old-church-slavonic leaves
    # identity (the edition rule puts the Prague leaves on chu/cze): identity
    # 291→290; hmml-reading-room and bl-syriac-manuscripts join codemap once
    # their Turkish Garshuni overrides retire onto the codemap rows: codemap
    # 60→59→61.
    # The four HTRomance sets join dates (each manuscript's century; Spain and
    # Italy each manuscript's own language): 62→66.
    # my-wikisource joins identity (obr for Pagan/Pinya/Ava, my after, by period): 291→292.
    # langas joins pending (the Quechua corpus waits on a qwc node; its
    # Guaraní and Tupi records claim existing anchors): pending 1→2.
    # popolwuj joins identity (quc, the K'iche' text): 291→292.
    # brinton joins identity (nci, cak, yua, nah by book): 292→293.
    # neopunic-jongeling joins pending on a Neo-Punic stage under xpu: 1→2.
    # e-ndp joins dates (bare lat staged by each register's span): 62→63.
    # castilian-htr joins identity (osp, Old Castilian manuscripts and an incunable): 291→292.
    # oedt joins identity (ang, the Old English dependency treebank): 291→292.
    # The second 2026-12-25 registry package (whole ladders): langas moves
    # pending → dates (qwc is now a node; gn staged onto gn:old by date);
    # popolwuj, brinton and my-wikisource move identity → dates (quc:col,
    # cak:col, yua:col, my:mid and my:mod reached by each work's date);
    # neopunic-jongeling leaves pending (machine-postured by its xpu →
    # xpu:neo override): dates 67→71, identity 295→292, pending 3→1.
    # ciham-liber and ciham-fabliaux join dates (each manuscript's century), with
    # iforal, the two Gallicorpora sets and cremma-medii-aevi: 71→77.
    # polyglotta-tlb joins codemap (san-Latn, xct-Latn, lzh → zho/lit by column): 61→62.
    # cag-tei joins dates (grc staged koi/byz by each commentator's era): 77→78.
    # shorto-mkcd joins codemap (mkh-pro → aav:pro, Shorto's Proto-Mon-Khmer): 62→63.
    # Twenty-eight Wiktionary reconstruction shelves join: 16 through the
    # universal codemap rows onto existing :pro stages (63→79), 12 pending
    # on the registry nodes the next nabu-lects package mints (1→13).
    # wiktionary-ryu joins identity (bare ryu, the Okinawan anchor): 292→293.
    # zkt-wikisource joins identity (bare zkt, the Khitan anchor): 293→294.
    # syriac-verbs joins identity (bare syc): 294→295.
    # barhebraeus joins identity (bare syc): 295→296.
    # arukh joins identity (bare heb, declared coarse): 296→297.
    # bardic joins identity (ghc, the Bardic Poetry Database): 297→298.
    # tamilex-lexicon joins identity (ta via tam-Latn, the TAMILEX lexicon): 298→299.
    # The 2026-12-26 registry package mints the twelve nodes: the twelve
    # Wiktionary reconstruction shelves move pending → codemap (each -pro
    # code onto its new :pro stage by its universal codemap row): codemap
    # 79→91, pending 13→1.
    # thirty-three Wiktionary shelves of attested languages: 32 join identity
    # (each on its registry anchor) 298→330, wiktionary-oty joins codemap
    # (oty → ta:old) 79→80.
    # hattic-slots joins identity (bare xht, the Hattic anchor): 331→332.
    # six Wiktionary shelves on the second 2026-12-26 registry package: mxi,
    # xld, cel-gau, sem-amm and xzh join identity (each on its new anchor)
    # 332→337, wiktionary-sem-srb joins codemap (sem-srb → sem-osa) 92→93.
    # ginza joins identity (bare myz, the Left Ginza): 337→338.
    # calfa-inscriptions leaves identity for the calfa-middle-armenian dates
    # rule (machine-postured): 337→336.
    # madurai and tamilex leave identity for their Old Tamil work rules
    # (machine-postured): 336→334.
    # pramana-jaina joins identity (pka-Latn / pmh-Latn by each work's label,
    # the Śvetāmbara canon from Pramāṇa): 334→335, with ginza 336.
    # wiktionary-mul joins identity (mul, the Translingual sign entries;
    # no lect claimed): 336→337.
    # newar-wikisource and pracalit-htr-gt join dates (each manuscript on the
    # Newar ladder nwc / nwx / new by its date): 78→80.
    # ca-wikisource joins dates (the medieval works of the Catalan Wikisource,
    # every composition date inside the Old Catalan band): 80→81.
    # bomm and cao join identity (bare pro, the Montferrand accounts and the
    # troubadour chansonniers): 337→339.
    # iospe joins dates (the Black Sea inscriptions, Greek and Latin staged by
    # each record's date): 81→82.
    # ainu-ud (bare ain) and corpus-masoreticum (bare hbo) join identity: 339→341.
    # ainu-ud leaves identity for its ainu-ud-dialect rule (machine-postured):
    # 341→340.
    # or-wikisource joins dates (Middle Odia staged by each work's date band):
    # 82→83.
    # iip and dio-epidoc leave dates (the georgian-old-georgian rule, the
    # dio-epidoc heb override): 83→81; memo, prakrit-texts, gretil-legacy,
    # bfm and saga-corpus leave identity (the memo-norwegian-authors,
    # prakrit-texts-*, gretil-legacy-maharastri, bfm-middle-french and
    # saga-corpus-old-icelandic rules): 340→335.
    # cherokee-nt joins identity (chr, the registry's Cherokee anchor):
    # 335→336.
    # Twenty-nine Wiktionary reconstruction shelves join codemap, each code
    # onto the :pro stage the 2026-12-28 registry package minted: 93→122.
    # kabc-bj joins codemap (lzh → zho/lit, the kanripo precedent; its hyangga
    # passages claim bare oko by the hyangchal posture): 93→94.
    # madras-lexicon joins identity (bare ta, the Tamil Lexicon in Tamil script): 335→336.
    # antwerp-deeds joins identity (bare dum, the Antwerp aldermen's deeds): 335→336.
    # middle-dutch-witnesses joins dates (dum by 1500, nl staged by its band after): 81→82.
    # ccmh joins identity (chu; its source-wide chu/cro override removed): 338→339.
    # it-wikisource joins dates (every work inside the Old Italian band): 82→83.
    # middle-turkic joins pending (its Karaim manuscripts on the kdr:mid Middle
    # Karaim mint; the two Khwarezmian ones are zkh by upstream's code): 1→2.
    # tartu-livonian joins identity (bare liv, the Tartu Livonian corpus): 339→340.
    # gloss-vibe joins dates (the Vienna Bede, every chapter 767–833): 83→84.
    # telamon joins dates (the Greek inscriptions of Bulgaria, 99–400 CE where
    # dated): 84→85.
    # eltec-srp-ijk joins identity (bare srp, the eltec-srp shape): 340→341.
    # diplomatarium-norvegicum joins pending (its post-1525 Danish letters on the
    # da:early Early Modern Danish mint; the rest stage by date band): 2→3.
    # The Digital Dictionaries of South Asia shelves: steingass, molesworth and
    # gundert join codemap (fas → fa, mar → mr, mal → ml) 123→126;
    # paia-sadda-mahannavo joins identity (bare pra, no dialect per entry)
    # 340→341; platts joins pending (no Urdu anchor in the registry) 2→3.
    # crm14 joins identity (bare dum, the 14th-century Middle Dutch charters).
    # Together: dates 85, codemap 126, identity 343, pending 4.
    # middle-turkic leaves pending for its middle-turkic-karaim-variety rule
    # (machine-postured; the kdr:mid stage and the kdr/east, kdr/nw, kdr/sw
    # varieties are minted): 4→3, 558→557.
    # The Danish and Hindustani nabu-lects mints reach canonical: diplomatarium-norvegicum
    # leaves pending for dates (da:early now banded, its da letters stage by date) 85→86,
    # platts leaves pending for codemap (urd → ur) 126→127: pending 3→1.
    assert_equal({ "dates" => 86, "codemap" => 127, "identity" => 343, "pending" => 1 }, by_posture)
  end
end
