# Plan: `atelier-next`, the standalone Next.js zip

Owner, 2026-12-24: yes to a Next.js skill, with Next.js kept in `atelier` too. No commit before the
owner has seen the result. The five earlier stack skills are finished (CHANGELOG, Unreleased).

## Decided

- `skills/atelier/references/nextjs-monorepo.md` stays the one source of the Next.js rules. The zip
  carries it, and `references/next.md` holds only what that file borrows from the Bun reference.
- The `atelier` description does not change, so its triggering does not either.
- No Next.js variant of the Storybook skill in this plan.

## Steps

1. [x] `stacks/atelier-next/` and its manifest entry. Done: `build-skill-zips.py --check` reads 6
   packages, 0 problems.
2. [x] `ci-next.yml` budgets an app at the repository root as well as `packages/*`. Done: the smoke
   test proves it green under budget and red over it.
3. [x] `smoke-test-next.sh` runs from `skills/atelier` or from the unpacked zip, and lints, tests and
   typechecks the server logger files in the server package. Done: both runs pass; CI runs both.
4. [x] Routing: `probe-root-next`, `sets/stack-next.json`. Done: `atelier-next` alone loads on its own
   set and stays quiet in a Vite React repo. Measured 2026-12-24: alone 8/8, with the four companions
   9/9, and in a Vite React repo 0 loads in 12 sessions (3 in 11 before the description named the `next`
   dependency). On a loaded machine that last set needs `--timeout 300`: at 90 s, 14 of 24 ended unread.
5. [x] Companions, README, CHANGELOG, CLAUDE.md. Done: no text still says five zips.

Not done: server actions are described in the zip's `references/next.md` only, the shared reference does
not cover them, and no smoke test plants one. No comparison of code written with and without the skill.
