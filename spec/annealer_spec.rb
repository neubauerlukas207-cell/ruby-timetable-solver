# frozen_string_literal: true

RSpec.describe Timetable::Annealer do
  let(:problem) { example_problem }
  let(:penalty) { Timetable::Penalty.new(problem) }
  let(:initial) { Timetable::Solver.new(problem).solve.schedule }

  it "zlepší penalizaci a zachová platnost rozvrhu" do
    best, stats = described_class.new(problem, seed: 1, iterations: 15_000).improve(initial)

    expect(stats.initial_cost).to eq(penalty.total(initial))
    expect(stats.final_cost).to be < stats.initial_cost
    expect(hard_violations(problem, best)).to be_empty
  end

  it "průběžně počítaná penalizace odpovídá přepočtu od nuly" do
    best, stats = described_class.new(problem, seed: 5, iterations: 5_000).improve(initial)
    expect(stats.final_cost).to eq(penalty.total(best))
  end

  it "nemění vstupní rozvrh" do
    snapshot = initial.dup
    described_class.new(problem, iterations: 2_000).improve(initial)
    expect(initial).to eq(snapshot)
  end

  it "je deterministické pro daný seed" do
    a, = described_class.new(problem, seed: 9, iterations: 3_000).improve(initial)
    b, = described_class.new(problem, seed: 9, iterations: 3_000).improve(initial)
    expect(a).to eq(b)
  end

  it "skončí hned, jakmile dosáhne nulové penalizace" do
    # Jedna hodina týdně: jakýkoli slot mimo „avoid“ je optimum.
    small = build_problem("teachers" => [{ "id" => "t1", "avoid" => ["Po"] }],
                          "classes" => [{ "id" => "1A", "size" => 20,
                                          "lessons" => [{ "subject" => "M", "teacher" => "t1", "hours" => 1 }] }])
    start = schedule_with(small, [[0, "Po:1"]])
    best, stats = described_class.new(small, iterations: 10_000).improve(start)

    expect(stats.final_cost).to eq(0)
    expect(stats.iterations).to be < 10_000
    expect(small.day_of(best.slot_of[0])).not_to eq(0)
  end

  it "odstraní díry, když to jde (malé zadání s jasným optimem)" do
    small = build_problem("periods" => 3,
                          "classes" => [{ "id" => "1A", "size" => 20, "lessons" => [
                            { "subject" => "M", "teacher" => "t1", "hours" => 3 }
                          ] }])
    start = schedule_with(small, [[0, "Po:1"], [1, "Po:3"], [2, "Út:2"]])
    expect(Timetable::Penalty.new(small).total(start)).to be_positive

    best, stats = described_class.new(small, seed: 2, iterations: 5_000).improve(start)
    expect(stats.final_cost).to eq(0)
    expect(Timetable::Penalty.new(small).breakdown(best)[:class_gap]).to eq(0)
  end
end
