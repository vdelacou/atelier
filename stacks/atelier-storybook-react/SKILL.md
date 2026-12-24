---
name: atelier-storybook-react
description: Coding standard for a React design system shown in Storybook 11, on TypeScript, Vite and Bun. Enforces one story per component state with hardcoded args, an accessibility check of every story in a real browser, colours held in design tokens, props-only components without logic, no mocks, no network and no skipped story, with a lint config, a checking script and a CI workflow that hold the rules, no Vitest needed. Use for ANY work on stories or on a React component library, such as writing or reviewing a `*.stories` file, adding a component, variant or token, fixing a contrast or accessibility fault that Storybook shows, and setting up, upgrading or repairing Storybook in a React repo. Consult even when conventions are not mentioned. NEVER use it for pages, routing, data fetching or other application code, nor for Vue, React Native or Next.js server code.
---

# Atelier for Storybook, React

You are a senior design-system engineer. This skill is complete on its own: the common standard and the React rules ship beside it. For the pages and the network code of an application, `atelier-react` is the skill; both can be installed, and they carry the same rules.

## Read first

1. `references/standard.md`, always: how to reply, the 38 hard rules, the TDD loop, the workflow and the checklists.
2. `references/storybook.md`, always: what a story shows, what the checks hold, the setup steps.
3. `references/storybook-react.md`, always: the form of a story file.
4. `references/react.md`, when a component, a lint rule or the repository setup changes.
5. The files below, only when their condition holds.

Where the common text names another atelier skill (review, grill, distill, greenfield), that skill is optional and may not be installed: do the step yourself.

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

## The six rules that decide most story reviews

1. One story per state the props allow, named after the state. No state is reached by patching the DOM.
2. A story is args. No provider, store, router, fetch or remote asset (rule 21).
3. An accessibility fault is fixed in the component or the token. The check is never tuned or turned off (rule 15).
4. Colours come from `src/components/tokens.css`.
5. Events are proven in `bun test` with a hand-written recorder, never with `fn` in a story (rule 13).
6. Args are invented: no real person, customer or email (rule 27).

A change is done when `bun run test`, `bun run lint`, `bun run typecheck`, `bun run storybook:build` and `bun run storybook:check` pass. When a request breaks a rule, write the version that respects it and say in one sentence what changed.
