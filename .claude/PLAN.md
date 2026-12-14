# Plan: the six improvements and the Snyk W013 finding (2026-12-13)

PRs #25 and #26 landed the field report (main e3f7bdd). The owner asked for all six follow-ups and a
read of the skills.sh Snyk finding (W013 MEDIUM, scored low 0.10 by Snyk itself: `check-host.py
--apply` changes the GitHub configuration with an admin token).

The pipefail sweep found a defect of D1's class: `check-pii-channels.sh --all` exits 1 with no message
when there is no `src` (the documented Next.js layout, packages/<app>/src), so `check-disciplines.sh
--all` fails CI silently. And the guards read only the root `src`, so a monorepo is unguarded.

## Steps and definition of done

1. [x] pii-channels on an absent src: pass, as the other guards do. A smoke case runs every --all
   guard in a repo with no src. DoD: red on the old guard, green on the fix, Bun smoke green.
2. [x] One range path for the commit-message gate: ci-next.yml writes a commitlint wrapper and calls
   `check-commit-messages.sh` through its existing `COMMIT_MSG_HOOK`. DoD: the Next smoke runs the
   step on a root commit and on a range; check-workflow-assets green; Next smoke green.
3. [x] Advisory probe: a script that asks the npm advisory database about every exact pin in the
   Next.js template, with --selftest on a stubbed answer, weekly in canary.yml. DoD: selftest red and
   green; a live run clean on 16.5.1 and red on 16.4.2.
4. [x] Java smoke: cache ~/.m2 keyed on the canonical pom (java-quarkus.md). DoD: ci.yml parses.
5. [x] Hooks path: a SessionStart hook in this repo's .claude/settings.json warns when core.hooksPath
   is not .githooks. DoD: the hook prints on an unset path and nothing on a set one.
6. [x] Changelog, lesson, fast gates, smokes; ask the owner about commits.
7. [x] Owner decisions: plan-first `--apply` and the guard roots landed (#28); tier 2 ran instead of
   tier 1 (a superset): skill 58/61, unaided 35/61, two grader false negatives, h5's 7.3 a real miss
   (1 of 3 samples wrote the policy; the fixture has no migrations/).
8. [ ] Release 2.9.0: the tier-2 record and the changelog/README on a branch, PR, land; the owner
   pushes the tag v2.9.0 and checks `git ls-remote origin 'refs/tags/v2.9.0^{}'` and the Release body.
9. [ ] Next, the owner's call: isolation.md says to write the migration where no tooling exists
   (then tier 1 on h5), and widen the a4 and h7 patterns with a re-freeze.
