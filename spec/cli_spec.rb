# frozen_string_literal: true

require "json"

RSpec.describe Timetable::CLI do
  def run_cli(*args)
    out = StringIO.new
    err = StringIO.new
    code = described_class.new(args, out:, err:).run
    [code, out.string, err.string]
  end

  let(:school) { File.join(EXAMPLES_DIR, "school.yml") }
  let(:impossible) { File.join(EXAMPLES_DIR, "impossible.yml") }

  it "vypíše rozvrh tříd jako tabulky a souhrn penalizace" do
    code, out, = run_cli("solve", school, "--iterations", "2000")

    expect(code).to eq(0)
    expect(out).to include("Třída 1A (28 žáků)", "Třída 2B (31 žáků)")
    expect(out).to include("┌", "│ Po", "│ 6. ")
    expect(out).to match(/Penalizace měkkých omezení: \d+/)
    expect(out).to match(/penalizace \d+ → \d+/)
  end

  it "umí zobrazit rozvrhy učitelů" do
    _, out, = run_cli("solve", school, "--iterations", "0", "--view", "teachers")
    expect(out).to include("Učitel Novák", "Učitel Dvořák")
    expect(out).not_to include("Třída 1A")
  end

  it "vrací pro stejný seed stejný výstup" do
    _, first, = run_cli("solve", school, "--seed", "4", "--iterations", "1000", "--json")
    _, second, = run_cli("solve", school, "--seed", "4", "--iterations", "1000", "--json")
    expect(JSON.parse(first)["lessons"]).to eq(JSON.parse(second)["lessons"])
  end

  it "vypíše JSON s umístěním každé hodiny" do
    code, out, = run_cli("solve", school, "--iterations", "500", "--json")
    data = JSON.parse(out)

    expect(code).to eq(0)
    expect(data["status"]).to eq("solved")
    expect(data["lessons"].size).to eq(100)
    expect(data["lessons"].first.keys).to contain_exactly("class", "subject", "teacher", "room", "day", "period")
    %w[class teacher room].each do |key|
      slots = data["lessons"].map { |l| [l[key], l["day"], l["period"]] }
      expect(slots.uniq.size).to eq(slots.size), "kolize podle #{key}"
    end
  end

  it "uloží HTML s rozvrhy tříd i učitelů" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "rozvrh.html")
      code, out, = run_cli("solve", school, "--iterations", "500", "--html", path)
      html = File.read(path)

      expect(code).to eq(0)
      expect(out).to include("HTML uloženo do #{path}")
      expect(html).to start_with("<!doctype html>")
      expect(html.scan("<table>").size).to eq(4 + 7)
      expect(html).to include("<title>Rozvrh ukázkové školy</title>", "Třída 1A", "Novák", "Matematika")
    end
  end

  it "vrátí kód 2 a důvody pro neřešitelný vstup" do
    code, out, err = run_cli("solve", impossible)
    expect(code).to eq(2)
    expect(out).to be_empty
    expect(err).to include("Rozvrh nelze sestavit", "učitel maly: 8 h")
  end

  it "check ověří vstup bez řešení" do
    expect(run_cli("check", school).first(2)).to eq([0, "Vstup je v pořádku: 4 tříd, 7 učitelů, 7 učeben, " \
                                                        "100 hodin týdně.\n"])
    expect(run_cli("check", impossible).first).to eq(2)
  end

  it "vrátí kód 3 při vyčerpání limitu uzlů" do
    code, _, err = run_cli("solve", school, "--node-limit", "3")
    expect(code).to eq(3)
    expect(err).to include("limit 3 uzlů")
  end

  it "vrátí kód 1 pro chybný vstup nebo volby" do
    expect(run_cli("solve", "neexistuje.yml").first).to eq(1)
    expect(run_cli("solve").first).to eq(1)
    expect(run_cli("solve", school, "--view", "rooms").first).to eq(1)
    expect(run_cli("solve", school, "--iterations", "-1").first).to eq(1)
    expect(run_cli("frobnicate").first).to eq(1)
  end

  it "vypíše nápovědu" do
    code, out, = run_cli("--help")
    expect(code).to eq(0)
    expect(out).to include("Použití: timetable solve|check")
  end
end

RSpec.describe Timetable::Renderers::Html do
  it "escapuje texty ze vstupu" do
    problem = build_problem("subjects" => [{ "id" => "M", "name" => "<script>alert(1)</script>" }])
    schedule = schedule_with(problem, [[0, "Po:1"], [1, "Út:1"], [2, "St:1"]])
    html = described_class.new(schedule, title: "A & B").render

    expect(html).not_to include("<script>")
    expect(html).to include("&lt;script&gt;", "<title>A &amp; B</title>")
  end
end
