# frozen_string_literal: true

module Nabu
  # The public-surface hygiene rules (owner rules 2026-08-30, 2026-11-03,
  # 2026-11-12), in ONE place: test/public_hygiene_test.rb scans every
  # tracked file with them, and every generator that projects untracked
  # working prose into a tracked file (Ops::SourceDescriptions) refuses
  # text they match, so nothing unclean can reach the public tree.
  #
  # Each entry: [pattern, plain-language reason]. Some patterns are spelled
  # with escapes or character classes so this file does not match itself
  # (the guard scans lib/ too).
  module PublicHygiene
    FORBIDDEN = [
      [Regexp.new([0x2116].pack("U")), "the numero sign only ever marks an internal register/thread id — " \
                                       "use the ruling date or grantor+date provenance instead"],
      # Short Wikidata QIDs collide with the queue-id shape (London is a
      # two-digit Wikidata item, live in the tree since the imprint-towns
      # mint) — a Q-token in an explicit wikidata context is an identifier,
      # not workflow.
      [/(?<!wikidata:)(?<!wikidata )\bQ\d{2,3}\b/,
       "internal work-queue ids — state the content (or the date) instead"],
      [/\bT-\d+\b/, "internal thread ids — use grantor+date provenance instead"],
      [/OWNER\s+ACTIONS/, "owner-action lists live in chat and untracked docs only"],
      [Regexp.new(%w[email register].join("-")), "the correspondence register is private machinery"],
      [/external-communications\.md/, "the correspondence protocol is private machinery"],
      [/\b(?:your|the)\s+Drafts\b|Drafts\sfolder|thank-you\sdraft|mailbox\sdraft/i,
       "correspondence workflow state never appears on a public surface"],
      # The ogham manifest leak (found 2026-10-20): a note had been phrased
      # as our workflow. State the FACT (unresolved upstream), never the
      # machinery.
      [/unlock\sregistry/i, "internal unlock-registry ids are workflow state"],
      [/\b(?:email|ask|letter)\s+(?:already\s+)?drafted\b/i,
       "correspondence workflow state never appears on a public surface"],
      # Time-of-day narrative reveals the clock behind the work (owner rule
      # 2026-11-03): public surfaces carry DATES — never day-parts, never
      # the hour.
      [/\bovernight\b/i,
       "time-of-day narrative — public surfaces carry dates, never day-parts"],
      [/\b(?:this|same|that|by|one|a single) (?:morning|evening|afternoon|night)\b/i,
       "time-of-day narrative — public surfaces carry dates, never day-parts"],
      [/\btonight\b|\blast night\b/i,
       "time-of-day narrative — public surfaces carry dates, never day-parts"]
    ].freeze

    # No information about grants made to one person anywhere in the
    # tracked tree (owner rulings 2026-11-12). Separators are [\s-]
    # (whitespace INCLUDING newline, or hyphen): prose wraps mid-phrase.
    SHOWCASE_FORBIDDEN = [
      [/personal(?:ly)?[\s-](?:research[\s-])?grant(?:ed|s)?/i,
       "a grant made to one person is a private arrangement — state the license class instead"],
      [/\bmembers[-']?\s*(?:only|area|gate)\b/i,
       "the gate for members is the owner's private access — never showcase narrative"],
      [/credentials\s+seam/i,
       "access machinery for granted sources is private"],
      [/granted\s+password/i,
       "access machinery for granted sources is private"],
      [/grant\s+estate/i,
       "a grant made to one person is a private arrangement — state the license class instead"],
      [/owner's\s+personal/i,
       "the owner's private arrangements never appear on the showcase"]
    ].freeze

    ALL = (FORBIDDEN + SHOWCASE_FORBIDDEN).freeze

    # The reasons +text+ fails, deduplicated (empty when clean).
    def self.violations(text) = ALL.filter_map { |pattern, reason| reason if text.match?(pattern) }.uniq
  end
end
