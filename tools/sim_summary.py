#!/usr/bin/env python3
"""Summarize tools/sim.sh results (one JSON object per line).

    tools/sim_summary.py results.jsonl [expected_runs_per_monster]

One summary per monster and threat (the rows' "monster" id and "threat", in
order of first appearance; rows from before the roster count as Grount, rows
from before Opponent Threat as threat 0), so an OUT= file of MONSTER=all
THREAT=all summarizes the same way sim.sh printed it. Hero deaths are
attributed to the monster by each row's "monster_name" (the spawned monster
node's name, the "by" of the deaths it caused).

Exit 1 when a group has fewer rows than expected_runs_per_monster (a match
crashed or never reported), or when a row contradicts itself: a Monster win
before the time cap with a hero still alive (the result was written before
the deciding death was counted).
"""
import json, statistics, sys
from collections import Counter

DEFAULT_MONSTER = ("grount", "Grount")


def med(xs): return f"{statistics.median(xs):.0f}s" if xs else "-"
def q(xs, k):
    xs = sorted(xs); return f"{xs[int(k * (len(xs) - 1))]:.0f}s" if xs else "-"


def check(rows, expected):
    """Problems of one group, as lines: missing rows, rows that contradict themselves."""
    problems = []
    if expected and len(rows) < expected:
        problems.append(f"only {len(rows)} of {expected} matches reported a result")
    for r in rows:
        if (r["reason"] == "end" and r["winner"] == "Monster" and r["game_clock"] < 599.0
                and r.get("heroes_alive", 0) != 0):
            problems.append(f"seed {r['seed']}: a Monster win at {r['game_clock']}s with heroes_alive {r['heroes_alive']}")
    return problems


def summarize(rows, expected):
    def pct(n): return f"{100.0 * n / len(rows):.0f}%"
    monster_id = rows[0].get("monster") or DEFAULT_MONSTER[0]
    monster_name = rows[0].get("monster_name") or DEFAULT_MONSTER[1]

    heroes = sum(1 for r in rows if r["winner"] == "Heroes")
    monster = sum(1 for r in rows if r["winner"] == "Monster")
    capped = sum(1 for r in rows if r["reason"] == "cap")
    timeouts = sum(1 for r in rows if r["winner"] == "Monster" and r["game_clock"] >= 599.0)
    lengths = [r["t"] for r in rows]
    contact = [r["first_contact"] for r in rows if r["first_contact"] >= 0]
    first_death = [r["hero_deaths"][0]["t"] for r in rows if r["hero_deaths"]]
    stage_at_first_death = [r["hero_deaths"][0]["stage"] for r in rows if r["hero_deaths"]]
    evo2 = [e["t"] for r in rows for e in r["evolutions"] if e["stage"] == 2]
    evo3 = [e["t"] for r in rows for e in r["evolutions"] if e["stage"] == 3]
    final_stage = [r["monster_stage"] for r in rows]

    threat = rows[0].get("threat", 0)
    power = sorted(r.get("power", 0) for r in rows)
    print(f"runs: {len(rows)}/{expected or len(rows)}   side: {rows[0]['side']}   monster: {monster_id} ({monster_name})"
          f"   threat: {threat} (played side's power ranks {power[0]}" + (f"-{power[-1]})" if power[-1] != power[0] else ")"))
    step, lod = rows[0].get("step_hz", 60.0), rows[0].get("lod", True)
    if step != 60.0 or not lod:
        print(f"step: {step:g} game steps per second (sims: 60), mob AI LOD {'on' if lod else 'off'}")
    print(f"winner: heroes {pct(heroes)}  monster {pct(monster)} (of which timeout {timeouts})  undecided(cap) {capped}")
    print(f"match length: median {med(lengths)}  p10 {q(lengths, .1)}  p90 {q(lengths, .9)}")
    print(f"first hero<->monster contact: median {med(contact)}  ({len(contact)} runs)")
    print(f"first hero death: median {med(first_death)}  monster stage then: " +
          ", ".join(f"S{s}:{stage_at_first_death.count(s)}" for s in (1, 2, 3)))
    print(f"evolution: stage2 median {med(evo2)} ({len(evo2)} runs)  stage3 median {med(evo3)} ({len(evo3)} runs)")
    print("final monster stage: " + ", ".join(f"S{s}:{final_stage.count(s)}" for s in (1, 2, 3)))
    print(f"damage: heroes->monster median {statistics.median(r['hero_dmg_to_monster'] for r in rows):.0f}"
          f"  monster->heroes median {statistics.median(r['monster_dmg_to_heroes'] for r in rows):.0f}")
    killers = Counter()
    for r in rows:
        name = r.get("monster_name") or DEFAULT_MONSTER[1]
        for d in r["hero_deaths"]:
            k = d["by"]
            killers["monster" if k == name else "mob:" + k.rstrip("0123456789@") if k else "?"] += 1
    print("hero deaths by: " + ", ".join(f"{k} {v}" for k, v in killers.most_common()))
    deaths = [d for r in rows for d in r["hero_deaths"]]
    if deaths and "allies_500" in deaths[0]:
        alone = sum(1 for d in deaths if d["allies_500"] == 0)
        helped = sum(1 for d in deaths if d["allies_fighting"] > 0)
        print(f"hero deaths: {len(deaths)}  alone(no ally<500px) {alone}  ally fighting nearby {helped}"
              f"  median attackers {statistics.median(d['attackers'] for d in deaths):.0f}"
              f"  median level {statistics.median(d['level'] for d in deaths):.0f}")
    if "monster_killer" in rows[0]:
        mk = Counter(r["monster_killer"] for r in rows if r["monster_killer"])
        taken = {k: statistics.median(r["monster_dmg_taken"][k] for r in rows) for k in ("heroes", "mobs", "other")}
        print("monster deaths by: " + (", ".join(f"{k} {v}" for k, v in mk.most_common()) or "-") +
              "  damage taken median: " + ", ".join(f"{k} {v:.0f}" for k, v in taken.items()))
    print(f"mob kills: monster median {statistics.median(r['mob_kills_monster'] for r in rows):.0f}"
          f"  heroes median {statistics.median(r['mob_kills_heroes'] for r in rows):.0f}")
    paced = [r["pace"] for r in rows if "pace" in r]
    if paced:
        print(pace_line(paced))
    fights = [r["fight"] for r in rows if r.get("fight", {}).get("length", 0) > 0]
    if fights:
        for line in fight_lines(fights):
            print(line)


