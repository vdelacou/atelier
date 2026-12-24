#!/usr/bin/env bash
#
# End-to-end smoke test of the atelier Next.js variant.
#
# Scaffolds a throwaway Next.js package from the canonical configs extracted
# straight out of references/nextjs-monorepo.md (so doc drift fails CI, not just
# a hand-copied snapshot), installs the current toolchain, and proves:
#
#   - a conforming design system (atom -> molecule -> organism, props-only),
#     a page shell wiring build-time data through a test-driven src/lib function,
#     and a static export all pass test / lint / typecheck / build
#   - the design-system lint block CATCHES the violations it exists for:
#       rule 21: a hook, a next/* import, 'use client', an app-code import
#                 inside a component
#       rule 22: a className / class / style attribute outside src/components/**
#     and the package.json gate (rules 5, 19), copied from assets and run first
#     in the simple-git-hooks pre-commit, rejects "latest" and a node script;
#     the shipped ci-next.yml carries commitlint, the range gates, gate 2, the
#     frozen lockfile, test/lint/typecheck/build and the bundle budget
#
# The negative half is the point: it locks in the rules 21-22 enforcement so a
# future ESLint / Next / typescript-eslint major cannot silently disable it.
#
# Run locally: bash scripts/smoke-test-next.sh [atelier|atelier-next]
#   atelier-next installs from the zip that build-skill-zips.py writes, atelier (the default) from skills/atelier.
# Requires: bun, network access for `bun install`.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FX="$(mktemp -d "${TMPDIR:-/tmp}/atelier-next-smoke.XXXXXX")"
LOG="$FX/.step.log"
FAILURES=0

# Cleanup never decides the verdict: the checks do. A background `git gc --auto`
# (disabled below) or any late writer made rm report "Directory not empty", and
# with no explicit exit the trap's status became the script's.
WS=""
ZIP="$FX.zip.d"
cleanup() { rm -rf "$FX" "$WS" "$ZIP" "$FX.json" "$FX.plants" 2>/dev/null || true; }
trap cleanup EXIT

# The source: the main skill, or the standalone skill unpacked from the zip a developer receives.
SKILL="$REPO_ROOT/skills/atelier"
case "${1:-atelier}" in
  atelier) ;;
  atelier-next)
    python3 "$REPO_ROOT/scripts/build-skill-zips.py" --out "$ZIP" && (cd "$ZIP" && python3 -m zipfile -e atelier-next.zip .)
    SKILL="$ZIP/atelier-next" ;;
  *) echo "usage: smoke-test-next.sh [atelier|atelier-next]" >&2; exit 2 ;;
esac
DOC="$SKILL/references/nextjs-monorepo.md"

