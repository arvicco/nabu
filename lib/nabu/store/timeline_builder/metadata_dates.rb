# frozen_string_literal: true

require "json"

require_relative "../../archive_axes"
require_relative "../../period_bands"
require_relative "../../place_refs"
require_relative "../../work_eras"
require_relative "../../gregory_aland_dates"
require_relative "../../timeline"
require_relative "../../ebl_kings"

module Nabu
  module Store
    module TimelineBuilder
      # Catalog-metadata dates (P47-r2, generalized P47-r3 — the owner's
      # "let's find out what else could've been impacted" audit). Sources
      # whose parsers persist dating in documents.metadata_json get their
      # timeline rows projected FROM THE CATALOG (the shape is already
      # derived and load-verified there; no canonical walk) — one
      # document-grain row per dated document, place_name riding when an
      # ancient place is named, place-only rows for undated-but-placed
      # records (the HGV precedent). Translation siblings never row.
      #
      # Shapes, per the 2026-07-27 audit of every date-bearing source
      # without timeline rows:
      #   :structured — "date" => {"not_before"/"not_after"/"raw"} signed
      #     years (EDR P46-4, Elephantine P47-1, ItAnt P39 — identical).
      #   :iso_keys — top-level "date_not_before"/"date_not_after" ISO
      #     date strings (BFM P45-4: "1025-01-01" → 1025).
      #   :year_range — "date" => "1565-1650" | "1565" strings (CroALa
      #     P44): both bounds from a clean YYYY[-YYYY] parse; anything
      #     else (ca., floruit prose) is skipped honestly.
      #   :year_key — a top-level integer "year" (okhc P92-6: the
      #     deposit's own per-record year, 490,014 of 1,198,779 rows
      #     censused 2026-09-01, range 695–1995, every value an integer
      #     — a one-year envelope; year-less records mint nothing).
      #   :period_label — top-level "period" Assyriological labels banded
      #     through the ruled config/period_bands.yml table (ebl, P62-0 —
      #     the P61-1 sweep's pending served; unruled labels mint nothing),
      #     finer where the "date" object allows: a Seleucid-era year, a
      #     named king's reign, an Assyrian eponym's year.
      #   :compact_date_keys — top-level "datefrom"/"dateto" YYYYMMDD
      #     strings (fornsvenska P104-1: "12800101"/"12901231" → 1280/1290;
      #     the display "date" string rides raw).
      #   :signed_year_key — a top-level signed-year STRING "creation_date"
      #     (diorisis P104-1: "-245" → a one-year envelope; year 0 or
      #     non-numeric mints nothing).
      #   :signed_bounds_keys — top-level "start_date"/"end_date" signed-
      #     year strings (glaux P104-1: "-300"/"-201").
      #   :author_century_band — top-level "birth_century"/"death_century"
      #     CE-century integer strings (disco P104-1: "17"/"17" → 1601–1700,
      #     the author's own life band, never a midpoint).
      #   :script_band / :time_slot_band — a label field (ociana's script
      #     tradition, dcs's composition time slot) banded through ruled
      #     period_bands.yml rows, precision "era".
      #   :work_era / :archive_axes — per-source ruled tables
      #     (config/work_eras.yml per work; config/archive_axes.yml per
      #     archive: reign volume → regnal span, stated span, corpus band,
      #     and the archive's findspot).
      #   :place_only — no date reading at all; the source registers for
      #     the PLACE lane below (rsti, etrulab, the TITUS findspot pages:
      #     no date upstream, but a place the lane reads).
      #
      # == The composition class (aggressive-mining law grade 2, ruled 2026-09-26)
      #
      # Author-era composition dating — the work's era, not an object's —
      # is ruled IN as its OWN honestly-labeled class: rows from the
      # COMPOSITION sources carry date_class "composition" (migration 034);
      # artifact/typed dates keep NULL. A label, never a behavior switch.
      #     P81-1 adds the era ladder ABOVE the band for ebl's date
      #     objects: a Seleucid-era year converts exactly (SE Y = the two
      #     Julian years (312−Y)/(311−Y) BCE; month/day ride raw, never a
      #     sub-year bound), a regnal object bands to the king's own
      #     stated reign span ("555–539" descending BCE; regnal-YEAR
      #     arithmetic stays deliberately out — accession conventions are
      #     judgment, the envelope is upstream's claim); broken/uncertain
      #     years fall through to the period band.
      # (Ogham reads :ogham_date — upstream's typed origDate bounds, else the
      # century prose of the same element; its place hash still feeds the
      # place lane.)
      module MetadataDates
        # slug => shape (the audit roster; a new metadata-dating source
        # registers here and the health lane-drift check flags it if it
        # doesn't).
        SHAPES = {
          "achemenet" => :archive_axes, # the archive table (config/archive_axes.yml): reign
          #                               volumes via the held regnal table, else the volume's
          #                               stated span, else the corpus band; archive findspots
          "adl" => :structured, # the author's life years from the ADL copyright overview →
          #                       composition envelope, capped by a lifetime edition (else the
          #                       edition's own years, class edition); the imprint rides raw — no place
          "africa-pd" => :structured, # P124-1: each work's edition year (the slavistics-pd
          #                             mold); the imprint rides "imprint" — no place claim
          "agricola" => :structured, # the Korp text's text_datefrom/text_dateto — the work's print year
          "ainu-ud" => :structured, # each work's own year from upstream's # doc line (the 1898
          #                           dictionary, Chiri 1923, Dobrotvorsky 1875, the museum's
          #                           2020–2024 publications), class composition; the Kaga
          #                           manuscript's century band (class artifact); place = imprint
          "aio" => :structured, # P154: the inscription page's Date field (archon years, ranges,
          #                       centuries — AioDate); place = the Pleiades-linked Original
          #                       location/Findspot. The axis fields ride ONE document per
          #                       record (the Greek when AIO edits one, else the translation),
          #                       and the translation rows when it carries them (owner-ruled
          #                       2026-11-03: a translation rows when it is the work's only
          #                       held document; TRANSLATION_ROWS below)
          "alim" => :structured, # a charter's own year / year pair (no class); a work's
          #                        century envelope (class composition); place = the
          #                        charter's place of issue verbatim ("Avellino (AV)")
          "analecta-hymnica" => :structured, # each volume's print year, class "edition" (the hymns
          #                                    are medieval; the imprint rides "imprint" — no place)
          "pmh" => :structured, # the volume's title-page year, class "edition" (the laws and
          #                       charters are 7th–13th-century; the imprint rides "imprint")
          "crm14" => :structured, # each charter's year (upstream's year field, a one-year
          #                         envelope); place = the title's place label with the record's
          #                         coordinates ("geo") and the Kloeke code
          "antwerp-deeds" => :structured, # each deed's day, month and year from upstream's file name
          #                                 (new style; the year alone where the day is XX);
          #                                 orig_place Antwerp, the aldermen's town
          "aozora" => :structured, # the index's 初出 first publication (class composition),
          #                          else the 底本 first-edition year (class edition)
          "arak29-bible" => :structured, # the edition year the index heading states (1895, class
          #                                edition); the imprint place rides raw as pub_place
          "archiv-slav-phil" => :structured, # each volume's title-page year
          "armepic" => :structured, # each inscription's origDate (when-custom one-year envelope,
          #                           or the notBefore/notAfter-custom century); place = the
          #                           origPlace settlement + its own WGS84 point, else the findspot
          "ashli" => :structured, # each inscription's origDate (plain or -custom bounds); place =
          #                         the origPlace placeName + its Pleiades id (the findspot rides beside)
          "baley-manuscripts" => :structured, # P153: each manuscript find's conventional era
          #                                   (radiocarbon / burial terminus; an edition inherits its
          #                                   manuscript's); place = the excavated findspot when provenanced
          "bardic" => :structured, # each poem's period codes (thirds of a century, class composition);
          #                          place = the provinces of its area field (a list)
          "bdcamoes" => :structured,
          "bialek-annals" => :structured, # the metadata sheet's orig. date ("7–8th c." → 601–800),
          #                                 class composition; no place claim
          "belgu" => :structured, # the find header's Date (centuries, CE years, a closing year
          #                         span; prose raw only); place = the find place + the exact or
          #                         locality coordinates ("geo")
          "ben-yehuda" => :structured, # upstream's period band of the person whose Hebrew it is
          #                               (900–1700; the ancient band open below, to 900), class
          #                               composition — the dump carries no finer date
          "betamasaheft-manuscripts" => :structured, # each record's origDate envelope (when /
          #                                          notBefore / notAfter over every msPart,
          #                                          ISO astronomical years → historical; evidence
          #                                          + cert ride the date hash and the raw); place =
          #                                          the origPlace's Places/Institutions record —
          #                                          its name + its OWN WGS84 point; the
          #                                          repository is never the origin
          "bfm" => :iso_keys,
          "bg-wikisource" => :structured,
          "biblia-medieval" => :structured, # each manuscript's copying date as the project's
          #                                   manuscript index states it (no class); the holding
          #                                   library rides metadata only — no place
          "bim-sahcoba" => :structured, # the work's imprint year read from the stream's title
          #                               page, else its standard attribution (raw says which);
          #                               place = the title page's imprint town
          "birchbark" => :structured, # each letter's conventional date band (gramoty.ru's
          #                             20/25-year interval, its qualifier raw); place = the
          #                             town the letter was found in, verbatim
          "bl-syriac-manuscripts" => :structured, # each record's origDate envelope over its
          #                                       msParts (Gregorian when / notBefore / notAfter;
          #                                       an origin dated only by an AG or AH year
          #                                       converts it); place = the origPlace text with
          #                                       its Syriaca.org place URI (→ syriaca:<n>); the
          #                                       British Library is never the origin
          "blbooks" => :structured, # the BL catalogue's print year (raw_date ranges widen it),
          #                           class edition; place = the catalogued imprint place
          "bomm" => :structured, # each Montferrand register's span from the editor's dates on its
          #                        entries (class artifact); place Montferrand, every register
          "bokselskap" => :structured, # the publisher's TEI files: a letter edition's dated
          #                              datelines (span, class composition), else the catalogue's
          #                              "Utgitt" year (first publication; the composition year of the
          #                              medieval texts), else the title page's year(s), else the
          #                              source edition's year(s) (class edition); no place field
          "br-wikisource" => :edition_year_text, # P140: the scan Index Year= print year
          #                                         (≤ 1900, the dated cone; date_class edition)
          "brinton" => :structured, # each Brinton text's own era (the Cakchiquel annals'
          #                           composition 1571–1604; the hymns', songs' and chronicles'
          #                           written record, class artifact; raw says which)
          "bu-ajami" => :structured, # P124-1: a typed source-reference year or a date the item
          #                            page states (authorship eras class "composition");
          #                            place = the manuscript's Provenance
          "ca-wikisource" => :structured, # each censused work's composition date (class
          #                                 composition, the basis in raw); place = the
          #                                 attributed place of composition, named
          "cag-tei" => :structured, # each commentary's attributed composition era (the
          #                           commentator's working years, class composition; the two
          #                           Latin versions their printing, class edition); the
          #                           Berlin edition's year rides edition_year only
          "calfa-inscriptions" => :structured, # the Divan editors' AD conversions in the
          #                                      transcription (one envelope, earliest–latest);
          #                                      place = the volume's region (PLACE_KEYS)
          "cantus" => :structured, # the manuscript source's curated century labels (Browse
          #                          Sources /century/ links) as an envelope on every record of
          #                          it — the witness's copying date (basis "source", no class);
          #                          place = the source's provenance (orders name no place)
          "cbeta" => :dynasty_band,
          "ccmh" => :bounds_keys,
          "celt" => :structured, # each header's creation statement: its dateRange(s), else its date(s),
          #                        else the years its prose names; class composition; no place claim
          "cgpg" => :structured, # P153: upstream's per-volume Dates label as a century envelope
          #                        (class composition); Pre-Nicaean volumes an open-start
          #                        envelope (not_after 325, Nicaea)
          "cherokee-nt" => :structured, # the edition year its translation title states (1860,
          #                               class edition) — no place claim
          "classical-modern" => :work_era, # the work's attributed era (config/work_eras.yml,
          #                                  keyed on metadata "book"), composition class
          "classical-tibetan" => :structured, # the README annotator's note per text ("Composed
          #                                     in 1322.", "ca. 9./10. century."), class
          #                                     composition; "Region: Tibet" rides metadata only
          "cllg-freed" => :structured, # the TLG canon century dating of each work (CllgFreed::TlgDate,
          #                              class composition; 6,139 of 6,626 parse); Varia/Incertum
          #                              fall back to the edition's print year (EDITION_FALLBACK)
          "cllg-sc" => :structured, # the catalog's own "(Original work published ca. Nth century)"
          #                           as a century envelope (class composition, 7 of 368);
          #                           else the SC volumes' print years (EDITION_FALLBACK)
          "cme" => :edition_year_text,
          "cntr" => :gregory_aland, # a class-1 witness's Gregory–Aland number (identifier_system
          #                           "Gregory-Aland", cntr_id) → the reference table's date
          #                           (config/gregory_aland_dates.yml), class attributed; the
          #                           Trismegistos and patristic classes name no GA number
          "comma" => :structured, # each manuscript's notBefore/notAfter (the witness's copying
          #                         date, no class); the holding library rides metadata only — no place
          "comenius" => :structured, # P153: the title page's docDate @when (one year), its
          #                            printed wording raw ("LÉTA PÁNĚ MDCXIX")
          "cometa" => :structured, # each manuscript's copying date as its holding library's
          #                          catalogue words it (no class); orig_place where the
          #                          catalogue states an origin (6 of 17)
          "capitularia" => :structured, # an edited capitulary: the envelope of every dating its
          #                               register records (class composition); a manuscript
          #                               witness: its description's copying date (no class),
          #                               orig_place where the description states an origin
          "cremma-medieval" => :structured, # each manuscript's copying century from the
          #                                   repository's corpus table (no class); the
          #                                   holding library rides metadata only — no place
          "htromance-french" => :structured, # each manuscript's copying century from the
          #                                    repository README's corpus table (no class);
          #                                    the holding library rides metadata only
          "htromance-latin" => :structured, # likewise (the HTRomance README table)
          "htromance-spain" => :structured, # likewise
          "htromance-italian" => :structured, # likewise
          "ciham-liber" => :structured, # each manuscript's copying century from the README's
          #                               Data List (no class); holdings ride metadata only
          "ciham-fabliaux" => :structured, # likewise
          "iforal" => :structured, # each charter's year from its folder name (no class); the town
          #                          granted the charter rides "place"
          "gallicorpora-manuscripts" => :structured, # each manuscript's date from its TEI header
          #                                            (the BnF catalogue's; no class)
          "gallicorpora-incunabula" => :structured, # each print's year from its TEI header; the
          #                                           place of printing rides orig_place
          "cremma-medii-aevi" => :structured, # each manuscript's notBefore/notAfter from the
          #                                     repository's data registry; its Origin → orig_place
          "transcriboquest-2025" => :structured, # each manuscript's copying date from the
          #                                        deposit's README table (a year, span or
          #                                        century; no class); holdings ride metadata only
          "koenigsfelden" => :structured, # each charter's TEI origDate (no class); cartulary
          #                                 AA/0428 its Transkribus created range; the other two
          #                                 undated; origPlace rides orig_place
          "e-ndp" => :structured, # each chapter register's span from the project's volume
          #                         table (no class); orig_place Paris
          "castilian-htr" => :structured, # each witness's 15th c. (the incunable 1494) and each
          #                                 out-of-domain text's Table 7 date, from the data paper
          "corpus-coranicum" => :work_era, # the Qurʾān's attributed proclamation era, 610–632
          #                                  (config/work_eras.yml, keyed on metadata "work");
          #                                  the 1924 edition_year is edition-class, not rowed
          "corpus-coranicum-manuscripts" => :structured, # each manuscript's origDate copying estimate
          #                                                ("640-680", "-750" before 750; no class —
          #                                                an artifact date); place = upstream's provenance
          #                                                (al-Fusṭāṭ, Damascus …), never the holding library
          "corpus-coranicum-variants" => :structured, # the reader's death as an open-start bound (the
          #                                             readings are his by then), class composition;
          #                                             place = the reader's residence (Kufa, Basra …)
          "corpus-corporum" => :structured,
          "corpus-gysseling" => :bounds_keys,
          "corpus-oudfries" => :bounds_keys, # the WITNESS span (manuscript_year_*); the composition
          #                                    span rides metadata composition_* — not this row
          "corpus-oudnederlands" => :bounds_keys,
          "corpus-thomisticum" => :structured, # the works the site gives to Thomas: his lifetime
          #                                      1225–1274, class composition (the site has no
          #                                      chronology); other hands undated; no place claim
          "croala" => :year_range,
          "cs-wikisource" => :structured, # a pre-1500 work's census composition date (class
          #                                 composition); else the ZDROJ/VYDÁNO edition year
          #                                 (EDITION_FALLBACK, class edition)
          "csel" => :edition_year_text, # the Perseus family: the CSEL volume's imprint year (class
          #                               edition); the asset dates no work and no author
          "ctilc" => :structured,
          "cy-wikisource" => :edition_year_text, # P140: the scan Index Year= print year
          #                                         (1547–1800 prints + the censused later
          #                                         editions; date_class edition)
          "dacon" => :structured,
          "dcs" => :time_slot_band, # the chapter's DCS composition time slot → the ruled
          #                           "DCS time slot N" period_bands rows, composition class
          "damos" => :period_label, # the Aegean ceramic-phase chronology ("LM IIIA2 or LM
          #   IIIB") through the ruled Aegean rows of period_bands.yml (every
          #   held label covered); the site/findspot place hash rides along
          "dbbe" => :structured, # each occurrence's completion_date_floor/ceiling (ISO day bounds →
          #                        years; the epigram's copying date in its manuscript — no
          #                        class); place = the manuscript's place of origin, leaf to root.
          #                        Types and the translation siblings carry no date
          "dbnl" => :structured, # P165: the register's jaar — the transcribed witness's date (a
          #                        manuscript or first print: no class; a later printing: class
          #                        edition, or the header's first-print year as composition); no place
          "delpher-newspapers" => :structured, # P173: the issue's own dc:date (no class — the
          #                                      print IS the publication); place = the DIDL's
          #                                      place of publication (dcx:creation spatial)
          "dfhg" => :structured, # each volume's stated span (the repo READMEs) as the historians'
          #                        composition envelope (class composition, basis volume); volume
          #                        5 falls back to the printed volume's year (EDITION_FALLBACK)

          "dharma-deccan" => :structured, # P118-2: Ollett's origDate + the Vengī metadata TSV;
          #                                 place = the origPlace placeName (findspot)
          "dharma-mdt" => :structured, # P118-4: the rows' own Date CE / range envelopes
          #                              (certainty + evidence ride the date hash)
          "dharma-tamil" => :structured, # P120: the title's era-typed year (Śaka, Kollam —
          #                                config/eras.yml), else its regnal statement through
          #                                the accession table (config/south_indian_reigns.yml)
          "diccas" => :structured, # each book's byline author-life span (AH/CE pairs read
          #                          by magnitude), its own class composition; the
          #                          Qurʾān book has no byline and stays undated
          "dicta-library" => :structured, # the manifest's printYear (one "1925-1931" range),
          #                                 class edition; place = printLocationEnglish
          "digar-corpora" => :structured, # the ERB record's 008 date1 (u-digits widen to
          #                                 the decade), class edition; place = the 260 imprint
          #                                 place in the print's own form (Perno, Riia)
          "digital-mishnah" => :structured, # the witness's own date: the first scribe's handNote
          #                                   (bounds, else a century phrase), an msDesc date, the
          #                                   print's imprint, else the declared row (no class — the
          #                                   artifact's date); place = the first hand's region or the
          #                                   imprint town (the holding library rides metadata only)
          "digiliblt-tei" => :structured, # the header's creation date (a stated year range, else
          #                                 digilibLT's century-coded @from/@to → the century), else
          #                                 a year the title names; class composition
          "dio-epidoc" => :structured, # DI 7/77/102: origDate German prose (years, ranges,
          #                              A./M./E. and n.H./n.V./n.D. century fractions, vor/nach/
          #                              "o. früher" open ends); place = Epigraf's location string
          "diorisis" => :signed_year_key,
          "diplomatarium-norvegicum" => :structured, # each letter's printed date line (the editors'
          #                                           supplied figures and decades read as years,
          #                                           every year it names widening the envelope),
          #                                           no class — the act's own date; place = the
          #                                           place of issue (an editor-supplied place
          #                                           flagged place_inferred)
          "disco" => :author_century_band,
          "divinum-officium" => :place_only, # no dating (undatable); the local-calendar proper's
          #                                    jurisdiction (Rome, Passau, Utrecht …) is the "place"
          "drat" => :structured, # the item's century weights → the century envelope (signed
          #                        years, no class — the manuscript's estimated date); place =
          #                        the alleged provenance verbatim
          "dta" => :year_range,
          "ebible-pacific" => :structured, # P154: each translation's edition year as eBible records
          #                                  it (1868 / 1908 / 1922, class edition) — no place claim
          "ebl" => :period_label,
          "ecco-tcp" => :structured, # the BIBLFULL imprint envelope (the eebo-tcp lane)
          "ecg" => :structured, # each inscription's origDate (plain or -custom bounds, else its
          #                       own label: years, Roman centuries); place = the findspot's
          #                       Georgian name
          "edb" => :structured, # the EDR shape: origDate notBefore/notAfter-custom Julian years
          #                       (27,934 of 40,760 records); place = origPlace "Rome" + its
          #                       Trismegistos place URI (tm:2058 on every record)
          "edcs" => :structured, # SDAM's date_not_before/after envelope over EDCS's dating parts
          #                        (raw_dating verbatim); place = the findspot name + its WGS84
          #                        pair (EDCS "?" = unknown names nothing, the pair still places)
          "edr" => :structured,
          "e-rara" => :structured, # the MODS record's print-year envelope (class edition, the
          #                          transcribed imprint date as raw); place = the imprint place
          "eebo-tcp" => :structured,
          "elektire" => :structured, # P117-2: the portal's century of origin as an
          #                            envelope (composition class)
          "elephantine" => :structured,
          "elizabeth-bible" => :structured, # P152: the edition year its translation title states
          #                                   (1757, class edition) — the rendering is undated
          "erzya-nt-1821" => :compact_date_keys, # each book's datefrom/dateto (1821 the Gospels,
          #                                        1827 the rest): the first print IS the Erzya
          #                                        translation's text (no class); no place claim
          "eltec-srp" => :structured, # P117-2: the firstEdition's typed years, place
          #                             = its pubPlace (publication place)
          "eltec-srp-ijk" => :structured, # the eltec-srp shape: the firstEdition typed dates, else
          #                                 the year in the file id (SRP1867a → 1867)
          "engishiki" => :structured, # each book's composition, the compilation ordered in Engi 5
          #                             (905) and presented in Enchō 5 (927), class composition;
          #                             no place
          "ennius" => :structured, # every fragment's author, Ennius (239–169 BCE) — his life
          #                          as the works' composition envelope (class composition)
          "emmo" => :structured, # the Folger catalogue's per-manuscript date (class
          #                        composition, one-year envelope from partial dates) with
          #                        the dateline writing place — the adapter minted both
          #                        from the start, but this registration was missed at the
          #                        shipping gate, leaving the shelf dark on the timeline
          "grand-tour" => :structured, # each journal's dated-entries envelope (class
          #                        composition, the diary's own first/last entry dates) —
          #                        minted from the start but unregistered at its shipping
          #                        gate (the emmo shape again); caught by the timeline
          #                        registration guard's first sweep
          "erab" => :structured, # each archive text's year of writing-down (the normalized
          #                        file's y, else the TMP line's years; class-less)
          "etcbc-targum" => :place_only, # P153: the Genizah texts' findspot ("Cairo Genizah");
          #                                no date field upstream (edition years ride
          #                                base_edition, never a date)
          "etrulab" => :place_only, # no date upstream ("Not specified" on every record); place =
          #                           the origPlace find region as the record states it
          "evans-tcp" => :structured, # the BIBLFULL imprint envelope (the eebo-tcp lane)
          "extrabiblical" => :work_era, # each ETCBC book's attributed era (config/work_eras.yml,
          #                               keyed on metadata "book"); place = the find-site hash
          #                               (ancient name + Pleiades id) the adapter's table carries
          "farpahc" => :structured, # the file-name year, the corpus's own dating of each translation
          #                           (one-year envelope; the info record's Date rides date_record)
          "first1k-greek" => :edition_year_text,
          "formulae-open" => :structured, # P164: the charter edition's dateline <date> children
          #                                 (when / notBefore-notAfter envelope; class-less — the
          #                                 charter's own date); place = the edition's issuing place
          "fornsvenska" => :compact_date_keys,
          "freem" => :structured, # presto_max's file-name year and Gallicorpora's file-name century
          #                         (class edition); the CornMol, SETAF and Presto-gold subcorpus
          #                         labels as bands (17th c. composition, 16th c. edition, 16th–18th c.)
          "freising" => :structured, # the edition's own witness dating of the Clm 6426 record
          #                            (Kos: 972–1039, artifact class) on the transcription
          #                            layers; the modern translation siblings stay undated
          "gams-zrcalo" => :structured,
          "ganjoor" => :structured, # P153: the poet's life from the site's poets list (lunar-Hijri
          #                           birth..death → CE), class composition; place = the poet's
          #                           death place toponym (name + coordinates)
          "geste" => :structured, # each poem's composition date from the TEI header (the DEAF's
          #                         dateComposition, else the editors' untyped <creation> date),
          #                         class composition; place = the one region a lieuComposition
          #                         names (Picardie, Champagne, Lorraine …), else none
          "giellalt-corpus" => :year_key, # the converted file's header <year> — the publication
          #                                 year of the source (the print year in the historical
          #                                 folders: 1757, 1840, 1873, 1895); place = the header's
          #                                 rare <place>, named
          "glaux" => :signed_bounds_keys,
          "gregobase" => :structured, # the chant's source books: a manuscript witness's own
          #                             period (Hartker c. 990-1000; class-less), else the printed
          #                             books' years (min..max, class edition); no place claim
          "gretil-legacy" => :work_era, # the work's attributed era (config/work_eras.yml,
          #                               keyed on metadata "work" = the GRETIL file stem)
          "gu-wikisource" => :edition_year_text, # P120-3: the scan Index's verbatim
          #                                         વર્ષ= print year (date_class edition)
          "guaman-poma" => :structured,
          "gutorglyn" => :structured, # the editors' Date note per poem: its fifteenth-century
          #                             years as the envelope, class composition; no place claim
          "hachidaishu" => :work_era, # each imperial anthology's compilation, from the order to
          #                             the presentation (config/work_eras.yml, keyed on metadata
          #                             "anthology"); the poems inside are older — the anthology's
          #                             era, not each poem's
          "hmml-reading-room" => :structured, # P154: the catalogue's own envelope (min beginDate ..
          #                                     max endDate over the parts, century label raw;
          #                                     18,001 of 18,892 records, 2026-11-01 generation),
          #                                     artifact class; place = the part's city of origin,
          #                                     else its country (4,448 records) — the holding
          #                                     repository is never taken for the origin
          "honkoku" => :ndl_catalog_date, # the NDL catalog record the HonkokuNdlCatalog join
          #                                  writes for NDL-held materials (出版日 envelope),
          #                                  else the label's nengō "date" (parse time)
          "hab-edoc" => :structured, # the print's imprint year (class edition), else a manuscript's
          #                            origDate or a letter's correspDesc date (class-less); place =
          #                            the imprint pubPlace / origPlace / sending place verbatim
          "helsinki" => :structured, # the header's Helsinki sub-period of composition (class
          #                            composition), else of the manuscript (no class); O1 open
          #                            below 850
          "hgds" => :structured, # each codex header's printedDate (years, ranges, century phrases
          #                        by the thirds convention; "before 1508" open below), class-less — no place
          "omagyar" => :structured, # the site list's date per minor text and Bible (years, ranges,
          #                           century phrases by thirds, "around" ±25); each letter's own
          #                           origin column, place = the town it names (verbatim)
          "hr-wikisource" => :era_band_key,
          "hrcak-marulana" => :structured, # the record's datacite Issued year (class edition)
          "icepahc" => :structured, # the file-name year, the corpus's own dating of each text (one-
          #                           year envelope; the info record's Date prose rides date_record)
          "ibsen-skrifter" => :structured, # a play's base witness (first print's day/year or a
          #                                  manuscript's written date), a letter's origDate
          #                                  (@when, or the notBefore/notAfter window), a poem's
          #                                  earliest dated witness else the editors' contents-table
          #                                  year / collection imprint — typed dates, no class;
          #                                  place = a letter's place of writing (origPlace)
          "iedc" => :iso_prefix_key,
          "igntp" => :gregory_aland, # the manuscript's Gregory–Aland number ("ga") → the
          #                            reference table's date (config/gregory_aland_dates.yml,
          #                            Wikipedia's lists after Aland's Liste), class attributed;
          #                            a later hand's supplement (supplement_of) stays undated
          "ig-cyprus" => :structured, # IG XV 1,1: origDate prose, unsigned BCE years and
          #                             centuries (the syllabary's era); place = origPlace
          "inel-kamas" => :structured, # the coma's Date of recording (a year, a year range, a
          #                              decade "196X"; no class — when the text was recorded);
          #                              place = the recording Settlement + its own WGS84 point
          "inel-enets" => :structured, # the inel-kamas shape; worded dates read as the envelope of
          #                              every year and decade named ("1970s to 1990s")
          "inel-nganasan" => :structured, # the inel-kamas shape (its coma says Year of recording)
          "inel-nenets" => :structured, # the inel-kamas shape (the same coma keys)
          "inel-selkup" => :structured, # the inel-kamas shape (the same coma keys)
          "tartu-livonian" => :structured, # the year each Livonian text was written down or
          #                                  recorded (<lindistus aasta>, "1888?" kept in raw; no
          #                                  class); place = the village + its own WGS84 point
          "iospe" => :structured, # the origDate envelope (notBefore/notAfter; the template's 0001
          #                         placeholder gives way to the editor's prose, basis "prose");
          #                         place = the origin place + its Pleiades id (authority list),
          #                         the findspot's GeoNames URL beside
          "telamon" => :structured, # the origDate envelope (notBefore/notAfter, @when, atLeast/atMost;
          #                           raw = the English seg); place = the origin place and the findspot,
          #                           GeoNames + Pleiades from the upstream authority lists
          "ipchg" => :structured, # the file-name year, the corpus's half-century slot dating of
          #                         each text (one-year envelope; a differing tree-ID year rides
          #                         id_year)
          "ircyr" => :structured, # the origDate envelope (EFES notBefore/notAfter, @when, atLeast/
          #                         atMost); place = the ancient findspot (SLS gazetteer URL verbatim)
          #                         + the modern findspot's GeoNames ref
          "irt" => :structured, # the ircyr shape (the same EFES dialect); the papyri.info ostraka
          #                       add Pleiades + GeoNames keyword refs
          "itant" => :structured,
          "coptot" => :structured, # each manuscript's date from the room's own list (century or year)
          "it-wikisource" => :structured, # each page's composition date (class composition,
          #                                 the basis in raw): a censused work's window, else
          #                                 the header's year/century/translation year, else
          #                                 the century category; place = the censused
          #                                 works' attributed place, named
          "itkc" => :structured,
          "jaschke-1881" => :structured, # P152: the 1881 London edition year on every page
          #                                (the reference-shelf mold; the imprint rides
          #                                "imprint" — the printing place, no place claim)
          "josephus-latin" => :structured, # the LATIN version's era per work (De excidio c. 370,
          #                                  Bellum c. 400, Antiquities/Apion mid-6th c. — the
          #                                  project's own datings), class composition; the Greek
          #                                  originals ride metadata "original", undated; no place
          "ja-wikisource" => :header_year_or_era_band, # the page {{header}} year= (the work's
          #                                               own year, composition class) else the
          #                                               era-category band (precision era)
          "jv-wikisource" => :edition_year_text, # P140: the scan Index Year= (else the file
          #                                         name's year) — the print (date_class edition)
          "ko-wikisource-mk" => :structured,
          "kabc-bj" => :structured, # each text's composition date from its own prefaces (the
          #                           Kyunyŏ-jŏn: 1075, the after-preface's 咸雍十一年), class
          #                           composition — no place
          "kannada-texts" => :structured, # P118-3: the repo README's work dates
          #                                 (941, 953, ca. 1042), composition class
          "kdsp" => :structured,
          "korba" => :structured,
          "korpus16" => :structured, # P160-6: the book header's print year (+ a siglum's
          #                            "1581-82" span), class edition; place = the imprint
          #                            place as the portal names it (Tübingen, Ljubljana …)
          "kyprianos" => :structured, # a text's own copy dates, a catalogue manuscript's date
          #                             earliest/latest (signed years, no class — the object's
          #                             date); place = the findspot + its Trismegistos place id
          "kytexts" => :structured, # each text's recording year from the text list (1997–2007,
          #                           no class — when the telling was recorded), widened to the
          #                           session year its id names where the two disagree; place =
          #                           the village (Kolymskoe, Nelemnoe)
          "langas" => :structured, # each record's year of writing (else the year of its date of
          #                          issue or publication; no class — the document's own date),
          #                          raw = the date of issue when stated ("1753.07.20"); place =
          #                          the place of writing as the record names it (Concepcion)
          "latinnow" => :structured, # each inscribed object's date_range_start/end (signed
          #                            years, 0/0 = no date; "cert" uncertain); place = the
          #                            place name + the joined Pleiades/TM/GeoNames/Wikidata
          #                            refs + the row's own WGS84 point
          "litopys" => :era_band_key,
          "llct1" => :structured, # P164: every charter's own year (714–869) — an
          #                         original's artifact year (no class), a copy's act year
          #                         (class composition); place = the place of issue verbatim
          "llyfr-ancr" => :structured, # the manuscript's colophon year 1346 on every text (the
          #                              copy, no class); place = Llanddewi Brefi, its place of writing
          "lnb-newspapers" => :structured, # the issue's year from its file name (no class — the
          #                                  print IS the publication; the archive names no day);
          #                                  place = the header's publicationPlace (Riga, Libau)
          "local-library" => :year_key,
          "macula-greek" => :work_era, # each NT book's attributed composition era (config/work_eras.yml,
          #                              the rp-byzantine rows, same_as; keyed on metadata "nt_book")
          "makhzan" => :structured, # each Ottoman manuscript's Volume Date (the copy: a year,
          #                           "c. 1500" circa, "17th c." a century), no class; place =
          #                           upstream's Place of Origin when named (polity grain)
          "manroto" => :structured, # the fascicle's year envelope, bracketed from the years its
          #                           records state (sexagenary or regnal, the Gregorian year the
          #                           Manchu year begins in) in the reign's chronological order;
          #                           no class; no place
          "manx-texts" => :structured, # each work's manifest date (created: one year; the
          #                              createdCircaStart/End pair) or, for the fragment
          #                              collections, the envelope of the rows' Date cells;
          #                              no class; no place field
          "matenagirk" => :structured, # the doc id's "5th Cent." era label as the composition
          #                              envelope 401–500 (class composition); no place
          "mazarinades" => :structured, # the bibliographic entry's typed dates (Moreau,
          #                               Mazarine, Carrier …: the narrowest year envelope);
          #                               place = the imprint pubPlace + its GeoNames ref
          "mcvf-ppchf" => :structured, # the file name's date of composition ("or best estimate";
          #                              "116x" the decade), class composition — upstream's one
          #                              uniform claim per text; the record's date prose rides raw
          "mdz-protestant" => :structured,
          "memis" => :structured, # the inscription's typed origDate (Slovene prose: a year,
          #                         a day date, "1581/2", "2. pol. 15. stol."); place =
          #                         the origPlace ("Iustinopolis (Koper)", "Piran")
          "memo" => :structured, # each volume's catalogue year (a first edition: the corpus
          #                        admits no reprints), one-year envelope, no class; no place
          #                        column (the publisher rides raw)
          "menota" => :structured,
          "meroitic-griffith" => :place_only, # Griffith's site for each inscription, verbatim;
          #                                     upstream carries no date
          "middle-dutch-witnesses" => :structured, # each witness's origDate: typed notBefore/notAfter
          #                                          when both are filled, else the wording's years
          #                                          (no class — the copying or printing date);
          #                                          orig_place the editors' origin (41 of 48 dated)
          "middle-turkic" => :structured, # each manuscript's Date of Copying, the main hand's
          #                                 (a year, an A.D. year, a range, a century band; "Around"
          #                                 and "mid-" flagged circa; no class — the copying date);
          #                                 orig_place its Place of Copying
          "mhdbdb" => :structured, # the project's own composition dates (the header's
          #                          "Entstanden …" note, else its working table's "Datum
          #                          von/bis"), else the edition's imprint year (class edition);
          #                          no place
          "paramara" => :structured, # P153: the Period field's leading era-typed year
          #                            (config/eras.yml VS/Śaka); place = the Location findspot
          "mk-wikisource" => :structured,
          "mnc-wikisource" => :structured, # each censused work's composition date (class
          #                                  composition; the basis in raw — a date line, a reign year)
          "mongolic-pd" => :structured, # each work's edition year (the africa-pd mold); the
          #                               imprint rides "imprint" — no place claim
          "mordvin-folk-poetry" => :compact_date_keys, # the song header's datefrom/dateto (the
          #                                              recording; vol. V's recording_time read
          #                                              to its year); place = the singer's locale
          "my-wikisource" => :structured, # the page's period category as its dynastic span, or the
          #                                 header year= when it states one exact year inside it
          #                                 (Burmese era via config/eras.yml); class composition
          "mqdq" => :structured, # the header's era code → the class's signed-year envelope (class
          #                        composition, the author's era); no place claim
          "ms-wikisource" => :structured, # P120-3: the manuscript's stated date (header
          #                                 year= / Index Year=; "abad ke-N" a century)
          "tr-wikisource" => :structured, # each inscription's date: KT 732 / BK 735 from the texts' own
          #                                 animal-cycle date lines (no class), Tonyukuk c. 716–726
          #                                 attributed (class composition); place = the findspot
          "kw-wikisource" => :structured, # each censused Cornish work's composition date (class
          #                                 composition; a colophon date or the attributed span);
          #                                 place = the attributed place of composition
          "nb-no" => :structured, # P165: the item record's issued year (+ the untouched
          #                         imprint date where it differs), class edition; place =
          #                         the imprint place in the print's own form (Christianiae)
          "ndl-kotenseki" => :structured,
          "newar-wikisource" => :structured, # each manuscript's copying date: Nepal Saṃvat colophon
          #                                    years (config/eras.yml), else the Commons file page's
          #                                    century; orig_place Nepal, or the town a catalogue names
          "neopunic-jongeling" => :script_band, # the pages date no text: the Neo-Punic script
          #                                       tradition's ruled span (precision era); place =
          #                                       Jongeling's site heading (country only under "OU")
          "ninjal-textdb" => :structured, # each work page's Publication Date (1592/1593/1596,
          #                                 class edition); place = the title page's imprint
          #                                 (Collegio Amacuſa → Amakusa) on amhk/amis
          "niupepa" => :structured, # the issue's own Greenstone Date (YYYYMMDD / YYYYMM / YYYY)
          #                           → a one-year envelope, the ISO day/month raw; no class
          #                           (the print IS the publication); no place in the record
          "noscemus" => :structured, # P160: the copy's imprint year from its Transkribus Title
          #                            label (the print IS the document), else the typed Created
          #                            From/To year, else the joined wiki work's Year; place = the
          #                            imprint's first town
          "nivkh-corpus" => :structured, # each text's own date as the corpus states it — of
          #                                recording, telling or publication (1890–2026; a bare
          #                                year written 01.01.YYYY), no class; no place fields
          "nrich-geumseokmun" => :structured, # the record's 연대: every year it names outside the
          #                                     reign glosses (and centuries), as their envelope; no
          #                                     year → the era's (시대) dynasty span, raw "era: …";
          #                                     place = the find-spot (출토지) as written
          "ntvmr" => :structured, # the INTF Liste's century field (III, IV/V, '1291/92') → the
          #                         envelope of every century/year it names; no class (the
          #                         manuscript's own date); the holding library rides metadata
          #                         country/settlement/repository, never "place"
          "nysvenska" => :structured, # each Korp text's datefrom/dateto years (no class), else
          #                             the author's life years (Bellman) or the corpus's own
          #                             span (two lag1734 chapters, two forarbeten volumes) as
          #                             class composition; the Vasa NT 1526–1541 (composition);
          #                             place = Stockholm for the town book only
          "nytud-uralic" => :structured, # each collection's recording envelope (Munkácsi 1885–87,
          #                                Paasonen 1900–02, Steinitz 1935 …); place = the text's
          #                                locality from the metadata table, or the collection's river
          "obi-burmese" => :ce_year_text,
          "ociana" => :script_band, # the record's script TRADITION banded through the ruled
          #                           ANA period_bands rows (precision era); site + region/
          #                           country + the WGS84 pair place it; its findDate is the
          #                           DISCOVERY date (survey year), never a dating claim
          "ocp" => :structured, # each work's composition span from its introduction (class
          #                       composition, basis introduction) on the version in the
          #                       work's original language; 4Q548's manuscript hand (artifact)
          "ogham" => :ogham_date, # upstream's typed origDate bounds (notBefore/notAfter), else
          #                         the century prose of the same element
          "openampd" => :structured, # the header's Julian date (the editors' conversion of the
          #                            Pahlavi date): its year, raw = the Julian prose; the
          #                            Pahlavi date rides date_pahlavi; "Undated" mints none
          "oic-htr" => :structured, # the manuscript's ONP dating: the envelope of every year
          #                           its joined ONP rows name (later hands included), raw =
          #                           the dating strings; unjoined folders take the corpus's
          #                           own 1150–1449 window (date_basis corpus_scope); no place
          #                           of writing in the asset (repository = present location)
          "okhc" => :year_key,
          "old-serbian-diac" => :structured, # each charter's date from its heading (a day → the
          #                                    year, or a year span), no class; the headings name the
          #                                    recipient (Dubrovnik, Hilandar), never a place of issue
          "opengnt" => :work_era, # each NT book's attributed composition era (config/work_eras.yml,
          #                         the rp-byzantine rows, same_as; keyed on metadata "book")
          "openmgh" => :printed_year_text,
          "or-wikisource" => :structured, # each censused work's composition date (class
          #                                 composition, the basis in raw: the poem's own dating
          #                                 or the poet's working life); place = attributed, named
          "otdo" => :date_text_prose, # the header's free-prose Date ("ca. 797, end of the reign of
          #                             Khri srong lde brtsan", "780-800?", "post 763") read into
          #                             an envelope, the prose riding verbatim as the raw
          "ottoman-ocr" => :structured, # each work's attributed composition era (class composition,
          #                               the adapter's COMPOSITION table) else its print year (class
          #                               edition; a Hijri-only label as its CE envelope); no place
          "papygreek" => :structured, # document_meta's IDP/HGV writing-date envelope (one-sided
          #                             where upstream gives one bound); place = the region
          #                             label's country ("Egypt: U15" → Egypt)
          "papyri-ddbdp" => :structured, # the DCLP literary documents' header origDate
          #                                envelope + findspot (PapyriHeader); the DDbDP
          #                                texts carry no date/place keys — their rows are
          #                                the HGV walk's (axis_source hgv), never doubled
          # the Perseus family: the sourceDesc imprint year of the printed
          # edition each encoding follows (date_class edition); the works'
          # composition eras come from the TLG concordance lane instead
          "perseus-greek" => :edition_year_text,
          "perseus-latin" => :edition_year_text,
          "perseus-latin-treebank" => :structured, # the poets: mqdq's era class of the work (class
          #                                          composition); the prose: the treebanked
          #                                          edition's imprint year (class edition) — no place
          "pgp-geniza" => :structured, # the document's own dating (doc_date_standard, the CE
          #                              conversion of its AM/Seleucid/Hijri date), else the
          #                              scholar's inferred date (basis in raw); place = the
          #                              origin + its places.csv point; destination = a role row
          "paths-colophons" => :structured, # the colophon's own Era-of-the-Martyrs year read from
          #                                   its text (AM Y → 283+Y/284+Y, the copy date, no
          #                                   class); place = the toponym list of tagged placeNames
          "pathyris-topography" => :structured, # upstream's typed date_from/date_to → signed
          #                                       years (the Date label raw); place = Pathyris,
          #                                       Trismegistos Geo 1628, the dataset's own scope
          "pceec2" => :structured, # each letter's METADATA date (a year, "?" conjectural, "1510S"
          #                          the decade), the corpus's own letter record
          "pcmep" => :structured, # the file-name period band (M1a 1150–1200 … M3 1350–1420)
          "pl-wikisource" => :era_band_key,
          "pracalit-htr-gt" => :structured, # the record's dating of the Berlin Vetāla (1675, the
          #                                   copying, no class); orig_place Nepal (the record's own)
          "pleias-french-books" => :structured, # the Gallica catalogue's imprint year (ranges and
          #                                       "1607-16" closes widen it), class edition
          "pnm" => :structured, # the inscription's dating sort codes at dynasty grain (TLA
          #                       thesaurus bands; the label raw); place = the object's provenance,
          #                       else its production place, with WGS84/TM/Pleiades from PNM's places
          "polyglotta-tlb" => :structured, # a version label's translation date ("(649CE)",
          #                                  "286 A.D.", "(8-9th century)"), class composition
          "popolwuj" => :structured, # the K'iche' text's composition c. 1554–1558 (class
          #                            composition); the copy of 1701–1703 rides metadata only
          "ginza" => :structured, # the Left Ginza's lead manuscript A (Code Sabéen 1), written 1560
          #                         (class artifact); the German translation carries no date
          "ppchy" => :structured, # P152: each text's sources-page Date (a year, Approx., Between,
          #                         19xx, the court testimony's range); place = the dialect's
          #                         town/region localization (Regensburg, Cracow, Prague …)
          "prague-bible-1488" => :structured,
          "lupac-nt-1440" => :structured, # the manuscript's own 1440 on every run of folios (no
          #                                 class — the artifact's date); orig_place Bohemia
          "prakrit-texts" => :source_edition_year, # the printed edition each TEI follows
          #                                         (sourceDesc → source_edition.date: Pischel
          #                                         1880, Jacobi 1962), class edition; its
          #                                         imprint city is lineage, no place claim
          "pramana-jaina" => :structured, # each work page's Date ("100 BCE – 466 CE": the
          #                                 work's composition span as Pramāṇa states it,
          #                                 class composition); no place claim
          "prilit" => :year_range,
          "pta" => :structured, # P154: the work's dct:created span (class composition); the
          #                       catalog's unfilled 0030–0800 default mints none; place =
          #                       the work's dct:spatial Pleiades id. A work without a span
          #                       falls back to its edition's year (EDITION_FALLBACK)
          "pvl-collation" => :era_band_key, # the chronicle's attributed 1110s redaction on every
          #                                   witness (the litopys PVL section's band); place Kyiv
          "quranic-corpus" => :work_era, # the Quran's attributed composition era
          #                                (config/work_eras.yml, keyed on metadata "work");
          #                                the morphology file carries no date field
          "rea" => :structured, # upstream's century grid per text ("9.1", "9-10", "M: 9.2;
          #                       C: 10.2" — the union of the manuscripts' claims), the
          #                       CoraDateLane century convention; the Latin -lat siblings
          #                       carry none. No place claim: "depository" is the present
          #                       holding library
          "ref" => :structured,
          "rem" => :structured,
          "ren" => :structured,
          "rhyddiaith" => :structured, # each manuscript's Huws date band from the index (the copy,
          #                              no class); no place claim
          "rkts-kanjur" => :structured, # each edition's block-carving years (Lhasa 1920–1934,
          #                               Lithang 1608–1623), date_class edition — the texts
          #                               themselves are 8th–14th-century translations, undated
          "rp-byzantine" => :work_era, # each NT book's attributed composition era (config/work_eras.yml,
          #                              keyed on metadata "book"); the 2018 edition_year is
          #                              edition-class metadata, not rowed
          "rsti" => :place_only,
          "ru-wikisource" => :era_band_key,
          "runesdb" => :structured, # P160: the per-find LIDO record's Production event
          #                           (earliest/latestDate — the artifact's dating); place =
          #                           the Finding event's find place + its GML point
          #                           (manuscripts' holding libraries never place)
          "saga-corpus" => :structured, # the modern edition's imprint year (1968–1991, class
          #                               edition) — the files date no composition; the imprint
          #                               place rides "pub_place", never a place claim
          "sblgnt" => :work_era, # each NT book's attributed composition era (config/work_eras.yml,
          #                        the rp-byzantine rows, same_as; keyed on metadata "book")
          "scat" => :structured, # the release catalog's century (the witness's, beside the
          #                        shelfmark) as a century envelope; no place claim
          "sdhk" => :structured, # each charter's datefrom/dateto years (YYYMMDD for the 9th
          #                        century), no class — a translation-labelled charter's
          #                        act date is class composition; place = the place of issue
          #                        verbatim
          "seal" => :period_label,
          "senie" => :structured, # the TEI header <date>: the print's or manuscript's year,
          #                         a "1681_90" span as its envelope — the artifact date
          "sheneset" => :structured, # the Nag Hammadi codices' manufacture, the header's
          #                            origDate (300–400, the artifact date — no composition
          #                            date is claimed); place = Nag Hammadi, the find place
          "shiratori-shm" => :structured, # the 1943 Tōyō Bunko edition year (class edition)
          "sigla" => :period_label, # P142: the Linear A inscription's Minoan ceramic phase
          #                           ("LM IB", "MM IIB") through the ruled Aegean rows;
          #                           place = the site (Haghia Triada, Khania …)
          "siddham" => :structured, # P118-4: the title's era-typed year (config/eras.yml)
          #                           or century attribution
          "sii-clean" => :structured, # P122-3: the SII heading's A.D. / Śaka year or the
          #                             summary's reign line; place = the heading's village
          "sillok" => :structured,
          "sjw" => :structured,
          "sks" => :structured, # a work's first-publication day (the SKS header); journals,
          #                       notebooks, papers and letters by their own dated entries and
          #                       letters' envelope — no class (typed dates); no place claim
          "skvr" => :structured, # each recorded text's y attribute, the year of recording
          #                        (class-less: the recording, not the composition)
          "sl-wikisource" => :structured,
          "slavistics-pd" => :structured, # the text's own edition year (a facsimile
          #                                 reprint keeps its first edition's); the imprint
          #                                 rides "imprint", never "place" — no place claim
          "soas-tibetan" => :century_prose,
          "stationers-register" => :structured, # each copy entry's own Register date (the Clerk's
          #                                       day, or the SRO editors' company-year span for
          #                                       the undated early entries) — the artifact basis;
          #                                       placeName mentions only, never a "place" claim
          "socinian-letters" => :structured, # P160: the cover letter's correspAction[sent]
          #                                    date (when / from-to / notBefore-notAfter) as a
          #                                    year envelope, class composition; else the
          #                                    received date as a terminus ante quem; place
          #                                    = the sending place + its GeoNames URL (place_ref);
          #                                    the receiving place rides its own ROLE_PLACES row
          "stepbible-tagnt" => :work_era, # each NT book's attributed composition era
          #                                 (config/work_eras.yml, the rp-byzantine rows,
          #                                 same_as; keyed on metadata "nt_book")
          "stgall-priscian" => :structured, # the manuscript's copying (AD 850–1, upstream's
          #                                   statement) on every page; orig_place "Ireland (?)"
          #                                   — upstream's hedge — while St Gallen (the holding
          #                                   library) rides "repository", never a place claim
          "wurzburg-glosses" => :structured, # the codex, upstream's "about the 8th century"
          #                                    (700–800) on every column; orig_place "Ireland (?)"
          #                                    hedged, Würzburg rides "repository" only
          "gloss-vibe" => :structured, # the Vienna Bede codex, upstream's "Late 8th to early 9th
          #                              century." (767–833) on every chapter; no place (origin
          #                              unknown upstream), Vienna rides "repository" only
          "early-irish-glossaries" => :structured, # the glossaries' composition, upstream's
          #                                          "compiled from the seventh or eighth century
          #                                          onwards" (600–, class composition)
          "pomic" => :structured, # each text's composition date, the annotation manual's DATE
          #                         line (13 of 14; the Three Drinking Horns undated)
          "statutes-realm" => :structured, # P160-7: the act title's reign + session label
          #                                  (Old Style legal year → [Y, Y+1]) met with vol. 7's
          #                                  Rot. Parl. regnal citation (StatutesRealmDating)
          "su-wikisource" => :edition_year_text, # P140: the scan Index Year= print year
          #                                         (date_class edition)
          "syriac-corpus" => :when_key,
          "syriac-htr-gt" => :structured, # each manuscript's own date (the ÖNB colophon's 1554;
          #                                 SMMJ 36's 1100–1399); place = Vienna for the ÖNB codex
          "tanzil" => :work_era, # the Quran's attributed composition era
          #                        (config/work_eras.yml, keyed on metadata "work");
          #                        the text file carries no date field
          "te-wikisource" => :edition_year_text, # P140: the scan Index సంవత్సరం= print year,
          #                                         else the header's (date_class edition —
          #                                         never the poets' composition era)
          "th-wikisource" => :edition_year_text, # P120-3: the Index ปี= print year,
          #                                         BE converted to CE (date_class edition)
          "theatre-classique" => :structured, # the transcribed edition's title-page year (class
          #                                     edition), else the site's periode band
          #                                     (composition); place = the imprint city
          "theot" => :structured, # each manuscript's date from its THEOT book page ("17th",
          #                         "l15th", "1588/9" → a century or year envelope, no class);
          #                         unlisted sigla undated; no place claim
          "tianyige" => :structured, # P154: the record's reign era + year through the
          #                            eras.yml nianhao rows (a one-year envelope, class
          #                            composition on the hash; upstream's western_year
          #                            agrees on all 312); place = the provincial
          #                            record's province (順天府 …) — metropolitan and
          #                            palace records carry no place key by design
          "ticha" => :structured,
          "tischendorf" => :work_era, # each NT book's attributed composition era (config/work_eras.yml,
          #                             keyed on metadata "book"); the 1869/1872 edition_year is
          #                             edition-class metadata, not rowed
          "titus-bactrian" => :structured,
          "titus-manichaica" => :place_only,
          "titus-old-albanian" => :structured, # the edition's own stated year — Blanchus's title
          #                                      page 1635 (class edition, Rome rides "place"),
          #                                      Matrënga's header "(1592)" (class composition)
          "titus-old-lithuanian" => :structured, # the catechisms' print year in TITUS's own text
          #                                        siglum (Kat.1579 / Kat.1595 / Kat.1719), edition
          "titus-old-prussian" => :structured, # each catechism's title-page print year (class
          #                                      edition — 1545 / 1545 / 1561); the Enchiridion's
          #                                      stated Königsberg rides "place"
          "titus-sogdian" => :place_only, # the page findspot (one site every line resolves to)
          "titus-tocharian-a" => :place_only,
          "titus-tocharian-b" => :place_only, # the A family's findspot mining
          "turkic-pd" => :structured, # each work's print year (the mongolic-pd mold; Radloff's
          #                             bound series spans 1895–1899); imprint rides "imprint"
          "typikon-bible" => :structured, # P153: the edition year the dump records (1688, class
          #                                 edition) — no place claim
          "uk-wikisource" => :era_band_key,
          "usep" => :structured, # history/origin/date bounds (the form's "unknown" 1..2 placeholder
          #                        dropped at parse); place = the origin placeName + its Pleiades id
          "vakk" => :structured, # the text list's year ("1535", "1485-1495"); the court
          #                        protocols place at their Vald (the sitting commune)
          "vedic-prose-corpus" => :structured, # the corpus readme's "first millennium BCE" on the
          #                                      seven Vedic sections (class composition); the
          #                                      commentaries and the English siblings carry none
          "viet-wikisource" => :structured,
          "vks" => :structured, # the Korp text elements' text_datefrom/text_dateto, the file's
          #                       envelope (collection files carry per-passage years too)
          "vnsk" => :structured, # the Korp text's text_datefrom/text_dateto; seventeen undated
          #                        texts fall back to the title's own year or "-luku" span
          "vuk-danicic" => :structured, # P117-2: the translation era per testament
          #                               (NT 1847, OT 1865–1868), composition class
          "wellcome" => :structured, # P165: the catalogue's production-date labels → the print
          #                            year envelope (class edition); place = the first imprint place
          "wulfila" => :structured, # the edition's creation note: the Bible translation of the 4th
          #                           century CE (301–400, class composition) on the 18 biblical
          #                           books; the minor fragments carry no date; no place claim
          "ycoe" => :structured, # each text's Ker manuscript date from the corpus's Text
          #                        Information page (century / half / quarter bounds), else
          #                        the file name's Helsinki period of composition (class
          #                        composition), else its manuscript period
          "barhebraeus" => :structured, # the Chronography's composition, attributed (1264–1286,
          #                               class composition); place = Maragha, attributed
          "field-hexapla" => :structured, # the readings' attributed composition (the LXX from c. 280
          #                               BCE to the 4th-c. notes, class composition); unplaced
          "omoro-soshi" => :structured, # each book's compilation date as the index page states it
          #                               (1531, 1613, 1623; the anthology's span for the two it
          #                               leaves undated; class composition); place = Shuri
          "zh-wikisource" => :dynasty_band,
          "zkt-wikisource" => :structured # each censused Khitan inscription's date as the page
          #                                 states it (an era year, else the dynasty's span; class
          #                                 composition); place = the findspot, the place written
          #                                 on or the holding museum, as the page names it
        }.freeze

        SLUGS = SHAPES.keys.freeze

        # Attributed-era dating, its own labeled class (P104-1): sources whose envelopes date the WORK's
        # composition era (author-era), not an object — their rows carry
        # date_class "composition". croala's year ranges were the class's
        # precedent (its lect=dates posture rides exactly these bands).
        # corpus-corporum's three lanes (the catalog's work_composition
        # year, the author's born/died band, the header's author_date
        # ladder) all date the work or its author's life, never the Migne
        # print, so its rows join the class too.
        COMPOSITION = %w[croala diorisis glaux disco vuk-danicic elektire kannada-texts
                         corpus-corporum].freeze

        # P104-1: sources whose place claim rides a differently-named
        # metadata field. An override key is a findspot vocabulary with
        # explicit unknown-class values ("Unknown"), which mint no place
        # — the coptic-lane NO_PLACE stance; the default "place" key's
        # behavior is untouched.
        PLACE_KEYS = {
          "seal" => "provenance", "rsti" => "findspot", "titus-tocharian-a" => "findspot",
          # The eBL API's excavation site ("Nineveh", "Uruk") on the
          # fragments its refresh read carries.
          "ebl" => "findspot",
          "titus-manichaica" => "findspot",
          "titus-sogdian" => "findspot",
          "titus-tocharian-b" => "findspot",
          # P109-4: eebo-tcp documents ARE the early-modern prints — the
          # imprint place is the artifact's own production place (39k+
          # London). The parse-time bare town (imprint_place) is the
          # registry-shaped key and answers first; a conjecture doc
          # answers with its parse-time conjecture town as a declared-
          # uncertain claim (CONJECTURE_KEYS — "London?", never the raw
          # "[London?] printed" prose); only a doc the reading left
          # unplaced falls back to the verbatim imprint, cleaned of the
          # ESTC-style bracket/colon furniture and screened by the
          # no-place conventions (NO_PLACE_SHAPES). The TCP's own pub_place
          # (Ann Arbor) is lineage, exempted.
          "eebo-tcp" => %w[imprint_place imprint_place_conjecture source_pub_place],
          # The TCP sister collections ride the same imprint stance (the
          # print IS the document; the parse-time town answers first).
          "ecco-tcp" => %w[imprint_place imprint_place_conjecture source_pub_place],
          "evans-tcp" => %w[imprint_place imprint_place_conjecture source_pub_place],
          # P109-4: the ReM header's origin scriptorium ("Vorau",
          # "Siegburg (?)") — uncertainty markers ride verbatim.
          "rem" => "orig_place",
          # P118-R4 S5: the IEDC record's toponym LIST (143 of 1,316 docs,
          # censused 2026-10-11) — see #toponym_claim.
          "iedc" => "toponyms",
          # The OBI header's PLACE OF ORIGIN (720 of 1,121 files, census
          # 2026-10-18: "Mt. Tuyin, Bagan", "Hsu-pyu-kun village, Natogyi").
          "obi-burmese" => "place_of_origin",
          # The places sweep (census 2026-10-21): the Gysseling atlas
          # localizes 63 of 2,226 texts to a dialect REGION only
          # ("Holland-West", "Zeeland") — the region answers when no town
          # does, a declared-coarse claim at region grain; the region
          # itself facets on every doc (config/facet_map.yml).
          "corpus-gysseling" => %w[place region],
          # The Old Dutch witnessLocalization: 7 of the 17 region-bearing
          # works name no place ("Zuid-Nederrijn", "Utrecht") — same rule.
          "corpus-oudnederlands" => %w[place region],
          # The Corpus Oudfries names no town at all: every witness's
          # manuscript_region (Emsingo, Rüstringen, West Lauwers …) is the
          # whole claim — region grain, declared coarse in the posture.
          "corpus-oudfries" => "region",
          # The Divan volume's region (upstream's English gloss of each
          # volume's title page: "Artsakh", "Lori province", "Ukraine,
          # Moldova") — the notices carry no village heading, so region
          # grain is the whole claim, declared coarse in the posture.
          "calfa-inscriptions" => "region",
          # KorBa's pubPlace role=region (the corpus's own classification
          # of the print/writing place) answers for the 117 of 2,091
          # texts with no role=place town (sejm acts, sermons).
          "korba" => %w[place region],
          # The NDL bibliographic record's 出版地 list (6,037 of 41,685
          # docs, ~5,040 naming a real place; census 2026-10-21). The
          # digitized item IS the print or manuscript, so its production
          # place is the artifact's own — the eebo imprint stance. Names
          # ride verbatim (京 · 東都 · 浪華 … — the historical spellings;
          # no registry rows yet, so unresolved: declared coarse).
          "ndl-kotenseki" => "publication_places",
          # ReF: the prints place by "place" (92 of 190), the manuscripts by
          # the header text-place — the Schreibort, the writing place (36;
          # the two never co-occur, census 2026-10-21).
          "ref" => %w[place text-place]
        }.freeze
        # Second, role-qualified places (the oracc-sender precedent): a
        # source whose documents name a place in ANOTHER role beside the
        # one the main row carries mints it as its OWN place-only row under
        # a labeled axis_source ("<slug>-<role>"), never merged into the
        # main row — a place consumer can always tell the roles apart, and
        # the place desk reaches the document from either place.
        # socinian-letters: the main row is the SENDING place
        # (place/place_ref, place_role "sent"); the cover letter's
        # correspAction[received] place rides place_received + its
        # register GeoNames URL (1,291 of 1,869 letters, 1,260 with the
        # URL — census 2026-11-06), verbatim like the sent ref.
        # pgp-geniza: the main row is the ORIGIN (where the document was
        # written); PGP's "destination" place relation (1,271 documents,
        # census 2026-11-16) rides its own role row, name only.
        ROLE_PLACES = {
          "pgp-geniza" => [
            { axis_source: "pgp-geniza-destination", name: "destination", ref: "destination_ref" }.freeze
          ].freeze,
          "socinian-letters" => [
            { axis_source: "socinian-letters-received", name: "place_received", ref: "place_received_ref" }.freeze
          ].freeze
        }.freeze

        # Third, places attributed by a CLASS the document carries (a ruled
        # mapping of the class onto its place, never a findspot): the
        # attributed place of composition, riding the document's own
        # composition row with the class named in date_raw.
        # The Quran's suras (quranic-corpus, tanzil): the traditional
        # Meccan / Medinan class of each sura (metadata revelation_type,
        # the Tanzil sura metadata — revealed before or after the Hijra of
        # 622) places it at Mecca or at Medina. Pleiades 29652 (Macoraba,
        # Mecca); Pleiades 814688 (Iathrippa, Yathrib — Medina's
        # pre-Islamic name; the record carrying its point and its TM and
        # Syriaca equivalences, beside the point-less 464208930 al-Madīna).
        # The class is the tradition's, contested sura by sura (Nöldeke's
        # chronology); it is stated, not adjudicated.
        REVELATION_PLACES = {
          "Meccan" => ["Mecca", "pleiades:29652"].freeze,
          "Medinan" => ["Medina", "pleiades:814688"].freeze
        }.freeze
        CLASS_PLACES = {
          "quranic-corpus" => { key: "revelation_type", places: REVELATION_PLACES, label: "sura" }.freeze,
          "tanzil" => { key: "revelation_type", places: REVELATION_PLACES, label: "sura" }.freeze
        }.freeze

        # Keys whose value is a parse-time CONJECTURE reading (the bare
        # town of a ?-marked imprint): it mints as the house's declared-
        # uncertain place claim — the town with the cataloguer's trailing
        # "?", the mark the certainty layer glosses as probable
        # (Certainty :cataloguer_query) — the same shape as the
        # verbatim-hedged names other sources carry ("Siegburg (?)").
        CONJECTURE_KEYS = %w[imprint_place_conjecture].freeze

        # ReF's text-place label ("Schreibort:", "(Schreibort)",
        # "Herstellungsort/Schreibort") — furniture, stripped before the
        # sentinel check; the hedges beside it ("(?)", "wahrsch.") stay.
        PLACE_LABEL = %r{\(?\s*(?:Herstellungsort/)?Schreiborte?\s*\)?\s*[:.]?}i
        # "not listed in teo" — rsti's own absent-findspot sentinel;
        # "s.l" — the imprint world's sine loco (eebo, 1,311 docs);
        # "?" — a bare unknown mark (obi-burmese's PLACE OF ORIGIN, 29);
        # "zagranica" (abroad, 17) / "inny" (other, 6) — KorBa's region
        # classes that name no place (they still facet, as claims);
        # "place of origin unknown" — gams-zrcalo's TEI origPlace absence;
        # 出版地不明 / 製作地不明 / 書写地不明 — the NDL record's publication /
        # production / copying place unknown (ndl-kotenseki, 855 docs).
        NO_PLACE = ["unknown", "unclear", "uncertain", "none", "not listed in teo",
                    "s.l", "s.l.", "?", "zagranica", "inny", "place of origin unknown",
                    "出版地不明", "製作地不明", "書写地不明", "unbekannt"].freeze
        # The early-print no-place conventions, by shape (the eebo raw-
        # imprint fallback, census 2026-10-21 — 22 docs that minted junk
        # names): sine loco / sine nomine / no place in every catalogue
        # spelling ("S.n", "N.p", "n.p", "S. l", the OCR'd "S.1");
        # "printed abroad", bracketed whole or in part ("Printed [abroad");
        # a printer-only imprint naming no town ("Printed by Iohn Legat");
        # a collation statement catalogued into the place field ("[2], 6
        # p."). Anchored whole-value shapes — "S. Román" and kin never match.
        # The DTA transcription template's unfilled imprint slot
        # "[Erscheinungsort]" (long-s "[Erſcheinungſort]" too — 3 held texts,
        # census 2026-10-22, all in a titlePage docImprint) is a placeholder,
        # never a town.
        NO_PLACE_SHAPES = [
          /\As\.?\s*[l1n]\.?\z/i, /\An\.?\s*p\.?\z/i,
          /\A(?:printed\s+)?\[?\s*abroad\s*\]?\z/i,
          /\Aprinted\s+by\s+(?!.*\b(?:at|in)\b)/i,
          /\A[\d\[\]\s,]+p\z/i,
          /\A\[?\s*er[sſ]cheinung[sſ]ort\s*\]?\z/i
        ].freeze

        # A value naming no place: a NO_PLACE sentinel or a NO_PLACE_SHAPES form.
        def no_place?(value)
          text = value.to_s.strip.downcase
          NO_PLACE.include?(text) || NO_PLACE_SHAPES.any? { |shape| shape.match?(text) }
        end
        module_function :no_place?

        # P59-0: sources whose reversed upstream bounds order-normalize at
        # projection (EDR's "later - earlier" ranges, BFM's swapped ISO
        # attrs — signs are upstream-explicit, so a swap is always safe).
        # Elephantine is deliberately absent: its repair (BCE-default
        # negation + a nested-TEI fallback) needs the origDate nodes and
        # lives in ElephantineTeiParser — a blind swap here would mint
        # "399-550 CE" out of an unsigned BCE pair.
        # corpus-corporum joined P96 (the health reversed-bounds anomaly: 23
        # rows where the composition-envelope ladder minted "later-earlier";
        # signs are upstream-explicit CE years, so the swap is safe).
        # fornsvenska/glaux/disco joined P104-1: signs are upstream-explicit
        # (all-CE compact dates, signed year strings, CE centuries), so the
        # defensive swap stays safe.
        # edcs joined with its first adapter: signs are upstream-explicit
        # (negative = BCE throughout the dump), so the swap of its 12
        # reversed pairs ("171 to 138") is safe.
        # The EpiDoc and papyrus lanes joined after the reversed-bounds census
        # of 2026-12-26 (29 documents): ashli's one unsigned BC pair ("0045" ..
        # "0014" for "45 BC … 15/14 BC") negates on the display's BC; the
        # betamasaheft, iospe, ircyr, irt and papygreek pairs are signed and
        # only misordered, so they swap. One residue is upstream's own typo:
        # ircyr C.199 states notAfter="-0299" for "First-third century CE" —
        # an explicit sign is never re-negated, so it swaps to -299..1.
        REORDER = %w[edr bfm itant croala corpus-corporum corpus-gysseling
                     corpus-oudnederlands fornsvenska glaux disco edcs
                     ashli betamasaheft-manuscripts iospe ircyr irt papygreek].freeze

        BATCH = 2_000

        # Shapes whose ruled table is keyed per source — called with the
        # slug beside the metadata (config/work_eras.yml,
        # config/archive_axes.yml).
        TABLE_SHAPES = %i[work_era archive_axes gregory_aland].freeze

        # P118-R4 S3 (the held-but-dark audit): per-id date LISTS a source
        # ships beside its texts (canonical/<slug>/<file>, "ID<TAB>date"
        # lines) — a builder-side JOIN on the metadata "idno" that dates
        # documents the header date left unbounded. A FALLBACK only: a
        # header-bounded document keeps its own envelope. eebo-tcp: the
        # TCP's per-phase lists (fetched by EeboTcpFetch since P109; ~10.3k
        # of the 60,325 docs carried only an unparseable imprint date such
        # as "1700?]" or "[between 1670-1696]").
        SIDECAR_DATES = {
          "eebo-tcp" => %w[eebo_phase1_IDs_and_dates.txt EEBO_Phase2_IDs_and_dates.txt].freeze
        }.freeze

        # The mining-law sweep, dates half: sources whose documents carry
        # an EDITION year beside the shape's own (finer) dating — slug =>
        # the metadata keys tried in order when the shape mints no bound.
        # A FALLBACK only, the SIDECAR_DATES stance: a document the shape
        # dates keeps its own row (one row per document); the fallback row
        # wears date_class "edition", never the composition class. pta:
        # the edition's dct:dateCopyrighted year ("edition_year"), else the
        # TEI sourceDesc print year ("source_date") — 21 of 113 works carry
        # no composition span (census 2026-11-04). formulae-open: the
        # printed edition's imprint year ("source_date") for the 181
        # charters whose dateline bounds nothing (an empty <date/> or an
        # open single bound; census 2026-11-08). cllg-sc: the Sources
        # chrétiennes volumes' print years ("edition_year", every volume
        # the edition spans) for the 361 of 368 works the catalog dates no
        # composition century for (census 2026-11-12). cllg-freed: the
        # biblStruct print year for the works the TLG canon dates "Varia" /
        # "Incertum" (487 of 6,626). dfhg: Müller's printed volume year for
        # the 22 historians no volume span dates (volume 5; volume 2's whole
        # histories; census 2026-12-13). cs-wikisource: the Textinfo
        # ZDROJ/VYDÁNO print year for every page no census row dates (all but
        # the hymn and Dalimil; 2027-01-01).
        EDITION_FALLBACK = {
          "cllg-freed" => %w[edition_year].freeze,
          "cllg-sc" => %w[edition_year].freeze,
          "cs-wikisource" => %w[source_date].freeze,
          "dfhg" => %w[edition_year].freeze,
          "formulae-open" => %w[source_date].freeze,
          "pta" => %w[edition_year source_date].freeze
        }.freeze

        # One side of a TCP list date: four characters, digits or "u"
        # (unknown digit — widened to 0 on the lower side, 9 on the upper),
        # an optional "?" (the list's own uncertainty mark; the bounds stay
        # the claim). "9999" and "uuuu" are the open-ended sentinels.
        TCP_SIDE = /\A(\d[\du]{3}|uuuu)\??\z/

        module_function

        # Returns {slug => rows} for every registered source.
        def build(catalog:, canonical_dir: nil)
          @reversed_refused = Hash.new(0)
          SLUGS.to_h { |slug| [slug, build_source(catalog, slug, canonical_dir: canonical_dir)] }
        end

        # {slug => documents} whose range the last #build refused as reversed
        # (not_before after not_after once every repair had run): the load
        # guard's count, carried on the TimelineBuilder Summary.
        def reversed_refused = (@reversed_refused || {}).to_h

        # The per-source seam (P47-r3): drop this source's rows, re-project
        # — SyncRunner calls it post-load so the lane never lags a sync.
        # +canonical_dir+ arms the SIDECAR_DATES join (absent = header
        # dates only, the pre-P118 projection).
        def refresh_source!(catalog:, slug:, canonical_dir: nil)
          return 0 unless SHAPES.key?(slug)

          catalog[:document_axes].where(axis_source: axis_sources(slug)).delete
          @reversed_refused = Hash.new(0)
          build_source(catalog, slug, canonical_dir: canonical_dir)
        end

        # Every axis_source value this lane writes for +slug+ — its own and
        # any ROLE_PLACES label.
        def axis_sources(slug)
          [slug, *ROLE_PLACES.fetch(slug, []).map { |role| role[:axis_source] }]
        end

        # {id => raw date} from the source's declared list files (absent
        # files or directory → empty: lane off, never an error).
        def sidecar_dates(slug, canonical_dir)
          files = SIDECAR_DATES[slug]
          return {} if files.nil? || canonical_dir.nil?

          files.each_with_object({}) do |name, dates|
            path = File.join(canonical_dir, slug, name)
            next unless File.file?(path)

            File.foreach(path, chomp: true) do |line|
              id, raw = line.delete("\r").split("\t", 2)
              dates[id.strip] = raw.strip unless id.nil? || raw.nil? || id.strip.empty?
            end
          end
        end

        # A TCP list date ("1625", "1670-1696?", "16uu", "1688-9999?") →
        # [not_before, not_after], or nil when it does not parse.
        def tcp_list_years(raw)
          sides = raw.to_s.strip.split("-", 2)
          return nil if sides.empty? || sides.any? { |side| !side.match?(TCP_SIDE) }

          low = sides.first.delete("?")
          high = (sides[1] || sides.first).delete("?")
          lower = low == "uuuu" ? nil : Integer(low.tr("u", "0"), 10)
          upper = %w[uuuu 9999].include?(high) ? nil : Integer(high.tr("u", "9"), 10)
          return nil if lower.nil? && upper.nil?
          # One descending range in the lists (A87970 "1704-1689", header
          # imprint "1689?]"): the TCP lists are all-CE unsigned years, so
          # the order-normalizing swap is always safe; the raw keeps the
          # upstream spelling.
          return [upper, lower] if lower && upper && lower > upper

          [lower, upper]
        end

        # Sources whose translation documents DO row (owner-ruled
        # 2026-11-03: a translation rows on the timeline when it is the
        # work's ONLY held document, the date staying upstream's own typed
        # claim about the object). Opt-in is per source, and only for
        # parse-time conventions that guarantee the condition — aio puts
        # the record's axis fields on exactly one document (the Greek when
        # AIO edits one, else the translation), so a row can never double
        # an inscription. Every other source keeps the default exclusion.
        # pgp-geniza follows the aio convention: the axis fields ride the
        # edition document, else the FIRST translation sibling only.
        TRANSLATION_ROWS = %w[aio pgp-geniza].freeze

        def build_source(catalog, slug, canonical_dir: nil)
          shape = SHAPES.fetch(slug)
          source_id = catalog[:sources].where(slug: slug).get(:id)
          return 0 if source_id.nil?

          listed = sidecar_dates(slug, canonical_dir)
          roles = ROLE_PLACES.fetch(slug, [])
          inserted = 0
          buffer = []
          docs = catalog[:documents].where(source_id: source_id, withdrawn: false)
          unless TRANSLATION_ROWS.include?(slug)
            docs = docs.exclude(Sequel.like(:metadata_json, '%"kind":"translation"%'))
          end
          docs
            .select(:id, :metadata_json)
            .order(:id)
            .paged_each do |doc|
              row = axis_row(doc, shape, reorder: REORDER.include?(slug),
                                         composition: COMPOSITION.include?(slug),
                                         place_key: PLACE_KEYS.fetch(slug, "place"),
                                         listed: listed, slug: slug)
              # The main row inserts first: on a dateless document the
              # lowest id is the primary row (`nabu show`'s tiebreak), so
              # the role row never displaces the main place there.
              buffer << row.merge(axis_source: slug) unless row.nil?
              buffer.concat(role_place_rows(doc, roles)) unless roles.empty?
              if buffer.size >= BATCH
                catalog[:document_axes].multi_insert(buffer)
                inserted += buffer.size
                buffer = []
              end
            end
          catalog[:document_axes].multi_insert(buffer) unless buffer.empty?
          inserted + buffer.size
        end

        # The ROLE_PLACES rows of one document: a place-only row per role
        # whose name or ref is present (a no-place sentinel mints nothing;
        # the ref rides verbatim when it is a URL, the sent-row stance).
        def role_place_rows(doc, roles)
          meta = JSON.parse(doc[:metadata_json].to_s)
          roles.filter_map do |role|
            name = meta[role[:name]]
            name = nil if name.nil? || name.to_s.strip.empty? || no_place?(name)
            ref = meta[role[:ref]].to_s.strip
            ref = nil unless ref.match?(%r{\Ahttps?://\S+\z})
            next if name.nil? && ref.nil?

            { document_id: doc[:id], not_before: nil, not_after: nil, date_raw: nil,
              place_name: name, place_ref: ref, place_lat: nil, place_lon: nil, precision: nil,
              date_class: nil, axis_source: role[:axis_source] }
          end
        rescue JSON::ParserError
          []
        end

        # One document's axis row, or nil when it carries neither a date
        # bound nor a place claim (name, ref or coordinates).
        def axis_row(doc, shape, reorder: false, composition: false, place_key: "place", listed: {}, slug: nil)
          meta = JSON.parse(doc[:metadata_json].to_s)
          not_before, not_after, raw, precision, own_class =
            TABLE_SHAPES.include?(shape) ? send(shape, meta, slug) : send(shape, meta)
          if not_before.nil? && not_after.nil? && (list_raw = listed[meta["idno"].to_s]) &&
             (years = tcp_list_years(list_raw))
            not_before, not_after = years
            raw = list_raw
          end
          if not_before.nil? && not_after.nil? && (fallback = edition_fallback(meta, slug))
            not_before, not_after, raw, precision, own_class = fallback
          end
          not_before, not_after = Timeline.normalize_interval(not_before, not_after, raw: raw) if reorder
          # The load guard: a range still reversed after the repairs never
          # reaches the axis — its bounds are refused (counted per source), the
          # display date and any place claim stand.
          if not_before && not_after && not_before > not_after
            @reversed_refused[slug] += 1 if @reversed_refused && slug
            not_before = not_after = nil
          end
          place, place_ref, lat, lon = if shape == :archive_axes
                                         archive_place(meta, slug)
                                       elsif (attributed = class_place(meta, slug))
                                         raw = [raw, attributed.last].compact.join(" · ")
                                         attributed.first(4)
                                       else
                                         place_claim(meta, key: place_key)
                                       end
          # A ref IS placement (P73-2): a doc carrying only a parseable
          # place ref rows too — the HGV place-only precedent extended.
          # P104-1 extends it once more: a coordinate pair alone places.
          return nil if not_before.nil? && not_after.nil? && place_ref.nil? && lat.nil? &&
                        (place.nil? || place.to_s.strip.empty?)

          dated = !(not_before.nil? && not_after.nil?)
          { document_id: doc[:id], not_before: not_before, not_after: not_after,
            date_raw: raw, place_name: place, place_ref: place_ref,
            place_lat: lat, place_lon: lon, precision: precision,
            date_class: own_class || (composition && dated ? "composition" : nil) }
        rescue JSON::ParserError
          nil
        end

        # "place" is a Hash ({"ancient" => …}, EDR/Elephantine; ogham's
        # townland/county/country ladder) or a bare string (croala — the
        # P44-i4 shape); the string IS the name. Returns
        # [name, ref, lat, lon].
        # P63-4: a hash carrying a bare "pleiades" id (itant — 497 docs
        # measured 2026-08-08, ALL joining the held index) lifts it into
        # place_ref, namespaced per Dp-b (a derivation mint, never a
        # verbatim upstream URL). Non-numeric values never mint.
        # P73-2: the "geonames" findspot ref (a verbatim URL —
        # 508 real GeoNames, 1 mislabeled Trismegistos URL, 13 doubled-URL
        # strays, measured 2026-08-10) lifts through the ONE ref reader:
        # whatever PlaceRefs honestly parses mints in its true namespace,
        # space-separated per the multi-claim convention; malformed
        # remainders mint nothing.
        # P104-1 (ogham): "logainm" gazetteer URLs ride verbatim (the EDH
        # URL precedent — no logainm namespace is minted); the WGS84 "geo"
        # pair lands in place_lat/place_lon (the rundata coordinates lane),
        # both-or-nothing; an "ancient"-less hash names itself from the
        # townland → county → country ladder, joined verbatim.
        # P104-1 (menota): a top-level "orig_place" string is the origin
        # claim and answers when no "place" key exists; repository/
        # settlement (the holding library — a PRESENT location) stay
        # metadata-only, the rundata origin-axis stance.
        def place_claim(meta, key: "place")
          # An ordered key list tries each in turn — the first key
          # carrying a value answers.
          key = key.find { |k| !meta[k].to_s.strip.empty? } || key.last if key.is_a?(Array)
          place = meta[key]
          return string_list_claim(place) if place.is_a?(Array) && place.all?(String)
          return toponym_claim(place) if place.is_a?(Array)

          if key != "place"
            # An overridden place key is a findspot vocabulary with explicit
            # unknown-class values -- those mint no place (never a name).
            # P109-4: imprint-catalog furniture (leading "[", trailing
            # ":"/","/"."/brackets — the ESTC transcription style eebo
            # carries) strips before the sentinel check and the mint.
            # The places sweep: the ReF header's "Schreibort" label is
            # catalog furniture too ("(Schreibort) Regensburg (?)").
            unless place.nil?
              place = place.to_s.gsub(PLACE_LABEL, " ").strip.sub(/\A[\[\s.:,;]+/, "")
                           .sub(/[\s:,.;\[\]]+\z/, "")
            end
            return [nil, nil, nil, nil] if place.nil? || !place.match?(/\p{L}/) || no_place?(place)

            place = "#{place}?" if CONJECTURE_KEYS.include?(key) && !place.end_with?("?")
            return [place, nil, nil, nil]
          end
          return [present_place(meta["orig_place"]), nil, nil, nil] if place.nil?
          # The default key's bare string answers through the same no-place
          # screen (dta's sourceDesc pubPlace "s. l." — 116 sine loco prints).
          return [nil, nil, nil, nil] if place.is_a?(String) && no_place?(place)
          return [place, string_place_ref(meta), nil, nil] unless place.is_a?(Hash)

          refs = []
          pleiades = place["pleiades"].to_s.strip
          refs << "pleiades:#{pleiades}" if pleiades.match?(/\A\d+\z/)
          refs += Nabu::PlaceRefs.ids(place["geonames"]).map { |ns, id| "#{ns}:#{id}" }
          # A generic "ref" field (papyri-ddbdp's DCLP findspot: verbatim
          # Trismegistos/Pleiades URLs) lifts through the same one reader.
          refs += Nabu::PlaceRefs.ids(place["ref"]).map { |ns, id| "#{ns}:#{id}" }
          refs += Array(place["logainm"]).map(&:to_s).reject(&:empty?)
          name = place["ancient"] ||
                 place.values_at("townland", "county", "country").compact.then do |ladder|
                   ladder.empty? ? nil : ladder.join(", ")
                 end
          [name, refs.empty? ? nil : refs.uniq.join(" "), *coordinates(place["geo"])]
        end

        # The orig_place fallback's value, nil for an unknown-class
        # sentinel (gams-zrcalo's "place of origin unknown").
        def present_place(value)
          value.nil? || NO_PLACE.include?(value.to_s.strip.downcase) ? nil : value
        end

        # A string place's sibling "place_ref" (croala's creation placeName
        # @ref — a Wikidata place URL) rides verbatim, the logainm precedent:
        # no wikidata namespace is minted. Only a URL self-identifies its
        # gazetteer; a bare number (2 croala files) or blank → nil.
        def string_place_ref(meta)
          ref = meta["place_ref"].to_s.strip
          ref.match?(%r{\Ahttps?://\S+\z}) ? ref : nil
        end

        # P118-R4 S5: a toponym list [{"name", "latitude", "longitude", …}]
        # (iedc). Every name joins the claim ("; ", the multi-place
        # convention); coordinates mint ONLY when exactly one toponym
        # carries a full pair — with two, which is THE document's point
        # is never guessed. Alternative readings stay metadata.
        def toponym_claim(list)
          topos = list.select { |topo| topo.is_a?(Hash) && !topo["name"].to_s.strip.empty? }
          return [nil, nil, nil, nil] if topos.empty?

          points = topos.filter_map do |topo|
            pair = coordinates("#{topo['latitude']}, #{topo['longitude']}")
            pair unless pair.include?(nil)
          end
          lat, lon = points.size == 1 ? points.first : [nil, nil]
          [topos.map { |topo| topo["name"].strip }.uniq.join("; "), nil, lat, lon]
        end

        # The places sweep: a bare string list (ndl-kotenseki's 出版地
        # list — co-publishers' cities). Catalog brackets anywhere in a
        # name are furniture ([京城], 〔江戸〕, 大[坂] — the cataloger's
        # supplied reading, the ESTC precedent); unknown markers and empty
        # brackets drop; the rest join "; " deduped, verbatim otherwise.
        LIST_FURNITURE = /[\[\]〔〕]/
        def string_list_claim(list)
          names = list.map { |name| name.gsub(LIST_FURNITURE, "").gsub(/\s+/, " ").strip }
                      .reject { |name| name.empty? || NO_PLACE.include?(name.downcase) }.uniq
          [names.empty? ? nil : names.join("; "), nil, nil, nil]
        end

        # A WGS84 "lat, lon" string → [lat, lon] floats, both-or-nothing
        # (a lone or malformed coordinate is not a point — never guessed).
        GEO_PAIR = /\A(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\z/
        def coordinates(geo)
          match = GEO_PAIR.match(geo.to_s.strip) or return [nil, nil]

          [Float(match[1]), Float(match[2])]
        end

        def period_label(meta)
          seleucid_era(meta["date"]) || king_reign(meta["date"]) || eponym_year(meta["date"]) || period_band(meta)
        end

        # P104-1 (attributed-era dating, its own labeled class): the cbeta header byline's dynasty seat
        # (metadata "dynasty", minted by CbetaTeiParser from the
        # teiHeader <author> — "後秦 佛陀耶舍共竺佛念譯") bands through the
        # ruled table's sinological rows. The claim is an ATTRIBUTED
        # TRANSLATION ERA, not a typed date, so the row wears precision
        # "era" — the distinct honestly-labeled class the ruling names —
        # and date_raw carries the whole byline verbatim. An unruled seat
        # (an Indian master's attribution, 失譯 "translator lost", 日本 —
        # a country, not an era claim) mints nothing.
        def dynasty_band(meta)
          band = Nabu::PeriodBands.default&.lookup(meta["dynasty"])
          return [nil, nil, nil, nil] if band.nil?

          [band[0], band[1], meta["author"] || meta["dynasty"], "era"]
        end

        # ociana: the record's script TRADITION (Safaitic, Hismaic,
        # Dadanitic, Taymanitic) bands through the ruled ANA rows of
        # period_bands.yml — the tradition's conventional span, an
        # attributed claim worn as precision "era" (the deposit dates no
        # inscription). A script without a ruled row (the Thamudic
        # pending file, the non-ANA scripts) mints no date.
        def script_band(meta)
          band = Nabu::PeriodBands.default&.lookup(meta["script"])
          return [nil, nil, nil] if band.nil?

          [band[0], band[1], "#{meta['script']} script tradition", "era"]
        end

        # dcs: the chapter's composition time slot (chapter-info.xml
        # dcsTimeSlot "1".."5") bands through the ruled "DCS time slot N"
        # rows — attributed composition-era dating, its own class. The
        # "None" slot (17 chapters) has no row and mints nothing.
        def time_slot_band(meta)
          slot = meta["dcs_time_slot"].to_s.strip
          band = Nabu::PeriodBands.default&.lookup("DCS time slot #{slot}") unless slot.empty?
          return [nil, nil, nil] if band.nil?

          [band[0], band[1], "DCS time slot #{slot}", "era", "composition"]
        end

        # The ruled per-work era table (config/work_eras.yml): the work
        # named by the table's key field bands to its attributed
        # composition era — class composition, precision era, the raw
        # naming the work and the era label. A work declared without an
        # era (contested) or absent from the table mints nothing.
        def work_era(meta, slug)
          table = Nabu::WorkEras.default
          work = table && meta[table.key_for(slug).to_s]
          era = work && table.lookup(slug, work)
          return [nil, nil, nil] if era.nil?

          [era.band[0], era.band[1], "#{work} — attributed composition era #{era.label}", "era", "composition"]
        end

        # The ruled archive table (config/archive_axes.yml): reign volume →
        # the held regnal table's whole-reign span, else the archive's own
        # stated span, else the source's corpus band.
        def archive_axes(meta, slug)
          dating = Nabu::ArchiveAxes.default&.dating(slug, meta["archive"], meta["designation"])
          return [nil, nil, nil] if dating.nil?

          [dating.band[0], dating.band[1], dating.raw, dating.precision]
        end

        # The Gregory–Aland reference table (config/gregory_aland_dates.yml):
        # a manuscript's GA number → the Date cell of Wikipedia's list of NT
        # manuscripts (after Aland's Kurzgefasste Liste) as an envelope. A
        # third party's attribution, never the source's own claim: class
        # "attributed", the list and its cell named in date_raw. The number
        # is the metadata's "ga" (igntp) or, where the document declares its
        # identifier system as Gregory-Aland, its "cntr_id" (cntr class 1);
        # a supplement by a later hand ("supplement_of") is not the
        # manuscript the list dates and mints nothing.
        GREGORY_ALAND_SYSTEM = "Gregory-Aland"
        ATTRIBUTED_CLASS = "attributed"

        def gregory_aland(meta, _slug)
          table = Nabu::GregoryAlandDates.default
          row = table.lookup(gregory_aland_number(meta)) if table && meta["supplement_of"].nil?
          bounds = row && Nabu::GregoryAlandDates.envelope(row.raw)
          return [nil, nil, nil] if bounds.nil?

          raw = "GA #{row.number}: #{row.raw} — #{row.page.credit}"
          [bounds[0], bounds[1], raw, bounds[2], ATTRIBUTED_CLASS]
        end

        def gregory_aland_number(meta)
          return meta["ga"] if meta.key?("ga")

          meta["cntr_id"] if meta["identifier_system"] == GREGORY_ALAND_SYSTEM
        end

        # The archive's findspot at archive grain, with the held refs.
        def archive_place(meta, slug)
          name, ref = Nabu::ArchiveAxes.default&.place(slug, meta["archive"])
          [name, ref, nil, nil]
        end

        # The CLASS_PLACES claim of one document: [name, ref, lat, lon,
        # basis] for a class the rule maps (Mecca, basis "Meccan sura" —
        # the raw names the class, the card prints the place beside it),
        # nil for a source without the rule or a document without a mapped
        # class.
        def class_place(meta, slug)
          rule = CLASS_PLACES[slug] or return nil
          klass = meta[rule[:key]].to_s.strip
          name, ref = rule[:places][klass]
          return nil if name.nil?

          [name, ref, nil, nil, "#{klass} #{rule[:label]}"]
        end

        # A bare integer year → a one-year envelope (okhc). Anything else
        # (absent, string, float) mints nothing — no bounds invented.
        def year_key(meta)
          year = meta["year"]
          return [nil, nil, nil] unless year.is_a?(Integer)

          [year, year, year.to_s]
        end

        # P108-8: orig_date {"when" => "0337", "type" => …} — the zero-
        # padded year is the envelope; a composition-typed row classes
        # itself (the 5th tuple element), translations stay class-less.
        def when_key(meta)
          date = meta["orig_date"]
          return [nil, nil, nil] unless date.is_a?(Hash)

          klass = date["type"] == "composition" ? "composition" : nil
          year = date["when"].to_s[/\A0*(\d{3,4})\z/, 1]
          return [Integer(year, 10), Integer(year, 10), date["text"] || date["when"], nil, klass] if year

          # The live census (2026-09-29): 608 of 632 docs date in century
          # PROSE only — the century grammar is the fallback lane.
          nb, na, raw = century_prose({ "period" => date["text"] })
          [nb, na, raw, nil, nb && klass]
        end

        # P108-8: obi-burmese "CS 586(580) = CE 1224(1218) …" — every CE
        # year in the string joins the envelope. The CE equivalences are
        # upstream's own, but their arithmetic is wrong on two live rows
        # (vol4 n°65 "CE 7380", vol6 n°28 "CE 2960" — a BE year mislabeled
        # CS), so a CE year beyond the corpus ceiling (the 1998 edition;
        # nothing it prints postdates it) never joins the envelope. When a
        # string's CE years are ALL implausible, its CS years convert here
        # instead (CE = CS + 638, same ceiling); CS-only strings still
        # mint nothing — the deliberate P108-8 scope.
        OBI_CE_CEILING = 2000

        def ce_year_text(meta)
          text = meta["date"].to_s
          years = era_years(text, "CE")
          return [nil, nil, nil] if years.empty?

          plausible = years.select { |y| y <= OBI_CE_CEILING }
          if plausible.empty?
            plausible = era_years(text, "CS").map { |y| y + 638 }
                                             .select { |y| y <= OBI_CE_CEILING }
          end
          return [nil, nil, nil] if plausible.empty?

          [plausible.min, plausible.max, text.strip]
        end

        # Every year in the contiguous span after an era label — the
        # censused grammar covers plain years, parenthetical alternates
        # "586(580)", dash ranges "1763-1776" (and chains "1341-1342-…"),
        # and the open-ended "1000+".
        def era_years(text, label)
          text.scan(/\b#{label}\s*([\d()+\-–]+)/)
              .flatten
              .flat_map { |span| span.scan(/\d{3,4}/) }
              .map { |y| Integer(y, 10) }
        end

        ORDINAL_WORDS = %w[zeroth first second third fourth fifth sixth seventh eighth
                           ninth tenth eleventh twelfth thirteenth fourteenth fifteenth
                           sixteenth seventeenth eighteenth nineteenth twentieth].freeze

        # P108-8: the censused ogham/soas century grammar — ordinal words
        # or digit ordinals, optional early/mid/late halves, ranges via
        # "to". Century N spans [100(N-1), 100N]; early = its first half,
        # late = its second, mid = the middle half. Every century mention
        # joins the envelope; an unparseable text mints no dates (raw
        # rides only when a place mints the row).
        def century_prose(meta)
          text = meta.dig("date", "text") || meta["period"]
          text = text.to_s
          mentions = century_mentions(text)
          return [nil, nil, nil] if mentions.empty?

          [mentions.map(&:first).min, mentions.map(&:last).max, text.strip]
        end

        # ogham: the stone's origDate carries typed bounds on about one in
        # five records (notBefore="0400" notAfter="0470"), kept verbatim by
        # the adapter beside the prose; they are the envelope. A bound that
        # is no year — "0" (there is no year 0, Nabu::Timeline) or none —
        # leaves the prose to date the stone.
        def ogham_date(meta)
          date = meta["date"]
          return century_prose(meta) unless date.is_a?(Hash)

          from = typed_year(date["notBefore"])
          to = typed_year(date["notAfter"])
          return century_prose(meta) unless from && to && from <= to

          [from, to, date["text"] || "#{date['notBefore']}–#{date['notAfter']}"]
        end

        def typed_year(raw)
          Nabu::Timeline.parse_year(raw)
        rescue Nabu::Timeline::InvalidYear
          nil
        end

        # "first/second half of the Nth century" folds into the
        # early/late vocabulary BEFORE scanning — otherwise "Second"
        # would read as the 2nd century (the syriac-corpus prose,
        # live-censused 2026-09-29).
        def fold_half_phrases(text)
          text.gsub(/first\s+half\s+of\s+(?:the\s+)?/i, "early ")
              .gsub(/second\s+half\s+of\s+(?:the\s+)?/i, "late ")
              .gsub(/middle\s+of\s+(?:the\s+)?/i, "mid ")
        end

        # An optional half word, then a digit or word ordinal; an ordinal
        # followed by "half" ("First half, or …", "Second half or late fifth
        # century") qualifies a century, it names none.
        CENTURY_MENTION = /(?:(early|mid|late)[- ])?(?:(\d{1,2})(?:st|nd|rd|th)\b|\b([A-Za-z]+)\b)(?!\s+half\b)/i

        def century_mentions(text)
          text = fold_half_phrases(text)
          found = []
          text.scan(CENTURY_MENTION) do |half, digit, word|
            n = digit ? Integer(digit, 10) : ORDINAL_WORDS.index(word.to_s.downcase)
            next if n.nil? || n.zero?

            base = [(n - 1) * 100, n * 100]
            found << case half&.downcase
                     when "early" then [base[0], base[0] + 50]
                     when "late" then [base[0] + 50, base[1]]
                     when "mid" then [base[0] + 25, base[1] - 25]
                     else base
                     end
          end
          found
        end

        def period_band(meta)
          band = Nabu::PeriodBands.default&.lookup(meta["period"])
          band ? [band[0], band[1], meta["period"]] : [nil, nil, nil]
        end

        # The exact Seleucid conversion (P81-1). SE 1 begins Nisanu
        # (spring) 311 BCE; a clean SE year Y therefore spans the two
        # Julian years (312−Y) and (311−Y) BCE, crossing into CE with no
        # year 0 (SE 311 = 1 BCE–1 CE). Year grain only — the Babylonian
        # lunar months drift against Julian years, so month/day refine
        # the RAW, never the bounds.
        def seleucid_era(date)
          return nil unless date.is_a?(Hash) && date["isSeleucidEra"] == true

          se = clean_component(date["year"])
          return nil if se.nil? || !se.positive?

          tail = %w[month day].filter_map do |part|
            value = clean_component(date[part])
            value && "#{part} #{value}"
          end
          [signed_from_bce(312 - se), signed_from_bce(311 - se), (["SE #{se}"] + tail).join(", ")]
        end

        # A regnal date object bands to the king's OWN reign span — the
        # "555–539" upstream string, unsigned BCE, descending. Anything
        # else (ascending, era-crossing, prose) is ambiguous and skips to
        # the period band.
        KING_REIGN = /\A(\d{1,4})\s*[–-]\s*(\d{1,4})\z/
        def king_reign(date)
          king = date.is_a?(Hash) ? date["king"] : nil
          return nil unless king.is_a?(Hash)

          king = ebl_king(king["orderGlobal"]) || king if king["date"].to_s.strip.empty?

          match = KING_REIGN.match(king["date"].to_s.strip) or return nil

          from = Integer(match[1], 10)
          to = Integer(match[2], 10)
          return nil unless from > to # descending = unambiguously BCE

          [-from, -to, "#{king['name']} (#{king['date']})".strip]
        end

        # eBL's own king list by order (Nabu::EblKings): the live API's king
        # object carries {"orderGlobal"} where the 2023 snapshot named the
        # king and his reign.
        def ebl_king(order) = EblKings.find(order)

        # An Assyrian eponym date object (the eBL API's "eponym": {"date":
        # "648", "name"}) dates the tablet to the eponym's year of the list,
        # BCE — a one-year envelope. A broken or uncertain eponym, or a
        # year that is not a plain number, falls through to the period band.
        EPONYM_YEAR = /\A\d{1,4}\z/
        def eponym_year(date)
          eponym = date.is_a?(Hash) ? date["eponym"] : nil
          return nil unless eponym.is_a?(Hash) && !eponym["isBroken"] && !eponym["isUncertain"]

          year = eponym["date"].to_s.strip
          return nil unless EPONYM_YEAR.match?(year) && Integer(year, 10).positive?

          bce = signed_from_bce(Integer(year, 10))
          [bce, bce, "eponym #{eponym['name']} (#{year})"]
        end

        # A date-object component's integer value, nil when broken,
        # uncertain or non-numeric — never a guessed digit.
        def clean_component(field)
          return nil unless field.is_a?(Hash)
          return nil if field["isBroken"] || field["isUncertain"]

          value = field["value"].to_s
          /\A\d+\z/.match?(value) ? Integer(value, 10) : nil
        end

        # Signed historical year from a BCE magnitude that may cross the
        # era: 93 → −93 (93 BCE), 0 → 1 (1 CE — there is no year 0).
        def signed_from_bce(bce)
          bce >= 1 ? -bce : 1 - bce
        end

        # A per-document "class" => "composition" (bu-ajami, P124-1: one
        # source dating some items by witness and others by authorship era)
        # classes its own row — the when_key precedent; "edition" likewise
        # (aozora: the 底本 print year where no first publication is
        # stated); "lifetime" too (an author's life span — ganjoor's poets,
        # adl, diccas, corpus-thomisticum, corpus-corporum's author bands —
        # never labelled composition, Query::DateBasis::LIFETIME); any other
        # value, or none, stays class-less.
        STRUCTURED_CLASSES = %w[composition edition lifetime].freeze

        # An adapter's "circa" => true (upstream's "Around 1362", "c. 1500",
        # "um …") keeps its bounds and wears the circa precision, the
        # approximation word the certainty gloss grades.
        def structured(meta)
          date = meta["date"]
          return [nil, nil, nil] unless date.is_a?(Hash)

          klass = STRUCTURED_CLASSES.include?(date["class"]) ? date["class"] : nil
          [date["not_before"], date["not_after"], date["raw"], (date["circa"] == true ? "circa" : nil), klass]
        end

        # iedc (P107-2): date_iso is "YYYY", "YYYY-MM" or "YYYY-MM-DD" —
        # the leading year is the one-year envelope; the prose date_text
        # rides as raw.
        def iso_prefix_key(meta)
          match = meta["date_iso"].to_s.match(/\A(\d{3,4})/)
          year = match && Integer(match[1], 10)
          [year, year, meta["date_text"]]
        end

        def iso_keys(meta)
          not_before = iso_year(meta["date_not_before"])
          not_after = iso_year(meta["date_not_after"])
          [not_before, not_after, meta["date"]]
        end

        def iso_year(value)
          match = value.to_s.match(/\A(-?\d{1,4})-\d{2}-\d{2}\z/)
          match && Integer(match[1], 10)
        end

        # Top-level integer bounds (corpus-gysseling / corpus-oudnederlands):
        # not_before/not_after ride the metadata root beside date_raw; a
        # string "place" (the Gysseling atlas resolution) rides place_name
        # exactly like croala's.
        def bounds_keys(meta)
          [meta["not_before"], meta["not_after"], meta["date_raw"]]
        end

        # fornsvenska (P104-1): upstream's own compact YYYYMMDD bounds —
        # "12800101"/"12901231" → 1280/1290, the display "date" string as
        # raw. Anything not eight digits mints nothing.
        COMPACT_DATE = /\A(\d{4})\d{4}\z/
        def compact_date_keys(meta)
          not_before = compact_year(meta["datefrom"])
          not_after = compact_year(meta["dateto"])
          return [nil, nil, nil] if not_before.nil? && not_after.nil?

          [not_before, not_after, meta["date"]]
        end

        def compact_year(value)
          match = COMPACT_DATE.match(value.to_s.strip)
          match && Integer(match[1], 10)
        end

        # diorisis (P104-1): the signed composition year string ("-245") —
        # a one-year envelope. Year 0 or non-numeric mints nothing.
        def signed_year_key(meta)
          year = signed_year(meta["creation_date"])
          year ? [year, year, meta["creation_date"].to_s.strip] : [nil, nil, nil]
        end

        # glaux (P104-1): signed composition bounds strings.
        def signed_bounds_keys(meta)
          not_before = signed_year(meta["start_date"])
          not_after = signed_year(meta["end_date"])
          return [nil, nil, nil] if not_before.nil? && not_after.nil?

          [not_before, not_after, [not_before, not_after].compact.join("–")]
        end

        def signed_year(value)
          match = /\A(-?\d{1,4})\z/.match(value.to_s.strip) or return nil

          year = Integer(match[1], 10)
          year.zero? ? nil : year # no year 0 — skipped honestly, never shifted
        end

        # disco (P104-1): the author's own birth/death CE centuries band
        # the composition envelope ("17"/"17" → 1601–1700 — honest bounds,
        # never a midpoint). The author "birthplace" is biography, not a
        # composition place — deliberately never projected.
        def author_century_band(meta)
          birth = century_int(meta["birth_century"])
          death = century_int(meta["death_century"])
          return [nil, nil, nil] if birth.nil? && death.nil?

          raw = ["b. #{meta['birth_century']}th c.", "d. #{meta['death_century']}th c."].join(", ")
          [birth && (((birth - 1) * 100) + 1), death && (death * 100), raw]
        end

        def century_int(value)
          match = /\A\d{1,2}\z/.match(value.to_s.strip)
          match && Integer(match[0], 10)
        end

        # P109-4 (the unmined-metadata drain, aggressive-mining law): the source EDITION's print year —
        # cme's source_date ("1988", "c.1976", "1904, 1905") and openmgh's
        # printed_date. Every plausible 4-digit year in the string joins
        # the envelope; the row carries date_class "edition" (the 5th
        # tuple element) so an edition date NEVER masquerades as the
        # text's composition or artifact dating on the timeline.
        def edition_year_text(meta) = edition_years(meta["source_date"])
        def printed_year_text(meta) = edition_years(meta["printed_date"])

        def edition_years(text)
          years = text.to_s.scan(/\b(1[4-9]\d\d|20\d\d)\b/).flatten.map { |y| Integer(y, 10) }
          return [nil, nil, nil] if years.empty?

          [years.min, years.max, text.to_s.strip, nil, "edition"]
        end

        # prakrit-texts: the source edition hash's print year (the Ollett
        # TEI sourceDesc, metadata source_edition.date), class edition.
        def source_edition_year(meta)
          edition = meta["source_edition"]
          edition.is_a?(Hash) ? edition_years(edition["date"]) : [nil, nil, nil]
        end

        # The EDITION_FALLBACK tuple for one document, or nil when the
        # source declares none or no key carries a year.
        def edition_fallback(meta, slug)
          Array(EDITION_FALLBACK[slug]).each do |key|
            tuple = edition_years(meta[key])
            return tuple unless tuple.first.nil?
          end
          nil
        end

        # otdo: the header's free-prose Date (every distinct live value
        # censused 2026-11-04 — 28 of 413 documents carry one). Every
        # 3–4-digit year joins the envelope ("780-800?", "composed 821-822,
        # erected 823", "suggested dates are 779 or 791"); a decade
        # ("820s") spans its ten years; a digit-ordinal century ("late
        # 9th-10th century", "9th c.") bands through the century grammar;
        # a lone "post N"/"ante N" is ONE open bound — never a guessed
        # other side. Hedges (ca., ?) ride the verbatim raw, never widen
        # the bounds; prose without a year ("undatable", "unknown", "?")
        # mints nothing. Class-less: OTDO dates the manuscript or
        # inscription itself.
        PROSE_YEAR = /(?<!\d)(\d{3,4})(s?)(?!\d)/
        PROSE_CENTURY = /(?:\b(early|mid|late)[- ])?(?<!\d)(\d{1,2})(?:st|nd|rd|th)\b/i
        PROSE_OPEN_BOUND = /\A(post|ante)\s+(\d{3,4})\z/i

        def date_text_prose(meta)
          text = meta["date_text"].to_s.strip
          if (open = PROSE_OPEN_BOUND.match(text))
            year = Integer(open[2], 10)
            return open[1].casecmp?("post") ? [year, nil, text] : [nil, year, text]
          end
          spans = prose_years(text) + prose_centuries(text)
          return [nil, nil, nil] if spans.empty?

          [spans.map(&:first).min, spans.map(&:last).max, text]
        end

        def prose_years(text)
          text.scan(PROSE_YEAR).map do |digits, decade|
            year = Integer(digits, 10)
            decade.empty? ? [year, year] : [year, year + 9]
          end
        end

        def prose_centuries(text)
          text.scan(PROSE_CENTURY).filter_map do |half, digits|
            n = Integer(digits, 10)
            next if n.zero?

            base = [(n - 1) * 100, n * 100]
            case half&.downcase
            when "early" then [base[0], base[0] + 50]
            when "late" then [base[0] + 50, base[1]]
            when "mid" then [base[0] + 25, base[1] - 25]
            else base
            end
          end
        end

        # ja-wikisource (P109-1): the adapter's era-category envelope —
        # {"not_before", "not_after", "raw" => "平安時代"} — rides as an
        # era attribution (precision "era", the cbeta dynasty precedent).
        # honkoku: the "ndl_catalog" record (Nabu::HonkokuNdlCatalog) — the
        # NDL item's own 出版日 envelope, the raw labeled with the record it
        # came from so no reader takes it for honkoku's claim. The material
        # IS the NDL item transcribed, so the row keeps the artifact class.
        # Without a record, the material label's own nengō date (the
        # adapter's parse-time "date", owner-ruled 2026-10-20) answers.
        def ndl_catalog_date(meta)
          record = meta["ndl_catalog"]
          date = record.is_a?(Hash) ? record["date"] : nil
          return structured(meta) unless date.is_a?(Hash)

          [date["not_before"], date["not_after"], "NDL catalog record (pid #{record['pid']}): #{date['raw']}"]
        end

        # ja-wikisource: the header's integer "year" — a one-year envelope,
        # its own labeled class "composition" (the work's year as the wiki
        # states it) — outranks the coarser era-category band. An era-typed
        # year= (寛政2, converted at parse) keeps its spelling as the raw.
        def header_year_or_era_band(meta)
          year = meta["year"]
          return [year, year, meta["year_raw"] || year.to_s, nil, "composition"] if year.is_a?(Integer)

          era_band_key(meta)
        end

        def era_band_key(meta)
          band = meta["era_band"]
          return [nil, nil, nil] unless band.is_a?(Hash) && band["not_before"] && band["not_after"]

          [band["not_before"], band["not_after"], band["raw"], "era"]
        end

        # No date lane at all: registration serves the source's place
        # alone (the :place_only shape above).
        def place_only(_meta)
          [nil, nil, nil]
        end

        def year_range(meta)
          date = meta["date"]
          return [nil, nil, nil] unless date.is_a?(String)

          case date.strip
          when /\A(\d{3,4})\s*[-–]\s*(\d{3,4})\z/
            [Integer(::Regexp.last_match(1), 10), Integer(::Regexp.last_match(2), 10), date]
          when /\A(\d{3,4})\z/
            year = Integer(::Regexp.last_match(1), 10)
            [year, year, date]
          else
            # ca./floruit/prose datings: skipped honestly, never guessed.
            [nil, nil, nil]
          end
        end
      end
    end
  end
end
