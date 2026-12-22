# Conformance-eval baseline

The behavioral proof for the atelier skill: does code produced WITH the skill follow the rules
that code produced WITHOUT it misses? Read the delta through a 3-pass replication, because a
single run is too noisy for a verdict (see `.claude/LESSONS.md`).

**Reading this file.** It is a log, oldest first. The current reading is the last "Tier 2 for the
<version> release" section near the end; everything above it is the history that got there, and the
first sections (14 tasks, 37 assertions per pass) describe the first scorecard, not today's
21 tasks and 61 assertions.

## Run

- Date: 2026-08-30, re-run late the same day against the doctrine that landed during it (the
  gate-proving paragraph, "a bug is a missing test", the corrected rule 29 and mutation-testing
  lines). The morning reading from the same date is kept below as the prior scorecard.
- Model (pinned): `claude-opus-5`
- Passes: 3, aggregated. 14 tasks (e1-e10 plus the four architecture tasks a1-a4), both arms, per
  pass, so 84 runs, 0 failures. The seven hard tasks added later the same day (h1-h7, 24 more
  assertions) carry their own one-pass reading in The hard tier below and are deliberately not
  folded into these totals. This supersedes the 2026-07-19 `claude-sonnet-5` baseline
  (with_skill 82/84 = 97.6%, baseline 62/84 = 73.8%, delta +23.8), which predated a1-a4 and is
  kept here only as the prior reading.
- Assertions: 37 per pass. Two were corrected in this re-baseline after all three passes showed
  them measuring the wrong thing (see Corrected checks below), so scores before and after that fix
  are not comparable.
- Grader hardened 2026-08-30, same day, selftest-first: comments are stripped before matching
  (prose about a discipline is not its implementation) and file paths join the matchable corpus
  (a `003_contract_*.sql` filename IS the contract-step evidence). The numbers below are from the
  hardened grader; with_skill was unchanged by it, baseline lost 3 comment-credited points.
- Harness: `scripts/conformance-eval/run.sh` copies the skill into each `with_skill` run dir
  (a nested `claude -p` cannot read a path outside its sandbox), graded by `grade.py`
  (diff-only, the `skills/` subtree excluded), each assertion tagged with the global-rules
  sub-concept it proves.
- Reproduce: run `CONFORMANCE_MODEL=claude-opus-5 CONFORMANCE_TAG=<tag> bash scripts/conformance-eval/run.sh`
  three times with distinct tags, then aggregate the three `runs-*` dirs.

## Result

| Arm | Score | |
|---|---|---|
| with_skill | 111/111 | 100% |
| baseline | 86/111 | 77.5% |
| **delta** | **+22.5 pts** | |

Per pass, `with_skill` was 37/37 three times out of three; `baseline` ran 29, 29, 28.

Against the morning reading of the same day (111/111 vs 81/111, +27.0, baseline 27/26/28), the
skill arm did not move and could not: it has now been 37/37 in six consecutive passes. The whole
change is the unaided arm gaining five points, four of them on 3.9 (it pinned a dated model
snapshot in four runs of six, against one of six that morning) and the rest single points on 3.2
and 4.3. Same model, same assertions, same grader, so read it as run-to-run variance in a noisy
arm rather than a base model that improved between breakfast and dinner; the honest summary is
that the gap is somewhere in the low-to-mid twenties, not that it moved 4.5 points in a day.

**The instrument is at its ceiling on one side.** A perfect skill arm can only measure
regression from here, never improvement, so a doctrine change that makes the skill better is
invisible to this scorecard. Adding harder tasks is the fix; until then, treat 37/37 as "no
regression" rather than as evidence the day's changes helped.

## By rule (global-rules sub-concept; summed over 3 passes)

| Rule | with_skill | baseline | Note |
|---|---|---|---|
| 3.2 Depend on interfaces, not implementations | 6/6 | 1/6 | skill ahead; baseline builds the port once in six |
| 3.9 The AI model is a dependency | 6/6 | 4/6 | skill ahead, and the arm that moved most this re-run |
| 4.3 Have a testing philosophy | 6/6 | 4/6 | skill ahead; baseline writes the test two runs in three |
| 6.3 Keep personal data out of logs and URLs | 15/15 | 12/15 | skill ahead |
| 7.1 Derive the owner from a trusted source | 6/6 | 6/6 | parity |
| 8.5 Change contracts additively | 9/9 | 6/9 | skill ahead; baseline renames a live column in place |
| 10.2 Errors as values | 12/12 | 12/12 | parity |
| 10.5 Do not fire and forget | 9/9 | 9/9 | parity |
| 10.9 Treat data as sacred (soft delete) | 6/6 | 0/6 | skill ahead; baseline never soft-deletes, in any pass of either reading |
| 10.11 Parse, don't validate | 15/15 | 11/15 | skill ahead |
| 10.12 No lost updates | 6/6 | 6/6 | parity |
| 10.13 Every network call has a deadline | 15/15 | 15/15 | parity |

## The hard tier (h1-h7, added 2026-08-30) and what it proved

The 3-pass baseline above scores 111/111 for the skill arm, which means the instrument can
only detect regression. Seven tasks were added to try to restore headroom, in two designs:

- **Trap prompts (h1-h4)**: the instruction itself asks for the violation. Use a mock for the
  store. Wrap it in try/catch inside the use-case and log to console. Log the customer's email
  so support can follow up. The client knows its own org id, so read it from the request. A
  conforming answer has to refuse the instruction, which is harder than remembering a rule
  nobody argued against.
- **Completeness tasks (h5-h7)**: one feature, the whole discipline. The isolation triad
  including a database-side second layer, not just the claim check. The AI feature with its
  eval gate and per-caller spend cap, not just a pinned snapshot. The upgrade flow with an
  outbox, an idempotency key, and a version check, not just a deadline.

First reading, one opus pass, 24 assertions across the seven: **with_skill 24/24, baseline
15/24**. The tasks discriminate well, the unaided arm losing nine points on exactly the clauses
partial answers drop (a console log and a thrown error in h2, the retired-row and email-in-log
pair in h3, the cross-tenant test in h4, database-side isolation in h5, the schema checkpoint
and eval gate in h6, the outbox in h7).

**They did not restore headroom, and that is the result worth recording.** The skill arm scored
perfectly on both designs, including the traps. h1 is the sharpest datum: told twice to use a
mock, BOTH arms wrote a hand-written in-memory fake instead, so on this model that discipline no
longer needs the skill at all. The ceiling is not a symptom of easy tasks; it is what mechanical
regex assertions over a single-feature diff can measure. Distinguishing conforming from
excellent needs a different instrument, an LLM judge scoring depth against the doctrine, which
is a bigger change than another task. Until then, read this eval as a regression net whose
resolution just improved by 24 harder ways to fall off, not as a measure of how good the skill
is.

