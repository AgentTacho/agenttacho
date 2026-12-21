#!/bin/bash
# Points the website's download fallback (src/data/release-fallback.json in
# the site repository) at a published release (HOWTO_RELEASE Step 6). The
# site's build reads the latest release from the GitHub API and falls back to
# this file when that call fails, so the file must always name a DMG that
# exists.
#
# In a fresh temporary clone of the site, pushes the branch
# release-fallback-<version> with the new file, opens a pull request for it
# (or reuses an open one), closes older open release-fallback pull requests
# as superseded, waits for the pull request's checks and squash-merges it once
# they pass. The merge's push to main starts the site deploy.
#
# Usage: update-site-fallback.sh <version>      (X.Y.Z, without the leading v)
# Exit status: 0 merged; 3 the fallback already names <version>, nothing
# changed; 4 the pull request stays open (a check failed, no check reported,
# or the checks did not finish in time), with the command to merge it by hand;
# 1 any other failure.
# Environment: SITE_REPO (owner/name for gh), SITE_GIT_URL (clone URL, default
# git@github.com:<SITE_REPO>.git), SITE_CHECKS_TIMEOUT (seconds to wait for
# the checks, default 900), SITE_CHECKS_GRACE (seconds until at least one
# check must be reported, default 120), SITE_CHECKS_INTERVAL (seconds between
# polls, default 10).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"
release_defaults

[ "$#" -eq 1 ] || die "usage: update-site-fallback.sh <version>"
version="$1"
grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' <<<"$version" ||
    die "version must look like X.Y.Z: $version"

site_url="${SITE_GIT_URL:-git@github.com:$SITE_REPO.git}"
timeout_s="${SITE_CHECKS_TIMEOUT:-900}"
grace_s="${SITE_CHECKS_GRACE:-120}"
interval_s="${SITE_CHECKS_INTERVAL:-10}"
fallback_file="src/data/release-fallback.json"
branch="release-fallback-$version"
title="chore: release fallback $version"

work="$(mktemp -d "${TMPDIR:-/tmp}/agenttacho-site.XXXXXX")"
trap 'rm -rf "$work"' EXIT
# stderr of the remote commands; its last line goes into the error message.
err="$work/stderr"

noninteractive git clone -q --depth 1 -- "$site_url" "$work/site" 2>"$err" ||
    die "$(with_reason "cannot clone site repository: $site_url" "$(cat "$err")")"
cd "$work/site"
[ -f "$fallback_file" ] || die "the site repository has no $fallback_file"

current="$(jq -r '.version // empty' "$fallback_file" 2>/dev/null || true)"
if [ "$current" = "$version" ]; then
    log site "fallback already names $version"
    exit 3
fi

git switch -q -c "$branch"
printf '{ "version": "%s", "dmg": "%s" }\n' "$version" "$(dmg_filename "$version")" >"$fallback_file"
git add "$fallback_file"
git commit -q -m "$title"
# The branch is generated; a leftover from an earlier, interrupted release
# of the same version is replaced.
noninteractive git push -q --force origin "$branch" 2>"$err" ||
    die "$(with_reason "cannot push $branch to site repository: $site_url" "$(cat "$err")")"

pr_url="$(noninteractive gh pr list -R "$SITE_REPO" --head "$branch" --state open --json url -q '.[].url' 2>"$err" | head -1 || true)"
if [ -n "$pr_url" ]; then
    log site "reusing $pr_url"
else
    body="Points the download button's fallback at AgentTacho $version ($(dmg_filename "$version")), HOWTO_RELEASE Step 6. Opened by \`make release\`, which merges it once the site's checks pass."
    pr_url="$(noninteractive gh pr create -R "$SITE_REPO" --base main --head "$branch" --title "$title" --body "$body" 2>"$err" | tail -1)" ||
        die "$(with_reason "cannot open the fallback pull request in $SITE_REPO" "$(cat "$err")")"
    log site "opened $pr_url"
fi

# Older fallback pull requests would point the site back at an older release.
superseded="$(noninteractive gh pr list -R "$SITE_REPO" --state open --json number,headRefName \
    -q ".[] | select(.headRefName | startswith(\"release-fallback-\")) | select(.headRefName != \"$branch\") | .number" 2>/dev/null || true)"
for number in $superseded; do
    if noninteractive gh pr close "$number" -R "$SITE_REPO" --comment "Superseded by $pr_url" >/dev/null 2>&1; then
        log site "closed superseded #$number"
    else
        log site "warning: could not close superseded #$number"
    fi
done

merge_cmd="gh pr merge $pr_url -R $SITE_REPO --squash --delete-branch"
start="$(date +%s)"
while :; do
    elapsed=$(( $(date +%s) - start ))
    # gh exits non-zero while checks are pending or failed; the buckets tell.
    buckets="$(noninteractive gh pr checks "$pr_url" -R "$SITE_REPO" --json bucket -q '.[].bucket' 2>/dev/null || true)"
    if [ -z "$buckets" ]; then
        if [ "$elapsed" -ge "$grace_s" ]; then
            log site "warning: no checks reported on $pr_url; left open, merge it by hand: $merge_cmd"
            exit 4
        fi
    elif grep -Eq '^(fail|cancel)$' <<<"$buckets"; then
        log site "warning: a check failed on $pr_url; left open, merge it after fixing: $merge_cmd"
        exit 4
    elif ! grep -Evq '^(pass|skipping)$' <<<"$buckets"; then
        break
    fi
    if [ "$elapsed" -ge "$timeout_s" ]; then
        log site "warning: checks on $pr_url did not finish in $timeout_s s; left open, merge it when they pass: $merge_cmd"
        exit 4
    fi
    sleep "$interval_s"
done

noninteractive gh pr merge "$pr_url" -R "$SITE_REPO" --squash --delete-branch >/dev/null 2>"$err" ||
    die "$(with_reason "cannot merge $pr_url" "$(cat "$err")")"
log site "merged $pr_url (fallback $version)"
