#!/usr/bin/env bash
# Commits what the collector archived (SWPA schedules, river reports, Corps forecasts) and pushes it. If the branch
# moved during the run (a merge, or the other collector run), it replays the commit on the new tip and tries again.
# Losing here is safe: the next run compares SWPA's pages with the archive again and re-adds whatever is missing.
# Usage: push_archive.sh <branch>
set -uo pipefail
branch="${1:?branch}"

git config user.name "lrr-collector"
git config user.email "actions@users.noreply.github.com"
git add data/swpa-archive data/reports data/usace-forecast-archive || exit 1
if git diff --cached --quiet; then echo "Nothing new to archive."; exit 0; fi
git commit -q -m "Archive SWPA schedules $(date -u +%FT%H:%MZ)" || exit 1
ours="$(git rev-parse HEAD)"

for try in 1 2 3 4 5; do
  if git push origin "HEAD:refs/heads/$branch"; then echo "Archive pushed (try $try)."; exit 0; fi
  [ "$try" = 5 ] && break
  sleep $((try * ${RETRY_WAIT:-3}))
  git fetch -q origin "$branch" || continue
  if ! git rebase -q --autostash --onto FETCH_HEAD "$ours~1" "$ours"; then
    git rebase --abort
    echo "::error::The archive conflicts with a change on $branch. The feed is not affected; the next run archives again."
    exit 1
  fi
done
echo "::error::The archive could not be pushed after $try tries. The feed is not affected; the next run archives again."
exit 1
