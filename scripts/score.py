#!/usr/bin/env python3
"""Score clig.dev audit verdicts against references/checklist.md.

usage: score.py VERDICTS.json [--baseline OLD.json] [--json]

VERDICTS.json:
  {"tool": "x", "commit": "abc123", "date": "2026-12-10",
   "verdicts": {"HLP-1": {"verdict": "pass", "evidence": "...", "reason": "..."}, ...}}
verdict is one of pass, partial, fail, na, unknown, waived.
na and waived need a reason; partial and fail need evidence.
Exits 2 when a rule has no verdict, a verdict is malformed, or a file cannot
be read.
"""

import argparse
import json
import re
import sys
from pathlib import Path

CHECKLIST = Path(__file__).resolve().parent.parent / "references" / "checklist.md"
WEIGHT = {"must": 3, "soft": 1}
CREDIT = {"pass": 1.0, "partial": 0.5, "fail": 0.0}
VERDICTS = set(CREDIT) | {"na", "unknown", "waived"}
EFFORTS = ("tiny", "small", "medium", "large")
PRIORITIES = ("P1", "P2", "P3")


def percent(got, mx):
    """got out of mx as a whole percentage, halves rounded up."""
    return int(100 * got / mx + 0.5)


def load_rules():
    """The checklist's sections, its rules, and the upstream commit it was
    last checked against (short sha, or "?" if the line is missing)."""
    sections, rules, current, upstream = [], {}, None, "?"
    for line in CHECKLIST.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^Upstream: \S+@([0-9a-f]{7,40})\b", line)
        if m:
            upstream = m.group(1)[:7]
            continue
        m = re.match(r"^## ([A-Z]{3}) — (.+)$", line)
        if m:
            current = m.group(1)
            sections.append((current, re.sub(r"\s*\(.*\)$", "", m.group(2))))
            continue
        m = re.match(r"^\| ([A-Z]{3}-\d+) \| (must|soft) \| (.+?) \|", line)
        if m:
            rules[m.group(1)] = {"section": current, "level": m.group(2), "rule": m.group(3)}
    return sections, rules, upstream


def grade(score):
    for floor, letter in ((90, "A"), (80, "B"), (70, "C"), (60, "D")):
        if score >= floor:
            return letter
    return "F"


class BadInput(Exception):
    """A verdicts file that cannot be read as one."""


def load(path):
    """The file's metadata and its verdicts as {rule id: {"verdict": ...}}.
    Verdicts may be an id-keyed object or a list of objects with an "id", and
    a verdict may be given as a bare string."""
    try:
        raw = json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError) as err:
        raise BadInput(f"{path}: {err}") from err
    v = raw.get("verdicts", raw) if isinstance(raw, dict) else raw
    if isinstance(v, list):
        if not all(isinstance(item, dict) and isinstance(item.get("id"), str) for item in v):
            raise BadInput(f'{path}: every item of a verdicts list needs an "id"')
        v = {item["id"]: item for item in v}
    if not isinstance(v, dict):
        raise BadInput(f"{path}: expected an object of verdicts keyed by rule id")
    verdicts = {}
    for rid, x in v.items():
        if isinstance(x, str):
            x = {"verdict": x}
        if not isinstance(x, dict):
            raise BadInput(f"{path}: {rid}: expected an object or a verdict name")
        verdicts[rid] = x
    return (raw if isinstance(raw, dict) else {}), verdicts


def label(value, fallback="?"):
    """A metadata string made safe to print inside the report: one line,
    printable, short."""
    text = "".join(ch for ch in str(value or "") if ch.isprintable()).replace("`", "'").strip()
    return text[:60] or fallback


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
        out["sections"].append(
            {
                "code": code,
                "name": name,
                "score": percent(got, mx) if mx else None,
                "counts": counts,
            }
        )
    out["global"] = percent(got_all, max_all) if max_all else None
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
        if not isinstance(kind, str) or kind not in VERDICTS:
            problems.append(f"{rid}: verdict {kind!r} is not one of {sorted(VERDICTS)}")
        elif kind in ("na", "waived") and not v.get("reason"):
            problems.append(f"{rid}: {kind} needs a reason")
        elif kind in ("partial", "fail") and not v.get("evidence"):
            problems.append(f"{rid}: {kind} needs evidence")
        if v.get("effort") and v["effort"] not in EFFORTS:
            problems.append(f"{rid}: effort {v['effort']!r} is not one of {list(EFFORTS)}")
        if v.get("priority") and v["priority"] not in PRIORITIES:
            problems.append(f"{rid}: priority {v['priority']!r} is not one of {list(PRIORITIES)}")
    return problems