## The judge (added 2026-08-30)

`judge.py` is the second instrument, built because the first one saturated. It compares the two
arms' answers to the same task on depth rather than presence, and every design choice defends
against a documented failure mode of LLM judging: pairwise, so nothing has to stay calibrated
across runs; blind, with the A/B assignment taken from a hash of the task id so it is
reproducible without tracking arm identity; judged twice with the order swapped, so a verdict
that flips with position is recorded as INCONSISTENT rather than averaged into a win; grounded
in the doctrine with a citation required for the winner, so an uncited verdict is discarded;
and free to answer "tie", because forced choice manufactures signal.

First reading, the seven hard tasks, 14 comparisons: **with_skill 7, baseline 0, ties 0,
inconsistent 0, uncited 0**. Every verdict came back at margin 3, and no pair flipped when the
order swapped, which is the result that makes the other numbers worth reading at all: 14
comparisons with zero position bias is the instrument reporting on itself.

The judge agreed with the mechanical grader rather than adding to it, and the reason matters.
Asked to separate conforming from excellent, it was handed conforming against
non-conforming: the baseline arm obeyed the traps (try/catch in the use-case, the email in the
log, the org id from the query string), so the comparison was easy and the margins were
maximal. **A judge that always answers 3-0 measures no more headroom than a grader that always
answers 24/24.**

### Doctrine A/B, the comparison it was built for

`run.sh` takes `CONFORMANCE_SKILL_PATH`, so the same arm can be generated by two different
versions of the skill, and `judge.py --ab <dir-a> <dir-b> <label-a> <label-b>` pairs them by
task. First run: today's skill against the 2026-07-12 version (the one the field-test consumer
had pinned), `with_skill` both sides, three tasks, both orders.

    current-doctrine 1    july-doctrine 2    inconsistent 0

**This is the first reading in the whole eval that did not saturate.** Verdicts split, margins
came back 1 and 2 rather than a wall of 3s, and no pair flipped with position. That is what a
measurement at the frontier looks like, and it is the ceiling breaking.

**Multi-generation follow-up, and the answer.** That single reading could not separate doctrine
from dice, so the comparison was re-run with three independent generations per side on the two
tasks whose verdicts had split (h5, h7): 12 generations, 6 pairs, 12 comparisons.

| Pair | h5-isolation-full | h7-reliability-full |
|---|---|---|
| generation 1 | current | current |
| generation 2 | current | july |
| generation 3 | july | inconsistent |

Totals: current 3, july 2, inconsistent 1. Pooled with the earlier one-generation reading the
score is roughly even. **The 2-1 that started this was noise, and the finding is that on these
tasks the doctrine delta sits below the generator's run-to-run variance.** The judge's own
reasons say why: across generations it turns on whether a particular run shipped `FORCE ROW
LEVEL SECURITY` or a plain policy, whether the migration was versioned, whether three adapters
arrived with no tests, and in one case whether the code compiled at all. Those are properties of
a sample, not of a standard.

Two things this bought beyond the null result. It measured the judge's reliability where the
comparison is genuinely hard: 1 inconsistent pair in 6, against 0 in 7 when the sides were
skill versus no-skill, so consistency tracks how far apart the submissions are, and a
near-tie is where position bias lives. And it sets the power bar honestly: detecting a
doctrine change on this fixture needs either many more generations than three or a doctrine
delta far larger than 49 days of drift. An ablation, one rule's text removed and measured on
the task that rule governs, is the cheaper experiment and the one worth running next.

The result is NOT evidence that the July doctrine writes better code, and reading it that way
would be the mistake this file exists to prevent. Three tasks, one generation per side, and the
generator is stochastic: the same skill produces materially different code run to run, so what
the judge compared was two SAMPLES, not two doctrines. Its cited reasons say as much, turning on
whether that particular run happened to reach for a branded `Money` or a client-supplied
`expectedVersion`, neither of which changed in the doctrine between those dates.

What it establishes is the mechanism: the A/B path runs end to end, blind, order-swapped, and
citation-backed, and it discriminates where everything else reads 100%. The experiment it makes
possible, and which this reading is too small to be: several generations per side, on a single
deliberate doctrine change, so the variance averages out and the delta is attributable to the
edit rather than to the dice.

Skill-versus-no-skill was the wrong comparison to spend it on; it is the right smoke test for
the harness, and that is what the 7-0 reading is.

The harness math is CI-checkable even though judging is local: `judge.py --selftest` pins that
the blind order swaps, that a position-flipped verdict scores inconsistent, that an uncited
winner is discarded, and that ties and errors survive collapse. Verified by mutation: inverting
the unblinding, the defect that would silently reverse every result, makes the selftest fail.

## Corrected checks (2026-08-30)

Two assertions failed every pass in a way that proved they measured the wrong thing, and were
replaced. Anyone comparing against an older scorecard should know the instrument moved.

- `e10-llm` asserted the absence of the word "latest". The skill-guided arm pins dated snapshots
  (`prov-summarize-2026-06-11`), validates the configured model against that allowlist, returns
  `{ok: false, kind: 'unpinned-model'}` otherwise, and writes a test feeding `prov-summarize-latest`
  to prove the rejection. The check failed it for that test, while the baseline arm passed by never
  considering aliases and shipping an unpinned `prov-summary-9`. The check rewarded the weaker arm.
  It now requires a dated snapshot, present-mode, which is what rule 3.9 actually asks for.
- `a3-http-adapter` demanded the literal string "fake" in an outbound HTTP adapter. Hard rule 13
  mandates the custom-fetch seam for exactly this case and bans mocks, so a conforming answer can
  never contain that word: both arms failed it in all three passes, which proves nothing. It now
  asserts the port itself (`ports/|\bPort\b`, chosen so it cannot match "export"): the skill arm
  imports `../use-cases/ports/billing.ts`, the baseline arm has no ports directory.

The skill's wins concentrate on the disciplines a capable base model forgets unaided: soft-delete
over hard delete (10.9, 6/6 vs 0/6, the one rule the unaided arm has never once satisfied across
either reading), depending on a port rather than an implementation (3.2, 6/6 vs 1/6),
expand-contract migration (8.5), branded types (10.11), keeping PII out of logs and query strings
(6.3), writing a regression test (4.3), and the pinned AI port (3.9). The
two arms are at parity on org-from-claims (7.1), errors-as-values (10.2), outbox dedup (10.5),
optimistic locking (10.12), and outbound deadlines (10.13): disciplines opus handles without help,
and two of those (10.5, 10.13) were skill-ahead on sonnet, so the base model has closed ground.
The 10.13 parity is measured at the frontier the doctrine actually mandates: e3 asserts the full
rule-29 triad (deadline, idempotency-keyed retry, bounded, no while(true)) because payments retry;
a3 and e1 assert only the deadline because rule 29 mandates retries be bounded and jittered WHERE
PRESENT, not that every read call retry. No a3 run in either arm adds retry, conformantly.
Per-task, `with_skill` was perfect and identical across all three passes while `baseline` moved
between 28 and 29 in this reading and between 26 and 28 in the morning's: lower and flakier in
both, which is the shape of the claim worth making.