def fight_lines(fights):
    """The rows' "fight" (tools/fight_stats.gd) over the matches with a
    contact: how long the two sides were at it, separate clashes (apart by 4 s
    without a hit), changes of the lead; then per fighter the share of its
    fight time it stood still, its mean distance to the enemy, and per match
    how often it stepped out and came back (returns) and recovered from low HP
    (comebacks)."""
    med, mean = statistics.median, statistics.mean
    lines = [f"fight: first contact to end median {med(f['length'] for f in fights):.0f}s"
             f"  clashes {mean(f['clashes'] for f in fights):.1f}"
             f"  lead changes {mean(f['lead_changes'] for f in fights):.1f}"]
    for name in sorted({n for f in fights for n in f["fighters"]}, key=lambda n: (n == "monster", n)):
        rows = [f["fighters"][name] for f in fights if f["fighters"].get(name, {}).get("near_s", 0) > 0]
        if not rows:
            continue
        near = sum(r["near_s"] for r in rows)
        lines.append(f"  {name:8} still {sum(r['still'] * r['near_s'] for r in rows) / near:4.0%}"
                     f"  distance {sum(r['dist'] * r['near_s'] for r in rows) / near:4.0f} px"
                     f"  returns {sum(r['returns'] for r in rows) / len(fights):4.1f}"
                     f"  comebacks {sum(r['comebacks'] for r in rows) / len(fights):.1f}"
                     f"  in the fight {near / len(fights):3.0f}s")
    return lines


def pace_line(paced):
    """One line from the rows' "pace" (tools/sim_match.gd), median (p90) over
    the rows: the heroes view unless named, real seconds at the base speed
    unless "fast". quiet = the share of the match in stretches of 10 real s or
    more with no hit in view (12 game s at the base speed, 24 on fast);
    longest = the longest such gap; first fight = the first hit in the heroes
    view (">10s" counts the later ones and matches without any); contact share
    = first hero-monster contact / match length; kills still = the longest
    gap between two hero-side mob kills (the kills chip)."""
    def pq(xs, fmt):
        xs = sorted(xs)
        return f"{fmt.format(statistics.median(xs))} (p90 {fmt.format(xs[int(.9 * (len(xs) - 1))])})"
    pct, sec = "{:.0%}", "{:.0f}s"
    hero = [p["heroes"] for p in paced]
    fights = [p["first_fight_real"] for p in paced]
    late = sum(1 for f in fights if f < 0 or f > 10.0)
    shares = [p["first_contact_share"] for p in paced if p["first_contact_share"] >= 0]
    contact = f"{statistics.median(shares):.2f}" if shares else "-"
    no_fight = [f if f >= 0 else 999.0 for f in fights]
    return (f"pace: quiet {pq([h['base']['share'] for h in hero], pct)}"
            f" longest {pq([h['base']['longest_real'] for h in hero], sec)}"
            f" | fast quiet {pq([h['fast']['share'] for h in hero], pct)}"
            f" longest {pq([h['fast']['longest_real'] for h in hero], sec)}"
            f" | first fight median {statistics.median(no_fight):.1f}s max {max(no_fight):.1f}s, >10s {late}"
            f" | contact share {contact}"
            f" | kills still {statistics.median(p['kills_still_longest_real'] for p in paced):.0f}s"
            f" | monster view quiet {statistics.median(p['monster']['base']['share'] for p in paced):.0%}"
            f" | hero kills {statistics.median(p['hero_kills_per_min'] for p in paced):.1f}/min")


path = sys.argv[1]
expected = int(sys.argv[2]) if len(sys.argv) > 2 else 0
groups = {}
for line in open(path):
    if line.strip():
        row = json.loads(line)
        key = (row.get("monster") or DEFAULT_MONSTER[0], row.get("threat", 0))
        groups.setdefault(key, []).append(row)
if not groups:
    print("no results (did the sim crash? run one seed by hand)"); sys.exit(1)
status = 0
for i, rows in enumerate(groups.values()):
    if i:
        print()
    summarize(rows, expected)
    for problem in check(rows, expected):
        print(f"  PROBLEM: {problem}", file=sys.stderr)
        status = 1
sys.exit(status)
