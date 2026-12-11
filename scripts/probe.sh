#!/usr/bin/env bash
# usage: probe.sh [--unsandboxed] [--skip-bare] /abs/path/to/binary [SUB | --full SUB]...
#        probe.sh [--unsandboxed] --hand [--tty] [VAR=value]... /abs/path/to/binary [ARG]...
#
# Survey mode runs help, version, typo, unknown-flag and colour probes of the
# root command. Each SUB ("stack" or "stack list") gets help probes only;
# --full SUB also gets the unknown-flag, help-wins and typo probes, which a
# sloppy parser could turn into a real run of SUB: use --full only for
# subcommands that read. --skip-bare leaves out the argument-less run, for a
# tool whose bare command does work instead of printing help.
#
# Hand mode runs one command line of your choosing under the same isolation
# (--tty: on a pseudo-terminal, streams merged).
#
# Isolation, every run: its own empty working folder and throwaway
# HOME/XDG/TMPDIR, emptied environment, stdin from /dev/null, no inherited
# file descriptors, 10 s timeout, files capped at 64 MiB. With bubblewrap the
# filesystem is read-only outside that run's folder, /run and the usual
# credential folders and sockets are hidden, the network is off and nothing
# outlives the run. Even then the rest of the disk stays readable: this
# contains a careless tool, not a hostile one.
#
# Without a working bubblewrap the script refuses to run. --unsandboxed lifts
# that, for the person running the audit to decide, never the agent: the tool
# then runs on the real machine (network off if unshare works), --full is
# refused, and only command lines that print help or fail while parsing their
# arguments should be probed. The header line says which isolation applies.
#
# color counts escape codes that set a colour (bold, faint and resets are text
# styles, which NO_COLOR allows); other_esc counts escapes that are not styling
# (terminal queries, cursor moves). Output lines of the probed tool are shown
# after "| ", control characters removed and ESC written "^[".
set -u
usage() { sed -n '2,3s/^# \{0,1\}//p' "$0" >&2; exit 2; }
die() { echo "probe.sh: $*" >&2; exit 2; }

mode=survey tty=0 skip_bare=0 unsandboxed=0
while (($#)); do
  case $1 in
    --hand) mode=hand ;;
    --tty) tty=1 ;;
    --skip-bare) skip_bare=1 ;;
    --unsandboxed) unsandboxed=1 ;;
    -*) usage ;;
    *) break ;;
  esac
  shift
