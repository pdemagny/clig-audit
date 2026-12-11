# clig-audit

An [agent skill](https://agentskills.io) that audits a command-line tool against
the [Command Line Interface Guidelines](https://clig.dev/): a score per section,
a global score, and a recommendation for every violation, with evidence. It is
written for any harness that loads `SKILL.md` skills and for any model; see
[What has been tested](#what-has-been-tested) for where it has actually run.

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

- `bash` (3.2 or later) and `python3` (standard library only).
- [bubblewrap](https://github.com/containers/bubblewrap) (`bwrap`) on Linux,
  for the runtime probes. Without it `scripts/probe.sh` refuses to run, and
  the audit is done from the code alone unless you allow `--unsandboxed`.

## What it will not do

The audit is read-only.

- It changes no file in the audited repo, apart from the verdicts file you ask
  it to save.
- It files no issues and installs nothing on the machine.
- It builds the tool into a temp folder and runs that build only through
  `scripts/probe.sh`.
- It never runs a command that changes, deletes, deploys or sends anything:
  those are judged from their code and `--help`.

What `scripts/probe.sh` does to each run of the tool:

- its own empty working folder and throwaway HOME, an emptied environment, no
  stdin, a 10 s limit;
- with bubblewrap: a read-only filesystem outside that folder, no network,
  the usual credential folders (`~/.ssh`, `~/.aws`, `~/.config/gh`…) and
  service sockets hidden, and no process left behind.

Its limits:

- The sandbox contains a careless tool, not a hostile one. The rest of the
  disk stays readable, and the hidden credential folders are a fixed list.
  Audit code you trust.
- Without bubblewrap there is no filesystem or network barrier. That is why
  the script refuses to run unless you pass `--unsandboxed` yourself; the
  skill is told never to add it on its own, and then to probe only command
  lines that print help or fail on their arguments.

## What has been tested

Tested:

- The whole audit, under Claude Code on Linux with bubblewrap, on two tools: a
  Go CLI (cobra) and a Python one (click, installed in a virtualenv).
- Installing with `npx skills add` from a local copy, for Claude Code, Codex,
  OpenCode and Antigravity: the skill and its scripts land where each agent
  looks, and the installed scripts run.
- `scripts/probe.sh` under bash 5 on Linux with bubblewrap, and under bash 3.2
  in a container without bubblewrap (the refusal, then `--unsandboxed`).
- The sandbox, against a test tool that tries to write outside its folder,
  reach the network, read `~/.ssh`, redirect the script's capture files,
  leave a process behind, and forge lines of the log.
- `scripts/score.py` on complete, incomplete and malformed verdicts and
  baseline files.

Not tested:

- Running the audit in a harness other than Claude Code, or with another model.
- macOS, and any system other than Linux.
- Tools in other languages (Rust, Node, JVM…) and other parser libraries, as a
  whole audit. The probe step alone was tried on a small Node script.
- The `unshare` fallback used with `--unsandboxed` (network off, no filesystem
  sandbox).
- Installing from GitHub with `npx skills add pdemagny/clig-audit`: only the
  local-path form was run.
- There is no automated test suite: the checks above were run by hand.

Expect fewer runtime checks for tools that only run from their checkout, need
a version-manager shim, or have a long build. What cannot be probed safely is
reported as not verified, not guessed.

## Credits

The rule catalogue paraphrases the Command Line Interface Guidelines by Aanand
Prasad, Ben Firshman, Carl Tashian and Eva Parish, licensed
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)
([source](https://github.com/cli-guidelines/cli-guidelines)).
