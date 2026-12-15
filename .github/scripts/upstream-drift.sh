#!/usr/bin/env bash
# Opens an issue in this repository when the Command Line Interface Guidelines
# (content/_index.md of cli-guidelines/cli-guidelines, the source of clig.dev)
# changed after the commit on the `Upstream:` line of references/checklist.md.
# One issue per upstream head: an issue already opened for it, even closed,
# is not opened again.
#
# usage: upstream-drift.sh [--dry-run]
# Needs gh, authenticated (GH_TOKEN), and GH_REPO outside a clone.
# --dry-run prints the issue instead of opening it.
set -euo pipefail

UPSTREAM=cli-guidelines/cli-guidelines
FILE=content/_index.md
checklist="$(dirname "$0")/../../references/checklist.md"
dry_run=false
[ "${1-}" = "--dry-run" ] && dry_run=true

pin=$(sed -nE 's/^Upstream: [^@ ]+@([0-9a-f]{40}).*/\1/p' "$checklist")
if [ -z "$pin" ]; then
  echo "upstream-drift: no 'Upstream: <repo>@<40-char sha>' line in $checklist" >&2
  exit 2
fi

# Commits that touched the file, newest first: sha, date, subject.
log=$(gh api "repos/$UPSTREAM/commits?path=$FILE&per_page=100" \
  --jq '.[] | [.sha, .commit.committer.date[0:10], (.commit.message | split("\n")[0])] | @tsv')
head=$(printf '%s\n' "$log" | head -n 1 | cut -f 1)
if [ "$head" = "$pin" ]; then
  echo "in sync with $UPSTREAM@${pin:0:7}"
  exit 0
fi

# Subjects are upstream text: kept in code spans so they cannot mention
# anyone or link anything.
changes="" found=false
while IFS=$'\t' read -r sha date subject; do
  if [ "$sha" = "$pin" ]; then
    found=true
    break
  fi
  changes+="- [\`${sha:0:7}\`](https://github.com/$UPSTREAM/commit/$sha) $date \`${subject//\`/\'}\`"$'\n'
done <<<"$log"
$found || changes+="- … and older ones: the pinned commit is not among the last 100 changes."$'\n'

title="clig.dev changed upstream: cli-guidelines@${head:0:7}"
body="The guidelines behind https://clig.dev/ changed after the commit \`references/checklist.md\` was last checked against (\`$UPSTREAM@${pin:0:7}\`).

Changes to \`$FILE\` since then, newest first:

$changes
Full diff: https://github.com/$UPSTREAM/compare/$pin...$head

To resolve: bring the rules in \`references/checklist.md\` in line with these changes, or decide none is needed, then set its \`Upstream:\` line to \`$UPSTREAM@$head\` with the date of that commit."

if $dry_run; then
  printf '%s\n\n%s\n' "$title" "$body"
  exit 0
fi

seen=$(gh issue list --state all --limit 500 --json title \
  --jq "[.[] | select(.title == \"$title\")] | length")
if [ "$seen" != 0 ]; then
  echo "an issue for ${head:0:7} already exists"
  exit 0
fi
gh issue create --title "$title" --body "$body"