done
[[ $mode == survey && $tty == 1 ]] && die "--tty needs --hand"
[[ $mode == hand && $skip_bare == 1 ]] && die "--skip-bare is for survey mode"
envs=()
if [[ $mode == hand ]]; then
  while [[ ${1-} =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do
    # The throwaway folders are the isolation: they cannot be pointed elsewhere.
    case ${1%%=*} in
      HOME | TMPDIR | XDG_* | PATH) die "${1%%=*} cannot be overridden: it is part of the isolation" ;;
    esac
    envs+=("$1")
    shift
  done
fi
bin=${1-}
[[ -n $bin ]] || usage
shift
[[ $bin == /* ]] || die "need an absolute path: $bin"
[[ -f $bin && -x $bin ]] || die "not an executable file: $bin"
name=$(basename "$bin")

# Check every subcommand before anything runs.
subs=() fulls=()
if [[ $mode == survey ]]; then
  while (($#)); do
    full=0
    if [[ $1 == --full ]]; then
      full=1
      shift
      (($#)) || die "--full needs a subcommand after it"
    fi
    read -ra words <<<"$1"
    ((${#words[@]})) || die "empty subcommand"
    for word in "${words[@]}"; do
      [[ $word == -* ]] && die "'$1': a subcommand is command words only, no flags (options go before the binary)"
    done
    subs+=("${words[*]}")
    fulls+=("$full")
    shift
  done
fi

# $base holds the capture files and one folder per probe. Only a probe's own
# folder is writable from inside the sandbox, so a probed tool can neither
# touch the capture files nor leave anything for the next probe.
base=$(mktemp -d) || exit 2
[[ -d $base ]] || exit 2
trap 'command rm -rf -- "$base"' EXIT
capture="$base/capture"
mkdir "$capture" || exit 2

# Time limit: without one a probe could hang or keep working, so refuse to run.
# The perl fallback runs the probe in its own process group and kills the
# group, so a probe cannot ignore the limit or leave children behind.
if command -v timeout >/dev/null; then limit=(timeout -k 2 10)
elif command -v gtimeout >/dev/null; then limit=(gtimeout -k 2 10)
elif command -v perl >/dev/null; then
  # shellcheck disable=SC2016
  limit=(perl -e 'my $t = shift; my $pid = fork; defined $pid or exit 125;
    if (!$pid) { setpgrp(0, 0); exec @ARGV or exit 127 }
    $SIG{ALRM} = sub { kill "KILL", -$pid; waitpid $pid, 0; exit 124 };
    alarm $t; waitpid $pid, 0; kill "KILL", -$pid;
    exit($? & 127 ? 128 + ($? & 127) : $? >> 8)' 10)
else die "no timeout, gtimeout or perl: cannot bound the probes"
fi

# Sandbox tiers. bwrap_cmd lacks only the per-probe writable folder.
real_home=${HOME-}
bwrap_cmd=(bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /run)
hide() { # hide a credential folder, file or socket folder, unless the binary lives there
  local path=$1
  [[ -e $path && $bin != "$path"/* && $base != "$path"/* ]] || return 0
  if [[ -d $path ]]; then bwrap_cmd+=(--tmpfs "$path"); else bwrap_cmd+=(--ro-bind /dev/null "$path"); fi
}
if [[ -n $real_home ]]; then
  for path in .ssh .gnupg .aws .azure .kube .docker .password-store .mozilla .terraform.d \
    .config/gh .config/gcloud .config/op .config/google-chrome .config/chromium \
    .local/share/keyrings .claude/projects .netrc .npmrc .pypirc .git-credentials \
    .config/git/credentials .claude/.credentials.json .claude.json .pulumi/credentials.json; do
    hide "$real_home/$path"
  done
fi
for path in /tmp/.X11-unix /tmp/.ICE-unix "/tmp/tmux-$(id -u)" /tmp/ssh-*; do hide "$path"; done
# A binary under /run was hidden with it: bring back that one file only.
[[ $bin == /run/* ]] && bwrap_cmd+=(--ro-bind "$bin" "$bin")
unshare_cmd=(unshare -rn --pid --fork --kill-child)

tier=none
fs="WRITABLE (bubblewrap unavailable)"
network="ON (bubblewrap and unshare unavailable)"
leftovers=", a probe's child processes may outlive it"
if command -v bwrap >/dev/null &&
  "${bwrap_cmd[@]}" --bind "$capture" "$capture" --unshare-all --die-with-parent --new-session true 2>/dev/null; then
  tier=bwrap network=off leftovers=
  fs="read-only outside each probe's folder (readable; credential folders, /run and known sockets hidden)"
elif command -v unshare >/dev/null && "${unshare_cmd[@]}" true 2>/dev/null; then
  tier=unshare network=off leftovers=
fi
if [[ $tier != bwrap ]]; then
  ((unsandboxed)) || die "no working bubblewrap (bwrap), so no filesystem sandbox: refusing to run $name.
Install bubblewrap, or have the person running the audit decide on --unsandboxed (see the header of this script)."
  for full in ${fulls[@]+"${fulls[@]}"}; do
    ((full)) && die "--full is refused with --unsandboxed: those probes could run the subcommand for real"
  done
fi

# new_box: a fresh folder for one probe, and launch[], the command prefix
# that runs something inside it.
new_box() {
  box=$(mktemp -d "$base/probe.XXXXXX") || exit 2
  mkdir "$box/home" "$box/cwd" "$box/tmp" || exit 2
  launch=("${limit[@]}")
  case $tier in
    bwrap) launch+=("${bwrap_cmd[@]}" --bind "$box" "$box" --unshare-all --die-with-parent --new-session) ;;
    unshare) launch+=("${unshare_cmd[@]}") ;;
  esac
  launch+=(env -i PATH="$PATH" HOME="$box/home" XDG_CONFIG_HOME="$box/home/.config"
    XDG_CACHE_HOME="$box/home/.cache" XDG_DATA_HOME="$box/home/.local/share"
    XDG_STATE_HOME="$box/home/.local/state" TMPDIR="$box/tmp" LANG=C.UTF-8 TERM=xterm-256color)
}

# in_box OUT ERR CMD...: run CMD in the current box, stdin and spare
# descriptors closed. ERR "-" merges stderr into OUT.
in_box() {
  local out=$1 err=$2
  shift 2
  # The braces send bash's own "Killed" notice for a timed-out probe to
  # /dev/null; the probe's stderr is set inside.
  { (
    cd "$box/cwd" || exit 126
    for fd in /dev/fd/*; do
      fd=${fd##*/}
      [[ $fd =~ ^[0-9]+$ ]] && ((fd > 2)) && eval "exec $fd>&-" 2>/dev/null
    done
    ulimit -f 65536 2>/dev/null # 64 MiB a file, in 1024-byte blocks
    exec </dev/null >"$out"
    if [[ $err == - ]]; then exec 2>&1; else exec 2>"$err"; fi
    exec "${launch[@]}" "$@"
  ); } 2>/dev/null
}

