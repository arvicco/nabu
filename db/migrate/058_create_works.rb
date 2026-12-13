# frozen_string_literal: true

# The work registry (Store::WorkRegistry): one work across the documents
# that hold it.
#
# - works: one row per work that two or more live documents hold. key is
#   the identifier the work is filed under (a CTS work "cts:tlg0012.tlg001",
#   a Tohoku number "toh:1-1", a Trismegistos text "tm:251193", a record
#   urn, or a declared key from config/works.yml); identifiers the JSON
#   array of every identifier its holdings carry; names the folded titles
#   and identifiers a query may name it by, one per line between newlines;
#   language the language of its editions; documents the holding count.
# - work_documents: one row per (work, document): role is edition,
#   witness, translation or excerpt; basis the identifier (or "declared")
#   that put the document there. A document is normally in one work; a
#   tablet that is an exemplar of a composition is also that
#   composition's witness.
#
# Derived: rebuilt wholesale by the builder pass (both rebuild flavors,
# builders:refresh, `rake builders:works`).
Sequel.migration do
  change do
    create_table(:works) do
      primary_key :id
      String :key, null: false, unique: true
      String :title
      String :language
      String :identifiers, text: true, null: false
      String :names, text: true, null: false
      Integer :documents, null: false
    end

    create_table(:work_documents) do
      Integer :work_id, null: false
      Integer :document_id, null: false
      String :role, null: false
      String :basis, null: false
      primary_key %i[work_id document_id]
      index :document_id
    end
  end
end
