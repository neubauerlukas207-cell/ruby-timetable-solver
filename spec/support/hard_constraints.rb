# frozen_string_literal: true

# Nezávislá kontrola tvrdých omezení pro testy. Záměrně nepoužívá nic
# z Timetable::Schedule kromě slot_of/room_of, aby chyba v pomocných
# tabulkách obsazenosti nemohla zakrýt chybu solveru.
module HardConstraints
  def hard_violations(problem, schedule)
    errors = []
    taken = Hash.new { |h, k| h[k] = [] }

    problem.lessons.each do |lesson|
      slot = schedule.slot_of[lesson.index]
      room_index = schedule.room_of[lesson.index]
      if slot.nil? || room_index.nil?
        errors << "#{lesson} neumístěna"
        next
      end

      room = problem.rooms.fetch(room_index)
      errors << "#{lesson}: slot mimo mřížku" unless slot.between?(0, problem.slot_count - 1)
      errors << "#{lesson}: kapacita #{room.id}" if room.capacity < lesson.school_class.size
      errors << "#{lesson}: vybavení #{room.id}" unless (lesson.subject.requires - room.features).empty?
      errors << "#{lesson}: učitel nedostupný" if lesson.teacher.unavailable.include?(slot)
      errors << "#{lesson}: třída nedostupná" if lesson.school_class.unavailable.include?(slot)

      taken[[:teacher, lesson.teacher.id, slot]] << lesson
      taken[[:class, lesson.school_class.id, slot]] << lesson
      taken[[:room, room.id, slot]] << lesson
    end

    taken.each do |(kind, id, slot), lessons|
      errors << "kolize #{kind} #{id} ve slotu #{slot}: #{lessons.join(', ')}" if lessons.size > 1
    end
    errors
  end
end
