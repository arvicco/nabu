# frozen_string_literal: true

module Nabu
  module Store
    # A Sequel dataset's rows streamed as plain arrays, columns in the
    # dataset's select order. For a hot read of a few hundred thousand
    # narrow rows, where building a hash per row is the cost: the
    # sign-coverage candidate read spent about 0.4 s of its 0.9 s on the
    # hashes (2026-12-28). The SQL is the dataset's own; breaking out of
    # the block closes the statement.
    module ArrayRows
      module_function

      def each(dataset, &)
        dataset.db.synchronize { |conn| conn.execute(dataset.sql, &) }
      end
    end
  end
end
