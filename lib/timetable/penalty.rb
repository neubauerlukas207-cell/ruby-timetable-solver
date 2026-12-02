# frozen_string_literal: true

module Timetable
  # Penalizační funkce měkkých omezení.
  #
  # Celková penalizace je součet nezávislých složek (třída, den) a (učitel, den):
  #   - class_gap        prázdná hodina mezi první a poslední hodinou třídy
  #   - subject_overload každá hodina předmětu nad max_per_day v jednom dni
  #   - teacher_gap      díra v rozvrhu učitele
  #   - teacher_avoid    hodina ve slotu, kterému se učitel chce vyhnout
  # Díky rozkladu po dnech jde změnu po tahu spočítat jen z dotčených složek.
  class Penalty
    CATEGORIES = %i[class_gap teacher_gap subject_overload teacher_avoid].freeze

    LABELS = {
      class_gap: "díry ve třídách",
      teacher_gap: "díry u učitelů",
      subject_overload: "předmět nad denní limit",
      teacher_avoid: "nevhodné hodiny učitelů"
    }.freeze

    attr_reader :weights

    def initialize(problem)
      @problem = problem
      @weights = problem.weights
      @periods = problem.periods
    end

    # Počty porušení po kategoriích (bez vah).
    def breakdown(schedule)
      counts = CATEGORIES.to_h { |c| [c, 0] }
      each_day do |day|
        @problem.classes.each do |c|
          gaps, overload = class_day_counts(schedule, c.index, day)
          counts[:class_gap] += gaps
          counts[:subject_overload] += overload
        end
        @problem.teachers.each do |t|
          gaps, avoid = teacher_day_counts(schedule, t.index, day)
          counts[:teacher_gap] += gaps
          counts[:teacher_avoid] += avoid
        end
      end
      counts
    end

    def total(schedule)
      breakdown(schedule).sum { |category, count| count * weights[category] }
    end

    # Součet vážených složek pro vybrané dvojice [třída, den] a [učitel, den].
    def local(schedule, class_days, teacher_days)
      class_days.sum { |ci, day| class_day_cost(schedule, ci, day) } +
        teacher_days.sum { |ti, day| teacher_day_cost(schedule, ti, day) }
    end

    def class_day_cost(schedule, class_index, day)
      gaps, overload = class_day_counts(schedule, class_index, day)
      (gaps * weights[:class_gap]) + (overload * weights[:subject_overload])
    end

    def teacher_day_cost(schedule, teacher_index, day)
      gaps, avoid = teacher_day_counts(schedule, teacher_index, day)
      (gaps * weights[:teacher_gap]) + (avoid * weights[:teacher_avoid])
    end

    def class_day_counts(schedule, class_index, day)
      base = day * @periods
      first = last = nil
      count = 0
      per_subject = Hash.new(0)
      @periods.times do |p|
        lesson = schedule.class_lesson_at(class_index, base + p)
        next unless lesson

        first ||= p
        last = p
        count += 1
        per_subject[lesson.subject.index] += 1
      end
      overload = per_subject.sum { |si, n| [n - @problem.subjects[si].max_per_day, 0].max }
      [first ? last - first + 1 - count : 0, overload]
    end

    def teacher_day_counts(schedule, teacher_index, day)
      base = day * @periods
      first = last = nil
      count = 0
      avoid = 0
      @periods.times do |p|
        lesson = schedule.teacher_lesson_at(teacher_index, base + p)
        next unless lesson

        first ||= p
        last = p
        count += 1
        avoid += 1 if lesson.teacher.avoid.include?(base + p)
      end
      [first ? last - first + 1 - count : 0, avoid]
    end

    private

    def each_day(&)
      @problem.days.size.times(&)
    end
  end
end
