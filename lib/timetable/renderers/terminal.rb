# frozen_string_literal: true

module Timetable
  module Renderers
    # Textový rozvrh do terminálu: tabulka hodiny × dny pro každou třídu
    # (nebo učitele) a souhrn penalizace.
    class Terminal
      UNAVAILABLE = "·"

      def initialize(schedule, penalty: Penalty.new(schedule.problem))
        @schedule = schedule
        @problem = schedule.problem
        @penalty = penalty
      end

      def render(view: :classes)
        parts = []
        parts.concat(@problem.classes.map { |c| class_table(c) }) if %i[classes all].include?(view)
        parts.concat(@problem.teachers.map { |t| teacher_table(t) }) if %i[teachers all].include?(view)
        parts << summary
        "#{parts.join("\n\n")}\n"
      end

      def class_table(klass)
        table("Třída #{klass.id} (#{klass.size} žáků)") do |slot|
          lesson = @schedule.class_lesson_at(klass.index, slot)
          if lesson
            "#{lesson.subject.id} #{lesson.teacher.id} #{room_of(lesson)}"
          elsif klass.unavailable.include?(slot)
            UNAVAILABLE
          end
        end
      end

      def teacher_table(teacher)
        table("Učitel #{teacher.name}") do |slot|
          lesson = @schedule.teacher_lesson_at(teacher.index, slot)
          if lesson
            "#{lesson.school_class.id} #{lesson.subject.id} #{room_of(lesson)}"
          elsif teacher.unavailable.include?(slot)
            UNAVAILABLE
          end
        end
      end

      def summary
        counts = @penalty.breakdown(@schedule)
        total = counts.sum { |category, n| n * @penalty.weights[category] }
        lines = ["Penalizace měkkých omezení: #{format_number(total)}"]
        Penalty::CATEGORIES.each do |category|
          weight = @penalty.weights[category]
          lines << format("  %-26<label>s %3<count>d × %<weight>s = %<cost>s",
                          label: Penalty::LABELS[category], count: counts[category],
                          weight: format_number(weight), cost: format_number(counts[category] * weight))
        end
        lines.join("\n")
      end

      private

      def room_of(lesson) = @problem.rooms[@schedule.room_of[lesson.index]].id

      def format_number(value) = value == value.to_i ? value.to_i.to_s : value.round(2).to_s

      def table(title)
        header = ["", *@problem.days]
        rows = Array.new(@problem.periods) do |p|
          cells = @problem.days.each_index.map { |d| yield(@problem.slot_at(d, p)).to_s }
          ["#{p + 1}.", *cells]
        end
        widths = header.each_index.map { |c| [header, *rows].map { |r| r[c].length }.max }

        [
          title,
          border(widths, "┌", "┬", "┐"),
          row_line(header, widths),
          border(widths, "├", "┼", "┤"),
          *rows.map { |r| row_line(r, widths) },
          border(widths, "└", "┴", "┘")
        ].join("\n")
      end

      def border(widths, left, middle, right)
        "#{left}#{widths.map { |w| '─' * (w + 2) }.join(middle)}#{right}"
      end

      def row_line(cells, widths)
        "│#{cells.each_with_index.map { |cell, i| " #{cell.ljust(widths[i])} " }.join('│')}│"
      end
    end
  end
end
