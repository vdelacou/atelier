# Plan: the report's follow-ups, O1, O2 and the Next.js advisory (2026-12-13)

PR #25 landed D1-D3 (main 39c83a5). The owner approved the rest: O1 (the Next.js bundle budget
passes when it checked nothing), O2 (a private repo on GitHub Free gets two red watchdog runs before
`--apply`), and the local `next build` stop: 16.4.2 sits in seven moderate advisories (<=16.4.4).

## Steps and definition of done

1. [x] Next pin: 16.4.2 to the latest 16.x in the smoke fixture and nextjs-monorepo.md.
   DoD: no advisory on the new version; Next smoke `next build` green locally.
2. [x] O1: the bundle step fails when it checked zero exports, the message names the layout.
   DoD: the Next smoke runs the step's own text, red with no export, green with one; red on the old step.
3. [x] O2: atelier-greenfield asks visibility and plan before the first commit; a private repo on
   GitHub Free opts out in branches.yml then; `--apply` right after the first push. DoD: frontmatter
   and em-dash gates green; workflow.md agrees.
4. [x] Changelog, fast gates, both smokes; ask the owner about committing.
