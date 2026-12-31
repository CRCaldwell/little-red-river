#!/usr/bin/env bash
# Keep one open "regulation-watch" issue in step with report.md (written by backend/watch.py).
# Any failed call fails the job, and the next run starts over from the same differences.
set -euo pipefail
problems="$(cat report.count)"
key="$(cat report.key)"
open="$(gh api "repos/$REPO/issues?state=open&labels=regulation-watch" --jq '.[0].number // empty')"
title="Review fishing regulations: $problems official source(s) need a look"
if [ "$problems" -gt 0 ] && [ -z "$open" ]; then
  gh api "repos/$REPO/issues" -f title="$title" -F body=@report.md -f "labels[]=regulation-watch" > /dev/null
elif [ "$problems" -gt 0 ]; then
  body="$(gh api "repos/$REPO/issues/$open" --jq .body)"
  if [[ "$body" != *"problems $key"* ]]; then
    # Comment first: editing an issue sends no email, and the body's key marks this list as announced.
    gh api "repos/$REPO/issues/$open/comments" -F body=@report.md > /dev/null
    gh api -X PATCH "repos/$REPO/issues/$open" -f title="$title" -F body=@report.md > /dev/null
  fi
elif [ -n "$open" ]; then
  gh api "repos/$REPO/issues/$open/comments" -F body=@report.md > /dev/null
  gh api -X PATCH "repos/$REPO/issues/$open" -f state=closed > /dev/null
fi