pass() { echo "  ok:   $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }

expect_ok() {
  local desc="$1"; shift
  if "$@" >"$LOG" 2>&1; then pass "$desc"; else cat "$LOG"; fail "$desc"; fi
}

expect_err() {
  local desc="$1"; shift
  if "$@" >"$LOG" 2>&1; then cat "$LOG"; fail "$desc (expected non-zero exit)"; else pass "$desc"; fi
}

# Print the body of the first fenced code block following a markdown heading.
extract_fence() {
  local file="$1" heading="$2"
  awk -v h="$heading" '
    index($0, h) == 1 { found = 1; next }
    found && /^```/ { if (inblock) exit; inblock = 1; next }
    inblock { print }
  ' "$file"
}

echo "== scaffold Next.js fixture ($FX) =="
mkdir -p "$FX"/{app,src/components/atoms,src/components/molecules,src/components/organisms,src/page,src/lib}
cd "$FX"

# --- canonical configs, extracted from the reference doc ---
extract_fence "$DOC" '## `tsconfig.json`'       > tsconfig.json
extract_fence "$DOC" '## `eslint.config.mjs`'   > eslint.config.mjs
extract_fence "$DOC" '## `postcss.config.mjs`'  > postcss.config.mjs
extract_fence "$DOC" '## `next.config.ts`'      > next.config.ts
grep -q 'export default eslintConfig' eslint.config.mjs || { fail "extract eslint.config.mjs"; exit 1; }
grep -q 'allowImportingTsExtensions' tsconfig.json || { fail "tsconfig missing allowImportingTsExtensions (doc drift)"; exit 1; }
grep -q "name.name='className'" eslint.config.mjs || { fail "eslint config missing the rule-22 className ban (doc drift)"; exit 1; }
pass "canonical tsconfig + eslint.config.mjs + postcss + next.config extracted from the reference"

cat > package.json <<'EOF'
{
  "name": "atelier-next-smoke-fixture",
  "version": "0.1.0",
  "private": true,
  "type": "module",
  "scripts": {
    "build": "rimraf out && bun next build",
    "test": "bun test --randomize",
    "typecheck": "tsc --noEmit",
    "lint": "eslint --max-warnings=0"
  },
  "dependencies": { "next": "16.5.1", "react": "19.2.3", "react-dom": "19.2.3" },
  "devDependencies": {
    "@eslint/js": "^9.39.2",
    "@tailwindcss/postcss": "^4.1.18",
    "@types/bun": "^1.2.0",
    "@types/node": "^20.19.27",
    "@types/react": "^19.2.7",
    "@types/react-dom": "^19.2.3",
    "@typescript/native": "npm:typescript@^7.0.2",
    "eslint": "^9.39.2",
    "eslint-config-next": "16.5.1",
    "eslint-plugin-jsx-a11y": "^6.10.2",
    "eslint-plugin-prettier": "^5.5.4",
    "eslint-plugin-react": "^7.37.5",
    "eslint-plugin-react-hooks": "^7.0.1",
    "eslint-plugin-security": "^3.0.1",
    "eslint-plugin-tailwindcss": "^4.0.2",
    "eslint-plugin-unicorn": "^61.0.2",
    "globals": "^17.0.0",
    "rimraf": "^6.1.2",
    "tailwindcss": "^4.1.18",
    "typescript": "npm:@typescript/typescript6@^6.0.2",
    "typescript-eslint": "^8.51.0"
  },
  "trustedDependencies": ["sharp", "unrs-resolver"]
}
EOF

printf 'node_modules/\n.next/\nout/\n.eslintcache\nnext-env.d.ts\n' > .gitignore

# Gate 2 (rules 5 and 19) is copied from the skill's assets, as the bootstrap checklist
# says; the doc's root package.json runs it first in the simple-git-hooks pre-commit.
mkdir -p scripts
cp "$SKILL/assets/check-package-json.sh" \
   "$SKILL/assets/check-disciplines.sh" "$SKILL/assets/check-pii-channels.sh" \
   "$SKILL/assets/check-io-deadlines.sh" "$SKILL/assets/check-data-lifecycle.sh" scripts/
extract_fence "$DOC" '## Root `package.json`' | grep -q 'check-package-json.sh && bash scripts/check-disciplines.sh && bun run' \
  && pass "the root package.json fence runs the package.json and discipline gates first in pre-commit" \
  || fail "the root package.json fence does not run the package.json and discipline gates first in pre-commit (doc drift)"
# The fixture is not a git repo, so a throwaway one proves the staged mode here.
git init -q && git config user.name 'atelier-smoke' && git config user.email 'atelier@example.invalid' && git config gc.auto 0

echo "== reply gate (the Interaction section, a Claude Code Stop hook) =="
# Copied as the bootstrap does (nextjs-monorepo.md, the CI copy block); the proof runs the copied settings' own Stop
# command, so settings that pointed anywhere but the copied script fail here too. Red
# means exit 2 AND the rule's tag: python3 also exits 2 when it cannot open the script.
mkdir -p .claude && cp "$SKILL/assets/check-reply.py" scripts/check-reply.py && cp "$SKILL/assets/claude-settings.json" .claude/settings.json
STOP_CMD=$(python3 -c 'import json; print(json.load(open(".claude/settings.json"))["hooks"]["Stop"][0]["hooks"][0]["command"])')
stop_event() { python3 -c 'import json, sys; print(json.dumps({"hook_event_name": "Stop", "stop_hook_active": sys.argv[2] == "1", "last_assistant_message": sys.argv[1]}))' "$1" "$2"; }
gate_rc=0; stop_event '- **Deadline.** The adapter owns it now.' 0 | CLAUDE_PROJECT_DIR="$PWD" bash -c "$STOP_CMD" >"$LOG" 2>&1 || gate_rc=$?
if [ "$gate_rc" -eq 2 ] && grep -q 'bold-lead-in' "$LOG"; then pass "reply gate blocks a bold lead-in through the shipped settings (exit 2, its tag)"
else cat "$LOG"; fail "reply gate did not block a bold lead-in with exit 2 and its tag (exit $gate_rc)"; fi
gate_rc=0; stop_event 'The adapter owns the deadline now.' 0 | CLAUDE_PROJECT_DIR="$PWD" bash -c "$STOP_CMD" >"$LOG" 2>&1 || gate_rc=$?
if [ "$gate_rc" -eq 0 ]; then pass "reply gate passes a plain reply"; else cat "$LOG"; fail "reply gate blocked a plain reply (exit $gate_rc)"; fi
gate_rc=0; stop_event '- **Deadline.** The adapter owns it now.' 1 | CLAUDE_PROJECT_DIR="$PWD" bash -c "$STOP_CMD" >"$LOG" 2>&1 || gate_rc=$?
if [ "$gate_rc" -eq 0 ]; then pass "reply gate passes the restated reply (stop_hook_active: no loop)"; else cat "$LOG"; fail "reply gate blocked the restated reply (exit $gate_rc)"; fi
# Claude Code sends the event as raw UTF-8, which Windows Python read as cp1252 until 2026-10-09: an
# em dash or an emoji arrived as other characters and passed. This event carries both, unescaped.
gate_rc=0; python3 -c 'import json, sys; sys.stdout.buffer.write(json.dumps({"hook_event_name": "Stop", "stop_hook_active": False, "last_assistant_message": "The suite is green " + chr(0x2705) + " and the adapter " + chr(0x2014) + " owns it."}, ensure_ascii=False).encode("utf-8"))' | CLAUDE_PROJECT_DIR="$PWD" bash -c "$STOP_CMD" >"$LOG" 2>&1 || gate_rc=$?
if [ "$gate_rc" -eq 2 ] && grep -q 'em-dash' "$LOG" && grep -q 'emoji' "$LOG"; then pass "reply gate blocks an em dash and an emoji sent as raw UTF-8 (exit 2, both tags)"
else cat "$LOG"; fail "reply gate did not block an em dash and an emoji sent as raw UTF-8 with exit 2 and both tags (exit $gate_rc)"; fi
rm scripts/check-reply.py .claude/settings.json && rmdir .claude

echo "== branch and host watchdog (rule 38: no landed or day-old branch, main the default and protected, rebase-only) =="
# Copied as the bootstrap does (nextjs-monorepo.md, the CI copy block); each selftest plants each case and greps its tag.
cp "$SKILL/assets/check-branches.sh" "$SKILL/assets/check-commit-range.sh" \
  "$SKILL/assets/check-host.py" "$SKILL/assets/host-ruleset.json" scripts/ \
  && mkdir -p .github/workflows && cp "$SKILL/assets/branches.yml" .github/workflows/branches.yml
expect_ok "check-branches.sh selftest (landed by rebase and by squash, day-old, release/ kept, a fresh branch passes)" \
  bash scripts/check-branches.sh --selftest
expect_ok "branches.yml runs the copied watchdog" grep -q "bash scripts/check-branches.sh" .github/workflows/branches.yml
expect_ok "check-host.py selftest (the default branch, each rule, each merge setting, a setting GitHub hides, the opt-out, --apply, the gh calls)" \
  python3 scripts/check-host.py --selftest
expect_ok "branches.yml runs the copied host check on the copied ruleset" \
  grep -q "python3 scripts/check-host.py" .github/workflows/branches.yml
# The CI land job's script (2026-10-23): its selftest stubs gh and plants each refusal.
cp "$SKILL/assets/land-on-green.sh" scripts/
expect_ok "land-on-green.sh selftest (a green head lands; no open pull request or a draft skips; a failed, cancelled or running check and a head behind main refuse)" \
  bash scripts/land-on-green.sh --selftest
expect_ok "branches.yml hands the host check the copied ruleset" grep -q "RULESET: scripts/host-ruleset.json" .github/workflows/branches.yml
expect_ok "check-commit-range.sh selftest, its rule 38 cases included (a merge commit red, GitHub's synthetic merge stepped over)" \
  bash scripts/check-commit-range.sh --selftest
rm scripts/check-branches.sh scripts/check-commit-range.sh scripts/check-host.py scripts/host-ruleset.json \
  .github/workflows/branches.yml && rmdir .github/workflows .github
# Rules 27, 29, 30 (2026-09-10): the discipline wrapper is the second hook step; a personal
# identifier in a query string under src/lib is red, the wrapper names the rule.
printf 'export const s = async (u: { email: string }): Promise<Response> => fetch(`/search?email=${u.email}`);\n' > src/lib/leak.ts && git add src/lib/leak.ts
if bash scripts/check-disciplines.sh >"$LOG" 2>&1; then cat "$LOG"; fail "discipline wrapper accepted a personal-data query string (rule 27)"
elif grep -q 'rule 27' "$LOG"; then pass "discipline wrapper blocks a personal-data query string (rule 27)"
else cat "$LOG"; fail "discipline wrapper failed, but not on rule 27"; fi
git reset -q && rm src/lib/leak.ts
# 2026-12-21: an App Router handler lives in app/, beside src/, and the guards read src/ alone.
mkdir -p app/api/u
printf 'export const GET = (u: { email: string }): void => logger.info(`lookup ${u.email}`);\n' > app/api/u/route.ts && git add app/api/u/route.ts
if bash scripts/check-disciplines.sh >"$LOG" 2>&1; then cat "$LOG"; fail "discipline wrapper never read an app/ route handler (rule 27)"
elif grep -q 'rule 27' "$LOG"; then pass "discipline wrapper reads an app/ route handler (rule 27)"
else cat "$LOG"; fail "discipline wrapper failed on the app/ handler, but not on rule 27"; fi
git reset -q && rm -r app/api
mkdir -p app/api/u
for planted in '29|a fetch with no deadline|export const GET = async (): Promise<Response> => fetch("https://x.example/a");' \
               '30|a hard delete|export const DELETE = async (): Promise<unknown> => db.delete(users);'; do
  rule="${planted%%|*}"; rest="${planted#*|}"; what="${rest%%|*}"; code="${rest#*|}"
  printf '%s\n' "$code" > app/api/u/route.ts && git add app/api/u/route.ts
  if bash scripts/check-disciplines.sh >"$LOG" 2>&1; then cat "$LOG"; fail "discipline wrapper passed $what in an app/ route handler (rule $rule)"
  elif grep -q "rule $rule" "$LOG"; then pass "discipline wrapper blocks $what in an app/ route handler (rule $rule)"
  else cat "$LOG"; fail "discipline wrapper failed on $what, but not on rule $rule"; fi
  git reset -q && rm app/api/u/route.ts
done
# 2026-12-21: the client gateway lives in src/lib (nextjs-monorepo.md), which rule 29 never read.
printf 'export const getPlans = async (): Promise<Response> => fetch("/api/plans");\n' > src/lib/plans-gateway.ts && git add src/lib/plans-gateway.ts
if bash scripts/check-disciplines.sh >"$LOG" 2>&1; then cat "$LOG"; fail "discipline wrapper passed a src/lib gateway fetch with no deadline (rule 29)"
elif grep -q 'rule 29' "$LOG"; then pass "discipline wrapper blocks a src/lib gateway fetch with no deadline (rule 29)"
else cat "$LOG"; fail "discipline wrapper failed on the src/lib gateway, but not on rule 29"; fi
git reset -q && rm src/lib/plans-gateway.ts
# Rule 28, opt-in where owners exist (nextjs-monorepo.md): the guard reads an App Router handler.
cp "$SKILL/assets/check-isolation-tests.sh" scripts/
printf 'export const GET = (): Response => new Response(null);\n' > app/api/u/route.ts && git add app/api/u/route.ts
if bash scripts/check-isolation-tests.sh >"$LOG" 2>&1; then cat "$LOG"; fail "isolation guard passed an app/ route handler with no 404 test (rule 28)"
elif grep -q 'rule 28' "$LOG"; then pass "isolation guard blocks an app/ route handler with no 404 test (rule 28)"
else cat "$LOG"; fail "isolation guard failed on the app/ handler, but not on rule 28"; fi
printf "test('another owner gets 404', () => { expect(404).toBe(404); });\n" > app/api/u/route.test.ts && git add app/api/u/route.test.ts
expect_ok "isolation guard passes the handler with its 404 test (rule 28)" bash scripts/check-isolation-tests.sh
git reset -q && rm app/api/u/route.ts app/api/u/route.test.ts scripts/check-isolation-tests.sh
rm -r app/api

# The CI workflow (2026-09-08; before, this variant shipped none). Actions do not run
# here: the asset is copied as the CI section says and its gates are checked as text;
# scripts/check-workflow-assets.sh proves in the skill repo that every script it calls
# ships and that the bootstrap copies it.
mkdir -p .github/workflows
cp "$SKILL/assets/gitattributes" .gitattributes
expect_ok "the shipped .gitattributes keeps a checkout LF under core.autocrlf=true (CRLF without it)" \
  bash "$REPO_ROOT/scripts/smoke-eol-checkout.sh" .gitattributes
cp "$SKILL/assets/ci-next.yml" .github/workflows/ci.yml
expect_ok "ci-next.yml re-checks the commit messages with commitlint over the range" bash -c 'grep -q "check-commit-messages.sh" .github/workflows/ci.yml && grep -q "commitlint --edit" .github/workflows/ci.yml'
expect_ok "ci-next.yml runs the commit-size range gate and gate 2" bash -c 'grep -q "check-commit-range.sh" .github/workflows/ci.yml && grep -q "check-package-json.sh" .github/workflows/ci.yml'
expect_ok "ci-next.yml installs on a frozen lockfile and runs test, lint, typecheck, build for every workspace" bash -c 'grep -q "bun install --frozen-lockfile" .github/workflows/ci.yml && grep -q "filter .\*. test" .github/workflows/ci.yml && grep -q "filter .\*. build" .github/workflows/ci.yml'
expect_ok "ci-next.yml enforces the bundle budget on each package" grep -q "check-bundle-size.sh" .github/workflows/ci.yml
# The commit-message step: its inline range fell back to HEAD~1, which a root commit lacks, so the
# first push of every new repository failed CI (the 2026-12-13 report); it now hands commitlint to
# check-commit-messages.sh, the Bun variant's range path. Run the step's own text on a push with a
# stub bunx that holds commitlint's place: it logs each message it is given and rejects one with
# no Conventional type.
commit_step_on_push() { # $1 workflow, $2 commits ("ok" or "bad" per commit), $3 "zero" or "first" before SHA
  local d step before rc=0 c n=0
  d=$(mktemp -d "${TMPDIR:-/tmp}/atelier-commit-step.XXXXXX")
  step=$(awk '/- name: commit messages/{f=1; next} f && /- name:/{exit} f && !/run: \|/' "$1" | sed 's/^          //')
  mkdir -p "$d/bin" "$d/repo/scripts"
  cp "$SKILL/assets/check-commit-messages.sh" "$d/repo/scripts/"
  cat > "$d/bin/bunx" <<STUB
#!/usr/bin/env bash
while [ \$# -gt 0 ]; do [ "\$1" = --edit ] && msg="\$2"; shift; done
head -1 "\$msg" >> "$d/seen"
head -1 "\$msg" | grep -qE '^[a-z]+(\([^)]+\))?!?: ' || { echo "subject may not be empty, type may not be empty" >&2; exit 1; }
STUB
  chmod +x "$d/bin/bunx"
  (cd "$d/repo" && git init -q . && git config user.email t@e.st && git config user.name t) || rc=1
  for c in $2; do
    n=$((n + 1))
    if [ "$c" = ok ]; then git -C "$d/repo" commit -q --allow-empty -m "chore: commit $n"
    else git -C "$d/repo" commit -q --allow-empty -m "commit $n without a type"; fi
  done
  before=0000000000000000000000000000000000000000
  [ "$3" = first ] && before=$(git -C "$d/repo" rev-list --max-parents=0 HEAD)
  (cd "$d/repo" && env -u GITHUB_BASE_REF GITHUB_EVENT_NAME=push GITHUB_EVENT_BEFORE="$before" \
    PATH="$d/bin:$PATH" bash -e -c "$step" </dev/null >/dev/null 2>&1) || rc=1
  SEEN=$(cat "$d/seen" 2>/dev/null || true)
  rm -rf "$d"; return "$rc"
}
root_commit_linted() { commit_step_on_push "$1" ok zero && [ "$SEEN" = "chore: commit 1" ]; }
pushed_range_linted() { commit_step_on_push "$1" "ok ok ok" first && [ "$SEEN" = "$(printf 'chore: commit 3\nchore: commit 2')" ]; }
expect_ok "ci-next.yml lints the root commit's message on a new repository's first push" root_commit_linted .github/workflows/ci.yml
expect_ok "ci-next.yml lints every commit the push added, through check-commit-messages.sh" pushed_range_linted .github/workflows/ci.yml
expect_err "ci-next.yml fails a pushed commit with no Conventional type" commit_step_on_push .github/workflows/ci.yml "ok bad" first
# The bundle step skipped a missing export and passed with nothing checked, so a root package or
# a build that wrote no out/ went unbudgeted (O1 of the 2026-12-13 report). Run the step's own
# text with a stub check-bundle-size.sh: red with nothing built, green on the client chunks, which a
# server build writes too (2026-12-22: the step read packages/*/out, so a server package failed).
bundle_step_with() { # $1 workflow, $2 = the folder the build wrote, if any
  local d step rc=0
  d=$(mktemp -d "${TMPDIR:-/tmp}/atelier-bundle-step.XXXXXX")
  step=$(awk '/- name: bundle budget per package/{f=1; next} f && /- name:/{exit} f && !/run: \|/' "$1" | sed 's/^          //')
  mkdir -p "$d/scripts" "$d/packages/app"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$d/scripts/check-bundle-size.sh"
  [ -n "$2" ] && mkdir -p "$d/$2"
  (cd "$d" && bash -e -c "$step" </dev/null) || rc=$?
  rm -rf "$d"; return "$rc"
}
expect_err "ci-next.yml fails the bundle budget when nothing was checked" bundle_step_with .github/workflows/ci.yml ""
expect_ok "ci-next.yml passes the bundle budget on a package with client chunks" bundle_step_with .github/workflows/ci.yml packages/app/.next/static/chunks
expect_ok "ci-next.yml passes the bundle budget on an app at the repository root" bundle_step_with .github/workflows/ci.yml .next/static/chunks

cat > app/globals.css <<'EOF'
@import 'tailwindcss';

@theme {
  --color-up: oklch(0.72 0.19 145);
  --color-down: oklch(0.63 0.24 27);
  --color-flat: oklch(0.55 0.02 260);
}
EOF

cat > app/layout.tsx <<'EOF'
import type { ReactNode } from 'react';
import './globals.css';

export const metadata = { title: 'Atelier Next Smoke' };

const RootLayout = ({ children }: { readonly children: ReactNode }): ReactNode => (
  <html lang="en">
    <body>{children}</body>
  </html>
);

export default RootLayout;
EOF

cat > app/page.tsx <<'EOF'
import type { ReactNode } from 'react';
import { HomeShell } from '@/src/page/home-shell.tsx';

const Page = (): ReactNode => <HomeShell />;

export default Page;
EOF

# --- design system: props-only, styling sealed inside ---
cat > src/components/atoms/badge.tsx <<'EOF'
import type { ReactNode } from 'react';

export type Tone = 'up' | 'down' | 'flat';
export type BadgeProps = { readonly label: string; readonly tone: Tone };

const toneClass: Record<Tone, string> = {
  up: 'bg-up/15 text-up',
  down: 'bg-down/15 text-down',
  flat: 'bg-flat/15 text-flat',
};

export const Badge = ({ label, tone }: BadgeProps): ReactNode => (
  <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-xs font-medium ${toneClass[tone]}`}>{label}</span>
);
EOF

