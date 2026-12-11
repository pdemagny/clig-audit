# clig-audit

An [agent skill](https://agentskills.io) that audits a command-line tool against
the [Command Line Interface Guidelines](https://clig.dev/): a score per section,
a global score, and a recommendation for every violation, with evidence. It
works in any harness that loads `SKILL.md` skills (Claude Code, Codex, OpenCode,
Antigravity and others) and with any model.

- `SKILL.md`: the audit workflow and its safety rules.
- `references/checklist.md`: the 101 rules (16 sections) with stable ids and weights.
- `scripts/probe.sh`: sandboxed help, typo, unknown-flag and colour probes of a built binary.
- `scripts/score.py`: scores a verdicts file, refuses incomplete ones, compares with a baseline.

## Install

With the [skills](https://skills.sh) CLI, which finds your agents and puts the
skill where each one looks for it:

```
npx skills add pdemagny/clig-audit
```

Or link a clone into your agent's skills folder yourself, for example:

```
ln -s ~/Projects/clig-audit ~/.claude/skills/clig-audit
```

Then ask for a clig audit in a CLI's repository (`/clig-audit` where the
harness has slash commands). Pass `--save <file>` to keep the verdicts and
`--baseline <file>` on a later run to see what changed.

## Requirements

`bash` and `python3` (standard library only). On Linux, install
[bubblewrap](https://github.com/containers/bubblewrap) for the strongest probe
isolation; `unshare` is the fallback. macOS and other systems run the probes
with a throwaway HOME, an emptied environment and a timeout only, and the
skill narrows what it probes to match.

## What it will not do

The audit is read-only. It changes no file in the audited repo (apart from the
verdicts file you ask it to save), files no issues, and installs nothing. It
builds the tool into a temp folder and runs that build only through
`scripts/probe.sh`: an empty working folder, a throwaway HOME, an emptied
environment, no stdin, a 10 s limit and, with bubblewrap, a read-only
filesystem and no network. Commands that change or delete things are judged
from their code and `--help`, never run.

## Credits

The rule catalogue paraphrases the Command Line Interface Guidelines by Aanand
Prasad, Ben Firshman, Carl Tashian and Eva Parish, licensed
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)
([source](https://github.com/cli-guidelines/cli-guidelines)).
