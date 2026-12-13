# Plan: the three gate defects of the 2026-12-13 report (2026-12-13)

The previous plan (land from main) closed with PR #21 and the follow-ups up to 44d63a4. The owner
handed in a defect report from two new repositories bootstrapped with atelier-greenfield: two
defects in `check-isolation-tests.sh` (rule 28) and one in `ci-next.yml`. All three reproduced here.

- D1: `--all` in a TypeScript repo. `find src/test` exits 1 when the folder is absent; under
  pipefail the pipeline fails and hides a correct test. Every route fails CI.
- D2: two matching tests. `grep -q .` closes the pipe at the first match, the loop dies on SIGPIPE
  (141), pipefail fails the pipeline. Both pipelines of `has_404_test_near` carry it.
- D3: `ci-next.yml` commit step falls back to `HEAD~1`, absent on a root commit.
- O1 (silent bundle budget on a root package) and O2 (two red watchdog runs on a private GitHub Free
  repo) are design calls for the owner, not in this plan.

## Steps and definition of done

1. [x] Guard: collect matches into variables, no `grep -q` at a pipeline end, `|| true` after the
   finds; a `--selftest` with the report's eight cases plus the two-test Java case, wired into CI.
   DoD: the selftest red on the shipped guard (D1 and D2 cases), green on the fix.
2. [x] Smoke: `--all` green cases in smoke-test.sh (no src/test, two tests). DoD: red on the old guard.
3. [x] ci-next.yml: guard `HEAD~1`, lint the root commit's message alone; the Next smoke runs the
   step's own text on a one-commit repo with a stub bunx. DoD: red on the old step, green on the new.
4. [x] Changelog, a gotcha lesson, fast gates (em dash, frontmatter, citations, workflow assets),
   Bun smoke. Then ask the owner about committing.
5. [ ] Land: two commits on a branch (guard, then the Next.js step), then the owner decides the push.
   The Next.js smoke's `next build` fails on its own (SecurityFatalError, a Next.js advisory on the
   installed version); not this change, left for a separate decision.
