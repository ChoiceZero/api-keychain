#!/usr/bin/env bash
# Prints the next release version as key=value lines for $GITHUB_OUTPUT.
#
# Usage: next-version.sh stable|prerelease [version]
#
#   stable      x.x.y    The last stable tag with y + 1, starting at 0.0.1.
#                        [version] overrides it, e.g. 0.1.0.
#   prerelease  x.x.x.y  A pre-release of the next stable version, with y
#                        counting up from 1. [version] overrides x.x.x.
#
# Tags are v<version>. previous_tag is the tag the release notes start from:
# the last stable tag for a stable release, the last pre-release tag for a
# pre-release. It is empty when there is none.
set -euo pipefail

channel=${1:?usage: next-version.sh stable|prerelease [version]}
override=${2:-}

die() { echo "::error::$*" >&2; exit 1; }

three='[0-9]+\.[0-9]+\.[0-9]+'
tags=$(git tag -l 'v*')
latest() { grep -E "^v$1\$" <<<"$tags" | sort -V | tail -n1 || true; }

last_stable=$(latest "$three")
last_pre=$(latest "$three\.[0-9]+")

if [[ -n $last_stable ]]; then
  IFS=. read -r major minor patch <<<"${last_stable#v}"
  next_stable="$major.$minor.$((patch + 1))"
else
  next_stable=0.0.1
fi

base=${override:-$next_stable}
[[ $base =~ ^$three$ ]] || die "Version must look like x.x.x, got '$base'."

case $channel in
  stable)
    if [[ -n $last_stable && $(printf '%s\n' "$base" "${last_stable#v}" | sort -V | tail -n1) == "${last_stable#v}" ]]; then
      die "Version $base is not newer than the last release, $last_stable."
    fi
    version=$base
    build_number=0
    previous_tag=$last_stable
    ;;
  prerelease)
    if git rev-parse -q --verify "refs/tags/v$base" >/dev/null; then
      die "Version $base is already released; pre-release a newer one."
    fi
    last_y=$(grep -E "^v${base//./\\.}\.[0-9]+$" <<<"$tags" | sed 's/.*\.//' | sort -n | tail -n1 || true)
    build_number=$((${last_y:-0} + 1))
    version="$base.$build_number"
    previous_tag=$last_pre
    ;;
  *) die "Channel must be stable or prerelease, got '$channel'." ;;
esac

if git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then
  die "Tag v$version already exists."
fi

# Android needs a versionCode that grows with every release of either kind.
android_version_code=$(($(grep -c . <<<"$tags" || true) + 1))

cat <<OUT
version=$version
tag=v$version
previous_tag=$previous_tag
build_name=$base
build_number=$build_number
android_version_code=$android_version_code
OUT
