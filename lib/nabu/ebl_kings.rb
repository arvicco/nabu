# frozen_string_literal: true

require "yaml"

module Nabu
  # The electronic Babylonian Library's king list by order
  # (config/ebl_kings.yml: Brinkman's chronology as eBL's own API carries
  # it, MIT). The live API's date object names a king by {"orderGlobal"}
  # alone where the 2023 snapshot named him and his reign; the timeline's
  # eBL lane reads the name and reign back from here.
  module EblKings
    PATH = File.expand_path("../../config/ebl_kings.yml", __dir__)

    module_function

    # {"name", "date"} for king +order+, or nil when the list holds no
    # reign for it.
    def find(order)
      return nil if order.nil?

      row = table[order]
      row && { "name" => row["name"], "date" => row["date"] }
    end

    def table
      @table ||= File.file?(PATH) ? (YAML.safe_load_file(PATH) || {}).fetch("kings", {}) : {}
    end
  end
end
