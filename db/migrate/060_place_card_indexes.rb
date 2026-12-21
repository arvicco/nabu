# frozen_string_literal: true

# The place card's holdings lanes read indexes, never the documents table.
#
# `nabu place NAME` counts three lanes (Query::Place): documents whose
# captured Pleiades id ($.place.pleiades in metadata_json) is the place's,
# id-less documents whose captured findspot text mentions the name (the
# unlinked tail), and documents whose axis place_ref cites the place. The
# first two evaluated json_extract over every document's metadata (1.85 GB
# on the live catalog, 2026-12-20: 6 s warm, 14 s on a first call), the
# third walked every document source by source.
#
# Three partial indexes, each holding only the rows that carry place data:
#
# - documents_place_pleiades_index: the captured id (107,869 of 3.7 M
#   documents) — the holdings lane becomes one B-tree search;
# - documents_findspot_text_index: the four lowercased findspot texts of the
#   id-less documents that carry any (782,073) plus source_id and withdrawn —
#   the unlinked tail's substring match reads this index instead of every
#   document's metadata (a substring cannot seek, so it stays a scan, over
#   the narrow index: 0.2 s);
# - document_axes_place_ref_index: (place_ref, document_id) over the rows
#   carrying a place_ref (806,307 of 3.4 M), covering the axis lane's
#   prefilter.
#
# The expressions are written exactly as the card's queries state them
# (Query::Place#json_field): SQLite uses an expression index only for an
# identical expression, and a partial index only when the query repeats its
# WHERE terms. Indexes are derived: every rebuild re-creates them with the
# schema.
Sequel.migration do
  up do
    pleiades = "json_extract(metadata_json, '$.place.pleiades')"
    texts = ["$.place.ancient", "$.place.modern", "$.place.settlement", "$.findspot"]
            .map { |path| "json_extract(metadata_json, '#{path}')" }
    run "CREATE INDEX documents_place_pleiades_index ON documents (#{pleiades}) WHERE #{pleiades} IS NOT NULL"
    run "CREATE INDEX documents_findspot_text_index ON documents " \
        "(#{texts.map { |text| "lower(#{text})" }.join(', ')}, source_id, withdrawn) " \
        "WHERE #{pleiades} IS NULL AND (#{texts.map { |text| "#{text} IS NOT NULL" }.join(' OR ')})"
    run "CREATE INDEX document_axes_place_ref_index ON document_axes (place_ref, document_id) " \
        "WHERE place_ref IS NOT NULL"
  end

  down do
    run "DROP INDEX IF EXISTS document_axes_place_ref_index"
    run "DROP INDEX IF EXISTS documents_findspot_text_index"
    run "DROP INDEX IF EXISTS documents_place_pleiades_index"
  end
end
