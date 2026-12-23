# Vue variant

Applies to a Vue 3 application or component library built with Vite. The hard rules keep their numbers from `references/standard.md`; this file gives their Vue form. Everything marked lint below is in `assets/eslint.config.js` and was seen to reject a violation.

## Layout

```
index.html
src/
├── main.ts                  # composition root: creates the gateways, mounts the app
├── config/                  # the only reader of import.meta.env; validates it once
├── page/<name>-page.vue     # page shells: call composables, pass props, own no styling
├── components/
│   ├── atoms/<name>/index.vue
│   ├── molecules/<name>/index.vue
│   └── organisms/<name>/index.vue
├── lib/
│   ├── result.ts            # Result, ok, err
│   ├── composables/         # state and effects
│   ├── gateway/             # ports and their fetch adapters
│   └── router.ts            # routes; imported by main.ts
└── test-helpers/            # fakes shared by several tests
```

Imports point one way, and lint holds it (rule 37): `components` imports nothing from the application, atoms never import molecules or organisms, molecules never import organisms, `lib` never imports `page` or `components`, and no production file imports `test-helpers`. The router names pages, so it is the exception to plan for: `main.ts` passes the page components to `createAppRouter(pages)`.

## The hard rules in Vue

| Rule | In Vue | Held by |
|:---|:---|:---|
| 1, 2, 3, 6, 7, 18 | Same TypeScript style in `.ts` and in `<script setup lang="ts">` | lint |
| 5 | `bunx --bun vite`, never `vite` or `npm run` in a script | `check-package-json.sh` |
| 11, 14 | The primary port is the page, or the composable for logic with many cases | review |
| 13 | No `mock`, `spyOn` or `vi`, no `vitest` import, no `toHaveBeenCalled` | lint |
| 12 | `import.meta.env` is read in `src/config` only | lint |
| 15 | No `eslint-disable`, `@ts-*`, `<!-- @vue-ignore -->` or `<!-- @vue-expect-error -->` | lint |
| 16, 17 | The gateway returns a `Result`; `try/catch` stays there | lint for pages, components and composables |
| 21 | Props, events, slots and `computed` in a component, nothing else | lint |
| 22 | No `class`, `:class`, `style`, `:style` or `<style>` outside `src/components/**` | lint |
| 27 | No personal data in a query string, a route `query` included | lint and `check-pii-channels.sh` |
| 29 | `AbortSignal.timeout(ms)` on every `fetch` | `check-io-deadlines.sh` |
| 35 | Complexity at most 10 per function | lint |

Coverage tiers and mutation testing are not wired in this variant. The other gates in `references/workflow.md` apply.

## Components

```vue
<!-- src/components/atoms/action-button/index.vue -->
<script setup lang="ts">
import { computed } from 'vue';

export type ActionButtonProps = { readonly label: string; readonly tone?: 'primary' | 'quiet' };
const props = defineProps<ActionButtonProps>();
const emit = defineEmits<{ press: [] }>();
const toneClass = computed(() => (props.tone === 'quiet' ? 'quiet' : 'primary'));
</script>

<template>
  <button type="button" :class="toneClass" @click="emit('press')">{{ props.label }}</button>
</template>
```

- The folder is the name, in kebab-case; the file is `index.vue`. Block order: script, template, style.
- Props are type-based and `readonly`; the props type is exported.
- A two-way value is a prop and an `update:<name>` event. `defineModel` is banned here: with no binding in the parent it holds its own state.
- Reading `props.x` into a constant loses reactivity (lint). Use `props.x` in the template, or `computed`.
- Open and closed, loading, empty and error are props. The page decides; the component shows.
- Reach for native HTML first: `<details>`, `<dialog>`, `<button>`. A clickable `div` fails lint.
- A link is a slot or an `href` prop. The page passes `RouterLink` in; the component never imports `vue-router`.
- List keys are stable ids, never the index.
- `v-html` is banned (lint). Rich text is rendered from structured data.

Styling uses scoped blocks, Tailwind or a component library such as Onyx, one choice per repository. Whichever it is, the application sees typed props only: wrap the library's components in your own atoms, so a page never imports the library. Colours and spacing come from tokens (CSS custom properties) in one file.

## Composables

```ts
export const useOrders = (orders: Orders): OrdersState => {
  const references = ref<readonly string[]>([]);
  const failed = ref(false);
  const reload = async (): Promise<void> => {
    const result = await orders.references();
    failed.value = !result.ok;
    if (result.ok) references.value = result.value;
  };
  return { references, failed, reload };
};
```

- Dependencies are parameters: the gateway, the clock, the logger. A composable never creates its own gateway.
- Return a typed record of refs and functions, never a `reactive` object that a caller can destructure and break.
- `computed` for a derived value; `watch` only to reach something outside Vue. A watcher that sets a ref is a `computed` written badly.
- Every listener, timer and subscription is released in `onScopeDispose`.
- When two calls can overlap, the last request wins: keep a sequence number or abort the earlier call.
- State shared by several pages: create it once in `main.ts` and hand it down with a typed `InjectionKey`, read by the page. Add Pinia when the shared state has several writers, and keep each store behind a composable.

## Gateway

