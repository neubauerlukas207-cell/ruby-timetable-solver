# frozen_string_literal: true

require "erb"

module Timetable
  module Renderers
    # Samostatný HTML soubor s rozvrhy tříd a učitelů (bez externích závislostí).
    class Html
      include ERB::Util

      STYLE = <<~CSS.gsub(/\s*\n\s*/, " ")
        :root { color-scheme: light dark; --bg: #f6f7f9; --card: #fff; --text: #1d232b; --muted: #5f6873;
                --line: #dde2e8; --l: 88%; }
        @media (prefers-color-scheme: dark) {
          :root { --bg: #14181d; --card: #1d232b; --text: #e8ecf0; --muted: #a3adb8;
                  --line: #2e3640; --l: 28%; }
        }
        * { box-sizing: border-box; }
        body { margin: 0; padding: 24px 16px; font: 14px/1.4 system-ui, sans-serif; background: var(--bg);
               color: var(--text); }
        h1 { margin: 0 0 8px; } h2 { margin: 32px 0 12px; }
        h3 { margin: 0 0 8px; font-size: 16px; } small { color: var(--muted); font-weight: normal; }
        header ul { margin: 4px 0; padding-left: 20px; color: var(--muted); }
        .grid { display: grid; gap: 16px;
                grid-template-columns: repeat(auto-fill, minmax(min(100%, 460px), 1fr)); }
        .card { background: var(--card); border: 1px solid var(--line); border-radius: 10px; padding: 12px;
                overflow-x: auto; }
        table { border-collapse: collapse; width: 100%; min-width: 380px; table-layout: fixed; }
        th, td { border: 1px solid var(--line); padding: 4px; text-align: center; vertical-align: middle; }
        thead th:first-child, tbody th { width: 32px; color: var(--muted); }
        td { height: 44px; } td.lesson { background: hsl(var(--hue) 70% var(--l)); }
        td.off { background: repeating-linear-gradient(45deg, transparent 0 4px, var(--line) 4px 6px); }
        td b { display: block; } td span { font-size: 11px; }
        footer { margin-top: 24px; display: flex; flex-wrap: wrap; gap: 6px; }
        .tag { background: hsl(var(--hue) 70% var(--l)); border-radius: 6px; padding: 2px 8px; }
      CSS

      def initialize(schedule, title: "Rozvrh", penalty: Penalty.new(schedule.problem))
        @schedule = schedule
        @problem = schedule.problem
        @title = title
        @penalty = penalty
      end

      def render
        <<~HTML
          <!doctype html>
          <html lang="cs">
          <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>#{h(@title)}</title>
          <style>#{STYLE}</style>
          </head>
          <body>
          <header>
          <h1>#{h(@title)}</h1>
          #{summary}
          </header>
          <h2>Třídy</h2>
          <div class="grid">
          #{@problem.classes.map { |c| class_table(c) }.join("\n")}
          </div>
          <h2>Učitelé</h2>
          <div class="grid">
          #{@problem.teachers.map { |t| teacher_table(t) }.join("\n")}
          </div>
          <footer>#{legend}</footer>
          </body>
          </html>
        HTML
      end

      private

      def summary
        counts = @penalty.breakdown(@schedule)
        items = Penalty::CATEGORIES.map do |c|
          "<li>#{h(Penalty::LABELS[c])}: <b>#{counts[c]}</b> × #{h(@penalty.weights[c])}</li>"
        end
        total = counts.sum { |c, n| n * @penalty.weights[c] }
        "<p>Penalizace měkkých omezení: <b>#{h(total)}</b></p><ul>#{items.join}</ul>"
      end

      def class_table(klass)
        lookup = ->(slot) { @schedule.class_lesson_at(klass.index, slot) }
        detail = ->(lesson) { "#{lesson.teacher.id} · #{room_of(lesson)}" }
        table("Třída #{klass.id}", "#{klass.size} žáků", klass.unavailable, lookup, detail)
      end

      def teacher_table(teacher)
        lookup = ->(slot) { @schedule.teacher_lesson_at(teacher.index, slot) }
        detail = ->(lesson) { "#{lesson.school_class.id} · #{room_of(lesson)}" }
        table(teacher.name, teacher.id, teacher.unavailable, lookup, detail)
      end

      def table(title, subtitle, unavailable, lookup, detail)
        head = @problem.days.map { |d| "<th>#{h(d)}</th>" }.join
        rows = Array.new(@problem.periods) do |p|
          cells = @problem.days.each_index.map do |d|
            slot = @problem.slot_at(d, p)
            cell(lookup.call(slot), unavailable.include?(slot), detail)
          end
          "<tr><th>#{p + 1}.</th>#{cells.join}</tr>"
        end
        <<~HTML
          <section class="card">
          <h3>#{h(title)} <small>#{h(subtitle)}</small></h3>
          <table><thead><tr><th></th>#{head}</tr></thead><tbody>#{rows.join}</tbody></table>
          </section>
        HTML
      end

      def cell(lesson, unavailable, detail)
        unless lesson
          return unavailable ? '<td class="off"></td>' : "<td></td>"
        end

        subject = lesson.subject
        "<td class=\"lesson\" style=\"--hue: #{hue(subject)}\" title=\"#{h(subject.name)}\">" \
          "<b>#{h(subject.id)}</b><span>#{h(detail.call(lesson))}</span></td>"
      end

      def legend
        @problem.subjects.map do |s|
          "<span class=\"tag\" style=\"--hue: #{hue(s)}\">#{h(s.id)} = #{h(s.name)}</span>"
        end.join(" ")
      end

      def room_of(lesson) = @problem.rooms[@schedule.room_of[lesson.index]].id

      # Zlatý úhel rozprostře odstíny předmětů rovnoměrně po kruhu.
      def hue(subject) = ((subject.index * 137.508) % 360).round
    end
  end
end
