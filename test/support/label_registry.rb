# frozen_string_literal: true

# A small lect registry for the label tests (Query::RecordLabels, the
# tools' label fields, the pages' label strip): two families, a staged
# language whose parent is a reconstructed stage, an isolate, and a codemap
# row — the shapes the real registry carries (canonical/nabu-lects). The
# stage names are the real registry's, as of 2026-12-26: Akkadian's
# periods are named by period and dialect alone ("Old Babylonian"),
# Egyptian's latest stage is "Demotic", Greek's carry their language
# ("Koine Greek"), Bokmål's "Riksmål" is a name in its own right.
module LabelRegistry
  ANCHORS = {
    "ine" => { "name" => "Indo-European", "kind" => "family",
               "stages" => { "pro" => { "name" => "Proto-Indo-European", "mode" => "reconstructed" } } },
    "itc" => { "name" => "Italic", "kind" => "family", "parent" => "ine",
               "stages" => { "pro" => { "name" => "Proto-Italic", "mode" => "reconstructed" } } },
    "lat" => { "name" => "Latin", "parent" => "itc:pro",
               "stages" => { "cla" => { "name" => "Classical Latin", "band" => [-75, 200] } } },
    "grk" => { "name" => "Hellenic", "kind" => "family", "parent" => "ine" },
    "grc" => { "name" => "Ancient Greek", "parent" => "grk",
               "stages" => { "hom" => { "name" => "Epic (Homeric) Greek" },
                             "koi" => { "name" => "Koine Greek" } } },
    "nb" => { "name" => "Norwegian Bokmål", "parent" => "ine",
              "stages" => { "riks" => { "name" => "Riksmål" } } },
    "afa" => { "name" => "Afro-Asiatic", "kind" => "family" },
    "sem" => { "name" => "Semitic", "kind" => "family", "parent" => "afa",
               "stages" => { "pro" => { "name" => "Proto-Semitic", "mode" => "reconstructed" } } },
    "akk" => { "name" => "Akkadian", "parent" => "sem",
               "stages" => { "ob" => { "name" => "Old Babylonian Akkadian", "band" => [-1900, -1500] },
                             "na" => { "name" => "Neo-Assyrian" } } },
    "egy" => { "name" => "Egyptian", "parent" => "afa",
               "stages" => { "mid" => { "name" => "Middle Egyptian" }, "dem" => { "name" => "Demotic" } } },
    "sux" => { "name" => "Sumerian" }
  }.freeze
  CODEMAP = { "la" => "lat", "sem-pro" => "sem:pro" }.freeze

  module_function

  def lects
    Nabu::Lects.new(anchors: ANCHORS, codemap: CODEMAP)
  end
end
