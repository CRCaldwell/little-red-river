#!/usr/bin/env bash
# Opens one "river-data" issue while any river's readings are missing or delayed, comments when the list of affected
# rivers changes, and closes it when all are healthy. Needs GH_TOKEN and REPO. Usage: data_alert.sh <feed folder>
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
report="$(python3 "$here/data_health.py" "$1")"; code=$?
echo "$report"
# Any other exit code means the check itself broke; that must alert too, never look like "all healthy".
if [ "$code" -gt 1 ] || [ -z "$report" ]; then report="- The river data check itself failed (exit $code)."; code=1; fi

num="$(gh api "repos/$REPO/issues?state=open&labels=river-data" --jq '.[0].number // empty')" || exit 1
if [ "$code" = 0 ]; then
  [ -z "$num" ] && exit 0
  gh api "repos/$REPO/issues/$num/comments" -f body="Recovered: every river has current readings again." > /dev/null
  gh api -X PATCH "repos/$REPO/issues/$num" -f state=closed > /dev/null
  echo "Closed issue $num."; exit 0
fi

# Which rivers, without the ages, so a reading that only gets older doesn't send another email.
bad="$(echo "$report" | grep -v ': ok$')"
key="<!-- rivers: $(echo "$bad" | sed 's/^- //; s/ ([^)]*old)//g' | paste -sd '|' -) -->"
body="$(printf 'The feed is being published, but these rivers have missing or delayed readings:\n\n%s\n\nThe web app, home page and TV show them as "Data delayed" or "Generation status unknown". This usually means the Corps has not posted new readings, and it clears by itself. If it lasts more than a day, compare with the Corps data site.\n\nThis issue closes itself when the readings return.\n%s' "$bad" "$key")"
if [ -z "$num" ]; then
  gh api "repos/$REPO/labels" -f name=river-data -f color=d93f0b -f description="A river's readings are missing or delayed" > /dev/null 2>&1 || true
  gh api "repos/$REPO/issues" -f title="River readings missing or delayed" -f body="$body" -f "labels[]=river-data" > /dev/null
  echo "Opened an issue."
elif ! gh api "repos/$REPO/issues/$num" --jq .body | grep -qF -- "$key"; then
  gh api -X PATCH "repos/$REPO/issues/$num" -f body="$body" > /dev/null
  gh api "repos/$REPO/issues/$num/comments" -f body="$(printf 'The list changed:\n\n%s' "$bad")" > /dev/null
  echo "Updated issue $num."
fi
