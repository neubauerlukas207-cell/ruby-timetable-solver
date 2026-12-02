# ruby-timetable-solver

[![CI](https://github.com/neubauerlukas207-cell/ruby-timetable-solver/actions/workflows/ci.yml/badge.svg)](https://github.com/neubauerlukas207-cell/ruby-timetable-solver/actions/workflows/ci.yml)

Generátor školního rozvrhu v Ruby bez běhových závislostí. Rozvrh řeší jako **úlohu s omezujícími podmínkami (CSP)**: **backtracking s MRV a forward checkingem** najde rozvrh bez kolizí, **simulované žíhání** ho pak vylepší podle měkkých omezení (díry, přetížené dny, přání učitelů).

**Živá ukázka HTML exportu:** https://neubauerlukas207-cell.github.io/ruby-timetable-solver/ (generuje ji CI z [`examples/school.yml`](examples/school.yml))

```
$ bin/timetable solve examples/school.yml --seed 42 --html rozvrh.html
Třída 1A (28 žáků)
┌────┬──────────────────┬──────────────────┬──────────────────┬──────────────────┬──────────────────┐
│    │ Po               │ Út               │ St               │ Čt               │ Pá               │
├────┼──────────────────┼──────────────────┼──────────────────┼──────────────────┼──────────────────┤
│ 1. │ CJ svobodova 102 │                  │ TV kucera gym    │                  │ M novak 103      │
│ 2. │ ZE cerna 103     │ CJ svobodova 103 │ F cerna 103      │ D dvorak 103     │ AJ dvorak 103    │
│ 3. │ CH prochazka lab │ F cerna 101      │ BI prochazka lab │ CJ svobodova 102 │ CJ svobodova 103 │
│ 4. │ AJ dvorak 103    │ ZE cerna 102     │ M novak 101      │ AJ dvorak 103    │ CH prochazka lab │
│ 5. │ BI prochazka lab │ IVT horak PC     │                  │ TV kucera gym    │ D dvorak 102     │
│ 6. │ M novak 101      │ IVT horak PC     │                  │ M novak 103      │                  │
└────┴──────────────────┴──────────────────┴──────────────────┴──────────────────┴──────────────────┘
…
Penalizace měkkých omezení: 0
  díry ve třídách              0 × 10 = 0
  díry u učitelů               0 × 3 = 0
  předmět nad denní limit      0 × 8 = 0
  nevhodné hodiny učitelů      0 × 4 = 0
Backtracking: 119 uzlů, žíhání: 13937 iterací, penalizace 163 → 0, 0.41 s
HTML uloženo do rozvrh.html
```

Neřešitelné zadání se pozná a program řekne proč:

```
$ bin/timetable solve examples/impossible.yml
Rozvrh nelze sestavit:
  - 3C CH (velka): žádná učebna nemá dost míst a potřebné vybavení
  - učitel maly: 8 h, ale jen 6 použitelných slotů
$ echo $?
2
```

## Vstup

Zadání je YAML: časová mřížka, učebny s kapacitou a vybavením, učitelé, předměty a třídy s hodinovými dotacemi. Celý příklad je v [`examples/school.yml`](examples/school.yml).

```yaml
days: [Po, Út, St, Čt, Pá]
periods: 6
max_per_day: 2                     # výchozí limit hodin předmětu za den

rooms:
  - { id: "101", capacity: 30 }
  - { id: lab, capacity: 32, features: [lab] }

teachers:
  - id: novak
    unavailable: ["Pá:5-6"]        # tvrdé omezení: "Po", "Po:3", "Po:2-4"
    avoid: ["Po:1"]                # přání (měkké omezení)

subjects:
  - { id: M, name: Matematika, max_per_day: 1 }
  - { id: CH, name: Chemie, requires: [lab] }

classes:
  - id: 1A
    size: 28
    unavailable: ["Pá:6"]
    lessons:
      - { subject: M, teacher: novak, hours: 4 }
      - { subject: CH, teacher: novak, hours: 2 }

weights: { class_gap: 10, teacher_gap: 3, subject_overload: 8, teacher_avoid: 4 }
```

Chyby ve vstupu se hlásí všechny najednou (neznámý učitel, duplicitní id, slot mimo mřížku, záporná váha…).

## Jak to funguje

```
 YAML ─► Loader ─► Problem (hodiny + domény) ─► Feasibility ─► Solver ─► Annealer ─► terminál / HTML / JSON
                                                 (holubník)     (CSP)     (žíhání)
```

| Část | Soubor | Co dělá |
|---|---|---|
| Model | `model.rb`, `problem.rb` | každá hodina dotace je proměnná; její doména je součin povolených slotů × vhodných učeben |
| Načtení | `loader.rb` | validace YAML, převod zápisu slotů, domény hodin (kapacita, vybavení, nedostupnost učitele i třídy) |
| Rychlé důkazy | `feasibility.rb` | princip holubníku pro učitele, třídy a jedinou možnou učebnu – neřešitelnost se často pozná bez prohledávání |
| Solver | `solver.rb` | backtracking, MRV, forward checking, odstranění symetrií, limit uzlů |
| Penalizace | `penalty.rb` | měkká omezení rozložená po dvojicích (třída, den) a (učitel, den) |
| Žíhání | `annealer.rb` | přesuny a výměny hodin, které zachovávají tvrdá omezení |
| Výstup | `renderers/` | tabulky v terminálu, samostatný HTML soubor (světlý i tmavý režim), JSON |

### Tvrdá omezení (solver)

Učitel, třída ani učebna nesmí mít dvě hodiny najednou, učebna musí mít dost míst a potřebné vybavení, nedostupné sloty jsou zakázané.

- **MRV** – větví se vždy na hodině s nejmenší zbývající doménou; při shodě na té, která má nejvíc sousedů (stejný učitel nebo třída).
- **Forward checking** – po umístění hodiny se z domén ostatních hned odstraní kolidující hodnoty (stejný slot u sousedů, stejná dvojice slot + učebna u ostatních). Prázdná doména = okamžitý návrat. Odstraněné hodnoty se ukládají na zásobník a při návratu vracejí.
- **Odstranění symetrií** – čtyři hodiny matematiky 1A u stejného učitele jsou zaměnitelné, proto musí mít rostoucí sloty. Bez toho by důkaz neřešitelnosti procházel všech 4! permutací.
- **Pořadí hodnot** – napřed levnější podle odhadu měkkých omezení (předmět už ten den je, učitel se slotu vyhýbá, pozdní hodina) a nejvhodnější učebna (nejmenší, bez zbytečného vybavení). Shody rozhoduje generátor se zadaným seedem, takže **stejný seed = stejný rozvrh**.
- **Výsledek** je `:solved`, `:infeasible` (s důvodem – holubník, nebo vyčerpané prohledávání) nebo `:limit`, když nestihne rozhodnout v limitu uzlů.

### Měkká omezení (žíhání)

| Omezení | Váha (výchozí) |
|---|---|
| díra v rozvrhu třídy | 10 |
| díra v rozvrhu učitele | 3 |
| hodina předmětu nad `max_per_day` | 8 |
| hodina ve slotu, kterému se učitel chce vyhnout | 4 |

Žíhání střídá dva tahy: **přesun** hodiny do jiného slotu (do nejvhodnější volné učebny) a **výměnu** slotů dvou hodin téže třídy. Tah, který by porušil tvrdé omezení, se rovnou zahodí. Změna penalizace se počítá jen z dotčených dvojic (třída, den) a (učitel, den), ne z celého rozvrhu. Horší tah se přijme s pravděpodobností `exp(−Δ/T)`, teplota klesá geometricky a vrací se nejlepší nalezený rozvrh. Na ukázkové škole spadne penalizace ze 163 na 0.

## Spuštění

Potřeba je Ruby 3.3+.

```bash
bundle install
bin/timetable solve examples/school.yml                       # rozvrhy tříd
bin/timetable solve examples/school.yml --view teachers       # rozvrhy učitelů (classes | teachers | all)
bin/timetable solve examples/school.yml --html rozvrh.html    # HTML export
bin/timetable solve examples/school.yml --json                # strojově čitelný výstup
bin/timetable solve examples/school.yml --seed 7 --iterations 50000 --node-limit 500000
bin/timetable check examples/school.yml                       # jen validace a rychlé důkazy
```

Návratové kódy: `0` hotovo, `1` chybný vstup nebo volby, `2` rozvrh neexistuje, `3` vyčerpán limit uzlů.

Jako knihovna:

```ruby
require_relative "lib/timetable"

problem = Timetable.load("examples/school.yml")
result = Timetable.solve(problem, seed: 42, iterations: 20_000)
puts Timetable::Renderers::Terminal.new(result.schedule).render if result.solved?
```

## Testy

```bash
bundle exec rspec       # 67 testů
bundle exec rubocop
```

- **Platnost každého řešení** – nezávislý kontrolor v testech (nepoužívá pomocné tabulky solveru) ověří, že žádný učitel, třída ani učebna nemá kolizi, sedí kapacita, vybavení a nedostupnosti.
- **Zadání se zasazeným řešením** – generátor nejdřív náhodně vyplní platný rozvrh a teprve z něj odvodí dotace, učebny a nedostupnosti. Solver musí každé takové zadání vyřešit (20 seedů, 2–4 třídy).
- **Neřešitelné vstupy** – přetížený učitel, třída a jediná vhodná učebna (holubník), předmět bez vhodné učebny a zadání, které projde všemi rychlými podmínkami a neřešitelnost dokáže až vyčerpávající prohledávání.
- **Penalizace** – ručně sestavené rozvrhy s přesně spočítanými dírami a přetíženími; lokální přepočet po tahu se musí rovnat rozdílu celkové penalizace.
- **Žíhání** – zlepší penalizaci, zachová tvrdá omezení, nemění vstup, je deterministické, na malém zadání najde optimum.
- **CLI** – výstup, HTML (včetně escapování), JSON, návratové kódy.

Že testy opravdu hlídají, jsem ověřil zanesenými chybami: vypnutí kontroly kolize učeben ve forward checkingu shodilo 22 testů, posunutý výpočet děr o jedničku 7 testů.

CI navíc spustí CLI na ukázkovém YAML, z JSON výstupu znovu ověří, že nikde není kolize, zkontroluje, že stejný seed dá bajtově stejný výstup a že neřešitelné zadání vrátí kód 2. HTML export nasadí na GitHub Pages.

## Omezení a další kroky

- Hodiny jsou jednohodinové; dvouhodinové bloky (laboratorní práce) a dělení tříd na skupiny zatím nejsou.
- Rychlé důkazy neřešitelnosti jsou jen nutné podmínky – u velkých neřešitelných zadání může backtracking narazit na limit uzlů a vrátit `:limit` místo důkazu.
- Žíhání nepřesouvá hodiny mezi učebnami ve stejném slotu; další by byly tahy typu Kempeho řetězec a paralelní běh s více seedy.
