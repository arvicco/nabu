# frozen_string_literal: true

require "yaml"

module Nabu
  module Store
    # The text identity behind the same-sentence link
    # (Store::SameSentenceLinks): WHICH copies of an identical key text are
    # the same sentence. An identical text is necessary, never sufficient.
    # Two copies are one sentence only when they are the same TEXT — the
    # same work in the same witness — and a copy whose identity the held
    # data cannot establish links to nothing (it keeps counting).
    #
    # == Why the string alone is wrong
    #
    # Measured on the live catalogue (2026-12-13), a text-only key merges:
    # - two manuscripts of one work: Codex Marianus (proiel) and the
    #   Suprasliensis homily quoting John 11.11 (torot), and — once TOROT's
    #   full Zographensis is held — every identical verse of the Marianus
    #   and Zographensis gospels; a Qumran scroll and the Leningrad codex
    #   (dss against bhsa/oshb). Each manuscript is its own attestation.
    # - a shared formula in different works: Iliad and Odyssey lines
    #   (glaux against ud's Perseus Iliad, 439 sentences), a Vergil line
    #   Seneca quotes, the Vulgate verses Thomas Aquinas quotes (ud ITTB),
    #   Sumerian hymn formulas across compositions, Old Norse saga
    #   formulas across sagas, Egyptian offering formulas across tombs.
    #
    # == The identity: tokens, joined transitively
    #
    # Each copy carries zero or more identity tokens; within one key-text
    # group, copies sharing a token are the same sentence (transitively —
    # ud's PROIEL copy reaches glaux through proiel). Three kinds:
    # - "sentence:proiel:<id>" — the PROIEL sentence id, which proiel and
    #   ud's PROIEL conversions (UD_Ancient_Greek-PROIEL, UD_Gothic-PROIEL)
    #   both carry as the passage urn tail: the same treebank sentence.
    # - "text:<id>" — a text: one work in one witness. A critical edition
    #   is an edited text of its work, not a separate attestation, so the
    #   critical editions of one work share one id (Tischendorf's, Nestle's
    #   and the SBL Greek New Testament are all "new-testament"; LASLA's and
    #   PROIEL's Caesar both "phi0448.phi001"). A manuscript-bound text
    #   (Marianus, Zographensis, Suprasliensis, a Qumran scroll, a Menota
    #   transcription) is its own witness: it gets no shared id, so it
    #   links to nothing in another source.
    # - "tablet:<P-number>" — one cuneiform tablet by its CDLI number: an
    #   Oracc single-tablet edition and the MTAAC annotation of the same
    #   tablet (over CDLI's transliteration) are one witness read twice.
    #   The only token that waives the same-sentence length floor
    #   (#exemplar?): a tablet's lines are matched within that one tablet,
    #   where an identical short line is the same line, not a formula
    #   recurring across a work.
    #
    # Where the data says it (by source):
    # - glaux: the document urn is the TLG work ("0012-001" →
    #   tlg0012.tlg001); ud's Perseus treebanks carry the same CTS work at
    #   the head of every sentence id, and the Perseus Latin treebank —
    #   the original UD_Latin-Perseus converts — at the head of its
    #   document urn's last segment (phi1351.phi005.perseus-lat1.tb).
    #   tlg0031.* is the New Testament, tlg0527.* the Septuagint.
    # - ud PTNK: the sentence id names its text — "Masoretic-Numbers-…" is
    #   BHS, the Leningrad codex bhsa and oshb also edit; "Septuagint-…" is
    #   the Septuagint after the Codex Alexandrinus (its README), a
    #   manuscript, so it stays apart from GLAUx's edited Septuagint.
    # - lasla: the document's LASLA code (config table: code → CTS work).
    # - ud CIRCSE: UD_Latin-CIRCSE's texts are LASLA's (its README); the
    #   sent_id names the work — LASLA's own sentence id for the Phoenissae
    #   and the Germania (SenPhoen-P-17-1), CIRCSE's for the other three
    #   tragedies (Latin_SenecaYounger_HercF_poetry-1) — and the same
    #   LASLA table gives the CTS work.
    # - birchbark letters: TOROT's div_title and UD_Old_East_Slavic-
    #   Birchbark's newdoc id both carry the letter number ("St. R. 35" /
    #   "texts/birchbark/St_R_35"; "49" / "049"): a letter is its own text.
    # - the Rigveda: dcs's chapter ("ṚV, 1, 3") and vedaweb's hymn urn
    #   ("rv.1.3") — one hymn of the Saṃhitā.
    # - the Pyramid Texts: aes's spell (title "PT 310") with the pyramid's
    #   king (its dating label "Unas") and UD_Egyptian-PC's sentence id
    #   ("PT_Sethe_310_492d_Unas"; UD names Pepi II by his throne name
    #   Neferkare): one spell in one pyramid.
    # - Sumerian composites: an ETCSL composite and the Oracc composite
    #   (a Q-number document) of the same composition carry the same title
    #   ("The exaltation of Inana (Inana B) -- a composite transliteration"
    #   / "The exaltation of Inana (Inana B)"), compared case-, mark- and
    #   punctuation-folded. ePSD2's literary composites are ETCSL's own
    #   (its catalogue cites "ETCSL 4.07.2"); an Oracc P-number tablet is a
    #   single exemplar and stays apart from them.
    # - Cuneiform tablets: the P-number that ends an Oracc single-tablet
    #   document urn (urn:nabu:oracc:epsd2-admin-ur3:P100065) and an MTAAC
    #   document urn (urn:nabu:mtaac:P100065). CDLI's own record is silver
    #   and never links.
    # Where the data cannot say it, config/same_sentence.yml declares the
    # holders of one text (identity: texts:) with the evidence: whole-source
    # republications of one treebank (aes and tla-hf are both exports of the
    # TLA corpus; ud's Vedic treebank is DCS; IPCHG's Middle High German
    # texts are ReM's), documents that hold one edition
    # (the Íslendinga sögur sagas IcePaHC and the Saga corpus both take
    # from the 1985–1988 editions; the St Gall Priscian glosses in three
    # sources), and the editions of the Bibles.
    #
    # Inside a declared whole-source republication a formula may join two
    # different sentences; the count stays right because a group counts
    # max(copies per source) — the republication's formula copies have
    # their originals in the origin source. The residue (a republished
    # sentence whose origin the other source does not hold, matching a
    # different sentence there) is declared coarseness.
    #
    # Deliberately NOT one text (each copy keeps counting): llct1 and ud's
    # LLCT — UD_Latin-LLCT is LLCT2, other charters than llct1's LLCT1, so
    # their identical sentences are notarial formulas; GLAUx's edited
    # Septuagint and ud's Alexandrinus one; HeliPaD's Heliand (MS C) and
    # ReA's (M and C); IcePaHC's Morkinskinna and the Saga corpus's
    # Íslendinga þættir (no held statement of a shared witness); the
    # TLA's sentence dataset and UD_Egyptian-PC (tla-hf carries no text
    # id to place its sentence in a pyramid).
    module SentenceIdentity
      CONFIG_PATH = File.expand_path("../../../config/same_sentence.yml", __dir__)

      # One copy as the identity rules read it. +metadata+ is the parsed
      # document metadata (only for METADATA_SOURCES, else {}); +div_title+
      # / +newdoc_id+ the passage annotation fields (torot / ud only).
      Copy = Data.define(:source, :document, :title, :metadata, :passage, :div_title, :newdoc_id) do
        def initialize(source:, document:, passage:, title: nil, metadata: {}, div_title: nil, newdoc_id: nil)
          super
        end

        # The passage urn's last segment: the sentence id under the document.
        def tail = passage.to_s.delete_prefix("#{document}:")
      end

      # The declared tables: +texts+ = [[text id, [[slug, urn-or-nil], …]], …];
      # +lasla_works+ = LASLA code stem → work id.
      Table = Data.define(:texts, :lasla_works)

      # Sources whose rules read the document metadata.
      METADATA_SOURCES = %w[lasla dcs aes etcsl].freeze
      # Sources whose rules read passage annotation fields.
      ANNOTATION_SOURCES = %w[torot ud].freeze

      PROIEL_TREEBANKS = %w[greek-proiel gothic-proiel].freeze
      PERSEUS_TREEBANKS = %w[ancient-greek-perseus latin-perseus].freeze
      # A CTS work at the head of an id: textgroup.work. — Perseus numbers
      # works outside the PHI canon "abo" (Suetonius' Divus Augustus,
      # phi1348.abo012).
      CTS = /\A((?:tlg|phi)\d{4})\.((?:tlg|phi|abo)\d{3})\./
      # CTS text groups that are one Bible each, whatever book.
      BIBLES = { "tlg0031" => "new-testament", "tlg0527" => "septuagint" }.freeze
      # PTNK sentence-id heads that name an edited text (the Septuagint
      # sentences follow a manuscript and name none).
      PTNK = { "Masoretic" => "hebrew-bible" }.freeze
      # UD_Latin-CIRCSE's own sent_id heads → the LASLA code of the text
      # (its README: every text was received from LASLA's Opera Latina);
      # its later texts carry LASLA's own sentence id, code first.
      CIRCSE_WORKS = { "Latin_SenecaYounger_HercF" => "SenHerFu", "Latin_SenecaYounger_Ag" => "SenAgamn",
                       "Latin_SenecaYounger_Oedip" => "SenOedip" }.freeze
      LASLA_SENTENCE = /\A([A-Z][a-z]+[A-Z][A-Za-z]+\d*)-[A-Z]-/
      # Pyramid owners as aes labels them ("Pepi I.") and as UD_Egyptian-PC
      # spells them ("Pepi"; Pepi II by his throne name Neferkare).
      KINGS = { "unas" => "unas", "teti" => "teti", "pepi i" => "pepi-i", "pepi" => "pepi-i",
                "pepi ii" => "pepi-ii", "neferkare" => "pepi-ii", "merenre" => "merenre" }.freeze
      ETCSL_SUFFIX = / -- a composite transliteration\z/
      # One cuneiform tablet by its CDLI P-number (an Oracc single-tablet
      # edition, the MTAAC annotation of the tablet).
      TABLET = "tablet:"
      TABLET_URN = /:(P\d{6})\z/
      ORACC_ETCSL_NOTE = / \(etcsl [\d.]+\)\z/i

      module_function

      def load_table(path = CONFIG_PATH)
        config = File.file?(path) ? YAML.safe_load_file(path) : nil
        identity = (config || {}).fetch("identity", nil) || {}
        texts = (identity["texts"] || {}).map do |id, entry|
          [id.to_s, Array(entry["holders"]).map { |holder| holder.to_s.split(" ", 2) }]
        end
        Table.new(texts: texts, lasla_works: (identity["lasla_works"] || {}).transform_keys(&:to_s))
      end

      # The identity tokens of one copy (possibly none).
      def tokens(copy, table)
        (declared(copy, table) + derived(copy, table)).compact.uniq
      end

      # Index groups of +token_lists+ (one token array per copy) that share
      # a token, transitively: the component number of every copy.
      def components(token_lists)
        parent = Array.new(token_lists.size) { |index| index }
        root = lambda do |index|
          index = parent[index] = parent[parent[index]] while parent[index] != index
          index
        end
        first = {}
        token_lists.each_with_index do |tokens, index|
          tokens.each do |token|
            seen = first[token]
            seen.nil? ? first[token] = index : parent[root.call(index)] = root.call(seen)
          end
        end
        token_lists.each_index.map { |index| root.call(index) }
      end

      # A title folded for comparison: marks, case and punctuation dropped.
      def fold_title(title)
        title.to_s.unicode_normalize(:nfkd).gsub(/\p{M}/, "").downcase.gsub(/[^\p{L}\p{N}]+/, "-").delete_prefix("-")
             .delete_suffix("-")
      end

      # -- declared holders (config identity: texts:) ------------------------

      def declared(copy, table)
        table.texts.filter_map do |id, holders|
          "text:#{id}" if holders.any? { |slug, urn| holds?(copy, slug, urn) }
        end
      end

      def holds?(copy, slug, urn)
        return false unless copy.source == slug
        return true if urn.nil?

        copy.document == urn || copy.document.start_with?("#{urn}:")
      end

      # -- derived from the held data ------------------------------------------

      def derived(copy, table)
        case copy.source
        when "proiel" then ["sentence:proiel:#{copy.tail}"]
        when "ud" then ud(copy, table)
        when "glaux" then glaux(copy)
        when "perseus-latin-treebank" then cts(*CTS.match(copy.document.split(":").last.to_s)&.captures)
        when "lasla" then [lasla(copy, table)]
        when "torot" then [birchbark(copy.div_title)] if copy.document.end_with?(":birchbark")
        when "dcs" then [rigveda_chapter(copy.metadata["chapter"])]
        when "vedaweb" then [rigveda_urn(copy.document)]
        when "aes" then [pyramid_aes(copy)]
        when "etcsl" then [composite(copy.title.to_s.sub(ETCSL_SUFFIX, ""))] if copy.metadata["kind"] == "composite"
        when "oracc" then oracc(copy)
        when "mtaac" then [tablet(copy.document)]
        end.to_a
      end

      # An Oracc Q-number document is a composite (its title meets ETCSL's);
      # a P-number document is one tablet.
      def oracc(copy)
        return [composite(copy.title.to_s.sub(ORACC_ETCSL_NOTE, ""))] if copy.document.match?(/:Q\d+\z/)

        [tablet(copy.document)]
      end

      # A tablet's token from its CDLI P-number, the last urn segment.
      def tablet(document)
        number = document.to_s[TABLET_URN, 1]
        number && "#{TABLET}#{number}"
      end

      # Do the copies of a component share one tablet? A tablet's lines are
      # one witness read line by line, so the length floor — there against
      # a formula recurring inside a work — does not apply to them.
      def exemplar?(token_lists)
        return false if token_lists.empty?

        shared = token_lists.map { |tokens| tokens.select { |token| token.start_with?(TABLET) } }.reduce(:&)
        !shared.empty?
      end

      def ud(copy, table)
        treebank = copy.document.split(":")[3]
        if PROIEL_TREEBANKS.include?(treebank) then ["sentence:proiel:#{copy.tail}"]
        elsif treebank == "latin-circse" then [circse(copy.tail, table)]
        elsif PERSEUS_TREEBANKS.include?(treebank) then cts(*CTS.match(copy.tail)&.captures)
        elsif treebank.end_with?("-ptnk") then [PTNK[copy.tail[/\A[^-]+/]]&.then { "text:#{_1}" }]
        elsif treebank == "old-east-slavic-birchbark" then [birchbark(copy.newdoc_id.to_s[%r{birchbark/(.+)\z}, 1])]
        elsif treebank == "egyptian-pc" then [pyramid_ud(copy.tail)]
        else []
        end
      end

      def glaux(copy)
        author, work = copy.document[/:(\d{4}-\d{3})\z/, 1]&.split("-")
        author ? cts("tlg#{author}", "tlg#{work}") : []
      end

      # A CTS work's tokens: the work itself, and its Bible when it is one.
      def cts(group = nil, work = nil)
        return [] if group.nil?

        ["text:#{group}.#{work}", BIBLES[group]&.then { "text:#{_1}" }]
      end

      def lasla(copy, table)
        work = table.lasla_works[copy.metadata["lasla_code"].to_s.sub(/\d+\z/, "")]
        work && "text:#{work}"
      end

      # A UD_Latin-CIRCSE sentence's work: the LASLA code its sent_id opens
      # with (SenPhoen-P-17-1 — LASLA's own id), or the one CIRCSE's own id
      # names (Latin_SenecaYounger_HercF_poetry-1), through the LASLA table.
      def circse(tail, table)
        code = CIRCSE_WORKS[tail[/\A(.+)_poetry-/, 1]] || tail[LASLA_SENTENCE, 1]
        work = code && table.lasla_works[code.sub(/\d+\z/, "")]
        work && "text:#{work}"
      end

      # A birchbark letter number, folded: "St. R. 35" = "St_R_35", "49" = "049".
      def birchbark(letter)
        return nil if letter.nil? || letter.strip.empty?

        runs = letter.downcase.scan(/[\p{L}\p{N}]+/).map { |run| run.match?(/\A\d+\z/) ? run.to_i.to_s : run }
        "text:birchbark-#{runs.join('-')}"
      end

      def rigveda_chapter(chapter)
        match = chapter.to_s.match(/\AṚV, (\d+), (\d+)\z/)
        match && "text:rigveda-#{match[1].to_i}.#{match[2].to_i}"
      end

      def rigveda_urn(document)
        match = document.match(/:rv\.(\d+)\.(\d+)\z/)
        match && "text:rigveda-#{match[1].to_i}.#{match[2].to_i}"
      end

      def pyramid_aes(copy)
        spell = copy.title.to_s[/\APT (\d+)\b/, 1]
        king = Array(copy.metadata["dating"]).filter_map { |row| KINGS[row["label"].to_s.delete(".").strip.downcase] }
                                             .first
        spell && king && "text:pyramid-texts-#{spell.to_i}-#{king}"
      end

      def pyramid_ud(tail)
        match = tail.match(/\APT_Sethe_(\d+)_[^_]+_([A-Za-z]+)/)
        king = match && KINGS[match[2].downcase]
        king && "text:pyramid-texts-#{match[1].to_i}-#{king}"
      end

      def composite(title)
        folded = fold_title(title)
        folded.empty? ? nil : "text:composite-#{folded}"
      end
    end
  end
end
