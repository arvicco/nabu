# frozen_string_literal: true

require_relative "lexibank_cldf"

module Nabu
  module Adapters
    # The lexibank-cldf intake for language isolates — two CC BY 4.0
    # lexibank CLDF Wordlists with cognate tables, declarations over the
    # shared family (LexibankCldf + LexibankCldfParser) like the earlier
    # waves (lexibank_datasets.rb). Licenses read at fixture time
    # (2026-12-23) from each repository's README ("This dataset is licensed
    # under a CC-BY-4.0 license") and LICENSE (the CC BY 4.0 legal code,
    # "Attribution 4.0 International") → attribution.
    #
    # Both have tagged releases on GitHub but no Zenodo record reachable at
    # intake, so each is fetched as GitHub's commit-addressed archive of
    # its latest tag's commit (the CommitArchive arm), sha256-pinned — two
    # downloads byte-identical at pin time. A later tag is a deliberate
    # re-pin: re-cut the fixture, re-read the README.
    #
    # One isolate dataset of the lexibank census is NOT here: aaleykusunda
    # (Aaley & Bodt 2020, Kusunda, CC BY 4.0) ships no CognateTable — no
    # cognates.csv in v2.1, the forms.csv Cognacy column empty — so the
    # family's one-entry-per-set seam has nothing to mint (the
    # mixezoqueanvoices precedent). Its two speakers and its tentative
    # ProtoKusunda row are a wordlist, not cognate sets.

    # Lee & Hasegawa 2013 (from Hattori 1964) — 19 Ainu dialects (13 of
    # Hokkaido, 6 of Sakhalin) × 199 concepts, 3,980 forms, 3,769 expert
    # judgments in 349 cognate sets. No reconstructions: the concept heads
    # each set. Recorded by Hattori and Chiri in the 1950s (Hattori 1964,
    # An Ainu Dialect Dictionary).
    #
    # Languages: the Hokkaido rows carry ISO ain and pass through; the
    # Sakhalin rows carry only Glottocode sakh1245, so the varieties map
    # sends them to ain-sak — the Wiktionary code the lect registry's
    # codemap resolves onto its Sakhalin Ainu variety (ain/sak).
    #
    # Upstream reconciliation (README: 19 varieties, 199 concepts, 3,980
    # lexemes, 3,769 cognates in 349 sets). Full dry parse at the pin:
    # 349 entries, 3,769 reflex rows; 211 forms sit in no set and mint
    # nothing (counted); raw/ (the Hattori–Chiri spreadsheet) rejected.
    class Leeainu < LexibankCldf
      DATASET = Dataset.new(
        slug: "leeainu",
        name: "Lee & Hasegawa 2013 Ainu dialect cognate sets (lexibank/leeainu CLDF v1.2)",
        title: "Lee & Hasegawa 2013 — Ainu dialect cognate sets (Hattori 1964)",
        label: "Lee & Hasegawa 2013",
        language: "ain",
        license: "CC BY 4.0 (README verbatim: \"This dataset is licensed under a CC-BY-4.0 license\"; " \
                 "LICENSE (Attribution 4.0 International) agrees; cite Lee & Hasegawa 2013, Evolution " \
                 "of the Ainu Language in Space and Time, PLOS ONE 8(4): e62243, and Hattori 1964, " \
                 "An Ainu Dialect Dictionary)",
        upstream_url: "https://github.com/lexibank/leeainu",
        release: LexibankCldf::CommitArchive.new(
          repo_url: "https://github.com/lexibank/leeainu",
          commit: "6f11257c804e0cb412696c141000b82324d3b6a2", # tag v1.2, 2025-01-05
          sha256: "e889b45fbeb8f32d9d4cbbb1ed85774129147578ce3aa2fb77ed1b63b4c1ede4"
        ),
        varieties: %w[ochiho tarantomari maoka shiraura raichishka nairo].to_h { |id| [id, "ain-sak"] },
        rejected_grains: { "raw" => "upstream's source spreadsheet (Hattori and Chiri's dialect table)" }
      )
    end

    # NorthPeruLex (Blum, Barrientos, Zariquiey & List) — 35 varieties of
    # northern Peru and its neighbours × 200 concepts, 4,986 forms, 3,660
    # cognate sets (2,905 of them single-member). Ten families and isolates:
    # Arawakan, Boran, Cahuapanan, Chicham, Huitotoan, Peba-Yagua,
    # Ticuna-Yuri, Zaparoan, and the isolates Urarina, Omurano, Tequiraca
    # (Aewa), Hibito-Cholon, Waorani, Candoshi-Shapra, Muniche, Taushiro
    # and Canichana. One reconstructed row, Proto-Bora-Muinane (no Is_Proto
    # column upstream — declared), heads its sets.
    #
    # Languages: ISO 639-3 codes pass through bare where upstream gives
    # them (29 of 35); the six rows that carry only a Glottocode take the
    # registry nodes minted for them on 2026-12-24 (the varieties map
    # below: Coeruna sai-coe, Andoquero sai-and, Hibito hib, Peba sai-peb,
    # Juri sai-yri, and Proto-Bora-Muinane sai-bor-pro → sai-bor:pro).
    # The dictionary language stays sai (ISO 639-5, South American Indian
    # languages), declared coarse: the registry declines to mint it, a
    # geographic collection and not a clade.
    #
    # Upstream reconciliation (README: 35 varieties, 200 concepts, 4,986
    # lexemes, 4,986 cognates in 3,660 sets). Full dry parse at the pin:
    # 3,660 entries, 4,833 reflex rows — 153 of the 156 Proto-Bora-Muinane
    # forms head their sets (3 sit as a second proto member beside a head),
    # so 4,833 + 153 = the 4,986 judgments; raw/ (the source table) and
    # analysis/ (the sound-correspondence study's scripts and tables)
    # rejected.
    class Northperulex < LexibankCldf
      DATASET = Dataset.new(
        slug: "northperulex",
        name: "NorthPeruLex — lexical data for the languages of northern Peru (lexibank/northperulex CLDF v1.1)",
        title: "NorthPeruLex — cognate sets of northern Peru's families and isolates",
        label: "NorthPeruLex",
        language: "sai",
        license: "CC BY 4.0 (README verbatim: \"This dataset is licensed under a CC-BY-4.0 license\"; " \
                 "LICENSE (Attribution 4.0 International) agrees; cite Blum, Barrientos, Zariquiey " \
                 "& List, NorthPeruLex, the lexibank CLDF dataset)",
        upstream_url: "https://github.com/lexibank/northperulex",
        release: LexibankCldf::CommitArchive.new(
          repo_url: "https://github.com/lexibank/northperulex",
          commit: "a7e45586bb8195ef30958eb2c39c80cffecd0243", # tag v1.1, 2026-06-22
          sha256: "e3d61805b68f52138cb10af1c60a62d3ec736b48652de3f189974ed1cd987054"
        ),
        proto_varieties: ["Proto-Bora-Muinane"],
        # The six Glottocode-only varieties on the registry nodes minted for
        # them (nabu-lects, 2026-12-24); the rest ride their ISO codes.
        varieties: {
          "Proto-Bora-Muinane" => "sai-bor-pro", "Coeruna" => "sai-coe", "MiranhaCarapana-Tapuya" => "sai-and",
          "Chibito" => "hib", "Pebas" => "sai-peb", "Juri" => "sai-yri"
        },
        rejected_grains: {
          "raw" => "upstream's source table",
          "analysis" => "the sound-correspondence study's scripts and derived tables"
        }
      )
    end
  end
end
