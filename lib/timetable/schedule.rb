# frozen_string_literal: true

module Timetable
  # Přiřazení hodin do slotů a učeben.
  #
  # Kromě slot_of/room_of drží i obsazenost učitelů, tříd a učeben po slotech,
  # takže kontrola kolize je O(1). Používá ho solver i simulované žíhání.
  class Schedule
    Placement = Data.define(:lesson, :slot, :room)

    attr_reader :problem, :slot_of, :room_of

    def initialize(problem)
      @problem = problem
      slots = problem.slot_count
      @slot_of = Array.new(problem.lessons.size)
      @room_of = Array.new(problem.lessons.size)
      @teacher_at = Array.new(problem.teachers.size) { Array.new(slots) }
      @class_at = Array.new(problem.classes.size) { Array.new(slots) }
      @room_at = Array.new(problem.rooms.size) { Array.new(slots) }
    end

    def initialize_copy(other)
      super
      @slot_of = other.slot_of.dup
      @room_of = other.room_of.dup
      @teacher_at = @teacher_at.map(&:dup)
      @class_at = @class_at.map(&:dup)
      @room_at = @room_at.map(&:dup)
    end

    # Je slot/učebna volná pro danou hodinu? Hodina sama sebe neblokuje.
    def free?(lesson, slot, room)
      i = lesson.index
      t = @teacher_at[lesson.teacher.index][slot]
      c = @class_at[lesson.school_class.index][slot]
      r = @room_at[room][slot]
      (t.nil? || t == i) && (c.nil? || c == i) && (r.nil? || r == i)
    end

    def place(lesson, slot, room)
      unplace(lesson) if placed?(lesson)
      i = lesson.index
      @slot_of[i] = slot
      @room_of[i] = room
      @teacher_at[lesson.teacher.index][slot] = i
      @class_at[lesson.school_class.index][slot] = i
      @room_at[room][slot] = i
    end

    def unplace(lesson)
      i = lesson.index
      slot = @slot_of[i]
      return unless slot

      room = @room_of[i]
      @teacher_at[lesson.teacher.index][slot] = nil if @teacher_at[lesson.teacher.index][slot] == i
      @class_at[lesson.school_class.index][slot] = nil if @class_at[lesson.school_class.index][slot] == i
      @room_at[room][slot] = nil if @room_at[room][slot] == i
      @slot_of[i] = nil
      @room_of[i] = nil
    end

    def placed?(lesson) = !@slot_of[lesson.index].nil?
    def complete? = @slot_of.none?(&:nil?)

    def class_lesson_at(class_index, slot) = lesson_or_nil(@class_at[class_index][slot])
    def teacher_lesson_at(teacher_index, slot) = lesson_or_nil(@teacher_at[teacher_index][slot])
    def room_lesson_at(room_index, slot) = lesson_or_nil(@room_at[room_index][slot])

    def placements
      problem.lessons.filter_map do |l|
        next unless placed?(l)

        Placement.new(lesson: l, slot: @slot_of[l.index], room: problem.rooms[@room_of[l.index]])
      end
    end

    # Nezávislá kontrola tvrdých omezení přímo z slot_of/room_of
    # (nespoléhá na pomocné tabulky obsazenosti). Vrací seznam porušení.
    def violations
      issues = []
      seen = {}
      problem.lessons.each do |l|
        slot = @slot_of[l.index]
        if slot.nil?
          issues << "#{l}: není umístěna"
          next
        end
        room = problem.rooms[@room_of[l.index]]
        issues.concat(placement_issues(l, slot, room))
        [["učitel", l.teacher.id], ["třída", l.school_class.id], ["učebna", room.id]].each do |kind, id|
          key = [kind, id, slot]
          issues << "kolize (#{kind} #{id}, #{problem.slot_label(slot)})" if seen[key]
          seen[key] = true
        end
      end
      issues
    end

    def ==(other)
      other.is_a?(Schedule) && other.slot_of == slot_of && other.room_of == room_of
    end
    alias eql? ==

    def hash = [slot_of, room_of].hash

    private

    def lesson_or_nil(index) = index && problem.lessons[index]

    def placement_issues(lesson, slot, room)
      issues = []
      issues << "#{lesson}: učebna #{room.id} je malá" if room.capacity < lesson.school_class.size
      missing = lesson.subject.requires - room.features
      issues << "#{lesson}: učebně #{room.id} chybí #{missing.join(', ')}" unless missing.empty?
      issues << "#{lesson}: učitel nemá #{problem.slot_label(slot)} čas" if lesson.teacher.unavailable.include?(slot)
      if lesson.school_class.unavailable.include?(slot)
        issues << "#{lesson}: třída nemá #{problem.slot_label(slot)} vyučování"
      end
      issues
    end
  end
end
