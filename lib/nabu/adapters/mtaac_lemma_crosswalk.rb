# frozen_string_literal: true

module Nabu
  module Adapters
    # MTAAC's lemma spellings matched to Oracc's (ePSD2's) citation forms, so
    # the lemma keys of the two layers meet: `search --lemma giŋ` finds the
    # MTAAC words the Oracc editions of the same tablets lemmatize giŋ, and
    # the lemma rollups count one word under one key. Applied by the mtaac
    # adapter at parse (Mtaac#build): a token whose (lemma, sense) is in the
    # table takes the Oracc citation form as its "lemma" and keeps MTAAC's
    # own under "lemma_mtaac" — the upstream value is never lost, and no
    # shared lemma-key code changes (the lemma index reads "lemma" as for
    # every gold source).
    #
    # == The census the table rests on (2026-12-21, the held trees)
    #
    # Every MTAAC tablet also held as an Oracc edition (365 of the 371
    # hand-annotated, 396 of the 606 ETCSRI-projected; all in
    # epsd2/admin/ur3), each line aligned by its label (o.1, r.3), each
    # lemma-bearing MTAAC word paired with the Oracc word of the same written
    # form on that line, the two lemmas compared under the lemma index's own
    # fold (Normalize.search_form):
    #   hand-annotated   7,976 pairs: 5,718 same key, 2,258 differ
    #                    (663 distinct pairs; 1,334 tokens are common
    #                    words, the rest names)
    #   ETCSRI-projected   609 pairs:   206 same key,   403 differ
    #                    (160 distinct pairs)
    # With the table (173 entries under five rules) the same census reads
    # 7,081 same / 895 differ (698 of them names, personal names above all; 197 common-word
    # tokens, the analyses named below) and 468 same / 141 differ.
    #
    # == What enters the table
    #
    # An entry is a pair seen on the same tablet line with the same written
    # form, whose two lemmas name the same word in the same sense, and whose
    # difference is one of the rules below. Keyed on MTAAC's (lemma, sense):
    # the sense is the guide word for a common word ("gig" "unit" → giŋ,
    # while a gig of another sense is left alone), and the name class of the
    # MTAAC tag for a name (its guide word is a bare number: "Nesag" as a
    # month name, MN, never as a personal name).
    #
    # == What stays out, and why
    #
    # - Different analyses, not spellings: zig "expend" (MTAAC: the verb
    #   plus its nominalizer) against ziga "expenditure" (Oracc: the noun);
    #   gin "quality designation" against du "go"; gana "field" against iku
    #   "unit"; kur and mukur "delivery" against mu.DU; gig "resin type"
    #   against kib "wheat". Two readings of the signs are two claims, and
    #   the lemma index keeps both.
    # - Personal names (PN): Oracc normalizes each person's name its own way
    #   (Ludiŋirak, Urniŋarak, AradNannak), and a large share are not
    #   lemmatized there at all (guide word "0" or "00", the lemma a
    #   transliteration). Matching them is prosopography, not a spelling
    #   rule; they stay unmapped.
    # - Pairs where either guide word shows the two sides name different
    #   words (gar "claim" against ŋar "place", gig "measuring tool").
    module MtaacLemmaCrosswalk
      Rule = Data.define(:reason, :entries)

      RULES = {
        # ePSD2 writes the velar nasal /ŋ/ as ŋ; MTAAC (on the CDLI
        # transliteration, whose ASCII has no ŋ) writes it g. Which g is a ŋ
        # is lexical, never mechanical (gal "big" keeps its g), so each word
        # is listed with its sense.
        "velar-nasal" => Rule.new(
          reason: "the velar nasal: MTAAC g, ePSD2 ŋ",
          entries: {
            %w[gig unit] => "giŋ", %w[naga potash] => "naŋa", %w[giri foot] => "ŋiri",
            %w[teg accept] => "teŋ", %w[guruš male] => "ŋuruš", %w[hug hire] => "huŋ",
            %w[hug rent] => "huŋ", %w[gal be] => "ŋal", %w[gen go] => "ŋen",
            %w[igeš oil] => "iŋeš", %w[bargal fleeced_sheep] => "barŋal", %w[geši sesame] => "ŋeši",
            %w[šegeši sesame_seed] => "šeŋeši", %w[kig work] => "kiŋ", %w[kiggia messenger] => "kiŋgia",
            %w[bisag basket] => "bisaŋ", %w[bisagdubak archivist] => "bisaŋdubak",
            %w[nigara groats] => "niŋara", %w[gar place] => "ŋar", %w[girsiga attendant] => "ŋirsiga",
            %w[geš tree] => "ŋeš", %w[geš wood] => "ŋeš", %w[gunigin bale] => "guniŋin",
            %w[nigba gift] => "niŋba", %w[gag carry] => "gaŋ", %w[sagga temple_administrator] => "saŋŋa",
            %w[nigsam price] => "niŋsam", %w[agiba midnight] => "aŋiba",
            %w[nigkizah cult_offering] => "niŋkizah", %w[kiʾanag place_of_libations] => "kiʾanaŋ",
            %w[gešdu breeder] => "ŋešdu", %w[gešdu breeding_stock] => "ŋešdu",
            %w[nigdab requisitions] => "niŋdab", %w[ag measure] => "aŋ",
            %w[nesag first_fruit_offering] => "nesaŋ", %w[girlam basket_type] => "ŋirlam",
            %w[dagal wide] => "daŋal", %w[ennug prison] => "ennuŋ", %w[ennug watch] => "ennuŋ",
            %w[nigsaga goodness] => "niŋsaga", %w[geštug wisdom] => "ŋeštug",
            %w[anigin reservoir] => "aniŋin", %w[gešnimbar palm] => "ŋešnimbar", %w[nag drink] => "naŋ",
            %w[niggala possessions] => "niŋŋala", %w[nigluh basin] => "niŋluh", %w[sagkul bolt] => "saŋkul",
            %w[ganun storehouse] => "ŋanun", ["nigmussa", "bride price"] => "niŋmussa",
            %w[Girsu SN] => "Ŋirsu", %w[Irisagrig SN] => "Irisaŋrig", %w[Nigin SN] => "Niŋin"
          }
        ),
        # ePSD2's citation form carries the word-final consonant the writing
        # drops when no vowel follows (iti-ta but itud-da: the stem is itud);
        # MTAAC cites the stem as written. Divine and place names likewise
        # (Enki-k-e: Enkik), and a name that is a genitive phrase keeps its
        # genitive (Amar-Suen-ak, "calf of Suen").
        "final-consonant" => Rule.new(
          reason: "the final consonant: ePSD2 cites the stem with the consonant the writing drops",
          entries: {
            %w[iti month] => "itud", %w[sipa shepherd] => "sipad", %w[diri intercalary_month] => "dirig",
            %w[diri excess] => "dirig", %w[la hang] => "lal", %w[giggi black] => "giggig",
            %w[usakar crescent_moon] => "udsakar", %w[eʾudu sheephouse] => "eʾuduk", %w[ra beat] => "rah",
            %w[šagra lining] => "šagrah",
            %w[Enki DN] => "Enkik", %w[Ninurta DN] => "Ninurtak", %w[Ninegal DN] => "Ninegalak",
            %w[Ningirsu DN] => "Ninŋirsuk", %w[Ninhursag DN] => "Ninhursaŋak",
            %w[Ningešzida DN] => "Ninŋešzidak", %w[Šašru SN] => "Šašrum", %w[Šaššuru SN] => "Šašrum",
            %w[Šaššurum SN] => "Šašrum", %w[Unu SN] => "Unug", %w[Guʾabba SN] => "Guʾabak",
            %w[Guʾedina SN] => "Guedinak", %w[Amarsuen RN] => "Amarsuenak"
          }
        ),
        # The Ur III month names: ePSD2 cites a month by its full name, the
        # festival (ezem) of the god or rite with the genitive and the final
        # consonant (Ezemšulgirak, "festival of Šulgi"); MTAAC cites the name
        # as the month formula writes it (iti ezem-{d}šul-gi, iti šu-eš₅-ša).
        "month-names" => Rule.new(
          reason: "the Ur III month names: ePSD2 cites the full festival name",
          entries: {
            %w[Šesagku MN] => "Ezemšesagkud", %w[Ezemšulgir MN] => "Ezemšulgirak",
            %w[Eʾiti₆ MN] => "Eʾitudaš", %w[Ezemmekigal MN] => "Ezemmekiŋalak",
            %w[Ubigu MN] => "Ezemubiguk", %w[Nesag MN] => "Ezemnesaŋ",
            %w[Mašdagu MN] => "Ezemmaškugguk", %w[Maškugu MN] => "Ezemmaškugguk",
            %w[Ezemanna MN] => "Ezemanak", %w[Ezemninazu MN] => "Ezemninazuk",
            %w[Kisikininazu MN] => "Kisikininazuk", %w[Munugu MN] => "Ezemmunuguk",
            %w[Ezemdumuzi MN] => "Ezemdumuzida", %w[Ezemlisi MN] => "Ezemlisina",
            %w[Dumuzi MN] => "Dumuzid", %w[Lisi MN] => "Lisin",
            %w[Sigišubbagar MN] => "Sigušubaŋar", %w[Sigušubagar MN] => "Sigušubaŋar",
            %w[Sigišubgar MN] => "Sigušubaŋar", %w[Šekaragala MN] => "Šekaraŋala",
            %w[Šugargal MN] => "Šuŋargal", %w[Šuʾešša MN] => "Šueša", %w[Šeʾila MN] => "Ezemšeʾilak",
            %w[Šeʾilla MN] => "Ezemšeʾilak", %w[GANmaš MN] => "Burumaš", %w[Ganmaš MN] => "Burumaš",
            %w[Kirsiʾak MN] => "Kirisiʾak", %w[Gurabimumu MN] => "Gudrabimumu",
            %w[Amarayasi MN] => "Amaraʾasig"
          }
        ),
        # The ETCSRI-projected half cites the transliterated stem — sign
        # indices, hyphens and determinatives kept (arad₂, dub-sar,
        # urim₅{ki}, {d}šul-gi); ePSD2 cites the normalized word (arad,
        # dubsar, Urim, Šulgir).
        "etcsri-stems" => Rule.new(
          reason: "the ETCSRI half cites the transliterated stem, ePSD2 the normalized word",
          entries: {
            %w[arad₂ slave] => "arad", %w[dub-sar scribe] => "dubsar", %w[limmu₂ four] => "limmu",
            %w[an-ub-da quarter] => "anubda", %w[ensi₂ ruler] => "ensik", %w[gudu₄ priest] => "gudug",
            %w[dumu-munus daughter] => "dumumunus", %w[ra₂-gaba rider] => "ragaba",
            %w[nu-banda₃ overseer] => "nubanda", %w[aga₃-us₂ soldier] => "agaʾus",
            %w[geme₂ worker] => "geme", %w[šu-i barber] => "šuʾi", %w[ur-gir₁₅ dog] => "urgir",
            %w[di-kud judge] => "dikud", %w[kaš₄ runner] => "kaš", %w[gar₃-du soldier] => "gardu",
            %w[nu-{geš}kiri₆ gardener] => "nukirik", %w[ma₂-lah₅ sailor] => "malah", %w[u₃ and] => "u",
            %w[na-kab-tum stockyard?] => "nagabtum",
            %w[urim₅{ki} SN] => "Urim", %w[nibru{ki} SN] => "Nibru", %w[adab{ki} SN] => "Adab",
            %w[unug{ki} SN] => "Unug", %w[umma{ki} SN] => "Umma", %w[si-mu-ru-um{ki} SN] => "Simurrum",
            %w[ki-uri GN] => "Kiuri", %w[ki-en-gi GN] => "Kengir",
            %w[{d}šul-gi RN] => "Šulgir", %w[šul-gi RN] => "Šulgir", %w[{d}šu-{d}suen RN] => "Šusuen",
            %w[{d}i-bi₂-{d}suen RN] => "Ibbisuen", %w[{d}amar-{d}suen RN] => "Amarsuenak",
            %w[{d}šara₂ DN] => "Šara", %w[{d}nanna DN] => "Nanna", %w[{d}en-lil₂ DN] => "Enlil",
            %w[{d}meš₃-lam-ta-e₃-a DN] => "Meslamtaʾea"
          }
        ),
        # The rest: the same word under another ePSD2 citation spelling —
        # the GI sign read ki in Šimaški, ŠID read kas in niŋkas, GA read
        # gur in niŋgur, the verb "die" cited by its singular stem uš where
        # MTAAC cites the plural ug, the
        # Akkadian loan šakkanak for šagina, ePSD2's own normalizations of
        # a doubled or a glottal-stop spelling (ura, inu, Šueša), and the
        # royal name Ibbi-Suen written with a dot in MTAAC.
        "other-normalizations" => Rule.new(
          reason: "the same word under another ePSD2 citation spelling",
          entries: {
            %w[šimašgi sheep_designation] => "šimaški", %w[šimašigi sheep_designation] => "šimaški",
            %w[Šimašgi sheep_designation] => "šimaški", %w[sagi cup_bearer] => "šagia",
            %w[sagi cup-bearer] => "šagia", %w[šagina general] => "šakkanak", %w[urra loan] => "ura",
            %w[innu straw] => "inu", %w[kabkul water_installation] => "kabkud",
            %w[kikken miller] => "kinkin", %w[sadurra bottom] => "sadur", %w[gidua reed_fence] => "gidu",
            %w[gidua fence] => "gidu", %w[šuduʾa guarantee] => "šudua", %w[gurušta fattener] => "kurušda",
            %w[giridab driver] => "kiridab", %w[šandanak gardenner] => "santanak",
            %w[šandana gardener] => "santanak", %w[tukumbi if] => "tukum", %w[nigŠID account] => "niŋkas",
            %w[nigGA property] => "niŋgur", %w[ug die] => "uš",
            %w[Ibi.Suen RN] => "Ibbisuen", %w[Haʾia DN] => "Haia", %w[Nusku DN] => "Nuska",
            %w[Belatdarraban DN] => "Belatderaban", %w[Belatsuhner DN] => "Belatsuhnir",
            %w[Puzurišdagan SN] => "Puzrišdagan", %w[Puzurdagan SN] => "Puzrišdagan",
            %w[Gaʾeš SN] => "Gaeš", %w[Huhunuri SN] => "Huhnuri", %w[Simurum SN] => "Simurrum"
          }
        )
      }.freeze

      # [MTAAC lemma, sense] => Oracc citation form, over every rule.
      TABLE = RULES.each_with_object({}) do |(name, rule), table|
        rule.entries.each do |key, form|
          raise ArgumentError, "mtaac lemma crosswalk: #{key.inspect} listed twice (#{name})" if table.key?(key)

          table[key.freeze] = form.freeze
        end
      end.freeze

      # A guide word that is a bare number marks a name; its sense is then
      # the name class the MTAAC tag opens with (MN, PN, RN, DN, SN, GN).
      NAME_SENSE = /\A\d+\z/

      module_function

      # The sense a token's lemma is read in: its guide word, or for a name
      # the class its tag opens with.
      def sense(token)
        gloss = token["gw"].to_s
        gloss.match?(NAME_SENSE) ? token["xpos"].to_s.split(".").first.to_s : gloss
      end

      # The Oracc citation form for a token, or nil when the table has none.
      def oracc_form(token)
        lemma = token["lemma"]
        return nil if lemma.nil?

        TABLE[[lemma, sense(token)]]
      end

      # The token with the Oracc citation form as its lemma and MTAAC's own
      # kept under "lemma_mtaac"; unchanged when the table has no entry.
      def apply(token)
        form = oracc_form(token)
        return token if form.nil?

        token.merge("lemma" => form, "lemma_mtaac" => token["lemma"])
      end
    end
  end
end
