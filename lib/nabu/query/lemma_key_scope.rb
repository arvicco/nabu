# frozen_string_literal: true

require "sequel"
require_relative "../normalize"
require_relative "language_aliases"

module Nabu
  module Query
    # Which languages a folded lemma key may answer for.
    #
    # Normalize.query_forms unions every fold a query could have been
    # indexed under. For a script some languages store TRANSCODED (Tibetan
    # → EWTS for xct/bod/otb, Devanagari → IAST for san, Cyrillic for
    # chu/orv/bul) the union carries a romanized key: ཆོས yields "chos".
    # That key is right for the languages whose index transcoded it, and
    # wrong for every other language that happens to fold to the same
    # Latin letters — a Latin "Chos", Old High German kiosan spelled
    # "chos". A lemma typed in Tibetan script means a Tibetan lemma.
    #
    # So each key carries its scope: the generic fold and the plain
    # per-language folds answer for any language (nil scope); a key that
    # only a script neutralization produced answers only for the languages
    # of that neutralization (and their alias codes). Query-side only — the
    # index folds are untouched, which is why this lives under query/ and
    # not in normalize.rb (the fold digest).
    module LemmaKeyScope
      module_function

      # { key => nil (any language) | [codes] } for +form+. A +language+
      # adds its own fold's key; the caller filters by it on top, so ཆོས
      # under --lang lat finds nothing rather than a Latin "Chos".
      def keys(form, language: nil)
        all = Nabu::Normalize.query_forms(form.to_s)
        all |= LanguageAliases.variants(language).map { |code| Nabu::Normalize.search_form(form.to_s, language: code) }
        all = all.map(&:strip).reject(&:empty?).uniq
        scoped = neutralized_keys(form)
        all.to_h { |key| [key, scoped.fetch(key, nil)] }
      end

      # The codes a scoped key set admits (nil when nothing is scoped).
      def languages(form, language: nil)
        codes = keys(form, language: language).values.compact.flatten.uniq
        codes.empty? ? nil : codes
      end

      # A Sequel condition over +lemma_column+ and +language_column+: rows
      # whose lemma is an unscoped key, or a scoped key in one of its
      # languages.
      def condition(form, language: nil, lemma_column: :lemma, language_column: :language)
        by_scope = keys(form, language: language).group_by { |_, scope| scope }
        clauses = by_scope.map do |scope, pairs|
          lemmas = { lemma_column => pairs.map(&:first) }
          scope ? Sequel.&(lemmas, { language_column => scope }) : lemmas
        end
        clauses.reduce { |left, right| Sequel.|(left, right) }
      end

      # The keys only a cross-script neutralization makes for +form+'s
      # script, each with the codes of the languages so neutralized.
      def neutralized_keys(form)
        src = Nabu::Normalize.nfc(form.to_s).downcase
        script = Nabu::Normalize.query_script(src)
        generic = Nabu::Normalize.fold_diacritics(src)
        plain = Nabu::Normalize::LANGUAGE_FOLDS.keys.reject do |code|
          Nabu::Normalize::SCRIPT_NEUTRALIZATIONS.key?(code)
        end
        plain_keys = [generic] | plain.map { |code| Nabu::Normalize::LANGUAGE_FOLDS[code].call(generic) }
        out = {}
        Nabu::Normalize::QUERY_NEUTRALIZATION_SCRIPTS.each do |code, scripts|
          next unless scripts.include?(script)

          key = neutralized_variant(src, code, script).strip
          next if key.empty? || plain_keys.include?(key)

          out[key] = out.fetch(key, []) | LanguageAliases.variants(code)
        end
        out
      end

      # The variant Normalize.query_forms makes for +code+ on a query in
      # its neutralized home script: neutralize, fold, then the code's own
      # fold where its query scope admits the script.
      def neutralized_variant(src, code, script)
        folded = Nabu::Normalize.fold_diacritics(Nabu::Normalize::SCRIPT_NEUTRALIZATIONS.fetch(code).call(src).first)
        extra = Nabu::Normalize::LANGUAGE_FOLDS[code]
        fold_scripts = Nabu::Normalize::QUERY_FOLD_SCRIPTS.fetch(code, [])
        extra && fold_scripts.include?(script) ? extra.call(folded) : folded
      end
    end
  end
end