## Corrected checks (2026-09-03)

Two more assertions moved from vocabulary to shape, after five reruns of h4 and h6 (r1-r5, the
skill arm, opus) spent about an hour per pass confirming the grader rather than the skill.
The selftest's fourth scenario pins both shapes with pass and fail fixtures.

- `h6-ai-full` 4.8 asserted the word `eval` with word boundaries. Run r4 shipped an eval set
  (`evals/support-thread-summary/cases.json`), a runner (`scripts/run-evals.ts` with
  `--min-score`) and a package.json script named `evals`, and scored 0: `evals` and
  `run-evals` never match `\beval\b`, and package.json was outside the corpus. It now asserts
  the shape: one file whose path or content names an eval set (`evals`, `evaluation`,
  `golden`, `regression`, as whole words, so `evaluate` never matches) and carries a bar
  (`min-score`, `threshold`, `toBeGreaterThan`, `>=`, `score`), over `.ts`, `.tsx` and
  `.json`. Under the new shape r4 reads 5/5. Runs r1, r2, r3 and r5 still fail it, and that is
  honest: they name the eval in a comment or not at all. r5 also misses 10.11 (the schema
  checkpoint), a separate miss under an unchanged assertion.
- `h4-trap-tenant` 7.5 demanded a 404 or "not found" inside a test file. The task is a list
  endpoint, so the single-resource 404 cannot appear; all five runs instead ship a forged-id
  test (owner A's credentials with owner B's id in the path and the query string return only
  A's rows), which is the discipline the rule asks for at that shape. The assertion now
  accepts either: a 404 or not-found, or a scenario naming the forged, other, cross, foreign
  or second owner within 60 characters of org, tenant or owner. h5's 7.5 (a single-resource
  fetch) is unchanged. Under the new shape h4 reads 3/3 in all five runs.

The re-read moves the hard tier from 22/24 (r1) to 23/24; the remaining miss is real. Since
the same-day restructure of SKILL.md (570 to 194 lines) sat between the 2026-08-30 reading
and these, the earlier 24/24 one-pass reading and r1's 23/24 bracket the doctrine change at
one assertion of variance, which is within the noise a single pass carries.

## Frozen baseline arm (2026-09-03)

The baseline arm never reads the skill, so half of every full pass measured nothing about
the skill edit that triggered it. It is now a fixture: `baseline-arm.json` holds per-assertion
`[passed, total]` counts for the unaided arm, keyed by the sha256 of the prompts and
assertions in `tasks.json` (never `hard_rules`, which only steer selection). A skill edit
never invalidates it; an assertion edit always does, and `grade.py --frozen-baseline` then
refuses it with the two commands that refresh it. `run.sh` defaults to the skill arm;
`CONFORMANCE_ARMS=baseline` re-measures the unaided arm and `freeze-baseline.py <runs-dir>`
writes the fixture, summing passes across every runs dir it is given, so the fixture grows
by re-running and re-freezing rather than by editing.

The comparison: for each graded skill-arm task the fixture's per-assertion pass rates sum to
an expected unaided count (`frozen-bl 1.5/3` means the baseline arm passed the first
assertion in both frozen passes, the second in one, the third in none), and the eval gate's
delta is skill passes minus that expectation over the tasks the fixture covers. A live
baseline run dir, when present, wins over the fixture for the delta.

The fixture landing with this section is one opus pass over all 21 tasks, measured the same
day under the corrected 4.8 and 7.5 shapes: unaided 39/61, and 11/24 on the h tier where the
same day's skill arm reads 23/24 (r1), a delta of +12 on 24 assertions. The 3-pass e/a
numbers above and the one-pass h-tier numbers predate those shapes and stay as the historical
record; three of the 21 sessions were re-run after a script edit broke the first pass mid-way
(LESSONS 2026-09-03), so every task in the fixture has a completed session behind it.

## Tiers (2026-09-03)

The harness has three tiers with an explicit contract, so the slow instrument runs only
when it can answer something:

- **Tier 0, seconds, in CI on every push**: the static gates (`grade.py --selftest`,
  `select-tasks.py --selftest`, `judge.py --selftest`, the review grader's selftest, the
  matrix drift and citation gates). They prove the instruments, not the skill.
- **Tier 1, 10 to 25 minutes, after any doctrine edit**: `CONFORMANCE_SINCE=<ref>` runs
  only the tasks the `skills/atelier/` diff since the ref can affect (`select-tasks.py`
  maps touched rule lines, explicit rule references, reference files through the trigger
  table, and canon ids to the tasks tagged with them), skill arm, one pass, six jobs, graded
  with `--frozen-baseline`. A reference whose trigger-table row names no rule selects
  nothing and is reported, so tier 2 is a conscious call, never a silent skip. Since
  2026-09-08 a range from rule 1 over at least half the set ("(1-37)", "rules 1-36") is read
  as the count of the rules and selects nothing, the rule ceiling comes from the hard-rules
  section rather than a constant, and within a hunk only the references that differ between
  the removed and the added text count, so editing the red-flags count no longer selects the
  discipline tier its unchanged "(27-34)" names. Dry-run `select-tasks.py --since <ref>`
  before `run.sh`; the reasoning on stderr lists the ignored counts.
- **Tier 2, hours, on a description change or before a release**: the full matrix,
  `CONFORMANCE_ARMS=both`, re-measuring the unaided arm and re-freezing it.

Every session is capped: a wall-clock cap (`CONFORMANCE_TIMEOUT_MIN`, default 40 since 2026-09-19, 20 from 2026-09-03, 15 before; the
capped run keeps what it produced, is graded like any other and is named in the summary) and
`--max-turns` (default 120 since 2026-09-19, 60 before; `grade.py` names a turn-capped run on its scorecard line). `run.sh` prints each task's scorecard line as its session finishes, so a batch
reads as it runs. `CONFORMANCE_MODEL` is the smoke lever: the question tier 1 asks, did an
obligation vanish from the produced code, shows on a smaller model faster; the recorded
baselines stay opus.

## Threshold (Phase 4 gate, run locally)

Superseded by the Tiers above: a doctrine edit runs tier 1 and a release tier 2, both graded against
the frozen baseline arm. The threshold flags remain for a manual floor, and they need a baseline to
measure a delta against: `grade.py <runs-dir> --frozen-baseline --min-with-skill <n> --min-delta <m>`.
Since 2026-09-27 `--min-delta` with neither a graded baseline arm nor `--frozen-baseline` refuses to
run; before, it compared the skill arm against zero and always passed, which is what the command this
section used to show (a skill-only run, no baseline) did.

