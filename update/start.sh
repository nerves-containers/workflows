#!/usr/bin/env bash
# Start merging the latest upstream release, or collect the logs of a failed build.
# Sets no outputs if there is nothing to do.
set -euo pipefail

max_fixes=3
mkdir -p .update/out
printf '%s\n' /.update /.workflows >> .git/info/exclude
git config user.name "nerves-containers-updates[bot]"
git config user.email "nerves-containers-updates[bot]@users.noreply.github.com"
base=$(git rev-parse HEAD)

output() { echo "$1=$2" >> "$GITHUB_OUTPUT"; }

fetch_tag() {
  git fetch --no-tags "https://github.com/$UPSTREAM" "refs/tags/$1:refs/upstream-tags/$1"
}

if [[ -n ${FAILED_BRANCH:-} ]]; then
  tag=${FAILED_BRANCH#upstream/}
  if [[ $(git ls-remote "https://github.com/$GITHUB_REPOSITORY" "refs/heads/$FAILED_BRANCH" | cut -f1) != "$base" ]]; then
    echo "The branch has changed since this build."
    exit 0
  fi
  fixes=$(git log --format='%(trailers:key=Automated-Fix,valueonly)' "origin/$DEFAULT_BRANCH..HEAD" | grep -c true || true)
  if ((fixes >= max_fixes)); then
    echo "::error::The build still fails after $fixes automated fixes."
    exit 1
  fi
  fetch_tag "$tag"
  gh run view "$FAILED_RUN" --repo "$GITHUB_REPOSITORY" --log-failed > .update/failed.log
  gh run download "$FAILED_RUN" --repo "$GITHUB_REPOSITORY" --name nerves-package-logs --dir .update/logs || true
  cat > .update/context.md <<EOF
CI failed on branch $FAILED_BRANCH, which merges $UPSTREAM $tag.

- Output of the failed steps: .update/failed.log
- Full build logs, if available: .update/logs
- Upstream release: refs/upstream-tags/$tag
- Our version before the update: origin/$DEFAULT_BRANCH
EOF
  output task "fix the failed build"
  output branch "$FAILED_BRANCH"
else
  tag=$(gh api "repos/$UPSTREAM/releases/latest" --jq .tag_name)
  [[ $tag =~ ^v[0-9]+(\.[0-9]+)+$ ]] || { echo "::error::Unexpected tag $tag"; exit 1; }
  fetch_tag "$tag"
  if git merge-base --is-ancestor "refs/upstream-tags/$tag" HEAD; then
    echo "$UPSTREAM $tag is already merged."
    exit 0
  fi
  if git show-ref --quiet "refs/remotes/origin/upstream/$tag"; then
    echo "Branch upstream/$tag already exists."
    exit 0
  fi
  previous=$(git merge-base "refs/upstream-tags/$tag" HEAD)
  git merge --no-ff --no-commit "refs/upstream-tags/$tag" > .update/merge.log || true
  git rev-parse --quiet --verify MERGE_HEAD > /dev/null || { cat .update/merge.log; exit 1; }
  git restore --source=HEAD --staged --worktree .github
  cat > .update/context.md <<EOF
A merge of $UPSTREAM $tag into $DEFAULT_BRANCH is in progress in the working tree.

- Previously merged upstream commit: $previous
- Upstream release: refs/upstream-tags/$tag

Files with conflicts:

$(git diff --name-only --diff-filter=U | sed 's/^/- /')
EOF
  output task "complete the merge"
  output branch "upstream/$tag"
fi
output tag "$tag"
output base "$base"
cat .update/context.md
