# frozen_string_literal: true

# The content digest of every file the derivation fingerprint digests,
# taken when a full rebuild starts (Ops::StampTouch#content_digest). A
# resume compares it with the code on disk now: a change inside the
# digest would mix two versions of the derivation and refuses; a change
# outside it (the tail, the command, documentation) does not. Working-tree
# content, never the commit, so an uncommitted edit is judged the same
# way. NULL on rows written before it: those fall back to the commit.
Sequel.migration do
  change do
    alter_table(:rebuild_runs) do
      add_column :code_digest, String
    end
  end
end
