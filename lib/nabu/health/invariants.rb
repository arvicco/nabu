# frozen_string_literal: true

require "digest"
require "yaml"
require_relative "trend_rules"
require_relative "quarantine_baseline"
require_relative "tier_band"

module Nabu
  module Health
    # The mechanical postcondition invariants (P18-7): always-on checks folded
    # into `nabu health`'s per-source findings. Where TrendRules judges NUMBERS
    # against history, these judge STATE against PROMISES — every one is a
    # "the code/config says X, so the database must show Y" pairing, each
    # motivated by a real silent failure:
    #
    # - Last-run honesty: a source whose most recent ledger run FAILED is loud
    #   (the failed Coptic sync sat invisible — health showed old trends, run
    #   history only surfaced successes); a failed run that also left catalog
    #   rows behind is named a PARTIAL LOAD.
    # - Synced-vs-populated: a source whose LATEST run succeeded but which
    #   holds zero rows in its grain (documents, dictionary entries, language
    #   records) — the half-loaded-catalog signature a crashed rebuild leaves
    #   for the sources it never reached (their ledger says ok, the fresh
    #   catalog is empty). Enablement is deliberately NOT a gate (P23-3a): the
    #   liv case (2026-07-14) was a DISABLED source synced anyway to zero
    #   entries, silent because the original enabled-vs-populated check
    #   watched enabled sources only. A succeeded run promises rows whatever
    #   the flag says — with ONE by-design exemption (P42-8): a kind: module
    #   registry row FETCHES reference data but mints NO catalog rows by design
    #   (the registry kind-split, P39), so the promise is false for it; a
    #   succeeded, zero-rows module downgrades to an :info line, keyed on the
    #   registry kind (never a slug list). The 2026-07-15 census found every
    #   ORDINARY source populated in its own grain (local-language holds
    #   language_records — the grain routing below), so beyond modules no
    #   honestly-empty-by-design source exists to exempt.
    # - Flag-vs-artifact: fuzzy_index flagged but the trigram index absent /
    #   empty / scope-less for the source (the flag was ON a full day with no
    #   trigram table); a timeline extractor family shipping for the source but
    #   zero document_axes rows; reflex extraction shipping but zero
    #   dictionary_reflexes rows (cu shipped reflex code with 0 rows pending
    #   resync); reflex rows present but the language_names census empty.
    # - Quarantine creep: cumulative baseline-above-anchor drift (see
    #   QuarantineBaseline — the delta warning auto-advances; this is the
    #   backstop that keeps slow creep visible).
    # - Pending migrations (global): catalog / ledger schema_info behind the
    #   migration dir — read surfaces guard-degrade silently, so say it once.
    #
    # Projection diffs (registry-declared expected counts) were considered and
    # SKIPPED: nothing machine-readable states an expected count today (the
    # sources.yml counts live in sign-off comments, which rot by design), and
    # an `expected_docs:` key would be stale after every ordinary sync. The
    # synced-vs-populated zero check plus the quarantine/withdrawal deltas
    # already cover the regression classes a projection diff would catch.
    #
    # Everything reads through raw datasets on the injected handles (the
    # Verify precedent) and degrades honestly: nil catalog/fulltext/ledger or
    # a table that predates the relevant migration produces no finding here
    # (the pending-migrations line covers the why).
    class Invariants
      # slug => the axis_source value its extractor family writes
      # (Store::TimelineBuilder and timeline_builder/*).
      AXIS_FAMILIES = {
        "papyri-ddbdp" => "hgv",
        "goo300k" => "goo300k",
        "imp" => "imp",
        "oracc" => "oracc",
        "torot" => "torot",
        "coptic-scriptorium" => "coptic-scriptorium",
        "edh" => "edh"
      }.freeze

      # +canonical_dir+ (P19-1) roots the local-shelf checks (dossier files
      # vs derived records; pinned files vs the tree); nil (callers that
      # cannot name the corpus root) skips them honestly. +now+ picks the
      # D42-a rotation slot (injected so the probe is testable).
      # +workdir_resolver+ (P71-2, the local/ elevation): a callable
      # slug -> workdir; callers holding a Config pass
      # config.method(:source_workdir) so the local-* shelves resolve to
      # their local/shelves/ home. Defaults to the plain canonical join.
      def initialize(registry:, catalog:, fulltext:, ledger:, canonical_dir: nil, now: Time.now,
                     creep_acceptances_path: nil, workdir_resolver: nil, place_ref_errata_path: nil,
                     lects: nil, links_journal_path: nil, mined_links_path: nil, backup_target: nil,
                     transfer_target: nil, space: nil)
        @registry = registry
        @catalog = catalog
        @fulltext = fulltext
        @ledger = ledger
        @canonical_dir = canonical_dir
        @workdir_resolver = workdir_resolver ||
                            ->(slug) { @canonical_dir && File.join(@canonical_dir, slug) }
        @now = now
        # P70: config/creep_acceptances.yml governs accepted creep (the
        # ledger covers pre-P70 rows).
        @creep_acceptances_path = creep_acceptances_path
        # P98-2: config/place_ref_errata.yml — reviewed dangling refs.
        @place_ref_errata_path = place_ref_errata_path
        # P106-7: the nabu-lects registry for the override-staging
        # check; nil (module absent, bare callers) skips it honestly.
        @lects = lects
        # P107 (the R-health rider): the links journal path for the
        # mined-lane occurrence probe; nil-safe, hot-WAL-safe (an
        # unopenable journal just skips the probe).
        @links_journal_path = links_journal_path
        # The cost law: the mined-layers store (local/mined-links.sqlite3)
        # for the per-layer staleness/orphan census; nil skips it honestly.
        @mined_links_path = mined_links_path
        # The backup alarm (Store::BackupRuns): the configured target makes
        # the box a watched one; nil with no run on record stays silent.
        @backup_target = backup_target
        @transfer_target = transfer_target
        # The space forecast: a callable answering an
        # Ops::SpaceForecast::Verdict; nil skips the check.
        @space = space
      end

      # All invariant findings for one registry entry, in a stable order.
      def for_source(entry)
        [
          last_run_honesty(entry),
          partial_load(entry),
          synced_unpopulated(entry),
          fuzzy_vs_trigram(entry),
          index_slice_freshness(entry),
          timeline_vs_rows(entry),
          reflex_vs_rows(entry),
          language_names_vs_reflexes(entry),
          dossiers_vs_records(entry),
          *local_shelf_integrity(entry),
          QuarantineBaseline.creep_finding(@ledger, entry.slug, path: @creep_acceptances_path)
        ].compact
      end

      # Library-wide findings (not tied to one source).
      def global
        [
          pending_migrations(@catalog, Store::MIGRATIONS_DIR, "catalog", "run nabu sync or nabu rebuild"),
          pending_migrations(@ledger, Store::Ledger::MIGRATIONS_DIR, "ledger", "any write path (sync) applies them"),
          stats_drift,
          lect_axis_dark,
          lect_census_drift,
          lect_override_dark,
          facet_lane_drift,
          timeline_lane_drift,
          unmined_axis_metadata,
          reversed_axis_bounds,
          script_surface_mismatch,
          *place_ref_findings,
          registry_orphan_names,
          *mined_layer_findings,
          silver_meter_layer,
          *index_segment_pressure,
          stale_open_runs,
          *backup_age,
          space_short,
          *TierBand.new(registry: @registry, catalog: @catalog).findings
        ].compact
      end

      # A ledger run row still "running" this long after it started is a
      # killed run nobody noticed (Interrupt/SIGKILL/power loss leave the row
      # open by design — RunRecorder never rescues signals). The lifecycle
      # (ledger migration 011) closes a row only at OPERATION end, so the
      # longest a HEALTHY row stays open is a rebuild's first-replayed
      # source: its row opens at the start of the replay and closes only
      # after every replay and the corpus stages finish.
      # census: 2026-10-20 live ledger — the longest closed row is 14.85 h
      # (the full-library rebuild's first replays); the longest sync 9.1 h
      # (corpus-corporum). 48 h is >3x the longest whole-library operation
      # observed, so a growing replay never trips it while a dead row still
      # surfaces within two days.
      STALE_OPEN_RUN_SECONDS = 48 * 3_600

      # How many stale rows the finding names (oldest first); the rest
      # are counted.
      STALE_OPEN_RUN_EXAMPLES = 3

      # const: edges sampled per mined layer for the orphan census — a
      # sample, not a census claim; 200 indexed probes keep it low-ms
      MINED_ORPHAN_SAMPLE = 200

      # const: shelf records whose scanned text is re-checked against the
      # live catalog per health run — bounded like the mined-layer orphan
      # sample (the full census is `nabu scan-meter --project`'s stale
      # count); 2,000 urn lookups cost well under a second.
      SILVER_METER_SAMPLE = 2_000

      # Dossier-shelf content kind => its derived catalog table (P19-1 the
      # language shelf, P24-0 the source shelf).
      DOSSIER_TABLES = { language: :language_records, source: :source_records,
                         notes: :urn_notes }.freeze

      # D42-a: above this many stats-claimed live passages the drift probe
      # stays at the document grain for the day's source — the passage truth
      # is a real count over the passages join, cheap for small/mid shelves,
      # seconds-scale for the giants; the doc grain (indexed counts) still
      # watches every source.
      # census: 2000000, 2026-08-04, ~2.9% of the 68.4M-passage live corpus
      # (the P41 scale review's census) — an indexed live-on-live join count
      # at this size stays low-seconds, health's budget for one probe
      STATS_PASSAGE_PROBE_CAP = 2_000_000

      # Passages byte-checked per ~script facet claim (P61-4; health
      # budget: the P60-1 census sampled 40/claim, 12 keeps the standing
      # check subsecond).
      SCRIPT_CHECK_SAMPLE = 12

      # #timeline_lane_drift's serialized-metadata marker of a structured
      # date bound — ONE reading shared with the suite's timeline-
      # registration guard (test/support/timeline_registration_guard.rb),
      # which applies it to every adapter's parsed fixtures so the drift
      # fails before it ships, not after a sync.
      DATE_BOUNDS_MARKER = '"not_before"'

      # P107: the unmined-ore census's lane vocabularies —
      # axis-shaped key tokens per lane (keys token-split on
      # non-alphanumerics; one shared token flags the key).
      # P118-R4 S4 (the held-but-dark audit) widened the vocabulary
      # (time · class/ndc/topic/material · settlement) and made matching
      # prefix/suffix-aware (see #ore_token?): "toponyms", "datefrom",
      # "origplace", "subgenre" all hit now.
      MINING_TOKENS = {
        dates: %w[date dates dated dating year years century period era dynasty reign time],
        places: %w[place places findspot provenance origin region site toponym settlement],
        genre: %w[genre genres doctype category subject class ndc topic material]
      }.freeze

      # Compound tokens the prefix/suffix rule would mis-hit — machinery
      # (timestamps, web addresses) and the "original_*" title/text family
      # ("origin" is a place word; "original" is not).
      # "foreign" (an inline foreign-language span — korba/ticha/the CTS
      # editions' passage annotations) ends with "reign". "placeholder"
      # (memis's count of unfilled transcription placeholders) starts with
      # "place".
      MINING_FALSE_FRIENDS = %w[timestamp timestamps timezone website websites original originals
                                classname foreign placeholder placeholders].freeze

      # Fetch bookkeeping — keys whose FIRST token marks them as
      # machinery, never ore.
      MINING_META_TOKENS = %w[file url sha sha256 fetched retrieved sync synced revision].freeze

      # The declared-coarseness ledger: slug => { key => reason }. The
      # suite requires every entry to state its reason. Seeded from the
      # 2026-09-28 live census (values sampled per source): these
      # "provenance" keys carry DATA LINEAGE — where the file came from
      # — never a findspot; the remaining flagged sources are the real
      # alignment-sweep worklist and stay loud on purpose.
      PERSEUS_IMPRINT_PLACE = "the printed edition's imprint place (Oxford, Leipzig, London) — " \
                              "edition lineage the citation names, not the text's origin"

      HOLDING_PLACE = "the holding library's town — a present location, never the text's " \
                      "origin (the rundata origin-axis stance)"

      LINEAR_A_TABLET = "locates the TABLET the record describes, declared unplaced in the " \
                        "source's posture — the held sigla documents carry the sites"

      MINING_EXEMPT = {
        "aclt" => { "region" => "find-region LABEL (Karkamiš, Tabal …) mined as the region " \
                                "facet; gazetteer resolution via nabu-places is a recorded " \
                                "future look (the posture note)" },
        "aranese" => { "provenance" => "dataset-derivation lineage (Apertium/PILAR note), not a findspot" },
        "classical-modern" => { "provenance" => "reference-list lineage (source URLs), not a findspot" },
        "diorisis" => { "provenance" => "edition lineage (e.g. \"Perseus\"), not a findspot",
                        "provenance_url" => "edition lineage URL, not a findspot" },
        "local-library" => { "provenance" => "ingest lineage (retrieval date + URL), not a findspot" },
        "e84000" => { "publication_date" => "the MODERN translation's release date (84000.co); " \
                                            "composition dating rides the Kangyur lanes" },
        # P109-4, the unmined-metadata drain: edition/publisher PLACES are lineage —
        # the place lane carries a text's own origin or findspot, and an
        # imprint place only qualifies where the document IS the printed
        # artifact (eebo-tcp's source_pub_place, projected). Edition
        # DATES project with date_class "edition" (cme/openmgh).
        "cme" => { "pub_place" => "the U-M e-publisher's place (Ann Arbor), data lineage",
                   "source_pub_place" => "the source edition's imprint place (mixed modern/early " \
                                         "publishers) — edition lineage, not the Middle English " \
                                         "text's origin",
                   "pub_date" => "the U-M e-text release year, machinery — the source edition's " \
                                 "year projects instead (date_class edition)",
                   "subjects" => "the SOURCE EDITION's catalog headings (94 of 297 files: a " \
                                 "periodical's own 'Verband der deutschen neuphilologischen " \
                                 "lehrerschaft', 'Language and languages') — edition lineage, " \
                                 "not the Middle English text's genre" },
        "openmgh" => { "printed_place" => "the modern MGH volume's publisher city — edition " \
                                          "lineage; the print year projects (date_class edition)" },
        # The Perseus family's printed-edition imprint (the header's
        # biblStruct pubPlace): where the modern print was published,
        # read for the citation — never the ancient text's origin.
        "perseus-greek" => { "edition_pub_place" => PERSEUS_IMPRINT_PLACE },
        "perseus-latin" => { "edition_pub_place" => PERSEUS_IMPRINT_PLACE },
        "perseus-anglit" => { "edition_pub_place" => PERSEUS_IMPRINT_PLACE },
        "first1k-greek" => { "edition_pub_place" => PERSEUS_IMPRINT_PLACE },
        "csel" => { "edition_pub_place" => PERSEUS_IMPRINT_PLACE },
        "papyri-ddbdp" => { "mentioned_dates" => "dates the papyrus TEXT mentions (HGV <date " \
                                                 "type=\"mentioned\">, per line), never its own " \
                                                 "date — kept as their own labeled class so no " \
                                                 "timeline reader can rank one as the origin; " \
                                                 "the HGV origDate projects instead" },
        # P118-R4 S4: the per-key, prefix-aware census surfaced these;
        # each is lineage, machinery or a holding location (live values
        # sampled 2026-10-11). Everything else it surfaced is real ore
        # and stays loud.
        "coptic-scriptorium" => { "version_date" => "the annotated release's version date — " \
                                                    "corpus machinery, not the text's date" },
        "croala" => { "date_period" => "a coarser restatement (\"16xx_2_third\") of the date the " \
                                       "lane already projects",
                      "date_precision" => "a certainty qualifier on the projected date, not a date" },
        "disco" => { "birth_century" => "consumed: the :author_century_band shape bands it (a " \
                                        "two-digit century cannot trace by value)",
                     "death_century" => "consumed: the :author_century_band shape bands it",
                     "birthplace" => "the AUTHOR's birthplace — a person fact, not the text's origin" },
        "edh" => { "find_year" => "the modern discovery year (incl. negative upstream sentinels), " \
                                  "not the inscription's date" },
        "eebo-tcp" => { "pub_place" => "the TCP project's own place, data lineage — the " \
                                       "early-modern imprint place projects instead",
                        "pub_date" => "the TCP e-text release (\"2014-11 (EEBO-TCP Phase 2).\"), " \
                                      "machinery — the imprint date projects instead" },
        "ecco-tcp" => { "pub_place" => "the TCP project's own place (Ann Arbor / Oxford), data " \
                                       "lineage — the eighteenth-century imprint place projects instead",
                        "pub_date" => "the TCP e-text release (\"2007 January\"), machinery — the " \
                                      "imprint date projects instead",
                        # The places + genre sweep (live census 2026-11-04: released 2,473 ·
                        # unedited 628).
                        "tcp_class" => "the TCP curation status (released/unedited: the file's review " \
                                       "state) — not a genre; the content_set module folds the kind" },
        "evans-tcp" => { "pub_place" => "the TCP project's own place (Ann Arbor), data lineage — the " \
                                        "American imprint place projects instead",
                         "pub_date" => "the TCP e-text release (\"2006-06.\"), machinery — the " \
                                       "imprint date projects instead",
                         # Live census 2026-11-04: released 4,864 · unedited 148.
                         "tcp_class" => "the TCP curation status (released/unedited: the file's review " \
                                        "state) — not a genre; the LCSH subjects fold the kind" },
        "corpus-corporum" => { "pub_place" => "the Patrologia Latina imprint (Parisiis, on " \
                                              "every doc) — edition lineage, not the patristic " \
                                              "works' origin",
                               "pub_date" => "the Patrologia Latina volume's printing year " \
                                             "(1844–1855) — edition lineage" },
        "cdli" => { "findspot_square" => "an excavation grid square inside the provenience site " \
                                         "(\"L 2769\", \"Qa XVI,2\") — sub-site grain, below the " \
                                         "place axis (the oracc precedent); the provenience projects",
                    "findspot_remarks" => "excavator prose on the find context (room, stratum, " \
                                          "t.a.q. notes, German/English) — sub-site grain, carried " \
                                          "verbatim; the provenience projects",
                    "dates_referenced" => "consumed: CdliDates reads its first entry through the " \
                                          "ruled reign table (the tablet's own date formula — " \
                                          "date_of_origin restates it on 142,921 rows) and the " \
                                          "ruler facet carries its head; of 119,316 claim-bearing " \
                                          "values 118,363 trace (census 2026-10-21) — the first-N " \
                                          "sample meets only the archaic \"00.00.00.00\" filler" },
        "gams-zrcalo" => { "edition_date" => "the modern digital edition's year — lineage",
                           "settlement" => "the holding library's city (a PRESENT location)",
                           "provenance" => "the codex's OWNERSHIP chain (\"Pre-owned: Frano Depope " \
                                           "(17st ct); Osor, Krk; Matej Savić …; Rome …\") — " \
                                           "custodial history, not its origin; orig_place is " \
                                           "the origin claim (upstream: unknown)",
                           "orig_place" => "consumed: the TEI origPlace origin claim the place " \
                                           "lane reads (the MetadataDates orig_place fallback); " \
                                           "upstream's only value is its explicit unknown " \
                                           "sentinel (\"place of origin unknown\", 1 of 1 codex, " \
                                           "census 2026-10-21), which NO_PLACE mints as unplaced " \
                                           "— a sentinel never traces into a row" },
        # The places sweep (live census 2026-10-21, 590 of 982 docs, 222
        # values): "<find context>, jetzt Mus. <city>".
        "ig-cyprus" => { "provenance" => "the find context INSIDE the ancient city (\"Westnekropole, " \
                                         "Grab XVII\", \"Apollon-Heiligtum\", \"Akropolis\") plus " \
                                         "the present museum (\"jetzt Mus. Nikosia\") — sub-site " \
                                         "grain and a PRESENT location (the cdli/oracc " \
                                         "findspot_square stance); origPlace's city projects" },
        # The places sweep (live census 2026-10-21): 4,712 of 9,079
        # versions carry the role bag {born/died/resided/visited => ids}.
        "openiti" => { "author_places" => "consumed where honest: OpenitiDates mints the AUTHOR's " \
                                          "died/resided al-Ṯurayyā SETTLEMENTS as thurayya: " \
                                          "place_refs (1,432 versions — where the author worked, " \
                                          "a place of activity, never a composition place); " \
                                          "born (3,214 versions carry ONLY born) and visited are " \
                                          "biography (the disco birthplace stance), region ids " \
                                          "(Iraq_RE, the _Auto guesses) and unfinished XXXYYY ids " \
                                          "are not settlements — they stay metadata" },
        # The places sweep (live census 2026-10-21): 1,111 of 30,647 records.
        "rundata" => { "original_site" => "an in-situ QUALIFIER on the found location, not a " \
                                          "place: \"Yes\" 551 · \"No\" 503 · \"?\"/\"Unknown\", " \
                                          "plus relative-distance prose (\"20 m southwards\", " \
                                          "\"Erected 200 m N of the original site\"); ~15 values " \
                                          "name a former spot (\"Formerly at Grännarp, Vårkumla " \
                                          "parish.\") as free prose — kept verbatim; " \
                                          "found_location + coordinates project the place" },
        # P160: the per-find LIDO record's Finding event (sample census 2026-11-05).
        "runesdb" => { "find_date" => "the DISCOVERY date of the find (\"1835\", \"1840 ca.\", " \
                                      "\"1848>F\", \"1857+1890\") — when it was found, never the " \
                                      "inscription's dating (the ociana stance); the Production " \
                                      "event projects the date" },
        "oic-htr" => { "settlement" => "the holding library's city (Copenhagen / Reykjavík / " \
                                       "Stockholm — a PRESENT location, never an origin)",
                       "date_basis" => "the basis qualifier (\"onp_dating\" / \"corpus_scope\") of " \
                                       "the projected date — machinery, never a second date" },
        "menota" => { "settlement" => "the holding library's city (a PRESENT location — the " \
                                      "MetadataDates menota note)" },
        "oracc" => { "regnal_dates" => "consumed: OraccDates bands it at reign precision when " \
                                       "date_of_origin is absent; on the SAA letters it restates " \
                                       "the date_of_origin reign the row already carries",
                     "findspot_square" => "an excavation grid square inside the provenience site " \
                                          "(\"L 2769\", \"Area F\") — sub-site grain, below the " \
                                          "place axis; the provenience projects" },
        "prilit" => { "date_cert" => "a certainty qualifier on the projected date, not a date" },
        # The mining-law sweep, dates half (live census 2026-10-21).
        # digital_edition_date is the Ollett TEI header's publicationStmt
        # <date> beside the project <authority> — the year the digital
        # edition was released (kannada: 2025 ×8 · 2022 ×6 · 2026 · one
        # upstream "2065"; prakrit: 2020 ×17 · 2021 ×3 · 2022 · 2025).
        "kannada-texts" => { "digital_edition_date" => "the Kannada Digital Texts Project's digital " \
                                                       "edition release year (publicationStmt) — " \
                                                       "lineage, never the text's date" },
        "prakrit-texts" => { "digital_edition_date" => "the Prakrit Digital Texts Project's digital " \
                                                       "edition release year (publicationStmt) — " \
                                                       "lineage, never the text's date" },
        "skjaervo-khotanese" => { "settlement" => "the holding library's city (London on every " \
                                                  "doc — a PRESENT location)" },
        "ticha" => { "place_role" => "the role qualifier (\"imprint\") of a place, not a place" },
        # The mining-law sweep, dates half, second pass (live census
        # 2026-11-04): consumed keys that cannot trace by value, and
        # date-shaped keys that do not date the text.
        "tianyige" => { "reign_era" => "consumed: the record's nianhao (洪武, 正德) resolves through the " \
                                       "eras.yml rows into the projected one-year date and rides its " \
                                       "raw (\"洪武4 (Ming Hongwu)\") — a two-character era name sits " \
                                       "below the containment rule's three-character floor",
                        "reign_year" => "consumed: the regnal year (4, 5, 8) the era table converts into " \
                                        "the projected CE year — a bare small integer cannot trace by value" },
        "pta" => { "edition_year" => "consumed: the edition's dct:dateCopyrighted print year projects as " \
                                     "the edition-class FALLBACK (MetadataDates::EDITION_FALLBACK) on the " \
                                     "21 of 113 works with no composition span; a composition-dated work " \
                                     "keeps its composition row (one row per document), so the census " \
                                     "sample — all composition-dated — never meets it",
                   "source_date" => "consumed: the TEI sourceDesc print year, the second EDITION_FALLBACK " \
                                    "key (mostly restating edition_year; where the two differ the " \
                                    "edition record's own year answers first)" },
        "cllg-freed" => { "edition_year" => "consumed: the biblStruct print year projects as the " \
                                            "edition-class FALLBACK (MetadataDates::EDITION_FALLBACK) " \
                                            "on the works the TLG canon dates Varia/Incertum (384 rows, " \
                                            "census 2026-11-12); a canon-dated work keeps its composition " \
                                            "row (one row per document), so the census sample — all " \
                                            "canon-dated — never meets it" },
        "ban-wikisource" => { "index_year" => "the Index Year= of the lontar scans is the 2017–2021 " \
                                              "photography campaign year (the adapter's CAMPAIGN_FLOOR " \
                                              "rule excludes Indexes whose Year= names a print) — " \
                                              "digitization lineage, never the manuscript's or an " \
                                              "edition's date; the wikisource siblings' source_date is a " \
                                              "print year, a different fact" },
        "lotsawa-house" => { "translation_year" => "the modern translation's year (2004, 2008), carried " \
                                                   "only on kind-translation documents — translations " \
                                                   "never row on the timeline while the Tibetan original " \
                                                   "is held beside them (2,352 xct pages), the house " \
                                                   "translation rule" },
        "aio" => { "updated" => "the AIO web record's last-update stamp (\"1 May 2025\", \"8 Mar 2026\") " \
                                "— site machinery, never the inscription's date (the page's Date field " \
                                "projects)" },
        "paramara" => { "dynasty" => "the issuing dynasty (Paramāra, its Malwa and Candrāvati branches) — " \
                                     "the corpus's own frame, a polity attribution, not a per-record " \
                                     "dating claim; the Period field's era-typed year projects. Banding " \
                                     "the undated records to a dynasty span would need a new ruled " \
                                     "period_bands.yml row (a recorded future look)" },
        # Live census 2026-10-21: "imprint" on all 8 of the 15 works that
        # carry a place (the adapter's WORKS table); the "place" key projects.
        "bim-sahcoba" => { "place_role" => "the role qualifier (\"imprint\") of a place, not a place" },
        # The mining-law sweep, places + genre half (live census
        # 2026-11-04). The axis row carries no place-role column; each
        # role below is CONSTANT per source and its meaning is declared
        # where the place projects (MetadataDates SHAPES comments).
        "emmo" => { "place_role" => "the role qualifier (\"dateline\") of the letter's writing place — " \
                                    "constant on all 46 placed docs; the \"place\" key projects" },
        "ninjal-textdb" => { "place_role" => "the role qualifier (\"imprint\") of the title-page place — " \
                                             "constant on both placed docs; the \"place\" key projects" },
        "hmml-reading-room" => { "provenance" => "the codex's ownership/commission prose (waqf notes, " \
                                                 "\"Note of ownership by … Church, fol. 85v\", multilingual) " \
                                                 "— custodial history (the gams-zrcalo stance); the one " \
                                                 "axis-shaped opening, \"Copied in <town>\", projects as " \
                                                 "the origin when none is structured (COPIED_IN, 38 docs)",
                                 "genre_uris" => "consumed: each id is the AAT/LoC authority of exactly ONE " \
                                                 "genre label (70 ids ↔ 70 labels, census 2026-11-04), and " \
                                                 "the labels fold through kind_map.yml — the id never " \
                                                 "traces into a row by value" },
        # The P160 wave's first-sync mining census (live values sampled
        # 2026-11-06). The real ore the census surfaced (the Socinian
        # received-places, cgpg's Pre-Nicaean band) now projects.
        "cgpg" => { "period" => "upstream's per-volume Dates label, TRANSCRIBED into the " \
                                "composition envelope on every volume (date_raw carries the " \
                                "label verbatim): a century envelope where it names a " \
                                "century (27/33), the open-start not_after-325 envelope for " \
                                "the 6 Pre-Nicaean volumes; residua carry no label" },
        "statutes-realm" => { "originally_published" => "Raithby's edition imprint (\"Great " \
                                                        "Britain Record Commission, s.l, 1819\") — " \
                                                        "edition lineage (the cme/openmgh stance); " \
                                                        "the acts' own session dates project" },
        "noscemus" => { "date_basis" => "the basis qualifier (\"imprint\") of the projected " \
                                        "date — machinery, never a second date",
                        "place_basis" => "the basis qualifier (\"imprint\") of the projected " \
                                         "place — machinery, never a second place" },
        "mazarinades" => { "text_origin" => "the edition statement's OCR-process note (\"… " \
                                            "OCRisation réalisé avec Kraken\") — lineage prose " \
                                            "under an origin-shaped key, not a place; the " \
                                            "pamphlet's pub_place projects" },
        # place_received(_ref) project as their own place-only row
        # (axis_source socinian-letters-received) and trace by value.
        "socinian-letters" => { "place_role" => "the role qualifier (\"sent\") of the projected " \
                                                "place — constant machinery (the ninjal stance)",
                                "dwds_class" => "a single corpus-wide DWDS text-class label " \
                                                "(\"Gebrauchsliteratur\", 1,525 of 1,869 letters) — " \
                                                "no per-document signal; the kind facet already " \
                                                "classes the documents" },
        # The article subjects themselves project as the passage genre
        # facet (facet_map.yml passage_fields) and trace there.
        "delpher-newspapers" => { "subjects" => "the per-issue TALLY of the article subjects " \
                                                "({\"artikel\" => 4, \"advertentie\" => 1}: the " \
                                                "names are hash keys, the leaves counts) — a " \
                                                "summary of the per-article claim, which projects " \
                                                "as the passage genre facet" },
        # The manifest's Hebrew-spelling MIRRORS of fields that already
        # project in their English form: printLocationEnglish → the named
        # place lane, category/subcategory → the kind folds + genre facet.
        # The Hebrew spellings stay verbatim metadata for display/search
        # at the document surface — projecting them would double-count
        # the same claims onto the axes.
        "dicta-library" => { "place_he" => "the Hebrew spelling of printLocationEnglish, which " \
                                           "projects as the named place — a display mirror, not " \
                                           "a second place claim",
                             "genre_he" => "the Hebrew spelling of the category/subcategory, " \
                                           "which projects via the kind folds — a display " \
                                           "mirror, not a second genre claim" },
        # The ore census of 2026-12-28 (live values sampled per key): the
        # keys below are holding places, edition lineage, fetch machinery,
        # qualifiers of a date already projected, or consumed by a lane
        # whose row cannot trace by value. The real ore it found projects
        # through config/facet_map.yml instead.
        "edb" => { "repository_settlement" => HOLDING_PLACE },
        "comma" => { "holding_place" => HOLDING_PLACE },
        "castilian-htr" => { "holding_place" => HOLDING_PLACE },
        "htromance-latin" => { "holding_place" => HOLDING_PLACE },
        "htromance-spain" => { "holding_place" => HOLDING_PLACE },
        "htromance-italian" => { "holding_place" => HOLDING_PLACE },
        "cremma-medieval" => { "holding_place" => HOLDING_PLACE },
        "gallicorpora-manuscripts" => { "holding_place" => HOLDING_PLACE },
        "lupac-nt-1440" => { "holding_place" => HOLDING_PLACE },
        "transcriboquest-2025" => { "holding_place" => HOLDING_PLACE },
        "ciham-fabliaux" => { "holding_place" => HOLDING_PLACE },
        "ciham-liber" => { "holding_place" => HOLDING_PLACE },
        "digital-mishnah" => { "settlement" => HOLDING_PLACE },
        "igntp" => { "settlement" => HOLDING_PLACE },
        "igntp-coptic" => { "settlement" => HOLDING_PLACE },
        "compaul" => { "settlement" => HOLDING_PLACE },
        "rhyddiaith" => { "settlement" => HOLDING_PLACE },
        "betamasaheft-manuscripts" => { "provenance" => "free-prose ownership history (\"In Church " \
                                                        "Embilāṭē Yoḥannes when filmed\") — where the " \
                                                        "manuscript was held, not where it was written" },
        "e-rara" => { "place_country" => "the MARC 008 country code of the imprint (\"sz\", " \
                                         "\"gw\") — a coarser restatement of the imprint town, " \
                                         "which projects" },
        "iforal" => { "place_country" => "the country (\"Portugal\") of the charter's place of " \
                                         "issue, which projects — a coarser restatement" },
        "pnm" => { "origin_note" => "the name's onomastic origin (\"Amun-Ra in the offering " \
                                    "formula\") — a note on the name, not a place" },
        "ben-yehuda" => { "site_author" => "the author's name as the site lists it — not a place" },
        "ambuda" => { "provenance" => "data lineage (\"created by direct export from Ambuda's " \
                                      "proofing environment\"), not a findspot" },
        "mcvf-ppchf" => { "provenance" => "the corpus a file came from (\"mcvf\", \"penn\") — lineage" },
        "cremma-medii-aevi" => { "origin_source" => "the catalogue URL the origin was read from — lineage" },
        "adl" => { "pub_place" => "the imprint of the modern edition (København) — edition lineage; " \
                                  "the author's years date the work" },
        "saga-corpus" => { "pub_place" => "the imprint of the edition the text was keyed from — lineage" },
        "mordvin-folk-poetry" => { "publication_place" => "the imprint of the twentieth-century edition " \
                                                          "(Helsinki, Turku) — edition lineage",
                                   "publication_year" => "the edition's year — lineage; the " \
                                                         "recording dates project",
                                   "correction_year" => "the digital correction campaign's year — machinery",
                                   "e_correction_year" => "the digital correction campaign's year — machinery" },
        "kytexts" => { "region" => "the federal region (\"the Sakha Republic\") around the recording " \
                                   "village, which projects — a coarser restatement" },
        "ibsen-skrifter" => { "imprint_place" => "the first print's imprint — the letters' own " \
                                                 "dateline place projects",
                              "place_raw" => "consumed: the dateline place in capitals (\"KRISTIANIA\"), " \
                                             "projected in its register spelling (\"Kristiania\")",
                              "place_register_id" => "consumed: the edition's place-register key " \
                                                     "(\"plKri\") of the projected place" },
        "pvl-collation" => { "site" => "the edition website's URL — lineage" },
        "linear-a-accounting" => { "findspot" => LINEAR_A_TABLET, "site" => LINEAR_A_TABLET },
        "polyglotta-tlb" => { "language_class" => "the language of the version (Sanskrit, Tibetan) — " \
                                                  "not a genre" },
        "makhzan" => { "category" => "the transcription's vetting state (\"clean; twice vetted\") — " \
                                     "quality, not a genre" },
        "calfa-inscriptions" => { "volume_year" => "the corpus volume's print year — edition lineage; " \
                                                   "the inscription's own date projects where it has one" },
        "dfhg" => { "edition_year" => "the Müller volume's print year — edition lineage" },
        "corpus-coranicum" => { "edition_year" => "the Cairo edition's year (1924) — edition lineage" },
        "rp-byzantine" => { "edition_year" => "the edition's year — lineage" },
        "tischendorf" => { "edition_year" => "the edition's year — lineage" },
        "digar-corpora" => { "author_dates" => "the author's life years (\"1866-1946\") — the book's " \
                                               "own print year projects; a life is no print date",
                             "genres" => "consumed: the same headings project from the facets key " \
                                         "as the genre facet" },
        "hgds" => { "retrieve_date" => "the deposit's retrieval date — machinery",
                    "genre" => "one corpus-wide value (\"codices\") — no per-document signal" },
        "perseus-latin-treebank" => { "release_date" => "the treebank release date — machinery" },
        "bialek-annals" => { "date_of_annotation" => "when the annotation was made — machinery",
                             "place_of_annotation" => "where the annotation was made — machinery" },
        "cometa" => { "date_source" => "the catalogue URL the date was read from — lineage" },
        "newar-wikisource" => { "date_basis" => "the qualifier of the projected date (its calendar) — " \
                                                "not a date" },
        "gutorglyn" => { "date_note" => "the editors' prose argument for the projected date" },
        "freem" => { "date_note" => "the lane's own note that upstream gives the text no date" },
        "ocp" => { "work_date" => "consumed: the composition envelope the lane projects, as a hash" },
        "pathyris-topography" => { "date_from" => "consumed: the ISO bound the lane projects as a year",
                                   "date_to" => "consumed: the ISO bound the lane projects as a year" },
        "ipchg" => { "id_year" => "consumed: the file-name year the lane projects" },
        "bardic" => { "period" => "consumed: the thirds-of-a-century codes the lane bands" },
        "memo" => { "period" => "consumed: the year the lane projects, else prose (\"lidt " \
                                "ubestemmeligt\")",
                    "period_notes" => "the editors' prose notes beside the period — not a date" },
        "cntr" => { "cntr_class" => "the witness class (continuous text, quotation, father) — a " \
                                    "kind of witness, not a genre; every witness is scripture",
                    "class_note" => "the gloss of the witness class" },
        "nrich-geumseokmun" => { "era_code" => "the API's numeric code (\"341\") of the era label " \
                                               "beside it, which the lane reads — the code adds nothing" },
        "paths-colophons" => { "paths_place_ids" => "identifiers into the PAThs place gazetteer, " \
                                                    "which the library does not hold; the named " \
                                                    "places project" }
      }.freeze

      MINING_SAMPLE = 40

      # Passages read per spread-sampled document by the passage-grain
      # census (the first few in reading order — enough to see a
      # document's annotation shape, never a scan).
      PASSAGE_SAMPLE = 5

      # The passage-grain twin of MINING_EXEMPT: slug => { annotation key
      # => reason } for axis-shaped passage annotations that are
      # deliberately not projected. Same discipline — every entry states
      # its reason (suite-enforced).
      # Seeded from the first passage-grain census of the live catalog
      # (2026-10-19); everything else it surfaced is real ore and stays
      # loud on purpose.
      PASSAGE_MINING_EXEMPT = {
        "prague-bible-1488" => { "region_id" => "the PAGE-XML layout region of the scan " \
                                                "(\"tr_1\") — a place on the page, not a geography",
                                 "region_type" => "the PAGE-XML region's layout class " \
                                                  "(\"paragraph\") — page structure, not a place" },
        "syriac-htr-gt" => { "region_id" => "the PAGE-XML layout region of the scan " \
                                            "(\"eSc_textblock_…\") — a place on the page, not a geography",
                             "region_type" => "the SegmOnto region class (MainZone, MarginTextZone, " \
                                              "NumberingZone) — page structure, not a place" },
        # The mining-law sweep, dates half (live census 2026-11-04).
        "divinum-officium" => { "entry_years" => "the necrology day's \"Anno 1746\" years — the death " \
                                                 "years of the people it commemorates, dates the text " \
                                                 "MENTIONS, never its own (the papyri-ddbdp " \
                                                 "mentioned_dates stance); the liturgical text " \
                                                 "carries no date of composition" },
        "cgpg" => { "residuum_class" => "the carve's own residue label (\"apparatus\", rescans, " \
                                        "uncarved rows) — the apparatus/paratext fold is the " \
                                        "queued taxonomy sitting's head question, declared " \
                                        "there rather than ruled ad hoc" }
      }.freeze

      private

      # -- last-run honesty ---------------------------------------------------

      def last_run_honesty(entry)
        run = latest_run(entry.slug)
        return nil unless run && run[:status] == "failed"

        detail = run[:notes].to_s.empty? ? "no error detail recorded" : run[:notes]
        Finding.new(
          kind: :failed_run, severity: :loud,
          message: "last #{run[:kind]} run FAILED (#{stamp(run[:finished_at] || run[:started_at])}): " \
                   "#{detail} — re-run"
        )
      end

      # A failed run that nonetheless journaled document/entry activity left a
      # PARTIAL load in the catalog (the 152 partial Coptic docs no one saw).
      # Provenance is the honest witness: the loaders journal every loaded/
      # revised/withdrawn/restored/retired row with a timestamp, so activity at
      # or after the failed run's start is exactly what that run wrote.
      def partial_load(entry)
        run = latest_run(entry.slug)
        return nil unless run && run[:status] == "failed" && @catalog

        touched = provenance_since(entry.slug, run[:started_at])
        return nil unless touched.positive?

        Finding.new(
          kind: :partial_load, severity: :loud,
          message: "partial load: #{touched} catalog row(s) written during the failed run — " \
                   "re-run the sync (idempotent) or rebuild"
        )
      end

      def provenance_since(slug, since)
        return 0 unless table?(@catalog, :provenance)

        source = source_row(slug)
        return 0 if source.nil?

        docs = document_provenance_since(source, since)
        docs + dictionary_provenance_since(source, since)
      end

      def document_provenance_since(source, since)
        @catalog[:provenance]
          .where { at >= since }
          .where(document_id: @catalog[:documents].where(source_id: source[:id]).select(:id))
          .count
      end

      def dictionary_provenance_since(source, since)
        return 0 unless table?(@catalog, :dictionary_entries) &&
                        @catalog[:provenance].columns.include?(:dictionary_entry_id)

        entry_ids = @catalog[:dictionary_entries]
                    .where(dictionary_id: dictionary_ids(source))
                    .select(:id)
        @catalog[:provenance].where { at >= since }.where(dictionary_entry_id: entry_ids).count
      end

      # -- synced-vs-populated ------------------------------------------------

      # Gates on the LATEST run having succeeded (a failed latest run is
      # last_run_honesty's one loud line, not two), and NEVER on `enabled` —
      # class note (the liv case). The kind: module exemption (P42-8): a
      # feature module FETCHES reference data but mints NO catalog rows BY
      # DESIGN (the registry kind-split, P39), so "a succeeded run promises
      # rows" is simply false for it — zero rows after a module's success is
      # expected, not the half-loaded signature. It downgrades to one :info
      # line (never affects exit) rather than a false anomaly; the criterion
      # is the registry kind, never a slug list. A FAILED module run still
      # alarms normally via last_run_honesty — this exemption is the
      # zero-rows-after-success rule alone.
      def synced_unpopulated(entry)
        return nil unless @catalog && latest_run(entry.slug)&.fetch(:status) == "succeeded"
        return nil if populated?(entry)
        return module_holds_no_rows if entry.feature_module?
        return shelf_holds_no_rows if entry.shelf?

        Finding.new(
          kind: :synced_unpopulated, severity: :loud,
          message: "latest run succeeded but zero documents/entries/records held " \
                   "(enabled or not — a succeeded run promises rows) — " \
                   "half-loaded catalog or synced-to-nothing? re-sync or rebuild"
        )
      end

      # The by-design zero-rows note for a feature module (P42-8): informational,
      # never an anomaly — it fetches reference data and mints no catalog rows.
      def module_holds_no_rows
        Finding.new(
          kind: :module_no_rows, severity: :info,
          message: "feature module (kind: module) holds no catalog rows — fetches reference data, " \
                   "mints none by design; nothing to re-sync"
        )
      end

      # The empty-shelf note (P98-1, owner-directed): an owner
      # shelf may be legitimately empty — zero rows after a succeeded local
      # fetch is a state, not the half-loaded signature. Informational,
      # never affects exit; rows arriving retire it via populated?.
      def shelf_holds_no_rows
        Finding.new(
          kind: :shelf_empty, severity: :info,
          message: "owner shelf holds no rows — a shelf may be empty by nature; " \
                   "rows land when the owner shelves material"
        )
      end

      # What "populated" means is content-kind-shaped (P19-1/P24-0): a
      # dossier-class shelf's artifact is its derived records rows (it owns them —
      # the shelf is their only writer), everything else documents/entries.
      def populated?(entry)
        kind = content_kind(entry)
        return derived_records(kind).positive? if DOSSIER_TABLES.key?(kind)

        live_documents(entry.slug).positive? || dictionary_entries(entry.slug).positive?
      end

      # -- flag-vs-artifact ---------------------------------------------------

      def fuzzy_vs_trigram(entry)
        return nil unless entry.fuzzy_index && @fulltext && live_documents(entry.slug).positive?

        problem = trigram_problem(entry.slug)
        return nil if problem.nil?

        Finding.new(
          kind: :fuzzy_unindexed, severity: :loud,
          message: "fuzzy_index flagged but #{problem} — reindex (any sync, or nabu rebuild)"
        )
      end

      # P112-3: the index freshness cross-check. A finished slice
      # stamps the catalog state it serves (live rows + max passage id);
      # drift between stamp and live catalog is a skip-gate hole made
      # VISIBLE (the P111 lesson, generalized). An unfinished stamp is a
      # crashed refresh awaiting its heal. No stamp row = fresh by
      # construction (a full rebuild clears the table); a P111-era row
      # without stamp columns makes no claim.
      def index_slice_freshness(entry)
        return nil unless @catalog && @fulltext

        stamp = Store::Indexer.slice_stamps(@fulltext)[entry.slug]
        return nil if stamp.nil?

        if stamp[:finished_at].nil?
          return Finding.new(
            kind: :index_slice_pending, severity: :loud,
            message: "index slice pending: the last refresh never finished (crashed mid-slice) — " \
                     "the next sync of this source heals it"
          )
        end
        return nil if stamp[:live_rows].nil?

        live, max_id = Store::Indexer.source_live_stats(@catalog, entry.slug)
        return nil if live == stamp[:live_rows] && max_id == stamp[:max_passage_id]

        Finding.new(
          kind: :index_slice_stale, severity: :loud,
          message: "index slice stale: serves #{stamp[:live_rows]} rows (max id #{stamp[:max_passage_id]}), " \
                   "catalog holds #{live} (max id #{max_id}) — resync the source"
        )
      end

      # P112-3: segment-pressure gauges against the fts5 hard cap of
      # 2000 total segments (the 2026-10-01 wedge: the failure renders as
      # "database or disk is full" with no public gauge). Warn with ample
      # runway; anomaly while an ordinary sync's merge loop can still
      # consolidate.
      def index_segment_pressure
        return [] unless @fulltext

        [Store::Indexer::TABLE, Store::Indexer::CJK_TABLE].filter_map do |table|
          gauges = Store::FtsStructure.gauges(@fulltext, table)
          next nil if gauges.nil? || gauges[:segments] < Store::FtsStructure::SEGMENT_WARN

          severity = gauges[:segments] >= Store::FtsStructure::SEGMENT_ANOMALY ? :loud : :soft
          Finding.new(
            kind: :index_segment_pressure, severity: severity,
            message: "#{table}: #{gauges[:segments]} fts5 segments (hard cap 2000 wedges writes) — " \
                     "run nabu index doctor --consolidate"
          )
        end
      end

      def trigram_problem(slug)
        return "the trigram index is absent" unless @fulltext.table_exists?(Store::Indexer::TRIGRAM_TABLE)
        unless @fulltext.table_exists?(Store::Indexer::TRIGRAM_SCOPE_TABLE) &&
               @fulltext[Store::Indexer::TRIGRAM_SCOPE_TABLE].where(slug: slug).any?
          return "the source is not in the trigram scope (flag flipped since the last reindex?)"
        end
        return "the trigram index is empty" if @fulltext[Store::Indexer::TRIGRAM_TABLE].none?

        nil
      end

      def timeline_vs_rows(entry)
        family = AXIS_FAMILIES[entry.slug]
        return nil unless family && @catalog && table?(@catalog, :document_axes)
        return nil unless live_documents(entry.slug).positive?
        return nil if @catalog[:document_axes].where(axis_source: family).any?

        Finding.new(
          kind: :timeline_missing, severity: :loud,
          message: "timeline extractor (#{family}) ships for this source but document_axes has 0 rows — " \
                   "run nabu rebuild (axes regenerate at rebuild)"
        )
      end

      def reflex_vs_rows(entry)
        return nil unless reflex_bearing?(entry) && @catalog && table?(@catalog, :dictionary_reflexes)
        return nil unless dictionary_entries(entry.slug).positive?
        return nil if reflex_rows(entry.slug).positive?

        Finding.new(
          kind: :reflexes_missing, severity: :loud,
          message: "reflex extraction ships for this adapter but dictionary_reflexes has 0 rows — " \
                   "parse-only resync (bin/nabu sync #{entry.slug} --parse-only)"
        )
      end

      # Only DESCENDANT reflexes (relation NULL) carry a language name: the
      # etymon edges (inherited/derived/borrowed) are read from etymology
      # templates whose language name the parser leaves nil by design, so an
      # etymon-only shelf has an empty census that no resync can fill.
      def language_names_vs_reflexes(entry)
        return nil unless reflex_bearing?(entry) && @catalog && table?(@catalog, :language_names)
        return nil unless reflex_rows(entry.slug, descendants_only: true).positive?

        source = source_row(entry.slug)
        return nil if @catalog[:language_names].where(dictionary_id: dictionary_ids(source)).any?

        Finding.new(
          kind: :language_census_missing, severity: :loud,
          message: "reflex rows present but the language_names census is empty — " \
                   "parse-only resync (bin/nabu sync #{entry.slug} --parse-only)"
        )
      end

      # -- local shelves (P19-1) -------------------------------------------------

      # Flag-vs-artifact, the dossier family: dossier FILES on disk with a
      # successful run on record but ZERO derived language records — the
      # local-shelf variant of the half-loaded-catalog signature (the files
      # are the flag, the records the artifact).
      def dossiers_vs_records(entry)
        kind = content_kind(entry)
        return nil unless DOSSIER_TABLES.key?(kind) && @canonical_dir && @catalog
        return nil unless table?(@catalog, DOSSIER_TABLES.fetch(kind)) && any_ok_run?(entry.slug)
        return nil if dossier_files(entry.slug).zero? || derived_records(kind).positive?

        Finding.new(
          kind: :dossiers_unindexed, severity: :loud,
          message: "dossier files on disk but zero derived #{kind} records — " \
                   "re-sync (bin/nabu sync #{entry.slug}) or rebuild"
        )
      end

      # The per-file integrity check the LocalFetch pins exist for: every
      # "local:<relpath>" → sha256 ledger pin (a kind: shelf memory shelf, or a
      # vendored no-git source like sabellic-loans — P39-0) is held against the
      # canonical tree. A source with no such pins yields nothing. A pinned file
      # that is
      # neither live nor in the attic VANISHED (loud — restore from backup,
      # or move to .attic/ to retire deliberately); a live file whose bytes
      # changed since the last scan is STALE derivation, not corruption —
      # owner edits are the shelf's whole point — so it reads soft, naming
      # the re-scan that re-derives and re-pins.
      def local_shelf_integrity(entry)
        return [] unless @canonical_dir && table?(@ledger, :pins)

        vanished, changed = partition_local_pins(entry.slug)
        findings = []
        unless vanished.empty?
          findings << Finding.new(
            kind: :dossiers_vanished, severity: :loud,
            message: "#{vanished.size} pinned file(s) missing from the #{entry.slug} shelf " \
                     "(no attic copy): #{vanished.join(', ')} — restore from backup, " \
                     "or move to .attic/ to retire"
          )
        end
        unless changed.empty?
          findings << Finding.new(
            kind: :dossiers_stale, severity: :soft,
            message: "#{changed.size} file(s) edited since the last scan (#{changed.join(', ')}) — " \
                     "bin/nabu sync #{entry.slug} re-derives and re-pins"
          )
        end
        findings
      end

      def partition_local_pins(slug)
        vanished = []
        changed = []
        workdir = @workdir_resolver.call(slug)
        local_pins(slug).each do |rel, sha|
          live = File.join(workdir, rel)
          if File.file?(live)
            changed << rel unless Digest::SHA256.file(live).hexdigest == sha
          elsif !File.file?(File.join(workdir, Nabu::Adapter::ATTIC_DIRNAME, rel))
            vanished << rel
          end
        end
        [vanished.sort, changed.sort]
      end

      # { relpath => sha } from the source's "local:" ledger pins.
      def local_pins(slug)
        @ledger[:pins]
          .where(source_slug: slug)
          .where(Sequel.like(:repo_url, "local:%"))
          .to_h { |row| [row[:repo_url].delete_prefix("local:"), row[:last_sync_sha]] }
      end

      # -- source_stats drift (D42-a, global) ----------------------------------

      # The D42-a contract: source_stats is DERIVED and the LOADER is its
      # only writer (rebuild re-derives wholesale). This probe holds ONE
      # rotating source per run against its true counts — O(one source),
      # never the corpus, so `nabu health` stays cheap while any write path
      # that bypassed the loader (or a stats bug) surfaces loudly within a
      # rotation. A catalog predating migration 019 has no table and
      # produces nothing here (pending_migrations already says why).
      # P47-r3 (the lane-drift audit — owner: "generalize and find out what
      # else could've been impacted"): a source whose documents carry facet
      # metadata but whose facet lane holds ZERO rows is serving dark
      # filters (the EDR/IIP/Elephantine/Sefaria finding — their post-
      # rebuild syncs minted metadata the FacetBuilder never projected).
      # Sync now refreshes the lane per source; this check catches the
      # residue class (a new adapter minting facets before anyone wires or
      # syncs it, a bypassed write path).
      def facet_lane_drift
        return nil unless table?(@catalog, :document_facets)

        dark = @catalog[:sources].order(:slug).select_map(%i[id slug]).filter_map do |id, slug|
          has = @catalog[:documents]
                .where(source_id: id, withdrawn: false)
                .where(Sequel.like(:metadata_json, '%"facets"%')).limit(1).count
          next nil if has.zero?

          rows = @catalog[:document_facets]
                 .where(document_id: @catalog[:documents].where(source_id: id).select(:id))
                 .limit(1).count
          rows.zero? ? slug : nil
        end
        return nil if dark.empty?

        Finding.new(
          kind: :facet_lane_drift, severity: :loud,
          message: "facet lane dark for #{dark.join(', ')}: documents carry facet metadata but " \
                   "document_facets holds no rows — a re-sync (or nabu rebuild) projects them"
        )
      end

      # The timeline twin: a source with structured date bounds in
      # metadata_json ("not_before" — the shared shape) but zero
      # document_axes rows is dark on --from/--to/--century. Sources with
      # their own canonical-walking extractors have rows and never trip
      # this; a NEW metadata-dating source trips it until registered in
      # TimelineBuilder::MetadataDates::SHAPES (or given its own
      # extractor).
      def timeline_lane_drift
        return nil unless table?(@catalog, :document_axes)

        dark = @catalog[:sources].order(:slug).select_map(%i[id slug]).filter_map do |id, slug|
          has = @catalog[:documents]
                .where(source_id: id, withdrawn: false)
                .where(Sequel.like(:metadata_json, "%#{DATE_BOUNDS_MARKER}%")).limit(1).count
          next nil if has.zero?

          # P122-1: upstream lanes only — an estimate never lights a dark lane.
          upstream = Store::SilverDates.upstream(@catalog[:document_axes])
          rows = upstream
                 .where(document_id: @catalog[:documents].where(source_id: id).select(:id))
                 .limit(1).count
          rows.zero? ? slug : nil
        end
        return nil if dark.empty?

        Finding.new(
          kind: :timeline_lane_drift, severity: :loud,
          message: "timeline lane dark for #{dark.join(', ')}: documents carry date bounds but " \
                   "document_axes holds no rows — register the source in MetadataDates::SHAPES " \
                   "(or its own extractor), then re-sync or rebuild"
        )
      end

      # P107: the aggressive-mining law (owner-ruled 2026-09-26) made
      # self-enforcing. The drift twins above watch the STRUCTURED
      # shapes ("facets", "not_before"); this census watches the RAW
      # ore — a source whose sampled document metadata carries
      # axis-shaped top-level keys (token-matched per lane) while the
      # lane's own table holds zero rows for it is exactly "fetches
      # axis-shaped fields and drops them", the declared defect.
      # Deliberate coarseness stays allowed but must be DECLARED:
      # MINING_EXEMPT (a public constant above) names each (source,
      # key) with its reason, and the suite requires every entry to
      # carry one. The census reads BOTH grains: document metadata and
      # passage annotations (a per-charter dating line, per-entry place
      # tags) — the passage half named "passage <lane>" in the message,
      # declared in PASSAGE_MINING_EXEMPT.
      def unmined_axis_metadata
        return nil unless table?(@catalog, :document_axes) && table?(@catalog, :document_facets)

        dark = @catalog[:sources].order(:slug).select_map(%i[id slug]).filter_map do |id, slug|
          segments = dark_document_lanes(id, slug).map { |lane, keys| "#{lane}: #{keys.sort.join('/')}" } +
                     dark_passage_lanes(id, slug).map { |lane, keys| "passage #{lane}: #{keys.sort.join('/')}" }
          segments.empty? ? nil : "#{slug} (#{segments.join('; ')})"
        end
        return nil if dark.empty?

        Finding.new(
          kind: :unmined_axis_metadata, severity: :loud,
          message: "unmined axis ore in #{dark.join(' · ')} — metadata carries axis-shaped keys " \
                   "the lane never projects (the aggressive-mining law, owner-ruled 2026-09-26): " \
                   "extract them, or declare " \
                   "the coarseness in Invariants::MINING_EXEMPT (document metadata) or " \
                   "PASSAGE_MINING_EXEMPT (passage annotations) with its reason"
        )
      end

      # {lane => [dark document-metadata keys]} for one source.
      def dark_document_lanes(source_id, slug)
        sample = sampled_metadata(source_id)
        ore = ore_keys_by_lane(sample.flat_map { |_, meta| meta.keys }.uniq, slug)
        return {} if ore.empty?

        projected = projected_strings(sample.map(&:first))
        ore.transform_values { |keys| keys.reject { |key| key_traced?(key, sample, projected) } }
           .reject { |_, keys| keys.empty? }
      end

      # The passage grain: ore riding passage ANNOTATIONS (a charter's
      # dating line, an entry's place tags) is invisible to the document
      # sample. Sampled passages' keys go through the same vocabulary;
      # a key is MINED when a sampled value traces into its document's
      # axis rows (passage-grain rows included — projected_strings reads
      # every row of the document) or equals one of the source's passage
      # facet values (exact: those values ARE verbatim annotation values).
      def dark_passage_lanes(source_id, slug)
        sample = sampled_passages(source_id)
        ore = ore_keys_by_lane(sample.flat_map { |_, annotations| annotations.keys }.uniq, slug,
                               exempt: PASSAGE_MINING_EXEMPT)
        return {} if ore.empty?

        projected = projected_strings(sample.map(&:first).uniq)
        facet_values = passage_facet_values(source_id, sample)
        dark = ore.transform_values do |keys|
          keys.reject { |key| passage_key_traced?(key, sample, projected, facet_values) }
        end
        dark.reject { |_, keys| keys.empty? }
      end

      # [[document_id, annotations Hash], …]: the first PASSAGE_SAMPLE
      # passages of up to MINING_SAMPLE documents spread evenly over the
      # source's id range — a first-N document sample would see only one
      # series of a multi-series source (openMGH's Diplomata volumes sit
      # between its Scriptores ones). Index-backed probes only: no
      # passage scan.
      def sampled_passages(source_id)
        spread_document_ids(source_id).flat_map do |document_id|
          @catalog[:passages].where(document_id: document_id, withdrawn: false)
                             .order(:sequence).limit(PASSAGE_SAMPLE)
                             .select_map(:annotations_json).filter_map do |json|
            annotations = JSON.parse(json.to_s) rescue nil # rubocop:disable Style/RescueModifier
            [document_id, annotations] if annotations.is_a?(Hash) && !annotations.empty?
          end
        end
      end

      def spread_document_ids(source_id)
        documents = @catalog[:documents].where(source_id: source_id, withdrawn: false)
        low = documents.min(:id) or return []
        step = [(documents.max(:id) - low + 1).fdiv(MINING_SAMPLE), 1].max
        Array.new(MINING_SAMPLE) { |k| low + (k * step).floor }.uniq.filter_map do |floor|
          documents.where { id >= floor }.order(:id).get(:id)
        end.uniq
      end

      # The source's passage facet values among the sampled leaves — one
      # source-scoped query (passage_facets is keyed by value, never by
      # passage, so the per-passage join would scan millions of rows).
      def passage_facet_values(source_id, sample)
        return Set.new unless table?(@catalog, :passage_facet_values)

        leaves = sample.flat_map { |_, annotations| metadata_leaves(annotations) }.uniq
        return Set.new if leaves.empty?

        @catalog[:passage_facet_values].where(source_id: source_id, value: leaves).select_map(:value).to_set
      end

      def passage_key_traced?(key, sample, projected, facet_values)
        sample.any? do |document_id, annotations|
          next false unless annotations.key?(key)

          rows = projected[document_id].map(&:strip).reject(&:empty?)
          metadata_leaves(annotations[key]).any? do |leaf|
            facet_values.include?(leaf) || rows.any? { |row| value_traces?(leaf, row) }
          end
        end
      end

      def ore_keys_by_lane(keys, slug, exempt: MINING_EXEMPT)
        exempt = exempt.fetch(slug, {})
        keys = keys.reject do |key|
          exempt.key?(key) || MINING_META_TOKENS.include?(key_tokens(key).first)
        end
        MINING_TOKENS.each_with_object({}) do |(lane, vocab), ore|
          hits = keys.select { |key| key_tokens(key).any? { |token| vocab.any? { |word| ore_token?(token, word) } } }
          ore[lane] = hits unless hits.empty?
        end
      end

      # P118-R4 S4: whole-token matching missed plurals and compounds.
      # A token hits a vocabulary word when equal, a plain plural, or —
      # for words long enough not to hit by accident — a compound that
      # starts (≥4 letters: "datefrom", "toponyms") or ends (≥5:
      # "origplace", "subgenre") with it. MINING_FALSE_FRIENDS vetoes.
      def ore_token?(token, word)
        return false if MINING_FALSE_FRIENDS.include?(token)

        token == word || token == "#{word}s" || token == "#{word}es" ||
          (word.size >= 4 && token.start_with?(word)) || (word.size >= 5 && token.end_with?(word))
      end

      # [[document_id, metadata Hash], …] for the source's first sampled
      # documents (unparseable metadata contributes nothing).
      def sampled_metadata(source_id)
        @catalog[:documents]
          .where(source_id: source_id, withdrawn: false)
          .exclude(metadata_json: nil).exclude(metadata_json: "{}")
          .limit(MINING_SAMPLE).select_map(%i[id metadata_json])
          .filter_map do |id, json|
            meta = JSON.parse(json) rescue nil # rubocop:disable Style/RescueModifier
            [id, meta] if meta.is_a?(Hash)
          end
      end

      def key_tokens(key)
        key.to_s.downcase.split(/[^a-z0-9]+/)
      end

      # P118-R4 S4 — per-KEY granularity: the lane-grained check let one
      # row anywhere clear every axis-shaped key of a source, so ore
      # inside an already-dated source (a second date key, a dynasty, a
      # material) never fired. Each sampled document's projected strings
      # (its axes date_raw/place_name/place_ref/bounds and its facet
      # values) — a key is MINED when any sampled document's own value
      # for it traces into its own rows, in any lane.
      def projected_strings(doc_ids)
        projected = Hash.new { |hash, key| hash[key] = [] }
        # P122-1: upstream lanes only — an estimate's provenance string mines nothing.
        upstream = Store::SilverDates.upstream(@catalog[:document_axes])
        upstream.where(document_id: doc_ids)
                .select_map(%i[document_id date_raw place_name place_ref not_before not_after])
                .each { |id, *values| projected[id].concat(values.compact.map(&:to_s)) }
        @catalog[:document_facets].where(document_id: doc_ids).select_map(%i[document_id value raw])
                                  .each { |id, *values| projected[id].concat(values.compact.map(&:to_s)) }
        projected
      end

      def key_traced?(key, sample, projected)
        sample.any? do |id, meta|
          next false unless meta.key?(key)

          rows = projected[id].map(&:strip).reject(&:empty?)
          metadata_leaves(meta[key]).any? { |leaf| rows.any? { |row| value_traces?(leaf, row) } }
        end
      end

      # The scalar leaves of a metadata value (hash values and array
      # elements recursively; booleans and nulls carry no claim).
      def metadata_leaves(value)
        case value
        when Hash then value.values.flat_map { |inner| metadata_leaves(inner) }
        when Array then value.flat_map { |inner| metadata_leaves(inner) }
        # "650.0" (a float-typed year) traces as "650" — the containment
        # rule then reaches a signed bound ("-650").
        when String, Numeric then [value.to_s.strip.sub(/\A(-?\d+)\.0+\z/, '\1')].reject(&:empty?)
        else []
        end
      end

      # Equality, or containment either way past 3 characters — the
      # projections clean ("[London :" → "London") and parse
      # ("12800101" → 1280) but keep the claim's substance.
      def value_traces?(leaf, row)
        leaf == row || (row.size >= 3 && leaf.include?(row)) || (leaf.size >= 3 && row.include?(leaf))
      end

      # P59-0: no dating interval runs backwards. The 82-row reversed-bounds
      # cluster (elephantine/edr/coptic-scriptorium/iip/isicily/bfm) slipped
      # a bogus lect assignment past date-band containment before the
      # per-extractor repairs; any reversed row after them is a NEW defect
      # in whichever extractor the axis_source names.
      def reversed_axis_bounds
        return nil unless table?(@catalog, :document_axes)

        counts = @catalog[:document_axes]
                 .exclude(not_before: nil).exclude(not_after: nil)
                 .where { not_before > not_after }
                 .group_and_count(:axis_source)
                 .to_hash(:axis_source, :count)
        return nil if counts.empty?

        report = counts.sort.map { |source, count| "#{source}: #{count}" }.join(", ")
        Finding.new(
          kind: :reversed_axis_bounds, severity: :loud,
          message: "reversed dating bounds (not_before > not_after) in document_axes — " \
                   "#{report}; the named extractor mints defective intervals " \
                   "(repair at the extractor, then rebuild its lane; P59-0)"
        )
      end

      # P61-4 (D60-b's machine half, standing): the ~script axis claims the
      # HELD text's writing system, which makes every claim checkable — a
      # slice whose sampled bytes classify to a DIFFERENT dominant script is
      # a defective projection (a bad codemap/override row, or upstream
      # changed under it). The P60-1 census, made permanent.
      def script_surface_mismatch
        return nil unless table?(@catalog, :document_facets)

        mismatched = script_claims.filter_map do |value|
          claimed = value[/~([a-z]{4})/, 1]
          measured, share = Nabu::ScriptCheck.dominant(sampled_claim_texts(value))
          next if measured.nil? || measured == claimed

          "#{value}: bytes measure #{measured} #{(share * 100).round}%"
        end
        return nil if mismatched.empty?

        Finding.new(
          kind: :script_surface_mismatch, severity: :loud,
          message: "~script claims contradicted by their own bytes — #{mismatched.join('; ')} " \
                   "(the held-surface rule, D60-b: repair the projection row, then re-materialize)"
        )
      end

      def script_claims
        @catalog[:document_facets]
          .where(facet: "lect")
          .where(Sequel.like(:value, "%~%"))
          .distinct.select_map(:value)
      end

      def sampled_claim_texts(value)
        doc_ids = @catalog[:document_facets].where(facet: "lect", value: value).select(:document_id)
        @catalog[:passages]
          .where(document_id: doc_ids, withdrawn: false)
          .limit(SCRIPT_CHECK_SAMPLE)
          .select_map(:text)
      end

      # P61-4: the places analogue of reversed bounds — a pleiades-bearing
      # place_ref the local gazetteer no longer resolves (dump superseded a
      # place, or the ref was minted defective). Non-pleiades refs
      # (trismegistos, geonames) are outside the local index's scope by
      # design; an EMPTY index is the feature-off posture, never a flood.
      # P98-2 (the health triage): dangling refs partition into REVIEWED — recorded
      # in config/place_ref_errata.yml after verification against live
      # Pleiades (nonexistent ids, superseded/erratum tombstones) — and NEW.
      # New ones keep the loud alarm; reviewed ones fold into one info
      # rollup, so a verified upstream defect stops shouting without the
      # errata file ever being able to silence a fresh regression.
      def place_ref_findings
        dangling = dangling_place_refs
        return [] if dangling.nil?

        reviewed_ids = errata_ids("pleiades")
        fresh, reviewed = dangling.partition do |ref|
          Nabu::PlaceRefs.ids_in(ref, "pleiades").none? { |id| reviewed_ids.include?(id) }
        end
        [unresolvable_place_refs(fresh), reviewed_place_refs(reviewed)]
      end

      def dangling_place_refs
        return nil unless table?(@catalog, :document_axes) && table?(@catalog, :place_index)

        pleiades_rows = @catalog[:place_index].where(gazetteer: "pleiades")
        return nil if pleiades_rows.empty?

        known = pleiades_rows.select_map(:place_id).to_set
        # Both spellings of a pleiades claim — verbatim upstream URLs and
        # the P63-4 namespaced mints — through the ONE PlaceRefs reader.
        refs = @catalog[:document_axes]
               .exclude(place_ref: nil)
               .where(Sequel.like(:place_ref, "%pleiades.stoa.org/places/%") |
                      Sequel.like(:place_ref, "pleiades:%"))
               .distinct.select_map(:place_ref)
        refs.reject do |ref|
          Nabu::PlaceRefs.ids_in(ref, "pleiades").any? { |id| known.include?(id) }
        end
      end

      def unresolvable_place_refs(dangling)
        return nil if dangling.empty?

        Finding.new(
          kind: :unresolvable_place_refs, severity: :loud,
          message: "#{dangling.size} unresolvable pleiades ref#{'s' unless dangling.size == 1} in " \
                   "document_axes (ids absent from the gazetteer index) — e.g. " \
                   "#{dangling.first(3).join(' · ')}; re-derive the place index, repair the lane, " \
                   "or record a verified defect in config/place_ref_errata.yml"
        )
      end

      def reviewed_place_refs(reviewed)
        return nil if reviewed.empty?

        Finding.new(
          kind: :reviewed_place_refs, severity: :info,
          message: "#{reviewed.size} reviewed dangling pleiades ref#{'s' unless reviewed.size == 1} " \
                   "excluded (config/place_ref_errata.yml — verified upstream defects/tombstones)"
        )
      end

      def errata_ids(gazetteer)
        @errata_ids ||= {}
        @errata_ids[gazetteer] ||=
          if @place_ref_errata_path && File.exist?(@place_ref_errata_path)
            ((YAML.safe_load_file(@place_ref_errata_path) || {})[gazetteer] || {}).keys.to_set(&:to_s)
          else
            Set.new
          end
      end

      # P63-7: the era-bound-census discipline applied to nabu-places — a
      # registry row whose verbatim string no longer occurs in that source's
      # axes is stale knowledge (an upstream re-parse renamed the string, or
      # the row was seeded against a name that left the catalog). Soft: the
      # rows still validate; they just decide nothing anymore. No registry
      # synced = lane off, silent.
      #
      # P107 (the R-health rider — the 2026-09-28 false-positive class):
      # decisions born of the MINED lane (P96+ place-mine) occur in the
      # links journal's 「name」 details, not in document_axes — all 10
      # kanripo rows fired "orphaned" against a lane they never lived
      # in. A name now counts as occurring if EITHER surface carries it.
      #
      # The cost-law fallback (2026-10-20): the place mine WITHHOLDS the
      # candidates of names the registry rules region/rejected, so after a
      # re-mine those rows' names leave the edge details by design — the
      # mine's run row records the ruled names it still found
      # (params.ruled_out), and that counts as occurring. Before the next
      # re-mine the old edges still carry them; either way, no false alarm.
      # The probe reads the links UNION, so a place layer the owner moves
      # to the mined store keeps answering.
      def registry_orphan_names
        return nil unless @canonical_dir && table?(@catalog, :document_axes)

        registry = Nabu::Places.load_default(canonical_dir: @canonical_dir)
        return nil if registry.nil?

        orphans = []
        registry.sources.each do |slug|
          source_id = @catalog[:sources].where(slug: slug).get(:id) or next
          live = @catalog[:document_axes]
                 .where(document_id: @catalog[:documents].where(source_id: source_id).select(:id))
                 .exclude(place_name: nil).distinct.select_map(:place_name).to_set
          registry.decisions_for(slug).each_key do |name|
            next if live.include?(name) || mined_name?(name) || ruled_out_name?(name)

            orphans << "#{slug}: #{name}"
          end
        end
        return nil if orphans.empty?

        Finding.new(
          kind: :registry_orphan_names, severity: :soft,
          message: "#{orphans.size} nabu-places row#{'s' unless orphans.size == 1} whose verbatim " \
                   "string no longer occurs (e.g. #{orphans.first(3).join(' · ')}) — re-census the " \
                   "registry against the live names"
        )
      end

      def stats_drift
        return nil unless table?(@catalog, :source_stats) && table?(@catalog, :sources)

        sources = @catalog[:sources].order(:id).select_map(%i[id slug])
        return nil if sources.empty?

        id, slug = sources[@now.yday % sources.size]
        drift = stats_drift_pairs(id)
        return nil if drift.empty?

        detail = drift.map { |field, (stated, actual)| "#{field} stats=#{stated} actual=#{actual}" }.join(", ")
        Finding.new(
          kind: :stats_drift, severity: :loud,
          message: "source_stats drift on #{slug}: #{detail} — stats are derived and " \
                   "loader-maintained; a write path bypassed the loader (a bug — report it). " \
                   "nabu rebuild (or rebuild --incremental) re-derives"
        )
      end

      # {field => [stated, actual]} for the day's source: the document grain
      # always, the passage grain only under the cap and only when the doc
      # grain is already clean (one loud line at a time).
      def stats_drift_pairs(source_id)
        stats = Store::SourceStats.fetch(@catalog, source_id)
        drift = Store::SourceStats.document_truth(@catalog, source_id).filter_map do |field, actual|
          [field, [stats.fetch(field), actual]] if stats.fetch(field) != actual
        end.to_h
        if drift.empty? && stats.fetch(:live_passages) <= STATS_PASSAGE_PROBE_CAP
          actual = Store::SourceStats.passage_truth(@catalog, source_id)
          drift[:live_passages] = [stats.fetch(:live_passages), actual] if stats.fetch(:live_passages) != actual
        end
        drift
      end

      # -- the lect stats↔facet invariant (P106-7) ----------------------
      #
      # The 2026-09-26 incident: a killed rebuild committed LectFacets'
      # wholesale DELETE but died before the rewrite — the materialized
      # lect axis zeroed corpus-wide while lect_stats kept its stale rows,
      # and nothing went red for a day. Three pairings, one loud line at a
      # time: the stats claim staged documents so facet rows must exist
      # (the incident's exact signature); the per-key census must match
      # the facet it summarizes (write-time-census, now guarded); and an
      # override-RULED source holding live documents must have staged rows
      # (the ruling promises a materialized resolution).

      def lect_axis_dark
        return nil unless table?(@catalog, :lect_stats) && table?(@catalog, :document_facets)
        return nil unless @catalog[:lect_stats].where(kind: "lect").sum(:documents).to_i.positive?
        return nil unless @catalog[:document_facets].where(facet: Store::LectFacets::FACET).first.nil?

        Finding.new(
          kind: :lect_axis_dark, severity: :loud,
          message: "the lect axis is DARK: lect_stats claims staged documents but the lect facet " \
                   "holds zero rows — the killed-rebuild signature (2026-09-26). " \
                   "bin/nabu lect materialize or rake builders:refresh re-derives"
        )
      end

      def lect_census_drift
        return nil unless table?(@catalog, :lect_stats) && table?(@catalog, :document_facets)

        actual = lect_facet_truth
        # The all-zero case is lect_axis_dark's line (one loud line at a time).
        return nil if actual.empty? && @catalog[:lect_stats].where(kind: "lect").sum(:documents).to_i.positive?

        stated = @catalog[:lect_stats].where(kind: "lect").select_hash(:key, :documents)
        drift = (actual.keys | stated.keys).filter_map do |key|
          [key, stated[key].to_i, actual[key].to_i] if stated[key].to_i != actual[key].to_i
        end
        return nil if drift.empty?

        detail = drift.first(5).map { |key, s, a| "#{key} stats=#{s} actual=#{a}" }.join(", ")
        detail << " … #{drift.size - 5} more keys" if drift.size > 5
        Finding.new(
          kind: :lect_census_drift, severity: :loud,
          message: "lect_stats drift against the facet it summarizes: #{detail} — the census is " \
                   "derived in the same pass as the facet; a write path bypassed it (a bug — " \
                   "report it). bin/nabu lect materialize re-derives both"
        )
      end

      def lect_override_dark
        return nil if @lects.nil?
        return nil unless table?(@catalog, :documents) && table?(@catalog, :document_facets)

        dark = override_ruled_pairs.reject { |code, slug| pair_staged?(code, slug) }
        return nil if dark.empty?

        pairs = dark.first(5).map { |code, slug| "#{slug} (#{code})" }.join(", ")
        pairs << " … #{dark.size - 5} more" if dark.size > 5
        Finding.new(
          kind: :lect_override_dark, severity: :loud,
          message: "override-ruled sources with ZERO staged lect rows: #{pairs} — the ruling " \
                   "promises a materialized resolution for every live document. " \
                   "bin/nabu lect materialize or rake builders:refresh re-derives"
        )
      end

      # The mined-lane occurrence probe: a place-mine/place-link edge
      # whose detail carries the 「name」 marker. LIKE over the journal —
      # unindexed but bounded (health's low-seconds budget; ~10 names).
      def mined_name?(name)
        journal = links_journal or return false

        !journal[:links]
          .where(kind: %w[place-candidate place])
          .where(Sequel.like(:detail, "%「#{name}」%"))
          .first.nil?
      end

      # The fallback: a ruled name the latest place mine found and withheld
      # (its run row's params.ruled_out).
      def ruled_out_name?(name)
        @ruled_out_names ||= begin
          journal = links_journal
          rows = journal ? journal[:link_runs].where(producer: PlaceMine::PRODUCER).select_map(:params_json) : []
          rows.flat_map { |json| (JSON.parse(json)["ruled_out"] || {}).keys }.to_set
        end
        @ruled_out_names.include?(name)
      end

      # The links union (db/links + the mined layers, Store::LinkLayers).
      def links_journal
        return @links_journal if defined?(@links_journal)

        @links_journal = Store::LinkLayers.open_paths(links_path: @links_journal_path, mined_path: @mined_links_path)
      rescue Sequel::DatabaseError, Sequel::DatabaseConnectionError
        @links_journal = nil # hot-WAL/readonly failure — probe off, honestly
      end

      # -- the mined layers (the cost law, global) -----------------------------

      # One finding per mined layer — its age, its staleness against the
      # live catalog (member ingest identities, producer code), and an
      # orphaned-edge estimate from a cheap sample — plus one for heavy
      # runs still waiting in db/links.sqlite3. Info when current, soft
      # when stale/orphaned/waiting: a stale layer is honest, aged data,
      # re-mined only by the owner's `nabu links mine SCOPE`.
      def mined_layer_findings
        return [] unless @mined_links_path

        store = Store::MinedLinks.open_readonly(@mined_links_path)
        findings = Store::MinedLinks.layers(store).map { |layer| mined_layer_finding(store, layer) }
        findings << unmigrated_heavy_runs
        findings.compact
      rescue Sequel::DatabaseError, Sequel::DatabaseConnectionError
        [] # hot-WAL/readonly failure — census off, honestly
      ensure
        store&.disconnect
      end

      def mined_layer_finding(store, layer)
        staleness = MinedLayers.staleness(layer, catalog: @catalog)
        orphans, sampled = mined_orphans(store, layer)
        days = ((@now - layer.mined_at) / 86_400).floor
        notes = mined_member_notes(layer, staleness)
        notes << "STALE: producer code changed since the mine" if staleness.code_moved
        notes << "#{orphans} of #{sampled} sampled edges have an endpoint no longer in the catalog" if orphans.positive?
        stale = staleness.stale? || orphans.positive?
        notes << current_note(layer, staleness) if notes.empty?
        notes << "re-mine ≈ #{BoardView.format_duration(layer.seconds)}, measured" if stale && layer.seconds
        Finding.new(
          kind: :mined_layer, severity: stale ? :soft : :info,
          message: "mined layer #{layer.label}: #{layer.edges} edges mined #{layer.mined_at.strftime('%Y-%m-%d')} " \
                   "(#{days} day#{'s' unless days == 1} ago) — #{notes.join('; ')}" \
                   "#{" — `nabu links mine #{layer.scope}` re-mines it (owner-fired)" if stale}"
        )
      end

      # The member-identity half of a mined layer's notes, at the grain the
      # layer recorded (MinedLayers.staleness): the language slice (precise),
      # the per-source ingest identity (a layer mined before the slice —
      # its coarse claim kept, said so), or none at all.
      def mined_member_notes(layer, staleness)
        changed = staleness.changed
        return ["catalog identity unrecorded (#{layer.origin} layer) — known from its next mine"] if changed.nil?
        return [] if changed.empty?

        examples = changed.first(3).join(", ")
        if staleness.grain == :slice
          ["STALE: #{changed.size} member source(s)' #{slice_name(layer)} slice moved since (e.g. #{examples})"]
        else
          ["STALE: #{changed.size} member source(s) re-ingested since (e.g. #{examples}) — identity unrecorded " \
           "at slice grain, precise from its next mine"]
        end
      end

      # "current against the catalog", naming the re-ingested members the
      # slice probe cleared (the touches that no longer stale the layer).
      def current_note(layer, staleness)
        touched = staleness.touched.to_a
        return "current against the catalog" if touched.empty?

        "current against the catalog (#{touched.size} re-ingested member source(s), " \
          "#{slice_name(layer)} slice unchanged)"
      end

      def slice_name(layer) = layer.slice["lang"] || "all-language"

      # [orphaned, sampled]: endpoints of a sample of the layer's edges no
      # live catalog row (passage, document or dictionary entry) answers.
      def mined_orphans(store, layer)
        pairs = Store::MinedLinks.sample_edges(store, layer.run_ids, size: MINED_ORPHAN_SAMPLE)
        urns = pairs.flatten.uniq
        return [0, 0] if urns.empty?

        known = @catalog[:passages].where(urn: urns).select_map(:urn).to_set
        rest = urns.reject { |urn| known.include?(urn) }
        known.merge(@catalog[:documents].where(urn: rest).select_map(:urn)) unless rest.empty?
        rest = urns.reject { |urn| known.include?(urn) }
        if !rest.empty? && table?(@catalog, :dictionary_entries)
          known.merge(@catalog[:dictionary_entries].where(urn: rest).select_map(:urn))
        end
        [pairs.count { |from, to| !known.include?(from) || !known.include?(to) }, pairs.size]
      end

      # P152 (the cost law): the heavy local-meter shelf's age and
      # staleness — scanner code newer than the shelf's records, or held
      # texts that moved since their scan (sampled). Info when current;
      # soft when stale, naming the owner-fired re-run. nil without a shelf.
      def silver_meter_layer
        dir = @workdir_resolver.call(MeterShelf::SLUG)
        return nil unless dir && Dir.exist?(dir)

        shelf = MeterShelf.new(dir: dir)
        census = MeterShelf::Census.of(shelf)
        return nil if census.newest.nil?

        moved, sampled = silver_meter_moved(shelf)
        days = ((@now - Time.parse(census.newest)) / 86_400).floor
        notes = []
        notes << "STALE: #{census.old_code} line(s) scanned by an older scanner than #{Scansion::VERSION}" if
          census.old_code.positive?
        notes << "STALE: #{moved} of #{sampled} sampled scanned texts moved since their scan" if moved.positive?
        stale = !notes.empty?
        notes << "current against the catalog" unless stale
        Finding.new(
          kind: :silver_meter_layer, severity: stale ? :soft : :info,
          message: "silver meter shelf: #{census.scanned} scanned line(s), newest #{census.newest[0, 10]} " \
                   "(#{days} day#{'s' unless days == 1} ago), #{shelf.armed? ? 'armed' : 'not armed'} — " \
                   "#{notes.join('; ')}#{' — `nabu scan-meter --run` re-scans (owner-fired)' if stale}"
        )
      rescue MeterShelf::FormatError => e
        Finding.new(kind: :silver_meter_layer, severity: :anomaly,
                    message: "silver meter shelf unreadable: #{e.message}")
      end

      # [moved, sampled]: scanned shelf records whose passage sha no longer
      # matches the live (or any) catalog row.
      def silver_meter_moved(shelf)
        sample = shelf.latest_by_urn.values.select { |r| r.passage? && r.scanned? }.first(SILVER_METER_SAMPLE)
        return [0, 0] if sample.empty? || !@catalog.table_exists?(:passages)

        live = @catalog[:passages].where(urn: sample.map(&:urn), withdrawn: false).select_hash(:urn, :content_sha256)
        [sample.count { |r| live[r.urn] != r.content_sha256 }, sample.size]
      end

      # Heavy runs the one-time move has not taken yet.
      def unmigrated_heavy_runs
        journal = @links_journal_path && Store::LinksJournal.open_readonly(@links_journal_path)
        return nil if journal.nil?

        runs = Store::LinksJournal.run_ids_for(journal, producers: MinedLayers.heavy_producers).size
        return nil if runs.zero?

        Finding.new(
          kind: :mined_layers_unmigrated, severity: :soft,
          message: "#{runs} heavy run(s) still in db/links.sqlite3 — `nabu links migrate-mined` moves them " \
                   "into local/mined-links.sqlite3 (the rebuild preserves them meanwhile, never re-mines them)"
        )
      ensure
        journal&.disconnect
      end

      # {facet value => live-document count}, exactly the derive_stats!
      # aggregation (withdrawn documents excluded).
      def lect_facet_truth
        @catalog[:document_facets]
          .join(:documents, id: :document_id)
          .where(Sequel[:document_facets][:facet] => Store::LectFacets::FACET,
                 Sequel[:documents][:withdrawn] => false)
          .group(Sequel[:document_facets][:value])
          .select { [document_facets[:value].as(:key), count.function.*.as(:documents)] }
          .to_hash(:key, :documents)
      end

      # Every live (language, source slug) pair whose lect resolution is
      # RULED by a per-source override to a non-identity node.
      def override_ruled_pairs
        @catalog[:documents]
          .join(:sources, id: Sequel[:documents][:source_id])
          .where(Sequel[:documents][:withdrawn] => false)
          .exclude(Sequel[:documents][:language] => nil)
          .distinct
          .select_map([Sequel[:documents][:language], Sequel[:sources][:slug]])
          .select do |code, slug|
            @lects.override_tier(slug, code) && @lects.resolve(code, source: slug) != code
          end
      end

      def pair_staged?(code, slug)
        docs = @catalog[:documents]
               .join(:sources, id: Sequel[:documents][:source_id])
               .where(Sequel[:documents][:language] => code, Sequel[:documents][:withdrawn] => false,
                      Sequel[:sources][:slug] => slug)
               .select(Sequel[:documents][:id])
        !@catalog[:document_facets]
          .where(facet: Store::LectFacets::FACET, document_id: docs)
          .first.nil?
      end

      # -- pending migrations (global) -----------------------------------------

      def pending_migrations(db, dir, label, remedy)
        return nil if db.nil? || !table?(db, :schema_info)

        applied = db[:schema_info].get(:version).to_i
        latest = Dir[File.join(dir, "*.rb")].map { |path| File.basename(path).to_i }.max.to_i
        return nil if applied >= latest

        Finding.new(
          kind: :pending_migrations, severity: :soft,
          message: "#{label} migrations pending: schema at #{applied}, latest is #{latest} — #{remedy}"
        )
      end

      # -- stale open run rows (global) ----------------------------------------

      # Soft, never loud: the row is history — whatever the dead run left in
      # the catalog is judged by the per-source checks (a later run of the
      # source supersedes it; a row with loaded_at set died AFTER its load,
      # so its index slice / lane refreshes may never have run).
      def stale_open_runs
        return nil unless table?(@ledger, :runs)

        cutoff = @now - STALE_OPEN_RUN_SECONDS
        rows = @ledger[:runs].where(status: "running").where { started_at < cutoff }
                                                      .order(:started_at, :id).all
        return nil if rows.empty?

        Finding.new(kind: :stale_open_runs, severity: :soft, message: stale_open_runs_message(rows))
      end

      def stale_open_runs_message(rows)
        count = rows.size
        examples = rows.first(STALE_OPEN_RUN_EXAMPLES)
                       .map { |row| "#{row[:source_slug]} (#{row[:kind]}, #{stamp(row[:started_at])})" }
        after_load = rows.count { |row| row.key?(:loaded_at) && row[:loaded_at] }
        died = after_load == 1 ? "died after its load" : "died after their load"
        load_note = after_load.zero? ? "" : "; #{after_load} #{died} (index/lanes may lag — re-sync)"
        "#{count} run row#{'s' unless count == 1} still \"running\" #{STALE_OPEN_RUN_SECONDS / 3_600} h+ " \
          "after start — killed runs nobody noticed (e.g. #{examples.join(' · ')})#{load_note}; " \
          "a later run of the source supersedes the row — re-run any source without one, " \
          "then close the rows: bin/nabu runs close-stale"
      end

      # -- the backup alarm and the space forecast (global) ---------------------

      # Loud per copy whose last VERIFIED run is past its threshold, or
      # that has none on record (Store::BackupRuns) — on a box that keeps
      # backups. A copy within its threshold says nothing here.
      def backup_age
        alarms = Store::BackupRuns.watched_alarms(@ledger, target: @backup_target,
                                                           transfer_target: @transfer_target, now: @now)
        alarms.select(&:loud?).map do |alarm|
          Finding.new(kind: :backup_age, severity: :loud, message: alarm.line.delete_prefix("⚠ "))
        end
      end

      # Loud when free space is below the largest whole-library pass.
      def space_short
        verdict = @space&.call
        return nil unless verdict&.short?

        Finding.new(kind: :space_short, severity: :loud, message: verdict.line.delete_prefix("⚠ "))
      end

      # -- shared lookups -------------------------------------------------------

      def latest_run(slug)
        return nil unless table?(@ledger, :runs)

        @ledger[:runs].where(source_slug: slug).order(Sequel.desc(:id)).first
      end

      def any_ok_run?(slug)
        return false unless table?(@ledger, :runs)

        @ledger[:runs].where(source_slug: slug, status: "succeeded").any?
      end

      def source_row(slug)
        return nil unless table?(@catalog, :sources)

        @catalog[:sources].where(slug: slug).select(:id).first
      end

      def live_documents(slug)
        source = source_row(slug)
        return 0 if source.nil? || !table?(@catalog, :documents)

        @catalog[:documents].where(source_id: source[:id], withdrawn: false).count
      end

      def dictionary_entries(slug)
        source = source_row(slug)
        return 0 if source.nil? || !table?(@catalog, :dictionary_entries)

        @catalog[:dictionary_entries].where(dictionary_id: dictionary_ids(source), withdrawn: false).count
      end

      def reflex_rows(slug, descendants_only: false)
        source = source_row(slug)
        return 0 if source.nil? || !table?(@catalog, :dictionary_reflexes)

        entry_ids = @catalog[:dictionary_entries].where(dictionary_id: dictionary_ids(source)).select(:id)
        rows = @catalog[:dictionary_reflexes].where(dictionary_entry_id: entry_ids)
        rows = rows.where(relation: nil) if descendants_only
        rows.count
      end

      def dictionary_ids(source)
        @catalog[:dictionaries].where(source_id: source[:id]).select(:id)
      end

      # The adapter's declaration that its parser extracts reflexes. Resolution
      # can fail for an unloadable adapter class — health must report on, not
      # crash over, a misconfigured registry line, so that reads as "no".
      def reflex_bearing?(entry)
        klass = entry.adapter_class
        klass.respond_to?(:reflex_bearing?) && klass.reflex_bearing?
      rescue Nabu::ValidationError
        false
      end

      # Same tolerance for the content kind: an unloadable adapter class
      # reads as the plain passage default.
      def content_kind(entry)
        entry.adapter_class.content_kind
      rescue Nabu::ValidationError
        :passages
      end

      def derived_records(kind)
        table = DOSSIER_TABLES.fetch(kind)
        return 0 unless table?(@catalog, table)

        @catalog[table].count
      end

      def urn_notes
        return 0 unless table?(@catalog, :urn_notes)

        @catalog[:urn_notes].count
      end

      def dossier_files(slug)
        Dir.glob(File.join(@workdir_resolver.call(slug), "*.md")).size
      end

      def table?(db, name)
        !db.nil? && db.table_exists?(name)
      end

      def stamp(time)
        time.respond_to?(:strftime) ? time.strftime("%Y-%m-%d %H:%M") : time.to_s
      end
    end
  end
end