cat > src/components/molecules/stat-card.tsx <<'EOF'
import type { ReactNode } from 'react';
import { Badge } from '../atoms/badge.tsx';
import type { Tone } from '../atoms/badge.tsx';

export type StatCardProps = { readonly title: string; readonly value: string; readonly delta: string; readonly tone: Tone };

export const StatCard = ({ title, value, delta, tone }: StatCardProps): ReactNode => (
  <article className="flex flex-col gap-1 rounded-xl border border-flat/20 p-4">
    <h3 className="text-sm text-flat">{title}</h3>
    <p className="text-2xl font-semibold tabular-nums">{value}</p>
    <Badge label={delta} tone={tone} />
  </article>
);
EOF

cat > src/components/organisms/stats-panel.tsx <<'EOF'
import type { ReactNode } from 'react';
import { StatCard } from '../molecules/stat-card.tsx';
import type { StatCardProps } from '../molecules/stat-card.tsx';

export type StatsPanelProps = { readonly heading: string; readonly stats: ReadonlyArray<StatCardProps & { readonly key: string }> };

export const StatsPanel = ({ heading, stats }: StatsPanelProps): ReactNode => (
  <section className="mx-auto flex max-w-3xl flex-col gap-4 px-6 py-12">
    <h2 className="text-lg font-bold">{heading}</h2>
    <div className="grid grid-cols-1 gap-4 sm:grid-cols-3">
      {stats.map((stat) => (
        <StatCard key={stat.key} title={stat.title} value={stat.value} delta={stat.delta} tone={stat.tone} />
      ))}
    </div>
  </section>
);
EOF

