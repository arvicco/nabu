# frozen_string_literal: true

module Nabu
  module Adapters
    # The DGE → held Greek texts crosswalk. The Diccionario Griego-Español
    # cites its authors by print abbreviation — <bibl><author>Hdt.</author>
    # <biblScope>1.46</biblScope></bibl>, <bibl><title>Il.</title>
    # <biblScope>5.582</biblScope></bibl> — never by CTS urn, so this
    # module maps the (author, title) abbreviation pair onto the TLG work
    # the catalog holds and turns the printed locus into the catalog's
    # citation shape. Resolution itself stays query-time (Query::Define):
    # the row carries the work prefix and the citation; Define finds the
    # held edition and the passage, or reports an honest miss. Everything
    # unmapped carries verbatim (cts_work nil): resolve or carry, never
    # guess — the Dillmann/MW sigla pattern.
    #
    # == Locus schemes
    #
    # - :dotted — the printed locus is already the CTS citation (book.line,
    #   book.chapter.section, ode.line): "11.441", "2.97.1".
    # - :stephanus — Plato by Stephanus page and section letter; the held
    #   editions cite page+letter ("892e"), so a trailing line number drops.
    # - :bekker — Aristotle by Bekker page, column and line; the held
    #   editions cite page+column ("985b"), so the line drops — the
    #   citation points at the column, never at a wrong line.
    # - :chapter — historians the print cites by book.chapter while the held
    #   editions cite book.chapter.section (Thucydides, Diodorus, Dionysius'
    #   Roman Antiquities): a two-part locus anchors at the chapter's first
    #   section, the chapter's own opening; a three-part locus is kept.
    # - :chapter_anchor — Marcus Aurelius, held as book.chapter.1 only.
    # - :head — the first number only (Dionysius' De compositione, held by
    #   chapter).
    # - :theognis — the continuous line becomes book.line (book 2 from 1231).
    # - NUMBERED — one abbreviation over numbered works (Pl. Alc. 1./2.).
    # - SPEECHES — the orators are cited by speech number and section
    #   ("D. 17.23" = speech 17, § 23): the speech number picks the TLG work
    #   and the rest is the citation. Isocrates' TLG numbering differs from
    #   the speech numbering, so his table is explicit.
    #
    # A locus that does not fit its scheme (fragments, "s.u." pointers,
    # page references "p.88", letters "8.15a") keeps the work prefix with
    # citation nil — a bare work reference, which Define leaves unlinked.
    #
    # == Coverage census (2026-12-13)
    #
    # The table holds the works whose citations were checked against the
    # live catalog by a dry parse of the full repository: each row's DGE
    # loci were resolved the way Define resolves them, and only rows where
    # the held editions answer the printed locus stay; each Greek quotation
    # was then checked in the passage it resolved to. Left out because the
    # held edition cannot answer the printed locus: Appian (continuous
    # sections per book, held as book.chapter.section), Lycophron (held in
    # line groups), the Magna Moralia (held by book.chapter.section, not
    # Bekker), Plutarch (Moralia by Stephanus page across treatises, Lives
    # by chapter only — not mapped yet) and the volume.page or column
    # citations (Galen by Kühn, Philo by Cohn–Wendland, the Fathers by
    # Migne). See the adapter's class comment for the totals.
    module DgeCitations
      Work = Data.define(:urn, :scheme)

      GREEK = "urn:cts:greekLit:"

      def self.work(id, scheme = :dotted) = Work.new(urn: "#{GREEK}#{id}", scheme: scheme)

      # [author, title] (whitespace-collapsed, as printed, "" when absent)
      # => Work. Homer, the Homeric Hymns and the New Testament are cited
      # by title alone.
      WORKS = {
        ["", "Il."] => work("tlg0012.tlg001"),
        ["", "Od."] => work("tlg0012.tlg002"),
        ["", "h.Cer."] => work("tlg0013.tlg002"),
        ["", "h.Ap."] => work("tlg0013.tlg003"),
        ["", "h.Merc."] => work("tlg0013.tlg004"),
        ["", "h.Ven."] => work("tlg0013.tlg005"),
        ["", "h.Pan."] => work("tlg0013.tlg019"),
        ["Hes.", "Th."] => work("tlg0020.tlg001"),
        ["Hes.", "Op."] => work("tlg0020.tlg002"),
        ["Hes.", "Sc."] => work("tlg0020.tlg003"),
        ["Hdt.", ""] => work("tlg0016.tlg001"),
        ["Th.", ""] => work("tlg0003.tlg001", :chapter),
        ["Plb.", ""] => work("tlg0543.tlg001"),
        ["Str.", ""] => work("tlg0099.tlg001"),
        ["D.S.", ""] => work("tlg0060.tlg001", :chapter),
        ["D.C.", ""] => work("tlg0385.tlg001"),
        ["Paus.", ""] => work("tlg0525.tlg001"),
        ["D.H.", ""] => work("tlg0081.tlg001", :chapter),
        ["D.H.", "Comp."] => work("tlg0081.tlg012", :head),
        ["D.Chr.", ""] => work("tlg0612.tlg001"),
        ["D.L.", ""] => work("tlg0004.tlg001"),
        ["Hdn.", ""] => work("tlg0015.tlg001"),
        ["I.", "AI"] => work("tlg0526.tlg001"),
        ["I.", "BI"] => work("tlg0526.tlg004"),
        ["I.", "Ap."] => work("tlg0526.tlg003"),
        ["I.", "Vit."] => work("tlg0526.tlg002"),
        ["A.R.", ""] => work("tlg0001.tlg001"),
        ["Nonn.", "D."] => work("tlg2045.tlg001"),
        ["Q.S.", ""] => work("tlg2046.tlg001"),
        ["Opp.", "H."] => work("tlg0023.tlg001"),
        ["Opp.", "C."] => work("tlg0024.tlg001"),
        ["Nic.", "Th."] => work("tlg0022.tlg001"),
        ["Nic.", "Al."] => work("tlg0022.tlg002"),
        ["Arat.", ""] => work("tlg0653.tlg001"),
        ["Thgn.", ""] => work("tlg0002.tlg001", :theognis),
        ["Theoc.", ""] => work("tlg0005.tlg001"),
        ["Call.", "Iou."] => work("tlg0533.tlg015"),
        ["Call.", "Ap."] => work("tlg0533.tlg016"),
        ["Call.", "Dian."] => work("tlg0533.tlg017"),
        ["Call.", "Del."] => work("tlg0533.tlg018"),
        ["Call.", "Lau.Pall."] => work("tlg0533.tlg019"),
        ["Call.", "Cer."] => work("tlg0533.tlg020"),
        ["Pi.", "O."] => work("tlg0033.tlg001"),
        ["Pi.", "P."] => work("tlg0033.tlg002"),
        ["Pi.", "N."] => work("tlg0033.tlg003"),
        ["Pi.", "I."] => work("tlg0033.tlg004"),
        ["A.", "Supp."] => work("tlg0085.tlg001"),
        ["A.", "Pers."] => work("tlg0085.tlg002"),
        ["A.", "Pr."] => work("tlg0085.tlg003"),
        ["A.", "Th."] => work("tlg0085.tlg004"),
        ["A.", "A."] => work("tlg0085.tlg005"),
        ["A.", "Ch."] => work("tlg0085.tlg006"),
        ["A.", "Eu."] => work("tlg0085.tlg007"),
        ["S.", "Tr."] => work("tlg0011.tlg001"),
        ["S.", "Ant."] => work("tlg0011.tlg002"),
        ["S.", "Ai."] => work("tlg0011.tlg003"),
        ["S.", "OT"] => work("tlg0011.tlg004"),
        ["S.", "El."] => work("tlg0011.tlg005"),
        ["S.", "Ph."] => work("tlg0011.tlg006"),
        ["S.", "OC"] => work("tlg0011.tlg007"),
        ["E.", "Cyc."] => work("tlg0006.tlg001"),
        ["E.", "Alc."] => work("tlg0006.tlg002"),
        ["E.", "Med."] => work("tlg0006.tlg003"),
        ["E.", "Heracl."] => work("tlg0006.tlg004"),
        ["E.", "Hipp."] => work("tlg0006.tlg005"),
        ["E.", "Andr."] => work("tlg0006.tlg006"),
        ["E.", "Hec."] => work("tlg0006.tlg007"),
        ["E.", "Supp."] => work("tlg0006.tlg008"),
        ["E.", "El."] => work("tlg0006.tlg012"),
        ["E.", "HF"] => work("tlg0006.tlg009"),
        ["E.", "Io"] => work("tlg0006.tlg010"),
        ["E.", "Tr."] => work("tlg0006.tlg011"),
        ["E.", "IT"] => work("tlg0006.tlg013"),
        ["E.", "Hel."] => work("tlg0006.tlg014"),
        ["E.", "Ph."] => work("tlg0006.tlg015"),
        ["E.", "Or."] => work("tlg0006.tlg016"),
        ["E.", "Ba."] => work("tlg0006.tlg017"),
        ["E.", "IA"] => work("tlg0006.tlg018"),
        ["E.", "Rh."] => work("tlg0006.tlg019"),
        ["Ar.", "Ach."] => work("tlg0019.tlg001"),
        ["Ar.", "Eq."] => work("tlg0019.tlg002"),
        ["Ar.", "Nu."] => work("tlg0019.tlg003"),
        ["Ar.", "V."] => work("tlg0019.tlg004"),
        ["Ar.", "Pax"] => work("tlg0019.tlg005"),
        ["Ar.", "Au."] => work("tlg0019.tlg006"),
        ["Ar.", "Lys."] => work("tlg0019.tlg007"),
        ["Ar.", "Th."] => work("tlg0019.tlg008"),
        ["Ar.", "Ra."] => work("tlg0019.tlg009"),
        ["Ar.", "Ec."] => work("tlg0019.tlg010"),
        ["Ar.", "Pl."] => work("tlg0019.tlg011"),
        ["X.", "HG"] => work("tlg0032.tlg001"),
        ["X.", "Mem."] => work("tlg0032.tlg002"),
        ["X.", "Oec."] => work("tlg0032.tlg003"),
        ["X.", "Smp."] => work("tlg0032.tlg004"),
        ["X.", "An."] => work("tlg0032.tlg006"),
        ["X.", "Cyr."] => work("tlg0032.tlg007"),
        ["X.", "Ages."] => work("tlg0032.tlg009"),
        ["X.", "Lac."] => work("tlg0032.tlg010"),
        ["X.", "Eq."] => work("tlg0032.tlg013"),
        ["X.", "Cyn."] => work("tlg0032.tlg014"),
        ["Pl.", "Euthphr."] => work("tlg0059.tlg001", :stephanus),
        ["Pl.", "Ap."] => work("tlg0059.tlg002", :stephanus),
        ["Pl.", "Cri."] => work("tlg0059.tlg003", :stephanus),
        ["Pl.", "Phd."] => work("tlg0059.tlg004", :stephanus),
        ["Pl.", "Cra."] => work("tlg0059.tlg005", :stephanus),
        ["Pl.", "Tht."] => work("tlg0059.tlg006", :stephanus),
        ["Pl.", "Sph."] => work("tlg0059.tlg007", :stephanus),
        ["Pl.", "Plt."] => work("tlg0059.tlg008", :stephanus),
        ["Pl.", "Prm."] => work("tlg0059.tlg009", :stephanus),
        ["Pl.", "Phlb."] => work("tlg0059.tlg010", :stephanus),
        ["Pl.", "Smp."] => work("tlg0059.tlg011", :stephanus),
        ["Pl.", "Phdr."] => work("tlg0059.tlg012", :stephanus),
        ["Pl.", "Chrm."] => work("tlg0059.tlg018", :stephanus),
        ["Pl.", "La."] => work("tlg0059.tlg019", :stephanus),
        ["Pl.", "Ly."] => work("tlg0059.tlg020", :stephanus),
        ["Pl.", "Euthd."] => work("tlg0059.tlg021", :stephanus),
        ["Pl.", "Prt."] => work("tlg0059.tlg022", :stephanus),
        ["Pl.", "Grg."] => work("tlg0059.tlg023", :stephanus),
        ["Pl.", "Men."] => work("tlg0059.tlg024", :stephanus),
        ["Pl.", "Hp.Ma."] => work("tlg0059.tlg025", :stephanus),
        ["Pl.", "Mx."] => work("tlg0059.tlg028", :stephanus),
        ["Pl.", "R."] => work("tlg0059.tlg030", :stephanus),
        ["Pl.", "Ti."] => work("tlg0059.tlg031", :stephanus),
        ["Pl.", "Criti."] => work("tlg0059.tlg032", :stephanus),
        ["Pl.", "Lg."] => work("tlg0059.tlg034", :stephanus),
        ["Pl.", "Ep."] => work("tlg0059.tlg036", :stephanus),
        ["Pl.", "Def."] => work("tlg0059.tlg037", :stephanus),
        ["Arist.", "APr."] => work("tlg0086.tlg001", :bekker),
        ["Arist.", "APo."] => work("tlg0086.tlg001", :bekker),
        ["Arist.", "de An."] => work("tlg0086.tlg002", :bekker),
        ["Arist.", "Cael."] => work("tlg0086.tlg005", :bekker),
        ["Arist.", "EE"] => work("tlg0086.tlg009", :bekker),
        ["Arist.", "EN"] => work("tlg0086.tlg010", :bekker),
        ["Arist.", "GA"] => work("tlg0086.tlg012", :bekker),
        ["Arist.", "GC"] => work("tlg0086.tlg013", :bekker),
        ["Arist.", "HA"] => work("tlg0086.tlg014", :bekker),
        ["Arist.", "Metaph."] => work("tlg0086.tlg025", :bekker),
        ["Arist.", "Mete."] => work("tlg0086.tlg026", :bekker),
        ["Arist.", "Mir."] => work("tlg0086.tlg027", :bekker),
        ["Arist.", "Mu."] => work("tlg0086.tlg028", :bekker),
        ["Arist.", "Oec."] => work("tlg0086.tlg029", :bekker),
        ["Arist.", "PA"] => work("tlg0086.tlg030", :bekker),
        ["Arist.", "Ph."] => work("tlg0086.tlg031", :bekker),
        ["Arist.", "Phgn."] => work("tlg0086.tlg032", :bekker),
        ["Arist.", "Po."] => work("tlg0086.tlg034", :bekker),
        ["Arist.", "Pol."] => work("tlg0086.tlg035", :bekker),
        ["Arist.", "Pr."] => work("tlg0086.tlg036", :bekker),
        ["Arist.", "Rh."] => work("tlg0086.tlg038", :bekker),
        ["Arist.", "SE"] => work("tlg0086.tlg040", :bekker),
        ["Arist.", "Sens."] => work("tlg0086.tlg041", :bekker),
        ["Arist.", "Top."] => work("tlg0086.tlg044", :bekker),
        ["Arist.", "Ath."] => work("tlg0086.tlg003"),
        ["Plot.", ""] => work("tlg2000.tlg001"),
        ["M.Ant.", ""] => work("tlg0562.tlg001", :chapter_anchor),
        ["Arr.", "Epict."] => work("tlg0557.tlg001"),
        ["Arr.", "An."] => work("tlg0074.tlg001"),
        ["Arr.", "Ind."] => work("tlg0074.tlg002"),
        ["Arr.", "Tact."] => work("tlg0074.tlg005"),
        ["Ael.", "NA"] => work("tlg0545.tlg001"),
        ["Ael.", "VH"] => work("tlg0545.tlg002"),
        ["Polyaen.", ""] => work("tlg0616.tlg001"),
        ["Hld.", ""] => work("tlg0658.tlg001"),
        ["Ach.Tat.", ""] => work("tlg0532.tlg001"),
        ["Longus", ""] => work("tlg0561.tlg001"),
        ["", "Eu.Matt."] => work("tlg0031.tlg001"),
        ["", "Eu.Marc."] => work("tlg0031.tlg002"),
        ["", "Eu.Luc."] => work("tlg0031.tlg003"),
        ["", "Eu.Io."] => work("tlg0031.tlg004"),
        ["", "Act.Ap."] => work("tlg0031.tlg005"),
        ["", "Ep.Rom."] => work("tlg0031.tlg006"),
        ["", "Ep.Gal."] => work("tlg0031.tlg009"),
        ["", "Ep.Eph."] => work("tlg0031.tlg010"),
        ["", "Ep.Phil."] => work("tlg0031.tlg011"),
        ["", "Ep.Col."] => work("tlg0031.tlg012"),
        ["", "Ep.Tit."] => work("tlg0031.tlg017"),
        ["", "Ep.Philem."] => work("tlg0031.tlg018"),
        ["", "Ep.Hebr."] => work("tlg0031.tlg019"),
        ["", "Ep.Iac."] => work("tlg0031.tlg020"),
        ["", "Ep.Iud."] => work("tlg0031.tlg026"),
        ["", "Apoc."] => work("tlg0031.tlg027")
      }.freeze

      # Orators cited "<speech>.<section>": author => [TLG author id,
      # speech number => TLG work number]. Demosthenes, Lysias, Aeschines,
      # Isaeus and Antiphon number their TLG works as the speeches;
      # Isocrates' TLG order differs (the catalog's own titles carry the
      # speech number, "Panegyricus (orat. 4)").
      SPEECHES = {
        "D." => ["tlg0014", (1..61).to_h { |n| [n, n] }],
        "Lys." => ["tlg0540", (1..34).to_h { |n| [n, n] }],
        "Aeschin." => ["tlg0026", (1..3).to_h { |n| [n, n] }],
        "Is." => ["tlg0017", (1..12).to_h { |n| [n, n] }],
        "Antipho" => ["tlg0028", (1..6).to_h { |n| [n, n] }],
        "Isoc." => ["tlg0010", { 1 => 7, 2 => 13, 3 => 14, 4 => 11, 5 => 20, 6 => 16, 7 => 18, 8 => 17,
                                 9 => 15, 10 => 9, 11 => 10, 12 => 21, 13 => 8, 14 => 12, 15 => 19,
                                 16 => 4, 17 => 5, 18 => 2, 19 => 6, 20 => 3, 21 => 1 }]
      }.freeze

      # Works the print numbers inside one abbreviation ("Pl. Alc. 1.122c"
      # = Alcibiades I, "2.141a" = Alcibiades II): the leading number picks
      # the work, the rest is its locus.
      NUMBERED = {
        ["Pl.", "Alc."] => { 1 => work("tlg0059.tlg013", :stephanus), 2 => work("tlg0059.tlg014", :stephanus) }
      }.freeze

      # Theognis runs 1,389 lines in two books; the held editions cite
      # book.line, the print the continuous line (book 2 opens at 1231).
      THEOGNIS_BOOK_TWO = 1231

      DOTTED = /\A\d+(?:\.\d+)*\z/
      STEPHANUS = /\A(\d+[a-e])\d*\z/
      BEKKER = /\A(\d+[ab])\d*\z/
      SPEECH = /\A(\d+)\.(\d+(?:\.\d+)*)\z/
      NUMBER_PREFIX = /\A(\d+)\.(.+)\z/
      private_constant :DOTTED, :STEPHANUS, :BEKKER, :SPEECH, :NUMBER_PREFIX

      # [cts_work, citation] for one printed reference, or [nil, nil] when
      # the abbreviation pair is not in the crosswalk. +scope+ is the
      # biblScope text (superscripts flattened: 985<hi>b</hi>16 → "985b16").
      def self.resolve(author:, title:, scope:)
        locus = locus(scope)
        if title.empty? && (speech = SPEECHES[author])
          return speech_ref(speech, locus)
        end
        return numbered_ref(NUMBERED[[author, title]], locus) if NUMBERED.key?([author, title])

        work = WORKS[[author, title]]
        return [nil, nil] unless work

        [work.urn, citation(work.scheme, locus)]
      end

      # The locus proper: whitespace dropped, a range cut at its first
      # end ("1097a18-22" → "1097a18"), a trailing parenthetical page or
      # note dropped ("32.10 (p.446)" → "32.10").
      def self.locus(scope)
        scope.to_s.sub(/\s*\(.*\z/m, "").gsub(/\s+/, "").sub(/[-–].*\z/, "")
      end

      def self.citation(scheme, locus)
        case scheme
        when :stephanus then locus[STEPHANUS, 1]
        when :bekker then locus[BEKKER, 1]
        else
          return nil unless locus.match?(DOTTED)

          dotted(scheme, locus.split("."))
        end
      end

      def self.dotted(scheme, parts)
        case scheme
        when :chapter then (parts.size == 2 ? parts + ["1"] : parts).join(".")
        when :chapter_anchor then parts.size >= 2 ? [*parts.first(2), "1"].join(".") : nil
        when :head then parts.first
        when :theognis then theognis(parts)
        else parts.join(".")
        end
      end

      def self.theognis(parts)
        return nil unless parts.size == 1

        line = parts.first.to_i
        "#{line < THEOGNIS_BOOK_TWO ? 1 : 2}.#{line}"
      end

      def self.speech_ref((author_id, works), locus)
        match = locus.match(SPEECH)
        return [nil, nil] unless match && (number = works[match[1].to_i])

        [format("%<g>s%<a>s.tlg%<w>03d", g: GREEK, a: author_id, w: number), match[2]]
      end

      def self.numbered_ref(works, locus)
        match = locus.match(NUMBER_PREFIX)
        return [nil, nil] unless match && (work = works[match[1].to_i])

        [work.urn, citation(work.scheme, match[2])]
      end
      private_class_method :dotted, :theognis, :speech_ref, :numbered_ref
    end
  end
end
