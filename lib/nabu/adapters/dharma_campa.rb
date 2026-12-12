# frozen_string_literal: true

require_relative "dharma_base"

module Nabu
  module Adapters
    # DHARMA Campā (P92-2): the corpus of the inscriptions of Campā —
    # ~121 editions of Old Cham and Sanskrit epigraphy from the Cham
    # polities of coastal Vietnam; absorbs and supersedes the ISAW–EFEO
    # CIC corpus (repo description records the reuse). Old Cham's Đông Yên
    # Châu inscription is the oldest attested Austronesian text anywhere.
    #
    # Upstream count reconciliation (2026-12-12): xml/ holds 123 files =
    # 122 DHARMA_ editions (all parse) + BROUILLON-LISTE.xml, skipped by
    # the DHARMA_ prefix rule — a "draft list" whose header is the
    # unfilled TEI template (title "Title") and whose body is one
    # listPlace entry (PLC02000, Snāṁ Chlok): a place-authority scrap,
    # not an inscription.
    class DharmaCampa < DharmaBase
      SLUG = "dharma-campa"
      NAME = "DHARMA Campā inscriptions (Old Cham epigraphy)"
      CREDIT_CORPUS = "Corpus of the Inscriptions of Campā"
      REPO_URL = "https://github.com/erc-dharma/tfc-campa-epigraphy"
      XML_DIR = "xml"

      LANGUAGES = %w[ocm-Latn san-Latn].freeze
    end
  end
end
