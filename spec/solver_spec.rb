# frozen_string_literal: true

RSpec.describe Timetable::Solver do
  def solve(problem, **options)
    described_class.new(problem, **options).solve
  end

  describe "řešitelná zadání" do
    it "najde úplný rozvrh ukázkové školy bez jediné kolize" do
      problem = example_problem
      result = solve(problem)

      expect(result).to be_solved
      expect(result.schedule).to be_complete
      expect(hard_violations(problem, result.schedule)).to be_empty
      expect(result.schedule.violations).to be_empty
    end

    it "dá speciální předměty jen do učeben s vybavením a dostatečnou kapacitou" do
      problem = example_problem
      schedule = solve(problem).schedule
      chemistry = problem.lessons.select { |l| l.subject.id == "CH" }
      expect(chemistry.map { |l| problem.rooms[schedule.room_of[l.index]].id }.uniq).to eq(["lab"])

      big_class = problem.lessons.select { |l| l.school_class.id == "2B" }
      expect(big_class.map { |l| problem.rooms[schedule.room_of[l.index]].capacity }).to all(be >= 31)
    end

    it "respektuje nedostupnost učitelů a tříd" do
      problem = example_problem
      schedule = solve(problem).schedule
      dvorak = problem.lessons.select { |l| l.teacher.id == "dvorak" }
      expect(dvorak.map { |l| problem.days[problem.day_of(schedule.slot_of[l.index])] }).not_to include("St")
    end

    20.times do |seed|
      it "vyřeší náhodné zadání se zasazeným řešením (seed #{seed})" do
        classes = 2 + (seed % 3)
        problem = planted_problem(seed, classes:, teachers: classes + 1, rooms: classes + (seed % 2))
        result = solve(problem, seed:)

        expect(result).to be_solved, -> { result.reasons.join("; ") }
        expect(hard_violations(problem, result.schedule)).to be_empty
      end
    end

    it "zvládne zadání, kde musí zaplnit každý slot" do
      problem = build_problem(
        "periods" => 2,
        "rooms" => [{ "id" => "a", "capacity" => 30 }, { "id" => "b", "capacity" => 30 }],
        "teachers" => [{ "id" => "t1" }, { "id" => "t2" }],
        "classes" => [
          { "id" => "1A", "size" => 20, "lessons" => [{ "subject" => "M", "teacher" => "t1", "hours" => 3 },
                                                    { "subject" => "M", "teacher" => "t2", "hours" => 3 }] },
          { "id" => "1B", "size" => 20, "lessons" => [{ "subject" => "M", "teacher" => "t2", "hours" => 3 },
                                                    { "subject" => "M", "teacher" => "t1", "hours" => 3 }] }
        ]
      )
      result = solve(problem)
      expect(result).to be_solved
      expect(hard_violations(problem, result.schedule)).to be_empty
    end
  end

  describe "neřešitelná zadání" do
    it "odhalí přetíženého učitele ještě před prohledáváním" do
      result = solve(example_problem("impossible.yml"))

      expect(result).to be_infeasible
      expect(result.stats[:nodes]).to eq(0)
      expect(result.reasons).to include(a_string_matching(/učitel maly: 8 h, ale jen 6/))
    end

    it "odhalí předmět, pro který neexistuje vhodná učebna" do
      result = solve(example_problem("impossible.yml"))
      expect(result.reasons).to include(a_string_matching(/3C CH .*žádná učebna/))
    end

    it "odhalí přeplněnou třídu" do
      problem = build_problem(
        "classes" => [{ "id" => "1A", "size" => 20, "unavailable" => ["Po", "Út"],
                        "lessons" => [{ "subject" => "M", "teacher" => "t1", "hours" => 5 }] }]
      )
      expect(solve(problem).reasons).to include(a_string_matching(/třída 1A: 5 h, ale jen 4/))
    end

    it "odhalí přetíženou jedinou vhodnou učebnu" do
      problem = build_problem(
        "periods" => 1,
        "rooms" => [{ "id" => "lab", "capacity" => 30, "features" => ["lab"] }, { "id" => "101", "capacity" => 30 }],
        "teachers" => [{ "id" => "t1" }, { "id" => "t2" }],
        "subjects" => [{ "id" => "CH", "requires" => ["lab"] }],
        "classes" => [
          { "id" => "1A", "size" => 20, "lessons" => [{ "subject" => "CH", "teacher" => "t1", "hours" => 2 }] },
          { "id" => "1B", "size" => 20, "lessons" => [{ "subject" => "CH", "teacher" => "t2", "hours" => 2 }] }
        ]
      )
      expect(solve(problem).reasons).to eq(["učebna lab: 4 h může proběhnout jen v ní, ale má jen 3 použitelných slotů"])
    end

    it "dokáže neřešitelnost vyčerpávajícím prohledáním, když jednoduché podmínky projdou" do
      # Učitel t1 učí tři třídy po jedné hodině. Třídy 1A a 1B mohou jen
      # v pondělí 1. hodinu, 1C jen v pondělí 2.–4. Učitel má dohromady
      # 3 použitelné sloty na 3 hodiny, každá třída má slot pro svou hodinu,
      # takže holubníkové podmínky projdou – ale 1A a 1B se o učitele přetahují.
      lesson = [{ "subject" => "M", "teacher" => "t1", "hours" => 1 }]
      problem = build_problem(
        "rooms" => [{ "id" => "a", "capacity" => 30 }, { "id" => "b", "capacity" => 30 }],
        "classes" => [
          { "id" => "1A", "size" => 20, "unavailable" => ["Po:2-4", "Út", "St"], "lessons" => lesson },
          { "id" => "1B", "size" => 20, "unavailable" => ["Po:2-4", "Út", "St"], "lessons" => lesson },
          { "id" => "1C", "size" => 20, "unavailable" => ["Po:1", "Út", "St"], "lessons" => lesson }
        ]
      )
      expect(Timetable::Feasibility.check(problem)).to be_empty

      result = solve(problem)
      expect(result).to be_infeasible
      expect(result.stats[:nodes]).to be_positive
      expect(result.reasons.first).to match(/prošlo celý stavový prostor/)
    end

    it "vrátí :limit, když nestihne rozhodnout v limitu uzlů" do
      result = solve(example_problem, node_limit: 5)
      expect(result.status).to eq(:limit)
      expect(result.schedule).to be_nil
    end
  end

  describe "determinismus" do
    it "dá pro stejný seed stejný rozvrh" do
      problem = example_problem
      expect(solve(problem, seed: 7).schedule).to eq(solve(problem, seed: 7).schedule)
    end

    it "s jiným seedem může najít jiný rozvrh" do
      problem = example_problem
      schedules = [1, 2, 3].map { |seed| solve(problem, seed:).schedule }
      expect(schedules.uniq.size).to be > 1
    end
  end
end
