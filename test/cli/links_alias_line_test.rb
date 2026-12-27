# frozen_string_literal: true

require "test_helper"

# A links edge read through a declared id mapping (Nabu::LinkAliases)
# prints the held document and names the uid the journal keeps.
class LinksAliasLineCliTest < Minitest::Test
  def edge(urn:, via: nil, relation: nil, title: "The Sūtra of the Wheel of Dharma", language: "xct")
    Nabu::Query::Links::Edge.new(direction: :out, urn: urn, title: title, language: language,
                                 license_class: "attribution", score: nil,
                                 detail: "parallels sn56.11 ↔ ~d337#sa275a6-#sa277a4", run_id: 1,
                                 mined_at: nil, via: via, relation: relation)
  end

  def line(edge)
    Nabu::CLI.new.send(:format_link_edge, edge, "reference")
  end

  def test_a_same_text_mapping_names_the_held_document_and_the_uid
    text = line(edge(urn: "urn:nabu:derge-kangyur:toh337", via: "urn:nabu:suttacentral:d337", relation: :same))

    assert text.start_with?("→ urn:nabu:derge-kangyur:toh337 — The Sūtra of the Wheel of Dharma [xct] " \
                            "(= suttacentral d337)"), text
    refute_includes text, "not in catalog"
  end

  def test_a_within_mapping_says_the_uid_stands_inside_the_held_text
    text = line(edge(urn: "urn:nabu:cbeta:T01n0026", via: "urn:nabu:suttacentral:ma204", relation: :within,
                     title: "中阿含經", language: "lzh"))

    assert_includes text, "→ urn:nabu:cbeta:T01n0026 — 中阿含經 [lzh] (suttacentral ma204 stands within it)"
  end

  def test_an_edge_read_as_written_is_unchanged
    assert_equal "→ urn:nabu:suttacentral:d31 (not in catalog)  parallels sn56.11 ↔ ~d337#sa275a6-#sa277a4",
                 line(edge(urn: "urn:nabu:suttacentral:d31", title: nil, language: nil))
  end
end