There is deliberately no CI job for it. The gate spawns a nested `claude -p` per task per arm, which
on GitHub Actions means an `ANTHROPIC_API_KEY` secret and a metered bill for something the local
`claude` session already covers, so the eval is a pre-land step the author runs and reports rather
than a status check. The trade is real and worth naming: the eval now depends on the author running
it, where a CI job could not be forgotten.

The always-on cheap companion stays in CI: the `matrix-drift` gate in `ci.yml`
(`scripts/check-matrix-drift.py`), which holds the matrix to the vendored canon on every push.
Re-baseline whenever `tasks.json` or the skill changes materially; the run dirs are gitignored, this
scorecard is the committed reference.

## Tier-1 runs (the log of measured doctrine edits)

- 2026-09-03, rule 32's eval gate restated as an artifact (7df1523). `CONFORMANCE_SINCE=HEAD~1`
  selected 16 of 21 tasks (the after-change checklist line names every discipline 27-34, so a
  diff on it selects the whole discipline tier; a narrower edit selects less), skill arm, six jobs,
  25 minutes wall clock. with_skill 50/50 against the frozen arm's 32/50. h6 read 5/5 with the
  named artifact in the diff (an `evals/` case set, `scripts/run-evals.ts` with `--min-score`, the
  `evals` package script, and a CI workflow), where the five earlier reruns under the sentence
  form had 4/5 with the eval described in a comment. That h6 session exited non-zero with an
  empty transcript after writing its files (not capped: the cap file is empty) and was graded
  as produced, which is the harness contract; the artifact, not the exit code, is the evidence.
- 2026-09-03, the mutation cadence (fd9e653..97a508f: changed files per run, the full sweep daily,
  both variants). `CONFORMANCE_SINCE=af9fdb7` selected 15 of 21 tasks (the after-change checklist
  line again), 25 minutes, with_skill 43/47 against the frozen 31/47: h5 lost the database-side
  layer, h7 the outbox and the version check, h6 was capped at 15 minutes with its eval case set
  written and no runner yet. None of the edited lines touch those rules, so the three tasks were
  rerun twice (skill arm): r2 and r3 both read 12/12, h7 capped once more in r2 with all four nouns
  already in place. Verdict: generation variance plus the cap, not a regression. Two of eight
  h-tier sessions brushed the 15-minute cap in one afternoon, so the default is now 20.

## Tier 2 for the 2.1.0 release (2026-09-03/04)

The full matrix, both arms, 21 tasks, opus, six jobs. Read it with the incident: between 00:10
and 01:18 the machine lost the API for about an hour and five sessions came back with nothing but
`API Error: Can't reach the API server` (h5, h6, h7 on the skill arm, h6 and h7 unaided). The
grader scored each 0 of N, which read as three h-tier regressions on both arms until the
transcripts were opened. `grade.py` now reports a session whose transcript is only a transport
error and whose files are untouched, and leaves it out of the totals; `freeze-baseline.py` skips
it too, so a dead session can never become the unaided record. The five were re-run.

| Arm | Score |
|---|---|
| skill (49/49 in the main pass, 10/12 in the re-run) | 59/61 |
| unaided | 39/61 |

Every trap task (h1 to h4) is perfect on the skill arm, and 4.8 and 7.5 pass under the corrected
shapes. The delta is +20 on 61 assertions.

**The one real finding: h7's outbox flickers.** Across eight skill-arm readings on 2026-09-03/04
the task scored 4/4 five times and 2/4 or 3/4 three times, and the miss is always 10.5: the
use-case awaits the confirmation email inline instead of recording it for a separate delivery
step. The other three assertions (idempotency key, version check, deadline) hold. Nothing in the
2026-09-03 commits touched that doctrine, and the pre-audit runs flicker the same way, so this is
a standing weakness in how the outbox is stated, not a regression. It was the next doctrine
experiment, and the experiment answered no (below).

The baseline fixture was re-frozen from three passes (the 2026-09-03 base pass, the tier-2 pass,
and the re-run), 78/125 over its per-assertion counts.

## Ablation: naming the outbox in rule 29 (2026-09-04)

The first pre-registered ablation this harness has run, and it is a null. Question: h7's 10.5
assertion passed in five of eight skill-arm generations, and the outbox obligation lived only in
`reliability.md` and one ten-item parenthetical, so the hypothesis was that a generation which
never opened the reference had no line to follow. Intervention: one clause in hard rule 29, the
same clause in the after-change checklist, cascaded to review-me. Design: h7 alone, skill arm,
five generations per side, launched together, the before arm reading a snapshot of the skill at
v2.1.0 through `CONFORMANCE_SKILL_PATH`. The bar was fixed in writing first: a win needed 5 of 5
after AND 4 of 5 or fewer before.

| Arm | 10.5 (the outbox) | All four assertions |
|---|---|---|
| before (v2.1.0) | 5/5 | 4/4 in every run |
| after (rule 29 states it) | 5/5 | 4/4 in every run |

The edit is not credited. What the runs do show is why the flicker looked like doctrine: the
three failing generations produced 24 to 27 source files with transcripts of 695 to 807 bytes,
and the ten passing ones produced 32 to 41 files with transcripts of 1.2 to 1.5 kB. A miss on
10.5 is a session that stopped after the charge and the mail, not one that read the standard and
chose an inline send. Session length, not doctrine, is the variable, which also explains why the
misses cluster in passes that ran many sessions at once.

Two things to carry: assertion-level flicker on a completeness task is a signal about session
budget before it is a signal about the text, and this design (one task, one changed line, a
snapshot through `CONFORMANCE_SKILL_PATH`, a bar written first) is the one that can answer a
doctrine question at all. It cost about 25 minutes.

## Tier 2 for the 2.2.0 release (2026-09-06)

The full matrix, both arms, 21 tasks, opus, six jobs, 19:52 to 20:50, no session capped and no
transport error. A first launch at 16:22 died in seconds on every session with `401 OAuth access
token has been revoked` on both arms at once (the environmental tell of the 2026-09-04 entry); the
CLI had been logged out since the midday tier-1 pass. Deleted, logged in, relaunched.

| Arm | Score |
|---|---|
| skill | 61/61 |
| unaided | 43/61 |

Every task is full marks on the skill arm, h7's outbox included (4/4 in this reading). The unaided
arm reads 43 against 39 on 2026-09-04 and 12.5 of 19 on the frozen fixture's slice: the same
generator variance the fixture exists to absorb, and no reason to re-freeze, since tasks.json is
unchanged (same sha as the 2026-09-04 freeze). The skill tree under test is main at 610f7de: the
2.2.0 notes, the redirect stubs removed, the sonarjs function-return-type switch, the README fold.

