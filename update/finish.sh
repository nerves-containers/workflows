#!/usr/bin/env bash
# Check and commit the working tree, then pack it for the publish job.
set -euo pipefail

if [[ ! -s .update/summary.md ]]; then
  echo "::error::Claude did not write a summary."
  exit 1
fi
cp .update/summary.md .update/out/summary.md

git add -A
git restore --source="$BASE" --staged --worktree .github
if git grep --cached -nE '^(<<<<<<<|>>>>>>>) '; then
  echo "::error::Some conflicts are not resolved."
  exit 1
fi

if [[ $TASK == "complete the merge" ]]; then
  git commit -q -m "Merge upstream $TAG"
  git merge-base --is-ancestor "refs/upstream-tags/$TAG" HEAD
  printf '\n\n---\nUse a merge commit for this pull request. Squashing or rebasing loses the upstream history, and the next update will conflict.\n' \
    >> .update/out/summary.md
elif ! git diff --cached --quiet; then
  git commit -q -m "Fix build with upstream $TAG" -m "Automated-Fix: true"
fi

if [[ $(git rev-parse HEAD) != "$BASE" ]]; then
  git branch -f update-result HEAD
  git bundle create .update/out/update.bundle "$BASE..update-result"
fi
echo "publish=true" >> "$GITHUB_OUTPUT"
