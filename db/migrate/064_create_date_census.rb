# frozen_string_literal: true

# The chronological census rollup: one row per (source, century) written
# by Store::DateCensus — the dated live documents of that source whose
# earliest bound falls in that century, and how many of them span more
# than one century. `nabu list --by-date` and the site's dates page read
# these few thousand rows instead of enveloping millions of axis rows per
# call. Derived: written wholesale behind the timeline builder (both
# rebuild flavours, builders:refresh), per source after a sync. Created
# EMPTY — cheap on an existing catalog; readers fall back to the live
# tally until the next rebuild fills it.
Sequel.migration do
  change do
    create_table(:date_census) do
      foreign_key :source_id, :sources, null: false
      Integer :century, null: false
      Integer :documents, null: false
      Integer :multi_century, null: false
      index %i[source_id century], unique: true
    end
  end
end
