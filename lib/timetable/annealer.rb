# frozen_string_literal: true

module Timetable
  # Lokální zlepšování platného rozvrhu simulovaným žíháním.
  #
  # Tahy zachovávají všechna tvrdá omezení – neplatný tah se rovnou zahodí:
  #   - přesun: hodina dostane jiný slot (a případně učebnu) ze své domény,
  #   - výměna: dvě hodiny téže třídy si prohodí sloty.
  # Změna penalizace se počítá jen z dotčených dvojic (třída, den) a
  # (učitel, den). Horší tah se přijme s pravděpodobností exp(-Δ / T),
  # teplota klesá geometricky. Vrací se nejlepší nalezený rozvrh.
  class Annealer
    Stats = Data.define(:iterations, :accepted, :initial_cost, :final_cost)

    def initialize(problem, seed: 1, iterations: 20_000, start_temperature: 8.0, end_temperature: 0.05)
      @problem = problem
      @penalty = Penalty.new(problem)
      @rng = Random.new(seed)
      @iterations = iterations
      @start_temperature = start_temperature
      @end_temperature = end_temperature
    end

    def improve(schedule)
      current = schedule.dup
      cost = @penalty.total(current)
      initial = cost
      best = current.dup
      best_cost = cost
      accepted = 0
      temperature = @start_temperature
      cooling = (@end_temperature / @start_temperature)**(1.0 / [@iterations, 1].max)
      done = 0

      while done < @iterations && best_cost.positive?
        done += 1
        delta = step(current, temperature)
        temperature *= cooling
        next unless delta

        accepted += 1
        cost += delta
        if cost < best_cost
          best_cost = cost
          best = current.dup
        end
      end

      [best, Stats.new(iterations: done, accepted:, initial_cost: initial, final_cost: best_cost)]
    end

    private

    # Navrhne a případně provede tah. Vrací změnu penalizace, nebo nil,
    # když tah nebyl možný nebo nebyl přijat (rozvrh pak zůstane beze změny).
    def step(schedule, temperature)
      changes = @rng.rand < 0.5 ? propose_move(schedule) : propose_swap(schedule)
      return nil unless changes

      class_days, teacher_days = affected(schedule, changes)
      before = @penalty.local(schedule, class_days, teacher_days)
      previous = apply(schedule, changes)
      return nil unless previous

      delta = @penalty.local(schedule, class_days, teacher_days) - before
      return delta if delta <= 0 || @rng.rand < Math.exp(-delta / temperature)

      restore(schedule, previous)
      nil
    end

    def propose_move(schedule)
      lesson = @problem.lessons.sample(random: @rng)
      slot = lesson.allowed_slots.sample(random: @rng)
      room = lesson.allowed_rooms.sample(random: @rng)
      return nil if slot == schedule.slot_of[lesson.index] && room == schedule.room_of[lesson.index]

      [[lesson, slot, room]]
    end

    def propose_swap(schedule)
      a = @problem.lessons.sample(random: @rng)
      b = @problem.lessons_of_class(a.school_class.index).sample(random: @rng)
      return nil if a.group == b.group

      slot_a = schedule.slot_of[a.index]
      slot_b = schedule.slot_of[b.index]
      return nil unless a.slot_allowed?(slot_b) && b.slot_allowed?(slot_a)

      [[a, slot_b, schedule.room_of[a.index]], [b, slot_a, schedule.room_of[b.index]]]
    end

    def affected(schedule, changes)
      class_days = []
      teacher_days = []
      changes.each do |lesson, slot, _|
        [schedule.slot_of[lesson.index], slot].each do |s|
          day = @problem.day_of(s)
          class_days << [lesson.school_class.index, day]
          teacher_days << [lesson.teacher.index, day]
        end
      end
      [class_days.uniq, teacher_days.uniq]
    end

    # Provede změny. Když některou hodinu nejde umístit bez kolize,
    # vrátí vše do původního stavu a vrátí nil.
    def apply(schedule, changes)
      previous = changes.map do |lesson, _, _|
        [lesson, schedule.slot_of[lesson.index], schedule.room_of[lesson.index]]
      end
      previous.each { |lesson, _, _| schedule.unplace(lesson) }

      changes.each do |lesson, slot, preferred_room|
        room = pick_room(schedule, lesson, slot, preferred_room)
        unless room
          restore(schedule, previous)
          return nil
        end
        schedule.place(lesson, slot, room)
      end
      previous
    end

    def restore(schedule, previous)
      # Nejdřív uvolnit všechna místa, pak teprve vracet – hodiny si mohly prohodit sloty.
      previous.map(&:first).each { |lesson| schedule.unplace(lesson) }
      previous.each { |lesson, slot, room| schedule.place(lesson, slot, room) }
    end

    def pick_room(schedule, lesson, slot, preferred)
      return nil unless lesson.slot_allowed?(slot)
      return preferred if lesson.room_allowed?(preferred) && schedule.free?(lesson, slot, preferred)

      lesson.allowed_rooms.find { |r| schedule.free?(lesson, slot, r) }
    end
  end
end
