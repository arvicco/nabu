# frozen_string_literal: true

require_relative "../store/lemma_forms"

module Nabu
  module Query
    # The form-keyed index on the lemma surface-form table
    # (Store::LemmaForms: per folded lemma its folded spellings with passage
    # counts). That table's primary key leads with the lemma, so the reverse
    # question — which lemmas does this spelling belong to? (`nabu lemma
    # tulit` → fero) — would walk all of it. A covering secondary index
    # (form, lemma, [language,] count) makes it one range per spelling.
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
    #
    # == Per language
    #
    # A table keyed by language (Store::LemmaForms.language_keyed?) gets
    # the language in the index too, and #lemmas_of counts a spelling in
    # the languages asked. A table built before the key answers for every
    # language whatever is asked; #per_language? tells the caller which.
    module LemmaFormIndex
      NAME = :lemma_forms_form_index
      COLUMNS = %i[form_folded lemma_folded passage_count].freeze
      KEYED_COLUMNS = %i[form_folded lemma_folded language passage_count].freeze
      BUILD_COMMAND = "bundle exec rake index:lemma_form_index"

      module_function

      def present?(fulltext)
        Store::LemmaForms.available?(fulltext) && fulltext.indexes(Store::LemmaForms::TABLE).key?(NAME)
      end

      # Whether #lemmas_of can count in one language.
      def per_language?(fulltext) = Store::LemmaForms.language_keyed?(fulltext)

      # :built, :present (nothing to do) or :no_table.
      def ensure!(fulltext)
        return :no_table unless Store::LemmaForms.available?(fulltext)
        return :present if present?(fulltext)

        fulltext.add_index(Store::LemmaForms::TABLE, per_language?(fulltext) ? KEYED_COLUMNS : COLUMNS, name: NAME)
        :built
      end

      # The lemmas whose attestations carry any of the folded +forms+:
      # [[lemma_folded, passages], …], most-attested first (ties by lemma);
      # +languages+, on a language-keyed table, counts only those
      # languages' rows. Callers check #present? first.
      def lemmas_of(fulltext, forms, languages: nil)
        dataset = fulltext[Store::LemmaForms::TABLE].where(form_folded: forms)
        dataset = dataset.where(language: languages) if languages && per_language?(fulltext)
        dataset.group(:lemma_folded)
               .select(:lemma_folded, Sequel.function(:sum, :passage_count).as(:n))
               .order(Sequel.desc(:n), :lemma_folded)
               .map { |row| [row.fetch(:lemma_folded), row.fetch(:n)] }
      end
    end
  end
end
