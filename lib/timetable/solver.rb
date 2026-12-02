# frozen_string_literal: true

module Timetable
  # Najde rozvrh splňující všechna tvrdá omezení.
  #
  # Proměnné jsou jednotlivé hodiny, hodnota je dvojice (slot, učebna)
  # zakódovaná jako jedno číslo slot * počet_učeben + učebna.
  #
  # - MRV: vždy se větví na hodině s nejmenší zbývající doménou,
  #   při shodě na té s nejvíc sousedy (stejný učitel nebo třída).
  # - Forward checking: po přiřazení se z domén nepřiřazených hodin hned
  #   odstraní kolidující hodnoty; když některá doména zůstane prázdná,
  #   větev se zahodí bez dalšího zanořování.
  # - Odstranění symetrií: hodiny jedné skupiny (stejná třída, předmět,
  #   učitel) jsou zaměnitelné, proto musí mít rostoucí sloty podle ordinal.
  #   Bez toho by důkaz neřešitelnosti zkoušel všechny jejich permutace.
  # - Pořadí hodnot: levnější podle odhadu měkkých omezení napřed,
  #   shody rozhoduje generátor s daným seedem (deterministicky).
  class Solver
    Result = Data.define(:status, :schedule, :reasons, :stats) do
      def solved? = status == :solved
      def infeasible? = status == :infeasible
    end

    DEFAULT_NODE_LIMIT = 200_000

    attr_reader :problem

    def initialize(problem, seed: 1, node_limit: DEFAULT_NODE_LIMIT)
      @problem = problem
      @seed = seed
      @node_limit = node_limit
    end

    def solve
      reasons = Feasibility.check(problem)
      return result(:infeasible, nil, reasons) unless reasons.empty?

      prepare
      status = catch(:node_limit) { backtrack ? :solved : :infeasible }
      case status
      when :solved
        result(:solved, @schedule, [])
      when :infeasible
        result(:infeasible, nil, ["prohledávání prošlo celý stavový prostor (#{@nodes} uzlů) – rozvrh neexistuje"])
      else
        result(:limit, nil, ["vyčerpán limit #{@node_limit} uzlů, rozvrh se nepodařilo najít ani vyloučit"])
      end
    end

    private

    def result(status, schedule, reasons)
      Result.new(status:, schedule:, reasons:, stats: { nodes: @nodes || 0 })
    end

    def prepare
      @rng = Random.new(@seed)
      @lessons = problem.lessons
      @nrooms = problem.rooms.size
      @neighbors = problem.neighbors
      @degree = @neighbors.map(&:size)
      @room_users = Array.new(@nrooms) { [] }
      @lessons.each { |l| l.allowed_rooms.each { |r| @room_users[r] << l.index } }
      @domains = @lessons.map do |l|
        l.allowed_slots.flat_map { |s| l.allowed_rooms.map { |r| (s * @nrooms) + r } }
      end
      @assigned = Array.new(@lessons.size, false)
      @remaining = @lessons.size
      @schedule = Schedule.new(problem)
      @trail = []
      @nodes = 0
    end

    def backtrack
      return true if @remaining.zero?

      @nodes += 1
      throw :node_limit, :limit if @nodes > @node_limit

      lesson = select_lesson
      ordered_values(lesson).each do |value|
        slot, room = value.divmod(@nrooms)
        mark = @trail.size
        assign(lesson, slot, room)
        return true if forward_check(lesson, slot, room) && backtrack

        unassign(lesson)
        undo_to(mark)
      end
      false
    end

    # MRV s degree heuristikou; při úplné shodě rozhoduje nižší index.
    def select_lesson
      best = nil
      best_size = nil
      @lessons.each do |l|
        i = l.index
        next if @assigned[i]

        size = @domains[i].size
        next unless best.nil? || size < best_size || (size == best_size && @degree[i] > @degree[best.index])

        best = l
        best_size = size
      end
      best
    end

    def assign(lesson, slot, room)
      @assigned[lesson.index] = true
      @remaining -= 1
      @schedule.place(lesson, slot, room)
    end

    def unassign(lesson)
      @schedule.unplace(lesson)
      @assigned[lesson.index] = false
      @remaining += 1
    end

    def forward_check(lesson, slot, room)
      @neighbors[lesson.index].each do |mi|
        next if @assigned[mi]

        other = @lessons[mi]
        ok = if other.group == lesson.group
               later = other.ordinal > lesson.ordinal
               prune(mi) { |s, _| later ? s <= slot : s >= slot }
             else
               prune(mi) { |s, _| s == slot }
             end
        return false unless ok
      end

      @room_users[room].each do |mi|
        next if @assigned[mi]
        return false unless prune(mi) { |s, r| s == slot && r == room }
      end
      true
    end

    # Odstraní z domény hodnoty, pro které blok vrátí true. Původní doménu
    # uloží na trail, aby šla při návratu obnovit. Vrací false při prázdné doméně.
    def prune(index)
      domain = @domains[index]
      kept = domain.reject { |v| yield(*v.divmod(@nrooms)) }
      return true if kept.size == domain.size

      @trail << [index, domain]
      @domains[index] = kept
      !kept.empty?
    end

    def undo_to(mark)
      while @trail.size > mark
        index, domain = @trail.pop
        @domains[index] = domain
      end
    end

    def ordered_values(lesson)
      slot_cost = Hash.new { |h, s| h[s] = slot_cost_estimate(lesson, s) }
      @domains[lesson.index].sort_by do |v|
        slot, room = v.divmod(@nrooms)
        [slot_cost[slot] + room_cost(lesson, room), @rng.rand]
      end
    end

    # Odhad, kolik by umístění přidalo k měkkým omezením: předmět nad denní
    # limit, slot, kterému se učitel vyhýbá, pozdní hodina (kompaktnější rozvrh
    # má méně děr) a zaplněnost dne třídy (rovnoměrné rozložení do týdne).
    def slot_cost_estimate(lesson, slot)
      day = problem.day_of(slot)
      base = day * problem.periods
      same_subject = 0
      day_load = 0
      problem.periods.times do |p|
        other = @schedule.class_lesson_at(lesson.school_class.index, base + p)
        next unless other

        day_load += 1
        same_subject += 1 if other.subject.index == lesson.subject.index
      end
      cost = problem.period_of(slot) + day_load
      cost += 20 if same_subject >= lesson.subject.max_per_day
      cost += 6 if lesson.teacher.avoid.include?(slot)
      cost
    end

    # Preferuj nejmenší vyhovující učebnu bez nepotřebného vybavení,
    # aby laboratoře a velké místnosti zůstaly volné pro hodiny, které je potřebují.
    def room_cost(lesson, room_index)
      room = problem.rooms[room_index]
      extra_features = (room.features - lesson.subject.requires).size
      (extra_features * 2) + ((room.capacity - lesson.school_class.size) * 0.01)
    end
  end
end
