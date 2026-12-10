#!/usr/bin/env bash
# usage: probe.sh /abs/path/to/binary [subcommand ...]
# Runs only help, version, typo, unknown-flag and colour probes, in an empty
# working folder with a throwaway HOME/XDG, an emptied environment, stdin from
# /dev/null, a 10 s timeout, and no network when unprivileged namespaces allow.
# color counts escape codes that set a colour (bold, faint and resets are text
# styles, which NO_COLOR allows); other_esc counts escapes that are not styling
# (terminal queries, cursor moves). Subcommands may be multi-word: "stack list".
set -u
bin=${1:?usage: probe.sh /abs/path/to/binary [subcommand ...]}
shift
[[ -x $bin ]] || { echo "not executable: $bin" >&2; exit 2; }
name=$(basename "$bin")

work=$(mktemp -d)
trap 'command rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/cwd" "$work/out"
net=()
if unshare -rn true 2>/dev/null; then net=(unshare -rn); fi
envv=(env -i PATH="$PATH" HOME="$work/home" XDG_CONFIG_HOME="$work/home/.config"
  XDG_CACHE_HOME="$work/home/.cache" XDG_DATA_HOME="$work/home/.local/share"
  XDG_STATE_HOME="$work/home/.local/state" LANG=C.UTF-8 TERM=xterm-256color)

color_count() { grep -oaE $'\x1b\\[([0-9]*;)*(3[0-9]|4[0-9]|9[0-7]|10[0-7])(;[0-9]*)*m' "$1" | wc -l; }
other_esc_count() { sed -E $'s/\x1b\\[[0-9;]*m//g' "$1" | grep -oa $'\x1b' | wc -l; }

show() {
  local label=$1 file=$2 n
  n=$(wc -l <"$file")
  echo "--- $label ($n lines)"
  head -n 25 "$file"
  ((n > 25)) && echo "… ($((n - 25)) more)"
}

run() {
  local label=$1; shift
  local o="$work/out/o" e="$work/out/e" t0 t1 code
  t0=$(date +%s%N)
  (cd "$work/cwd" && timeout 10 "${net[@]}" "${envv[@]}" "$@" </dev/null >"$o" 2>"$e")
  code=$?
  t1=$(date +%s%N)
  echo
  echo "### $label"
  echo "\$ ${*/#$bin/$name}"
  echo "exit=$code ms=$(((t1 - t0) / 1000000)) color_stdout=$(color_count "$o") color_stderr=$(color_count "$e") other_esc=$(($(other_esc_count "$o") + $(other_esc_count "$e")))$([[ $code == 124 ]] && echo ' TIMEOUT')"
  show stdout "$o"
  show stderr "$e"
}

tty_run() {
  local label=$1; shift
  local o="$work/out/t" cmd code
  printf -v cmd '%q ' "$@"
  (cd "$work/cwd" && timeout 10 "${net[@]}" "${envv[@]}" "${extra[@]}" script -qec "$cmd" /dev/null >"$o" 2>&1 </dev/null)
  code=$?
  echo
  echo "### $label (pseudo-TTY, streams merged)"
  echo "\$ ${extra[*]} ${cmd/#$bin/$name}"
  echo "exit=$code color=$(color_count "$o") other_esc=$(other_esc_count "$o")"
}

typo() { local w=$1; ((${#w} > 2)) && echo "${w:0:1}${w:2}" || echo "${w}x"; }

echo "# probes of $name"
echo "isolation: empty cwd, throwaway HOME/XDG, env -i, stdin </dev/null, timeout 10s, network $([[ ${#net[@]} -gt 0 ]] && echo off || echo 'ON (unshare unavailable)')"

run bare "$bin"
run help-long "$bin" --help
run help-short "$bin" -h
run help-cmd "$bin" help
run version-long "$bin" --version
run version-cmd "$bin" version
run unknown-flag "$bin" --definitely-not-a-flag
run unknown-cmd "$bin" definitelynotacommand
run typo-flag "$bin" --hel
for s in "$@"; do
  read -ra w <<<"$s"
  run "$s --help" "$bin" "${w[@]}" --help
  run "help $s" "$bin" help "${w[@]}"
  run "$s unknown-flag" "$bin" "${w[@]}" --definitely-not-a-flag
  run "$s help-wins" "$bin" "${w[@]}" --definitely-not-a-flag --help
  last=${w[${#w[@]}-1]}
  run "$s typo" "$bin" "${w[@]:0:${#w[@]}-1}" "$(typo "$last")"
done

if command -v script >/dev/null; then
  extra=(); tty_run tty-color "$bin" --help
  extra=(NO_COLOR=1); tty_run tty-no-color-env "$bin" --help
  extra=(TERM=dumb); tty_run tty-term-dumb "$bin" --help
  extra=(); tty_run tty-no-color-flag "$bin" --no-color --help
  extra=()
  if (($# > 0)); then
    read -ra w <<<"$1"
    tty_run "tty-color $1" "$bin" "${w[@]}" --help
  fi
else
  echo; echo "### tty probes skipped: script(1) not found"
fi
