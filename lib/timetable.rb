# frozen_string_literal: true

require_relative "timetable/version"
require_relative "timetable/errors"
require_relative "timetable/model"
require_relative "timetable/problem"
require_relative "timetable/loader"
require_relative "timetable/schedule"
require_relative "timetable/penalty"
require_relative "timetable/feasibility"
require_relative "timetable/solver"
require_relative "timetable/annealer"
require_relative "timetable/renderers/terminal"
require_relative "timetable/renderers/html"
require_relative "timetable/cli"

# Generátor školního rozvrhu: backtracking s MRV a forward checkingem najde
# platný rozvrh, simulované žíhání ho pak vylepší podle měkkých omezení.
module Timetable
  module_function

  def load(path) = Loader.load_file(path)

  # Vyřeší úlohu a (pokud iterations > 0) výsledek vylepší žíháním.
  # Stejný seed dává vždy stejný výsledek.
  def solve(problem, seed: 1, iterations: 20_000, node_limit: Solver::DEFAULT_NODE_LIMIT)
    result = Solver.new(problem, seed:, node_limit:).solve
    return result unless result.solved?

    unless iterations.positive?
      cost = Penalty.new(problem).total(result.schedule)
      return result.with(stats: result.stats.merge(iterations: 0, initial_cost: cost, final_cost: cost))
    end

    improved, stats = Annealer.new(problem, seed:, iterations:).improve(result.schedule)
    result.with(schedule: improved, stats: result.stats.merge(stats.to_h))
  end
end
