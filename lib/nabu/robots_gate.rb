# frozen_string_literal: true

module Nabu
  # A call that does nothing, kept for one caller. The library reads no
  # robots file and refuses no path on its account (architecture §8). The
  # gate that did is gone; this method stays because
  # adapters/wiktextract.rb still names it, and an edit to that file moves
  # the derivation stamp of every Wiktionary shelf (each shelf's parser
  # closure holds it) — a replay bought for a deleted line. The call leaves
  # with the next change that edits wiktextract.rb for a reason of its own.
  module RobotsGate
    def self.check!(_url, **) = nil
  end
end
