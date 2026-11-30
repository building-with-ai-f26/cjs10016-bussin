"""Score Bussin's search eval against the rubric in cases.json.

    python3 tools/eval/score.py tools/eval/before.json tools/eval/after.json

Prints a scorecard (Markdown) comparing each results file, case by case.
The results files come from ios/BussinTests/SearchEvalTests.swift.
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def meters(lat1, lon1, lat2, lon2):
    dx = (lon2 - lon1) * 111_320 * math.cos(math.radians(lat1))
    dy = (lat2 - lat1) * 111_132
    return math.hypot(dx, dy)


def score(case, r):
    """Pass/fail on each rule, plus a short reason for anything that failed."""
    place = r.get("place")
    verdict = r.get("verdict")
    options = r.get("options") or []
    message = r.get("emptyMessage")
    call = case["call"]
    why = []

    # R1 Right place first
    if case["meant"]:
        r1 = bool(place) and meters(case["lat"], case["lon"], place["lat"], place["lon"]) <= case["radius"]
        if not r1:
            why.append("top result: " + (place["name"] + ", " + place["subtitle"] if place else "nothing"))
    else:
        r1 = place is None or verdict == "tooFar"
        if not r1:
            why.append("offered " + place["name"] + " as if the shuttles serve it")

    # R2 Never stuck
    if case["meant"]:
        r2 = any(case["listMatch"].lower() in s.lower() for s in r["suggestions"][:3]) or bool(message)
        if not r2:
            why.append("not in the first three rows")
    else:
        r2 = bool(message) or verdict == "tooFar"
        if not r2:
            why.append("blank list, no message")

    # R3 Right call
    if "none" in call:
        r3 = verdict in (None, "tooFar") and not options
    elif not r1:
        r3 = False
    elif "shuttle" in call:
        r3 = verdict == "shuttle" and bool(options) and options[0]["route"] in call["shuttle"]
    elif "walk" in call:
        r3 = verdict == "walk"
    else:
        r3 = verdict in ("walk", "shuttle")
    if not r3:
        why.append("call: " + (verdict or "no answer"))

    # R4 Specific
    if verdict == "shuttle":
        o = options[0] if options else {}
        r4 = all(o.get(k) not in (None, "?") for k in ("route", "board", "alight", "totalMinutes"))
    elif verdict == "walk":
        r4 = r.get("walkMinutes") is not None
    elif verdict == "tooFar":
        r4 = bool(r.get("answer"))
    else:
        r4 = bool(message)
    if not r4:
        why.append("nothing on screen")
    return [r1, r2, r3, r4], why


def main(paths):
    cases = json.load(open(os.path.join(HERE, "cases.json")))["cases"]
    runs = []
    for p in paths:
        results = {r["query"]: r for r in json.load(open(p))["results"]}
        runs.append((os.path.splitext(os.path.basename(p))[0], results))

    names = [n for n, _ in runs]
    print("| # | Input | Kind | " + " | ".join(f"{n} (of 4)" for n in names) + " | What changed |")
    print("|---|---|---|" + "---|" * len(names) + "---|")
    totals = [0] * len(runs)
    by_rule = [[0] * 4 for _ in runs]
    for i, case in enumerate(cases, 1):
        cells, notes = [], []
        for k, (name, results) in enumerate(runs):
            passes, why = score(case, results[case["query"]])
            totals[k] += sum(passes)
            for j, p in enumerate(passes):
                by_rule[k][j] += p
            cells.append(f"{sum(passes)} ({''.join('✓' if p else '✗' for p in passes)})")
            if why:
                notes.append(f"{name}: " + "; ".join(why))
        print(f"| {i} | `{case['query']}` | {case['kind']} | " + " | ".join(cells) + " | " + (" · ".join(notes) or "") + " |")
    print()
    for k, name in enumerate(names):
        rules = ", ".join(f"R{j + 1} {by_rule[k][j]}/10" for j in range(4))
        print(f"**{name}: {totals[k]}/40** ({rules})")


if __name__ == "__main__":
    main(sys.argv[1:] or [os.path.join(HERE, "before.json"), os.path.join(HERE, "after.json")])
