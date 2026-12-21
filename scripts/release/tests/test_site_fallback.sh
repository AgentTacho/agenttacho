# Tests for update-site-fallback.sh: the site's download fallback follows every
# latest release through a pull request that is merged once the site's checks
# pass (HOWTO_RELEASE Step 6). Runs against a local bare site repository and a
# gh stub; nothing here talks to GitHub.

. "$RELEASE_DIR/lib.sh"
. "$TESTS_DIR/helpers.sh"

PR_URL="https://github.com/example/site/pull/7"

# A bare site repository whose main holds the fallback for <version>.
setup_site_repo() {
    local work="$TEST_TMP/site-work"
    make_git_repo "$work" >/dev/null
    mkdir -p "$work/src/data"
    printf '{ "version": "%s", "dmg": "AgentTacho-%s.dmg" }\n' "$1" "$1" >"$work/src/data/release-fallback.json"
    git -C "$work" add src/data/release-fallback.json
    git -C "$work" commit -q -m "fallback $1"
    git -C "$work" branch -q -M main
    git init -q --bare "$TEST_TMP/site.git"
    git -C "$work" push -q "$TEST_TMP/site.git" main
    SITE_GIT_URL="$TEST_TMP/site.git"
    SITE_REPO="example/site"
    export SITE_GIT_URL SITE_REPO
}

