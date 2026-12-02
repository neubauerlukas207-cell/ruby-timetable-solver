# frozen_string_literal: true

RSpec.describe Timetable::Loader do
  def load_errors(**overrides)
    described_class.from_hash(problem_hash(**overrides))
    raise "očekávána InputError"
  rescue Timetable::InputError => e
    e.problems
  end

  describe "ukázkový vstup" do
    subject(:problem) { example_problem }

    it "načte všechny zdroje a rozloží dotace na jednotlivé hodiny" do
      expect(problem.days).to eq(%w[Po Út St Čt Pá])
      expect(problem.periods).to eq(6)
      expect(problem.classes.map(&:id)).to eq(%w[1A 1B 2A 2B])
      expect(problem.rooms.map(&:id)).to include("101", "lab", "gym")
      expect(problem.lessons.size).to eq(100)
      expect(problem.lessons.count { |l| l.school_class.id == "1A" && l.subject.id == "M" }).to eq(4)
    end

    it "převede nedostupnost a preference na sloty" do
      novak = problem.teachers.find { |t| t.id == "novak" }
      friday = problem.days.index("Pá")
      expect(novak.unavailable).to eq(Set[problem.slot_at(friday, 4), problem.slot_at(friday, 5)])
      expect(novak.avoid).to eq(Set[problem.slot_at(0, 0)])

      dvorak = problem.teachers.find { |t| t.id == "dvorak" }
      expect(dvorak.unavailable.size).to eq(6)
    end

    it "spočítá doménu hodiny podle kapacity, vybavení a nedostupnosti" do
      chem_2b = problem.lessons.find { |l| l.school_class.id == "2B" && l.subject.id == "CH" }
      expect(chem_2b.allowed_rooms.map { |r| problem.rooms[r].id }).to eq(["lab"])

      math_2b = problem.lessons.find { |l| l.school_class.id == "2B" && l.subject.id == "M" }
      # 2B má 31 žáků – vejde se jen do 104 a speciálních učeben
      expect(math_2b.allowed_rooms.map { |r| problem.rooms[r].id }).to eq(%w[104 lab PC gym])
      # Novák nemůže v pátek 5.–6., třída 2B nemá pátou šestou hodinu
      expect(math_2b.allowed_slots.size).to eq(30 - 2)
    end

    it "očísluje zaměnitelné hodiny jedné skupiny" do
      group = problem.lessons.select { |l| l.group == "1A/CJ/svobodova" }
      expect(group.map(&:ordinal)).to eq([0, 1, 2, 3])
    end
  end

  describe "zápis slotů" do
    it "rozumí celému dni, jedné hodině i rozsahu" do
      problem = build_problem("teachers" => [{ "id" => "t1", "unavailable" => ["Po", "Út:2", "St:3-4"] }])
      labels = problem.teachers.first.unavailable.sort.map { |s| problem.slot_label(s) }
      expect(labels).to eq(["Po 1.", "Po 2.", "Po 3.", "Po 4.", "Út 2.", "St 3.", "St 4."])
    end

    it "odmítne neznámý den a hodinu mimo mřížku" do
      errors = load_errors("teachers" => [{ "id" => "t1", "unavailable" => ["Ne:1", "Po:5", "Út:3-2"] }])
      expect(errors).to include(a_string_matching(/neznámý den v 'Ne:1'/))
      expect(errors).to include(a_string_matching(/neplatný rozsah hodin v 'Po:5'/))
      expect(errors).to include(a_string_matching(/neplatný rozsah hodin v 'Út:3-2'/))
    end
  end

  describe "chyby ve vstupu" do
    it "nahlásí všechny problémy najednou" do
      errors = load_errors(
        "rooms" => [{ "id" => "101", "capacity" => 0 }, { "id" => "101", "capacity" => 20 }],
        "classes" => [{ "id" => "1A", "size" => 20, "lessons" => [
          { "subject" => "X", "teacher" => "nikdo", "hours" => 2 },
          { "subject" => "M", "teacher" => "t1", "hours" => 0 }
        ] }]
      )
      expect(errors).to include(
        a_string_matching(/duplicitní id 101/),
        a_string_matching(/capacity musí být kladné/),
        a_string_matching(/neznámý předmět 'X'/),
        a_string_matching(/neznámý učitel 'nikdo'/),
        a_string_matching(/hours musí být kladné/)
      )
    end

    it "odmítne neznámou nebo zápornou váhu" do
      errors = load_errors("weights" => { "class_gap" => -1, "lunch" => 3 })
      expect(errors).to contain_exactly(a_string_matching(/class_gap musí být nezáporné/),
                                        a_string_matching(/neznámá váha 'lunch'/))
    end

    it "odmítne chybějící sekce a nesmyslný počet hodin" do
      expect(load_errors("periods" => 0)).to include(a_string_matching(/periods/))
      expect(load_errors("rooms" => [])).to include(a_string_matching(/rooms: musí být neprázdný/))
      expect(load_errors("teachers" => "t1")).to include(a_string_matching(/teachers: musí být neprázdný/))
    end

    it "přepíše výchozí váhy jen v uvedených položkách" do
      problem = build_problem("weights" => { "class_gap" => 25 })
      expect(problem.weights).to eq(Timetable::Problem::DEFAULT_WEIGHTS.merge(class_gap: 25))
    end

    it "hlásí neexistující soubor a rozbitý YAML jako InputError" do
      expect { Timetable.load("neexistuje.yml") }.to raise_error(Timetable::InputError, /neexistuje/)

      Dir.mktmpdir do |dir|
        path = File.join(dir, "bad.yml")
        File.write(path, "days: [Po, Út\nperiods: 6\n")
        expect { Timetable.load(path) }.to raise_error(Timetable::InputError, /syntaxe YAML/)
      end
    end
  end
end
