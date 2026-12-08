#!/usr/bin/env bash
# Open or update a pull request for the latest Linux LTS release.
set -euo pipefail

branch=kernel-update
bot="nerves-containers-updates[bot]@users.noreply.github.com"
git config user.name "nerves-containers-updates[bot]"
git config user.email "$bot"

kernel_version() {
  git show "$1:nerves_defconfig" | sed -n 's/^BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE="\(.*\)"$/\1/p'
}

# Succeeds if $1 is the same as or newer than $2.
at_least() { [[ $(printf '%s\n' "$1" "$2" | sort -V | tail -n1) == "$1" ]]; }

latest=$(curl -fsSL --retry 5 --retry-all-errors https://www.kernel.org/releases.json |
  jq -r '.releases[] | select(.moniker == "longterm" and (.iseol | not)) | .version' | sort -V | tail -n1)
current=$(kernel_version "origin/$DEFAULT_BRANCH")
for version in "$latest" "$current"; do
  [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "::error::Unexpected kernel version '$version'"; exit 1; }
done

if at_least "$current" "$latest"; then
  echo "Linux $current is up to date."
  exit 0
fi

title="Update Linux to $latest"
rejected=$(gh pr list --head "$branch" --state closed --limit 100 --json title,mergedAt |
  jq --arg title "$title" '[.[] | select(.title == $title and .mergedAt == null)] | length')
if ((rejected > 0)); then
  echo "The pull request for Linux $latest was closed."
  exit 0
fi

start="origin/$DEFAULT_BRANCH"
number=$(gh pr list --head "$branch" --state open --json number --jq '.[0].number // empty')
if [[ -n $number ]]; then
  # Keep commits that a maintainer added to the pull request.
  authors=$(git log --format=%ae "origin/$DEFAULT_BRANCH..origin/$branch" | sort -u)
  if [[ -n $authors && $authors != "$bot" ]]; then
    start="origin/$branch"
  fi
  if at_least "$(kernel_version "origin/$branch")" "$latest" &&
    { [[ $start == "origin/$branch" ]] || git merge-tree --write-tree "origin/$DEFAULT_BRANCH" "origin/$branch" > /dev/null; }; then
    echo "Pull request #$number already updates Linux to $latest."
    exit 0
  fi
fi

git checkout -q -B "$branch" "$start"
LATEST=$latest perl -pi -e 's/^(BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE=").*"$/$1$ENV{LATEST}"/' nerves_defconfig
SERIES=${latest%.*} perl -pi -e 's/^(\| Linux kernel +\| )\d+\.\d+(?= )/$1$ENV{SERIES}/' README.md
git commit -q -m "$title" -- nerves_defconfig README.md
git push --force-with-lease origin "HEAD:refs/heads/$branch"

body=$(mktemp)
{
  echo "Updates Linux from $current to $latest, the latest LTS release."
  echo
  if [[ ${current%.*} == "${latest%.*}" ]]; then
    echo "[Changes in $latest](https://cdn.kernel.org/pub/linux/kernel/v${latest%%.*}.x/ChangeLog-$latest)"
  else
    echo "**This is a new LTS series.** Check \`linux.defconfig\` and \`linux.fragment\` for renamed or removed options, and test on hardware."
  fi
  echo
  echo "To skip this version, close the pull request. \`VERSION\` and the changelog are unchanged."
} > "$body"
if [[ -n $number ]]; then
  gh pr edit "$number" --title "$title" --body-file "$body"
else
  gh pr create --base "$DEFAULT_BRANCH" --head "$branch" --title "$title" --body-file "$body"
fi