# The gh stub for pull requests. GH_PR_BUCKETS_SEQ holds the check buckets of
# successive `gh pr checks` calls, separated by ";" (one call's buckets
# separated by spaces, an empty element for "no checks yet"); the last element
# repeats. GH_PR_EXISTING is the URL of an open pull request for the branch,
# GH_PR_OPEN_FALLBACKS the numbers of other open fallback pull requests.
stub_site_gh() {
    make_stub gh "
echo \"gh \$*\" >>\"$CALL_LOG\"
if [ -n \"\${GH_FAIL_ON:-}\" ]; then
    case \"\$*\" in *\"\$GH_FAIL_ON\"*) echo \"gh: simulated failure\" >&2; exit 1 ;; esac
fi
case \"\$1 \$2\" in
    'pr list')
        case \"\$*\" in
            *--head*) [ -n \"\${GH_PR_EXISTING:-}\" ] && echo \"\$GH_PR_EXISTING\" ;;
            *) printf '%s\\n' \${GH_PR_OPEN_FALLBACKS:-} ;;
        esac
        exit 0 ;;
    'pr create') echo '$PR_URL'; exit 0 ;;
    'pr checks')
        count_file=\"$TEST_TMP/checks-count\"
        n=\$(( \$(cat \"\$count_file\" 2>/dev/null || echo 0) + 1 ))
        echo \"\$n\" >\"\$count_file\"
        seq=\"\${GH_PR_BUCKETS_SEQ-pass}\"
        buckets=\$(printf '%s' \"\$seq\" | awk -F';' -v n=\"\$n\" '{ print (n <= NF ? \$n : \$NF) }')
        [ -n \"\$buckets\" ] || { echo \"no checks reported on the 'x' branch\" >&2; exit 1; }
        printf '%s\\n' \$buckets
        exit 8 ;;
esac
exit 0"
}

run_site() {
    SITE_CHECKS_INTERVAL=0 bash "$RELEASE_DIR/update-site-fallback.sh" "$@" </dev/null
}

site_file_on() {
    git --git-dir="$TEST_TMP/site.git" show "$1:src/data/release-fallback.json"
}

test_site_fallback_pr_is_merged_once_checks_pass() {
    setup_site_repo 0.2.0
    stub_site_gh
    assert_status 0 run_site 0.3.0
    assert_eq '{ "version": "0.3.0", "dmg": "AgentTacho-0.3.0.dmg" }' "$(site_file_on release-fallback-0.3.0)"
    assert_contains "$(cat "$LAST_OUT")" "site: opened $PR_URL"
    assert_eq "chore: release fallback 0.3.0" "$(git --git-dir="$TEST_TMP/site.git" log -1 --format=%s release-fallback-0.3.0)"
    assert_contains "$(cat "$CALL_LOG")" "gh pr create -R example/site --base main --head release-fallback-0.3.0 --title chore: release fallback 0.3.0"
    assert_contains "$(cat "$CALL_LOG")" "gh pr merge $PR_URL -R example/site --squash --delete-branch"
    assert_contains "$(cat "$LAST_OUT")" "site: merged $PR_URL (fallback 0.3.0)"
}

test_site_fallback_already_current_changes_nothing() {
    setup_site_repo 0.3.0
    stub_site_gh
    assert_status 3 run_site 0.3.0
    assert_not_contains "$(cat "$CALL_LOG")" "gh pr create"
    assert_contains "$(cat "$LAST_OUT")" "site: fallback already names 0.3.0"
    git --git-dir="$TEST_TMP/site.git" rev-parse --verify -q release-fallback-0.3.0 >/dev/null &&
        fail "a branch was pushed although the fallback was current"
    return 0
}

test_site_fallback_waits_for_pending_checks() {
    setup_site_repo 0.2.0
    stub_site_gh
    GH_PR_BUCKETS_SEQ=";pending pass;pass pass" assert_status 0 run_site 0.3.0
    assert_eq "3" "$(grep -c 'gh pr checks' "$CALL_LOG")"
    assert_contains "$(cat "$CALL_LOG")" "gh pr merge"
}

test_site_fallback_failed_check_leaves_the_pr_open() {
    setup_site_repo 0.2.0
    stub_site_gh
    GH_PR_BUCKETS_SEQ="pass fail" assert_status 4 run_site 0.3.0
    assert_not_contains "$(cat "$CALL_LOG")" "gh pr merge"
    assert_contains "$(cat "$LAST_OUT")" "site: warning: a check failed on $PR_URL; left open, merge it after fixing: gh pr merge $PR_URL -R example/site --squash --delete-branch"
}

test_site_fallback_without_checks_leaves_the_pr_open() {
    setup_site_repo 0.2.0
    stub_site_gh
    GH_PR_BUCKETS_SEQ="" SITE_CHECKS_GRACE=0 assert_status 4 run_site 0.3.0
    assert_not_contains "$(cat "$CALL_LOG")" "gh pr merge"
    assert_contains "$(cat "$LAST_OUT")" "site: warning: no checks reported on $PR_URL"
}

test_site_fallback_timeout_leaves_the_pr_open() {
    setup_site_repo 0.2.0
    stub_site_gh
    GH_PR_BUCKETS_SEQ="pending" SITE_CHECKS_TIMEOUT=0 assert_status 4 run_site 0.3.0
    assert_not_contains "$(cat "$CALL_LOG")" "gh pr merge"
    assert_contains "$(cat "$LAST_OUT")" "site: warning: checks on $PR_URL did not finish in 0 s"
}

test_site_fallback_closes_superseded_fallback_prs() {
    setup_site_repo 0.2.0
    stub_site_gh
    GH_PR_OPEN_FALLBACKS="12" assert_status 0 run_site 0.3.0
    assert_contains "$(cat "$CALL_LOG")" "gh pr close 12 -R example/site --comment Superseded by $PR_URL"
}

test_site_fallback_reuses_an_open_pr_for_the_branch() {
    setup_site_repo 0.2.0
    stub_site_gh
    GH_PR_EXISTING="$PR_URL" assert_status 0 run_site 0.3.0
    assert_not_contains "$(cat "$CALL_LOG")" "gh pr create"
    assert_contains "$(cat "$LAST_OUT")" "site: reusing $PR_URL"
    assert_not_contains "$(cat "$LAST_OUT")" "site: opened"
    assert_contains "$(cat "$CALL_LOG")" "gh pr merge $PR_URL"
}

test_site_fallback_failed_merge_fails() {
    setup_site_repo 0.2.0
    stub_site_gh
    GH_FAIL_ON="pr merge" assert_status 1 run_site 0.3.0
    assert_contains "$(cat "$LAST_ERR")" "error: cannot merge $PR_URL (gh: simulated failure)"
}

test_site_fallback_unreachable_site_fails() {
    setup_site_repo 0.2.0
    stub_site_gh
    SITE_GIT_URL="$TEST_TMP/missing.git" assert_status 1 run_site 0.3.0
    assert_contains "$(cat "$LAST_ERR")" "error: cannot clone site repository: $TEST_TMP/missing.git"
}

test_site_fallback_rejects_a_bad_version() {
    stub_site_gh
    assert_status 1 run_site v0.3
    assert_contains "$(cat "$LAST_ERR")" "version must look like X.Y.Z: v0.3"
}