# --- src/lib logic: test-driven, pure ---
cat > src/lib/format-percent.ts <<'EOF'
export type Direction = 'up' | 'down' | 'flat';
export type FormattedDelta = { readonly text: string; readonly direction: Direction };

export const formatPercent = (ratio: number): FormattedDelta => {
  const rounded = Math.round(ratio * 1000) / 10;
  if (rounded > 0) return { text: `+${rounded}%`, direction: 'up' };
  if (rounded < 0) return { text: `${rounded}%`, direction: 'down' };
  return { text: '0%', direction: 'flat' };
};
EOF

cat > src/lib/format-percent.test.ts <<'EOF'
import { describe, expect, test } from 'bun:test';
import { formatPercent } from './format-percent.ts';

describe('formatting a growth ratio for display', () => {
  test('a positive ratio reads as an up delta with a plus sign', () => {
    expect(formatPercent(0.125)).toEqual({ text: '+12.5%', direction: 'up' });
  });
  test('a negative ratio keeps its sign and reads as down', () => {
    expect(formatPercent(-0.031)).toEqual({ text: '-3.1%', direction: 'down' });
  });
  test('a flat ratio reads as zero', () => {
    expect(formatPercent(0)).toEqual({ text: '0%', direction: 'flat' });
  });
});
EOF

