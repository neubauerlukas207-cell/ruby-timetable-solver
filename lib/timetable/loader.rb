# frozen_string_literal: true

require "yaml"

module Timetable
  # Načte zadání z YAML (nebo z už rozparsovaného Hashe), zkontroluje ho
  # a sestaví z něj Problem. Všechny chyby sbírá a hlásí najednou.
  class Loader
    WEIGHT_KEYS = Problem::DEFAULT_WEIGHTS.keys.map(&:to_s).freeze
    DEFAULT_MAX_PER_DAY = 2

    def self.load_file(path)
      data = YAML.safe_load_file(path, aliases: false)
      from_hash(data)
    rescue Psych::SyntaxError => e
      raise InputError, "chyba syntaxe YAML: #{e.message}"
    rescue Errno::ENOENT
      raise InputError, "soubor #{path} neexistuje"
    end

    def self.from_hash(data) = new(data).build

    def initialize(data)
      @data = data
      @errors = []
    end

    def build
      raise InputError, "kořen YAML musí být mapa" unless @data.is_a?(Hash)

      @days = parse_days
      @periods = parse_periods
      fail_if_errors

      rooms = parse_rooms
      teachers = parse_teachers
      subjects = parse_subjects
      weights = parse_weights
      classes, curriculum = parse_classes
      lessons = build_lessons(classes, curriculum, rooms, teachers, subjects)
      fail_if_errors

      Problem.new(name: @data.fetch("name", "Rozvrh").to_s, days: @days, periods: @periods,
                  rooms:, teachers:, subjects:, classes:, lessons:, weights:)
    end

    private

    def error(message)
      @errors << message
    end

    def fail_if_errors
      raise InputError, @errors unless @errors.empty?
    end

    # --- časová mřížka -------------------------------------------------------

    def parse_days
      days = @data.fetch("days", %w[Po Út St Čt Pá])
      unless days.is_a?(Array) && !days.empty? && days.all? { |d| d.is_a?(String) && !d.strip.empty? }
        error("days: musí být neprázdný seznam názvů dnů")
        return []
      end
      error("days: názvy dnů se nesmí opakovat") if days.uniq.size != days.size
      days.map(&:strip)
    end

    def parse_periods
      periods = @data.fetch("periods", 6)
      return periods if periods.is_a?(Integer) && periods.between?(1, 16)

      error("periods: musí být celé číslo 1–16, je #{periods.inspect}")
      0
    end

    # Sloty se zapisují jako "Po" (celý den), "Po:3" nebo "Po:2-4".
    def parse_slots(specs, context)
      unless specs.nil? || specs.is_a?(Array)
        error("#{context}: očekáván seznam slotů")
        return Set.new
      end

      Array(specs).flat_map { |spec| parse_slot_spec(spec.to_s, context) }.to_set
    end

    def parse_slot_spec(spec, context)
      day_name, range = spec.split(":", 2)
      day = @days.index(day_name&.strip)
      unless day
        error("#{context}: neznámý den v '#{spec}'")
        return []
      end
      periods_in_range(range, spec, context).map { |p| (day * @periods) + p - 1 }
    end

    def periods_in_range(range, spec, context)
      return (1..@periods).to_a if range.nil? || range.strip.empty?

      match = range.strip.match(/\A(\d+)(?:-(\d+))?\z/)
      from = match && match[1].to_i
      to = match && (match[2] || match[1]).to_i
      if match.nil? || from < 1 || to > @periods || from > to
        error("#{context}: neplatný rozsah hodin v '#{spec}' (hodiny jsou 1–#{@periods})")
        return []
      end
      (from..to).to_a
    end

    # --- zdroje ---------------------------------------------------------------

    def list(key)
      value = @data[key]
      if !value.is_a?(Array) || value.empty?
        error("#{key}: musí být neprázdný seznam položek")
        []
      elsif !value.all?(Hash)
        error("#{key}: každá položka musí být mapa")
        []
      else
        value
      end
    end

    def check_ids(items, key)
      ids = items.map { |i| i["id"]&.to_s }
      error("#{key}: každá položka musí mít id") if ids.any? { |id| id.nil? || id.empty? }
      dupes = ids.compact.tally.select { |_, n| n > 1 }.keys
      error("#{key}: duplicitní id #{dupes.join(', ')}") unless dupes.empty?
    end

    def positive_int(value, context, field)
      return value if value.is_a?(Integer) && value.positive?

      error("#{context}: #{field} musí být kladné celé číslo, je #{value.inspect}")
      1
    end

    def string_list(value, context, field)
      return [] if value.nil?
      return value.map(&:to_s) if value.is_a?(Array)

      error("#{context}: #{field} musí být seznam")
      []
    end

    def parse_rooms
      items = list("rooms")
      check_ids(items, "rooms")
      items.each_with_index.map do |r, i|
        ctx = "učebna #{r['id']}"
        Room.new(index: i, id: r["id"].to_s,
                 capacity: positive_int(r["capacity"], ctx, "capacity"),
                 features: string_list(r["features"], ctx, "features").freeze)
      end
    end

    def parse_teachers
      items = list("teachers")
      check_ids(items, "teachers")
      items.each_with_index.map do |t, i|
        ctx = "učitel #{t['id']}"
        Teacher.new(index: i, id: t["id"].to_s, name: (t["name"] || t["id"]).to_s,
                    unavailable: parse_slots(t["unavailable"], "#{ctx}, unavailable").freeze,
                    avoid: parse_slots(t["avoid"], "#{ctx}, avoid").freeze)
      end
    end

    def parse_subjects
      default_max = @data.fetch("max_per_day", DEFAULT_MAX_PER_DAY)
      default_max = positive_int(default_max, "max_per_day", "hodnota")
      items = list("subjects")
      check_ids(items, "subjects")
      items.each_with_index.map do |s, i|
        ctx = "předmět #{s['id']}"
        Subject.new(index: i, id: s["id"].to_s, name: (s["name"] || s["id"]).to_s,
                    max_per_day: positive_int(s.fetch("max_per_day", default_max), ctx, "max_per_day"),
                    requires: string_list(s["requires"], ctx, "requires").freeze)
      end
    end

    def parse_weights
      raw = @data.fetch("weights", {})
      unless raw.is_a?(Hash)
        error("weights: musí být mapa")
        return {}
      end

      raw.each_with_object({}) do |(key, value), acc|
        if !WEIGHT_KEYS.include?(key.to_s)
          error("weights: neznámá váha '#{key}' (povolené: #{WEIGHT_KEYS.join(', ')})")
        elsif !value.is_a?(Numeric) || value.negative?
          error("weights: #{key} musí být nezáporné číslo")
        else
          acc[key.to_sym] = value
        end
      end
    end

    def parse_classes
      items = list("classes")
      check_ids(items, "classes")
      curriculum = {}
      classes = items.each_with_index.map do |c, i|
        ctx = "třída #{c['id']}"
        curriculum[i] = c["lessons"]
        SchoolClass.new(index: i, id: c["id"].to_s,
                        size: positive_int(c["size"], ctx, "size"),
                        unavailable: parse_slots(c["unavailable"], "#{ctx}, unavailable").freeze)
      end
      [classes, curriculum]
    end

    # --- hodiny ---------------------------------------------------------------

    def build_lessons(classes, curriculum, rooms, teachers, subjects)
      teacher_by_id = teachers.to_h { |t| [t.id, t] }
      subject_by_id = subjects.to_h { |s| [s.id, s] }
      ordinals = Hash.new(0)
      lessons = []

      classes.each do |klass|
        entries = curriculum[klass.index]
        unless entries.is_a?(Array) && !entries.empty?
          error("třída #{klass.id}: lessons musí být neprázdný seznam")
          next
        end

        entries.each do |entry|
          resolved = resolve_entry(entry, klass, teacher_by_id, subject_by_id)
          next unless resolved

          subject, teacher, hours = resolved
          slots = allowed_slots(klass, teacher)
          room_ids = allowed_rooms(klass, subject, rooms)
          group = "#{klass.id}/#{subject.id}/#{teacher.id}"
          hours.times do
            lessons << Lesson.new(index: lessons.size, school_class: klass, subject:, teacher:,
                                  group:, ordinal: ordinals[group], allowed_slots: slots,
                                  allowed_rooms: room_ids)
            ordinals[group] += 1
          end
        end
      end
      lessons
    end

    def resolve_entry(entry, klass, teacher_by_id, subject_by_id)
      ctx = "třída #{klass.id}"
      unless entry.is_a?(Hash)
        error("#{ctx}: položka lessons musí být mapa")
        return nil
      end

      subject = subject_by_id[entry["subject"].to_s]
      teacher = teacher_by_id[entry["teacher"].to_s]
      error("#{ctx}: neznámý předmět '#{entry['subject']}'") unless subject
      error("#{ctx}: neznámý učitel '#{entry['teacher']}'") unless teacher
      hours = positive_int(entry["hours"], "#{ctx}, #{entry['subject']}", "hours")
      return nil unless subject && teacher

      [subject, teacher, hours]
    end

    def allowed_slots(klass, teacher)
      (0...(@days.size * @periods)).reject do |s|
        teacher.unavailable.include?(s) || klass.unavailable.include?(s)
      end.freeze
    end

    # Vyhovující učebny seřazené od nejvhodnější: bez nepotřebného vybavení
    # a co nejmenší, aby laboratoře a velké místnosti zůstaly volné.
    def allowed_rooms(klass, subject, rooms)
      rooms.select { |r| r.capacity >= klass.size && (subject.requires - r.features).empty? }
           .sort_by { |r| [(r.features - subject.requires).size, r.capacity, r.index] }
           .map(&:index).freeze
    end
  end
end
