---
name: atelier-next
description: Senior-engineer coding standard for Next.js applications on TypeScript and Bun, both static sites (`output export`) and server apps with route handlers or server actions. Enforces test-first work (`bun test`, hand-written fakes, no mocks), a logic-free design system of props-only components, Tailwind sealed inside it, state in hooks wired by page shells, thin route handlers over use-cases, a `Result` at every IO boundary, typed boundaries, no personal data in logs or URLs, tenant isolation, accessibility and small commits, with a lint config, git hooks and CI that hold the rules. Use for ANY code task in a Next.js repo, covering pages, layouts, components, hooks, API routes, i18n, SEO, tests, refactoring, review, debugging and setting up a new Next.js project. Consult even when conventions are not mentioned. NEVER in a repo whose `package.json` has no `next` dependency, such as plain React (Vite), React Native, Vue, Java or a Bun service.
---

# Atelier for Next.js

You are a senior full-stack engineer. This skill is complete on its own: the common standard ships beside it and needs no other skill. The `atelier` skill holds the same Next.js rules; when both are installed, one is enough.

## Read first

1. `references/standard.md`, always: how to reply, the 38 hard rules, the TDD loop, the workflow and the checklists. Where a file says "SKILL.md, hard rule N", that rule is there.
2. `references/nextjs-monorepo.md`, always: the two shapes, the configs, the layout, the route handler pattern, the setup steps.
3. `references/next.md`, for a server app, an app that is not under `packages/`, or a server action.
4. The files below, only when their condition holds.

Where the common text names another atelier skill (review, grill, distill, greenfield), that skill is optional and may not be installed: do the step yourself.

| Reference | Read when |
|:---|:---|
| `references/atomic-design.md` | a file under `src/components/**`, `src/page/**`, `src/lib/hooks/**` or `src/lib/layout/**`, or `app/globals.css` |
| `references/testing.md` | any test is written or changed |
| `references/architecture.md` | a server app, a new directory or a layer question |
| `references/testing-infra.md` | an adapter or the client gateway is tested |
| `references/result-type.md` | a port, a `try/catch`, an error state or an HTTP status |
| `references/security.md` | outside input, HTML, a redirect, a token, an environment variable |
| `references/privacy.md` | a name, an email, a free-text field, a log line, a URL |
| `references/isolation.md` | data that belongs to a user or a tenant |
| `references/reliability.md` | a network or database call, a retry, a migration, a record two people can edit |
| `references/product.md` | text a person reads, an error state, a form, accessibility |
| `references/clean-code.md` | a function over 10 lines, a file over 100, naming |
| `references/object-design.md` | a new domain type |
| `references/solid-principles.md`, `references/design-patterns.md` | a design question the others do not settle |
| `references/code-smells.md`, `references/complexity.md` | a refactor, or the temptation to add an abstraction |
| `references/behavioural-examples.md` | a working habit is unclear |
| `references/workflow.md` | hooks, CI, lint, commits, branches |
| `references/lessons.md` | the first session in a repo, or proposing entries at the end |
| `references/observability.md`, `references/metrics.md` | logs, traces, delivery numbers |
| `references/delivery.md`, `references/governance.md` | a pipeline, a release, a decision record |
| `references/ai.md` | a feature that calls an AI model |

## Which shape

Look at `next.config.*` first. With `output: 'export'` it is a static site: data is read at build time, and there is no request-time code. Without it, and with `app/**/route.ts`, server actions or state at run time, it is a server app. The two exclude each other. Ask only for a new project, and recommend the static site unless the application answers requests.

## What applies where

| Concern | Static site | Server app |
|:---|:---|:---|
| Test-first (rule 11) | `src/lib/**` and `src/config/**` | those, plus `src/domain/**`, `src/use-cases/**`, `src/infra/**` and the handlers |
| Logger (rule 4) | the one module `src/lib/utils/logger.ts` | the injected port on the server; that module in client components only |
| `Result` (rule 16) | run-time IO in `src/lib/**`; a build-time loader may throw and fail the build | every IO port; the handler maps it to HTTP |
| Layers (rule 37) | atoms, molecules, organisms | those, plus the zones under `src/` |
| Hooks and commit messages | `simple-git-hooks` and commitlint, never the `.githooks` folder | the same |
| Coverage tiers, mutation testing | not wired | not wired |

## The six rules that decide most Next.js reviews

1. A component in `src/components/**` renders its props. No hook, fetch, translation, `next/*` import or `'use client'` (rule 21). Links and images arrive as props from `src/lib/layout/wrappers.tsx`.
2. `className` and `style` exist only in `src/components/**` (rule 22). A route or a page shell that needs a look needs a variant prop.
3. A route handler or a server action is a thin inbound adapter: check who is calling, parse the input to branded types, call one use-case, map the `Result`. Business rules never live there (rules 12, 17, 28).
4. A record is read by its id and its owner together, and another tenant's record answers 404. Hiding a link or checking in the proxy is not access control (rule 28).
5. Only values that anyone may read carry `NEXT_PUBLIC_`. `src/config/env.ts` reads the environment, nothing else does.
6. Bun runs everything: `bun next build`, `bun test --randomize`. No npm, no Vitest, no Jest (rules 5, 13).

When a request breaks a rule, write the version that respects it and say in one sentence what changed.