# --- page shell: owns data, no styling ---
cat > src/page/home-shell.tsx <<'EOF'
import type { ReactNode } from 'react';
import { StatsPanel } from '@/src/components/organisms/stats-panel.tsx';
import { formatPercent } from '@/src/lib/format-percent.ts';

const RAW_STATS = [
  { key: 'revenue', title: 'Revenue', value: '€1.28M', ratio: 0.125 },
  { key: 'churn', title: 'Churn', value: '2.1%', ratio: -0.031 },
  { key: 'nps', title: 'NPS', value: '52', ratio: 0 },
] as const;

export const HomeShell = (): ReactNode => {
  const stats = RAW_STATS.map((raw) => {
    const delta = formatPercent(raw.ratio);
    return { key: raw.key, title: raw.title, value: raw.value, delta: delta.text, tone: delta.direction };
  });
  return (
    <main>
      <StatsPanel heading="This quarter" stats={stats} />
    </main>
  );
};
EOF

echo "== install current Next.js toolchain =="
expect_ok "bun install" bun install

echo "== positive path: a conforming package passes every gate =="
expect_ok "bun test --randomize (src/lib TDD gate, rule 36)" bun test --randomize

# Rule 36 in this variant: the same order-dependent three-step chain, under src/lib.
cat > src/lib/order-dependent.test.ts <<'EOF'
import { expect, test } from 'bun:test';

let step = 0;
test('a first', () => {
  step += 1;
  expect(step).toBe(1);
});
test('b second', () => {
  step += 1;
  expect(step).toBe(2);
});
test('c third', () => {
  step += 1;
  expect(step).toBe(3);
});
EOF
expect_ok "an order-dependent chain passes in declaration order" bun test src/lib/order-dependent.test.ts
expect_ok "random order exposes the chain under at least one of eight seeds (rule 36)" \
  bash -c 'for s in 1 2 3 4 5 6 7 8; do bun test --randomize --seed=$s src/lib/order-dependent.test.ts >/dev/null 2>&1 || exit 0; done; exit 1'
rm src/lib/order-dependent.test.ts
expect_ok "eslint (design system + shell clean)" bun run lint

# Rules 1, 7 and 18 as lint in this variant's config (2026-09-08).
# One ESLint run judges every planted file (judge_plants, below), 2026-12-24: a run per plant was most
# of this test's time. A plant is red for its own reason: ITS file must carry a finding whose rule or
# message holds the tag, so neither a formatting slip nor a neighbour passes as proof.
PLANTS="$FX.plants"; : > "$PLANTS"
ban_red() { # $1 description, $2 path, $3 the words a finding must carry, $4 how many findings (default 1); stdin the file body
  cat > "$2"
  printf '%s\t%s\t%s\t%s\n' "$2" "${4:-1}" "$3" "$1" >> "$PLANTS"
}
ban_green() { # $1 description, $2 path: this file must carry no finding at all; stdin the file body
  cat > "$2"
  printf '%s\t0\t\t%s\n' "$2" "$1" >> "$PLANTS"
}
judge_plants() {
  bunx eslint --max-warnings=0 --format json > "$FX.json" 2>"$LOG" && fail "eslint passed a tree full of violations"
  python3 - "$FX.json" "$PLANTS" "$FX" <<'PYEOF3' >"$LOG.plants" 2>&1 || FAILURES=$((FAILURES + 1))
import json, os, sys
root = os.path.realpath(sys.argv[3])
found = {os.path.relpath(os.path.realpath(f['filePath']), root).replace(os.sep, '/'): f['messages'] for f in json.load(open(sys.argv[1], encoding='utf-8'))}
bad = 0
for line in open(sys.argv[2], encoding='utf-8'):
    path, least, words, label = line.rstrip('\n').split('\t')
    seen = [f"{m['ruleId']} {m['message']}" for m in found.get(path, [])]
    hits = [text for text in seen if words in text]
    ok = path in found and (len(hits) >= int(least) if int(least) else not seen)
    bad += not ok
    print(f"  {'ok:  ' if ok else 'FAIL:'} {label}" + ('' if ok else f" (wanted {least} x '{words}' in {path}, got {[text[:110] for text in seen]})"))
sys.exit(1 if bad else 0)
PYEOF3
  cat "$LOG.plants"
  while IFS=$'\t' read -r path _; do rm -f "$path"; done < "$PLANTS"
  rm -f "$FX.json" "$LOG.plants" "$PLANTS"
}
# Rule 35 in this variant's config: ten guards are complexity 11 (red), nine
# are complexity 10 (green), pinning the boundary.
guards() { echo 'export const score = (v: Record<string, number>): number => {'; local i=1; while [ "$i" -le "$1" ]; do echo "  if (v.k$i > $i) return $i;"; i=$((i + 1)); done; echo '  return 0;'; echo '};'; }
ban_red "complexity gate rejects a function of cyclomatic complexity 11 (rule 35)" src/lib/branchy.ts "complexity " < <(guards 10)
ban_green "complexity gate accepts complexity 10, the cap itself" src/lib/at-the-cap.ts < <(guards 9)
ban_red "style ban rejects a class (rule 1)" src/lib/classy.ts "hard rule 1;" <<'EOF'
export class Classy {
  greet(): string {
    return 'no';
  }
}
EOF
ban_red "style ban rejects an inline type specifier (rule 7)" src/lib/inline-type.ts "hard rule 7)" <<'EOF'
import { type FormattedDelta, formatPercent } from './format-percent.ts';

export const shout = (ratio: number): FormattedDelta => formatPercent(ratio);
EOF
ban_red "style ban rejects a curried arrow chain (rule 18)" src/lib/curried.ts "hard rule 18," <<'EOF'
export const add =
  (a: number): ((b: number) => number) =>
  (b: number): number =>
    a + b;
EOF
# Rule 13, never seen red before 2026-09-08: the base block bans the import in any
# test file, and the design-system block re-declares it (ESLint replaces a rule's
# options per block), so a component importing `mock` proves the copy survived.
ban_red "mock ban rejects import { mock } from bun:test in a test file (rule 13)" src/lib/mocky.test.ts "hard rule 13)" <<'EOF'
import { expect, mock, test } from 'bun:test';

test('a mocked call', () => {
  expect(mock(() => 1)()).toBe(1);
});
EOF
ban_red "the design-system block still carries the mock ban (rule 13, replace-not-merge)" src/components/atoms/mocky.tsx "hard rule 13)" <<'EOF'
import { mock } from 'bun:test';

