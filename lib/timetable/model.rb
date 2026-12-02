# frozen_string_literal: true

module Timetable
  Room = Data.define(:index, :id, :capacity, :features) do
    def to_s = id
  end

  # unavailable / avoid jsou množiny indexů slotů (den * hodin_za_den + hodina).
  Teacher = Data.define(:index, :id, :name, :unavailable, :avoid) do
    def to_s = id
  end

  Subject = Data.define(:index, :id, :name, :max_per_day, :requires) do
    def to_s = id
  end

  SchoolClass = Data.define(:index, :id, :size, :unavailable) do
    def to_s = id
  end

  # Jedna vyučovací hodina, kterou je potřeba umístit do rozvrhu.
  #
  # group spojuje navzájem zaměnitelné hodiny (stejná třída, předmět a učitel),
  # ordinal je pořadí uvnitř skupiny – solver ho využívá k odstranění symetrií.
  # Doména hodiny je kartézský součin allowed_slots × allowed_rooms: dostupnost
  # závisí jen na čase, kapacita a vybavení jen na učebně. allowed_rooms jsou
  # seřazené od nejvhodnější učebny.
  Lesson = Data.define(:index, :school_class, :subject, :teacher, :group, :ordinal,
                       :allowed_slots, :allowed_rooms) do
    def slot_allowed?(slot) = allowed_slots.include?(slot)
    def room_allowed?(room) = allowed_rooms.include?(room)
    def to_s = "#{school_class.id} #{subject.id} (#{teacher.id})"
  end
end
