# frozen_string_literal: true

module Nabu
  # The reader's commands, named once. bin/nabu boots them without the
  # adapter tree (Nabu::CLI.reader_command?), and the gate's scenario runner
  # (Nabu::Ops::ScenarioRun) runs them against the live library: both read
  # this list, so a new reader command reaches both by one line here. A
  # reader command reads the catalogue and never writes; one carrying a
  # writing flag (WRITING_FLAGS) is no longer a reader's and boots the
  # whole library.
  module ReaderCommands
    NAMES = %w[
      align axis char cite clarify cognates collocates concord define entity etym freq help info keywords kind
      language lemma links list parallels person place rerun search sense show signs tree version vocab
    ].freeze
    WRITING_FLAGS = /\A--(?:batch|restart|export|dry-run|workers)/
  end
end
