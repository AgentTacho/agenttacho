# Code Review: Seasonal Easter Eggs (Snow, Santa, New Year)

Spec compliance before the deep review was 24 of 24 functional requirements and 10 of 10 edge cases (100%); the spec has no Constants section. Two requirements were met in the code paths the compliance pass traced but failed under conditions the deep review found: FR-003 (no snow below a full-width tinted band once two or more sections show) and SC-001 (first flakes could stay out of view for more than 0.5 s). Both are fixed, and coverage was re-verified after the fix loop. Every finding, its evidence and its resolution are in [Deep Review Findings](review-findings.md).

| Severity | Found | Fixed | Remaining |
| --- | ---: | ---: | ---: |
| Critical | 0 | 0 | 0 |
| Important | 8 | 8 | 0 |
| Minor | 21 | 19 | 1 (plus 1 rejected) |
| Notable | 5 | 1 acted on | 4 |

## Deep Review Report

**Gate: PASS** (after 3 fix rounds and a final verification pass; 0 Critical, 0 Important remaining). Invocation: quality-gate from the autonomous ship pipeline.

**Review agents:** correctness, architecture and idioms, security, production readiness and test quality each ran in an isolated context against the spec and the branch diff. CodeRabbit ran 3 times, Codex 4 times, and two fresh verification agents re-reviewed the fix rounds. Goal Alignment was skipped (no pull request exists for this branch). Copilot was skipped (disabled in config, CLI not installed). cc-review delegation was not available, so the built-in review ran. The security agent found nothing.

**Key fixes applied:**

1. **Important: snow stopped at the first full-width band** (FR-003, FR-004). Each flake now has a rest depth: 40% rest on the first edge they reach, the others fall in front of every edge above their depth and rest on the first one at or below it. Snow falls over the whole panel and every depth collects snow, even below six stacked bands. Two intermediate designs (a per-edge roll, a uniform depth) were rejected by Codex in later rounds. (codex)
2. **Important: snow visible within 0.5 s** (SC-001). The first seed covers the panel and waits for its laid-out height. (codex, verification agent)
3. **Important: a greeting scrolled out of view** (FR-011, FR-012). `snowViewport()` scrolls the greeting row into view when it appears, without touching a call site. (codex)
4. **Important: one Reduce Motion pile path** (FR-021). The view and the test now use the same function, so the test covers the code the app draws. (architecture agent)
5. **Important: missing controller-level tests.** Piles across 16 openings and the midnight reset (SC-005), and the greeting's hidden, fading, shown sequence with an injected sleep, awaited deterministically. (test quality agent, codex, coderabbit)
6. **Minor, cancellation race** (FR-015, FR-020). A generation counter stops a greeting task whose sleep ended just before the toggle went off or the dropdown closed. (correctness agent)
7. **Important and Minor: frames dictionary growth** (FR-008). Frames now leave with their catcher's mark through the same departure signal the piles use, instead of growing for the app's lifetime. Pruning at close was tried and dropped because it raced a late mark. (production readiness agent, correctness agent, codex, coderabbit)
8. **Minor: API and cleanups.** The module's public API is narrowed to the four contract symbols (FR-023). Unused API and unused parameters are removed. The bar track clearance comes from its constants, and the footer clearance comment and research R7 explain the scrolled case. FR-023 and SC-007 now name the configuration field's test suite. (architecture agent)
9. **Minor: test gaps closed.** Slide-off distance bound, neighbor at another height, Reduce Motion greeting counts as played, toggle back on later on Jan 1, scene state after close and toggle off, no snow on the New Year, bob amplitude, fireworks timing for 40 seeds, and a non-boolean configuration value. (test quality agent)

**Rejected:** CodeRabbit's unverified concern that a close path might skip `isOpen = false`. The dropdown sets it on resigning key, its only close path, and the same flag drives its own timers.

**Remaining (Minor):** scrolling the greeting into view moves a dropdown left scrolled down to the top, and it stays there for the next opening. This is the price of FR-012's greeting being visible. It happens on one opening a year, and macOS 14 offers no offset API to a modifier for restoring the old position. Check it in the walkthrough with the `newyear` preview.

**Notable for the walkthrough and later:** per-catcher 10 fps pile timelines (SC-004 cost in long dropdowns), no log line when the Santa artwork fails to decode, duplicated state between controller and scene, and a possible one-frame 28 pt resize when the greeting row appears at an opening (FR-022). Check the last one by hand with the `newyear` preview.

**Test suite:** `make test` passed after every round; one timing test failed once under load (load average 14) and passed on the immediate rerun. The seasonal suite grew from 56 to 70 tests. `make test-release` passed with 267 tests. The call sites outside the module still take 16 lines (SC-007); all fix-round changes there replaced existing lines.

**Post-fix spec coverage:** 24 of 24 functional requirements verified after the fix loop.