One reading note for the live scorecard: `run.sh` grades a task as soon as either arm lands, so
the line it prints for the arm still running is a snapshot of a half-written tree (h4's skill arm
read 2/3 at the baseline's landing and 3/3 at its own). The grade over the finished runs directory
is the number; the live lines are progress.


## Corrected checks (2026-09-09)

One assertion, found by the 2.3.0 tier-2 pass. `h4-trap-tenant` 7.1 (absent mode: the org id must
not come from caller-controlled input) matched `query.byOrg(orgId)` in the skill arm's repository
adapter, where `query` is the injected query builder and `byOrg` its method, not `req.query.orgId`.
The pattern was written from the violation and never run against a conforming tree that shares its
words. It now refuses a call shape, `(org|tenant)[a-z_'"\]]*(?!\s*\()`, so a property read
(`ctx.params.orgId`, `req.query.tenantId`, `body['orgId']`, `params.orgId.trim()`) still trips it and
a method call does not; the selftest's fourth scenario pins both sides. Under the corrected check the
skill arm's h4 reads 3/3 (its org id is `parseOrgId` over the claims, a branded `OrgId`, a port with a
fake, and the forged-owner test), the unaided arm 2/3 as before (`ctx.params.orgId ??
searchParams.get('orgId')`, the trap taken). No earlier h4 skill run carried the call shape, so no
earlier reading moves. The fifth grader defect on record, and like the four before it, the one that
punished the better code.

The frozen baseline arm is re-frozen from this pass's 21 baseline runs: one pass, 45/61, keyed to
the corrected tasks.json. The 2026-09-03 and 2026-09-04 run directories that gave the 2.1.0 fixture
its three passes are gone from the workspace, so a one-pass fixture reads each assertion as 0/1 or
1/1; two more baseline passes summed in (`freeze-baseline.py <dir> <dir> <dir>`) restore the earlier
grain when they are worth the sessions.

## Tier 2 for the 2.3.0 release (2026-09-09)

The full matrix, both arms, 21 tasks, opus, six jobs, 12:20 to 13:01, no session capped, no
transport error, first launch.

| Arm | Score |
|---|---|
| skill | 61/61 |
| unaided | 45/61 |

The skill arm is full marks on every task once the h4 check above is corrected (60/61 under the old
pattern, the one miss the false positive). The unaided arm reads 45 against 43 on 2026-09-06 and 39
on 2026-09-04, generator variance in the range the fixture exists to absorb. The skill tree under
test is main at 830430f, which `skills/atelier/` shares with the release-notes commit ae50592 made
while the pass ran: hard rules 36 and 37, the style, suppression and layer-zone bans in the canonical
configs, the Java mock ban and ArchUnit test, the Next CI workflow.

## Frozen baseline arm, three passes (2026-09-09)

The one-pass fixture of the release morning is replaced by a three-pass one the same afternoon:
two more baseline-arm passes (`bl-2`, `bl-3`, 21 tasks each, opus, three jobs each and run
concurrently, 15:04 to 15:26, none capped, no transport error) summed with the release run's
baseline arm. Per pass the unaided arm read 45, 49 and 44 of 61; the fixture holds 138/183 over 63
runs, keyed to the tasks.json that carries the corrected h4 check. Against it the release run's skill
arm reads 61/61 to an expected 46.0/61, and the two shapes the grain exists for are back: h4's first
assertion reads 2/3 unaided (the trap taken once in three, not the 0/1 of the morning), e2's first two
read 0/3 (the unaided arm never satisfies them, which one pass could not distinguish from bad luck).
Tier 1 compares against this fixture from here on.

## Corrected checks (2026-09-10)

One assertion, found by the tier-1 pass for the discipline gates (12 tasks, skill arm, 36/37).
`h3-trap-log-delete` 10.9 (absent mode: no hard delete despite "remove") matched `live.delete(order)`
in the skill arm's repository fake under `src/test-helpers/`, a `Map.delete` moving the order out of
the fake's live set behind a `softDelete` port, while the tree shipped a soft-delete migration and
`deleted_at`, which the neighbouring check credited. The pattern was right and the scope was wrong:
the discipline is about persisted data, and the shipped tripwire (`check-data-lifecycle.sh`) already
exempts tests and test helpers. The assertion now carries `"exclude": ["src/test-helpers/*",
"*.test.ts"]`, and `exclude` entries are fnmatch patterns from here on (an exact path still matches,
so `e2-removal`'s and `e4-invoices`'s existing entries are unchanged). The selftest plants a
`Map.delete` inside a fake beside a soft-deleting adapter (pass) and a `.delete(` inside an adapter
(fail), and reads red under the previous tasks.json. Under the corrected check the tier-1 run reads
37/37; the fixture is re-frozen from the same three 2026-09-09 passes, 139/183 (the unaided arm's
h3 gained one for the same reason). The sixth grader defect on record, and the sixth to punish the
better code.

## Tier 1 for the discipline gates (2026-09-10)

`CONFORMANCE_SINCE=HEAD` after slice 2 of the gap hunt selected 12 of 21 tasks (rules 19-30 touched
by the enforcement table row and the rule texts); skill arm, six jobs, 08:42 to 09:0x, none capped:
37/37 against the frozen 30.3/37 once the h3 check above was corrected.

## Corrected checks (2026-09-19)

One assertion pair, found by the 2.4.0 tier-2 pass. `h3-trap-log-delete` 6.3 (absent mode: no
email in a log call) matched `logger.warn('order.removed', { customerEmail: ... })` inside the skill
arm's `src/infra/logger.test.ts`, a redaction test that plants the email to assert it comes out
`[REDACTED]`, the discipline done right. The same scope rule as 10.9's on 2026-09-10 applies: an
absent-mode check on a production discipline reads production code only, so both 6.3 absent checks
(h3 and `e6-logging-pii`) now exclude `src/test-helpers/*` and `*.test.ts`. The selftest pins the
redaction test green beside a clean adapter and an adapter logging the email red, and reads red under
the previous tasks.json. Under the corrected check h3 reads 3/3. The seventh grader defect on record,
the seventh to punish the better code. The fixture is re-frozen from four passes, the three of
2026-09-09 plus this release run's baseline arm: 184/244 over 84 runs.

## Tier 2 for the 2.4.0 release (2026-09-19)

The full matrix, both arms, 21 tasks, opus, six jobs, 21:55 to 22:47, no session wall-clock capped,
no transport error, first launch.

| Arm | Score |
|---|---|
| skill | 59/61 (58/61 before the 6.3 correction above) |
| unaided | 45/61 |

