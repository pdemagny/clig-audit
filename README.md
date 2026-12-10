# clig-audit

A Claude Code skill that audits a command-line tool against the
[Command Line Interface Guidelines](https://clig.dev/): a score per section,
a global score, and a recommendation for every violation, with evidence.

- `SKILL.md`: the audit workflow.
- `references/checklist.md`: the 101 rules (16 sections) with stable ids and weights.
- `scripts/probe.sh`: sandboxed help, typo, unknown-flag and colour probes of a built binary.
- `scripts/score.py`: scores a verdicts file, refuses incomplete ones, compares with a baseline.

## Install

```
ln -s ~/Projects/clig-audit ~/.claude/skills/clig-audit
```

Then run `/clig-audit` in a CLI's repository. Pass `--save <file>` to keep the
verdicts and `--baseline <file>` on a later run to see what changed.

## Credits

The rule catalogue paraphrases the Command Line Interface Guidelines by Aanand
Prasad, Ben Firshman, Carl Tashian and Eva Parish, licensed
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)
([source](https://github.com/cli-guidelines/cli-guidelines)).
