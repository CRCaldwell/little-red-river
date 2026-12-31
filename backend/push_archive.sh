#!/usr/bin/env bash
# Commits what the collector archived (SWPA schedules, river reports, Corps forecasts, our own forecasts, temperatures) and pushes it. If the branch
# moved during the run (a merge, or the other collector run), it replays the commit on the new tip and tries again.
# If it still fails, the next run re-adds whatever the sources still show. A schedule or Corps forecast that was
# replaced before a push got through is lost, so a failure here marks the run failed (which emails the owner).
# Usage: push_archive.sh <branch>   For GitHub's runners only: on a retry it discards other uncommitted edits.
set -uo pipefail
branch="${1:?branch}"

git config user.name "lrr-collector"
git config user.email "actions@users.noreply.github.com"
mkdir -p data/forecast-archive data/demand-weather
git add data/swpa-archive data/reports data/usace-forecast-archive data/forecast-archive data/demand-weather || exit 1
if git diff --cached --quiet; then echo "Nothing new to archive."; exit 0; fi
git commit -q -m "Archive SWPA schedules $(date -u +%FT%H:%MZ)" || exit 1
ours="$(git rev-parse HEAD)"

for try in 1 2 3 4 5; do
  if git push origin "HEAD:refs/heads/$branch"; then echo "Archive pushed (try $try)."; exit 0; fi
  [ "$try" = 5 ] && break
  sleep $((try * ${RETRY_WAIT:-3}))
  git fetch -q origin "$branch" || continue
  git reset -q --hard  # a stray edit to a tracked file would block the replay
  if ! git rebase -q --onto FETCH_HEAD "$ours~1" "$ours"; then
    git rebase --abort
    echo "::error::The archive commit could not be replayed on $branch. The feed is not affected; the next run archives again."
    exit 1
  fi
done
echo "::error::The archive could not be pushed after $try tries. The feed is not affected; the next run archives again."
exit 1