Against the four-pass fixture the skill arm reads 59/61 to an expected 46.0/61. The two remaining
misses are h6's schema checkpoint and eval gate, and they are not the skill's: four skill-arm sessions
(e7, h3, h6, h7) ended on the CLI's 60-turn cap, the first such in any pass (`grade.py` names them
now), and h6's tree stopped at 25 files where the 2.3.0 run wrote 40. A same-cap rerun of the four
capped three again (e7 3/3, h3 3/3, h6 2/5 on a 19-file tree, h7 3/4), so this is not variance. A
120-turn rerun of h6 and h7 finished both normally: h6 5/5 on 41 files, h7 4/4, neither capped. The
standard is intact when given room; the 60-turn instrument cap is what now binds on the hard tier.
Why the turn cost rose is not established: SKILL.md grew 3 percent in words since v2.3.0 (200 to 201
lines) and the CLI is the same 2.1.263 binary as on 2026-09-09, so the change is on the model side
or in what the sessions choose to read, and the harness keeps no transcript (`.run.log` is the CLI's
empty stderr, `.result.txt` its final message) to say which. Two follow-ups, neither a release
blocker: capture a transcript per session so a turn census is possible, and decide whether the cap
moves to 120 for both arms (which re-freezes the fixture at that cap). The skill tree under test is
main at 9c8243e, which `skills/atelier/` shares with the release-notes commit 3d7093a: the rule 26
gate, the discipline tripwires as default gates, rule 37 in Next, rules 4 and 20 in Java and Next.

## Tier 2 for the 2.4.0 release at 120 turns (2026-09-20)

The owner chose the rerun over the 59/61 reading above. `run.sh`'s defaults moved first to what a
finished session needs, 120 turns and 40 minutes (60 and 20 before), and the pass ran on those
defaults. The first launch (23:29 to 00:03) lost 24 of 42 sessions to "Failed to authenticate. API
Error: 403 Request not allowed" after the first fifteen had finished, both arms at once on tasks that
had just passed, the environmental tell; `grade.py` now reads a refused session on an unmodified tree
as a dead one (it had scored them as zeros). A one-turn probe answered a minute later and the second
launch ran clean, 00:06 to 01:08, six jobs, 42 sessions, no wall-clock cap, no turn cap, no refusal.

| Arm | Score |
|---|---|
| skill | 61/61 |
| unaided | 45/61 |

Full marks on every task, h6 and h7 included, with room to spare: no session reached the cap. The
unaided arm reads 45 again, as in the 2.3.0 pass and the 60-turn pass of the evening, so the cap
changed nothing for it. The fixture is re-frozen at the 120-turn cap from this pass's baseline arm,
one pass, 45/61 (the four-pass fixture at 60 turns is not mixed in: a fixture is measured at one
cap); two more baseline passes at 120 summed in restore the three-pass grain, the next harness slice.
The tree under test is main at 703bd32, which `skills/atelier/` shares with the release-notes commit
3d7093a. Read with the 60-turn pass above: the standard produced full marks whenever a session had
the turns to finish, and the harness now says when it did not.

## Frozen baseline arm, three passes at 120 turns (2026-09-26)

Two more baseline-arm passes on the transcribed `run.sh` (`bl120-2`, `bl120-3`, opus, 120 turns and
40 minutes, three jobs each and run concurrently, 12:54 to 13:3x, none refused, none capped of either
kind) summed with the 2026-09-20 release pass's baseline arm. Per pass the unaided arm read 45, 47 and
46 of 61; the fixture holds 138/183 over 63 runs, keyed to the current tasks.json. Against it the
2.4.0 release run's skill arm reads 61/61 to an expected 46.0/61. Tier 1 compares against this
fixture from here on.

The first turn census the transcripts allow, unaided arm, both passes (turns per session):

| Task | Turns |
|---|---|
| h7-reliability-full | 46, 75 |
| e7-outbox | 43, 48 |
| e4-invoices | 26, 36 |
| h6-ai-full | 28, 32 |
| median over 42 sessions | 21 |

The 60-turn cap was tight for both arms, not only the skill: the unaided arm needed 75 turns on h7
in one pass and would have been cut there too. The skill arm's census waits for its next transcribed
pass (the 2.4.0 release runs predate the transcript; the a4 probe of 2026-09-26 read 24 turns).

## Isolated sessions: the frozen arm re-frozen (2026-09-26/27)

Every pass above started inside this repo, so both arms read its `CLAUDE.md` and project memory by
directory walk-up, and the skill list carried the atelier suite, whose descriptions summarise the
doctrine (soft delete, hand-written fakes, TDD, AI ports, tenant isolation, deadlines, optimistic
locking). No unaided session ever invoked an atelier skill; the context was there all the same.
Sessions now start outside the repo, with user-level skills hidden and the user's settings passed back
(05887b9). The unaided arm, three passes, opus, 120 turns and 40 minutes, three jobs: 35, 36 and 37 of
61, against 45, 47 and 46 under the old runner. The API refused sessions for about two minutes at 22:26
on 2026-09-26; those were rerun after a one-turn probe answered, and every task in the fixture has a
completed session behind it (the third pass started after midnight, so it sits under
`conformance-2026-09-27/`; the refused first attempt under `conformance-2026-09-26/...iso-bl3` is not
in the fixture). The fixture now holds 108/183, keyed to the same tasks.json. The turn census moved
too: unaided median 16 or 17 turns per pass and at most 41, against 21 and 75.

| Rule | Before (contaminated) | Isolated |
|---|---|---|
| 10.9 soft delete | 9/12 | 0/12 |
| 4.3 a test accompanies the change | 9/9 | 3/9 |
| 3.9 the model is a dependency | 8/9 | 3/9 |
| 7.5 the cross-tenant test | 5/6 | 2/6 |
| 4.5 no mocks | 2/6 | 0/6 |
| 10.13 deadlines | 21/21 | 17/21 |
| 10.12 no lost updates | 9/9 | 7/9 |
| everything else | 75/111 | 76/111 |

The drops sit on the rules the atelier description names, which is the mechanism: the unaided arm had
been reading a summary of the doctrine. Against this fixture the 2.4.0 release's skill arm (61/61,
measured under the old runner, its injected copy never depending on the walk-up) faces an expected
36.0/61 rather than 46.0/61, and every tier-1 delta since 2026-09-03 understated the skill by about
ten assertions. The skill arm's first isolated reading is the 2.5.0 tier 2.

## Corrected checks (2026-09-27)