A gateway is a port (a function-type record) with one `fetch` adapter. It checks the shape of the answer, because JSON from a server is `unknown`, and maps it to the application's own type. `401`, `404`, `409` and a timeout are different error kinds when the page reacts to them differently. A stale write comes back as `conflict` with the current record, and the page shows it (rule 31).

Two adapters satisfy each port: the real one and a hand-written fake with canned data, so a page can be built before its server exists.

## Pages, routes and forms

- A page is short: call composables, map a `Result` to props, place organisms in a `<main>`.
- A route parameter is outside input: parse it to a branded type before use (rule 12), and show a "not found" state when it fails.
- Load pages lazily, `() => import('./page/orders-page.vue')`, so each route is its own chunk.
- A route guard improves navigation; it is not access control. The server decides (rule 28).
- A search that contains personal data goes in a POST body, never in the route query (rule 27).
- A form keeps one draft in a composable and one pure `validate(draft)` that returns a `Result`. Errors sit next to their field, linked with `aria-describedby`, and the first one takes the focus.
- Every page has four designed states: loading, empty, error with a next step, and content.
- Text comes from a catalogue. With `vue-i18n`, only pages call `t()`; components receive the final words.

## Logger

`console.*` is banned (rule 4). A composable that must report something takes a `Logger` as a parameter: `{ warn(event, details), error(event, details) }`. `main.ts` creates the one adapter, which posts to your own server through a gateway, with a deadline, and removes personal fields first (`references/privacy.md`).

## File IO

A browser application has none. A build script under `scripts/` uses `Bun.file` and `Bun.write` (rule 20).

## Testing

`bun test` cannot read a `.vue` file by itself. `assets/vue-preload.ts`, loaded by `bunfig.toml`, compiles it and provides a DOM.

```ts
test('an unavailable order service shows what to do next', async () => {
  const page = mount(OrdersPage, { props: { orders: { references: async () => err({ kind: 'unavailable', message: 'network' }) } } });
  await page.find('button').trigger('click');
  await flushPromises();
  expect(page.text()).toContain('Try again');
});
```

- Test what a person sees and does: text, roles, clicks. Never `wrapper.vm`, a class name or a snapshot.
- Mount the real page with its real components. `shallowMount` and stubs are mocks (rule 13).
- Many cases of one calculation: test the composable or the pure function, not the page.
- A composable that uses lifecycle hooks needs a component: mount a small page around it.
- Components are props in, HTML out. Lint, types and Storybook cover them; the page test proves the wiring.
- The gateway test uses `installFetchMock` (`references/testing-infra.md`).

## `package.json`

Copy `assets/package.json` and set the name. The ranges are samples: `bun install`, then `bun update`, then commit `bun.lock`. Keep the two TypeScript aliases: ESLint and `vue-tsc` need the 6.0 API.

## `eslint.config.js`

Copy `assets/eslint.config.js` unchanged. A rule that is wrong for the repository changes there, with its reason, never inline. ESLint replaces a rule's options when a second block matches a file, so a new block repeats every list it still needs.

## Bootstrap checklist

1. `git init -b main`, then copy to the root: `assets/package.json`, `assets/eslint.config.js`, `assets/tsconfig.json`, `assets/bunfig.toml`, `assets/vite.config.ts`, and `assets/gitattributes` as `.gitattributes`. Ignore `node_modules/` and `dist/`.
2. Copy to `scripts/`: `assets/vue-preload.ts`, `assets/lint-staged.sh`, `assets/check-package-json.sh`, `assets/check-commit-size.sh`, `assets/check-commit-messages.sh`, `assets/check-commit-range.sh`, `assets/check-disciplines.sh`, `assets/check-pii-channels.sh`, `assets/check-io-deadlines.sh`, `assets/check-data-lifecycle.sh`, `assets/check-docs.sh`, `assets/check-bundle-size.sh`, `assets/check-reply.py`.
3. Copy `assets/pre-commit` and `assets/commit-msg` to `.githooks/`, make them executable, and run `git config core.hooksPath .githooks`.
4. Copy `assets/ci.yml` to `.github/workflows/ci.yml` and `assets/claude-settings.json` to `.claude/settings.json`. Merge the settings when the file exists.
5. Copy `assets/result.ts` and `assets/result.test.ts` to `src/lib/`.
6. Put the text of `assets/claude-md-pointer.md` at the top of `CLAUDE.md`.
7. `bun install`, then write one page through its first failing test. `bun run test`, `lint`, `typecheck` and `build` all pass before the first commit.
8. Optional, for a GitHub repository that lands by pull request: the branch and landing files that `references/workflow.md` describes.

## Moving an existing repository

Work in this order, one landing per step, and ask before each commit: Bun in place of npm (delete `package-lock.json`, run `bun install`); the tests from Vitest to `bun test`, replacing each mock with a fake; the hooks and CI; then the lint config, one directory at a time through its `files` globs. Options API components and `class` attributes in pages move when their page is next changed.

## Red flags

- A `ref`, `watch`, `inject` or `use*` call under `src/components/**`.
- A page with a `fetch`, a `class` or more than one responsibility.
- A watcher whose only effect is to set another ref.
- `as` on data that came from the network.
- A test that reads `wrapper.vm`, stubs a child or checks a class name.
- A token or an email in `localStorage`, a URL or a log line.
