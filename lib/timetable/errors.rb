# frozen_string_literal: true

module Timetable
  class Error < StandardError; end

  # Chyba ve vstupních datech. Nese seznam všech nalezených problémů,
  # aby uživatel nemusel opravovat YAML po jedné chybě.
  class InputError < Error
    attr_reader :problems

    def initialize(problems)
      @problems = Array(problems)
      lines = @problems.map { |p| "  - #{p}" }.join("\n")
      super("Neplatný vstup:\n#{lines}")
    end
  end
end
