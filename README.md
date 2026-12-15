# clig-audit

An [agent skill](https://agentskills.io) that audits a command-line tool against
the [Command Line Interface Guidelines](https://clig.dev/): a score per section,
a global score, and a recommendation for every violation, with evidence. It is
written for any harness that loads `SKILL.md` skills and for any model; see
[What has been tested](#what-has-been-tested) for where it has actually run.

- `SKILL.md`: the audit workflow and its safety rules.
- `references/checklist.md`: the 101 rules (16 sections) with stable ids and weights,
  and the upstream clig.dev commit they were last checked against. A weekly
  workflow opens an issue when clig.dev changes after that commit.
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

Then see [Usage](#usage).

## Requirements

- `bash` (3.2 or later) and `python3` (standard library only).
- [bubblewrap](https://github.com/containers/bubblewrap) (`bwrap`) on Linux,
  for the runtime probes. Without it `scripts/probe.sh` refuses to run, and
  the audit is done from the code alone unless you allow `--unsandboxed`.

### Installing bubblewrap on Linux

```
sudo apt install bubblewrap      # Debian, Ubuntu
sudo dnf install bubblewrap      # Fedora, RHEL, CentOS Stream
sudo pacman -S bubblewrap        # Arch
sudo zypper install bubblewrap   # openSUSE
sudo apk add bubblewrap          # Alpine
```

Check that it can create a sandbox (it needs unprivileged user namespaces):

```
bwrap --ro-bind / / --unshare-all --die-with-parent true && echo "bubblewrap works"
```

If this fails with `Permission denied` or `No permissions to create new
namespace`, your system blocks unprivileged user namespaces. This is common in
containers, and on some hardened kernels or AppArmor setups. Allow them for
`bwrap`, or audit from the code alone.

bubblewrap does not exist on macOS. See below.

## Usage

Run the audit from the root of the CLI's repository. The examples use Claude
Code (`claude`). In another harness, type the same request in its prompt (as a
slash command if it has them, otherwise in words such as "run a clig audit and
save the verdicts to clig-verdicts.json").

### Linux

A first audit, saving the verdicts so a later run can compare against them:

```
cd path/to/your-cli
claude "/clig-audit --save clig-verdicts.json"
```

A later audit, compared with the previous one. The report adds the score delta
per section and lists every rule whose verdict changed. This overwrites the
saved file with the new verdicts. Use another `--save` path to keep both.

```
cd path/to/your-cli
claude "/clig-audit --baseline clig-verdicts.json --save clig-verdicts.json"
```

### macOS

macOS has no bubblewrap, so `scripts/probe.sh` refuses to run the tool and
the audit asks you how to go on. Answer up front to skip that question.

Code only (safest; rules that need a runtime check are reported as not
verified):

```
cd path/to/your-cli
claude "/clig-audit --save clig-verdicts.json, skip the runtime probes"
claude "/clig-audit --baseline clig-verdicts.json --save clig-verdicts.json, skip the runtime probes"
```

Or allow unsandboxed probes. These run the built tool on your real machine,
limited to command lines that print help or fail on their arguments (see
[What it will not do](#what-it-will-not-do)):

```
cd path/to/your-cli
claude "/clig-audit --save clig-verdicts.json, I allow --unsandboxed probes"
claude "/clig-audit --baseline clig-verdicts.json --save clig-verdicts.json, I allow --unsandboxed probes"
```

The audit has not been tested on macOS yet (see
[What has been tested](#what-has-been-tested)).

### Re-print a report without auditing again

`scripts/score.py` scores a saved verdicts file on any system. Use the path of
the installed skill, for example `~/.claude/skills/clig-audit`:

```
python3 -I ~/.claude/skills/clig-audit/scripts/score.py clig-verdicts.json
python3 -I ~/.claude/skills/clig-audit/scripts/score.py clig-verdicts.json --baseline old-verdicts.json
```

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

## Development

The shell and Python scripts are checked with
[shellcheck](https://www.shellcheck.net/) and [ruff](https://docs.astral.sh/ruff/)
(lint and format) through [pre-commit](https://pre-commit.com/). The same
hooks run on every pull request.

```
pre-commit install            # run the hooks on each commit
pre-commit run --all-files    # run them once on the whole repo
```

## Status

Version 0.2.0. See [CHANGELOG.md](CHANGELOG.md). <!-- x-release-please-version -->

Releases are cut by [release-please](https://github.com/googleapis/release-please)
from the conventional commits on `main`: it keeps a release PR open, and
merging it bumps the version, writes CHANGELOG.md, tags and publishes the
GitHub Release. Do not edit the version or CHANGELOG.md by hand.

## License

[MIT](LICENSE), except the rule catalogue in `references/checklist.md`.
It adapts the Command Line Interface Guidelines, so it is licensed
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) like its
source (see Credits).

## Credits

The rule catalogue paraphrases the Command Line Interface Guidelines by Aanand
Prasad, Ben Firshman, Carl Tashian and Eva Parish, licensed
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)
([source](https://github.com/cli-guidelines/cli-guidelines)).
