#!/usr/bin/env python3
"""Score clig.dev audit verdicts against references/checklist.md.

usage: score.py VERDICTS.json [--baseline OLD.json] [--json]

VERDICTS.json:
  {"tool": "x", "commit": "abc123", "date": "2026-12-10",
   "verdicts": {"HLP-1": {"verdict": "pass", "evidence": "...", "reason": "..."}, ...}}
verdict is one of pass, partial, fail, na, unknown, waived.
na and waived need a reason; partial and fail need evidence.
Exits 2 when a rule has no verdict or a verdict is malformed.
"""
import json
import re
import sys
from pathlib import Path

CHECKLIST = Path(__file__).resolve().parent.parent / "references" / "checklist.md"
WEIGHT = {"must": 3, "soft": 1}
CREDIT = {"pass": 1.0, "partial": 0.5, "fail": 0.0}
VERDICTS = set(CREDIT) | {"na", "unknown", "waived"}
EFFORTS = ("tiny", "small", "medium", "large")


def load_rules():
    sections, rules, current = [], {}, None
    for line in CHECKLIST.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^## ([A-Z]{3}) — (.+)$", line)
        if m:
            current = m.group(1)
            sections.append((current, re.sub(r"\s*\(.*\)$", "", m.group(2))))
            continue
        m = re.match(r"^\| ([A-Z]{3}-\d+) \| (must|soft) \| (.+?) \|", line)
        if m:
            rules[m.group(1)] = {"section": current, "level": m.group(2), "rule": m.group(3)}
    return sections, rules


def grade(score):
    for floor, letter in ((90, "A"), (80, "B"), (70, "C"), (60, "D")):
        if score >= floor:
            return letter
    return "F"


def normalise(raw):
    v = raw.get("verdicts", raw)
    if isinstance(v, list):
        v = {item["id"]: item for item in v}
    return {k: (x if isinstance(x, dict) else {"verdict": x}) for k, x in v.items()}


def score(verdicts, sections, rules):
    out = {"sections": [], "counts": dict.fromkeys(sorted(VERDICTS), 0)}
    got_all = max_all = 0.0
    for code, name in sections:
        got = mx = 0.0
        counts = dict.fromkeys(sorted(VERDICTS), 0)
        for rid, r in rules.items():
            if r["section"] != code:
                continue
            v = verdicts[rid]["verdict"]
            counts[v] += 1
            out["counts"][v] += 1
            if v in CREDIT:
                w = WEIGHT[r["level"]]
                mx += w
                got += w * CREDIT[v]
        got_all += got
        max_all += mx
        out["sections"].append({
            "code": code, "name": name,
            "score": round(100 * got / mx) if mx else None,
            "counts": counts,
        })
    out["global"] = round(100 * got_all / max_all) if max_all else None
    out["grade"] = grade(out["global"]) if out["global"] is not None else "-"
    return out


def check(verdicts, rules):
    problems = []
    for rid in rules:
        if rid not in verdicts:
            problems.append(f"{rid}: no verdict")
    for rid, v in verdicts.items():
        if rid not in rules:
            problems.append(f"{rid}: not in the checklist")
            continue
        kind = v.get("verdict")
        if kind not in VERDICTS:
            problems.append(f"{rid}: verdict {kind!r} is not one of {sorted(VERDICTS)}")
        elif kind in ("na", "waived") and not v.get("reason"):
            problems.append(f"{rid}: {kind} needs a reason")
        elif kind in ("partial", "fail") and not v.get("evidence"):
            problems.append(f"{rid}: {kind} needs evidence")
        if v.get("effort") and v["effort"] not in EFFORTS:
            problems.append(f"{rid}: effort {v['effort']!r} is not one of {list(EFFORTS)}")
        if v.get("priority") and v["priority"] not in ("P1", "P2", "P3"):
            problems.append(f"{rid}: priority {v['priority']!r} is not P1, P2 or P3")
    return problems


def cell(score):
    return "–" if score is None else str(score)


def markdown(meta, result, base=None, changes=()):
    head = f"**Global: {cell(result['global'])}/100 ({result['grade']})**"
    if base and base["global"] is not None and result["global"] is not None:
        head += f" ({result['global'] - base['global']:+d} since {base.get('label', 'baseline')})"
    c = result["counts"]
    lines = [
        f"clig.dev audit of `{meta.get('tool', '?')}` at {meta.get('commit', '?')} ({meta.get('date', '?')})",
        "",
        head,
        f"{c['pass']} pass · {c['partial']} partial · {c['fail']} fail · {c['na']} n/a · "
        f"{c['waived']} waived · {c['unknown']} not verified",
        "",
        "| Section | Score | Pass | Partial | Fail | n/a | Waived | Unverified |"
        + (" Δ |" if base else ""),
        "|---|---:|---:|---:|---:|---:|---:|---:|" + ("---:|" if base else ""),
    ]
    prev = {s["code"]: s["score"] for s in base["sections"]} if base else {}
    for s in result["sections"]:
        k = s["counts"]
        row = (f"| {s['code']} {s['name']} | {cell(s['score'])} | {k['pass']} | {k['partial']} | "
               f"{k['fail']} | {k['na']} | {k['waived']} | {k['unknown']} |")
        if base:
            old = prev.get(s["code"])
            row += " – |" if old is None or s["score"] is None else f" {s['score'] - old:+d} |"
        lines.append(row)
    lines.append("")
    lines.append("Weights: must 3, soft 1; partial earns half. n/a, waived and unverified rules are left out of the score.")
    if changes:
        lines += ["", "Verdicts changed since the baseline:", ""]
        lines += [f"- {rid}: {old} → {new}" for rid, old, new in changes]
    return "\n".join(lines)


def main(argv):
    args = [a for a in argv if not a.startswith("--")]
    as_json = "--json" in argv
    base_path = None
    if "--baseline" in argv:
        i = argv.index("--baseline")
        base_path = argv[i + 1]
        args.remove(base_path)
    if len(args) != 1:
        print(__doc__, file=sys.stderr)
        return 2
    sections, rules = load_rules()
    raw = json.loads(Path(args[0]).read_text(encoding="utf-8"))
    verdicts = normalise(raw)
    problems = check(verdicts, rules)
    if problems:
        print("verdicts incomplete or malformed:", file=sys.stderr)
        for p in problems:
            print(f"  {p}", file=sys.stderr)
        return 2
    result = score(verdicts, sections, rules)
    base, changes = None, []
    if base_path:
        braw = json.loads(Path(base_path).read_text(encoding="utf-8"))
        bverdicts = normalise(braw)
        bverdicts = {k: v for k, v in bverdicts.items() if k in rules}
        for rid in rules:
            bverdicts.setdefault(rid, {"verdict": "unknown"})
        base = score(bverdicts, sections, rules)
        base["label"] = braw.get("date") or braw.get("commit") or "baseline"
        changes = [(rid, bverdicts[rid]["verdict"], verdicts[rid]["verdict"])
                   for rid in rules if bverdicts[rid]["verdict"] != verdicts[rid]["verdict"]]
    if as_json:
        print(json.dumps({"result": result, "baseline": base,
                          "changes": [dict(zip(("id", "from", "to"), c)) for c in changes]}, indent=2))
    else:
        print(markdown(raw, result, base, changes))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
