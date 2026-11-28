#!/usr/bin/env bash
# Prints Markdown release notes: the pull requests merged into main between
# <previous_tag> and <ref>. With no previous tag, every merged pull request.
#
# Usage: release-notes.sh <previous_tag|""> <ref>
# Needs gh (authenticated) and jq.
set -euo pipefail

previous_tag=${1-}
ref=${2:?usage: release-notes.sh <previous_tag> <ref>}

range=$ref
[[ -n $previous_tag ]] && range="$previous_tag..$ref"

# A PR belongs to the release when its merge commit is in the range. That
# holds for merge, squash and rebase merges alike.
shas=$(mktemp)
git log --format=%H "$range" >"$shas"

prs=$(gh pr list --state merged --base main --limit 1000 \
  --json number,title,author,url,mergeCommit,mergedAt |
  jq -r --rawfile shas "$shas" '
    ($shas | split("\n")) as $s
    | map(select(.mergeCommit.oid | IN($s[])))
    | sort_by(.mergedAt)
    | .[]
    | "- \(.title) by @\(.author.login) in \(.url)"')

echo "## What's changed"
echo
if [[ -n $prs ]]; then
  echo "$prs"
elif [[ -n $previous_tag ]]; then
  echo "No pull requests merged since $previous_tag."
else
  echo "No pull requests merged yet."
fi

if [[ -n $previous_tag ]]; then
  echo
  echo "**Full changelog**: https://github.com/$GITHUB_REPOSITORY/compare/$previous_tag...${RELEASE_TAG:-$ref}"
fi
