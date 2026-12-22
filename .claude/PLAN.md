# PLAN: the council's 43 flaws and 23 nits

Source: the 2026-12-21 council report (`skills/atelier-workspace/council-2026-12-21/REPORT.md`,
gitignored, with the role patches beside it; the finding ids F1-F43 and
N1-N23 below are its ids). The five blockers and the ten known flaws landed in PR #32; D4 was
dropped in PR #33 (LESSONS.md, 2026-12-21).

Rechecked on main 2026-12-21: F7 is down to `?discard=` (the count forms and `pageToken` pass);
F6 is open (a multi-line `new URLSearchParams({` passes). Every other item is as reported and is
re-probed at the start of its step (Writing a gate: probe before doctrine).

## Decisions the owner makes first

Answered 2026-12-21: E1-E6 all as recommended (the first option of each).
- E1 (F23). The ruleset requires no status check, yet the docs call CI the required merge check.
  Reword CI as the alarm after a direct push, and ship an opt-in `required_status_checks` variant
  that check-host verifies (recommended); or require the check by default (breaks step 1's
  commit-to-main).
- E2 (F20). Rule 21 says lint-enforced but bans no `fetch`, `process.env` or i18n call. Add the
  lint selectors with red atoms (recommended); or relabel those parts review-only.
- E3 (F43, F42). Bot PRs land with no human review, and a late check strands a PR. Exclude bot
  authors from land (recommended, Dependabot still gets CI); re-fire land on `check_suite` too.
- E4 (F16). The Java redaction filter is prescribed but not shipped. Ship
  `RedactingLogFilter.java` with a smoke assertion (recommended); or drop the prescription.
- E5 (F27, N1). Lockfiles break gate 1's 300 lines. Count a lockfile as one file and 0 lines, and
  a deletion as a file (recommended); or name the bypass slices in greenfield step 9.
- E6 (N7). Gradle: say Maven only, everywhere (recommended); or document a Gradle path.

## Steps (one PR each; commits <=10 files, <=300 lines; a red fixture per gate change)

1. [x] Shared tripwires: F1 io-deadlines window, F2 data-lifecycle idioms and `.tsx`, F6
   multi-line URLSearchParams, F7 `discard`, F8 `src/lib` for Next, N23 unknown mode exits 2 in
   all seven gates. Done: each case red in its gate's selftest and the matching smoke test, green
   twin beside it; smoke-test.sh and smoke-test-next.sh pass.
2. [x] Hook honesty: F3 CI drops the Merge/Revert/fixup exemptions, F4 staged manifests read
   with `git show :path`, F5 isolation test anchored to the route's directory or package, N2
   a `sh` fence under Verify fails. Done: a red fixture each, through the hook.
3. [x] Java gates: F10 ArchUnit transitive and infra-to-use-cases rules, F11 java.io constructor
   bans, F12 PMD method references, F13 `@TestMethodOrder` tripwire, F14 Mockito exclusion
   allowed, N5 red proofs grep the tag, N6 SNAPSHOT under `<extensions>`. Done: smoke-test-java
   green in CI (no mvn here), each red case greps its tag.
4. [x] Java bootstrap: F9 one `app.package` property, F15 quarkus-maven-plugin plus a
   `quarkus-run.jar` assertion, N4 README in the checklist, E4. Done: the Java checklist followed
   end to end in a scratch dir by CI's smoke test.
5. [x] Next: F17 bundle budget on `.next/static/chunks`, F18 check-docs accepts `--filter`, F19
   variant-aware hooksPath, F21 client logger redaction, E2, N8 workspace layout in the smoke
   test, N9. Done: smoke-test-next green with the server sub-variant.
6. [x] Landing: F38 concurrency group (check-workflow-assets requires it), F39 PR lookup fails
   closed, F40 legacy statuses, F41 fork guard required and head repo checked, E3, N18 bypass
   actors. Done: land-on-green selftest red cases for F39 and F41.
7. [x] Bun bootstrap: F32 Result helpers and Winston adapter ship with tests, F33 sweep uses
   `--force`, F34 `bun add winston`, F35 prettier-clean snippets and index.ts removed, F37
   `--chmod=+x`, F29 drop bun init's CLAUDE.md, F36 red proof via `--selftest`, N20, E5. Done:
   smoke-test.sh follows the checklist's real result.ts, not a cut-down copy.
8. [x] Doctrine text: F22 ai.md runner fails closed, F23 per E1, F24 GOOD examples as injected
   Result adapters, F25 `redirect: 'manual'`, F26 "any hard rule", N10, N11, N12. Done:
   citations reanchored, owner reads and locks; tier 1 conformance after.
9. [x] Companions: F28 adopt holds ci.yml's gates too, F30 review-me map, F31 gate-file list,
   N13, N14, N15 em dashes (then trigger eval), N16, N17, N21, N22, E6. Done: cascade swept,
   frontmatter valid, trigger eval for greenfield.