export const fake = mock(() => 1);
EOF
# spyOn and a call-recording assertion passed until 2026-09-27: the ban named only `mock`.
ban_red "mock ban rejects spyOn from bun:test (rule 13)" src/lib/spied.test.ts "hard rule 13)" <<'EOF'
import { expect, spyOn, test } from 'bun:test';

const store = { save: (value: string): string => value };

test('a spied call', () => {
  const spy = spyOn(store, 'save');
  store.save('x');
  expect(spy).not.toBeNull();
});
EOF
ban_red "a call-recording assertion is rejected whatever built the spy (rule 13)" src/lib/recorded.test.ts "hard rule 13," <<'EOF'
import { expect, test } from 'bun:test';

const recorder = { calls: 0 };

test('a recorded call', () => {
  expect(recorder).toHaveBeenCalledWith('x');
});
EOF
# Rule 15 in this variant's config: directives inert and reported, every @ts- form and the
# other tools' markers rejected (2026-09-08).
ban_red "eslint-disable-next-line is inert and reported (rule 15)" src/lib/loud.ts "noInlineConfig" <<'EOF'
export const shout = (s: string): void => {
  // eslint-disable-next-line no-console
  console.log(s);
};
EOF
ban_red "a described @ts-expect-error is rejected (rule 15)" src/lib/coerced.ts "@ts-expect-error" <<'EOF'
export const n = (): number => {
  // @ts-expect-error: the value is a number at runtime, trust me
  const x: number = '1';
  return x;
};
EOF
ban_red "prettier-ignore is rejected (rule 15)" src/lib/unformatted.ts "'prettier-ignore'" <<'EOF'
// prettier-ignore
export const table = [1,2,3,   4];
EOF
ban_red "a gitleaks:allow comment is rejected (rule 15)" src/lib/allowed.ts "'gitleaks:allow'" <<'EOF'
export const endpoint = 'https://svc.test'; // gitleaks:allow
EOF
# unicorn's recommended set is on since 2026-09-27, as in the Bun config; throw-new-error is
# unicorn's alone and stable across its majors, so its tag is the proof.
ban_red "unicorn's recommended set is on (throw-new-error)" src/lib/bare-throw.ts "unicorn/throw-new-error" <<'EOF'
export const fail = (reason: string): never => {
  throw Error(reason);
};
EOF

# Rule 37 in this variant (2026-09-09): the design system's own layers point upward (an
# atom never imports a molecule, a molecule never an organism, atomic-design.md) and the
# server archetype's src/{domain,use-cases,infra,presenter,composition} zones mirror the
# Bun config. A zone REPLACES the design-system block's no-restricted-imports for its
# files, so the atom fixtures for rule 21 (bad-widget, below) and rule 13 (mocky, above)
# double as proof that the atoms zone still carries both bans.
ban_red "an atom importing a molecule is rejected (rule 37)" src/components/atoms/needy.tsx "hard rule 37," <<'EOF'
import type { ReactNode } from 'react';
import { StatCard } from '../molecules/stat-card.tsx';

export const Needy = (): ReactNode => <StatCard title="t" value="v" delta="d" tone="flat" />;
EOF
ban_red "a molecule importing an organism is rejected (rule 37)" src/components/molecules/upside-down.tsx "hard rule 37," <<'EOF'
import type { ReactNode } from 'react';
import { StatsPanel } from '../organisms/stats-panel.tsx';

export const UpsideDown = (): ReactNode => <StatsPanel heading="h" stats={[]} />;
EOF
mkdir -p src/domain
ban_red "a domain file importing infra is rejected (rule 37, server archetype)" src/domain/leaky.ts "hard rule 37," <<'EOF'
import { createWinstonLogger } from '../infra/logger.ts';

export const leak = (): unknown => createWinstonLogger('info');
EOF
# Rule 20 in this variant (2026-09-19): fs is banned in the domain and use-cases zones only.
ban_red "a domain file importing node:fs is rejected (rule 20, server sub-variant)" src/domain/reads-disk.ts "hard rule 20," <<'EOF'
import { readFileSync } from 'node:fs';

export const read = (p: string): string => readFileSync(p, 'utf8');
EOF
ban_green "src/lib may still import node:fs: the rule-20 ban is scoped to the server layers" src/lib/read-data.ts <<'EOF'
import { readFileSync } from 'node:fs';

export const readData = (p: string): string => readFileSync(p, 'utf8');
EOF
echo "== negative path: rule 21, the design-system block rejects app knowledge in a component =="
ban_red "rule 21 caught (a hook, a next import, use client, an app-code import)" src/components/atoms/bad-widget.tsx "hard rule 21" 4 <<'EOF'
'use client';
import { useState } from 'react';
import Link from 'next/link';
import type { ReactNode } from 'react';
import { formatPercent } from '../../lib/format-percent.ts';

export const BadWidget = (): ReactNode => {
  const [open, setOpen] = useState(false);
  const delta = formatPercent(0.1);
  return <Link href="/" onClick={() => setOpen(!open)}>{delta.text} {open ? 'x' : 'o'}</Link>;
};
EOF
# The member form and React 19's use() are hooks too; the bare-name selector missed
# both until 2026-09-27.
ban_red "rule 21 catches React.useState and use()" src/components/atoms/member-hooks.tsx "No hooks inside the design system" 2 <<'EOF'
import * as React from 'react';
import { use } from 'react';
import type { ReactNode } from 'react';

export const MemberHooks = ({ label }: { label: Promise<string> }): ReactNode => {
  const [open] = React.useState(false);
  const text = use(label);
  return <span>{open ? text : ''}</span>;
};
EOF
# Fetching, the environment and translation (2026-12-22): rule 21 named all three and linted none.
ban_red "rule 21 rejects a fetch in a component" src/components/atoms/fetching.tsx "No fetching inside" <<'EOF'
export const refresh = (): Promise<Response> => fetch('/api/plans');
EOF
ban_red "rule 21 rejects window.fetch in a component" src/components/atoms/window-fetching.tsx "No fetching inside" <<'EOF'
export const refresh = (): Promise<Response> => window.fetch('/api/plans');
EOF
ban_red "rule 21 rejects process.env in a component" src/components/atoms/env-reader.tsx "No environment reads" <<'EOF'
export const mode = (): string | undefined => process.env.NODE_ENV;
EOF
ban_red "rule 21 rejects an i18n library in a component, atoms zone included" src/components/atoms/translated.tsx "No translation lookup" <<'EOF'
import { createTranslator } from 'next-intl';

export const translate = createTranslator;
EOF

echo "== negative path: rule 22, a class/style attribute outside the design system is rejected =="
ban_red "rule 22 caught (className and style outside src/components/**)" app/_bad.tsx "hard rule 22" 2 <<'EOF'
import type { ReactNode } from 'react';
const Bad = (): ReactNode => <div className="flex bg-red-500 p-8" style={{ color: 'red' }}>x</div>;
export default Bad;
EOF