coarse_clock=0
if [[ ${EPOCHREALTIME-} =~ ^[0-9]+[.,][0-9]{6}$ ]]; then now_ms() { local t=${EPOCHREALTIME/[.,]/}; echo $((t / 1000)); }
elif [[ $(date +%N 2>/dev/null) =~ ^[0-9]+$ ]]; then now_ms() { echo $(($(date +%s%N) / 1000000)); }
elif command -v perl >/dev/null; then now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000'; }
else
  now_ms() { echo $(($(date +%s) * 1000)); }
  coarse_clock=1
fi

# 39 and 49 reset the colour, so they do not count as setting one.
color_count() { echo $(($(grep -oaE $'\x1b\\[([0-9]*;)*(3[0-8]|4[0-8]|9[0-7]|10[0-7])(;[0-9]*)*m' "$1" | wc -l))); }
other_esc_count() { echo $(($(sed -E $'s/\x1b\\[[0-9;]*m//g' "$1" | grep -oa $'\x1b' | wc -l))); }
# 124: timeout's (and the perl fallback's) "time limit hit"; 137: killed after
# ignoring it (128 + KILL).
timed_out() { [[ $1 == 124 || $1 == 137 ]] && echo ' TIMEOUT'; }
shown() { local a=("$@"); a[0]=$name; echo "${a[*]}"; }
# The probed tool's output is untrusted: no raw escapes reach the reader, and
# the "| " prefix keeps it from passing for this script's own lines.
clean() { LC_ALL=C sed $'s/\x1b/^[/g' | LC_ALL=C tr -d '\000-\010\013-\037\177' | sed 's/^/| /'; }

max_lines=25
show() {
  local label=$1 file=$2 n
  n=$(($(wc -l <"$file")))
  echo "--- $label ($n lines)"
  head -n "$max_lines" "$file" | clean
  ((n > max_lines)) && echo "… ($((n - max_lines)) more)"
}

# run LABEL [VAR=value]... BIN [ARG]...
run() {
  local label=$1; shift
  local pre=()
  while [[ $1 != "$bin" ]]; do pre+=("$1"); shift; done
  local o="$capture/out" e="$capture/err" t0 t1 code other_esc
  new_box
  t0=$(now_ms)
  in_box "$o" "$e" ${pre[@]+"${pre[@]}"} "$@"
  code=$?
  t1=$(now_ms)
  other_esc=$(($(other_esc_count "$o") + $(other_esc_count "$e")))
  echo
  echo "### $label"
  echo "\$ ${pre[*]+${pre[*]} }$(shown "$@")"
  echo "exit=$code ms=$((t1 - t0)) color_stdout=$(color_count "$o") color_stderr=$(color_count "$e") other_esc=$other_esc$(timed_out $code)"
  show stdout "$o"
  show stderr "$e"
}

# Help is read nearly in full to judge it; other output is sampled.
run_help() { local max_lines=80; run "$@"; }

# Which script(1): util-linux, BSD (macOS), or one that takes neither form.
if ! command -v script >/dev/null; then pty=none
elif script --version 2>&1 | grep -q util-linux; then pty=linux
elif script -q /dev/null true >/dev/null 2>&1 </dev/null; then pty=bsd
else pty=none
fi

