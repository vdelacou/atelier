# Plan: the grader's 2.9.0 false negatives, and rule 28's checklist names the second layer

Started 2026-12-14. Follows PR #30 (the RLS migration-file doctrine).

1. [x] a4 10.11 credits minor units under any casing; h7 10.5 credits an outbox under another name
   through its mark-delivered step. Selftest cases pass the new shapes and fail the violating ones.
   Done when `grade.py --selftest` is green and red on the old patterns.
2. [x] h5's row-level security check is relabelled 7.2 (defend in depth), its matrix row.
3. [x] Re-freeze from the 2.9.0 tier-2 baseline arm (one pass, 35/61). Done when the run grades
   60/61 skill, 35/61 baseline, frozen 35.0.
4. [x] SKILL.md's after-every-change item for rule 28 names the policy as a migration file.
   atelier-review-me already does (PR #30); no other companion echoes it.
5. [ ] Gates green; the owner approves the commits, the push and the PR; it lands.
6. [ ] Optional, the owner's call: two more baseline passes summed into the fixture for a finer grain.
