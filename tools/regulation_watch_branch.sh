#!/usr/bin/env bash
# Offer the versions to approve (report.approved.json, written by backend/watch.py) on a new branch.
# A branch that already exists is never touched: a person may be working on it.
set -euo pipefail
branch="$(cat report.branch)"
[ -n "$branch" ] || exit 0
found="$(git ls-remote --heads origin "refs/heads/$branch")"  # a failed lookup stops here and fails the job
if [ -n "$found" ]; then
  echo "$branch already exists; leaving it alone."
  exit 0
fi
git config user.name "lrr-collector"
git config user.email "actions@users.noreply.github.com"
git switch -q -c "$branch"
cp report.approved.json data/watch-approved.json
git add data/watch-approved.json
git commit -q --allow-empty -m "To review: versions of AGFC's sources"
git push -q origin "$branch"
