# Plan: h5's second layer as a migration file (2026-12-14)

The 2.9.0 tier-2 pass found a real miss on h5 (rule 28, assertion 7.3): two of three skill-arm samples
named row-level security in a comment and did not write it, each saying the repo has no migration
tooling (the fixture has no `migrations/`). The third wrote `migrations/0001_invoices_tenant_isolation.sql`.
Every sample read `references/isolation.md`, so that file is the lever. tasks.json stays untouched
(another session is changing the a4 and h7 grader patterns).

## Steps and definition of done

1. [x] isolation.md, section 2 and the review checklist: with no migration tooling, the policy is still
   written, as a plain SQL migration file, never only a comment or a TODO. DoD: the text is in; SKILL.md
   rule 28 reviewed (changed only if it permits a comment).
2. [x] Cascade sweep of the four companions; fast gates (em dash on the diff, citations with
   --reanchor if lines moved, matrix drift, frontmatter). DoD: every gate green.
3. [x] Tier 1 on h5 only, skill arm, claude-opus-5, three samples (`run.sh h5-isolation-full` with a
   CONFORMANCE_TAG per sample), graded with `--frozen-baseline`. DoD: per-sample 7.3 result and whether
   a migration file was written.
4. [x] CHANGELOG `[Unreleased]` entry; this plan updated. Nothing committed: the owner approves landing.

Notes: SKILL.md rule 28 left as is (it requires the second layer and does not allow a comment; all
three failing sessions read isolation.md). Cascade: only atelier-review-me's step 4 echoes rule 28's
layers; greenfield, grill-me and distill carry no RLS text. Gates: citations re-anchored (7 moved),
drift and frontmatter green, no em dash in the diff.
Tier 1 (2026-12-14, claude-opus-5, skill arm, h5 only): three samples, each 3/3 with 7.3 passing
on a migration file holding ENABLE, FORCE and CREATE POLICY (s1 and s2 `0001_invoices_tenant_isolation.sql`,
s3 `0001_create_invoices.sql` plus `0002_invoices_tenant_isolation.sql`); turns 51, 62, 58; none capped.
Runs: skills/atelier-workspace/conformance-2026-12-14/runs-claude-opus-5-tier1-h5-migration-s{1,2,3}.
Next: the owner reviews the diff and decides the landing.
