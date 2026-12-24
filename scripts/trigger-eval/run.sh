#!/usr/bin/env bash
#
# Run a trigger-eval set against a skill, from the right probe fixture.
#
#   bash scripts/trigger-eval/run.sh <set> <skill-dir> [fixture] [runs]
#
#   set      : a JSON file in scripts/trigger-eval/sets/ (or a path)
#   skill-dir: e.g. skills/atelier
#   fixture  : probe-root | probe-root-java | probe-root-vue | probe-root-react | probe-root-next | probe-root-spring | probe-root-empty | probe-root-journal (default probe-root)
#   runs     : runs per query (default 3; use 5 for a tighter read)
#
# Results land in skills/atelier-workspace/trigger-eval-<date>/ (gitignored).
# The probe uses `claude -p` with the session's configured model unless
# TRIGGER_EVAL_MODEL is set. Each probe runs in an isolated temp copy of the
# fixture; see run_eval.py's header for why that matters.
#
# TRIGGER_EVAL_SUITE registers extra skills, TRIGGER_EVAL_ALONE=1 drops the cases of other skills.
#
# Examples:
#   bash scripts/trigger-eval/run.sh atelier-bun.json skills/atelier
#   bash scripts/trigger-eval/run.sh atelier-java.json skills/atelier probe-root-java 5
#   bash scripts/trigger-eval/run.sh atelier-greenfield.json skills/atelier-greenfield probe-root-empty

set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/../.." && pwd)"

SET="${1:?usage: run.sh <set> <skill-dir> [fixture] [runs]}"
SKILL="${2:?usage: run.sh <set> <skill-dir> [fixture] [runs]}"
FIXTURE="${3:-probe-root}"
RUNS="${4:-3}"

[ -f "$SET" ] || SET="$HERE/sets/$SET"
[ -f "$SET" ] || { echo "run.sh: eval set not found: $SET" >&2; exit 1; }
SET="$(cd "$(dirname "$SET")" && pwd)/$(basename "$SET")"  # absolute: the fixture cd below would break a relative path
[ -d "$REPO_ROOT/$SKILL" ] || { echo "run.sh: skill dir not found: $SKILL" >&2; exit 1; }
[ -d "$HERE/$FIXTURE" ] || { echo "run.sh: fixture not found: $HERE/$FIXTURE" >&2; exit 1; }

OUT_DIR="$REPO_ROOT/skills/atelier-workspace/trigger-eval-$(date +%F)"
mkdir -p "$OUT_DIR"
BASE="$(basename "$SET" .json)-$(basename "$SKILL")${TRIGGER_EVAL_MODEL:+-$TRIGGER_EVAL_MODEL}"

# Routing mode: TRIGGER_EVAL_SUITE holds comma-separated EXTRA skill dirs
# (relative to the repo root) to register alongside the primary skill, so a
# case's expected_skill can assert WHICH suite skill wins the query.
SUITE_ARG=""
if [ -n "${TRIGGER_EVAL_SUITE:-}" ]; then
  SUITE_ARG=$(echo "$TRIGGER_EVAL_SUITE" | tr ',' '\n' | sed "s|^|$REPO_ROOT/|" | paste -sd, -)
fi

# Alone mode: TRIGGER_EVAL_ALONE=1 keeps the cases that expect this skill or none, so one set
# serves both the whole suite and the developer who installed a single zip.
if [ -n "${TRIGGER_EVAL_ALONE:-}" ]; then
  ALONE="$(mktemp "${TMPDIR:-/tmp}/trigger-alone.XXXXXX")"
  trap 'rm -f "$ALONE"' EXIT
  python3 - "$SET" "$(basename "$SKILL")" > "$ALONE" <<'PY'
import json, sys
cases = [c for c in json.load(open(sys.argv[1])) if c.get("expected_skill") in (None, sys.argv[2])]
assert any(c["should_trigger"] for c in cases), "no case expects this skill"
print(json.dumps(cases))
PY
  SET="$ALONE"
  BASE="$BASE-alone"
fi

# One answered turn first, or no session of this pass runs (scripts/eval-preflight.sh).
bash "$REPO_ROOT/scripts/eval-preflight.sh" "${TRIGGER_EVAL_MODEL:-}"

cd "$HERE/$FIXTURE"
python3 "$HERE/run_eval.py" \
  --eval-set "$SET" \
  --skill-path "$REPO_ROOT/$SKILL" \
  ${SUITE_ARG:+--suite "$SUITE_ARG"} \
  --runs-per-query "$RUNS" \
  --num-workers 10 \
  --timeout 90 \
  ${TRIGGER_EVAL_MODEL:+--model "$TRIGGER_EVAL_MODEL"} \
  --verbose \
  > "$OUT_DIR/$BASE.json" \
  2> "$OUT_DIR/$BASE.log"

python3 - "$OUT_DIR/$BASE.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
res = d["results"]
ok = sum(1 for r in res if r["pass"])
print(f"{sys.argv[1]}: {ok}/{len(res)} pass")
for r in res:
    if not r["pass"]:
        want = r.get("expected_skill") or ("T" if r["should_trigger"] else "F")
        print(f"  FAIL want={want} rate={r['trigger_rate']:.1f} invoked={r.get('invoked', {})} dead={r.get('dead', 0)} | {r['query'][:80]}")
dead = d["summary"].get("dead_runs", 0)
if dead:
    # a probe that never finished (timeout, crash, expired login) is no reading at all
    print(f"  INVALID: {dead} probe(s) ended with no result event; they are excluded from every rate, rerun before trusting this")
    sys.exit(1)
PY
