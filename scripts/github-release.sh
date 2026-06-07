#!/usr/bin/env sh
set -eu

if [ "$#" -ne 5 ]; then
  echo "usage: github-release.sh <tag> <dist-dir> <title> <notes-file> <gh-repo>" >&2
  exit 2
fi

tag=$1
dist_dir=$2
title=$3
notes_file=$4
gh_repo=$5

if ! command -v gh >/dev/null 2>&1; then
  echo "GitHub CLI not found. Install gh and authenticate before running this target." >&2
  exit 2
fi

set -- "$dist_dir"/*.tar.gz
if [ ! -f "$1" ]; then
  echo "no release archives found in $dist_dir" >&2
  exit 2
fi

repo_args=
if [ -n "$gh_repo" ]; then
  repo_args="--repo $gh_repo"
fi

tmp_notes=
cleanup() {
  if [ -n "${tmp_notes:-}" ]; then
    rm -f "$tmp_notes"
  fi
}
trap cleanup EXIT

if [ -n "$notes_file" ] && [ -f "$notes_file" ]; then
  resolved_notes_file=$notes_file
else
  tmp_notes=$(mktemp)
  {
    echo "$title"
    echo
    echo "Artifacts:"
    for archive in "$dist_dir"/*.tar.gz; do
      echo "- $(basename "$archive")"
    done
  } > "$tmp_notes"
  resolved_notes_file=$tmp_notes
fi

draft_flag=
if [ "${RELEASE_DRAFT:-false}" = "true" ]; then
  draft_flag=--draft
fi

prerelease_flag=
if [ "${RELEASE_PRERELEASE:-false}" = "true" ]; then
  prerelease_flag=--prerelease
fi

# shellcheck disable=SC2086
if gh release view "$tag" $repo_args >/dev/null 2>&1; then
  echo "Uploading archives to existing GitHub release $tag"
  # shellcheck disable=SC2086
  gh release upload "$tag" "$dist_dir"/*.tar.gz --clobber $repo_args
else
  echo "Creating GitHub release $tag"
  # shellcheck disable=SC2086
  gh release create "$tag" "$dist_dir"/*.tar.gz \
    --title "$title" \
    --notes-file "$resolved_notes_file" \
    $draft_flag \
    $prerelease_flag \
    $repo_args
fi