echo "== negative path: rule 17.6, the design-system a11y rules reject an inaccessible component =="
# The flagship: a clickable div (no role, no keyboard path) plus an image with no alt.
# next/core-web-vitals' jsx-a11y subset does not error on the clickable div; the explicit
# design-system rules do. Proves a11y is machine-enforced, not just doctrine.
ban_red "rule 17.6 caught (a clickable div, a missing alt)" src/components/atoms/inaccessible.tsx "jsx-a11y/" 2 <<'EOF'
import type { ReactNode } from 'react';

export type InaccessibleProps = { readonly onActivate: () => void; readonly src: string };

export const Inaccessible = ({ onActivate, src }: InaccessibleProps): ReactNode => (
  <div className="cursor-pointer" onClick={onActivate}>
    <img src={src} />
  </div>
);
EOF
judge_plants
rmdir src/domain

echo "== manifest, types and build =="
# Rules 5 and 19 in this variant (2026-09-08): before, no Next repo ran the package.json
# gate at all. The fixture's own manifest is green; a "latest" dependency and a script
# calling node are red; the manifest is restored after each.
expect_ok "package.json gate accepts the fixture's manifest (rules 5, 19)" bash scripts/check-package-json.sh
cp package.json package.json.orig
python3 - <<'PYEOF2'
import json
p = json.load(open('package.json')); p['dependencies']['left-pad'] = 'latest'
json.dump(p, open('package.json', 'w'), indent=2)
PYEOF2
expect_err "package.json gate rejects \"latest\" (rule 19)" bash scripts/check-package-json.sh
cp package.json.orig package.json
python3 - <<'PYEOF2'
import json
p = json.load(open('package.json')); p['scripts']['dev'] = 'node server.js'
json.dump(p, open('package.json', 'w'), indent=2)
PYEOF2
expect_err "package.json gate rejects a script calling node (rule 5)" bash scripts/check-package-json.sh
mv package.json.orig package.json
expect_ok "tsc --noEmit" bun run typecheck
expect_ok "next build (static export)" env NODE_ENV=production bun run build

echo "== rule 17.7: the bundle-weight budget passes under budget and fails over, on the real export =="
expect_ok "bundle budget passes under a generous ceiling" \
  env BUDGET_KB=2000 bash "$SKILL/assets/check-bundle-size.sh" out
expect_err "bundle budget fails when over the ceiling" \
  env BUDGET_KB=0 bash "$SKILL/assets/check-bundle-size.sh" out

echo "== the documented workspace: the root package.json, a static package and a server package =="
# Every check above runs on a flat fixture; a real repository holds packages/<app> (2026-12-22). The
# root manifest is the reference's own, and the packages reuse the flat fixture's extracted configs.
WS="$(mktemp -d "${TMPDIR:-/tmp}/atelier-next-ws.XXXXXX")"
mkdir -p "$WS/packages/01-site" "$WS/packages/02-api" "$WS/scripts"
for pkg in 01-site 02-api; do
  cp -R app src tsconfig.json eslint.config.mjs postcss.config.mjs next.config.ts package.json "$WS/packages/$pkg/"
done
cp .gitignore .gitattributes "$WS/"
for gate in check-package-json check-disciplines check-pii-channels check-io-deadlines check-data-lifecycle check-docs check-bundle-size; do
  cp "$SKILL/assets/$gate.sh" "$WS/scripts/"
done
mkdir -p "$WS/packages/01-site/src/lib/utils"
extract_fence "$DOC" '## Root `package.json`' > "$WS/package.json"
extract_fence "$DOC" '## `commitlint.config.mjs`' > "$WS/commitlint.config.mjs"
extract_fence "$DOC" '## Winston logger' > "$WS/packages/01-site/src/lib/utils/logger.ts"
python3 - "$WS" <<'PYEOF2'
import json, pathlib, sys
ws = pathlib.Path(sys.argv[1]) / 'packages'
site = json.loads((ws / '01-site/package.json').read_text())
site['name'] = 'site'
site['dependencies']['winston'] = '^3.19.0'
(ws / '01-site/package.json').write_bytes((json.dumps(site, indent=2) + '\n').encode())  # bytes: text mode writes CRLF on Windows
# the server deltas (nextjs-monorepo.md, Deltas to the skeleton)
api = json.loads((ws / '02-api/package.json').read_text())
api['name'] = 'api'
api['dependencies']['winston'] = '^3.19.0'
api['scripts']['build'] = 'bun next build'
del api['devDependencies']['rimraf']
(ws / '02-api/package.json').write_bytes((json.dumps(api, indent=2) + '\n').encode())
config = (ws / '02-api/next.config.ts').read_text()
for gone in ("  output: 'export',\n", "  images: {\n    unoptimized: true, // required for static export\n  },\n"):
    assert gone in config, gone
    config = config.replace(gone, '')
(ws / '02-api/next.config.ts').write_bytes(config.encode())
PYEOF2
cd "$WS"
cat > packages/01-site/src/lib/utils/logger.test.ts <<'EOF'
import { expect, test } from 'bun:test';
import { Writable } from 'node:stream';
import winston from 'winston';
import logger from './logger.ts';

test('a personal field never reaches a transport, at any depth', async () => {
  const lines: string[] = [];
  const sink = new Writable({
    write: (chunk, _encoding, done) => {
      lines.push(String(chunk));
      done();
    },
  });
  logger.add(new winston.transports.Stream({ stream: sink, format: winston.format.json() }));
  logger.info('signup', { userEmail: 'ada@example.test', body: { password: 'hunter2', plan: 'pro' } });
  await Bun.sleep(10);
  const written = lines.join('');
  expect(written).toContain('"plan":"pro"');
  expect(written).not.toContain('ada@example.test');
  expect(written).not.toContain('hunter2');
});
EOF
mkdir -p packages/02-api/src/domain "packages/02-api/app/api/plans/[id]"
cat > packages/02-api/src/domain/plan-id.ts <<'EOF'
export type PlanId = string & { readonly __brand: 'PlanId' };
export type ParsedPlanId = { readonly ok: true; readonly value: PlanId } | { readonly ok: false; readonly error: string };

export const parsePlanId = (raw: string): ParsedPlanId => {
  if (!/^plan-\d+$/.test(raw)) return { ok: false, error: 'a plan id reads plan-<number>' };
  return { ok: true, value: raw as PlanId };
};
EOF
cat > "packages/02-api/app/api/plans/[id]/route.ts" <<'EOF'
import type { NextRequest } from 'next/server';
import { parsePlanId } from '@/src/domain/plan-id.ts';

export const dynamic = 'force-dynamic';

