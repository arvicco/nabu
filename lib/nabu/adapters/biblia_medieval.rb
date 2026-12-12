# frozen_string_literal: true

require "digest"

module Nabu
  module Adapters
    # biblia-medieval — the Biblia Medieval corpus (Enrique-Arias & Pueyo
    # Mena, 2008-): paleographic transcriptions of the medieval Castilian
    # Bible translations, verse by verse, so that every version lines up
    # with every other on one book.chapter.verse grid.
    #
    # == The asset, and what it is
    #
    # bibliamedieval.es/recursos/textos links fourteen downloads, one per
    # corpus unit ("códice"): GET corpus.bibliamedieval.es/
    # download_codice.php?codice=x1 … x14 (no form, no login; the server
    # names each file x<N>_<dd_mm_yy>.txt — the date is the day of the
    # download, so the adapter keeps its own stable name x<N>/x<N>.txt).
    # Census 2026-12-13: 37.4 MB in all, 215,704 lines, UTF-8 with CRLF.
    # Each line is one verse record, caret-delimited:
    #
    #   unit ^ siglum ^ book ^ chapter ^ verse ^ folio ^ text
    #   x2^000E6^19^2^1^164ra^{#r % II} Ca presto dios una ballena g<ra>nd | …
    #
    # The UNIT is the download (x2 = "Escorial I.i.6 / Escorial I.i.8");
    # the SIGLUM names the actual manuscript inside it (000E6, 000E8,
    # 00YI6 …). Book numbers are the corpus's own (its query form's
    # select list: 1 Génesis … 39 Crónicas 2 in the Hebrew canon's order,
    # 40–49 and 77 the deuterocanon, 50–76 the New Testament). The folio
    # is where the verse starts ("zzz" = not recorded); folio changes
    # inside a verse ride the text as "[fol. 321v-a]".
    #
    # One verse grid for every version. The corpus numbers ALL versions —
    # those translated from the Vulgate (E6, E8, the General Estoria)
    # included — on the Hebrew/Masoretic grid of its Hebrew Bible: Joel
    # has 4 chapters and Malachi 3 in every codex, and Psalm 23:1 is the
    # shepherd psalm in E3, E8, E5, Évora, Arragel, BNM 10288 and the
    # General Estoria alike (censused over the full download 2026-12-13).
    # The deuterocanonical additions keep the Vulgate's chapter numbers
    # (Supl. Ester 10–16; Supl. Daniel 3, 13, 14; Carta de Jeremías 1).
    #
    # Transcription: the PALEOGRAPHIC layer, verbatim (the project's
    # "Criterios de transcripción paleográfica", 2009, corpus.bibliamedieval.es/
    # criterios.pdf): original spelling, capitals and word division;
    # "|" line break (unspaced when it cuts a word: "mue|uen");
    # <…> abbreviation expansions (the PDF's italics); [x] interlinear
    # or marginal additions; (x) struck text; [* * *] / [...] / |...|
    # illegible or omitted stretches; % the paragraph mark; {#r …} rubrics,
    # {#i …} the Alba Bible's illumination captions, {#n …} the editors'
    # notes; "#11#34#" marks where a following verse begins inside the
    # record (11 records, all kept whole in their first verse). The
    # project's NORMALIZED layer is served only through its web concordance,
    # not as a download — not held.
    #
    # == Grain and identity (FROZEN minting)
    #
    # Document = one manuscript (siglum) × one biblical book:
    # urn:nabu:biblia-medieval:<siglum>:<book>, the siglum with upstream's
    # zero padding stripped and downcased (000E6 → e6, 0GE2K → ge2k,
    # 10288 → 10288, RAH87 → rah87), the book the house code (the USFM
    # id the vulgate/oshb lane uses, downcased: gen, 1sa, jon, 1es, mat;
    # the additions-only books take the OSIS ids AddEsth/AddDan, USFM
    # having no additions-only id). A manuscript is the citable witness —
    # one unit can hold several (x2: E6, E8 and Escorial I.Y.6's Leviticus
    # 1–6) with dates two centuries apart, so the unit never is the
    # document. Passage = one verse record: <doc-urn>:<chapter>.<verse>,
    # in upstream order — the house verse shape the alignment hub's
    # cts-verse extractor reads. Verse 0 is upstream's own (book and
    # chapter headings). A repeated verse takes the house :b2 suffix
    # (one in the full set: E8's 3 Esdras 9:43, copied twice verbatim).
    #
    # Line rules (every line is accounted for; the full-set census is in
    # config/sources/biblia-medieval.yml):
    #   - blank lines (CRLF artifacts between records) are skipped;
    #   - a line without carets continues the record above it (a newline
    #     inside the text — one in E19's 1 Samuel 5:6) and is joined to
    #     it with a space;
    #   - a record with an empty siglum takes the unit's siglum when the
    #     unit names exactly one (the Alba Bible's "aquj comjença el libro
    #     de samuel" heading, 1 Samuel 1:0); otherwise it is unassignable;
    #   - a record whose text is empty (whitespace only) is unassignable —
    #     a passage is never empty;
    #   - a siglum or book number outside SIGLA/BOOKS is never minted:
    #     discovery_skips censuses it unrecognized, by name;
    #   - U+FEFF (four byte-order marks pasted at text starts) is dropped;
    #     whitespace runs collapse to one space — no-break spaces included
    #     (the Alba file sets its "|" between them, on 19,984 lines). Nothing else
    #     in the text is touched.
    #
    # == The search form (conventions §9; the hsms mold)
    #
    # text_normalized is minted from .search_source — a pure function of the
    # stored text: struck (…) text and editors' {#n …} notes drop,
    # expansions resolve, additions keep their letters, lacuna marks and
    # folio milestones drop, rubric/caption braces and the "#c#v#" markers
    # drop while their words stay, the virgule "/" (a punctuation mark,
    # "el/:") drops, an unspaced "|" rejoins the word it cuts, every other
    # "|" and "%" becomes a space. So "a<n>nos"
    # searches as "annos" and "ma|to" as "mato".
    #
    # == Axes
    #
    # Lect: osp, the bare anchor (the registry has no Old Spanish stages;
    # identity is the claim). Dates: each manuscript's COPYING date as the
    # project's manuscript index states it ("hacia 1250" → ±10 years,
    # "primera mitad del siglo XV" → 1401–1450, "1425-1450" as stated) —
    # typed artifact dates, no class (the comma precedent); a witness the
    # index does not date carries none. "translated_from" = Hebrew or
    # Latin where the index states it, per book where a codex mixes the
    # two (E4's Wisdom, Sirach, Psalms, Tobit, Judith and Maccabees are
    # from the Latin). The holding library and shelfmark ride metadata;
    # they are holding facts, never composition places → unplaced.
    #
    # == License
    #
    # bibliamedieval.es/consulta-corpus/corpus-condiciones (read
    # 2026-12-13): "El corpus Biblia Medieval es un recurso electrónico de
    # acceso libre y gratuito en la red" — users cite it ("Andrés
    # ENRIQUE-ARIAS y F. Javier PUEYO MENA (2008-). Biblia Medieval"),
    # report findings, publications and transcription errors. No
    # commercial or derivative restriction → attribution.
    #
    # == Reconciliation
    #
    # Upstream advertises 14 downloadable texts; all 14 are fetched and
    # parsed. The document count is ours (manuscript × book); see the
    # EXPECT comment in config/sources/biblia-medieval.yml for the full-set
    # dry parse (documents, verses, unassignable lines).
    class BibliaMedieval < Nabu::Adapter
      DOWNLOAD_URL = "https://corpus.bibliamedieval.es/download_codice.php?codice=%s"
      URN_PREFIX = "urn:nabu:biblia-medieval:"
      LANGUAGE = "osp"
      UNKNOWN_FOLIO = "zzz"
      RECORD = /\Ax\d+\^/
      TRANSCRIPTION = "paleographic (Biblia Medieval transcription criteria, 2009)"
      VERSIFICATION = "the corpus's common verse grid: Hebrew/Masoretic chapter and verse numbers " \
                      "for every version; the deuterocanonical additions in Vulgate chapter numbers"

      # The fourteen downloads (the textos page's own labels, its order).
      UNITS = {
        "x1" => "Fazienda de ultramar", "x2" => "Escorial I.i.6 / Escorial I.i.8",
        "x3" => "General Estoria (partes bíblicas)", "x4" => "Escorial I.i.3", "x5" => "Biblia de Ajuda",
        "x6" => "Escorial I.ii.19", "x7" => "Escorial I.i.7 / Escorial I.i.5", "x8" => "Biblia de Évora",
        "x14" => "Biblia de Oxford", "x9" => "Escorial I.i.4",
        "x10" => "Biblia de la Biblioteca Nacional 10288", "x11" => "Biblia de la Real Academia de la Historia 87",
        "x12" => "Biblia de Arragel", "x13" => "Fragmentos bíblicos sueltos del S. XV"
      }.freeze

      # The corpus book number → [house code, the corpus's own book name].
      BOOKS = {
        1 => %w[GEN Génesis], 2 => %w[EXO Éxodo], 3 => %w[LEV Levítico], 4 => %w[NUM Números],
        5 => %w[DEU Deuteronomio], 6 => %w[JOS Josué], 7 => %w[JDG Jueces], 8 => ["1SA", "Samuel 1"],
        9 => ["2SA", "Samuel 2"], 10 => ["1KI", "Reyes 1"], 11 => ["2KI", "Reyes 2"], 12 => %w[ISA Isaías],
        13 => %w[JER Jeremías], 14 => %w[EZK Ezequiel], 15 => %w[HOS Oseas], 16 => %w[JOL Joel],
        17 => %w[AMO Amos], 18 => %w[OBA Abdías], 19 => %w[JON Jonás], 20 => %w[MIC Miqueas],
        21 => %w[NAM Nahum], 22 => %w[HAB Habacuc], 23 => %w[ZEP Sofonías], 24 => %w[HAG Ageo],
        25 => %w[ZEC Zacarías], 26 => %w[MAL Malaquías], 27 => %w[PSA Salmos], 28 => %w[JOB Job],
        29 => %w[PRO Proverbios], 30 => %w[RUT Rut], 31 => %w[SNG Cantar], 32 => %w[ECC Eclesiastés],
        33 => %w[LAM Lamentaciones], 34 => %w[EST Ester], 35 => %w[DAN Daniel], 36 => %w[EZR Esdras],
        37 => %w[NEH Nehemías], 38 => ["1CH", "Crónicas 1"], 39 => ["2CH", "Crónicas 2"], 40 => %w[TOB Tobit],
        41 => %w[JDT Judit], 42 => ["AddEsth", "Supl. Ester"], 43 => %w[WIS Sabiduría],
        44 => %w[SIR Eclesiástico], 45 => %w[BAR Baruc], 46 => ["LJE", "Carta de Jeremías"],
        47 => ["AddDan", "Supl. Daniel"], 48 => ["1MA", "Macabeos 1"], 49 => ["2MA", "Macabeos 2"],
        77 => ["1ES", "Esdras 3"],
        50 => %w[MAT Mateo], 51 => %w[MRK Marcos], 52 => %w[LUK Lucas], 53 => %w[JHN Juan],
        54 => ["ACT", "Hechos Apost."], 55 => %w[ROM Romanos], 56 => ["1CO", "Corintios 1"],
        57 => ["2CO", "Corintios 2"], 58 => %w[GAL Gálatas], 59 => %w[EPH Efesios], 60 => %w[PHP Filipenses],
        61 => %w[COL Colosenses], 62 => ["1TH", "Tesalonic. 1"], 63 => ["2TH", "Tesalonic. 2"],
        64 => ["1TI", "Timoteo 1"], 65 => ["2TI", "Timoteo 2"], 66 => %w[TIT Tito], 67 => %w[PHM Filemón],
        68 => %w[HEB Hebreos], 69 => %w[JAS Santiago], 70 => ["1PE", "Pedro 1"], 71 => ["2PE", "Pedro 2"],
        72 => ["1JN", "Juan 1"], 73 => ["2JN", "Juan 2"], 74 => ["3JN", "Juan 3"], 75 => %w[JUD Judas],
        76 => %w[REV Apocalipsis]
      }.freeze
      NT = (50..76)
      LATIN_BOOKS = %w[WIS SIR PSA TOB JDT 1MA 2MA].freeze

      # Copying date as the project's manuscript index states it
      # (bibliamedieval.es/indice-manuscritos/<page>, read 2026-12-13).
      def self.dated(not_before, not_after, raw)
        { "not_before" => not_before, "not_after" => not_after, "raw" => raw }
      end

      # Upstream siglum → the manuscript's facts. name: the witness;
      # shelfmark: holding library + signature as the index gives it;
      # date: the copy's date (nil when the index states none);
      # from: "Hebrew"/"Latin" where the index states the translation's
      # source (a Hash per book code where the codex mixes), nil otherwise.
      SIGLA = {
        "00FAZ" => { name: "Fazienda de ultramar", shelfmark: "Salamanca, Biblioteca Universitaria, ms. 1997",
                     date: dated(1220, 1240, "parece haber sido copiado ca. 1230"), from: "Hebrew" },
        "00SAL" => { name: "Salmos (fragmento, s. XIII)", shelfmark: "fragment published by Pedro Cátedra (2005)",
                     date: dated(1200, 1235, "de principios del siglo XIII"), from: "Latin" },
        "00XIII" => { name: "Misc. XIII (unidentified verses)", shelfmark: nil, date: nil, from: nil },
        "000E6" => { name: "Escorial I.i.6 (E6)", shelfmark: "El Escorial, Real Biblioteca, I.i.6",
                     date: dated(1240, 1260, "copiado en fecha cercana a su composición hacia 1250"), from: "Latin" },
        "000E8" => { name: "Escorial I.i.8 (E8)", shelfmark: "El Escorial, Real Biblioteca, I.i.8",
                     date: dated(1390, 1410, "la copia conservada ... se realizó hacia el año 1400"), from: "Latin" },
        "00YI6" => { name: "Escorial I.Y.6 (Levítico 1-6, E8's version)",
                     shelfmark: "El Escorial, Real Biblioteca, I.Y.6", date: nil, from: "Latin" },
        "0E8E6" => { name: "E8/E6 (verses tagged to both codices)", shelfmark: nil, date: nil, from: "Latin" },
        "000GE" => { name: "General Estoria (codex not tagged)", shelfmark: nil, date: nil, from: "Latin" },
        "00GE1" => { name: "General Estoria I (ms. A)", shelfmark: "Madrid, Biblioteca Nacional, ms. 816",
                     date: dated(1260, 1280, "compuesta hacia 1270 ... original de la cámara regia"), from: "Latin" },
        "0GE2K" => { name: "General Estoria II (ms. K)", shelfmark: "Madrid, Biblioteca Nacional, ms. 10.237",
                     date: dated(1301, 1400, "s. XIV"), from: "Latin" },
        "0GE2N" => { name: "General Estoria II (ms. N)", shelfmark: "El Escorial, Real Biblioteca, O-I-11",
                     date: nil, from: "Latin" },
        "0GE2R" => { name: "General Estoria II (ms. R)", shelfmark: "Évora, Biblioteca Pública, ms. CXXV/2-3",
                     date: dated(1290, 1310, "una copia realizada hacia el año 1300"), from: "Latin" },
        "0GE3R" => { name: "General Estoria III (ms. R)", shelfmark: "Évora, Biblioteca Pública, ms. CXXV/2-3",
                     date: dated(1290, 1310, "una copia realizada hacia el año 1300"), from: "Latin" },
        "00YI8" => { name: "General Estoria III (Escorial Y.I.8)", shelfmark: "El Escorial, Real Biblioteca, Y.I.8",
                     date: nil, from: "Latin" },
        "00GE4" => { name: "General Estoria IV (ms. U)",
                     shelfmark: "Biblioteca Apostólica Vaticana, Urb. Lat. 539",
                     date: dated(1280, 1280, "un códice original de la cámara regia fechado en 1280"), from: "Latin" },
        "00GE5" => { name: "General Estoria V (Escorial I.I.2)", shelfmark: "El Escorial, Real Biblioteca, I.I.2",
                     date: nil, from: "Latin" },
        "000E3" => { name: "Escorial I.i.3 (E3)", shelfmark: "El Escorial, Real Biblioteca, I.i.3",
                     date: dated(1425, 1450, "la copia conservada puede localizarse entre los años 1425-1450"),
                     from: Hash.new("Hebrew").merge("1MA" => "Latin", "2MA" => "Latin") },
        "00AJU" => { name: "Biblia de Ajuda", shelfmark: "Lisboa, Biblioteca da Ajuda, ms. 52-XIII-1",
                     date: dated(1420, 1430, "copiada hacia 1420-1430"), from: "Hebrew" },
        "00E19" => { name: "Escorial J.ii.19 (E19)", shelfmark: "El Escorial, Real Biblioteca, J.ii.19",
                     date: dated(1410, 1430, "la copia conservada se fecha c. 1420"), from: "Hebrew" },
        "000E7" => { name: "Escorial I.i.7 (E7)", shelfmark: "El Escorial, Real Biblioteca, I.i.7",
                     date: dated(1400, 1430, "la fecha de la copia conservada puede fijarse entre 1400 y 1430"),
                     from: "Hebrew" },
        "000E5" => { name: "Escorial I.i.5 (E5)", shelfmark: "El Escorial, Real Biblioteca, I.i.5",
                     date: dated(1420, 1445, "puede establecerse la de copia en torno a 1420-1445"), from: "Hebrew" },
        "0E7E5" => { name: "E7/E5 (verses tagged to both codices)", shelfmark: nil, date: nil, from: "Hebrew" },
        "000EV" => { name: "Biblia de Évora (Ev)", shelfmark: "Évora, Biblioteca Pública, ms. CXXIV/1-2",
                     date: dated(1429, 1429, "la copia que incluye el códice data de 1429"), from: "Hebrew" },
        "OXFOR" => { name: "Biblia de Oxford", shelfmark: "Oxford, Bodleian Library, Canon. Ital. 177",
                     date: dated(1401, 1450, "la primera mitad del siglo XV"), from: "Hebrew" },
        "000E4" => { name: "Escorial I.i.4 (E4)", shelfmark: "El Escorial, Real Biblioteca, I.i.4",
                     date: dated(1400, 1430, "la copia ... puede localizarse entre los años 1400 y 1430"),
                     from: Hash.new("Hebrew").merge(LATIN_BOOKS.to_h { [_1, "Latin"] }) },
        "E4BIS" => { name: "Escorial I.i.4 (E4), Crónicas 2 35:3-20 copied twice",
                     shelfmark: "El Escorial, Real Biblioteca, I.i.4",
                     date: dated(1400, 1430, "the E4 copy: entre los años 1400 y 1430"), from: "Hebrew" },
        "10288" => { name: "Biblia de la Biblioteca Nacional 10288 (BNM)",
                     shelfmark: "Madrid, Biblioteca Nacional, ms. 10288",
                     date: dated(1401, 1450, "la copia que conservamos, que data de la primera mitad del siglo XV"),
                     from: Hash.new("Hebrew").merge("WIS" => "Latin", "SIR" => "Latin") },
        "00LUC" => { name: "Martín de Lucena, Evangelios y epístolas paulinas (BNM 9556)",
                     shelfmark: "Madrid, Biblioteca Nacional, ms. 9556", date: nil, from: "Latin" },
        "000XV" => { name: "Fragmentos del s. XV (unidentified verses)", shelfmark: nil,
                     date: dated(1401, 1500, "the corpus's Misc. XV group: fragmentos ... procedentes de códices " \
                                             "del siglo XV"), from: nil },
        "RAH87" => { name: "Biblia de la Real Academia de la Historia 87 (RAH)",
                     shelfmark: "Madrid, Real Academia de la Historia, ms. 87",
                     date: dated(1450, 1475, "la copia datada entre los años 1450-1475"),
                     from: Hash.new("Hebrew").merge("1MA" => "Latin", "2MA" => "Latin") },
        "00ALB" => { name: "Biblia de Arragel (Biblia de Alba)", shelfmark: "Madrid, Palacio de Liria, Casa de Alba",
                     date: dated(1422, 1430, "el manuscrito original de Mosé Arragel está fechado entre 1422 y 1430"),
                     # the index adds that a Latin-based psalter is ALSO included — which
                     # psalter the corpus's Psalms are is not stated, so PSA stays unstated
                     from: Hash.new("Hebrew").merge("PSA" => nil) },
        "BIENA" => { name: "Bienandanzas y fortunas (Lope García de Salazar)",
                     shelfmark: "Madrid, Real Academia de la Historia, ms. 9-10-2/2100",
                     date: dated(1492, 1492, "copiado por Cristóbal de Mieres en 1492"), from: "Hebrew" },
        "NUEVO" => { name: "Fragmento de Números (Évora)",
                     shelfmark: "Évora, Arquivo Distrital, Fundo Notarial, leg. 836",
                     date: dated(1401, 1500, "the corpus's Misc. XV group (siglo XV)"), from: "Hebrew" },
        "COIMB" => { name: "Pugio fidei, Reyes fragments (Coimbra)",
                     shelfmark: "Coimbra, Biblioteca Geral da Universidade, ms. 720",
                     date: dated(1390, 1410, "copiado hacia 1400"), from: nil },
        "00ALO" => { name: "Alonso de Cartagena, Salmo 43", shelfmark: "El Escorial, Real Biblioteca, a-IV-7",
                     date: dated(1401, 1500, "the corpus's Misc. XV group (siglo XV)"), from: "Latin" },
        "00COR" => { name: "Fragmento de los Salmos (Córdoba)", shelfmark: "Córdoba, Archivo de la Catedral, ms. 167",
                     date: dated(1401, 1500, "the corpus's Misc. XV group (siglo XV)"), from: "Hebrew" },
        "0FITA" => { name: "Ritual hispano-hebreo (Fita 1900), Salmos 114-118", shelfmark: nil,
                     date: dated(1401, 1500, "the corpus's Misc. XV group: un ritual hispano-hebreo del XV"),
                     from: nil },
        "00JOB" => { name: "Pero López de Ayala, Libro de Job", shelfmark: "Madrid, Biblioteca Nacional, ms. 10138",
                     date: dated(1401, 1500, "the corpus's Misc. XV group (siglo XV); the translation was " \
                                             "composed entre 1398 y 1407"), from: "Latin" },
        "00EST" => { name: "Libro de Ester (Salamanca)", shelfmark: "Salamanca, Biblioteca Universitaria, ms. 2015",
                     date: dated(1440, 1460, "un códice copiado hacia mediados del siglo XV"), from: "Hebrew" }
      }.freeze

      # A siglum a unit reuses for a DIFFERENT text from the one another
      # unit files under it: [unit, siglum] → its own slug and name (the
      # facts otherwise stay the siglum's). x13 files BNM 10288's two short
      # Lamentations passages copied after Jeremías (ff. 49v-50r, 1:1-4 and
      # 5:18-22) — "independiente de la versión completa de las
      # Lamentaciones" that x10 files under the same siglum.
      UNIT_SIGLA = {
        %w[x13 10288] => { slug: "10288-frag",
                           name: "Biblia de la Biblioteca Nacional 10288 (BNM), fragments after Jeremías" }
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "biblia-medieval",
        name: "Biblia Medieval — paleographic transcriptions of the medieval Castilian Bibles, verse-aligned",
        license: "Free use with citation — bibliamedieval.es/consulta-corpus/corpus-condiciones: \"El corpus " \
                 "Biblia Medieval es un recurso electrónico de acceso libre y gratuito en la red\"; users cite " \
                 "\"Andrés ENRIQUE-ARIAS y F. Javier PUEYO MENA (2008-). Biblia Medieval\", report relevant " \
                 "findings, publications and transcription errors. No commercial or derivative restriction.",
        license_class: "attribution",
        upstream_url: "https://bibliamedieval.es/recursos/textos",
        parser_family: "biblia-medieval-caret",
        credit: "Andrés Enrique-Arias & F. Javier Pueyo Mena (2008-), Biblia Medieval, www.bibliamedieval.es"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        UNITS.keys.map do |unit|
          Nabu::Adapter::HttpProbeTarget.new(label: "#{unit}.txt", zip_url: format(DOWNLOAD_URL, unit),
                                             metadata_url: nil, state_subdir: unit,
                                             state_file: Nabu::FileFetch::STATE_FILE)
        end
      end

      # The search-form source (conventions §9): pure over the stored text.
      # Order matters: struck text and notes first (they may contain
      # expansions), then expansions, then brackets, then the line marks.
      def self.search_source(text)
        source = text.gsub(/\([^()\n]*\)/, " ").gsub(/\{#n[^}]*\}/, " ")
        loop do
          resolved = source.gsub(/<([^<>\n]*)>/, '\1')
          break if resolved == source

          source = resolved
        end
        source = source.gsub(/\[fol\.[^\]]*\]/, " ").gsub("|...|", " ")
                       .gsub(/\[([^\]\n]*)\]/) { Regexp.last_match(1).tr("*.", "").strip.then { _1.empty? ? " " : _1 } }
                       .gsub(/#\d+#\d+#/, " ").gsub(/\{\s*(?:#\s*[ri]?|r#)?/, " ").delete("}<>*=/")
                       .gsub(/(?<=[^[:space:]])\|+(?=[^[:space:]])/, "").tr("|%¶", "   ")
                       .gsub(/[[:space:]]+/, " ").strip
        source.empty? ? text : source
      end

      def self.siglum_slug(siglum) = siglum.sub(/\A0+/, "").downcase

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        plan(workdir).first.each(&block)
      end

      # Nothing is skipped by rule at DOCUMENT grain (upstream serves one
      # grain, the unit download, and every group mints); the line-grain
      # skips ride the notes. Unrecognized = a group with a siglum or book
      # outside the tables, or one whose urn another unit already minted.
      def discovery_skips(workdir)
        _refs, unrecognized, notes = plan(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: 0, unrecognized: unrecognized, notes: notes)
      end

      def parse(document_ref)
        census = census_for(document_ref.path)
        siglum = document_ref.metadata.fetch("siglum")
        book_nr = document_ref.metadata.fetch("book_nr")
        records = census.groups[[siglum, book_nr]] or
          raise Nabu::ParseError,
                "#{document_ref.path}: #{document_ref.id} not found (siglum #{siglum}, book #{book_nr})"

        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: title_for(census.unit, siglum, book_nr),
                                      metadata: metadata_for(census.unit, siglum, book_nr, records))
        seen = Hash.new(0)
        records.each do |record|
          cite = "#{record.chapter}.#{record.verse}"
          seen[cite] += 1
          suffix = seen[cite] > 1 ? ":b#{seen[cite]}" : ""
          annotations = record.folio == UNKNOWN_FOLIO || record.folio.empty? ? {} : { "folio" => record.folio }
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{cite}#{suffix}", language: LANGUAGE, text: record.text,
            text_normalized: Normalize.search_form(self.class.search_source(record.text), language: LANGUAGE),
            annotations: annotations, sequence: document.size + 1
          )
        end
        document
      rescue Nabu::ValidationError, KeyError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{document_ref.id}: #{e.message}"
      end

      # One FileFetch per unit into its own subdirectory (each download's
      # retention contract stays independent — the comenius shape). The
      # server stamps no Last-Modified, so a fetch re-downloads; the sha
      # pin keeps an unchanged file a no-op for the loader.
      def fetch(workdir, progress: nil, force: false)
        shas = UNITS.keys.map do |unit|
          Nabu::FileFetch.sync!(
            url: format(DOWNLOAD_URL, unit), dir: File.join(workdir, unit), filename: "#{unit}.txt",
            attic_dir: File.join(workdir, ATTIC_DIRNAME, unit), progress: progress,
            guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
          ).sha
        end
        FetchReport.new(sha: Digest::SHA256.hexdigest(shas.join), fetched_at: Time.now,
                        notes: "#{UNITS.size} codex downloads")
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "biblia-medieval fetch failed into #{workdir}: #{e.message}"
      end

      Record = Data.define(:siglum, :book_nr, :chapter, :verse, :folio, :text)
      Census = Data.define(:unit, :groups, :unassignable)

      private

      def urn_for(unit, siglum, book_nr)
        slug = UNIT_SIGLA.dig([unit, siglum], :slug) || self.class.siglum_slug(siglum)
        "#{URN_PREFIX}#{slug}:#{BOOKS.fetch(book_nr).first.downcase}"
      end

      def facts_for(unit, siglum) = SIGLA.fetch(siglum).merge(UNIT_SIGLA.fetch([unit, siglum], {}).slice(:name))

      def title_for(unit, siglum, book_nr) = "#{facts_for(unit, siglum)[:name]} — #{BOOKS.fetch(book_nr).last}"

      def metadata_for(unit, siglum, book_nr, records)
        facts = facts_for(unit, siglum)
        code = BOOKS.fetch(book_nr).first
        from = facts[:from].is_a?(Hash) ? facts[:from][code] : facts[:from]
        folios = records.map(&:folio).reject { _1 == UNKNOWN_FOLIO || _1.empty? }
        {
          "unit" => unit, "codex" => UNITS[unit], "siglum" => siglum, "witness" => facts[:name],
          "shelfmark" => facts[:shelfmark], "book" => code, "book_nr" => book_nr,
          "book_name" => BOOKS.fetch(book_nr).last,
          "testament" => NT.cover?(book_nr) ? "nt" : "ot", "translated_from" => from,
          "transcription" => TRANSCRIPTION, "versification" => VERSIFICATION,
          "folios" => folios.empty? ? nil : "#{folios.first}–#{folios.last}",
          "date" => facts[:date]
        }.compact
      end

      # [refs, unrecognized count, notes] over every unit file, in unit
      # order, groups in upstream first-appearance order.
      def plan(workdir)
        refs = []
        notes = []
        seen = {}
        unit_paths(workdir).each do |path|
          census = census_for(path)
          census.groups.each do |(siglum, book_nr), records|
            if !SIGLA.key?(siglum) || !BOOKS.key?(book_nr)
              notes << "#{census.unit}: siglum #{siglum.inspect} book #{book_nr} (#{records.size} verses) " \
                       "is not in the siglum/book tables — not minted, review"
              next
            end
            urn = urn_for(census.unit, siglum, book_nr)
            if seen.key?(urn)
              notes << "#{census.unit}: #{urn} already minted from #{seen[urn]} — not minted twice, review"
              next
            end
            seen[urn] = census.unit
            refs << Nabu::DocumentRef.new(
              source_id: MANIFEST.id, id: urn, path: File.expand_path(path),
              metadata: { "unit" => census.unit, "siglum" => siglum, "book_nr" => book_nr, "language" => LANGUAGE }
            )
          end
        end
        unrecognized = notes.size
        unit_paths(workdir).each do |path|
          census = census_for(path)
          census.unassignable.each { |reason, count| notes << "#{census.unit}: #{count} #{reason} line(s) skipped" }
        end
        [refs, unrecognized, notes]
      end

      def unit_paths(workdir)
        paths = Dir.glob(File.join(workdir, "x*", "x*.txt")).select do |path|
          unit = File.basename(path, ".txt")
          unit == File.basename(File.dirname(path)) && UNITS.key?(unit)
        end
        paths.sort_by { |path| File.basename(path)[/\d+/].to_i }
      end

      # Parsed unit files, held per instance (a unit's file serves dozens
      # of documents; re-reading it per document would cost a full scan
      # each). Keyed by path + mtime + size so a re-fetch is never served
      # stale. Fourteen files of ≤5 MB: the whole set fits comfortably.
      def census_for(path)
        @census ||= {}
        stat = File.stat(path)
        @census[[File.expand_path(path), stat.mtime, stat.size]] ||= build_census(path)
      end

      def build_census(path)
        unit = File.basename(path, ".txt")
        rows = []
        unassignable = Hash.new(0)
        SourceRead.utf8_file(path, label: MANIFEST.id).each_line do |raw|
          line = raw.delete_suffix("\n").sub(/\r+\z/, "")
          if line.strip.empty?
            unassignable["blank"] += 1
          elsif line.match?(RECORD)
            rows << line.split("^", 7)
          elsif rows.empty?
            unassignable["orphan continuation"] += 1
          else
            rows.last[6] = "#{rows.last[6]} #{line}"
          end
        end
        Census.new(unit: unit, groups: group(rows, unassignable), unassignable: unassignable.to_h)
      end

      def group(rows, unassignable)
        named = rows.map { _1[1].to_s }.reject(&:empty?).uniq
        groups = Hash.new { |h, k| h[k] = [] }
        rows.each do |row|
          record = record_for(row, named, unassignable) or next
          groups[[record.siglum, record.book_nr]] << record
        end
        groups
      end

      def record_for(row, named, unassignable)
        _unit, siglum, book, chapter, verse, folio, text = row
        unless row.size == 7 && [book, chapter, verse].all? { _1.to_s.match?(/\A\d+\z/) }
          unassignable["malformed"] += 1
          return nil
        end
        siglum = named.first if siglum.empty? && named.size == 1
        if siglum.empty?
          unassignable["siglum-less"] += 1
          return nil
        end
        clean = Normalize.nfc(text.delete("﻿").gsub(/[[:space:]]+/, " ").strip)
        if clean.empty?
          unassignable["empty-text"] += 1
          return nil
        end
        Record.new(siglum: siglum, book_nr: book.to_i, chapter: chapter.to_i, verse: verse.to_i,
                   folio: folio.to_s.strip, text: clean)
      end
    end
  end
end
