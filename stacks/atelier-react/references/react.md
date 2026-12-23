# React variant (Vite, no Next.js)

Applies to a React application or component library built with Vite. The hard rules keep their numbers from `references/standard.md`; this file gives their form here. `references/atomic-design.md` holds the design system doctrine; where it names Next.js, use the table below. Everything marked lint is in `assets/eslint.config.js` and was seen to reject a violation.

| `references/atomic-design.md` says | Here |
|:---|:---|
| `app/` routes, `'use client'` | `src/main.tsx` and the router; there is no server boundary |
| `next/link`, `next/image`, `wrappers.tsx` | the router's link, wrapped in `src/lib/layout/wrappers.tsx` |
| `app/globals.css` | `src/components/tokens.css`, imported by `src/main.tsx` |
| Tailwind utilities | Tailwind, CSS modules or a component library: one choice per repository |

## Layout

```
index.html
src/
├── main.tsx                 # composition root: creates the gateways, renders the app
├── config/                  # the only reader of import.meta.env; validates it once
├── page/<name>-page.tsx     # page shells: call hooks, pass props, own no styling
├── components/
│   ├── atoms/<name>/index.tsx
│   ├── molecules/<name>/index.tsx
│   └── organisms/<name>/index.tsx
├── lib/
│   ├── result.ts            # Result, ok, err
│   ├── hooks/               # state and effects
│   ├── gateway/             # ports and their fetch adapters
│   └── layout/wrappers.tsx  # the router's link as a plain component
└── test-helpers/            # fakes shared by several tests
```

Imports point one way, and lint holds it (rule 37): `components` imports nothing from the application, atoms never import molecules or organisms, molecules never import organisms, `lib` never imports `page` or `components`, and no production file imports `test-helpers`. Routes name pages, so the route table lives in `main.tsx`.

## The hard rules here

| Rule | In this variant | Held by |
|:---|:---|:---|
| 1, 2, 3, 6, 7, 18 | The same TypeScript style in `.ts` and `.tsx` | lint |
| 5 | `bunx --bun vite`, never `vite` or `npm run` in a script | `check-package-json.sh` |
| 11, 14 | The primary port is the page, or the hook for logic with many cases | review |
| 13 | No `mock`, `spyOn` or `vi`, no `vitest` import, no `toHaveBeenCalled` | lint |
| 12 | `import.meta.env` is read in `src/config` only | lint |
| 16, 17 | The gateway returns a `Result`; `try/catch` stays there | lint for pages, components and hooks |
| 21 | A component imports only types and `Fragment` from `react` | lint |
| 22 | No `className` or `style` outside `src/components/**` | lint |
| 27 | No personal data in a query string, a route `query` included | lint and `check-pii-channels.sh` |
| 29 | `AbortSignal.timeout(ms)` on every `fetch` | `check-io-deadlines.sh` |
| 35 | Complexity at most 10 per function | lint |

Coverage tiers and mutation testing are not wired in this variant. The other gates in `references/workflow.md` apply.

## Hooks

```ts
export const useOrders = (orders: Orders): OrdersState => {
  const [references, setReferences] = useState<readonly string[]>([]);
  const [failed, setFailed] = useState(false);
  const reload = async (): Promise<void> => {
    const result = await orders.references();
    setFailed(!result.ok);
    if (result.ok) setReferences(result.value);
  };
  return { references, failed, reload };
};
```

- Dependencies are parameters: the gateway, the clock, the logger. A hook never creates its own gateway.
- An effect reaches something outside React: a subscription, a timer, the document title. It always returns its cleanup.
- A value that follows from props or state is computed while rendering, never stored by an effect.
- Work caused by a click belongs in the click handler, never in an effect that watches a flag.
- Several values that change together are one `useReducer` with a pure reducer, tested on its own when it has many cases.
- When two calls can overlap, the last request wins: abort the earlier one in the cleanup, or keep a sequence number.
- `useMemo` and `useCallback` answer a measured problem or an effect dependency, not a habit.
- The dependency list is complete (lint). When it hurts, move the function, never silence the rule.

## Server state

Start with a hook over a gateway, as above. Add a query library such as TanStack Query when several pages share cached data or need refetching. It stays inside `src/lib/hooks`: the query function calls the gateway and turns a failed `Result` into the library's error, and the page still receives plain values. Never copy server data into a client store.

State shared by several pages is created in `main.tsx` and passed down through one typed context, read by a hook in `src/lib/hooks`. Add a store library when that shared state has several writers.

## Gateway

A gateway is a port (a function-type record) with one `fetch` adapter. It checks the shape of the answer, because JSON from a server is `unknown`, and maps it to the application's own type. `401`, `404`, `409` and a timeout are different error kinds when the page reacts to them differently. A stale write comes back as `conflict` with the current record, and the page shows it (rule 31).

