# Next.js, beside the main reference

`references/nextjs-monorepo.md` is the reference of this stack. This file holds what it leaves to its neighbours: the server app's logger, errors and files, an application at the root of its repository, and server actions. When a shared file speaks of "the Bun variant" for one of these, read the section here.

## Logger

Server code receives a `Logger` as a dependency (rule 4). Four files, copied once per server package:

| Asset | Goes to |
|:---|:---|
| `assets/logger-port.ts` | `src/use-cases/ports/logger.ts`, the type every use-case depends on |
| `assets/logger.ts` | `src/infra/logger.ts`, the Winston adapter that masks secrets and personal fields |
| `assets/logger.test.ts` | `src/infra/logger.test.ts` |
| `assets/logger-fake.ts` | `src/test-helpers/logger-fake.ts`, which records what it receives |

`src/composition/build-deps.ts` calls `createWinstonLogger(config.logLevel)`. A test passes `createLoggerFake()` and reads its `calls`. Add the domain's own personal fields to `REDACTED_KEY`.

The module `src/lib/utils/logger.ts` stays for client components and static code, where nothing can inject a dependency.

## Error handling

An adapter in `src/infra/**` catches, turns the thrown value into text with `formatError` and returns `err(...)`. Copy `assets/format-error.ts` and `assets/format-error.test.ts` to `src/domain/utilities/`, and `assets/result.ts` with `assets/result.test.ts` to `src/domain/`. `String(error)` loses the message of a thrown object.

`redirect()` and `notFound()` from `next/navigation` work by throwing. Call them outside any `try`, after the `Result` is known, or the `catch` swallows them.

## File IO

`bun next build` runs the build, but the code may later run on Node, so `node:fs` is allowed in a Next.js package, behind a port, in `src/infra/**`. The domain and the use-cases never import it (rule 20, lint). A static site reads its `data/` folder in `src/lib/**` at build time.

## `package.json`, `eslint.config.js`, the editor settings and the bootstrap checklist

All of them are printed in `references/nextjs-monorepo.md`, where the lint file is named `eslint.config.mjs`. What a shared file says about type-aware lint, SonarJS, coverage tiers, Stryker or a numbered step of the service checklist belongs to the service variant and is not wired here.

## Server actions

A function marked `'use server'` is a public POST endpoint, whatever page imports it. Treat it as a route handler:

1. Read the session inside the action. The page that shows the form proves nothing about the caller.
2. Its arguments are outside input, the hidden fields and bound values included: parse them to branded types.
3. Call one use-case with the caller's tenant, and return a plain object the form can show, an error kind and a message, never the raw error.
4. Test the use-case with fakes; the action stays a few lines.

The file sits beside its route, `app/orders/actions.ts`. The page shell passes the action to the organism as a callback prop.

## An application at the root

The main reference puts each application in `packages/<app>`. Use that for a new repository, even with one application. An existing repository with `next.config.*` at its root stays as it is:

- Merge the two manifests: the root `package.json` carries the application's scripts and dependencies, plus the `prepare` script, the `simple-git-hooks` block and the three commit tools of the root skeleton. There is no `workspaces` key.
- `bun run --filter '*' <script>` also runs the root package's script, so the hook and the CI file work unchanged.
- The gates read `app/` and `src/`. An `src/app/` folder escapes the styling seal and part of the deadline check: move it to `app/`, in its own commit.

## Containerization

A server app that ships as an image builds with `bun next build`, copies `bun.lock` before the sources, runs as a non-root user and exposes the port of `bun next start`. A static site ships its `out/` folder to any file host.
