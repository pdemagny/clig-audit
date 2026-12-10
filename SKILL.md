---
name: clig-audit
description: >
  Audits a command-line tool's codebase against the Command Line Interface
  Guidelines (https://clig.dev/): checks every guideline against the code and a
  freshly built binary, scores each section and the whole tool out of 100, and
  gives a recommendation for every violation with its evidence. Re-runnable: a
  saved verdicts file becomes the baseline of the next run, which shows the
  score delta and which rules changed. Use for "/clig-audit", "check this CLI
  against clig.dev", "how good is our CLI UX", "CLI guidelines review", or to
  re-measure after fixing earlier clig findings.
---

Audit a CLI against clig.dev with the fixed rule catalogue in
`references/checklist.md` (101 rules, 16 sections, ids like `HLP-7`), so two
runs on the same code give the same verdicts and scores can be compared over
time. Scripts are in this skill's folder: `~/.claude/skills/clig-audit/scripts/`.

Arguments, all optional: a path to the tool's repo (default: the current one),
`--baseline <verdicts.json>` (an earlier run), `--save <path>` (where to keep
this run's verdicts). This is a read-only review: change no code, file no
issues unless asked.

## 1. Map the CLI

- Find the entry point, the parsing library, the command tree, and the shared
  layer every command goes through (output, errors, prompts, colour, signals,
  config loading). Most verdicts come from that shared layer.
- List the commands that change state, the destructive ones, the ones that
  prompt, read stdin, take secrets, or call the network.
- Read the README and docs for install, uninstall, exit codes, env vars and
  config precedence.
- Look for a baseline: the `--baseline` file, else a verdicts file a previous
  run saved (ask the user where they keep it if the repo has a `clig` file you
  are unsure about). Carry over its `waived` verdicts with their reasons, and
  check the project's own notes (CLAUDE.md, an epic, an ADR) for deviations
  the team chose on purpose: record those as `waived`, never as `fail`.
- For a large CLI, run the static checks for groups of sections in up to three
  parallel subagents (give each the catalogue rows, the shared-layer paths and
  the verdict rules below). Run the probes yourself.

## 2. Build and probe

Build the binary the way the project does (Makefile, mise/just task,
`go build`, `cargo build`, `pip install -e`…) into
`$CLAUDE_JOB_DIR/tmp` or a `mktemp -d` folder, never into the repo. Then:

```
~/.claude/skills/clig-audit/scripts/probe.sh /abs/path/to/bin "<group>" "<group> <leaf>" …
```

Pass three to six subcommands: a group, a read command, a mutating one, a
destructive one. The script only runs help, version, typo, unknown-flag and
colour probes, sandboxed (empty cwd, throwaway HOME, `env -i`, stdin closed,
10 s timeout, network off when the kernel allows; the header says which). Read
its log; each probe prints exit code, timing, `color` (colour codes) and
`other_esc` (terminal queries, cursor moves) counts, and the first lines of
stdout and stderr. The `tty-*` colour probes use `--help`: if help is never
coloured (`tty-color` shows `color=0`), judge OUT-12 on a command that does
colour its output, probed by hand the same way.

Some rules need hand probes (HLP-2 missing argument, INT-1 prompts without a
TTY, ARG-12 flag order, a `-o json` read). Run them the same isolated way, and
only on commands whose code shows they stop before any side effect: never
point a probe at a command that could deploy, delete, write outside the temp
folder or reach a real account. If the binary cannot be built, mark the rules
that need a runtime check `unknown` and say why.

## 3. Judge every rule

Give every catalogue rule exactly one verdict. The score script refuses to run
with a rule missing.

- `pass`: holds everywhere it applies.
- `partial`: holds for some commands or some triggers (e.g. `NO_COLOR` but not
  `TERM=dumb`), or a weaker equivalent exists (`--yes` but no `--no-input`).
- `fail`: violated, or absent where it applies.
- `na`: the rule's situation never arises in this tool (no subcommands, no
  secrets, no prompts). Needs a reason.
- `waived`: a deviation the project chose and recorded. Needs the reason and
  where it was decided.
- `unknown`: could not be checked. Say what would settle it.

Evidence is `path:line` or a probe label with the observed output. Every
`partial` and `fail` needs it; give it for a `pass` when it is not obvious.
Judge by what users hit, not by intent: a `--json` flag that prints text is a
fail. One root cause failing several rules counts against each rule, but gets
one recommendation that lists them all.

Write the verdicts to a JSON file:

```json
{"tool": "name", "commit": "<short sha>", "date": "YYYY-MM-DD",
 "verdicts": {
   "BAS-2": {"verdict": "partial", "evidence": "cmd/stack/stack.go:18; probe 'stack unknown-flag' exit=0",
             "recommendation": "…", "priority": "P1", "effort": "tiny", "issue": "#612"},
   "OUT-17": {"verdict": "waived", "reason": "no pager, decided in #629"}}}
```

Then score it:

```
python3 -I ~/.claude/skills/clig-audit/scripts/score.py verdicts.json [--baseline old.json]
```

It prints the global score and grade, the section table, counts per verdict,
and, with a baseline, the delta per section and every rule whose verdict
changed. Use its output as is: never compute or adjust scores by hand.

## 4. Recommend

One recommendation per violation (`fail` or `partial`), sharing one entry when
the same change fixes several rules. Each gives:

- **Change:** the concrete change and where (`path:line`, the library setting,
  the flag to add); the smallest that satisfies the rule.
- **Priority:**
  - P1: users or scripts are harmed silently: a wrong exit code, a severe
    action with weak confirmation, secrets in flags, env or logs, a prompt
    that hangs without a TTY, telemetry without consent.
  - P2: any other failed `must` rule.
  - P3: a failed `soft` rule, or a `partial` with small impact.
- **Effort:**
  - tiny: a plain change with no design question, even when mechanical across
    many files (add examples to every command's help, a docs section, a missing
    short flag, a library setting).
  - small: one place with a choice to make or logic to test, an afternoon.
  - medium: the shared layer or several commands, with a decision.
  - large: a design change.
- **Issue:** the tracker issue that already covers it, if any (search open
  issues by the rule's subject). One recommendation that bundles separate
  capabilities is split when listed as issues, one capability each, each with
  its own effort.

Do not recommend what the project waived. When a fix would break scripts that
depend on current behaviour, say so and pair it with FUT-2 (warn first).

## 5. Report

Write in plain words; the reader may not know clig.dev. Structure:

1. One paragraph: what was checked (commit, binary built or not, probes run,
   isolation) and the headline.
2. The score block from `score.py`, unchanged.
3. **Holds up well:** the strongest sections, in a few bullets with evidence.
4. **Violations**, P1 first, then P2, then P3. Each entry:
   `**[HLP-7, HLP-6] Help has no examples or doc links** (fail, P2, tiny, #616)`,
   then a line of evidence, a line on why it matters to a user, and the change.
5. **Not verified:** each `unknown` with what would settle it.
6. **Waived and not applicable:** ids with their one-line reasons.

Then say where the verdicts file is. If `--save` was not given, offer to keep
it (in the repo, e.g. `docs/clig-audit.json`, or elsewhere) so the next run
can use it as a baseline. Offer, without doing it, to turn the violations
without an issue into issues (one capability each, titled by the outcome, with
priority and effort), or to put the report on a shareable page.
