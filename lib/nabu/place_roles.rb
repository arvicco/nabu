# frozen_string_literal: true

module Nabu
  # The ROLE places of the timeline: place-only axis rows naming a place
  # in ANOTHER role than the document's main row (the SAA letters' sender
  # place, a letter's receiving place, a Geniza document's destination).
  # Each lane writes its rows under its own axis_source
  # (Store::TimelineBuilder.role_axis_sources is this table's key list),
  # and every renderer that prints a place reads the role from here, so a
  # role place is never shown as if it were where the text was written or
  # found.
  #
  # +role+ is the record's word (the tool records' place_role); +label+
  # the words a reader sees beside the place ("Jerusalem (destination)").
  module PlaceRoles
    # const: the roster of role lanes, one per role axis_source the timeline writes
    BY_AXIS_SOURCE = {
      "oracc-sender" => "sender",
      "pgp-geniza-destination" => "destination",
      "socinian-letters-received" => "received"
    }.freeze

    LABELS = {
      "sender" => "the sender's place",
      "destination" => "destination",
      "received" => "where received"
    }.freeze

    module_function

    def axis_sources = BY_AXIS_SOURCE.keys

    # The role of a row written under +axis_source+, or nil for a main row.
    def role(axis_source) = BY_AXIS_SOURCE[axis_source.to_s]

    def label(role) = role && LABELS.fetch(role)

    def role?(axis_source) = BY_AXIS_SOURCE.key?(axis_source.to_s)

    # +name+ with its role beside it when the row is a role row; the name
    # alone for a main row (nil stays nil).
    def labelled(name, axis_source)
      role = role(axis_source)
      return name if name.nil? || role.nil?

      "#{name} (#{label(role)})"
    end
  end
end
