# frozen_string_literal: true

# Pomocníci pro stavbu malých zadání přímo v testech.
module ProblemFactory
  def example_problem(name = "school.yml")
    Timetable.load(File.join(EXAMPLES_DIR, name))
  end

  # Minimální platné zadání; jednotlivé části lze přepsat.
  def problem_hash(**overrides)
    {
      "days" => %w[Po Út St],
      "periods" => 4,
      "rooms" => [{ "id" => "101", "capacity" => 30 }],
      "teachers" => [{ "id" => "t1" }],
      "subjects" => [{ "id" => "M", "name" => "Matematika" }],
      "classes" => [
        { "id" => "1A", "size" => 20, "lessons" => [{ "subject" => "M", "teacher" => "t1", "hours" => 3 }] }
      ]
    }.merge(overrides.transform_keys(&:to_s))
  end

  def build_problem(**overrides)
    Timetable::Loader.from_hash(problem_hash(**overrides))
  end

  # Umístí hodiny podle seznamu [index_hodiny, "Den:hodina", index_učebny].
  def schedule_with(problem, placements)
    schedule = Timetable::Schedule.new(problem)
    placements.each do |lesson_index, slot_spec, room|
      day_name, period = slot_spec.split(":")
      slot = problem.slot_at(problem.days.index(day_name), Integer(period) - 1)
      schedule.place(problem.lessons[lesson_index], slot, room || 0)
    end
    schedule
  end

  # Náhodné zadání, které má řešení „zasazené“ už při generování:
  # nejdřív se náhodně vyplní platný rozvrh, teprve z něj se odvodí
  # hodinové dotace, kapacity a nedostupnosti. Solver ho proto musí vyřešit.
  def planted_problem(seed, classes: 3, teachers: 4, rooms: 4, density: 0.7)
    rng = Random.new(seed)
    days = %w[Po Út St Čt Pá]
    periods = 6
    slots = days.size * periods
    features = [nil, "lab", "gym"]

    room_defs = Array.new(rooms) do |i|
      feature = i.zero? ? nil : features.sample(random: rng)
      { "id" => "r#{i}", "capacity" => rng.rand(20..34), "features" => [feature].compact }
    end
    subject_defs = [
      { "id" => "M" }, { "id" => "CJ" }, { "id" => "AJ" },
      { "id" => "CH", "requires" => ["lab"] }, { "id" => "TV", "requires" => ["gym"] }
    ]
    class_defs = Array.new(classes) { |i| { "id" => "c#{i}", "size" => rng.rand(15..30) } }

    busy_teacher = Array.new(teachers) { Array.new(slots, false) }
    busy_room = Array.new(rooms) { Array.new(slots, false) }
    hours = Hash.new(0)

    class_defs.each do |klass|
      slots.times do |slot|
        next unless rng.rand < density

        room = (0...rooms).to_a.shuffle(random: rng).find do |r|
          !busy_room[r][slot] && room_defs[r]["capacity"] >= klass["size"]
        end
        teacher = (0...teachers).to_a.shuffle(random: rng).find { |t| !busy_teacher[t][slot] }
        next unless room && teacher

        room_features = room_defs[room]["features"]
        subject = subject_defs.select { |s| (Array(s["requires"]) - room_features).empty? }.sample(random: rng)
        busy_room[room][slot] = true
        busy_teacher[teacher][slot] = true
        hours[[klass["id"], subject["id"], "t#{teacher}"]] += 1
      end
    end

    teacher_defs = Array.new(teachers) do |t|
      free = (0...slots).reject { |s| busy_teacher[t][s] }
      blocked = free.sample(rng.rand(0..3), random: rng)
      { "id" => "t#{t}", "unavailable" => blocked.map { |s| "#{days[s / periods]}:#{(s % periods) + 1}" } }
    end

    class_defs.each do |klass|
      klass["lessons"] = hours.select { |(cid, _, _), _| cid == klass["id"] }.map do |(_, sid, tid), n|
        { "subject" => sid, "teacher" => tid, "hours" => n }
      end
    end
    class_defs.reject! { |k| k["lessons"].empty? }

    Timetable::Loader.from_hash(
      "days" => days, "periods" => periods, "rooms" => room_defs, "teachers" => teacher_defs,
      "subjects" => subject_defs, "classes" => class_defs, "max_per_day" => 3
    )
  end
end
