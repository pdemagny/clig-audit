#!/usr/bin/env bash
# usage: probe.sh [--skip-bare] /abs/path/to/binary [SUB | --full SUB]...
#        probe.sh --hand [--tty] [VAR=value]... /abs/path/to/binary [ARG]...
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
# Isolation, every run: empty working folder, throwaway HOME/XDG/TMPDIR,
# emptied environment, stdin from /dev/null, 10 s timeout. With bubblewrap the
# filesystem is read-only outside the throwaway folder, /run (service sockets)
# is hidden and the network is off; with only unshare the network is off; with
# neither, nothing more. The header line says which applies.
#
# color counts escape codes that set a colour (bold, faint and resets are text
# styles, which NO_COLOR allows); other_esc counts escapes that are not styling
# (terminal queries, cursor moves).
set -u
usage() { sed -n '2,4p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

mode=survey tty=0 skip_bare=0
while (($#)); do
  case $1 in
    --hand) mode=hand ;;
    --tty) tty=1 ;;
    --skip-bare) skip_bare=1 ;;
    -*) usage ;;
    *) break ;;
  esac
  shift
done
envs=()
if [[ $mode == hand ]]; then
  while [[ ${1-} =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do envs+=("$1"); shift; done
fi
bin=${1-}
[[ -n $bin ]] || usage
shift
[[ $bin == /* ]] || { echo "need an absolute path: $bin" >&2; exit 2; }
[[ -f $bin && -x $bin ]] || { echo "not an executable file: $bin" >&2; exit 2; }
name=$(basename "$bin")

work=$(mktemp -d) || exit 2
[[ -d $work ]] || exit 2
trap 'command rm -rf -- "$work"' EXIT
mkdir -p "$work/home" "$work/cwd" "$work/out" "$work/tmp"

# Time limit: without one a probe could hang or keep working, so refuse to run.
if command -v timeout >/dev/null; then limit=(timeout -k 2 10)
elif command -v gtimeout >/dev/null; then limit=(gtimeout -k 2 10)
elif command -v perl >/dev/null; then limit=(perl -e 'alarm shift; exec @ARGV or exit 127' 10)
else echo "no timeout, gtimeout or perl: cannot bound the probes" >&2; exit 2
fi

box=() fs="WRITABLE (no bubblewrap)" network="ON (no bubblewrap or unshare)"
bwrap_cmd=(bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /run
  --ro-bind "$(dirname "$bin")" "$(dirname "$bin")" --bind "$work" "$work"
  --unshare-all --die-with-parent --new-session)
if command -v bwrap >/dev/null && "${bwrap_cmd[@]}" true 2>/dev/null; then
  box=("${bwrap_cmd[@]}") fs="read-only outside the throwaway folder" network=off
elif command -v unshare >/dev/null && unshare -rn true 2>/dev/null; then
  box=(unshare -rn) network=off
fi
launch=("${limit[@]}" ${box[@]+"${box[@]}"} env -i PATH="$PATH" HOME="$work/home"
  XDG_CONFIG_HOME="$work/home/.config" XDG_CACHE_HOME="$work/home/.cache"
  XDG_DATA_HOME="$work/home/.local/share" XDG_STATE_HOME="$work/home/.local/state"
  TMPDIR="$work/tmp" LANG=C.UTF-8 TERM=xterm-256color)

if [[ $(date +%N 2>/dev/null) =~ ^[0-9]+$ ]]; then now_ms() { echo $(($(date +%s%N) / 1000000)); }
elif command -v perl >/dev/null; then now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000'; }
else now_ms() { echo $(($(date +%s) * 1000)); }
fi

color_count() { echo $(($(grep -oaE $'\x1b\\[([0-9]*;)*(3[0-9]|4[0-9]|9[0-7]|10[0-7])(;[0-9]*)*m' "$1" | wc -l))); }
other_esc_count() { echo $(($(sed -E $'s/\x1b\\[[0-9;]*m//g' "$1" | grep -oa $'\x1b' | wc -l))); }
timed_out() { [[ $1 == 124 || $1 == 137 || $1 == 142 ]] && echo ' TIMEOUT'; }
shown() { local a=("$@"); a[0]=$name; echo "${a[*]}"; }

show() {
  local label=$1 file=$2 n
  n=$(($(wc -l <"$file")))
  echo "--- $label ($n lines)"
  head -n "$max_lines" "$file"
  ((n > max_lines)) && echo "… ($((n - max_lines)) more)"
}

# run LABEL [VAR=value]... BIN [ARG]...
run() {
  local label=$1; shift
  local pre=()
  while [[ $1 != "$bin" ]]; do pre+=("$1"); shift; done
  local o="$work/out/o" e="$work/out/e" t0 t1 code
  t0=$(now_ms)
  (cd "$work/cwd" && "${launch[@]}" ${pre[@]+"${pre[@]}"} "$@" </dev/null >"$o" 2>"$e")
  code=$?
  t1=$(now_ms)
  echo
  echo "### $label"
  echo "\$ ${pre[*]+${pre[*]} }$(shown "$@")"
  echo "exit=$code ms=$((t1 - t0)) color_stdout=$(color_count "$o") color_stderr=$(color_count "$e") other_esc=$(($(other_esc_count "$o") + $(other_esc_count "$e")))$(timed_out $code)"
  show stdout "$o"
  show stderr "$e"
}

if ! command -v script >/dev/null; then pty=none
elif script --version 2>&1 | grep -q util-linux; then pty=linux
else pty=bsd
fi

# tty_run LABEL [VAR=value]... BIN [ARG]...
tty_run() {
  local label=$1; shift
  local pre=()
  while [[ $1 != "$bin" ]]; do pre+=("$1"); shift; done
  local o="$work/out/t" cmd code
  if [[ $pty == none ]]; then
    echo; echo "### $label skipped: script(1) not found"; return
  fi
  printf -v cmd '%q ' "$@"
  if [[ $pty == linux ]]; then
    (cd "$work/cwd" && "${launch[@]}" ${pre[@]+"${pre[@]}"} script -qec "$cmd" /dev/null >"$o" 2>&1 </dev/null)
  else
    (cd "$work/cwd" && "${launch[@]}" ${pre[@]+"${pre[@]}"} script -q /dev/null "$@" >"$o" 2>&1 </dev/null)
  fi
  code=$?
  echo
  echo "### $label (pseudo-TTY, streams merged)"
  echo "\$ ${pre[*]+${pre[*]} }$(shown "$@")"
  echo "exit=$code color=$(color_count "$o") other_esc=$(other_esc_count "$o")$(timed_out $code)"
  [[ $mode == hand ]] && show output "$o"
}

typo() { local w=$1; ((${#w} > 2)) && echo "${w:0:1}${w:2}" || echo "${w}x"; }

# Lines shown per stream: help is read in full to judge it, the rest is sampled.
max_lines=25
[[ $mode == hand ]] && max_lines=200

echo "# probes of $name"
echo "isolation: empty cwd, throwaway HOME/XDG/TMPDIR, env -i, stdin </dev/null, timeout 10s, filesystem $fs, network $network"

if [[ $mode == hand ]]; then
  if [[ $fs == WRITABLE* || $network == ON* ]]; then
    echo "WARNING: isolation is partial; this command line must be one that fails while parsing its arguments"
  fi
  if ((tty)); then tty_run hand ${envs[@]+"${envs[@]}"} "$bin" "$@"
  else run hand ${envs[@]+"${envs[@]}"} "$bin" "$@"
  fi
  exit 0
fi

if ((skip_bare)); then echo; echo "### bare skipped (--skip-bare)"; else run bare "$bin"; fi
max_lines=80; run help-long "$bin" --help; max_lines=25
run help-short "$bin" -h
run help-cmd "$bin" help
run version-long "$bin" --version
run version-cmd "$bin" version
run unknown-flag "$bin" --definitely-not-a-flag
run unknown-cmd "$bin" definitelynotacommand
run typo-flag "$bin" --hel

first=
while (($#)); do
  full=0
  if [[ $1 == --full ]]; then full=1; shift; fi
  s=${1-}
  [[ -n $s && $s != -* ]] || { echo "expected a subcommand, got '${s}'" >&2; exit 2; }
  shift
  read -ra w <<<"$s"
  [[ -n $first ]] || first=$s
  max_lines=80; run "$s --help" "$bin" "${w[@]}" --help; max_lines=25
  run "help $s" "$bin" help "${w[@]}"
  if ((full)); then
    run "$s unknown-flag" "$bin" "${w[@]}" --definitely-not-a-flag
    run "$s help-wins" "$bin" "${w[@]}" --definitely-not-a-flag --help
    last=${w[${#w[@]}-1]}
    run "$s typo" "$bin" "${w[@]:0:${#w[@]}-1}" "$(typo "$last")"
  else
    echo; echo "### $s: help probes only (not passed with --full)"
  fi
done

tty_run tty-color "$bin" --help
tty_run tty-no-color-env NO_COLOR=1 "$bin" --help
tty_run tty-term-dumb TERM=dumb "$bin" --help
tty_run tty-no-color-flag "$bin" --no-color --help
if [[ -n $first ]]; then
  read -ra w <<<"$first"
  tty_run "tty-color $first" "$bin" "${w[@]}" --help
fi
