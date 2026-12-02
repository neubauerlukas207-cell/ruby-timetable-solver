# frozen_string_literal: true

module Timetable
  # Kompletní zadání úlohy: časová mřížka, zdroje a seznam hodin k rozvržení.
  class Problem
    DEFAULT_WEIGHTS = {
      class_gap: 10,
      teacher_gap: 3,
      subject_overload: 8,
      teacher_avoid: 4
    }.freeze

    attr_reader :name, :days, :periods, :rooms, :teachers, :subjects, :classes, :lessons, :weights

    def initialize(days:, periods:, rooms:, teachers:, subjects:, classes:, lessons:, weights: {}, name: "Rozvrh")
      @name = name
      @days = days.freeze
      @periods = periods
      @rooms = rooms.freeze
      @teachers = teachers.freeze
      @subjects = subjects.freeze
      @classes = classes.freeze
      @lessons = lessons.freeze
      @weights = DEFAULT_WEIGHTS.merge(weights).freeze
    end

    def slot_count = days.size * periods
    def day_of(slot) = slot / periods
    def period_of(slot) = slot % periods
    def slot_at(day, period) = (day * periods) + period
    def slot_label(slot) = "#{days[day_of(slot)]} #{period_of(slot) + 1}."

    # Pro každou hodinu indexy ostatních hodin, se kterými sdílí učitele nebo třídu,
    # tj. nesmí s nimi být ve stejném slotu bez ohledu na učebnu.
    def neighbors
      @neighbors ||= begin
        by_key = Hash.new { |h, k| h[k] = [] }
        lessons.each do |l|
          by_key[[:teacher, l.teacher.index]] << l.index
          by_key[[:class, l.school_class.index]] << l.index
        end
        lessons.map do |l|
          (by_key[[:teacher, l.teacher.index]] | by_key[[:class, l.school_class.index]]) - [l.index]
        end.freeze
      end
    end

    def lessons_of_class(class_index)
      @lessons_of_class ||= lessons.group_by { |l| l.school_class.index }
      @lessons_of_class.fetch(class_index, [])
    end

    def total_hours = lessons.size
  end
end