Order: 1, 2 first (no decision needed, widest reach); 3-7 as decisions land; 8, 9 last since they
cite the gates the earlier steps change.

## State on 2026-12-21 (resume here)

- Plan committed; E1-E6 answered. Step 1 done on branch `fix/council-flaws-1` (three commits;
  smoke-test.sh 204 checks, smoke-test-next.sh 69, both green); landed as PR #38.
- Step 6 done on branch `fix/council-landing` (F38, F39, F40, F41, E3 bot skip, N18); landed as
  PR #39. F42 (re-fire land on a late check) left open there, then observed on PR #44
  (below);
  a stranded pull request lands on its next push. Found on the way: this repository's own host has
  no ruleset, so `main` takes a force push; `check-host.py --apply --yes` is the owner's call.
  N23 covered six gates, not seven: the wrapper check-disciplines.sh passes its argument through.
- Step 2 done on branch `fix/council-hooks` (F3, F4, F5, N2): smoke-test.sh 215 checks,
  smoke-test-next.sh 69, both green; the Java smoke needs mvn, absent here, so CI runs it. Found on
  the way: the index manifest list died under pipefail when grep matched nothing (silent exit 1);
  awk filters it now. The step-1 helper `expect_tagged_red` shadowed an older one: renamed
  `expect_red_on`.
  Landed as PR #40.
- Outside the numbered steps, at the owner's request: rule 26 narrowed to clients and private people,
  its gate deleted, canon 13.5 revised, on branch `fix/simplify-rule-26`. The `IDENTITY_DENYLIST`
  secret is no longer needed. Landed as PR #41. It settles N16 and N22 in step 9.
- Step 5 done on branch `fix/council-next` (F17, F18, F19, F21, E2, N8, N9): smoke-test-next.sh 84
  checks, a second fixture following the documented packages/ layout with a static and a server
  package. For step 7: the Bun reference's redaction uses `.replace(/../g)`, which its own lint
  rejects (unicorn/prefer-string-replace-all); the Next copy uses replaceAll.
  Landed as PR #42.
- Step 7 done on branch `fix/council-bun` (F29, F32-F37, N1, N20, E5): the Result helpers and the
  Winston adapter ship with tests as assets, and the Bun smoke copies them as the checklist does.
- Step 8 done on branch `fix/council-doctrine` (F22-F26, N10-N12, E1): the opt-in ruleset is
  `host-ruleset-checks.json`. Tier 1 conformance runs once, after step 9, over steps 5-9 together.
- Step 9 done on branch `fix/council-companions` (F28, F30, F31, N13-N15, N17, N21, E6). N16 and N22 fell
  away with rule 26's gate. The review skill's step 3 still carried rule 26's old ban: fixed here.
- Step 3 done on branch `fix/council-java-gates` (F10-F14, N5, N6). The Java smoke runs here after all:
  a Maven sits in `~/.m2/wrapper/dists`, put on PATH for the run.
- Step 6 repaired on branch `fix/land-sweep`: step 6's lock let a third land run cancel the waiting one, and
  green PR #44 sat open until its run was rerun by hand. The lock moved to the job with
  `queue: max`, and a pull request into another branch no longer lands itself.
- N3, which no step covered, closed on branch `fix/council-last-nits`: the isolation guard still reads
  `server.ts`, since the archetype's route table lives there; the doc and the selftest now say so.
- N19 closed on the same branch: the canary asks OSV.dev about the Java pins, the owner's choice of
  2026-12-22. The npm advisory endpoint answers log4j-core 2.14.1 with an empty 200, so it cannot.
- Renovate leaves `scripts/distill-eval/fixture/**` alone (a disabled packageRule; the owner closed PR #35).
  Not `ignorePaths`: it is not mergeable, so it would replace the preset's own list.
- The owner's other answers of 2026-12-22: once the open pull requests have merged, apply the ruleset to
  this repository (`check-host.py --apply --yes`). Then prepare release 2.10.0, the full tier 2
  conformance pass first, and ask before publishing.
- Tier 1 conformance over steps 3-9 (2026-12-22, 19 of 21 tasks, one sample): 55/56 as graded, 56/56 after
  h4's false negative; the 2.9.0 pass reads 55/56 on the same tasks. No cap hit; h6 took 115 of 120 turns.
- Step 4 done on branch `fix/council-java-bootstrap` (F9, F15, N4, E4).
- Every step landed, #47 last. The ruleset is on this repository's `main` since 2026-12-22. Tier 2 for
  2.10.0: 61/61 against 39/61. Left: the owner's yes, then tag v2.10.0 and publish the release.
- Standing approval from the owner, 2026-12-22: commit, push and open the pull request for the rule 26
  change and for each remaining step (3, 4, 5, 7, 8, 9) without asking each time, one pull request per
  step, landing on green CI. Stop and ask when a step needs an owner's decision or goes beyond this
  plan. Order: 5, 7, 8, 9, then 3 and 4 (Java, tested through CI unless mvn is installed). Tell the
  owner when the whole plan is done.
