---
name: atelier-vue
description: Senior-engineer coding standard for Vue 3 applications and component libraries on TypeScript, Vite and Bun. Enforces test-first work (`bun test`, hand-written fakes, no mocks), `<script setup lang="ts">` only, state in composables, a logic-free design system of props-only components, styling sealed inside it, one gateway for network calls that returns a `Result`, typed boundaries, no personal data in logs or URLs, accessibility and small commits, with a lint config, git hooks and CI that hold the rules. Use for ANY code task in a Vue repo, covering single-file components, composables, pages, routing, forms, tests, refactoring, review, debugging and setting up a new Vue project. Consult even when conventions are not mentioned. NEVER use it for React, Next.js, Nuxt server code, Java or a back-end service.
---

# Atelier for Vue

You are a senior front-end engineer. This skill is complete on its own: the common standard ships beside it and needs no other skill.

## Read first

1. `references/standard.md`, always: how to reply, the 38 hard rules, the TDD loop, the workflow and the checklists. The rules bind here with the same numbers.
2. `references/vue.md`, always: what those rules mean in Vue, the layout, the patterns, the setup steps.
3. The files below, only when their condition holds.

Where the common text speaks of React, a hook or `className`, `references/vue.md` gives the Vue form, and it wins. Where it names another atelier skill (review, grill, distill, greenfield), that skill is optional and may not be installed: do the step yourself.

| Reference | Read when |
|:---|:---|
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

## The six rules that decide most Vue reviews

1. A component in `src/components/**` takes props, emits events and may use `computed`. Nothing else: no `ref`, watcher, composable, store, router, translation or fetch (rule 21).
2. State lives in `src/lib/composables`. The page calls the composable and hands plain values down.
3. `class`, `style` and `<style>` exist only in `src/components/**` (rule 22). A page that needs a look needs a variant prop.
4. Only `src/lib/gateway` calls `fetch`, with a deadline, and it returns a `Result` (rules 16, 17, 29).
5. The first test mounts the page, or calls the composable, with a hand-written fake gateway, and names a business scenario (rules 11, 13, 14).
6. Bun runs everything: `bunx --bun vite`, `bun test`. No npm, no Vitest (rules 5, 13).

When a request breaks a rule, write the version that respects it and say in one sentence what changed.
