# frozen_string_literal: true

require "test_helper"

# THE DERIVABILITY LAW's writer guards (P71-5; the lects_test callsite
# pattern): persistent state may enter the tree only through the
# sanctioned gateways, and SQLite handles open only through Store's
# gate. A new writer cannot appear without deliberately touching an
# allowlist here — which is the moment its law classification gets
# asked.
class DerivabilityWritersTest < Minitest::Test
  LIB = File.expand_path("../lib", __dir__)

  # (a) Sequel connections: store.rb is the ONE opener (WAL, timeouts,
  # readonly discipline live there). Everything else asks Store.
  def test_sequel_opens_only_through_store
    offenders = grep_files(/Sequel\.(connect|sqlite)\b/).reject { |f| f == "nabu/store.rb" }
    assert_empty offenders,
                 "Sequel opened outside Store's gate: #{offenders.join(', ')} — use " \
                 "Store.connect(..., readonly: true/false)"
  end

  # (b) Journal rows carry config write-throughs: only these callsites
  # may mint lect assignments (cli writes through LectRulings first;
  # the appliers replay config; the test-support rig is suite-only).
  ASSIGN_ALLOWLIST = %w[nabu/cli/lect.rb nabu/lect_rules.rb nabu/lect_dates.rb nabu/lect_rulings.rb].freeze

  def test_lect_journal_assign_callsites_are_allowlisted
    offenders = grep_files(/LectJournal\.assign!/) - ASSIGN_ALLOWLIST - ["nabu/store/lect_journal.rb"]
    assert_empty offenders,
                 "LectJournal.assign! called from #{offenders.join(', ')} — new journal writers " \
                 "must keep the local/config write-through in view (P70-2)"
  end

  # (c) Persistent-file writers: the sanctioned gateway census. Fetch
  # arms and adapters write canonical/ inside #fetch; the four shelves +
  # ingest write local/shelves/; the write-through modules write
  # local/config/; ops/ and data_build/ write generated repo/site (the
  # skill pack writes skills/*/SKILL.md, managed lanes only once seeded) or
  # caller-named output (places_lpf_builder writes its GeoJSON/TSV into
  # the runner's caller-named dataset dir — P73-5; readme_index rewrites
  # the generated dataset table between markers in the caller-named
  # clone's README.md — the runner/caller-named-output law kind, owner
  # correction 2026-10-17 after the hand table went a release stale);
  # fixture_sentinel
  # writes test fixtures; local_migration executes the P71 layout move;
  # ops/drill writes its evidence files (report.txt, verify-issues.tsv)
  # into its OWN tmp workspace, and its workspace sweep (P77-r14)
  # salvages those same small files into the caller-named drill-log
  # home (~/Library/Logs/nabu via the rake harness) before removing a
  # superseded workspace — disposable ops evidence, never a permanent
  # folder (P77-r10/r14). The two P78 wikisource adapters
  # (ko_wikisource_mk, viet_wikisource) write their fetched page
  # envelopes into canonical/ inside Adapter#fetch — the sanctioned
  # canonical gateway, the burman/wiki_fetch law kind. The P116-2
  # South Slavic family writes through its one shared base
  # (slavic_wikisource) inside Adapter#fetch — the same law kind.
  # corpus_corporum_fetch (P80-2) writes canonical/<slug>/texts/ +
  # attic + its state checkpoint inside Adapter#fetch — the
  # elephantine_fetch law kind. menota_fetch (P82-1) writes
  # canonical/<slug>/texts/ + the MUFI entity table + attic + its
  # catalogue checkpoint inside Adapter#fetch — the same
  # elephantine/corpus-corporum law kind. cme_fetch (P82-2) writes
  # canonical/cme/texts/ (tmp+rename) + attic copies + its state
  # ledger inside Adapter#fetch — the derom_fetch law kind, its
  # fifth crawl sibling. eebo_tcp_fetch (P83-1) writes
  # canonical/eebo-tcp/texts/<phase>/<stem>/ (per-zip ZipFetch staging
  # + tmp discipline), the ID-list/DTD sidecars (tmp+rename), attic
  # copies and its state ledger inside Adapter#fetch — the
  # zip_fetch/corpus_corporum law kind at zip grain; its adapters/
  # subclass tcp_box_fetch (evans-tcp, ecco-tcp) writes the same set into
  # canonical/<slug>/texts/<class>/<stem>/ plus its own state ledger —
  # the same law kind. lemma_shelf (P84-1)
  # is the FIFTH local-shelf gateway: it writes the silver-lemma
  # enricher's non-derivable model output as JSONL shards
  # (tmp+validate+rename) plus its campaign checkpoint under
  # local/shelves/local-lemmas/ — the shelf-gateway law kind at machine
  # grain, the corpus-corporum checkpoint kind for state. date_shelf
  # (P122-1) is the SIXTH local-shelf gateway: it writes model/tool date
  # estimates as JSONL shards (tmp+validate+rename) plus the owner's
  # projection arm marker under local/shelves/local-dates/ — the
  # shelf-gateway law kind at document grain. meter_shelf (P152) is the
  # EIGHTH local-shelf gateway: it writes the scansion lane's heavy-derived
  # verdicts as JSONL shards (tmp+validate+rename) plus the owner's
  # projection arm marker under local/shelves/local-meter/ — the
  # shelf-gateway law kind at passage grain. The P80-8 ctilc
  # adapter writes its crawled works (tmp+rename) and their replacement
  # attic copies into canonical/ inside Adapter#fetch — the riig crawl
  # law kind. seal_fetch (P89-3) writes canonical/seal/texts/
  # (tmp+rename) + the search-index sidecars + attic copies + its state
  # ledger inside Adapter#fetch — the cantigas_fetch law kind, its
  # fourth crawl sibling. aio_fetch (P154) writes canonical/aio/records/
  # (JSON + page pairs, tmp+rename) + the listing sidecars + attic copies
  # + its .aio-fetch.json ledger inside Adapter#fetch — the seal_fetch law
  # kind, its REST-listing sibling. runesdb_lido_fetch (P160) writes
  # canonical/runesdb/lido/<id>.xml (one LIDO record per find, tmp+rename,
  # never re-fetched once on disk) + its .lido-fetch.json ledger inside
  # Adapter#fetch — the aio_fetch law kind, its per-record sibling (no
  # listing, never-delete). statutes_realm_fetch (P160-7) writes
  # canonical/statutes-realm/vol<V>/ act pages (tmp+rename) + the toc/
  # sidecars + attic copies + its .statutes-realm-fetch.json ledger inside
  # Adapter#fetch — the aio_fetch law kind, its HTML-TOC sibling.
  # dicta_library_fetch writes canonical/dicta-library/books/ — one
  # manifest-entry sidecar + text zip per book (the vocalized zip only
  # when the text zip is empty), tmp+rename, never re-fetched or deleted —
  # + its .dicta-library-fetch.json ledger inside Adapter#fetch — the
  # poma_fetch law kind, its manifest-driven sibling.
  # ben_yehuda_period_fetch writes ONE file, canonical/ben-yehuda/
  # periods.json (tmp+rename, rewritten only when the band lists change) —
  # upstream's period taxonomy read off the site's author browse inside
  # Adapter#fetch, declared in the adapter's materialized_paths — the
  # file_fetch law kind, a pinned sidecar beside the git tree.
  # korp_fetch (vks, 2026-10-21) writes
  # canonical/vks/texts/<CORPUS>/*.jsonl (a .korp-staging tree swapped in
  # whole) + attic copies + its .korp-fetch.json ledger inside
  # Adapter#fetch — the iness_fetch law kind (an API harvest, sha-pinned
  # by content). The P96-4 cbdb adapter writes
  # canonical/cbdb/ inside Adapter#fetch — the downloaded zip
  # (removed after unpack), the unpacked sqlite artifact, and the
  # .cbdb-fetch.json sha pin — the zip_fetch/file_fetch law kind
  # with a latest.json self-pinning channel. The P107 five:
  # scripta_bulgarica_fetch writes canonical/scripta-bulgarica/
  # (pager index sidecars + sources/<slug>.html mirrors) inside
  # Adapter#fetch — the cantigas_fetch law kind, its fifth crawl
  # sibling; the iedc / shkz / altaica-shm adapters move ONE
  # UrlDownload-fetched file each to its house name inside
  # Adapter#fetch (FileUtils.mv, the burman_concordance law kind);
  # atmo does the same for its index + the 18 transcripts it lists;
  # the P108 trio (kouigenji's 54 maki, kokubunken's three TEIs,
  # nrct's one CSV) move UrlDownload fetches to house names the
  # same way — the burman_concordance law kind.
  # corpus_coranicum_clone writes ONE file per clone-sharing source,
  # canonical/<slug>/corpus-coranicum.pin.json, inside Adapter#fetch:
  # the sha of the sibling corpus-coranicum clone the source read —
  # the file_fetch law kind (a pinned sidecar, declared in
  # materialized_paths).
  # canonical_identity_cache (P116) writes ONE derived file,
  # db/canonical_identities.json (tmp+rename): the census-keyed memo of
  # plain-tree canonical identities — the DERIVED law kind (a pure
  # function of canonical/ + code; deletable at any time, a miss re-hashes).
  # Its sibling git_identity_cache writes ONE derived file,
  # db/git_identities.json (tmp+rename): the census-keyed memo of embedded
  # git repos' identity tokens — the same DERIVED law kind (a miss pays the
  # full git call).
  # ops/stamp_diff (`rake stamps:rebless_by_diff`) writes only inside its
  # own Dir.mktmpdir: the base trees `git archive` extracts and the running
  # formula file copied into one of them, removed with the directory — no
  # persistent file. Its stamps go through Store::DerivationStamp.
  # same way — the burman_concordance law kind. The P116-3 Slavic
  # wikisource family base (slavic_wikisource) writes page envelopes
  # (tmp+rename) + its .<slug>-fetch.json pin into canonical/<slug>/
  # inside Adapter#fetch, and the pl Brückner lane writes its stub index
  # + scan envelopes under canonical/pl-wikisource/bruckner/ from that
  # same fetch — the ja/zh-wikisource law kind. P120-2's ban_wikisource
  # (that base's ProofreadPage sibling) writes one Index envelope per
  # manuscript (tmp+rename) + the same pin, likewise inside its fetch. P117's litopys_fetch
  # writes the censused Izbornyk pages (verbatim windows-1251, tmp+rename,
  # site paths) + its .litopys-fetch.json pin into canonical/litopys/
  # inside Adapter#fetch — the titus_fetch law kind.
  # same fetch — the ja/zh-wikisource law kind. mdz-protestant
  # writes IIIF manifests + per-page hOCR (tmp+rename) and its
  # .mdz-crawl.json ledger into canonical/mdz-protestant/ inside
  # Adapter#fetch — the ndl-kotenseki crawl law kind. P160-6's korpus16
  # writes the fran.si index + portal pages under map/, the raw reading
  # pages under books/<id>/ (tmp+rename) and its .korpus16-crawl.json
  # ledger into canonical/korpus16/ inside Adapter#fetch — the same
  # crawl law kind (the vakk sibling). P165's nb-no writes the cone
  # census.tsv, the api.nb.no item records + ALTO lists and the gzipped
  # per-page ALTO under items/<id>/ (tmp+rename) and its .nb-crawl.json
  # ledger into canonical/nb-no/ inside Adapter#fetch — the same crawl
  # law kind.
  # same fetch — the ja/zh-wikisource law kind. The P117-2
  # elektire_fetch writes canonical/elektire/ (the WP-JSON listing
  # pages under index/ + epub/<slug>.epub books, tmp+rename, and its
  # .elektire-fetch.json pin) inside Adapter#fetch — the cantigas_fetch
  # law kind, its sixth crawl sibling.
  # same fetch — the ja/zh-wikisource law kind. The archive.org
  # scan-shelf base (ia_scan_shelf) writes each census item's hOCR
  # derivative pair (.part + rename, whole item or nothing) under
  # canonical/<slug>/<identifier>/ inside Adapter#fetch — the same
  # canonical-gateway law kind. The P124-1 bu_ajami_fetch writes
  # canonical/bu-ajami/ (the NEH Ajami item pages under items/ + their
  # transcription PDFs under files/, .part + rename, and its
  # .bu-ajami-fetch.json pin) inside Adapter#fetch — the elektire_fetch
  # WP-JSON crawl law kind. The P160 adapters/leme_fetch writes
  # canonical/leme/ (the DSpace item records under items/ + each item's
  # MD5-checked XML under xml/, .part + rename, and its .leme-fetch.json
  # pin) inside Adapter#fetch — the same crawl law kind. The damos adapter writes canonical/damos/
  # (the POSTed listing under map/ + items/<id>.json, tmp+rename, and
  # its .damos-crawl.json ledger) inside Adapter#fetch — the
  # ndl-kotenseki crawl law kind. The itkc-catalog module writes
  # canonical/itkc-catalog/ (the OpenAPI 서지 response pages under
  # <section>/<start>.xml, tmp+rename, stale pages renamed into .attic/)
  # inside Adapter#fetch — the same crawl law kind. The hetkonk module
  # writes canonical/hetkonk/ (one query answer per CTH span at
  # span-NN.html, tmp+rename, stale spans renamed into .attic/) inside
  # Adapter#fetch — the same crawl law kind. The P164
  # mnc_wikisource adapter writes canonical/mnc-wikisource/ (one api.php
  # page envelope per member under pages/<pageid>.json, tmp+rename, and
  # its .wiki-fetch.json pin) and shiratori_shm writes ONE NDL book
  # (books/1184344.json, .part + rename) inside Adapter#fetch — the
  # ja/zh-wikisource and ndl-kotenseki canonical-gateway law kinds.
  # The tr_wikisource adapter writes canonical/tr-wikisource/ the same
  # way (one api.php page envelope per admitted page under
  # pages/<pageid>.json and its fetch-state pin) inside Adapter#fetch.
  # The newar_wikisource adapter writes canonical/newar-wikisource/ the
  # same way (one envelope per Index under indexes/<pageid>.json with its
  # Commons page and Page: pages, the poem pages under poems/, the
  # category listing members.json, tmp+rename, and its fetch-state pin)
  # inside Adapter#fetch — the canonical-gateway law kind.
  # The makhzan fetch writes canonical/makhzan/ (the metadata TSV, the
  # ALTO/METS members under Doc<id>/, its .makhzan-fetch.json state and
  # the .attic/ of upstream deletions) through the fetch gateway.
  # The P165 wellcome adapter writes canonical/wellcome/ inside
  # Adapter#fetch: the catalogue snapshot (works.json.gz, streamed to
  # .part + rename) and its .wellcome-census.json pin, the derived
  # census.tsv (tmp + rename, a declared materialization), the text zips
  # (zips/<bnumber>.zip, .part + rename); its .wellcome-crawl.json ledger
  # is written by the paced-crawl engine — the ndl-kotenseki crawl law kind.
  # The niupepa adapter writes canonical/niupepa/ inside Adapter#fetch: the
  # Greenstone census pages under map/ (the series classifier + one listing
  # per series, each written only after its truncation defense) and the
  # issue page XML under issues/<oid>.xml (tmp+rename); its
  # .niupepa-crawl.json ledger is written by the paced-crawl engine — the
  # same crawl law kind.
  # The comma adapter writes canonical/comma/ inside Adapter#fetch: the
  # dataset card (dataset-card.md), the vendored selection
  # (selection.json, written last), the sample scope's verbatim upstream
  # lines under sample/<Q-id>.jsonl, and in the all scope the pinned parts
  # with their index and stamp under parts/ (tmp+rename) — the fetched
  # asset, the same law kind.
  # The nrich-geumseokmun adapter writes canonical/nrich-geumseokmun/ inside
  # Adapter#fetch: the Open API census ranges under catalog/rows-*.xml
  # (written only after the whole census passed its truncation defense)
  # and the record pages under inscriptions/<ksm_idx>.html.gz (gzipped,
  # tmp+rename); its .nrich-geumseokmun-crawl.json ledger is written by the
  # paced-crawl engine — the same crawl law kind.
  # The arak29-bible adapter writes canonical/arak29-bible/ inside
  # Adapter#fetch: the book index under book/index.html (written only after
  # its truncation defense) and the chapter and note pages under
  # book/<page>.htm (tmp+rename); its .arak29-bible-crawl.json ledger is
  # written by the paced-crawl engine — the same crawl law kind.
  # The hawramani-lexicon adapter writes canonical/hawramani-lexicon/ inside
  # Adapter#fetch: the admitted dictionaries' index pages under
  # indexes/<code>.html (written only after every page passed its
  # truncation defense) and the entry posts under entries/<post>.html.gz
  # (gzipped, tmp+rename); its .hawramani-lexicon-crawl.json ledger is
  # written by the paced-crawl engine — the same crawl law kind.
  # The e-rara adapter writes canonical/e-rara/ inside Adapter#fetch: the
  # dropped title list (moved in by ManualDrop with its .manual-fetch.json
  # pin), each work's METS under works/<otid>.xml and each title's MODS
  # record + plain text under records/ and text/ (.part + rename); its two
  # ledgers are written by the paced-crawl engine — the same crawl law kind.
  # The ntvmr adapter writes canonical/ntvmr/ inside Adapter#fetch: the
  # INTF Liste (liste.xml, written only after its truncation defense) with
  # its dated .ntvmr-census.json manifest, and the transcript TEI under
  # transcripts/<docID>.xml (tmp+rename); its .ntvmr-crawl.json ledger is
  # written by the paced-crawl engine — the same crawl law kind.
  # The coptot adapter writes canonical/coptot/ inside Adapter#fetch: the
  # room's Liste (liste.xml, written only after its truncation defense)
  # with its dated .coptot-census.json manifest, and the transcript TEI
  # under transcripts/<docID>.xml (tmp+rename); its .coptot-crawl.json
  # ledger is written by the paced-crawl engine — the same crawl law kind.
  # The crm14 adapter writes canonical/crm14/ inside Adapter#fetch: the
  # listing pages (listing/<start>.json, written only after the whole
  # listing passed its truncation defense) with the dated
  # .crm14-census.json manifest, and each charter's doc-content pages under
  # charters/<uniqueID>/ (a .tmp directory renamed into place); its
  # .crm14-crawl.json ledger is written by the paced-crawl engine — the
  # same crawl law kind.
  # The igntp adapter writes canonical/igntp/ inside Adapter#fetch, through
  # the shared IgntpDeposits base (igntp_deposits.rb, which the eData-deposit
  # sources share): each deposit zip's transcription members under their
  # book directory, or a files deposit's pinned files (tmp+rename; a held
  # file with other bytes is copied into the attic first) and one
  # .<slug>-fetch[-<deposit>].json pin record per deposit — the zip-fetch
  # law kind.
  # credentials (Nabu::Credentials) writes ONE instance file,
  # local/config/credentials.yml (tmp born mode 600 + chmod + rename),
  # driven only by the `nabu creds set` gateway — the local/config
  # write-through law kind (grant_gate's grants.yml sibling); never db/.
  # The ig-cyprus adapter writes its crawled IG XV 1,1 records
  # (canonical/ig-cyprus/documents/, tmp+rename) inside Adapter#fetch —
  # the riig crawl law kind.
  # lotsawa_fetch writes canonical/lotsawa-house/ (text pages under
  # pages/<lang>/, the listing pages under catalog/<lang>/, tmp+rename;
  # attic copies + its .lotsawa-fetch.json ledger) inside Adapter#fetch —
  # the otdo_fetch crawl law kind.
  # glt_fetch writes canonical/glt/ (the two index pages, the listed
  # texts/<shelf>/<page>.html service pages, tmp+rename; attic copies +
  # its .glt-fetch.json ledger) inside Adapter#fetch — the same crawl law
  # kind.
  # cantus_fetch writes canonical/cantus/ (the json-sources manifest, the
  # paged browse listing, one CSV export per manuscript source, tmp+rename;
  # attic copies of replaced exports + its .cantus-fetch.json ledger)
  # inside Adapter#fetch — the same crawl law kind.
  # The paramara adapter writes canonical/paramara/ (the community
  # listing records.json and each text record's <record id>/<file>.txt,
  # tmp+rename, never deleting) inside Adapter#fetch — the same crawl
  # law kind.
  # hf_rows_fetch writes canonical/<slug>/<release>/ (the regrouped
  # text-column volume files, the revision-pinned card sidecars,
  # tmp+rename; attic copies + its .hf-rows-fetch.json ledger; the
  # .rows-staging/ page cache it clears on completion) inside
  # Adapter#fetch — the same crawl law kind.
  # pleias_shard_fetch writes canonical/pleias-french-books/ (the pinned
  # tree.json listing, the dataset-card.md sidecar, per-shard catalogue
  # + stamp files, the cone's books/<ark>.json.gz, tmp+rename; the
  # .staging/ shard it deletes once cut) inside Adapter#fetch, driven by
  # the paced-crawl engine — the same crawl law kind.
  # zip_range_fetch writes the SELECTED members of a remote zip (read by
  # HTTP Range, CRC-checked, tmp+rename), attic copies and its
  # .zip-range-fetch.json pin into canonical/<slug>/<unit>/ inside
  # Adapter#fetch — the zip_fetch law kind (the fetched asset, verbatim).
  # the riig crawl law kind. The vakk adapter writes canonical/vakk/
  # (the text list under map/, tmp+rename, and the crawled reading/info
  # pages as texts/<kood>/*.html.gz, gzip tmp+rename, plus its
  # .vakk-crawl.json ledger) inside Adapter#fetch — the ndl-kotenseki
  # crawl law kind.
  # model_shelf (the model-output convention) is the SEVENTH local-shelf gateway: it writes paid
  # model output + per-run provenance (config.json tmp+rename once per
  # run; costs.tsv / outputs.jsonl append-only, fsynced per call; the
  # torn.log set-aside) under local/shelves/local-model-output/ — the
  # shelf-gateway law kind (non-derivable: money to regenerate).
  # model_budget (same convention) writes ONE instance file,
  # local/config/model_budget.yml (tmp+rename), driven by `nabu
  # model-budget --cap` and ModelCall's per-call spend booking — the
  # local/config write-through law kind (the shed_acceptance sibling).
  # ops/parallels_bench writes its machine-readable sidecar (one JSON
  # report) to the caller-named path, default db/bench/ — the DERIVED
  # law kind (a deterministic function of catalog + links + seed + code;
  # deletable, a rerun re-mints it).
  # ANY new file here is a deliberate allowlist decision, not a
  # drive-by.
  # The scan-indexed wikisource base (indexed_wikisource) commits its held
  # page envelopes and writes its cone.json sidecar (the drawn pages + the
  # Index verdict table, tmp+rename, a declared materialization) into
  # canonical/<slug>/ inside Adapter#fetch — the slavic_wikisource law kind.
  # etruscan_loans vendors its repo-curated config/etruscan_loans.yml into
  # canonical/etruscan-loans/ (byte copy, tmp+rename) inside Adapter#fetch —
  # the sabellic_loans law kind (a declared materialization of the curation).
  # dprr writes its two SPARQL answers (persons.json, dates.json) and the
  # .dprr-fetch.json state pin into canonical/dprr/ inside Adapter#fetch —
  # the cbdb law kind (the fetched asset, verbatim).
  # pna writes the Zenodo v3 record's three files (Networks.zip,
  # SupplementaryData.zip, README.txt — sha256-pinned, verbatim) and the
  # .pna-fetch.json state pin into canonical/pna/ inside Adapter#fetch —
  # the same law kind.
  # jaschke_1881 writes the archive.org item's PDF and page map (sha1-pinned
  # to files.xml, verbatim, tmp+rename) into canonical/jaschke-1881/ inside
  # Adapter#fetch — the same law kind.
  # demo_build writes the demo slice (rake demo:build) into its OWN output
  # directory (default tmp/demo, gitignored): a copy of config/, a
  # self-relative nabu.yml, the kept registry-instrument trees, and the
  # demo-census.json — a SHIPPING artifact outside the three permanent
  # folders, derived wholesale by re-running the task (the DERIVED law
  # kind; it never writes the box's own canonical/, db/ or local/).
  # hmml_reading_room (P154) cuts its declared materialization, scope/
  # (records.jsonl + census.json, staged in a temp dir and moved in
  # whole), from the FileFetch-held weekly zip into
  # canonical/hmml-reading-room/ inside Adapter#fetch — the aclt
  # extraction law kind (a pure function of the held zip + code).
  # sources_table writes the tracked site include
  # site/_includes/sources_table.md — a pure projection of config/sources/
  # + the hand notes it only reads (the DERIVED law kind, like axis_pages).
  # source_descriptions writes the tracked site data file
  # site/_data/source_descriptions.yml — a projection of the local-source
  # dossier descriptions (read only, through SourceShelf), cut to table
  # cells and refused where they fail the public-hygiene rules; the
  # DERIVED law kind, like sources_table, which reads it.
  # paced_crawl (the paced-crawl engine, architecture §19) writes ONE file:
  # its lane's crawl ledger (the terminal-class id arrays + the last_slice
  # report, tmp+rename) into canonical/<slug>/ inside the adapter's
  # Adapter#fetch — the ndl-kotenseki crawl law kind; the payloads stay
  # the adapter's own fetch_one writes.
  # index_watcher writes the supervised writer's TRANSIENT heartbeat file
  # (db/.index-writer-<pid>.heartbeat — the last progress event, its mtime
  # the tick age the forked watcher reads), removed when the supervised
  # command ends, plus its lines into a caller-named log file when one is
  # given (the suite; the full rebuild's run log) — run-scoped scratch,
  # never persistent state.
  # ops/reconstruction/manifest writes ONE file, the portable reference
  # manifest, only to a caller-named path (--out, or the export
  # destination beside the materialized backup set) — an EXPORT, derived
  # on demand from the catalog + source_stats + the backup-set digests,
  # never written into db/, local/ or canonical/ and never read back as
  # state by this box (the receiving box's verify/check consume it).
  # ops/trickle (the trickle runner, architecture §19) writes only its OWN
  # run-state under local/trickle/ — the live runner's pidfile and the stop
  # flag (both removed when the runner exits) beside its append-only
  # progress log: operational scratch the loop reads, never library state
  # and never read by a rebuild. Its crawl writes go through the engine
  # (paced_crawl) and the adapter's fetch_one, already censused.
  # ops/run_cards (Ops::RunCards, architecture §20) is the ONE writer of
  # local/runs/ — one small JSON card per long run (kind, scope, pid,
  # timestamps, state, log path, announced price, starter, exit status),
  # tmp + rename: operational state on the local/trickle/ pattern, read by
  # `nabu runs` and the overlap table, never library state and never read
  # by a rebuild. The trickle runner and the rebuild reach it only through
  # its Recorder (test_run_cards_write_only_through_their_gateway). The
  # same gateway writes local/runs/read.mark (`nabu runs changed --mark`:
  # when the cards were last read, and their states then) — the same
  # operational law kind, never a card and never read by a rebuild.
  # ops/run_approvals (Ops::RunApprovals, architecture §20) is the ONE
  # writer of local/config/run_requests/ — one small YAML card per run
  # request (what the loop asks before a long job: kind, scope, what it
  # changes, estimate, limit, the owner's answer, the runs the job took,
  # its outcome), the gate mark gate.yml, and the register file the
  # settings overlay names (rendered under the same lock), tmp + rename
  # under a lock file: the owner-ruling write-through law kind (grants.yml's),
  # never read by a rebuild (test_run_requests_write_only_through_their_gateway).
  # ops/run_request_migration removes the older folder
  # local/config/run_approvals/ once — after every record in it was written
  # as a card through the gateway (RunApprovals#import!) and validated.
  # ops/settings_line is the write-through of ONE two-level key of the
  # settings overlay (local/config/settings.yml — `nabu requests board`):
  # a text edit keeping every other line byte for byte, tmp + rename, the
  # file's mode kept; the instance-config write-through law kind.
  # ops/crawl_positions (Ops::CrawlPositions, architecture §21) is the ONE
  # writer of local/trickle/<slug>.seen.json — the newest crawl position
  # this box has seen per paced-crawl source (held, settled, last slice,
  # box), tmp + rename, raised and never lowered: operational state on
  # the local/trickle/ pattern, this box's own memory (a box transfer
  # never carries it), read by a crawl start to refuse an older copy and
  # by `reconstruct positions`, never library state and never read by a
  # rebuild.
  # ops/outreach_probe (`rake outreach:probe`) writes ONE file: its
  # previous-run observations (probes-last.yml) beside the probe list in
  # the gitignored boards dir (.docs/outreach/) — the delta baseline of a
  # local instrument, outside the three permanent folders, never library
  # state and never read by a rebuild.
  # ops/proof_cadence writes ONE file per standing proof under
  # local/proofs/ (<proof>.yml: the last successful ops:drill / full
  # fixtures:check, UTC) — loop-written operational state on the
  # local/trickle/ pattern, read only by boards:check, never by a rebuild.
  # store/text_normalized_diet (`rake "diet:text_normalized"`) writes ONE
  # file: its resume cursor (db/text_normalized_diet.cursor — the last
  # committed rowid window + the catalog file's inode), removed when the
  # pass completes — TRANSIENT run-state beside the derived catalog it
  # slims, ignored once a rebuild recreates the catalog, never read by a
  # rebuild (the index_watcher heartbeat law kind).
  # ops/rebuild_census (`rake rebuild:census`) writes ONE file per capture
  # under local/rebuild/ (census-<UTC stamp>.json: per-source counts, db
  # file sizes, quarantine baselines — never overwritten) — the
  # proof_cadence law kind: loop/owner-written operational state read only
  # by `rake rebuild:verify`, never by a rebuild. ops/db_snapshot's
  # restore (`rake "db:restore[DIR]"`) copies an owner-named snapshot's
  # files back into db/ (FileUtils.cp after dropping each file with its
  # sidecars) — derived data replacing derived data, the DERIVED law kind.
  # (ops/run_log appends a run's own log in the drill's log home,
  # ~/Library/Logs/nabu — disposable ops evidence outside the permanent
  # folders, the ops/drill law kind; it opens with File.open, so the
  # pattern below does not see it — named here so the census stays whole.)
  # hrcak_marulana_fetch writes the journal's OAI records (both formats,
  # byte-compared, tmp+rename) and each licensed record's PDFs
  # (.part+rename) into canonical/hrcak-marulana/ inside Adapter#fetch —
  # the litopys_fetch law kind.
  # hab_edoc_fetch writes each edition's mets.xml and the admitted
  # transcripts (tmp+rename) plus its state file into canonical/hab-edoc/
  # inside Adapter#fetch, atticking the vanished — the same law kind.
  # adapters/glossga_fetch writes canonical/glossga/ (the API's word
  # records regrouped per work under records/<source id>.jsonl, the
  # sources/authors listings as sidecars, staged pages under
  # .glossga-staging/ then renamed into place, and its .glossga-fetch.json
  # pin) inside Adapter#fetch, atticking the vanished — the hf_rows_fetch
  # law kind.
  # adapters/middle_turkic_fetch writes canonical/middle-turkic/ (the two
  # set lists, one page per manuscript and one transcription fragment per
  # chapter, each .part then rename, rewritten only when the answer
  # changed) inside Adapter#fetch, never deleting — the hrcak_marulana_fetch
  # law kind.
  # adapters/dsal_fetch writes canonical/<slug>/ for the Digital
  # Dictionaries of South Asia shelves (platts, steingass, molesworth,
  # paia-sadda-mahannavo, gundert: one file per print page under pages/,
  # .part then rename, rewritten only when the answer changed) inside
  # Adapter#fetch, never deleting — the middle_turkic_fetch law kind.
  # adapters/openampd and adapters/cab_manuscripts each write their
  # collection listing (map/, tmp then rename) and the fetched documents
  # into their own canonical dir inside Adapter#fetch, on the paced-crawl
  # rail — the hab_edoc_fetch law kind; adapters/ecg likewise writes its
  # list page (browse.html) and the fetched records (xml/<id>.xml), each
  # tmp then rename, into canonical/ecg/ on the same rail.
  # adapters/marcion_crum moves the two members it extracts from the
  # fetched archive (the Crum dump, decompressed, and the licence text)
  # out of a private temp dir into canonical/marcion-crum/crum/ inside
  # Adapter#fetch — its declared materialized path, a pure function of
  # the sha-pinned archive; the Adapter#fetch law kind.
  # adapters/nytud_uralic writes each collection's directory listing
  # (<collection>/listing.html) and the merged text files it names, each
  # tmp then rename, into canonical/nytud-uralic/ inside Adapter#fetch —
  # the same law kind, one pass, never deleting.
  # adapters/digital_mishnah_tosefta
  # writes ONE file, canonical/digital-mishnah-tosefta/digital-mishnah.pin.json
  # (the commit of the sibling clone it reads), inside Adapter#fetch — the
  # corpus_coranicum_clone law kind.
  # The adl adapter writes ONE file, canonical/adl/adl-copyright.html (the
  # library's copyright overview page verbatim, tmp+rename, rewritten only
  # when its bytes change) inside Adapter#fetch, declared in the adapter's
  # materialized_paths — the ben_yehuda_period_fetch law kind, a pinned
  # sidecar beside the git tree.
  # The mitra-parallel adapter gunzips its three pinned direction files
  # into canonical/mitra-parallel/ndjson/<direction>.ndjson (a .partial
  # then a rename) inside Adapter#fetch, declared in the adapter's
  # materialized_paths — the same law kind: a verbatim unpacking of the
  # fetched asset beside it.
  # The census sees renames and removals too (a moved or deleted file
  # changes persistent state as surely as a written one), so these are
  # named as well: vectors_home renames the semantic vectors store and
  # its sidecars from db/ into local/ once (the cost law's home; a
  # same-volume rename, nothing re-embedded) — the local_migration law
  # kind. ops/reconstruction/transfer removes, at a caller-named export
  # destination, the stale vectors copy an earlier export left at its
  # old db/ place once the copy carries them inside local/ — the
  # manifest's caller-named-output law kind; ops/reconstruction/carry
  # removes the runner pid/stop/seen files from that COPY's local/
  # trickle/, and ops/reconstruction/receive removes rsync temp files a
  # killed earlier copy left under the received paths — the same
  # box-transfer kind, never this box's own state. export/writer renames
  # its staging file into the caller-named export path (tmp+rename) —
  # the caller-named-output law kind. store.rb's drop_database_files!
  # and store/lanes' swap-in remove/rename derived db/ files and their
  # sidecars (the DERIVED law kind); store/reuse_postings swaps and
  # drops its own local/reuse/ build through its gateway (guarded below
  # by test_the_reuse_postings_store_writes_only_through_its_gateway).
  # tool_bootstrap deletes its downloaded sqlite-vec tarball under
  # tools/ after the sha check and unpack — `rake tools:*` scratch,
  # outside the three permanent folders. backup/generations writes each
  # generation's marker file and prunes old generations on the BACKUP
  # VOLUME — a copy of the library kept outside the tree, never the
  # library's own state (the box-transfer kind, like reconstruction/).
  # ops/coverage_yardstick writes its dated coverage table into the
  # caller-named output directory (`rake coverage:yardstick`), and
  # ops/scenario_run writes its dated scenario tally into the
  # caller-named output path (`rake scenarios:run`) — both the
  # runner/caller-named-output law kind, generated reports, never a
  # permanent folder's state. cli/query/concord writes `nabu concord
  # --out FILE`: the reader's export of the concordance lines (CSV or
  # JSON Lines) and FILE.manifest.json beside it, at the path the reader
  # names — the caller-named-output law kind, a reader's take-away,
  # nothing under db/ or the three permanent folders. ops/windows_gems
  # (`rake windows:gems`) writes ONE file, the offline gem zip for Windows
  # (tmp/windows-gems/ by default, or the caller-named path), downloaded
  # from rubygems.org and checked against Gemfile.lock — the
  # runner/caller-named-output law kind: a build product CI attaches to a
  # release, nothing under db/ or the three permanent folders, never read
  # back as state. adapters/gutorglyn writes canonical/gutorglyn/map/
  # (the title list) and poems/<id>.html (tmp+rename, never deleted)
  # inside Adapter#fetch and its paced crawl — the cantigas_fetch crawl law
  # kind; adapters/corpus_thomisticum likewise writes canonical/
  # corpus-thomisticum/map/ (the works index) and pages/<stem>.html
  # (tmp+rename, never deleted); adapters/rhyddiaith likewise writes
  # canonical/rhyddiaith/map/ (the index, the project page) and
  # manuscripts/<id>/ (home, TEI header, pages; tmp+rename, never
  # deleted). adapters/proofread_index_dictionary writes the index listing,
  # one revid-pinned page envelope per body page (tmp+rename) and its
  # state pin under canonical/<slug>/ inside Adapter#fetch — the
  # wiki_fetch law kind. fetch/alim_fetch writes canonical/alim/records/
  # through a staging tree swapped in whole, attic copies of upstream
  # deletions under canonical/alim/.attic/ with their manifest, and its
  # ledger, inside Adapter#fetch — the aio_fetch law kind.
  # adapters/celt writes canonical/celt/map/ (the text list) and
  # texts/<id>.xml (tmp+rename, never deleted) inside Adapter#fetch —
  # the corpus_thomisticum law kind. dpd_forms_build cuts the Digital Pali
  # Dictionary's form table into canonical/dpd/forms/dpd-forms.tsv.gz
  # (a sibling .partial moved into place) for the dpd adapter's #fetch
  # only, from the pinned release archive — a declared materialization,
  # the canonical gateway law kind. adapters/langas writes canonical/
  # langas/map/ (the corpus count and lists) and docs/<id>/ (the record's
  # three answers, tmp+rename, never deleted) inside Adapter#fetch and its
  # paced crawl — the gutorglyn law kind. adapters/polyglotta_tlb writes
  # canonical/polyglotta-tlb/map/ (the library page) and texts/<vid>.html
  # (tmp+rename, never deleted) inside Adapter#fetch and its paced crawl —
  # the corpus_thomisticum law kind. adapters/bardic writes canonical/
  # bardic/map/ (the index, the about page) and poems/<id>.html
  # (tmp+rename, never deleted) inside Adapter#fetch and its paced crawl —
  # the gutorglyn law kind. adapters/pramana_jaina writes canonical/
  # pramana-jaina/pages/<path>.md (one Markdown page each, tmp+rename,
  # never deleted) inside its paced crawl and its crawl-list hook — the
  # gutorglyn law kind. adapters/diplomatarium_norvegicum writes canonical/
  # diplomatarium-norvegicum/map/volume-NN.html (the volume lists, replaced
  # whole) and letters/<VV>/<id>.html (tmp+rename, never deleted) inside
  # Adapter#fetch, its paced crawl and its crawl-list hook — the gutorglyn
  # law kind.
  # the corpus_thomisticum law kind. adapters/ebl writes canonical/ebl/
  # refresh/batches/skip-<NNNNNN>.json (one retrieve-all answer each,
  # byte-verbatim, tmp+rename, never deleted) inside its paced crawl and
  # its crawl-list hook — the corpus_thomisticum law kind.
  # saved_set_shelf writes the reader's saved result sets to
  # local/saved-sets/<name>.yml (tmp+rename; replaced only by a save under
  # the same name) — the one write gateway of reader-authored data, the
  # note_shelf law kind; never db/.
  # fetch/git_edit_keeper writes canonical/<slug>/.attic/<rel> (the old
  # version of an edited file whose edit dropped a document, first copy
  # wins) and the attic's .attic.json manifest, inside GitFetch's fetch
  # and its one-time backfill (rake attic:keep_edits, under the fetch
  # lock) — the git_fetch attic law kind.
  WRITER_ALLOWLIST = %w[
    nabu/fetch/git_edit_keeper.rb
    nabu/adapters/langas.rb nabu/adapters/polyglotta_tlb.rb nabu/adapters/ebl.rb
    nabu/adapters/gutorglyn.rb nabu/adapters/proofread_index_dictionary.rb nabu/fetch/alim_fetch.rb
    nabu/adapters/rhyddiaith.rb nabu/adapters/bardic.rb nabu/adapters/pramana_jaina.rb
    nabu/adapters/corpus_thomisticum.rb nabu/adapters/diplomatarium_norvegicum.rb
    nabu/adapters/celt.rb nabu/dpd_forms_build.rb
    nabu/cli/query/concord.rb
    nabu/ops/windows_gems.rb
    nabu/backup/generations.rb
    nabu/store/text_normalized_diet.rb
    nabu/ops/rebuild_census.rb nabu/ops/db_snapshot.rb
    nabu/ops/coverage_yardstick.rb nabu/ops/scenario_run.rb
    nabu/index_watcher.rb
    nabu/ops/reconstruction/manifest.rb
    nabu/demo_build.rb
    nabu/adapters/hmml_reading_room.rb
    nabu/adapters/dprr.rb nabu/adapters/pna.rb
    nabu/adapters/jaschke_1881.rb
    nabu/adapters/bfm.rb nabu/adapters/ctilc.rb nabu/adapters/etruscan_loans.rb nabu/adapters/ig_cyprus.rb
    nabu/adapters/kitab.rb nabu/adapters/oracc.rb
    nabu/adapters/riig.rb nabu/adapters/rundata.rb nabu/adapters/paramara.rb
    nabu/adapters/sabellic_loans.rb nabu/adapters/trismegistos.rb
    nabu/fetch/cantigas_fetch.rb nabu/fetch/cme_fetch.rb
    nabu/fetch/corpus_corporum_fetch.rb nabu/fetch/eebo_tcp_fetch.rb nabu/adapters/tcp_box_fetch.rb
    nabu/fetch/derom_fetch.rb nabu/fetch/elephantine_fetch.rb
    nabu/fetch/file_fetch.rb nabu/fetch/git_fetch.rb nabu/fetch/iness_fetch.rb
    nabu/fetch/kanripo_fetch.rb nabu/fetch/lfs_fetch.rb nabu/fetch/local_fetch.rb
    nabu/fetch/menota_fetch.rb
    nabu/manual_drop.rb nabu/fetch/ochre_fetch.rb nabu/fetch/otdo_fetch.rb
    nabu/fetch/lotsawa_fetch.rb nabu/fetch/glt_fetch.rb nabu/fetch/cantus_fetch.rb nabu/fetch/hf_rows_fetch.rb
    nabu/fetch/zip_range_fetch.rb
    nabu/fetch/pleias_shard_fetch.rb
    nabu/fetch/poma_fetch.rb nabu/fetch/bu_ajami_fetch.rb nabu/adapters/leme_fetch.rb nabu/fetch/dicta_library_fetch.rb
    nabu/fetch/ben_yehuda_period_fetch.rb nabu/adapters/adl.rb nabu/adapters/memo.rb
    nabu/fetch/seal_fetch.rb nabu/fetch/aio_fetch.rb nabu/adapters/runesdb_lido_fetch.rb
    nabu/fetch/statutes_realm_fetch.rb
    nabu/adapters/hrcak_marulana_fetch.rb
    nabu/fetch/hab_edoc_fetch.rb nabu/adapters/glossga_fetch.rb
    nabu/adapters/middle_turkic_fetch.rb nabu/adapters/dsal_fetch.rb
    nabu/adapters/openampd.rb nabu/adapters/cab_manuscripts.rb nabu/adapters/digital_mishnah_tosefta.rb
    nabu/adapters/ecg.rb nabu/adapters/nytud_uralic.rb
    nabu/adapters/corpus_coranicum_clone.rb
    nabu/adapters/mitra_parallel.rb nabu/adapters/marcion_crum.rb
    nabu/adapters/wiktextract.rb nabu/adapters/wiktextract_shelf.rb
    nabu/adapters/sefaria_lexicon.rb nabu/fetch/sefaria_lexicon_fetch.rb
    nabu/fetch/sefaria_fetch.rb nabu/fetch/titus_fetch.rb nabu/url_download.rb
    nabu/fetch/litopys_fetch.rb
    nabu/fetch/wiki_fetch.rb nabu/fetch/zip_fetch.rb
    nabu/fetch/korp_fetch.rb
    nabu/adapters/altaica_shm.rb nabu/adapters/atmo.rb
    nabu/adapters/iedc.rb nabu/adapters/shkz.rb
    nabu/fetch/scripta_bulgarica_fetch.rb nabu/fetch/elektire_fetch.rb
    nabu/adapters/kouigenji.rb nabu/adapters/kokubunken.rb
    nabu/adapters/nrct.rb
    nabu/adapters/burman_concordance.rb nabu/adapters/cbdb.rb
    nabu/adapters/ko_wikisource_mk.rb nabu/adapters/viet_wikisource.rb
    nabu/adapters/ja_wikisource.rb nabu/adapters/zh_wikisource.rb
    nabu/adapters/slavic_wikisource.rb nabu/adapters/ban_wikisource.rb
    nabu/adapters/slavic_wikisource_html.rb nabu/adapters/pl_wikisource_bruckner_lane.rb
    nabu/adapters/indexed_wikisource.rb
    nabu/adapters/hittite_glossed.rb nabu/adapters/ndl_kotenseki.rb
    nabu/adapters/aclt.rb
    nabu/adapters/mdz_protestant.rb nabu/adapters/vakk.rb nabu/adapters/korpus16.rb
    nabu/adapters/damos.rb nabu/adapters/itkc_catalog.rb nabu/adapters/hetkonk.rb
    nabu/adapters/aclt.rb nabu/adapters/ia_scan_shelf.rb
    nabu/adapters/mnc_wikisource.rb nabu/adapters/shiratori_shm.rb nabu/adapters/nb_no.rb
    nabu/adapters/tr_wikisource.rb nabu/fetch/makhzan_fetch.rb nabu/adapters/newar_wikisource.rb
    nabu/adapters/wellcome.rb nabu/paced_crawl.rb nabu/adapters/niupepa.rb nabu/adapters/ntvmr.rb
    nabu/adapters/coptot.rb nabu/adapters/crm14.rb
    nabu/adapters/arak29_bible.rb nabu/adapters/comma.rb
    nabu/adapters/nrich_geumseokmun.rb nabu/adapters/hawramani_lexicon.rb
    nabu/adapters/e_rara.rb nabu/adapters/rea.rb nabu/adapters/igntp.rb nabu/adapters/igntp_deposits.rb
    nabu/language_shelf.rb nabu/lemma_shelf.rb nabu/date_shelf.rb nabu/meter_shelf.rb
    nabu/library_shelf.rb nabu/note_shelf.rb
    nabu/source_shelf.rb nabu/ingest.rb nabu/saved_set_shelf.rb
    nabu/lect_rulings.rb nabu/link_scopes.rb nabu/grant_gate.rb nabu/credentials.rb
    nabu/health/quarantine_baseline.rb nabu/profile.rb
    nabu/health/shed_acceptance.rb
    nabu/ops/axis_pages.rb nabu/ops/site_data.rb nabu/ops/llms_txt.rb
    nabu/ops/sources_table.rb nabu/ops/source_descriptions.rb
    nabu/ops/skill_pack.rb nabu/ops/outreach_probe.rb nabu/ops/proof_cadence.rb
    nabu/ops/drill.rb nabu/ops/trickle.rb nabu/ops/run_cards.rb nabu/ops/run_approvals.rb
    nabu/ops/run_request_migration.rb nabu/ops/settings_line.rb
    nabu/ops/crawl_positions.rb nabu/ops/stamp_diff.rb
    nabu/data_build/runner.rb nabu/data_build/sources_bib.rb
    nabu/data_build/places_lpf_builder.rb nabu/data_build/readme_index.rb
    nabu/fixture_sentinel.rb nabu/local_migration.rb
    nabu/canonical_identity_cache.rb nabu/git_identity_cache.rb
    nabu/model_shelf.rb nabu/model_budget.rb nabu/ops/parallels_bench.rb
    nabu/vectors_home.rb nabu/ops/reconstruction/transfer.rb
    nabu/ops/reconstruction/carry.rb nabu/ops/reconstruction/receive.rb
    nabu/export/writer.rb nabu/store.rb nabu/store/lanes.rb nabu/store/reuse_postings.rb
    nabu/tool_bootstrap.rb
  ].freeze

  # Writes, renames and removals: every call that changes a file on disk.
  WRITER_PATTERN = /File\.(write|binwrite|rename|delete|unlink)\b|IO\.write|
                    FileUtils\.(mv|cp|rm|rm_f|rm_r|rm_rf|remove_entry|remove_file|remove_dir)\b|
                    Dir\.(rmdir|delete|unlink)\b/x

  def test_the_writer_pattern_sees_renames_and_removals
    ["File.write(p, x)", "File.rename(a, b)", "File.delete(p)", "File.unlink(p)", "FileUtils.mv(a, b)",
     "FileUtils.rm_f(p)", "FileUtils.rm_rf(d)", "FileUtils.remove_entry(d)", "Dir.rmdir(d)"].each do |call|
      assert_match WRITER_PATTERN, call, "the writer census must see #{call}"
    end
    ["File.read(p)", "File.exist?(p)", "File.rename_me", "FileUtils.mkdir_p(d)"].each do |call|
      refute_match WRITER_PATTERN, call
    end
  end

  def test_file_writers_are_allowlisted
    offenders = grep_files(WRITER_PATTERN) - WRITER_ALLOWLIST
    assert_empty offenders,
                 "persistent-file writer outside the gateway census: #{offenders.join(', ')} — " \
                 "declare it here deliberately and name what it writes and its law kind"
  end

  # (d) The mined-layers store (local/mined-links.sqlite3 — the cost law,
  # owner ruling 2026-10-20): heavy-derived INSTANCE data, written only
  # through its gateway's two verbs (Store::MinedLinks.mine!/migrate!),
  # which only Nabu::MinedLayers calls; its schema track is named nowhere
  # else; and every file that names the store's path is a deliberate
  # reader or a pass-through to the gateway. (nabu/cli/reconstruct.rb:
  # reader — the plan card's measured mine times via MinedLinks.layers_at,
  # a read-only open. nabu/backup/instance_homes.rb: names the path in the
  # backup's inventory of instance homes and measures its size — never
  # opens it.)
  MINED_PATH_ALLOWLIST = %w[
    nabu/backup/instance_homes.rb
    nabu/cli/admin.rb nabu/cli/links.rb nabu/cli/reconstruct.rb nabu/config.rb nabu/health/invariants.rb
    nabu/health/local_check.rb
    nabu/links_mine_commands.rb nabu/mined_layers.rb nabu/rebuild.rb nabu/store/index_maintenance.rb
    nabu/store/link_layers.rb
  ].freeze

  def test_the_mined_layers_store_writes_only_through_its_gateway
    assert_equal %w[nabu/mined_layers.rb], grep_files(/MinedLinks\.(mine|migrate)!/),
                 "the gateway's write verbs are reached only through Nabu::MinedLayers"
    assert_equal %w[nabu/store/mined_links.rb], grep_files(/mined_migrate/)
    assert_equal MINED_PATH_ALLOWLIST, grep_files(/mined_links_path/),
                 "a new file naming the mined store's path is a deliberate allowlist decision"
  end

  # The gram-postings store (local/reuse/, the cost law): ONE gateway
  # (Store::ReusePostings) owns the directory and its writes, and only the
  # census drives its build verb.
  def test_the_reuse_postings_store_writes_only_through_its_gateway
    assert_equal %w[nabu/reuse_census.rb], grep_files(/ReusePostings\.build!/),
                 "the store's build verb is reached only through Nabu::ReuseCensus"
    assert_equal %w[nabu/store/reuse_postings.rb], grep_files(%r{DIRNAME = "reuse"|"local/reuse}),
                 "only the gateway names the store's directory"
    assert_equal %w[nabu/reuse_census.rb nabu/store/reuse_postings.rb],
                 grep_files(/\b(wanted|raw)_writer\(|finalize_shard!/),
                 "the build's writers run only inside the census"
  end

  # The run-card store (local/runs/): ONE gateway names the directory and
  # performs the writes. Every file that opens the gateway is named here:
  # the writers go through RunCards::Recorder (which rescues the gateway's
  # own error, so a card write never fails the run it describes); the rest
  # only read. ops/long_runs (the long-run control surface, architecture
  # §19/§20) is a writer twice over: its load child records through the
  # Recorder, and its owner-facing control verbs (queue / prime / stopping
  # / cancel / close or reconcile a died card) call the gateway directly, so a control
  # write that fails surfaces to the owner instead of passing silently.
  # ops/run_roster (the paced-crawl roster) only reads: a live crawl's card
  # names its stop command.
  # ops/run_request_migration only reads (the run cards a migrated record
  # names give its exit status, result line and log).
  # ops/run_approvals only reads (the phase-allowance tally lists the run
  # cards to sum the loop's unasked starts priced over the line).
  # ops/reconstruction/carry opens the gateway over a box-transfer COPY of
  # local/ (never this box's own): it lists the copy's cards and rewrites
  # every one recorded running through the gateway's carry! verb, and
  # names one crawl source's card files for a scoped copy.
  # cli/query/cite (the changelog command) only reads: under a failed
  # sync it names the error class and the log of the card that ran it.
  # ops/stamp_diff only reads: the live cards join the rebuild preflight's
  # writer census its real run refuses beside.
  RUN_CARD_WRITERS = %w[nabu/cli/admin.rb nabu/ops/long_runs.rb nabu/ops/trickle.rb].freeze
  RUN_CARD_READERS = %w[nabu/cli/query/cite.rb nabu/cli/runs.rb nabu/cli/sync.rb nabu/ops/run_approvals.rb
                        nabu/ops/run_request_migration.rb nabu/ops/run_roster.rb nabu/ops/stamp_diff.rb].freeze
  RUN_CARD_TRANSFER = %w[nabu/ops/reconstruction/carry.rb].freeze

  def test_run_cards_write_only_through_their_gateway
    assert_equal %w[nabu/ops/run_cards.rb], grep_files(%r{DIRNAME = "runs"|"local/runs}),
                 "only the gateway names the run-card directory"
    assert_equal (RUN_CARD_WRITERS + RUN_CARD_READERS + RUN_CARD_TRANSFER).sort, grep_files(/RunCards\.new\(/),
                 "a new file opening the run-card gateway is a deliberate allowlist decision"
    assert_equal RUN_CARD_WRITERS, grep_files(/RunCards::Recorder\.new\(/),
                 "card writers go through the never-fail Recorder"
    assert_empty grep_files(/\.(beat|finish)!\(\s*(id|card_id)\b/) - %w[nabu/ops/run_cards.rb],
                 "no caller drives the gateway's write verbs directly"
  end

  # The run requests (local/config/run_requests/): ONE gateway names the
  # directory and writes the cards. The control surface (ops/long_runs)
  # and the trickle child open it — to file a request, begin a run under
  # an answered one and record what it consumed; cli/requests lists,
  # shows, renders, migrates, withdraws and gates; cli/runs keeps the
  # older words as aliases of those (no gateway of its own); ops/run_roster
  # only reads whether a crawl request stands; ops/run_requests_check
  # only reads (boards:check); ops/reconstruction/carry closes the open
  # runs of a box-transfer COPY's cards (carry_open_runs!) and names one
  # crawl source's card files for a scoped copy; ops/desk_report only
  # reads (the desk report's requests section); cli/answers drives the
  # owner's `yes NAME` / `no NAME` (the gateway's owner-only answers);
  # cli/admin only reads (the health board says when a never-synced
  # source's first read is asked or running).
  RUN_APPROVAL_OPENERS = %w[nabu/cli/admin.rb nabu/cli/answers.rb nabu/cli/requests.rb nabu/ops/desk_report.rb
                            nabu/ops/long_runs.rb
                            nabu/ops/reconstruction/carry.rb nabu/ops/run_requests_check.rb
                            nabu/ops/run_roster.rb nabu/ops/trickle.rb].freeze

  def test_run_requests_write_only_through_their_gateway
    named = grep_files(%r{DIRNAME = "run_requests"|"config", "run_requests"|config/run_requests"})
    assert_equal %w[nabu/ops/run_approvals.rb], named,
                 "only the gateway names the requests directory"
    assert_equal RUN_APPROVAL_OPENERS, grep_files(/RunApprovals\.new\(/),
                 "a new file opening the requests gateway is a deliberate allowlist decision"
    assert_empty grep_files(/\.approve!\(/), "no approval is written outside a request: `runs approve` is gone"
    assert_equal %w[nabu/ops/run_request_migration.rb], grep_files(/OLD_DIRNAME = "run_approvals"/),
                 "only the one migration names the older folder"
  end

  private

  def grep_files(pattern)
    Dir.glob(File.join(LIB, "**", "*.rb")).select { |path| File.read(path).match?(pattern) }
                                          .map { |path| path.delete_prefix("#{LIB}/") }.sort
  end
end
