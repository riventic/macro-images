#!/usr/bin/env bash
# Resolve the configured upstream tag or branch to one commit and one image tag.
#
# Usage: scripts/resolve-upstream.sh [<config file>]     (default: upstream.conf)
# Environment: UPSTREAM (owner/repo), GH_TOKEN; INPUT_KIND + INPUT_REF override the
# config file and are set together.
# Output: `kind=`, `tag=` (the image tag) and `sha=` lines, the $GITHUB_OUTPUT format.
set -euo pipefail

UPSTREAM="${UPSTREAM:-macro-inc/macro}"
conf="${1:-$(dirname "$0")/../upstream.conf}"

die() { echo "::error::$*" >&2; exit 1; }
# Parsed, not sourced: the file holds data.
setting() { sed -n "s/^$1=//p" "$conf"; }

if [ -n "${INPUT_KIND:-}" ] || [ -n "${INPUT_REF:-}" ]; then
    [ -n "${INPUT_KIND:-}" ] && [ -n "${INPUT_REF:-}" ] || die "set kind and ref together"
    kind="$INPUT_KIND" ref="$INPUT_REF"
else
    kind=$(setting UPSTREAM_KIND) ref=$(setting UPSTREAM_REF)
fi

case "$kind" in
    tag)
        if [ "$ref" = latest ]; then
            ref=$(gh api "repos/$UPSTREAM/releases/latest" --jq .tag_name)
        fi
        [[ "$ref" =~ ^v[0-9]+(\.[0-9]+)+$ ]] || die "unexpected tag format: $ref"
        # refs/tags/: a branch with the name of a tag must not win.
        sha=$(gh api "repos/$UPSTREAM/commits/refs/tags/$ref" --jq .sha)
        tag="$ref"
        ;;
    branch)
        branch="${ref%%@*}" pin=""
        [[ "$ref" == *@* ]] && pin="${ref#*@}"
        [[ "$branch" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ && "$branch" != *..* ]] || die "unexpected branch name: $branch"
        sha=$(gh api "repos/$UPSTREAM/commits/refs/heads/$branch" --jq .sha)
        if [[ "$ref" == *@* ]]; then
            [[ "$pin" =~ ^[0-9a-f]{40}$ ]] || die "a pinned commit needs the full 40-character sha: $pin"
            # GitHub serves the commits of every fork under the upstream repository
            # too, so a sha alone does not prove that upstream merged it.
            status=$(gh api "repos/$UPSTREAM/compare/$pin...$sha?per_page=1" --jq .status)
            [[ "$status" == ahead || "$status" == identical ]] || die "$pin is not on branch $branch ($status)"
            sha="$pin"
        fi
        [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "bad sha: $sha"
        day=$(gh api "repos/$UPSTREAM/commits/$sha" --jq '.commit.committer.date[0:10] | gsub("-"; "")')
        tag="${branch//\//-}-$day-${sha:0:10}"
        ;;
    *) die "UPSTREAM_KIND must be tag or branch, not '$kind'" ;;
esac

[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "bad sha: $sha"
[[ "$tag" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]] || die "not a valid image tag: $tag"
printf 'kind=%s\ntag=%s\nsha=%s\n' "$kind" "$tag" "$sha"