Two adapters satisfy each port: the real one and a hand-written fake with canned data, so a page can be built before its server exists.

## Pages, routes and forms

- A page is short: call hooks, map a `Result` to props, place organisms in a `<main>`.
- A route parameter is outside input: parse it to a branded type before use (rule 12), and show a "not found" state when it fails.
- Load pages with `lazy`, so each route is its own chunk, and give each route an error boundary from the router. React's own needs a class, which rule 1 forbids.
- A route guard improves navigation; it is not access control. The server decides (rule 28).
- A search that contains personal data goes in a POST body, never in the URL (rule 27).
- A form keeps one draft in a hook and one pure `validate(draft)` that returns a `Result`. Errors sit next to their field, linked with `aria-describedby`, and the first one takes the focus.
- Every page has four designed states: loading, empty, error with a next step, and content.
- Text comes from a catalogue. Only pages look it up; components receive the final words.

## Logger

`console.*` is banned (rule 4). A hook that must report something takes a `Logger` as a parameter: `{ warn(event, details), error(event, details) }`. `main.tsx` creates the one adapter, which posts to your own server through a gateway, with a deadline, and removes personal fields first (`references/privacy.md`).

## File IO

A browser application has none. A build script under `scripts/` uses `Bun.file` and `Bun.write` (rule 20).

## Testing

`assets/dom-preload.ts`, loaded by `bunfig.toml`, gives `bun test` a DOM and unmounts each test's tree, so tests stay independent in random order (rule 36).

```tsx
test('an unavailable order service shows what to do next', async () => {
  render(<OrdersPage orders={{ references: async () => err({ kind: 'unavailable', message: 'network' }) }} />);
  await userEvent.click(screen.getByRole('button', { name: 'Reload' }));
  const alert = await screen.findByRole('alert');
  expect(alert.textContent).toContain('Try again');
});
```

- Find elements by role and name, as a person or a screen reader does. A test id is the last resort; a class name or a snapshot is never one.
- Render the real page with its real components. A replaced child is a mock (rule 13).
- Many cases of one calculation: test the reducer or the pure function, not the page.
- Components are props in, HTML out. Lint, types and Storybook cover them; the page test proves the wiring.
- The gateway test uses `installFetchMock` (`references/testing-infra.md`).

## `package.json`

Copy `assets/package.json` and set the name. The ranges are samples: `bun install`, then `bun update`, then commit `bun.lock`. Keep the two TypeScript aliases: ESLint needs the 6.0 API.

## `eslint.config.js`

Copy `assets/eslint.config.js` unchanged. A rule that is wrong for the repository changes there, with its reason, never inline. ESLint replaces a rule's options when a second block matches a file, so a new block repeats every list it still needs.

## Bootstrap checklist

1. `git init -b main`, then copy to the root: `assets/package.json`, `assets/eslint.config.js`, `assets/tsconfig.json`, `assets/bunfig.toml`, `assets/vite.config.ts`, and `assets/gitattributes` as `.gitattributes`. Ignore `node_modules/` and `dist/`.
2. Copy to `scripts/`: `assets/dom-preload.ts`, `assets/lint-staged.sh`, `assets/check-package-json.sh`, `assets/check-commit-size.sh`, `assets/check-commit-messages.sh`, `assets/check-commit-range.sh`, `assets/check-disciplines.sh`, `assets/check-pii-channels.sh`, `assets/check-io-deadlines.sh`, `assets/check-data-lifecycle.sh`, `assets/check-docs.sh`, `assets/check-bundle-size.sh`, `assets/check-reply.py`.
3. Copy `assets/pre-commit` and `assets/commit-msg` to `.githooks/`, make them executable, and run `git config core.hooksPath .githooks`.
4. Copy `assets/ci.yml` to `.github/workflows/ci.yml` and `assets/claude-settings.json` to `.claude/settings.json`. Merge the settings when the file exists.
5. Copy `assets/result.ts` and `assets/result.test.ts` to `src/lib/`.
6. Put the text of `assets/claude-md-pointer.md` at the top of `CLAUDE.md`.
7. `bun install`, then write one page through its first failing test. `bun run test`, `lint`, `typecheck` and `build` all pass before the first commit.
8. Optional, for a GitHub repository that lands by pull request: the branch and landing files that `references/workflow.md` describes.

## Red flags

- A hook, a context or a store under `src/components/**`.
- A page with a `fetch`, a `className` or more than one responsibility.
- An effect whose only result is to set state.
- `as` on data that came from the network.
- A test that replaces a child component or checks a class name.
- A token or an email in `localStorage`, a URL or a log line.
