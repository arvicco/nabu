# frozen_string_literal: true

require "test_helper"

# Nabu::PlaceRoles — the role lanes of the timeline, named for every
# renderer that prints a place.
class PlaceRolesTest < Minitest::Test
  def test_the_roster_is_every_role_lane_the_timeline_writes
    assert_equal Nabu::Store::TimelineBuilder.role_axis_sources.sort, Nabu::PlaceRoles.axis_sources.sort
  end

  def test_a_role_row_is_labelled_and_a_main_row_is_not
    assert_equal "destination", Nabu::PlaceRoles.role("pgp-geniza-destination")
    assert_equal "Jerusalem (destination)", Nabu::PlaceRoles.labelled("Jerusalem", "pgp-geniza-destination")
    assert_equal "Nineveh (the sender's place)", Nabu::PlaceRoles.labelled("Nineveh", "oracc-sender")
    assert_equal "Hamburg (where received)", Nabu::PlaceRoles.labelled("Hamburg", "socinian-letters-received")
    assert_equal "Fustat", Nabu::PlaceRoles.labelled("Fustat", "pgp-geniza")
    assert_nil Nabu::PlaceRoles.role("pgp-geniza")
    assert_nil Nabu::PlaceRoles.labelled(nil, "oracc-sender")
  end
end
