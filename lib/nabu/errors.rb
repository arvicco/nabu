# frozen_string_literal: true

module Nabu
  # Base class for every error Nabu raises on purpose. Application code rescues
  # this (or a specific subclass) — never a bare StandardError.
  class Error < StandardError; end

  # A document could not be parsed. The offending document is quarantined; the
  # surrounding sync/batch continues.
  class ParseError < Error; end

  # A forked parse worker (Nabu::ParsePool) died mid-document, or its
  # result could not cross the fork. NOT a ParseError: it says nothing
  # about the document, so it aborts the load instead of quarantining.
  class ParseWorkerError < Error; end

  # A discovered ref is NOT an ingestible document by an explicit rule, not by
  # damage (P11-7): an ORACC corpusjson skeleton with no transcribed lines (the
  # catalog-only cousin of the 0-byte case), for instance. Unlike ParseError
  # this is NOT a quarantine — the loader/verify count it as "skipped by rule"
  # and move on, exactly as they would a file discover never yielded. +reason+
  # is a short human tag for the discovery accounting. Adapters raise it from
  # #parse; callers that do not distinguish it fall through to a quarantine only
  # if they forget to rescue it, so every load/verify path handles it explicitly.
  class DocumentSkipped < Error
    attr_reader :reason

    def initialize(message = nil, reason: "skipped")
      @reason = reason
      super(message || reason)
    end
  end

  # An upstream fetch failed. This aborts the sync — we do not persist a
  # partial or stale corpus.
  class FetchError < Error; end

  # A domain value failed validation at construction time (empty URN,
  # implausible language tag, non-NFC text, unknown license class, ...).
  # Domain objects are valid by construction; this is how they refuse.
  class ValidationError < Error; end

  # The withdrawal circuit breaker tripped (architecture §8): a sync would
  # withdraw more than the allowed fraction of a source's documents, so it was
  # aborted BEFORE any loading — nothing was written. Carries the counts that
  # justified the refusal so callers can report them without recomputing. The
  # message names the counts and hints `--force`. RunRecorder records the run
  # as "aborted" (not "failed") on this error.
  class SyncAborted < Error
    attr_reader :existing_count, :would_withdraw_count, :threshold

    # +message+ replaces the fraction wording when the breaker tripped on
    # something else (a declared relocation's allowance).
    def initialize(existing_count:, would_withdraw_count:, threshold:, message: nil)
      @existing_count = existing_count
      @would_withdraw_count = would_withdraw_count
      @threshold = threshold
      percent = (threshold * 100).round
      message ||= "circuit breaker: syncing would withdraw #{would_withdraw_count} of " \
                  "#{existing_count} document(s) — more than #{percent}% of the source. " \
                  "Refusing to gut the corpus; re-run with --force if this is intended."
      super(message)
    end
  end

  # P62 rider (the owner's sync-vs-apply collision): another PROCESS holds
  # the catalog write lock. Raised by Store.assert_writable!'s quarter-second
  # pre-flight so write commands fail with one clean sentence before doing
  # any work — never a BusyException stack minutes into a load.
  class CatalogBusyError < Error
    # +waited+: the bound a waiting pre-flight gave up after ("15 min").
    def initialize(path, waited: nil)
      after = waited ? " after waiting #{waited}" : ""
      super(
        "#{File.basename(path)} is locked by another process (a sync, rebuild, " \
        "or lect apply in progress)#{after} — wait for it to finish and re-run"
      )
    end
  end
end
