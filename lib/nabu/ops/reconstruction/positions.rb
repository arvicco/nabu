# frozen_string_literal: true

require_relative "../crawl_positions"
require_relative "../../eta"

module Nabu
  module Ops
    module Reconstruction
      # `nabu reconstruct positions`: which copy of each crawl is newest,
      # read from the transferred state. Per crawl source: the position of
      # the tree on THIS box (read offline from its ledgers), the newest
      # position this box has seen (its CrawlPositions mark — a crawl start
      # refuses anything older), and, given a copy's record (--against),
      # the position that copy carries. Read-only.
      class Positions
        Position = CrawlPositions::Position

        Row = Data.define(:slug, :here, :seen, :record) do
          def verdict
            notes = []
            if here && seen && here.older_than?(seen)
              notes << "the tree here is OLDER than one this box has seen — a crawl start refuses it; restore " \
                       "the newer copy (or go back deliberately: --forget #{slug})"
            end
            notes << record_note if record
            notes << "no crawl tree here" if here.nil? && record.nil?
            notes.empty? ? "the tree here is the newest this box has seen" : notes.join("; ")
          end

          def record_note
            if here.nil? then "the record's copy is not restored here"
            elsif record.settled > here.settled
              "the record's copy is NEWER than the tree here — restore it to continue the crawl from there"
            elsif record.settled < here.settled then "the tree here is ahead of the record's copy"
            else "the tree here is the record's copy"
            end
          end
        end

        # slugs: the crawl sources to show; here / seen: slug → Position or
        # nil; record: a reference manifest (its crawls: section) or nil.
        def self.rows(slugs:, here:, seen:, record: nil)
          recorded = (record && record["crawls"]) || {}
          (slugs | recorded.keys).sort.map do |slug|
            row = recorded[slug]
            Row.new(slug: slug, here: here.call(slug), seen: seen.call(slug),
                    record: row && Position.from_h(row.merge("slug" => slug)))
          end
        end

        def self.render(rows, record: nil)
          head = "reconstruct positions — each crawl here, the newest this box has seen"
          head += ", and the copy recorded #{record.dig('reference', 'as_of')}" if record
          lines = [head]
          rows.each do |row|
            lines << "  #{row.slug}:"
            lines << "    here:   #{show(row.here)}"
            lines << "    seen:   #{show(row.seen)}"
            lines << "    record: #{show(row.record)}" if record
            lines << "    → #{row.verdict}"
          end
          lines << "  (no crawl sources)" if rows.empty?
          lines << "two boxes never crawl the same source at the same moment: stop it on one box before " \
                   "starting it on the other"
          "#{lines.join("\n")}\n"
        end

        def self.show(position)
          return "—" if position.nil?

          "held #{Eta.commas(position.held)}, settled #{Eta.commas(position.settled)}" \
            "#{", last slice #{position.at}" if position.at}#{" (#{position.box})" if position.box}"
        end
        private_class_method :show
      end
    end
  end
end
