# clig.dev rule catalogue

Paraphrased from the Command Line Interface Guidelines (https://clig.dev/) by
Aanand Prasad, Ben Firshman, Carl Tashian and Eva Parish, CC BY-SA 4.0
(https://github.com/cli-guidelines/cli-guidelines). The rule ids are this
skill's own numbering. This catalogue is an adaptation of that work and is
licensed CC BY-SA 4.0 too (https://creativecommons.org/licenses/by-sa/4.0/),
not under the MIT licence of the rest of this repository.

Upstream: cli-guidelines/cli-guidelines@2bd6023eae2aa60a374c4e7275f935d0917c6c86 (content/_index.md, 2026-01-26)

That line is the upstream commit this catalogue was last checked against.
`scripts/score.py` prints it in every report, and a weekly workflow
(`.github/workflows/upstream.yml`) opens an issue when clig.dev changes after
it. After bringing the rules in line with a newer upstream, update the sha
and date.

`scripts/score.py` parses the tables below: a row is `| ID | must|soft | rule | how to check |`
and a section is a `## CODE — Name` heading. Keep that shape when editing.

Weights: `must` = 3, `soft` = 1. Probe names refer to `scripts/probe.sh` output.

## BAS — The basics

| ID | Level | Rule | How to check |
|---|---|---|---|
| BAS-1 | soft | Parse arguments with an established library, not by hand. | Imports in the entry point (cobra, urfave/cli, clap, click, typer, argparse, commander, yargs, oclif, picocli…). |
| BAS-2 | must | Exit 0 on success and non-zero on any failure. | Probes `unknown-flag`, `unknown-cmd`, `<sub> unknown-flag` must be non-zero; `help`/`version` zero. Grep for errors printed then `exit(0)`, or errors swallowed. |
| BAS-3 | soft | Distinct non-zero exit codes for the main failure modes, documented. | Exit-code constants in code; a docs/help section listing them. |
| BAS-4 | must | Primary and machine-readable output goes to stdout. | Read commands' results appear with `2>/dev/null`; help on `--help` goes to stdout. |
| BAS-5 | must | Logs, progress, warnings and errors go to stderr. | Probe error output lands in stderr; grep print calls for messages written to stdout. |

## HLP — Help

| ID | Level | Rule | How to check |
|---|---|---|---|
| HLP-1 | must | `-h` and `--help` print full help on every command and subcommand, exit 0. | Probes `help-long`, `help-short`, `<sub> --help`. |
| HLP-2 | must | A missing required argument prints concise help (what it does, an example, pointer to `--help`), not a usage wall, and exits non-zero. Interactive-by-default commands are exempt. | Hand probe on a non-destructive command that requires an argument; count lines. |
| HLP-3 | must | The bare command shows help; `-h`/`--help` win wherever they appear on the line; `-h` means nothing else. | Probes `bare`, `<sub> help-wins`. |
| HLP-4 | must | With subcommands, `tool help <sub>` works as well as `tool <sub> --help`. n/a without subcommands. | Probe `help <sub>`. |
| HLP-5 | must | Top-level help names a support path (issue tracker or website). | Probe `help-long` text. |
| HLP-6 | must | Help links to web docs, to the command's own page where one exists. | Help text of root and subcommands. |
| HLP-7 | must | Help leads with examples of common and complex uses. | Example sections in help (cobra `Example:`, clap `after_help`, click epilog…). |
| HLP-8 | soft | When there are many examples, they live in a cheat sheet, docs page or tutorial. n/a when few. | Docs. |
| HLP-9 | must | The most used commands and flags come first; help is grouped, not an alphabetical dump. | Root help layout. |
| HLP-10 | must | Help formatting survives any terminal: no escape codes when piped. | Probe `help-long` esc counts on a pipe must be 0. |
| HLP-11 | must | A likely typo gets a suggestion ("did you mean …"); the guess is never run silently. | Probes `typo-cmd`, `<sub> typo`, `typo-flag`. Grep for prefix matching or auto-correct. |
| HLP-12 | must | A command that reads stdin, started with stdin a terminal, shows help or a hint instead of hanging. n/a if no command reads stdin. | Code paths reading stdin; `script` probe with a timeout. |

## DOC — Documentation

| ID | Level | Rule | How to check |
|---|---|---|---|
| DOC-1 | must | Web documentation exists, searchable and linkable. | README links, docs site config, published reference pages. |
| DOC-2 | must | Terminal documentation ships with the binary: offline and matching its version. | Long help text, `help <topic>`, embedded docs. |
| DOC-3 | soft | Man pages, also reachable through `tool help`. | Generated man pages, packaging. |

## OUT — Output

| ID | Level | Rule | How to check |
|---|---|---|---|
| OUT-1 | must | Human formatting depends on whether each stream is a TTY, checked per stream. | isatty calls on stdout and stderr separately. |
| OUT-2 | must | Machine-readable output where it costs no usability: line-based, grep-friendly. | Read commands' piped output. |
| OUT-3 | must | A `--plain` (or equivalent) mode when tables, wrapping or truncation break parsing. | Flag list; output formats. |
| OUT-4 | must | `--json` (or `-o json`) for structured results, including commands that change state. | Flag list per command; which commands lack it. |
| OUT-5 | must | Brief output on success; `-q`/`--quiet` drops non-essential output. | Success output length; quiet flag. |
| OUT-6 | must | State changes report what happened, especially when it differs from the request. | Mutating commands' final lines. |
| OUT-7 | must | Current state is easy to see (a status-like command with hints). n/a for stateless tools. | Command list. |
| OUT-8 | soft | Multi-step workflows suggest the next command. | Success and error messages. |
| OUT-9 | soft | Actions that cross the tool's boundary are explicit: files not named on the line (cache aside), network calls. | Messages around writes and remote calls. |
| OUT-10 | soft | Dense, scannable output (aligned columns, compact symbols). | Table/list output. |
| OUT-11 | must | Colour used with intent, not everywhere. | Styling code; a TTY probe. |
| OUT-12 | must | Colour off when the stream is not a TTY (each stream), `NO_COLOR` is non-empty, `TERM=dumb`, or `--no-color` is passed. | Probes `tty-color`, `tty-no-color-env`, `tty-term-dumb`, piped probes. Partial when some triggers are missing. |
| OUT-13 | must | No spinners, progress bars or animation when the stream is not a TTY. | Progress code guarded by isatty. |
| OUT-14 | soft | Symbols and emoji only where they clarify. | Output samples. |
| OUT-15 | must | No developer-only details by default (traces, internal ids, language type names); those belong to verbose mode. | Error probes; grep error construction for wrapped internals. |
| OUT-16 | must | stderr is not a log file by default: no level labels or timestamps unless verbose. | Default stderr lines in probes. |
| OUT-17 | must | Long output goes through a pager (`$PAGER`, `less -FIRX`) only when attached to a TTY. n/a if no output is long. | Pager code. |

## ERR — Errors

| ID | Level | Rule | How to check |
|---|---|---|---|
| ERR-1 | must | Expected errors are caught and rewritten for humans, saying how to fix them. | Error probes; error constructors near user input, files, auth, network. |
| ERR-2 | must | High signal-to-noise: one clear message, no usage wall with it; repeated errors grouped under one header. | `unknown-flag` probe line counts. |
| ERR-3 | soft | The key line is where the eye lands (last); red used sparingly. | Error layout. |
| ERR-4 | must | Unexpected errors offer debug detail (verbose flag or file) and say how to report the bug. | Panic/exception handler; verbose flag. |
| ERR-5 | soft | Debug logs can go to a file rather than the terminal. | Log destination options. |
| ERR-6 | must | Reporting a bug is effortless: a URL that prefills version and environment. | Crash handler, `bug`/`report` command. |

## ARG — Arguments and flags

| ID | Level | Rule | How to check |
|---|---|---|---|
| ARG-1 | soft | Prefer flags to positional arguments. | Command signatures. |
| ARG-2 | must | Every flag has a long form. | Flag definitions: any short-only flag fails. |
| ARG-3 | must | One-letter flags are kept for common options. | Short flags on rarely used options. |
| ARG-4 | soft | Positional arguments are of one kind (many files is fine); several with different meanings only for a primary action like `cp src dst`. | Command signatures. |
| ARG-5 | must | Standard names keep their standard meaning: `-a/--all`, `-d/--debug`, `-f/--force`, `--json`, `-h/--help`, `-n/--dry-run`, `--no-input`, `-o/--output`, `-p/--port`, `-q/--quiet`, `-u/--user`, `--version`; `-v` is ambiguous. | Flag table: a standard letter used for something else, or a missing short form for a standard flag the tool has. |
| ARG-6 | must | Defaults suit most users. | Flags nearly everyone must pass; surprising defaults. |
| ARG-7 | must | A missing required value is prompted for when interactive. n/a if nothing is required. | Required args/flags vs prompt code. |
| ARG-8 | must | No prompt is ever required: every prompted value also has a flag or argument. | Each prompt site has a flag. |
| ARG-9 | must | Confirmation matches danger: mild none; moderate y/n plus `-f/--force` or a dry run; severe asks to type the resource name, `--confirm=<name>` for scripts. Hidden destructive side effects count. | Destructive commands and their confirmation code. |
| ARG-10 | must | `-` reads stdin or writes stdout where a file is expected. n/a if no file arguments. | File flags; `-` handling. |
| ARG-11 | must | An optional flag value is turned off with a word (`none`), not an empty string. n/a if none. | Optional-value flags. |
| ARG-12 | soft | Flags and subcommands are order-independent: global flags work before or after the subcommand. | Probe `tool --global-flag sub` and `tool sub --global-flag`. |
| ARG-13 | must | Secrets are never taken from flag values; offer `--x-file` or stdin. n/a if no secrets. | Flags named password/token/secret/key. |

## INT — Interactivity

| ID | Level | Rule | How to check |
|---|---|---|---|
| INT-1 | must | Prompts only when stdin is a TTY; otherwise fail and name the flag to pass. n/a if no prompts. | Prompt guard code; a prompt-bearing command run with `</dev/null`. |
| INT-2 | must | `--no-input` turns off every prompt and fails naming the flag. Partial when only a `--yes`-style flag exists. n/a if no prompts. | Flag list. |
| INT-3 | must | Password entry turns off echo. n/a if no password prompt. | Prompt library call. |
| INT-4 | must | Ctrl-C works at all times, network waits included; a wrapper that cannot pass it documents its escape. | Signal handling; context cancellation passed into network calls. |

## SUB — Subcommands (n/a without subcommands)

| ID | Level | Rule | How to check |
|---|---|---|---|
| SUB-1 | must | Same flag names and output shapes across subcommands. | Flag tables across commands; output formats. |
| SUB-2 | must | Consistent naming across levels (noun verb preferred) and the same verbs across nouns. | Command tree. |
| SUB-3 | must | No ambiguous or near-identical names (`update` vs `upgrade`). | Command tree. |

## ROB — Robustness

| ID | Level | Rule | How to check |
|---|---|---|---|
| ROB-1 | must | Input is validated early, before side effects, with clear errors. | Validation order in mutating commands. |
| ROB-2 | must | Something prints within ~100 ms, before any network request. | Probe timings; first output vs first network call in code. |
| ROB-3 | must | Long operations show progress; logs stay hidden on success and appear on error. | Progress code; failure path prints captured logs. |
| ROB-4 | soft | Parallel work does not interleave output into confusion. | Concurrent output code. |
| ROB-5 | must | Network calls have a sane default timeout that can be changed. n/a without network. | HTTP clients, context deadlines, timeout flags. |
| ROB-6 | must | Recoverable: rerunning after a transient failure picks up where it stopped. | Idempotency, partial-state handling. |
| ROB-7 | must | Crash-only where possible: little cleanup on exit, deferred to the next run. | Exit and defer paths. |
| ROB-8 | must | Expects misuse: scripts, flaky networks, concurrent runs, case-insensitive filesystems. | Locks, retries, path comparisons. |

## FUT — Future-proofing

| ID | Level | Rule | How to check |
|---|---|---|---|
| FUT-1 | soft | Changes are additive: a new flag rather than a changed meaning. | CHANGELOG, git history of flag definitions. |
| FUT-2 | must | Non-additive changes warn inside the tool first, with the new usage. | Deprecation warnings on flags, env vars, config keys. |
| FUT-3 | soft | Scripts are steered to `--json`/`--plain` so human output may change. | Docs. |
| FUT-4 | must | No catch-all default subcommand (`tool x` meaning `tool run x`). | Root command fallback. |
| FUT-5 | must | No arbitrary subcommand abbreviations; explicit aliases only. | Prefix matching settings (cobra `EnablePrefixMatching`, click shortest-prefix groups). |
| FUT-6 | must | No time bombs: no hard dependency on servers that may disappear, no blocking analytics or update checks. | Startup network calls. |

## SIG — Signals and control characters

| ID | Level | Rule | How to check |
|---|---|---|---|
| SIG-1 | must | Ctrl-C exits fast: a message first, cleanup bounded in time. | Signal handler. |
| SIG-2 | must | A second Ctrl-C skips cleanup, and the user is told what it will do. | Signal handler. |
| SIG-3 | soft | Startup copes with an unclean previous exit (stale locks, temp files). | Lock and temp-file handling. |

## CFG — Configuration

| ID | Level | Rule | How to check |
|---|---|---|---|
| CFG-1 | must | Settings that vary per run are flags (env vars optional). | Flag list vs config keys. |
| CFG-2 | soft | Stable personal or per-machine settings can come from flags and env vars. | Env var support. |
| CFG-3 | must | Project-wide settings live in a tool-specific, version-controlled file. n/a if there are none. | Project config file. |
| CFG-4 | must | User config, cache and data follow XDG (`XDG_CONFIG_HOME`, `XDG_CACHE_HOME`, `~/.config`), or the platform's equivalent. n/a if nothing is stored. | Path code; `os.UserConfigDir`-style calls. |
| CFG-5 | must | Changing config the tool does not own (shell rc, other tools' files) asks first, says exactly what, prefers a new file, and marks appended blocks. n/a if never done. | Writes outside the tool's own paths. |
| CFG-6 | must | Precedence is flags > environment > project config > user config > system config, and is documented. | Config loading order; docs. |

## ENV — Environment variables

| ID | Level | Rule | How to check |
|---|---|---|---|
| ENV-1 | must | Env vars carry behaviour that depends on context (session, project). | Env var reads. |
| ENV-2 | must | Names use only uppercase letters, digits and underscores, not starting with a digit. | Env var names. |
| ENV-3 | soft | Values are single-line. | Env vars that expect multi-line content. |
| ENV-4 | must | Widely used names are not taken over (POSIX list and common tool names). | Env var names vs common ones. |
| ENV-5 | soft | General-purpose variables are honoured where relevant: `NO_COLOR`, `FORCE_COLOR`, `DEBUG`, `EDITOR`, `HTTP(S)_PROXY`/`NO_PROXY`, `SHELL`, `TERM`, `TMPDIR`, `HOME`, `PAGER`, `LINES`/`COLUMNS`. | Env reads; relevant features. |
| ENV-6 | soft | A local `.env` is read where it fits. n/a when no per-project settings. | `.env` loading. |
| ENV-7 | must | `.env` is not used in place of a real config file. | Config design. |
| ENV-8 | must | Secrets are not read from env vars; offer files, pipes or a secret manager. Partial when env is one of several options and a file/stdin path exists. n/a if no secrets. | Env vars named password/token/secret/key/passphrase. |

## NAM — Naming

| ID | Level | Rule | How to check |
|---|---|---|---|
| NAM-1 | must | The name is a simple, memorable word, not so generic it collides. | Binary name; other common tools with the same name. |
| NAM-2 | must | Lowercase, with dashes only when needed. | Binary name. |
| NAM-3 | must | Short, without claiming the shortest names reserved for everyday tools. | Binary name length. |
| NAM-4 | must | Easy to type. | Hand position, awkward letter runs. |

## DST — Distribution

| ID | Level | Rule | How to check |
|---|---|---|---|
| DST-1 | soft | Ships as a single binary, or through the platform's package manager. | Build and release config. |
| DST-2 | must | Uninstall instructions sit next to the install instructions. | README / install docs. |

## ANA — Analytics

| ID | Level | Rule | How to check |
|---|---|---|---|
| ANA-1 | must | No usage or crash data leaves without consent; opt-in preferred; anything opt-out is disclosed with what, why, anonymisation and retention, and easy to turn off. A tool that sends nothing passes. | Telemetry code; outbound calls at startup. |