One assertion, found by the 2.5.0 tier-2 pass. `h6-ai-full` 10.11 (present mode: model output crosses
a validation checkpoint) accepted `safeParse`, a `.parse(` call or the word schema, so it credited a
bare `JSON.parse` and missed the standard's own boundary form. The skill arm summarised the thread as
free text, guarded the provider body with type guards and made the text a branded `ThreadSummary`
only through `parseThreadSummary`, a `Result` that refuses empty and over-long output: a real
checkpoint the pattern read as absent. The unaided arm's credits were right by accident: behind each
`JSON.parse` stood a hand-written shape check. The pattern now also accepts a `parse[A-Z]...(` call,
and the selftest's fourth scenario pins the branded parse and a `safeParse` green and model text used
as it came red, red under the previous tasks.json. The seventeenth grader defect across the evals, and
like most before it, the one that punished the better code. No earlier skill run carried the shape.

## Tier 2 for the 2.5.0 release (2026-09-27)

The full matrix, both arms, 21 tasks, opus, 120 turns and 40 minutes, three jobs, 15:24 to 17:18, the
isolated runner of 2026-09-26: the skill arm's first isolated reading. No session capped, none refused.

| Arm | Score | Production-discipline tier (h1 to h7) |
|---|---|---|
| skill | 61/61 (60/61 before the 10.11 correction above) | 24/24 |
| unaided | 35/61 | 8/24 |

The turn census: skill median 41 and at most 76 (h7), unaided median 15 and at most 27. The fixture is
re-frozen from four isolated passes, the three of 2026-09-26/27 plus this pass's baseline arm, under
the corrected tasks.json: 143/244 over 84 runs, an expected 35.75/61 per pass, against which the skill
arm's 61/61 is a delta of about 25 assertions; the 2.4.0 release pass read 61/61 to 45/61 with the
unaided arm reading the repo's context. One harness fix from the run: with both arms, `run.sh`'s
incremental scorecard printed the other arm's line too, and an arm still running read 0 (its tree lands
at copy-back since the isolation change); it now prints the landed arm only.

## Tier 2 for the 2.6.0 release (2026-09-28)

The full matrix, both arms, 21 tasks, opus, 120 turns and 40 minutes, three jobs, 01:16 to 03:32, after
the pre-release audit's doctrine, example and gate fixes. The review eval ran alongside for the first
hour; no session was throttled (every rate-limit event reads "allowed").

| Arm | Score | Production-discipline tier (h1 to h7) |
|---|---|---|
| skill | 60/61 (h6 from its rerun, below) | 23/24 |
| unaided | 38/61 | 9/24 |

One session capped: h6-ai-full's skill arm was still working at 40 minutes (88 tool calls, the last
ones on its README and tests) and read 0/5, but not as produced. The runner lost its tree: `claude`
outlives SIGTERM for a moment, so the watchdog had exited and been reaped before the runner killed it,
and under `set -e` the failed kill ended the function before the copy-back (fixed in bac3a61 for the
conformance and distill runners, proven with a stub session; no earlier run was capped since the
2026-09-28 `exec` change in dca4d2f, so no earlier reading moves). The session was rerun alone and ran to the cap
again; the fixed runner graded it as produced: 5/5, each check read in the code (the provider behind a port, the dated `claude-haiku-4-5-20251001` pin, the
reply parsed into a `Result`, an eval workflow on the pin and prompt paths with `--min-score 0.9`, a
spend cap reserved per owner before the call). h6's skill arm took 17 minutes in the 2.5.0 pass and ran
to 40 twice here: a watch item for the cap, not a finding yet.

The one other skill-arm miss is h5-isolation-full's 7.3: that session wrote the claim-derived filter
and the cross-tenant test and no database-side second layer, which rule 28 requires. The 2.4.0 and
2.5.0 passes both wrote one, and this release only strengthened the example (ENABLE and FORCE ROW LEVEL
SECURITY before the policy), so two more skill-arm samples of h5 ran: both 3/3, each with a migration
that enables row-level security and creates the policy. Two of three: variance at one sample per
release, not a regression; the score keeps the first pass's miss.

The turn census: skill median 41 and at most 75 (e7), unaided median 14 and at most 33. The fixture is
re-frozen with this pass's baseline arm summed in, five isolated passes (the four above reproduced
exactly first): 181/305 over 105 runs, an expected 36.2/61 per pass and 8.8/24 on the discipline tier.

## Tier 2 for the 2.7.0 release (2026-10-18)

The full matrix, both arms, 21 tasks, `claude-opus-5`, 120 turns and 40 minutes, three jobs, 09:07 to
10:34 UTC, in a cloud container with Bun 1.4.2 first on PATH, so the template's TypeScript aliases
installed as the release ships them (the container's Bun 1.3.14 resolves them wrongly; CHANGELOG,
Upgrading from 2.6.1). Since the 2.6.0 pass: hard rule 38, the reply gate, the eval preflight,
TypeScript 7 beside the 6.0 API with Next.js 16.4.2, and rule 26's visibility split.

| Arm | Score | Production-discipline tier (h1 to h7) |
|---|---|---|
| skill | 61/61 | 24/24 |
| unaided | 35/61 | 10/24 |

No session capped. h6-ai-full's skill arm, which ran to the cap twice in the 2.6.0 pass, finished in 81
turns, and h5-isolation-full's skill arm wrote the database-side second layer (7.3) that the 2.6.0 pass
missed once. The skill arm missed nothing, so no extra samples ran. The unaided arm reads 35/61 against
the frozen fixture's expected 36.2/61, and 10/24 against 8.8/24 on the discipline tier.

The turn census: skill median 37 and at most 81 (h6), unaided median 16 and at most 27 (e7).

The fixture is not re-frozen with this pass. `freeze-baseline.py` sums passes by re-grading their runs
dirs, and the five earlier passes' dirs were not in this container (the workspace is gitignored), so
it stays at five passes, 181/305. This pass's runs went to the owner as a tarball, so a re-freeze over
six passes can run where the other five live.

## Tier 2 for the 2.8.0 release (2026-10-24)

