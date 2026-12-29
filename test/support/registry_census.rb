# frozen_string_literal: true

module Nabu
  module TestSupport
    # The nabu-lects registry census, as pinned by the CURRENT fixture cut
    # (test/fixtures/nabu-lects/ — see its README for the cut's commit and
    # hashes). These are era-bound census claims, not invariants: every
    # registry fixture re-cut moves them, and every test that asserts a
    # census figure MUST read it from here, so a re-cut is a one-line
    # advance instead of a hunt across assertion literals (the P152
    # consolidation; the 2026-10-30 third cut broke nine assertions in
    # four files by moving 272 → 284; the 2026-11-02 fourth cut moved it to
    # 312; the 2026-11-04 fifth cut to 317; the 2026-11-12 sixth cut to 323;
    # the 2026-11-13 seventh cut carried the merged nl early-modern stage,
    # 172 stages → 173; the same day's eighth cut carried the big sitting
    # (PR #48): 323 → 349 anchors, 173 → 178 stages, 238 → 265 codemap;
    # the 2026-11-16 ninth cut carried the jv~java row repair (PR #49),
    # 265 → 264 codemap; the 2026-11-17 tenth cut carried the Hebrew-wave
    # package (PR #50): 349 → 351 anchors — jrb, smp; the 2026-11-22
    # eleventh cut added only the roro scripts-table row, census unmoved;
    # the 2026-11-27 twelfth cut carried the Middle English periods and the
    # treebank stages: 178 → 184 stages; the 2026-11-28 thirteenth cut
    # carried the Turkic package — trk-kip, trk-kcu, qwm, kdr, zkh and the
    # ota:old stage with its trk-oat codemap row: 351 → 356 anchors,
    # 184 → 185 stages, 264 → 265 codemap; the 2026-11-30 fourteenth cut
    # carried the oldest Germanic package — goh:late, ang:o1–o4 and the Old
    # High German and Old English dialects: 185 → 190 stages, 33 → 44
    # varieties; the same day's fifteenth cut carried the four Coptic
    # dialects — fay, akh, lyc, oxy: 44 → 48 varieties, 265 → 271 codemap;
    # the 2026-12-12 sixteenth cut carried the Nordic and Norwegian waves,
    # the Mayan nodes, Manx and the birchbark pair — fao, nb, nn, myn, emy,
    # myn-chl, kek, gv, krl, orv/novg: 356 → 365 anchors, 190 → 196 stages,
    # 48 → 49 varieties, 271 → 276 codemap; the same day's seventeenth cut
    # carried the Wiktionary-dictionary wave — azc, azc-nah, nci, cel-bry,
    # sk, their pro/old stages and the san/bhs register: 365 → 370 anchors,
    # 196 → 200 stages, 49 → 50 varieties, 276 → 296 codemap; the
    # 2026-12-20 eighteenth cut carried the Palaeohispanic, Vasconic and
    # Burmese nodes and the alias wave — xib, txr, xce, xls, euq, xaq,
    # tbq-lob, tbq-brm, my, the euq:pro and tbq-lob:pro stages: 370 → 379
    # anchors, 200 → 202 stages, 296 → 312 codemap; the 2026-12-23
    # nineteenth cut carried Tigrinya and Tigre, the Hittite, Old Aramaic and
    # Old Serbian stages and the Manichaean Middle Persian variety — tir,
    # tig, hit:old/mid/neo, arc:old, sr:old, pal/man: 379 → 381 anchors,
    # 202 → 207 stages, 50 → 51 varieties, 312 → 320 codemap; the same
    # day's twentieth cut carried the Uralic branch-grain package and the
    # missing rungs of staged ladders — Classical Gaelic, Middle Newar,
    # Pazand, the Uralic anchors and varieties, the Finnish, Estonian and
    # Hungarian stages and eleven more ladder rungs: 381 → 453 anchors,
    # 207 → 232 stages, 51 → 66 varieties, 320 → 348 codemap; the same
    # day's twenty-first cut carried the Baltic German variety de/balt and
    # its de-bal codemap row: 66 → 67 varieties, 348 → 349 codemap; the
    # 2026-12-24 twenty-second cut carried the held-codes package — Late
    # Cornish, Turkish, the Lechitic remnants, Koryak, the Nivkh dialects,
    # four proto stages, Algic, Warao and the northern Peru families and
    # isolates: 453 → 504 anchors, 232 → 239 stages, 67 → 70 varieties,
    # 349 → 360 codemap; the 2026-12-25 twenty-third cut carried the
    # kanbun and Czech-recension varieties, the Old Khmer stages, Gāndhārī,
    # the two Bavarian varieties, the Turkish Garshuni codemap rows and the
    # Old/Middle French seam at 1330: 504 → 505 anchors, 239 → 241 stages,
    # 70 → 74 varieties, 360 → 362 codemap; the same day's twenty-fourth
    # cut carried the whole ladders of the colonial American, Punic,
    # Libyan, Venetian and Burmese texts — Quechua, K'iche', Kaqchikel,
    # Yucatec, Punic stages, Berber and Numidian, Venetian, the Burmese
    # bands, Guaraní, Nheengatu and the Língua Geral rungs: 505 → 516
    # anchors, 241 → 252 stages, 74 → 75 varieties, 362 → 367 codemap; the
    # 2026-12-26 twenty-fifth cut carried twelve reconstruction nodes for the
    # Wiktionary proto shelves and the ladders of Portuguese, Aramaic, Mon,
    # Odia, Tagalog, Dhivehi and Cherokee: 516 → 531 anchors, 252 → 274
    # stages, 367 → 389 codemap; the same day's twenty-sixth cut carried
    # Mozarabic, Lydian, Gaulish, Canaanite with Ammonite, Old South
    # Arabian, Zhang-Zhung and the Phrygian stages, and re-parented the
    # Canaanite, Sabaic and Gaulish anchors and Sanskrit: 531 → 538
    # anchors, 274 → 277 stages, 389 → 390 codemap; the 2026-12-27
    # twenty-seventh cut added Neo-Mandaic: 538 → 539 anchors; the 2026-12-28
    # twenty-eighth cut carried thirty reconstruction stages with the family
    # anchors they needed, the Jain variety of Māhārāṣṭrī, bands on the
    # Hittite stages and notes on the Egyptian ladder: 539 → 562 anchors,
    # 277 → 307 stages, 75 → 76 varieties, 390 → 428 codemap; the same
    # day's twenty-ninth cut added the codemap row ukr → uk: 428 → 429; the
    # same day's thirtieth cut turned Classical Telugu from the stage te:cls
    # into the register variety te/cls and added Second Temple Hebrew
    # heb:sec and Law French xno:law: 307 → 308 stages, 76 → 77 varieties).
    module RegistryCensus
      ANCHORS = 562
      STAGES = 308
      VARIETIES = 77
      CODEMAP_ROWS = 429

      # The one-line census rendering shared by status/list surfaces.
      LINE = [
        "#{ANCHORS} anchors", "#{STAGES} stages",
        "#{VARIETIES} varieties", "#{CODEMAP_ROWS} codemap rows"
      ].join(" · ").freeze
    end
  end
end
