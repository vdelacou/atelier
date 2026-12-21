# Plan: the council's five blockers and the ten known flaws in the rule 26 and 27 gates

Started 2026-12-20. Source: the audit council report (scratchpad `council/REPORT.md`, 5 blockers,
43 flaws, 23 nits) and the role 9 patches and fixtures in scratchpad `council/known-flaws/`. The
patches are drafts: each step re-derives its change on the live tree, never applies a patch blind.
The 43 flaws and 23 nits are out of scope here; step 14 triages them into the next plan.

## Decisions the owner makes first

0. [x] Answered 2026-12-21: D1, D2, D3, D5 as recommended. D4 scrub approved in principle; the
   exact rewrite and force push are confirmed again at the time (rule 25). D6 drafted in step 9.
   Each answered in this file before the step that needs it:
   - D1 (flaw 3). A surname alone: stays a review duty (recommended, documented as such next to
     the lone first name), or a match on the git name's last word.
   - D2 (flaw 4). Derive the employer from the committer's email domain: no (recommended, it
     blocks a google.com committer on `https://www.google.com/maps`); the doctrine tells the owner
     to put the internal domain in `IDENTITY_DENYLIST` instead.
   - D3 (flaw 6). Where `--history` runs: a named step of the pre-public checklist in
     workflow.md (recommended), or also CI.
   - D4 (flaw 6). Commit f442472 holds a name in `.claude/LESSONS.md`: scrub it with a
     `git filter-repo` rewrite and force push, or leave it. The owner's call alone (rule 25).
     Dropped 2026-12-21 by the owner, after reading the exact commands: the address is already
     public as the author of 456 commits (metadata, allowed by rule 26), GitHub keeps the old
     commits reachable by hash and through merged pull request refs without a support purge, and
     the rewrite would re-hash 484 commits and 11 tags and orphan the `@430c740` citations. The one
     `--history` hit on f442472 is the accepted exception (LESSONS.md, 2026-12-21).
   - D5 (B4). An empty PIT report on a narrowed run: pass when every targeted class produced
     zero mutations (recommended), the full sweep keeps failing on empty.
   - D6 (B5). Adopt mode: which whole-tree hook gates are held, and how each is restored.

## Steps (one commit each unless noted; <=10 files, <=300 lines)

1. [x] Identity gate, flaws 1, 3, 5, 6 (`check-identity.sh`): denylist entries of any length
   (the 4-char floor stays for git names), "Last, First" order, the hook reads the index's
   `.github/visibility` and asks `gh repo view` when it says private, `--history` mode.
   Done when the identity fixture passes 10/10 red and the allowed cases stay green, and the red
   cases are in smoke-test.sh (the gate is one shared script), grepping `hard rule 26`; the Next
   and Java smoke tests stage the visibility file. (Code done 2026-12-21; fixture 10/10, the
   original misses 4; the email-domain part of the draft dropped per D2.)
2. [x] CI passes `IDENTITY_DENYLIST: ${{ secrets.IDENTITY_DENYLIST }}` (flaw 2, a secret so the
   log masks the names) in `ci.yml`, `ci-next.yml`, `ci-java.yml` and this repo's ci.yml; the
   doctrine says fork PRs see no secret. `check-workflow-assets.sh` check 5 fails an identity step
   without both inputs. Done when its selftest is red on the old shape and the assets pass.
   (Code done 2026-12-21; selftest and assets green, red on HEAD's ci.yml.)
3. [x] PII gate, flaws 7, 8, 10, plus B1 for this guard: `name` and `_`/`-` separated forms,
   nested parens and concatenation in log calls, Java `infof`/SLF4J messages, and the `app` and
   `packages/*/app` roots and pathspecs. Close the three false alarms the chair reproduced
   (`emailsSent`, `addresses.size()`, `rotatedTokens`) and keep `?filename=`, `?pageToken=` green.
   Done when the PII fixture is fully red, the false-alarm cases are green, and the smoke tests
   carry a `packages/web/app/api/` red case grepping `(rule 27)`.
4. [x] B1 for `check-io-deadlines.sh` and `check-data-lifecycle.sh`: the same `app` roots.
   Done when a fetch without a deadline and a hard delete under `packages/web/app/api/` fail both
   modes, in smoke-test.sh and smoke-test-next.sh.
5. [x] Flaw 9, the redactor: recursive walk, suffix matching (`*email`, `*phone`, `*name`), in
   `security.md` and `bun-typescript.md`; the Java redaction filter wording in `java-quarkus.md`.
   Done when the redact fixture prints ok, `check-citations.py --reanchor` has run and the owner
   has read the changed evidence before `--lock`.
6. [x] B2, isolation guard: `--all` lists candidates with `git ls-files`, the route pattern takes
   an optional `packages/<app>/` prefix and the `app/api/` globs, wired into the Next server
   sub-variant (hook, ci-next, smoke red). Done when a workspace route with no 404 test fails
   both modes and `--selftest` has a workspace case.
7. [x] B3, Java suppression ban: `git ls-files '*.java'` under any `src/`, match the fully
   qualified and spaced forms. Done when fully qualified, spaced and submodule red fixtures fail
   in smoke-test-java.sh.
8. [x] B4, per D5: a flag on `check-pit-score.py` used only by `pit-changed.sh`. Done when a
   record-only change passes the narrowed run and an empty report still fails the sweep, both in
   smoke-test-java.sh.
9. [x] B5, per D6: atelier-review-me adopt mode names each whole-tree hook gate per variant, how
   it is held, and the step that restores it. Done when the adopt walk-through has no slice that
   no hook can pass.
10. [x] Cascade: workflow.md (Commit identity, Discipline tripwires), then atelier-greenfield,
    atelier-review-me, atelier-distill, atelier-grill-me swept for stale echoes, SKILL.md last
    (references before the SKILL.md that cites them).
    Done when a grep for the old gate behaviour finds no echo.
11. [x] Fast gates green: `check-no-em-dash.sh`, `validate-frontmatter.ts`, `check-citations.py`,
    `check-matrix-drift.py`, `check-workflow-assets.sh`, each `--selftest`.
12. [ ] The three smoke tests pass end to end (Java needs JDK 21+ and mvn); tier 1 conformance
    if a doctrine file changed (`CONFORMANCE_SINCE=da6491e`).
13. [ ] The owner approves the commits, then the push and the PR, each separately; it lands.
14. [ ] Triage the council's 43 flaws and 23 nits into the next PLAN.md.

## State on 2026-12-21 (resume here)

- Steps 1-11 done on branch `fix/council-gates`, nine commits, each passing the repo hook; the
  owner delegated the citation read and the step 9 review in this session.
- Step 12: smoke-test.sh (190 checks) and smoke-test-next.sh (68) pass end to end; smoke-test-java.sh
  cannot run here (no mvn), so CI is its first run. Tier 1 conformance not yet run.
- Step 13: done. PR #32 passed all 11 CI jobs (the Java smoke test's first run included) and
  `land.yml` merged it on 2026-12-21. D4 dropped (above).
- Owner action outside the repo: the `IDENTITY_DENYLIST` repository secret on GitHub.