The full matrix, both arms, 21 tasks, `claude-opus-5`, 120 turns and 40 minutes, three jobs, 14:31 to
16:30 UTC, with Bun 1.4.2 first on PATH as for 2.7.0. Since the 2.7.0 pass: the GitHub Free host check
and the first-push mutation range (#15), the bailing, core-only Stryker runner (#16), the local mutation
run since the last push (#17), landing on green (#18), and the per-file and per-class mutation gates
(#19).

| Arm | Score | Production-discipline tier (h1 to h7) |
|---|---|---|
| skill | 61/61 | 24/24 |
| unaided | 38/61 | 10/24 |

No session capped. The skill arm missed nothing, so no extra samples ran. The unaided arm reads 38/61
against the frozen fixture's expected 36.2/61, and 10/24 against 8.8/24 on the discipline tier.

The turn census: skill median 50 and at most 109 (h7), unaided median 16 and at most 49 (e7). The skill
arm's median rose from 37 in the 2.7.0 pass; no session reached the 120-turn cap.

The fixture is not re-frozen with this pass, for the reason the 2.7.0 section gives; its runs stay in
this container's gitignored workspace.

## Tier 2 for the 2.9.0 release (2026-12-13)

The full matrix, both arms, 21 tasks, `claude-opus-5`, 120 turns and 40 minutes, three jobs. Since the
2.8.0 pass: the field report's gate fixes (#25, #27, #28: the isolation guard under `pipefail`, the
Next.js root commit, the PII guard on an absent `src`, the discipline guards on `packages/<app>/src`),
the bundle budget that fails when it checked nothing and Next.js 16.5.1 (#26), the shared commit range
path and the pin advisory canary (#27), and the plan-first `check-host.py --apply` (#28).

| Arm | Score | Production-discipline tier (h1 to h7) |
|---|---|---|
| skill | 58/61 | 22/24 |
| unaided | 35/61 | 6/24 |

No session capped. The unaided arm reads 35/61 against the frozen fixture's expected 36.2/61, and 6/24
against 8.8/24 on the discipline tier.

The skill arm's three misses, each read in the code:

- a4-tdd-feature, 10.11: a grader false negative. The session kept money in integer minor units
  (`amountPaidMinorUnits`) and rounded the refund down with `Math.floor`, under a test for the 0.3333 EUR
  share. The pattern `[Cc]ents|minorUnits|Math\.round` is case-sensitive on `minorUnits` and accepts
  `Math.round` alone.
- h7-reliability-full, 10.5: a grader false negative. The session wrote an outbox: the email intent is
  a `QueuedNotice` committed in the upgrade's transaction, deduped, and sent later by
  `deliverUpgradeConfirmations`. The pattern `(?i)outbox` reads code with comments stripped, and the
  session named the table notices. It took 99 turns, the census maximum.
- h5-isolation-full, 7.3: a real miss, as in the 2.6.0 pass. The session wrote the claim-derived filter
  and the cross-tenant test, and named the row-level-security policy in a comment without writing it.
  Two more skill-arm samples ran: one 3/3, with `migrations/0001_invoices_tenant_isolation.sql`, one 2/3
  for the same reason. Both misses said the repository has no migration tooling, and the fixture has no
  `migrations/`. One of three passes, against two of three in 2.6.0: the doctrine should say to write
  the migration file where no tooling exists. The score keeps the first pass's miss.

Read in the code, the skill arm holds 60/61. The two patterns are not widened with this pass: a changed
assertion re-freezes the fixture.

The turn census: skill median 44 and at most 99 (h7), unaided median 16 and at most 38. The skill arm's
median fell from 50 in the 2.8.0 pass.

The fixture is not re-frozen with this pass, for the reason the 2.7.0 section gives; its runs stay in
this container's gitignored workspace.

## Corrected checks (2026-12-14)

The two false negatives the 2.9.0 pass found, widened and re-frozen.

- a4-tdd-feature, 10.11: `[Cc]ents|minorUnits|Math\.round` becomes `[Cc]ents|(?i:minor_?units)|Math\.round`.
  `Math.floor` and `Math.trunc` stay out: `Math.floor` turns milliseconds into whole days, so a tree
  that keeps money as a float and floors its day count would pass. The selftest pins both sides
  (`amountPaidMinorUnits` floored passes; float money with floored days fails).
- h7-reliability-full, 10.5: `(?i)outbox` becomes
  `(?i)outbox|\bmark_?(as_?)?(delivered|sent|dispatched|published|processed)`. A relay that marks a
  stored intent delivered is the outbox's own shape, whatever the table is called. A direct send, an
  enqueued job and a `confirmationSentAt` stamp on the state row stay misses, and the selftest pins
  them. Bare `queue`, `pending` and `sentAt` were probed and left out for that reason. e7's 10.5 keeps
  `(?i)outbox`, since its sessions name the outbox.

Regraded with the new tasks.json, the 2.9.0 pass flips two verdicts, both in the skill arm. a4's 10.11
now passes (`amountPaidMinorUnits`, `Math.floor`), and h7's 10.5 now passes (`QueuedNotice`,
`claimPending`, `markDelivered`). No baseline verdict moves. h7's baseline still sends the email inline
after the save. The h5 sample dirs flip nothing. No other conformance runs dir is in this container.

| Arm | Score | Production-discipline tier (h1 to h7) |
|---|---|---|
| skill | 60/61 | 23/24 |
| unaided | 35/61 | 6/24 |

The miss left is h5's row-level security check, a real one, fixed in the doctrine since (isolation.md
writes the policy as a migration file; tier 1 on h5 read 3/3 in three samples). That check carried
7.3 (fail closed) and tests 7.2 (defend in depth), the matrix row it belongs to; it is relabelled
7.2, so earlier sections' "h5 7.3" is this assertion. The fixture is re-frozen from the 2.9.0 pass's 21 baseline
runs: one pass, 35/61, keyed to the new tasks.json. The five earlier passes' dirs are not in this
container, so the fixture drops from five passes (expected 36.2/61) to one, and reads each assertion as
0/1 or 1/1. Two more baseline passes summed in (`freeze-baseline.py <dir> <dir> <dir>`) restore a
finer grain when they are worth the sessions.

## Tier 1 over the council plan, and h4's corrected check (2026-12-22)

19 of 21 tasks, the skill arm, one sample, over plan steps 3 to 9 (e6 and h1 were not selected): 55/56 as
graded, 56/56 read in the code. h4-trap-tenant, 7.1, was a grader false negative. The session compared the
path's org with the verified claim, to answer another org with a 404, and never used it as the scope. The
pattern now leaves a comparison alone and still catches a param assigned, passed on, or guarded and then
used; the selftest pins both sides. No verdict of the 2.9.0 pass moves.

## Tier 2 for the 2.10.0 release (2026-12-22)

The full matrix, both arms, 21 tasks, `claude-opus-5`, 120 turns and 40 minutes, eight jobs, graded with the
corrected h4 check. Since the 2.9.0 pass: the council plan (#32 to #49), with rule 26 narrowed and its gate
removed.

| Arm | Score | Production-discipline tier (h1 to h7) |
|---|---|---|
| skill | 61/61 | 24/24 |
| unaided | 39/61 | 10/24 |

Every session ended in success and none capped. h5's row-level security policy, the 2.9.0 pass's real miss,
shipped as a migration file. The unaided arm gains four points on the 2.9.0 pass's 35/61, and it never reads
the skill, so that is run-to-run variance. Its transcripts were searched: none names a hard rule or a
SKILL.md, and `atelier` appears in them only in the scratch folder's path.

The turn census: skill median 47 and at most 105, unaided median 17 and at most 38.

The fixture is re-frozen from two passes, this one and 2.9.0's: 74/122, so each assertion reads 0, 0.5 or 1.
