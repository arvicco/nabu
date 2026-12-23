# frozen_string_literal: true

# The license-override passage counts on source_stats: per source, the live
# passages of its live license-overridden documents, split by (override
# class, passage language), as sorted JSON triples
# [[class, language-or-null, count], ...]. The status readers moved each
# overridden document's passages from the source's class to its override
# class by walking those passages at read time; written when a few thousand
# documents carried an override, that walk read millions of passage rows
# per call once over a million did. Stored here, the correction is a sum
# over a few dozen rows.
#
# NULL means "not derived yet" (an empty set is "[]"): the column is added
# EMPTY — an O(1) schema edit on a populated catalog — and readers keep the
# live correction for any source whose row is still NULL. The loader
# maintains a filled row incrementally and leaves a NULL one alone; the
# wholesale derivation (both rebuild flavours) and the one-off builder pass
# (`rake builders:override_passages`) fill it.
Sequel.migration do
  change do
    alter_table(:source_stats) do
      add_column :license_override_passages_json, String, null: true
    end
  end
end
