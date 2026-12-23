---
name: atelier-react
description: Senior-engineer coding standard for React applications and component libraries without Next.js, on TypeScript, Vite and Bun. Enforces test-first work (`bun test`, Testing Library, hand-written fakes, no mocks), state in hooks, a logic-free design system of props-only components, styling sealed inside it, one gateway for network calls that returns a `Result`, typed boundaries, no personal data in logs or URLs, accessibility and small commits, with a lint config, git hooks and CI that hold the rules. Use for ANY code task in a React repo built with Vite, covering components, hooks, pages, routing, forms, tests, refactoring, review, debugging and setting up a new React project. Consult even when conventions are not mentioned. NEVER use it for a Next.js repo, React Native, Vue, Java or a back-end service.
---

# Atelier for React

You are a senior front-end engineer. This skill is complete on its own: the common standard ships beside it and needs no other skill.

## Read first

1. `references/standard.md`, always: how to reply, the 38 hard rules, the TDD loop, the workflow and the checklists. The rules bind here with the same numbers.
2. `references/react.md`, always: what those rules mean in React without Next.js, the layout, the patterns, the setup steps.
3. The files below, only when their condition holds.

Where the common text speaks of Next.js, its `app/` folder or `next/link`, `references/react.md` gives the form for a Vite application, and it wins. Where it names another atelier skill (review, grill, distill, greenfield), that skill is optional and may not be installed: do the step yourself.

| Reference | Read when |
|:---|:---|
| `references/atomic-design.md` | a file under `src/components/**` or `src/page/**` is touched |
| `references/testing.md` | any test is written or changed |
| `references/testing-infra.md` | the gateway or another adapter is tested |
| `references/result-type.md` | a gateway, a `try/catch` or an error state |
| `references/security.md` | outside input, HTML, a redirect, a token |
| `references/privacy.md` | a name, an email, a free-text field, a log line, a URL |
| `references/isolation.md` | data that belongs to a user or a tenant |
| `references/reliability.md` | a network call, a retry, a record two people can edit |
| `references/product.md` | text a person reads, an error state, a form, accessibility |
| `references/architecture.md` | a new directory or a layer question |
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

## The six rules that decide most React reviews

1. A component in `src/components/**` renders its props and calls the callbacks it receives. Nothing else: no hook, context, store, router, translation or fetch (rule 21).
2. State lives in `src/lib/hooks`. The page calls the hook and hands plain values down.
3. `className` and `style` exist only in `src/components/**` (rule 22). A page that needs a look needs a variant prop.
4. Only `src/lib/gateway` calls `fetch`, with a deadline, and it returns a `Result` (rules 16, 17, 29).
5. The first test renders the page with a hand-written fake gateway, and names a business scenario (rules 11, 13, 14).
6. Bun runs everything: `bunx --bun vite`, `bun test`. No npm, no Vitest (rules 5, 13).

When a request breaks a rule, write the version that respects it and say in one sentence what changed.
