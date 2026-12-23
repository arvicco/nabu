# frozen_string_literal: true

require_relative "../store/lemma_forms"

module Nabu
  module Query
    # The form-keyed index on the lemma surface-form table
    # (Store::LemmaForms: per folded lemma its folded spellings with passage
    # counts). That table's primary key leads with the lemma, so the reverse
    # question — which lemmas does this spelling belong to? (`nabu lemma
    # tulit` → fero) — would walk all of it. A covering secondary index
    # (form, lemma, count) makes it one range per spelling.
    #
    # == Why it lives here and not in store/lemma_forms.rb
    #
    # The table's derivation is fulltext-index core (DerivationFingerprint
    # INDEX_FILES): an edit there re-derives the whole fulltext index at the
    # next incremental rebuild. The index shapes no row — it is a read
    # path — so it is kept with its reader (query/ is outside every
    # fingerprint) and ensured at the points that (re)create the table:
    # the rebuild close (Ops::RebuildEntry.lemma_form_index!) and `nabu
    # index maintain` (whose stale recompute drops and re-derives the
    # table). A fulltext file built before it gains it through
    # `rake index:lemma_form_index` (one sorted pass, about 3 s on the
    # 4.8-million-row table). SQLite maintains it on every incremental
    # upsert. Without it the reader answers with the build hint, never a
    # walk of the table.
    module LemmaFormIndex
      NAME = :lemma_forms_form_index
      COLUMNS = %i[form_folded lemma_folded passage_count].freeze
      BUILD_COMMAND = "bundle exec rake index:lemma_form_index"

      module_function

      def present?(fulltext)
        Store::LemmaForms.available?(fulltext) && fulltext.indexes(Store::LemmaForms::TABLE).key?(NAME)
      end

      # :built, :present (nothing to do) or :no_table.
      def ensure!(fulltext)
        return :no_table unless Store::LemmaForms.available?(fulltext)
        return :present if present?(fulltext)

        fulltext.add_index(Store::LemmaForms::TABLE, COLUMNS, name: NAME)
        :built
      end

      # The lemmas whose attestations carry any of the folded +forms+:
      # [[lemma_folded, passages], …], most-attested first (ties by lemma).
      # Callers check #present? first.
      def lemmas_of(fulltext, forms)
        fulltext[Store::LemmaForms::TABLE].where(form_folded: forms)
                                          .group(:lemma_folded)
                                          .select(:lemma_folded, Sequel.function(:sum, :passage_count).as(:n))
                                          .order(Sequel.desc(:n), :lemma_folded)
                                          .map { |row| [row.fetch(:lemma_folded), row.fetch(:n)] }
      end
    end
  end
end