def cell(score):
    return "–" if score is None else str(score)


def markdown(meta, result, upstream, base=None, changes=()):
    head = f"**Global: {cell(result['global'])}/100 ({result['grade']})**"
    if base and base["global"] is not None and result["global"] is not None:
        head += f" ({result['global'] - base['global']:+d} since {base['label']})"
    c = result["counts"]
    lines = [
        (
            f"clig.dev audit of `{label(meta.get('tool'))}` at {label(meta.get('commit'))}"
            f" ({label(meta.get('date'))}), against the guidelines at cli-guidelines@{upstream}"
        ),
        "",
        head,
        (
            f"{c['pass']} pass · {c['partial']} partial · {c['fail']} fail · {c['na']} n/a · "
            f"{c['waived']} waived · {c['unknown']} not verified"
        ),
        "",
        "| Section | Score | Pass | Partial | Fail | n/a | Waived | Unverified |"
        + (" Δ |" if base else ""),
        "|---|---:|---:|---:|---:|---:|---:|---:|" + ("---:|" if base else ""),
    ]
    prev = {s["code"]: s["score"] for s in base["sections"]} if base else {}
    for s in result["sections"]:
        k = s["counts"]
        row = (
            f"| {s['code']} {s['name']} | {cell(s['score'])} | {k['pass']} | {k['partial']} | "
            f"{k['fail']} | {k['na']} | {k['waived']} | {k['unknown']} |"
        )
        if base:
            old = prev.get(s["code"])
            row += " – |" if old is None or s["score"] is None else f" {s['score'] - old:+d} |"
        lines.append(row)
    lines.append("")
    lines.append(
        "Weights: must 3, soft 1; partial earns half. n/a, waived and unverified rules are left out of the score."
    )
    if changes:
        lines += ["", "Verdicts changed since the baseline:", ""]
        lines += [f"- {rid}: {old} → {new}" for rid, old, new in changes]
    return "\n".join(lines)


def main(argv):
    parser = argparse.ArgumentParser(
        description="Score clig.dev audit verdicts against references/checklist.md."
    )
    parser.add_argument("verdicts", metavar="VERDICTS.json")
    parser.add_argument("--baseline", metavar="OLD.json", help="an earlier run to compare with")
    parser.add_argument("--json", action="store_true", help="print JSON instead of markdown")
    args = parser.parse_args(argv)  # exits 2 on a usage error

    sections, rules, upstream = load_rules()
    try:
        meta, verdicts = load(args.verdicts)
        bmeta, bverdicts = load(args.baseline) if args.baseline else ({}, None)
    except BadInput as err:
        print(f"score.py: {err}", file=sys.stderr)
        return 2
    problems = check(verdicts, rules)
    if problems:
        print("verdicts incomplete or malformed:", file=sys.stderr)
        for p in problems:
            print(f"  {p}", file=sys.stderr)
        return 2
    result = score(verdicts, sections, rules)
    base, changes = None, []
    if bverdicts is not None:
        # A baseline may predate rules or hold ones since removed: unknown
        # rules are dropped, missing or unreadable verdicts count as unknown.
        old = {}
        for rid in rules:
            kind = bverdicts.get(rid, {}).get("verdict")
            old[rid] = {
                "verdict": kind if isinstance(kind, str) and kind in VERDICTS else "unknown"
            }
        base = score(old, sections, rules)
        base["label"] = label(bmeta.get("date") or bmeta.get("commit"), "baseline")
        changes = [
            (rid, old[rid]["verdict"], verdicts[rid]["verdict"])
            for rid in rules
            if old[rid]["verdict"] != verdicts[rid]["verdict"]
        ]
    if args.json:
        print(
            json.dumps(
                {
                    "upstream": upstream,
                    "result": result,
                    "baseline": base,
                    "changes": [dict(zip(("id", "from", "to"), c)) for c in changes],
                },
                indent=2,
            )
        )
    else:
        print(markdown(meta, result, upstream, base, changes))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