# util-linux script hands its command to sh as one string: quote for sh.
sh_quote() {
  local sq=\' esc=\'\\\'\' arg out=
  for arg in "$@"; do out+="'${arg//$sq/$esc}' "; done
  printf '%s' "$out"
}

# tty_run LABEL [VAR=value]... BIN [ARG]...
tty_run() {
  local label=$1; shift
  local pre=()
  while [[ $1 != "$bin" ]]; do pre+=("$1"); shift; done
  local o="$capture/tty" code
  if [[ $pty == none ]]; then
    echo; echo "### $label skipped: no usable script(1)"; return
  fi
  new_box
  if [[ $pty == linux ]]; then
    in_box "$o" - ${pre[@]+"${pre[@]}"} script -qec "$(sh_quote "$@")" /dev/null
  else
    in_box "$o" - ${pre[@]+"${pre[@]}"} script -q /dev/null "$@"
  fi
  code=$?
  echo
  echo "### $label (pseudo-TTY, streams merged)"
  echo "\$ ${pre[*]+${pre[*]} }$(shown "$@")"
  echo "exit=$code color=$(color_count "$o") other_esc=$(other_esc_count "$o")$(timed_out $code)"
  [[ $mode == hand ]] && show output "$o"
}

typo() { local w=$1; ((${#w} > 2)) && echo "${w:0:1}${w:2}" || echo "${w}x"; }

# What the launch chain alone costs, so ms= can be read against it.
new_box
t0=$(now_ms)
in_box /dev/null /dev/null true
overhead=$(($(now_ms) - t0))

echo "# probes of $name"
echo "isolation: own empty cwd and throwaway HOME/XDG/TMPDIR per probe, env -i, stdin </dev/null, timeout 10s, filesystem $fs, network $network$leftovers"
if ((coarse_clock)); then
  echo "timing: this system's clock only counts whole seconds here, so ms= is not usable"
else
  echo "timing: ms= includes about $overhead ms of launch overhead (measured once on \`true\`)"
fi
if [[ $tier != bwrap ]]; then
  echo "WARNING: --unsandboxed, no filesystem sandbox. Probe only command lines that print help or fail while parsing their arguments."
fi

if [[ $mode == hand ]]; then
  max_lines=200
  if ((tty)); then tty_run hand ${envs[@]+"${envs[@]}"} "$bin" "$@"
  else run hand ${envs[@]+"${envs[@]}"} "$bin" "$@"
  fi
  exit 0
fi

if ((skip_bare)); then echo; echo "### bare skipped (--skip-bare)"; else run bare "$bin"; fi
run_help help-long "$bin" --help
run help-short "$bin" -h
run help-cmd "$bin" help
run version-long "$bin" --version
run version-cmd "$bin" version
run unknown-flag "$bin" --definitely-not-a-flag
run unknown-cmd "$bin" definitelynotacommand
run typo-flag "$bin" --hel

for ((i = 0; i < ${#subs[@]}; i++)); do
  sub=${subs[i]}
  read -ra words <<<"$sub"
  run_help "$sub --help" "$bin" "${words[@]}" --help
  run "help $sub" "$bin" help "${words[@]}"
  if ((fulls[i])); then
    run "$sub unknown-flag" "$bin" "${words[@]}" --definitely-not-a-flag
    run "$sub help-wins" "$bin" "${words[@]}" --definitely-not-a-flag --help
    last=${words[${#words[@]}-1]}
    run "$sub typo" "$bin" "${words[@]:0:${#words[@]}-1}" "$(typo "$last")"
  else
    echo; echo "### $sub: help probes only (not passed with --full)"
  fi
done

tty_run tty-color "$bin" --help
tty_run tty-no-color-env NO_COLOR=1 "$bin" --help
tty_run tty-term-dumb TERM=dumb "$bin" --help
tty_run tty-no-color-flag "$bin" --no-color --help
if ((${#subs[@]})); then
  read -ra words <<<"${subs[0]}"
  tty_run "tty-color ${subs[0]}" "$bin" "${words[@]}" --help
fi