export const GET = async (_req: NextRequest, { params }: { params: Promise<{ id: string }> }): Promise<Response> => {
  const { id } = await params;
  const parsed = parsePlanId(id);
  if (!parsed.ok) return Response.json({ error: parsed.error }, { status: 400 });
  return Response.json({ id: parsed.value });
};
EOF
# The server app takes the logger port, not the client module: the adapter, its test and formatError
# are the shipped files. The port and the fake are files in the standalone skill, printed in the main one.
API="$WS/packages/02-api/src"
mkdir -p "$API/use-cases/ports" "$API/infra" "$API/test-helpers" "$API/domain/utilities"
cp "$SKILL"/assets/logger.ts "$SKILL"/assets/logger.test.ts "$API/infra/"
cp "$SKILL"/assets/format-error.ts "$SKILL"/assets/format-error.test.ts "$API/domain/utilities/"
if [ -f "$SKILL/assets/logger-port.ts" ]; then
  cp "$SKILL/assets/logger-port.ts" "$API/use-cases/ports/logger.ts"
  cp "$SKILL/assets/logger-fake.ts" "$API/test-helpers/logger-fake.ts"
else
  LOGGER_DOC="$SKILL/references/bun-typescript.md"
  fence_of() { awk -v p="// $1:" '/^```/ { if (on) exit; next } index($0, p) == 1 { on = 1 } on { print }' "$LOGGER_DOC"; }
  fence_of src/use-cases/ports/logger.ts > "$API/use-cases/ports/logger.ts"
  fence_of src/test-helpers/logger-fake.ts > "$API/test-helpers/logger-fake.ts"
fi
cat > "$API/use-cases/close-plan.ts" <<'EOF'
import type { PlanId } from '../domain/plan-id.ts';
import type { Logger } from './ports/logger.ts';

export const createClosePlan = (deps: { readonly logger: Logger }) => (id: PlanId) => {
  deps.logger.info('plan.closed', { planId: id });
};
EOF
cat > "$API/use-cases/close-plan.test.ts" <<'EOF'
import { expect, test } from 'bun:test';
import { parsePlanId } from '../domain/plan-id.ts';
import { createLoggerFake } from '../test-helpers/logger-fake.ts';
import { createClosePlan } from './close-plan.ts';

test('closing a plan leaves a trace with its id', () => {
  const logger = createLoggerFake();
  const parsed = parsePlanId('plan-7');
  if (parsed.ok) createClosePlan({ logger })(parsed.value);
  expect(logger.calls).toMatchObject([{ level: 'info', event: 'plan.closed', meta: { planId: 'plan-7' } }]);
});
EOF
printf '# ws\n\n## Verify\n\n```bash\nbun run --filter site typecheck\n```\n' > README.md
git init -q && git config user.name 'atelier-smoke' && git config user.email 'atelier@example.invalid' && git config gc.auto 0
expect_ok "workspace: bun install" bun install
expect_ok "workspace: bun run prepare installs the documented hooks" bash -c 'bun run prepare && test -f .git/hooks/pre-commit && test -f .git/hooks/commit-msg'
expect_ok "workspace: every package tests, the logger's redaction included (rule 27)" bun run --filter '*' test
expect_ok "workspace: every package lints" bun run --filter '*' lint
expect_ok "workspace: every package typechecks" bun run --filter '*' typecheck
expect_ok "workspace: the static export and the server app build" env NODE_ENV=production bun run --filter '*' build
expect_ok "workspace: the server package builds its route and exports nothing" bash -c 'test -d packages/02-api/.next/server/app/api/plans && test ! -d packages/02-api/out'
ws_bundle_step() { # the CI step's own text over the real builds, $1 the budget
  local step
  step=$(awk '/- name: bundle budget per package/{f=1; next} f && /- name:/{exit} f && !/run: \|/' "$SKILL/assets/ci-next.yml" | sed 's/^          //')
  BUDGET_KB="$1" bash -e -c "$step" >"$LOG.bundle" 2>&1
}
if ws_bundle_step 2000 && [ "$(grep -c 'within budget' "$LOG.bundle")" -eq 2 ]; then pass "workspace: the CI bundle step budgets both packages"
else cat "$LOG.bundle"; fail "workspace: the CI bundle step did not budget both packages"; fi
if ws_bundle_step 0; then cat "$LOG.bundle"; fail "workspace: the CI bundle step passed a budget of 0"
elif grep -q 'OVER BUDGET' "$LOG.bundle"; then pass "workspace: the CI bundle step fails over budget"
else cat "$LOG.bundle"; fail "workspace: the CI bundle step failed, but not on the budget"; fi
expect_ok "workspace: docs-check runs bun run --filter <package> <script>" bash scripts/check-docs.sh
docs_red() { # $1 desc, $2 the Verify line, $3 the reason it must give
  printf '# ws\n\n## Verify\n\n```bash\n%s\n```\n' "$2" > bad.md
  if bash scripts/check-docs.sh bad.md >"$LOG" 2>&1; then cat "$LOG"; fail "$1 (expected non-zero exit)"
  elif grep -q "$3" "$LOG"; then pass "$1"
  else cat "$LOG"; fail "$1 (failed, but not on its own reason)"; fi
  rm bad.md
}
docs_red "workspace: docs-check refuses a script the package lacks" "bun run --filter site deploy" "no workspace package 'site' defines a script 'deploy'"
docs_red "workspace: docs-check refuses a package that does not exist" "bun run --filter ghost test" "no workspace package 'ghost' defines a script 'test'"
git add -A
expect_ok "workspace: a clean commit lands through the hooks" git commit -q -m "feat: a site and an api"
if git commit -q --allow-empty -m "no type here" >"$LOG" 2>&1; then cat "$LOG"; fail "workspace: commit-msg accepted a header with no type"
elif grep -q 'type-empty' "$LOG"; then pass "workspace: commit-msg rejects a header with no type"
else cat "$LOG"; fail "workspace: the commit failed, but not on its header"; fi
# The hook named one package until 2026-12-22, so a second one's red test was committed.
printf "import { expect, test } from 'bun:test';\n\ntest('the second package is red', () => {\n  expect(1).toBe(2);\n});\n" > packages/02-api/src/lib/red.test.ts && git add -A
if git commit -q -m "feat: a red test in the second package" >"$LOG" 2>&1; then cat "$LOG"; fail "workspace: the hook committed a red test in the second package"
elif grep -q 'the second package is red' "$LOG"; then pass "workspace: the hook tests every package, not one"
else cat "$LOG"; fail "workspace: the hook failed, but not on the red test"; fi
cd "$FX"

echo
if [ "$FAILURES" -gt 0 ]; then
  echo "next-smoke-test: $FAILURES check(s) FAILED"
  exit 1
fi
echo "next-smoke-test: all checks passed"
exit 0
