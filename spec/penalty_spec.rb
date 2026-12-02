# frozen_string_literal: true

RSpec.describe Timetable::Penalty do
  let(:problem) { build_problem("teachers" => [{ "id" => "t1", "avoid" => ["Po:1"] }]) }
  let(:penalty) { described_class.new(problem) }

  it "je nulová pro kompaktní rozvrh bez porušení" do
    schedule = schedule_with(problem, [[0, "Po:2"], [1, "Út:1"], [2, "St:1"]])
    expect(penalty.breakdown(schedule).values).to all(eq(0))
    expect(penalty.total(schedule)).to eq(0)
  end

  it "počítá díry mezi první a poslední hodinou dne (u třídy i učitele)" do
    schedule = schedule_with(problem, [[0, "Út:1"], [1, "Út:4"], [2, "St:2"]])
    counts = penalty.breakdown(schedule)
    expect(counts[:class_gap]).to eq(2)
    expect(counts[:teacher_gap]).to eq(2)
  end

  it "nepočítá volno na začátku a konci dne jako díru" do
    schedule = schedule_with(problem, [[0, "Út:2"], [1, "Út:3"], [2, "St:4"]])
    expect(penalty.breakdown(schedule)[:class_gap]).to eq(0)
  end

  it "penalizuje každou hodinu předmětu nad denní limit" do
    schedule = schedule_with(problem, [[0, "Út:1"], [1, "Út:2"], [2, "Út:3"]])
    expect(penalty.breakdown(schedule)[:subject_overload]).to eq(1) # limit je 2
  end

  it "penalizuje hodinu ve slotu, kterému se učitel vyhýbá" do
    schedule = schedule_with(problem, [[0, "Po:1"], [1, "Út:1"], [2, "St:1"]])
    expect(penalty.breakdown(schedule)[:teacher_avoid]).to eq(1)
  end

  it "sečte porušení podle vah" do
    schedule = schedule_with(problem, [[0, "Po:1"], [1, "Po:2"], [2, "Po:4"]])
    expect(penalty.breakdown(schedule)).to eq(class_gap: 1, teacher_gap: 1, subject_overload: 1, teacher_avoid: 1)
    expect(penalty.total(schedule)).to eq(10 + 3 + 8 + 4)

    heavy = build_problem("teachers" => [{ "id" => "t1", "avoid" => ["Po:1"] }],
                          "weights" => { "class_gap" => 100, "teacher_avoid" => 0 })
    heavy_schedule = schedule_with(heavy, [[0, "Po:1"], [1, "Po:2"], [2, "Po:4"]])
    expect(described_class.new(heavy).total(heavy_schedule)).to eq(100 + 3 + 8 + 0)
  end

  it "lokální součet po dnech odpovídá změně celkové penalizace" do
    problem = example_problem
    penalty = described_class.new(problem)
    schedule = Timetable::Solver.new(problem).solve.schedule
    rng = Random.new(3)

    50.times do
      lesson = problem.lessons.sample(random: rng)
      slot = lesson.allowed_slots.sample(random: rng)
      room = lesson.allowed_rooms.find { |r| schedule.free?(lesson, slot, r) }
      next unless room

      old_slot = schedule.slot_of[lesson.index]
      days = [problem.day_of(old_slot), problem.day_of(slot)].uniq
      class_days = days.map { |d| [lesson.school_class.index, d] }
      teacher_days = days.map { |d| [lesson.teacher.index, d] }

      total_before = penalty.total(schedule)
      local_before = penalty.local(schedule, class_days, teacher_days)
      schedule.place(lesson, slot, room)
      expect(penalty.total(schedule) - total_before)
        .to eq(penalty.local(schedule, class_days, teacher_days) - local_before)
    end
  end
end
