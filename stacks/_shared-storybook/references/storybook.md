# Stories

Storybook shows each design-system component in each of its states, with hardcoded props and nothing else. If a component needs more than that to render, logic has leaked into it (rule 21). `scripts/check-stories.ts` opens every story in a real browser; each claim below marked with a tag was seen to fail on a violation.

## What holds what

| Claim | Held by |
|:---|:---|
| Every component file under `src/components` has a story that names it | `no-story` |
| Every story passes the accessibility check, colour contrast included | `a11y` |
| Nobody tunes or turns off that check in a story | lint, and `a11y` when no verdict comes |
| Every story renders, and its play function succeeds | `render`, `play` |
| No story asks for anything outside the built Storybook: no API, no remote font, no remote image | `network`, lint |
| Colours live in `src/components/tokens.css` | `raw-colour` |
| No mock, no hidden or skipped story, a typed `meta`, no hand-written title | lint |
| Every state of the component has its story | review |

Storybook reports a story whose play function threw as a success, so its own status is not enough: the script reads the exception as well.

## A story per state

Write the story before the state exists in the component; that is the failing check of a visual change. Behaviour still starts with a failing `bun test`.

List the states from the props type. Each of these that the type allows gets one story:

- each value of a variant (`tone`, `size`), once, not each combination;
- empty, one item, and many items;
- the error message, the loading state, the disabled state;
- the longest text a translation can bring, and a narrow container when the layout wraps.

A state that no prop can reach is a missing prop. Add the prop, never a story that patches the DOM.

Name the story after the state (`Empty`, `Refused`, `LongLabel`), not after the component. The title comes from the folder.

## Args

- Hardcoded and invented: `Ada Example`, `ada@example.test`, `o-1`. A Storybook is often published, so no real name, email or customer data (rule 27).
- Resolved strings, since a component receives text and never a translation key (rule 21).
- The smallest set that shows the state. Common args sit in `meta.args`; a story overrides what its state changes.
- Dates and random values are fixed, or two builds of one commit differ.

## Play functions

Use one only to reach a state that a person reaches by acting: keyboard focus, an open native `details`. Query by role and name, `await` each step. Whether a click emits the right event is behaviour, and `bun test` proves it with a hand-written recorder; `fn` and `spyOn` from `storybook/test` are mocks and the lint config rejects them (rule 13).

## Accessibility

The check finds what a machine can see: contrast, names, roles, labels. When it fails, fix the component or the token, never the story. By hand, on each new organism: reach everything with the keyboard, see where the focus is, and read it once with a screen reader.

## Tokens

`src/components/tokens.css` declares every colour as a custom property named after its use (`--ink`, `--surface`, `--danger`), and components use `var(--ink)`. The gate sees hex values and colour functions; a named colour such as `red` is left to review. `.storybook/preview.ts` imports the same file as the application, so both show the same thing.

## What does not belong here

- A page, a router, a store or a provider. The page is tested with `bun test`.
- A copy of the props documentation: the props type is the documentation.
- Vitest, the Storybook test add-on or its test runner. The browser check runs on Bun (rule 5).
- Screenshot comparison. Add it when a visual regression has reached a user, and record why.

## Setup

These steps come after the bootstrap checklist of the framework reference, and suit an existing repository too.

1. Merge `assets/storybook-package.json` into `package.json`, then run `bun install` and `bunx --bun playwright install --only-shell chromium`. Install the add-ons listed there and no other.
2. Copy `assets/storybook-main.ts` to `.storybook/main.ts` and `assets/storybook-preview.ts` to `.storybook/preview.ts`. Add `.storybook` to `include` in `tsconfig.json`, which skips dot folders by itself, and `storybook-static/` to `.gitignore`.
3. Move the colours of the components to `src/components/tokens.css`, and import that file in the application's entry file.
4. Copy `assets/check-stories.ts` to `scripts/`.
5. Copy `assets/storybook.eslint.js` to the root. In `eslint.config.js`, import it (`import stories from './storybook.eslint.js';`) and put `...stories` as the last entry.
6. Copy `assets/ci-storybook.yml` to `.github/workflows/storybook.yml`, and make its job required.
7. Run `bun run storybook:build && bun run storybook:check`. In an existing repository the first run lists the work: give the missing stories first, then the accessibility faults, one component per commit.
