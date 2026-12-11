# clig-audit

An [agent skill](https://agentskills.io) that audits a command-line tool against
the [Command Line Interface Guidelines](https://clig.dev/): a score per section,
a global score, and a recommendation for every violation, with evidence. It
works in any harness that loads `SKILL.md` skills (Claude Code, Codex, OpenCode,
Antigravity and others) and with any model.

The rules are about what a user sees, so the tool's language does not matter
to them. So far the whole audit has been run on a Go CLI (cobra) and a Python
one (click, installed in a virtualenv). Compiled single-binary tools are the
easiest case. Tools that only run from their checkout, need a version-manager
shim or a long build get fewer runtime checks: what cannot be probed safely is
reported as not verified, not guessed.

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

The sandbox is there to contain a careless tool, not a hostile one: files
outside the usual credential folders stay readable, and without bubblewrap
there is no filesystem or network barrier at all. Audit code you trust.

## Credits

The rule catalogue paraphrases the Command Line Interface Guidelines by Aanand
Prasad, Ben Firshman, Carl Tashian and Eva Parish, licensed
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)
([source](https://github.com/cli-guidelines/cli-guidelines)).
