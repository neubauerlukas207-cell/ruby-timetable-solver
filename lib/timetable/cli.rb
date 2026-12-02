# frozen_string_literal: true

require "json"
require "optparse"

module Timetable
  # Příkazová řádka: `timetable solve FILE` a `timetable check FILE`.
  # Návratové kódy: 0 hotovo, 1 chybný vstup, 2 rozvrh neexistuje, 3 vyčerpán limit.
  class CLI
    class UsageError < Error; end

    EXIT_OK = 0
    EXIT_INPUT = 1
    EXIT_INFEASIBLE = 2
    EXIT_LIMIT = 3

    VIEWS = %w[classes teachers all].freeze

    def initialize(argv, out: $stdout, err: $stderr)
      @argv = argv.dup
      @out = out
      @err = err
      @options = { seed: 1, iterations: 20_000, node_limit: Solver::DEFAULT_NODE_LIMIT, view: :classes }
    end

    def run
      command = @argv.shift
      parser.parse!(@argv)
      return usage(EXIT_OK) if @options[:help]

      dispatch(command)
    rescue OptionParser::ParseError, UsageError => e
      @err.puts "Chyba: #{e.message}"
      EXIT_INPUT
    rescue InputError => e
      @err.puts e.message
      EXIT_INPUT
    end

    private

    def dispatch(command)
      case command
      when "solve" then solve(input_path)
      when "check" then check(input_path)
      when "-h", "--help", "help", nil then usage(EXIT_OK)
      when "-v", "--version"
        @out.puts VERSION
        EXIT_OK
      else
        @err.puts "Neznámý příkaz '#{command}'."
        usage(EXIT_INPUT)
      end
    end

    def parser
      @parser ||= OptionParser.new do |o|
        o.banner = "Použití: timetable solve|check SOUBOR.yml [volby]"
        o.on("-s", "--seed N", Integer, "seed generátoru (výchozí 1)") { |v| @options[:seed] = v }
        o.on("-i", "--iterations N", Integer, "iterace žíhání, 0 = vypnout (výchozí 20000)") do |v|
          raise UsageError, "--iterations musí být >= 0" if v.negative?

          @options[:iterations] = v
        end
        o.on("-n", "--node-limit N", Integer, "limit uzlů backtrackingu") { |v| @options[:node_limit] = v }
        o.on("--view VIEW", VIEWS, "classes | teachers | all") { |v| @options[:view] = v.to_sym }
        o.on("--html SOUBOR", "uloží rozvrh jako HTML") { |v| @options[:html] = v }
        o.on("--json", "výstup ve formátu JSON") { @options[:json] = true }
        o.on("-h", "--help", "nápověda") { @options[:help] = true }
      end
    end

    def usage(code)
      (code.zero? ? @out : @err).puts parser.help
      code
    end

    def input_path
      raise UsageError, "chybí vstupní soubor" if @argv.empty?

      @argv.first
    end

    def check(path)
      problem = Timetable.load(path)
      reasons = Feasibility.check(problem)
      if reasons.empty?
        @out.puts "Vstup je v pořádku: #{problem.classes.size} tříd, #{problem.teachers.size} učitelů, " \
                  "#{problem.rooms.size} učeben, #{problem.total_hours} hodin týdně."
        EXIT_OK
      else
        report_infeasible(reasons)
      end
    end

    def solve(path)
      problem = Timetable.load(path)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = Timetable.solve(problem, seed: @options[:seed], iterations: @options[:iterations],
                                        node_limit: @options[:node_limit])
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      return print_json(problem, result) if @options[:json]

      case result.status
      when :solved then print_solution(result, elapsed)
      when :infeasible then report_infeasible(result.reasons)
      else
        @err.puts "Rozvrh se nepodařilo najít: #{result.reasons.join('; ')}"
        EXIT_LIMIT
      end
    end

    def print_solution(result, elapsed)
      schedule = result.schedule
      @out.puts Renderers::Terminal.new(schedule).render(view: @options[:view])
      stats = result.stats
      @out.puts format("Backtracking: %<nodes>d uzlů, žíhání: %<it>d iterací, " \
                       "penalizace %<from>s → %<to>s, %<t>.2f s",
                       nodes: stats[:nodes], it: stats.fetch(:iterations, 0),
                       from: stats[:initial_cost], to: stats[:final_cost], t: elapsed)
      if @options[:html]
        File.write(@options[:html], Renderers::Html.new(schedule, title: schedule.problem.name).render)
        @out.puts "HTML uloženo do #{@options[:html]}"
      end
      EXIT_OK
    end

    def report_infeasible(reasons)
      @err.puts "Rozvrh nelze sestavit:"
      reasons.each { |r| @err.puts "  - #{r}" }
      EXIT_INFEASIBLE
    end

    def print_json(problem, result)
      payload = { status: result.status, reasons: result.reasons, stats: result.stats }
      if result.solved?
        payload[:penalty] = Penalty.new(problem).breakdown(result.schedule)
        payload[:lessons] = result.schedule.placements.map do |p|
          { class: p.lesson.school_class.id, subject: p.lesson.subject.id, teacher: p.lesson.teacher.id,
            room: p.room.id, day: problem.days[problem.day_of(p.slot)], period: problem.period_of(p.slot) + 1 }
        end
      end
      @out.puts JSON.pretty_generate(payload)
      { solved: EXIT_OK, infeasible: EXIT_INFEASIBLE }.fetch(result.status, EXIT_LIMIT)
    end
  end
end
