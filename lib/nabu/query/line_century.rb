# frozen_string_literal: true

require_relative "date_basis"
require_relative "../store/century_placement"

module Nabu
  module Query
    # The century a concordance or search line shows for its document:
    # the midpoint century of the document's primary dated row
    # (DateBasis.century), unless the count by century places the
    # document in no century (Store::CenturyPlacement: one of the
    # +unplaced+ ids, or the row too wide) — then UNPLACED, so a line
    # never puts in a century a document the count places in none.
    #
    # Kept apart from DateBasis on purpose: query/date_basis.rb is part of
    # the code the prepared strata and the link stamps are stamped with
    # (Store::PassageStrata::CODE_FILES, LinkStamps), so an edit there
    # stales both and sends `export passages --stratum` to its slow path.
    # The +unplaced+ ids are read once per caller (one set-wise read,
    # Store::CenturyPlacement.unplaced_ids), never per row.
    module LineCentury
      module_function

      # The century key of one line (nil when neither bound is held).
      def of(not_before, not_after, document_id:, unplaced:)
        return nil if not_before.nil? && not_after.nil?
        if unplaced.include?(document_id) || Store::CenturyPlacement.too_wide?(not_before, not_after)
          return Store::CenturyPlacement::UNPLACED
        end

        DateBasis.century(not_before, not_after)
      end

      # The label of a key (nil stays nil: undated).
      def label(index) = index && Store::CenturyPlacement.label(index)
    end
  end
end
