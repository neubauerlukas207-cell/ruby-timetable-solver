# frozen_string_literal: true

module Timetable
  # Rychlé nutné podmínky řešitelnosti, které se ověří před prohledáváním.
  #
  # Každá podmínka je princip holubníku: hodiny, které musí proběhnout v různých
  # slotech (stejný učitel / stejná třída / jediná možná učebna), se musí vejít
  # do sjednocení slotů, kde mohou proběhnout. Když podmínka neplatí, rozvrh
  # neexistuje a víme proč. Když platí, rozhodne až prohledávání.
  module Feasibility
    module_function

    def check(problem)
      reasons = []
      problem.lessons.group_by(&:group).each_value do |group|
        lesson = group.first
        reasons << "#{lesson}: žádná učebna nemá dost míst a potřebné vybavení" if lesson.allowed_rooms.empty?
        reasons << "#{lesson}: učitel a třída nemají žádný společný volný slot" if lesson.allowed_slots.empty?
      end

      pigeonhole(problem.lessons.group_by(&:teacher), reasons) do |teacher, hours, slots|
        "učitel #{teacher.id}: #{hours} h, ale jen #{slots} použitelných slotů"
      end
      pigeonhole(problem.lessons.group_by(&:school_class), reasons) do |klass, hours, slots|
        "třída #{klass.id}: #{hours} h, ale jen #{slots} použitelných slotů"
      end
      single_room = problem.lessons.select { |l| l.allowed_rooms.size == 1 }
      pigeonhole(single_room.group_by { |l| problem.rooms[l.allowed_rooms.first] }, reasons) do |room, hours, slots|
        "učebna #{room.id}: #{hours} h může proběhnout jen v ní, ale má jen #{slots} použitelných slotů"
      end
      reasons
    end

    def pigeonhole(groups, reasons)
      groups.each do |owner, lessons|
        usable = lessons.map(&:allowed_slots).reduce(:|).size
        reasons << yield(owner, lessons.size, usable) if lessons.size > usable
      end
    end
  end
end
