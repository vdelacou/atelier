# PLAN: standalone stack skills (Vue, React, Spring, Storybook)

The previous plan (the council's flaws) is finished and 2.10.0 is published; its text is in git history.

## Goal

A developer receives one zip for their stack and needs nothing else. The common doctrine keeps one
source in this repository; a build script copies it into each zip.

Owner's choices, 2026-12-23: start with Vue, React, Spring, then Storybook in a Vue and a React
version. Every other role or stack is decided later.

## Facts probed on 2026-12-23

- Bun 1.4.5: `bunx --bun vite build` and `bunx --bun storybook build` pass for Vue and for React.
- `bun test` runs a composable (`.ts`). A `.vue` file needs a compile step: a preload of about 15 lines
  (`@vue/compiler-sfc`, happy-dom) mounted a page with a child component, clicked it and read the new
  value, and a wrong expectation failed. Step 2 ships it as an asset.
- `check-package-json.sh` rejects a script that starts with `vite`; `bunx vite` passes.
- lidl-cleanup (Vue) uses npm, Vite, Vitest, Vue Test Utils and the Onyx design system, with no Tailwind.
- smartmoov-api-v1 (Spring Boot 4.2.1, Java 25) already follows the Java layers of the standard. It is
  the source to compare the Spring reference with.
- ask-marcel-studio is React with Vite, inside Electron. No plain React web app was found to compare with.

## Decided

- D1, owner, 2026-12-23: Bun everywhere. No npm or Vitest exception, so rules 5 and 13 bind as written.
  Vite and Storybook run through `bunx --bun`. An existing npm repository migrates through adopt mode;
  changing lidl-cleanup itself is separate work and not part of this plan.

## Assumptions (change them if wrong)

- `atelier` stays as it is for Bun, Next.js and Quarkus. No extraction in this plan.
- Hard rule numbers stay the same in every skill, so a review cites one number everywhere.
- Styling stays sealed in the component library; Tailwind is one option, a library such as Onyx another.
- Stack sources live in `stacks/`, not `skills/`: `bunx skills add` reads the repository, where a stack
  skill is incomplete without its shared files. The zip is the only way to install one.
- `dist/` is gitignored; the zips are attached to the GitHub Release.

## Steps (commits <=10 files, <=300 lines; a red fixture per gate)

1. [x] Packaging. `scripts/build-skill-zips.py` reads `stacks/packages.json` and writes a versioned
   `dist/<skill>.zip`, judged after unpacking. Done: 12 selftest cases, CI runs them; a dry run on the
   real doctrine with a stub Vue skill builds. Step 2 adds the manifest and `--check` to CI.
2. [x] `atelier-vue`: SKILL.md, `references/vue.md`, configs, CI file. `smoke-test-vue.sh` installs from
   the built zip and plants one violation per claim, all in one ESLint run; a CI job runs it on Linux and
   Windows. The shared gates (staged lint, privacy, deadline, lifecycle) now read `.vue` files. Not
   wired in this variant: coverage tiers and mutation testing. Triggering is measured in step 6.
3. [x] `atelier-react`: the same for React with Vite, `references/atomic-design.md` included, tests through
   Testing Library. `smoke-test-react.sh` works as the Vue one does.
4. [x] `atelier-spring`: SKILL.md, `references/spring.md`, pom, settings, log redactor, `SpringRulesTest`
   (field injection, hand-made HTTP clients, SQL in `api`). `smoke-test-spring.sh` builds a service from
   the zip; H2 stands in there, the skill asks for Testcontainers. The shared `LayerRulesTest` now keeps
   Spring out of `usecases` too.
5. [x] `atelier-storybook-vue` and `atelier-storybook-react`: `stacks/storybook/` holds what they share
   (reference, `check-stories.ts`, lint rules, workflow), `extends` in the manifest adds the framework's
   own files. The check opens each built story in headless Chromium through Bun and reads the
   accessibility add-on's verdict; Storybook calls a story with a failing play function a success, so
   the script reads that exception too. `smoke-test-storybook.sh vue|react` proves both.
6. [x] Routing, measured 2026-12-24. Whole suite: 25/25 on the new sets, 16/16 on `suite-routing`.
   Each stack skill alone: 24/24. `atelier` alone in a Vue, React or Spring repo loaded 12 times in 12;
   with the new exclusion, 5 in 24. Its own sets still read 31/31 and 3/3.
7. [x] Companions, README, CHANGELOG and CLAUDE.md.

Left for the release: the tier-2 conformance pass that a description change asks for, the version
number, and the five zips attached to the GitHub release.
