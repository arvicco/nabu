# frozen_string_literal: true

require "thor"
require_relative "../query/language_stage"

module Nabu
  # The command line's one gate for a stage typed in a language option
  # (`--lang lat:med`): the commands that filter by stage take it
  # (HONOURED — search and the concordance, which apply it as the lect
  # filter's rule); every other command with a language option refuses it
  # with a sentence before it reads anything, so a stage is never read as
  # the bare language in silence. Included in every Thor class that has a
  # command taking --lang.
  module LanguageStageGuard
    # The commands whose language option takes a stage, by Thor class.
    # const: the honouring readers, named one by one — code, not corpus
    HONOURED = { "Nabu::CLI" => %w[search concord] }.freeze

    def invoke_command(command, *args)
      lang = options && options[:lang]
      if Query::LanguageStage.staged?(lang) && !HONOURED.fetch(self.class.name, []).include?(command.name)
        raise Thor::Error, "#{command.name}: #{Query::LanguageStage.refusal(lang)}"
      end

      super
    end
  end
end
