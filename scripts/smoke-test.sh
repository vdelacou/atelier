#!/usr/bin/env bash
#
# End-to-end smoke test of the atelier skill's shipped assets.
#
# Scaffolds a throwaway Bun repo by copying the assets the Bootstrap checklist
# of references/bun-typescript.md names, verbatim, extracts the canonical
# tsconfig.json and eslint.config.js from
# references/bun-typescript.md (so doc drift fails CI, not just asset drift),
# installs the current toolchain UNPINNED (so a new ESLint/TS/Stryker major
# that breaks an asset is caught here first), then proves:
#
#   - every gate passes on a conforming tree (the fast pre-commit hook run
#     end-to-end, plus the CI gates run directly, Stryker included)
#   - every gate FAILS on the violation it exists to block (untested infra
#     file, a src/ file in no coverage tier, stale preload, a preload that
#     would drop a scan directory's files, oversized commit, "latest" version, junk commit
#     message, complexity 11, an order-dependent test chain, and the style
#     bans: a class, an inline type specifier, a use-case try/catch, a curried
#     chain, node:fs in the domain, a domain import of infra, a mock import,
#     an inline ignore in each of eight forms, a foreign lockfile, a script
#     calling node, vite or npx)
#
# Run locally: bash scripts/smoke-test.sh
# Run in CI:   .github/workflows/ci.yml
#
# Requires: bun, git, network access for `bun add`.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKILL="$REPO_ROOT/skills/atelier"
DOC="$SKILL/references/bun-typescript.md"
FX="$(mktemp -d "${TMPDIR:-/tmp}/atelier-smoke.XXXXXX")"
LOG="$FX/.step.log"
FAILURES=0

# Cleanup never decides the verdict: the checks do. A background `git gc --auto`
# (disabled below) or any late writer made rm report "Directory not empty", and
# with no explicit exit the trap's status became the script's (a green run exited 1).
cleanup() { rm -rf "$FX" 2>/dev/null || true; }
trap cleanup EXIT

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

# Print the body of the first fenced code block that follows a markdown heading.
extract_fence() {
  local file="$1" heading="$2"
  awk -v h="$heading" '
    index($0, h) == 1 { found = 1; next }
    found && /^```/ { if (inblock) exit; inblock = 1; next }
    inblock { print }
  ' "$file"
}

echo "== scaffold fixture ($FX) =="
mkdir -p "$FX"/{scripts,.githooks,src/domain/utilities,src/test-helpers,src/infra}
cd "$FX"
git init -q
git config gc.auto 0   # no detached gc racing the cleanup

# --- the bootstrap checklist asset copy, verbatim ---
cp "$SKILL/assets/check-commit-size.sh" "$SKILL/assets/check-package-json.sh" \
   "$SKILL/assets/check-coverage.ts" "$SKILL/assets/regenerate-coverage-preload.ts" \
   "$SKILL/assets/mutate-staged.sh" "$SKILL/assets/mutate-changed.sh" "$SKILL/assets/check-mutation-score.ts" \
   "$SKILL/assets/lint-staged.sh" "$SKILL/assets/check-docs.sh" scripts/
cp "$SKILL/assets/fetch-mock.ts" "$SKILL/assets/capture-rejection.ts" src/test-helpers/
cp "$SKILL/assets/format-error.ts" "$SKILL/assets/format-error.test.ts" src/domain/utilities/
cp "$SKILL/assets/check-commit-messages.sh" "$SKILL/assets/check-commit-range.sh" scripts/
cp "$SKILL/assets/pre-commit" "$SKILL/assets/commit-msg" .githooks/
mkdir -p .github/workflows
cp "$SKILL/assets/ci.yml" .github/workflows/ci.yml
cp "$SKILL/assets/mutation.yml" .github/workflows/mutation.yml
cp "$SKILL/assets/stryker.conf.json" ./
cp "$SKILL/assets/gitattributes" .gitattributes
chmod +x .githooks/pre-commit .githooks/commit-msg scripts/*.sh scripts/check-coverage.ts scripts/regenerate-coverage-preload.ts
git config core.hooksPath .githooks
# The checklist's .gitattributes keeps a checkout LF under Git for Windows' core.autocrlf=true,
# which endOfLine 'lf' and check-skill-pin.sh both need (2026-09-28).
expect_ok "the shipped .gitattributes keeps a checkout LF under core.autocrlf=true (CRLF without it)" \
  bash "$REPO_ROOT/scripts/smoke-eol-checkout.sh" .gitattributes

# --- canonical configs, extracted from the reference doc ---
extract_fence "$DOC" '## `tsconfig.json`' > tsconfig.json
extract_fence "$DOC" '## `eslint.config.js`' > eslint.config.js
[ -s tsconfig.json ] || { fail "extract tsconfig.json from bun-typescript.md"; exit 1; }
grep -q 'export default' eslint.config.js || { fail "extract eslint.config.js from bun-typescript.md"; exit 1; }
pass "canonical tsconfig + eslint config extracted from references/bun-typescript.md"

cat > package.json <<'EOF'
{
  "name": "atelier-smoke-fixture",
  "module": "src/main.ts",
  "type": "module",
  "scripts": {
    "lint": "eslint --cache --max-warnings=0",
    "lint:staged": "bash scripts/lint-staged.sh",
    "lint:strict": "LINT_STRICT=1 eslint --max-warnings=0",
    "typecheck": "tsc --noEmit",
    "coverage": "bun run scripts/check-coverage.ts",
    "coverage:preload": "bun run scripts/regenerate-coverage-preload.ts",
    "coverage:preload:check": "bun run scripts/regenerate-coverage-preload.ts --check",
    "mutate": "stryker run && bun run scripts/check-mutation-score.ts",
    "mutate:staged": "bash scripts/mutate-staged.sh",
    "mutate:changed": "bash scripts/mutate-changed.sh"
  }
}
EOF

cat > bunfig.toml <<'EOF'
[test]
coverage = true
coverageSkipTestFiles = true
coverageReporter = ["text"]
EOF

# --- minimal atelier-style source: branded domain + fetch adapter, fully tested ---
# The Result helpers exactly as references/result-type.md writes them (hard rule 16).
# parseName below returns through them, the idiom every consumer uses; a fixture
# that only returned union literals satisfied sonarjs/function-return-type by
# accident and proved nothing about it (found 2026-09-05 on a consumer tree).
cat > src/domain/result.ts <<'EOF'
export type Result<T, E> =
  | { readonly ok: true; readonly value: T }
  | { readonly ok: false; readonly error: E };

export const ok = <T>(value: T): Result<T, never> => ({ ok: true, value });
export const err = <E>(error: E): Result<never, E> => ({ ok: false, error });
EOF

cat > src/domain/greeting.ts <<'EOF'
import type { Result } from './result.ts';
import { err, ok } from './result.ts';

export type Name = string & { readonly __brand: 'Name' };
export type NameError = { readonly kind: 'empty' };

// The two-tier boundary form: parseName returns Result for untrusted input,
// name asserts for values already proven (hard rules 12 and 16).
export const parseName = (raw: string): Result<Name, NameError> => {
  if (raw.trim().length === 0) return err({ kind: 'empty' });
  return ok(raw as Name);
};

export const name = (value: string): Name => {
  if (value.trim().length === 0) throw new Error('invalid Name');
  return value as Name;
};

export const greet = (n: Name): string => `Hello, ${n}!`;
EOF

cat > src/domain/greeting.test.ts <<'EOF'
import { expect, test } from 'bun:test';
import { captureRejection } from '../test-helpers/capture-rejection.ts';
import { greet, name, parseName } from './greeting.ts';

test('when a visitor gives their name, they are greeted by it', () => {
  expect(greet(name('Ada'))).toBe('Hello, Ada!');
});

test('a name from untrusted input parses into the branded type', () => {
  expect(parseName('Ada')).toEqual({ ok: true, value: name('Ada') });
});

test('a blank name from untrusted input is an error value, not a throw', () => {
  expect(parseName(' ')).toEqual({ ok: false, error: { kind: 'empty' } });
});

test('an empty name is rejected at the trust boundary', async () => {
  expect(() => name(' ')).toThrow('invalid Name');
  const err = await captureRejection(Promise.reject(new Error('invalid Name')));
  expect(err.message).toBe('invalid Name');
});
// formatError is exercised by its own shipped test (format-error.test.ts,
// copied into src/domain/utilities/ alongside format-error.ts above).
EOF

cat > src/infra/fetch-greeting.ts <<'EOF'
import { formatError } from '../domain/utilities/format-error.ts';

export type GreetingResult = { readonly ok: true; readonly text: string } | { readonly ok: false; readonly error: string };
export type FetchGreeting = (visitor: string) => Promise<GreetingResult>;

export const createFetchGreeting = (baseUrl: string): FetchGreeting => async (visitor) => {
  try {
    // user-typed text travels in the body (rule 27); every call carries a deadline (rule 29)
    const response = await fetch(`${baseUrl}/greet`, {
      method: 'POST',
      body: JSON.stringify({ visitor }),
      signal: AbortSignal.timeout(2000),
    });
    if (!response.ok) return { ok: false, error: `http ${response.status}` };
    return { ok: true, text: await response.text() };
  } catch (error) {
    return { ok: false, error: formatError(error) };
  }
};
EOF

cat > src/infra/fetch-greeting.test.ts <<'EOF'
import { afterEach, describe, expect, test } from 'bun:test';
import { installFetchMock } from '../test-helpers/fetch-mock.ts';
import { createFetchGreeting } from './fetch-greeting.ts';

describe('createFetchGreeting', () => {
  let mock: ReturnType<typeof installFetchMock> | undefined;
  afterEach(() => mock?.restore());

  test('when the greeting service responds, the adapter returns its text', async () => {
    mock = installFetchMock([{ match: (url) => url.includes('/greet'), respond: () => new Response('Hello, Ada!') }]);
    expect(await createFetchGreeting('https://svc.test')('Ada')).toEqual({ ok: true, text: 'Hello, Ada!' });
    expect(mock.calls).toHaveLength(1);
  });

  test('when the service answers 500, the adapter reports the status', async () => {
    mock = installFetchMock([{ match: () => true, respond: () => new Response('', { status: 500 }) }]);
    expect(await createFetchGreeting('https://svc.test')('Ada')).toEqual({ ok: false, error: 'http 500' });
  });

  test('when the connection dies, the adapter translates the throw', async () => {
    mock = installFetchMock([{ match: () => true, respond: () => { throw new Error('ECONNREFUSED'); } }]);
    expect(await createFetchGreeting('https://svc.test')('Ada')).toEqual({ ok: false, error: 'ECONNREFUSED' });
  });
});
EOF

echo "== install current toolchain (unpinned: new majors are the point) =="
# TypeScript is the one deliberate exception to unpinned: the canonical skeleton
# installs it as two aliases. `typescript` is @typescript/typescript6, the 6.0 API
# that typescript-eslint and eslint-plugin-sonarjs load; `@typescript/native` is
# TypeScript 7, whose `tsc` the typecheck gate runs. TypeScript 7.0 has no
# JavaScript API: typescript-eslint 8.71.2 refuses it and sonarjs 4.2.2 crashes in
# ts-api-utils (found 2026-10-18; sonarjs <= 4.1.0 already crashed at rule load,
# caught by this test 2026-07-12). The weekly canary sets SMOKE_TS_SPEC=typescript,
# plain TypeScript 7, to probe whether the aliases can go.
expect_ok "bun add -d toolchain" bun add -d eslint @eslint/js globals typescript-eslint \
  eslint-plugin-security eslint-plugin-sonarjs eslint-plugin-unicorn eslint-plugin-prettier \
  prettier "${SMOKE_TS_SPEC:-typescript@npm:@typescript/typescript6@^6.0.2}" \
  "@typescript/native@npm:typescript@^7.0.2" @types/bun @stryker-mutator/core

# The fixture-authored files above are test scaffolding, not shipped assets,
# normalise THEIR formatting only, so a formatting regression in a shipped asset
# still fails the lint step below.
bunx eslint --fix src/domain/result.ts src/domain/greeting.ts src/domain/greeting.test.ts \
  src/infra/fetch-greeting.ts src/infra/fetch-greeting.test.ts >/dev/null 2>&1 || true

echo "== positive path: every gate green on a conforming tree =="
# Bun prints the coverage table with the platform's separator, src\domain\x.ts on Windows, and
# until 2026-10-09 both tools read only '/' there: the gate passed every row and the preload
# imported nothing. Each selftest proves it fails on that shape before the real runs below.
expect_ok "check-coverage.ts selftest (a Windows row under its gate fails, a src/ row in no tier fails by name)" \
  bun run scripts/check-coverage.ts --selftest
expect_ok "regenerate-coverage-preload.ts selftest (an unnormalised Windows path fails, a normalised one imports with /)" \
  bun run scripts/regenerate-coverage-preload.ts --selftest
expect_ok "regenerate coverage preload" bun run scripts/regenerate-coverage-preload.ts
expect_ok "preload --check in sync" bun run scripts/regenerate-coverage-preload.ts --check
expect_ok "bun test --randomize (the test script, rule 36)" bun test --randomize

# Rule 36: the suite runs in a random order and no test waits for another. A
# three-step chain, each test reading the step the previous one left, is green
# in declaration order and red under five of the six orders, so at least one of
# eight seeds shows it; the conforming suite is green under every seed.
cat > src/domain/order-dependent.test.ts <<'EOF'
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
expect_ok "an order-dependent chain passes in declaration order (the trap is real)" bun test src/domain/order-dependent.test.ts
expect_ok "random order exposes the order-dependent chain under at least one of eight seeds (rule 36)" \
  bash -c 'for s in 1 2 3 4 5 6 7 8; do bun test --randomize --seed=$s src/domain/order-dependent.test.ts >/dev/null 2>&1 || exit 0; done; exit 1'
rm src/domain/order-dependent.test.ts
expect_ok "the conforming suite is green under the same eight seeds" \
  bash -c 'for s in 1 2 3 4 5 6 7 8; do bun test --randomize --seed=$s >/dev/null 2>&1 || exit 1; done'
expect_ok "lint (fast)" bun run lint
expect_ok "lint:strict (type-aware)" bun run lint:strict

# Weekly re-probe of the three sonarjs rules the canonical config turns off
# (no-useless-intersection reports every branded type and null-dereference
# reports non-nullable values, both dated 2026-08-29; function-return-type
# reports every function returning through the ok()/err() helpers, dated
# 2026-09-05; all against sonarjs 4.2.0). `--rule` overrides flat config, so
# this needs no shipped-config env branch. Purely informational: it is EXPECTED
# to fail until upstream fixes them, so it never touches FAILURES. Set by
# .github/workflows/canary.yml.
if [ -n "${SMOKE_SONARJS_PROBE:-}" ]; then
  if LINT_STRICT=1 bunx eslint --max-warnings=0 \
       --rule '{"sonarjs/no-useless-intersection":"error","sonarjs/null-dereference":"error","sonarjs/function-return-type":"error"}' \
       >"$LOG" 2>&1; then
    echo "  PROBE: sonarjs no longer flags the branded-type and Result idioms."
    echo "         Re-enable the three rules in references/bun-typescript.md and drop this probe."
  else
    echo "  probe: sonarjs still flags conforming code, the three rules stay off:"
    # File headers (eslint prints each offending path on its own line) plus the
    # rule lines, so the verdict names WHICH fixture function each rule hit.
    # `|| true`: if the run failed for some OTHER reason the grep matches nothing,
    # and under `set -e` a non-zero grep here would abort the whole smoke test.
    grep -E '^/|sonarjs/(no-useless-intersection|null-dereference|function-return-type)' "$LOG" | sed 's/^/         /' || true
  fi
fi
expect_ok "typecheck" bun run typecheck
expect_ok "coverage gate" bun run coverage

echo "== negative paths: each gate blocks the violation it exists for =="

# Rule 35: cyclomatic complexity at most 10 per function. Ten sequential guard
# clauses are complexity 11 (one level deep, under 20 lines, so only this rule
# fires); nine are complexity 10 and pass, which pins the boundary.
gen_guards() { { echo 'export const score = (v: Record<string, number>): number => {'; local i=1; while [ "$i" -le "$1" ]; do echo "  if (v.k$i > $i) return $i;"; i=$((i + 1)); done; echo '  return 0;'; echo '};'; } > "$2"; }
gen_guards 10 src/domain/branchy.ts
expect_err "complexity gate rejects a function of cyclomatic complexity 11 (rule 35)" bun run lint
gen_guards 9 src/domain/branchy.ts
expect_ok "complexity gate accepts complexity 10, the cap itself" bun run lint
rm src/domain/branchy.ts

# Rules 1, 7, 17, 18, 20 and 37 as lint (2026-09-08): before that date the canonical config
# accepted a class, an inline `type` specifier, a try/catch in a use-case, a curried chain,
# node:fs in the domain and a domain file importing infra. The exemptions go first, so a
# tightened selector cannot pass by rejecting everything.
mkdir -p src/use-cases
cat > src/use-cases/greet-visitor.ts <<'EOF'
type Deps = { readonly load: (visitor: string) => Promise<string> };
export type GreetVisitor = (visitor: string) => Promise<string>;

// The DI factory is the one sanctioned arrow that returns an arrow (rule 18).
export const createGreetVisitor =
  (deps: Deps): GreetVisitor =>
  async (visitor) =>
    deps.load(visitor);
EOF
cat > src/domain/fs-in-a-test.test.ts <<'EOF'
import { expect, test } from 'bun:test';
import { existsSync } from 'node:fs';

test('a test may reach node:fs (the rule 20 carve-out)', () => {
  expect(existsSync('.')).toBe(true);
});
EOF
expect_ok "the DI factory, node:fs in a test and the adapter's try/catch stay green" bun run lint
rm src/use-cases/greet-visitor.ts src/domain/fs-in-a-test.test.ts

# A ban fixture is red for its own reason: the lint must fail AND the message must carry
# the rule number, otherwise a formatting slip in the fixture would pass as proof.
ban_red() { # $1 description, $2 path, $3 the rule tag the message must carry; stdin the file body
  cat > "$2"
  if bun run lint >"$LOG" 2>&1; then cat "$LOG"; fail "$1 (expected non-zero exit)"
  elif grep -q "$3" "$LOG"; then pass "$1"
  else cat "$LOG"; fail "$1 (lint failed, but not on $3)"; fi
  rm "$2"
}
ban_red "style ban rejects a class (rule 1)" src/domain/classy.ts "hard rule 1;" <<'EOF'
export class Classy {
  greet(): string {
    return 'no';
  }
}
EOF
ban_red "style ban rejects an inline type specifier (rule 7)" src/domain/inline-type.ts "hard rule 7)" <<'EOF'
import { type Name, greet } from './greeting.ts';

export const shout = (n: Name): string => greet(n).toUpperCase();
EOF
ban_red "the quarantine rejects try/catch in a use-case (rule 17)" src/use-cases/catchy.ts "hard rule 17," <<'EOF'
export const catchy = (parse: (s: string) => number, s: string): number => {
  try {
    return parse(s);
  } catch {
    return -1;
  }
};
EOF
ban_red "style ban rejects a curried arrow chain (rule 18)" src/domain/curried.ts "hard rule 18," <<'EOF'
export const add =
  (a: number): ((b: number) => number) =>
  (b: number): number =>
    a + b;
EOF
ban_red "file IO ban rejects node:fs in the domain (rule 20)" src/domain/reads-fs.ts "hard rule 20," <<'EOF'
import { readFileSync } from 'node:fs';

export const read = (p: string): string => readFileSync(p, 'utf8');
EOF
ban_red "layer zone rejects a domain file importing infra (rule 37)" src/domain/reaches-infra.ts "hard rule 37," <<'EOF'
import { createFetchGreeting } from '../infra/fetch-greeting.ts';

export const wired = createFetchGreeting('https://svc.test');
EOF
# An adapter implements the use-case ports and imports no use-case; until 2026-09-27
# the infra zone forbade only presenter, composition and test-helpers.
ban_red "layer zone rejects an adapter importing a use-case (rule 37)" src/infra/reaches-use-case.ts "never imports a use-case" <<'EOF'
import { runPipeline } from '../use-cases/run-pipeline.ts';

export const wired = runPipeline;
EOF
mkdir -p src/use-cases/ports
cat > src/use-cases/ports/greeting-store.ts <<'EOF'
export type GreetingStore = { readonly save: (text: string) => Promise<void> };
EOF
cat > src/infra/memory-greeting-store.ts <<'EOF'
import type { GreetingStore } from '../use-cases/ports/greeting-store.ts';

export const createMemoryGreetingStore = (saved: string[]): GreetingStore => ({
  save: (text) => {
    saved.push(text);
    return Promise.resolve();
  },
});
EOF
expect_ok "an adapter importing the port it implements stays green (rule 37)" bun run lint
rm -f src/infra/memory-greeting-store.ts src/use-cases/ports/greeting-store.ts
rmdir src/use-cases/ports
# Rule 13 had shipped since the first config and no fixture had ever seen it red. Two
# places carry the ban: the base block (any test file) and every layer zone, which
# re-declares it by hand because ESLint replaces a rule's options per block; the
# second case is what would go quiet if a zone dropped it.
ban_red "mock ban rejects import { mock } from bun:test in a test file (rule 13)" src/domain/mocky.test.ts "hard rule 13)" <<'EOF'
import { expect, mock, test } from 'bun:test';

test('a mocked call', () => {
  expect(mock(() => 1)()).toBe(1);
});
EOF
ban_red "the domain zone still carries the mock ban (rule 13, replace-not-merge)" src/domain/mocky.ts "hard rule 13)" <<'EOF'
import { mock } from 'bun:test';

export const fake = mock(() => 1);
EOF
# spyOn, jest and vi are bun:test's mocking machinery under other names, and a
# call-recording assertion is a mock by its shape whatever built the spy; until
# 2026-09-27 the ban named only `mock`, and both of these passed.
ban_red "mock ban rejects spyOn from bun:test (rule 13)" src/domain/spied.test.ts "hard rule 13)" <<'EOF'
import { expect, spyOn, test } from 'bun:test';

const store = { save: (value: string): string => value };

test('a spied call', () => {
  const spy = spyOn(store, 'save');
  store.save('x');
  expect(spy).not.toBeNull();
});
EOF
ban_red "a call-recording assertion is rejected whatever built the spy (rule 13)" src/domain/recorded.test.ts "hard rule 13," <<'EOF'
import { expect, test } from 'bun:test';

const recorder = { calls: 0 };

test('a recorded call', () => {
  expect(recorder).toHaveBeenCalledWith('x');
});
EOF
# The *Unsafe boundary (references/testing.md, Branded types) rides inside every zone
# since 2026-09-27; the reference used to teach a separate no-restricted-imports block,
# which silenced the mock ban and the zone for every file it matched. Production code is
# red; a test and a fake importing the same helper stay green.
ban_red "a domain file importing an *Unsafe helper is rejected (the zones carry UNSAFE_BAN)" src/domain/uses-unsafe.ts "Unsafe helpers skip validation" <<'EOF'
import { greetingUnsafe } from './greeting-unsafe.ts';

export const shortcut = greetingUnsafe('hi');
EOF
cat > src/domain/greeting-unsafe.test.ts <<'EOF'
import { expect, test } from 'bun:test';
import { greetingUnsafe } from './greeting-unsafe.ts';

test('the escape hatch casts without validating', () => {
  expect(greetingUnsafe('hi')).toBe('hi');
});
EOF
mkdir -p src/test-helpers
cat > src/test-helpers/greeting-fake.ts <<'EOF'
import { greetingUnsafe } from '../domain/greeting-unsafe.ts';

export const fakeGreeting = greetingUnsafe('hello');
EOF
cat > src/domain/greeting-unsafe.ts <<'EOF'
export const greetingUnsafe = (raw: string): string => raw;
EOF
expect_ok "a test and a fake importing an *Unsafe helper stay green" bun run lint
rm src/domain/greeting-unsafe.test.ts src/domain/greeting-unsafe.ts src/test-helpers/greeting-fake.ts
# A failed run sets process.exitCode in src/main.ts (bun-typescript.md, Error handling):
# unicorn's no-process-exit rejects process.exit outside a hashbang file, so the
# process.exit(1) the doctrine taught until 2026-09-27 failed the shipped lint.
ban_red "process.exit in src/main.ts is rejected (unicorn/no-process-exit)" src/main.ts "unicorn/no-process-exit" <<'EOF'
export const run = async (): Promise<number> => 1;
process.exit(await run());
EOF
cat > src/main.ts <<'EOF'
export const run = async (): Promise<number> => 1;
process.exitCode = await run();
EOF
expect_ok "process.exitCode in src/main.ts stays green" bun run lint
rm src/main.ts
# Rule 15 was prose until 2026-09-08: five of these seven forms passed the canonical config,
# and a file-level disable switched off every other ban. The directive forms are red through
# noInlineConfig (the comment is inert and reported), the @ts- forms through ban-ts-comment,
# the other tools' markers through no-warning-comments; each fixture is otherwise clean, so
# the tag in the message is the proof.
ban_red "a file-level eslint-disable is inert and reported (rule 15)" src/domain/sneaky.ts "noInlineConfig" <<'EOF'
/* eslint-disable */
export class Sneaky {}
EOF
ban_red "eslint-disable-next-line is inert and reported (rule 15)" src/domain/loud.ts "noInlineConfig" <<'EOF'
export const shout = (s: string): void => {
  // eslint-disable-next-line no-console
  console.log(s);
};
EOF
ban_red "a described @ts-expect-error is rejected (rule 15)" src/domain/coerced.ts "@ts-expect-error" <<'EOF'
export const n = (): number => {
  // @ts-expect-error: the value is a number at runtime, trust me
  const x: number = '1';
  return x;
};
EOF
ban_red "@ts-ignore is rejected (rule 15)" src/domain/ignored.ts "@ts-ignore" <<'EOF'
export const m = (): number => {
  // @ts-ignore
  const x: number = '1';
  return x;
};
EOF
ban_red "prettier-ignore is rejected (rule 15)" src/domain/unformatted.ts "'prettier-ignore'" <<'EOF'
// prettier-ignore
export const table = [1,2,3,   4];
EOF
ban_red "a Stryker disable comment is rejected (rule 15)" src/domain/unmutated.ts "'stryker disable'" <<'EOF'
export const price = (cents: number): number => {
  // Stryker disable next-line all
  return (cents * 105) / 100;
};
EOF
ban_red "NOSONAR is rejected (rule 15)" src/domain/unsonared.ts "'nosonar'" <<'EOF'
export const total = (a: number, b: number): number => a + b; // NOSONAR
EOF
ban_red "a coverage ignore comment is rejected (rule 15)" src/domain/uncovered.ts "'c8 ignore'" <<'EOF'
export const rare = (n: number): number => {
  /* c8 ignore next */
  return n < 0 ? -n : n;
};
EOF
# gitleaks honours an inline allow comment unless called with --ignore-gitleaks-allow;
# every shipped call carries the flag since 2026-09-27, and the lint rejects the comment.
ban_red "a gitleaks:allow comment is rejected (rule 15)" src/domain/allowed.ts "'gitleaks:allow'" <<'EOF'
export const endpoint = 'https://svc.test'; // gitleaks:allow
EOF
# unicorn's recommended set is on since 2026-09-27 (the plugin had been registered with no rule
# on). throw-new-error is unicorn's alone and stable across its majors, so its tag is the proof.
ban_red "unicorn's recommended set is on (throw-new-error)" src/domain/bare-throw.ts "unicorn/throw-new-error" <<'EOF'
export const fail = (reason: string): never => {
  throw Error(reason);
};
EOF
rmdir src/use-cases
cat > src/infra/orphan.ts <<'EOF'
export const orphan = (n: number): number => n * 2;
EOF
bun run scripts/regenerate-coverage-preload.ts >/dev/null
expect_err "coverage gate rejects untested infra file" bun run coverage
rm src/infra/orphan.ts
bun run scripts/regenerate-coverage-preload.ts >/dev/null

echo '// stale' >> scripts/coverage-preload.ts
expect_err "preload --check rejects stale preload" bun run scripts/regenerate-coverage-preload.ts --check
bun run scripts/regenerate-coverage-preload.ts >/dev/null

# A covered file under src/ that no tier and no skip rule claims fails the run by name: no gate
# would judge it otherwise (2026-10-09; the Windows table matched no tier and passed every row).
mkdir -p src/jobs
cat > src/jobs/tick.ts <<'EOF'
export const tick = (count: number): number => count + 1;
EOF
cat > src/jobs/tick.test.ts <<'EOF'
import { expect, test } from 'bun:test';
import { tick } from './tick.ts';

test('a tick advances the count by one', () => {
  expect(tick(1)).toBe(2);
});
EOF
expect_ok "coverage gate rejects a covered src/ file in no tier and no skip rule, by name" \
  bash -c 'bun run coverage > coverage-tier.out 2>&1; [ $? -eq 1 ] && grep -q "no tier and no skip rule" coverage-tier.out && grep -q "src/jobs/tick.ts" coverage-tier.out'
rm -r src/jobs coverage-tier.out

# The generator refuses to write when the walk found files under a scan directory that the preload
# would not import (on Windows every path missed its group before 2026-10-09); a SCAN_DIRS entry
# spelt ./src/infra drops them the same way on any machine, and the preload on disk stays as it was.
sed "s#'src/infra'#'./src/infra'#" scripts/regenerate-coverage-preload.ts > scripts/regenerate-misspelt.ts
expect_ok "preload generator writes nothing when a scan directory's files would not be imported" \
  bash -c 'bun run scripts/regenerate-misspelt.ts > preload-guard.out 2>&1; [ $? -eq 1 ] && grep -q "holds 1 file(s) for the preload, which would import 0" preload-guard.out && bun run scripts/regenerate-coverage-preload.ts --check >/dev/null'
rm scripts/regenerate-misspelt.ts preload-guard.out

git add -A
expect_err "commit-size gate rejects oversized stage" bash scripts/check-commit-size.sh
git reset -q
git add package.json bunfig.toml
expect_ok "commit-size gate accepts small stage" bash scripts/check-commit-size.sh
git reset -q

expect_ok "package.json gate accepts pinned deps" bash scripts/check-package-json.sh
python3 - <<'EOF'
import json
p = json.load(open('package.json'))
p['dependencies'] = {'left-pad': 'latest'}
json.dump(p, open('package.json', 'w'), indent=2)
EOF
expect_err "package.json gate rejects \"latest\"" bash scripts/check-package-json.sh
# The index is what commits (2026-12-21): a staged "latest" passed once the working copy was fixed.
git add package.json
python3 -c "import json; p = json.load(open('package.json')); p['dependencies'] = {'left-pad': '^1.3.0'}; json.dump(p, open('package.json', 'w'), indent=2)"
expect_err "package.json gate reads the staged manifest, not an unstaged fix" bash scripts/check-package-json.sh
git reset -q
python3 - <<'EOF'
import json
p = json.load(open('package.json'))
del p['dependencies']
json.dump(p, open('package.json', 'w'), indent=2)
EOF

# A monorepo hides its dependencies in workspace manifests, so a gate that reads
# only the root manifest passes a repo whose packages/* pin "latest" (found in a
# real consumer repo, 2026-08-30 field test). The violation lives one directory
# down, exactly where the root-only grep could not see it.
mkdir -p packages/widget
cat > packages/widget/package.json <<'EOF'
{ "name": "widget", "dependencies": { "left-pad": "latest" } }
EOF
expect_err "package.json gate rejects \"latest\" in a workspace manifest" bash scripts/check-package-json.sh
cat > packages/widget/package.json <<'EOF'
{ "name": "widget", "dependencies": { "left-pad": "^1.3.0" } }
EOF
expect_ok "package.json gate accepts a pinned workspace manifest" bash scripts/check-package-json.sh
# Only the dependency blocks are versions: a dist-tag elsewhere in the manifest
# (publishConfig.tag) used to block the commit (false positive, 2026-09-02),
# and an npm: alias resolving to latest used to pass.
cat > packages/widget/package.json <<'EOF'
{
  "name": "widget",
  "publishConfig": { "tag": "next" },
  "dependencies": { "left-pad": "^1.3.0" }
}
EOF
expect_ok "package.json gate ignores a dist-tag outside the dependency blocks" bash scripts/check-package-json.sh
cat > packages/widget/package.json <<'EOF'
{ "name": "widget", "dependencies": { "pad": "npm:left-pad@latest" } }
EOF
expect_err "package.json gate rejects an npm: alias resolving to latest" bash scripts/check-package-json.sh
# The blank pin: "", "x" and an npm: alias naming no version all install the newest
# release (bun resolved each to latest), and all three passed until 2026-09-27.
cat > packages/widget/package.json <<'EOF'
{ "name": "widget", "dependencies": { "left-pad": "" } }
EOF
expect_err "package.json gate rejects an empty version (the blank pin)" bash scripts/check-package-json.sh
cat > packages/widget/package.json <<'EOF'
{ "name": "widget", "dependencies": { "left-pad": "x" } }
EOF
expect_err "package.json gate rejects an \"x\" version" bash scripts/check-package-json.sh
cat > packages/widget/package.json <<'EOF'
{ "name": "widget", "dependencies": { "pad": "npm:left-pad" } }
EOF
expect_err "package.json gate rejects an npm: alias with no version" bash scripts/check-package-json.sh
cat > packages/widget/package.json <<'EOF'
{ "name": "widget", "dependencies": { "pad": "npm:left-pad@^1.3.0", "core": "workspace:*" } }
EOF
expect_ok "package.json gate accepts a versioned npm: alias and a workspace range" bash scripts/check-package-json.sh
rm -rf packages

# Rule 5 had no gate until 2026-09-08: a tracked npm lockfile or a script calling
# node passed every hook. The same gate now rejects a foreign lockfile anywhere
# and a scripts entry that calls node, npm, npx, pnpm, yarn or vite directly
# (an env prefix and a segment after && included); bunx vite is not direct.
echo '{}' > package-lock.json
git add package-lock.json
expect_err "package.json gate rejects a staged package-lock.json (rule 5)" bash scripts/check-package-json.sh
git rm -q --cached package-lock.json && rm package-lock.json
set_script() { python3 - "$1" "$2" <<'PYEOF2'
import json, sys
p = json.load(open('package.json'))
if sys.argv[2] == '-':
    p['scripts'].pop(sys.argv[1], None)
else:
    p['scripts'][sys.argv[1]] = sys.argv[2]
json.dump(p, open('package.json', 'w'), indent=2)
PYEOF2
}
set_script dev 'node src/main.ts'
expect_err "package.json gate rejects a script calling node (rule 5)" bash scripts/check-package-json.sh
set_script dev 'vite build'
expect_err "package.json gate rejects a script calling vite (rule 5)" bash scripts/check-package-json.sh
set_script dev 'LINT_STRICT=1 npx eslint . && bun test'
expect_err "package.json gate rejects npx behind an env prefix (rule 5)" bash scripts/check-package-json.sh
set_script dev 'bunx vite build'
expect_ok "package.json gate accepts bunx vite, not a direct call (rule 5)" bash scripts/check-package-json.sh
set_script dev -
expect_ok "package.json gate green again on the fixture's own scripts" bash scripts/check-package-json.sh

check_msg() { printf '%s\n' "$1" > .msg; bash .githooks/commit-msg .msg; }
expect_ok  "commit-msg accepts feat(scope)!: subject" check_msg "feat(auth)!: rotate refresh tokens"
expect_ok  "commit-msg accepts plain fix:" check_msg "fix: guard empty cart"
expect_ok  "commit-msg exempts merge commits" check_msg "Merge branch 'main' into feature"
expect_ok  "commit-msg exempts revert commits" check_msg "Revert \"feat: x\""
expect_err "commit-msg rejects junk" check_msg "updated stuff"
expect_err "commit-msg rejects unlisted type" check_msg "wip: half done"
expect_err "commit-msg rejects capitalised type" check_msg "Feat: x"
expect_err "commit-msg rejects trailing period" check_msg "feat: add thing."
expect_err "commit-msg rejects >100-char header" check_msg "feat: $(printf 'x%.0s' $(seq 1 120))"
# In CI the local exemptions go (2026-12-21): "Merge whatever I like" and "fixup! wip" landed.
check_msg_ci() { COMMIT_MSG_CI=1 check_msg "$1"; }
expect_err "CI rejects a hand-typed Merge subject" check_msg_ci "Merge whatever I like"
expect_err "CI rejects an unsquashed fixup! commit" check_msg_ci "fixup! wip"
expect_err "CI rejects a revert of a non-Conventional header" check_msg_ci "Revert \"wip stuff\""
expect_ok  "CI passes a revert of a Conventional header" check_msg_ci "Revert \"feat: x\""
rm -f .msg
# End to end: the CI gate runs the hook in that mode over a pushed range.
ci_range_red() {
  local d rc=0; d=$(mktemp -d)
  git -C "$d" init -q && git -C "$d" config user.name ci && git -C "$d" config user.email ci@example.invalid
  mkdir -p "$d/.githooks" && cp .githooks/commit-msg "$d/.githooks/"
  git -C "$d" commit -q --allow-empty -m "feat: base" && git -C "$d" commit -q --allow-empty --no-verify -m "fixup! feat: base"
  (cd "$d" && bash "$SKILL/assets/check-commit-messages.sh" HEAD~1..HEAD) || rc=$?
  rm -rf "$d"; [ "$rc" -ne 0 ]
}
expect_ok "check-commit-messages.sh fails a fixup! commit in the pushed range" ci_range_red

echo "== discipline tripwires (rules 27-30, staged-diff guards) =="
cp "$SKILL/assets/check-pii-channels.sh" "$SKILL/assets/check-io-deadlines.sh" \
   "$SKILL/assets/check-data-lifecycle.sh" "$SKILL/assets/check-isolation-tests.sh" "$SKILL/assets/check-disciplines.sh" \
   "$SKILL/assets/check-identity.sh" scripts/
chmod +x scripts/check-pii-channels.sh scripts/check-io-deadlines.sh scripts/check-data-lifecycle.sh scripts/check-isolation-tests.sh scripts/check-disciplines.sh scripts/check-identity.sh
mkdir -p src/use-cases

printf 'export const s = async (u: { email: string }) => fetch(`/search?email=${u.email}`);\n' > src/use-cases/leak.ts
git add src/use-cases/leak.ts
expect_err "pii guard blocks an email in a query string" bash scripts/check-pii-channels.sh
# Since 2026-09-10 the three safe guards are hook gate 5 through check-disciplines.sh: the
# same staged leak is red through the hook itself, with the rule number, before lint runs.
if bash .githooks/pre-commit >"$LOG" 2>&1; then cat "$LOG"; fail "fast hook accepted a personal-data query string (rule 27)"
elif grep -q "rule 27" "$LOG"; then pass "fast hook stops on the discipline tripwires (rule 27)"
else cat "$LOG"; fail "fast hook failed, but not on the discipline tripwires"; fi
git reset -q && rm src/use-cases/leak.ts

printf 'export const s = async (u: { email: string }) => fetch(`/search?${new URLSearchParams({ email: u.email })}`);\n' > src/use-cases/leak-params.ts
git add src/use-cases/leak-params.ts
expect_err "pii guard blocks email built into a query via URLSearchParams" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/leak-params.ts

printf 'export const s = async (u: { email: string }) => fetch("/search", { method: "POST", body: JSON.stringify({ email: u.email }) });\n' > src/use-cases/post-body.ts
git add src/use-cases/post-body.ts
expect_ok "pii guard passes email carried in a POST body" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/post-body.ts
# The logger pattern was single-line, so a call split over lines passed, and
# the name list was four literal words, so ?userEmail= passed (2026-09-02).
printf 'export const s = (u: { email: string }): void => {\n  logger.info(\n    `signup ${u.email}`,\n  );\n};\n' > src/use-cases/leak-log-multiline.ts
git add src/use-cases/leak-log-multiline.ts
expect_err "pii guard blocks an email interpolated into a multi-line logger call" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/leak-log-multiline.ts
printf 'export const s = async (u: { email: string }) => fetch(`/search?userEmail=${u.email}`);\n' > src/use-cases/leak-prefixed.ts
git add src/use-cases/leak-prefixed.ts
expect_err "pii guard blocks a prefixed natural identifier in a query string" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/leak-prefixed.ts
printf 'export const s = (u: { id: string }): void => {\n  logger.info(\n    `signup ${u.id}`,\n  );\n};\n' > src/use-cases/log-opaque-id.ts
git add src/use-cases/log-opaque-id.ts
expect_ok "pii guard passes an opaque id in a multi-line logger call" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/log-opaque-id.ts
# 2026-12-21: a person name was not on the list (?name=, ${user.name}, first_name), the log
# check ended at the first ")" and never read concatenation; a count named after an
# identifier (emailsSent) is not personal data and stays green.
expect_tagged_red27() { # desc, then the command: red on the rule's own tag, never on a slip
  local desc="$1"; shift
  if "$@" >"$LOG" 2>&1; then cat "$LOG"; fail "$desc (expected non-zero exit)"
  elif grep -q '(rule 27)' "$LOG"; then pass "$desc"
  else cat "$LOG"; fail "$desc failed, but not on rule 27"; fi
}
printf 'export const s = async (n: string) => fetch(`/users?first_name=${n}`);\n' > src/use-cases/leak-name.ts
git add src/use-cases/leak-name.ts
expect_tagged_red27 "pii guard blocks a person name in a query string (rule 27)" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/leak-name.ts
printf 'export const s = (u: { id: string; email: string }): void => logger.info(`signup ${fmt(u.id)} ${u.email}`);\n' > src/use-cases/leak-nested.ts
git add src/use-cases/leak-nested.ts
expect_tagged_red27 "pii guard reads a logger call past a nested call (rule 27)" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/leak-nested.ts
printf "export const s = (user: { email: string }): void => logger.info('signup ' + user.email);\n" > src/use-cases/leak-concat.ts
git add src/use-cases/leak-concat.ts
expect_tagged_red27 "pii guard blocks an email concatenated into a log message (rule 27)" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/leak-concat.ts
printf "export const s = (emailsSent: number): void => logger.info('sent ' + emailsSent);\n" > src/use-cases/log-count.ts
git add src/use-cases/log-count.ts
expect_ok "pii guard passes a count named after an identifier (rule 27)" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/log-count.ts
# A URLSearchParams split over lines passed, and ?discard= hit on card (2026-12-21).
printf 'export const q = (email: string): URLSearchParams => new URLSearchParams({\n  email,\n});\n' > src/use-cases/leak-params.ts
git add src/use-cases/leak-params.ts
expect_tagged_red27 "pii guard reads a URLSearchParams split over lines (rule 27)" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/leak-params.ts
printf 'export const s = async (d: string) => fetch(`/items?discard=${d}`);\n' > src/use-cases/discard.ts
git add src/use-cases/discard.ts
expect_ok "pii guard reads ?discard= as one word, not card (rule 27)" bash scripts/check-pii-channels.sh
git reset -q && rm src/use-cases/discard.ts

# Rule 26 tripwire (2026-09-09): the committer's multi-word name or email in a tracked
# file is red, in both orders; a one-word git name is a handle and passes beside its
# project name; CODEOWNERS is exempt; and the fast hook stops on gate 4 with the rule
# number, which is the wiring proof (the script was copied with the guards above, since
# the hook runs it as gate 4 before the discipline gate the rule-27 proof relies on).
git config user.name 'Ada Lovelace'
git config user.email 'ada@example.invalid'
printf '# Decided by Ada Lovelace\n' > decision.md
git add decision.md
expect_err "identity guard blocks the committer's name in a tracked file (rule 26)" bash scripts/check-identity.sh
if bash .githooks/pre-commit >"$LOG" 2>&1; then cat "$LOG"; fail "fast hook accepted a file naming the committer (rule 26)"
elif grep -q 'hard rule 26' "$LOG"; then pass "fast hook stops on the identity gate (rule 26)"
else cat "$LOG"; fail "fast hook failed, but not on the identity gate"; fi
git reset -q && rm decision.md
printf 'reviewed by lovelace ada\n' > decision.md && git add decision.md
expect_err "identity guard blocks the name reversed, any case (rule 26)" bash scripts/check-identity.sh
git reset -q && rm decision.md
printf 'contact ada@example.invalid\n' > decision.md && git add decision.md
expect_err "identity guard blocks the committer's email (rule 26)" bash scripts/check-identity.sh
git reset -q && rm decision.md
printf 'maintained by adalovelace\n' > decision.md && git add decision.md
expect_ok "identity guard passes a handle (rule 26)" bash scripts/check-identity.sh
git reset -q && rm decision.md
printf '* @adalovelace Ada Lovelace\n' > .github/CODEOWNERS && git add .github/CODEOWNERS
expect_ok "identity guard exempts CODEOWNERS (rule 26)" bash scripts/check-identity.sh
git reset -q && rm .github/CODEOWNERS
# 2026-12-21: a denylist entry under four characters counted for nothing, the citation order
# "Last, First" passed, and a name removed from the tree still shipped in history. Each is red
# on its rule tag, so a formatting slip cannot pass for the gate.
expect_tagged_red() { # desc, then the command
  local desc="$1"; shift
  if "$@" >"$LOG" 2>&1; then cat "$LOG"; fail "$desc (expected non-zero exit)"
  elif grep -q 'hard rule 26' "$LOG"; then pass "$desc"
  else cat "$LOG"; fail "$desc failed, but not on rule 26"; fi
}
printf 'built for IBM\n' > decision.md && git add decision.md
expect_tagged_red "identity guard blocks a three-letter denylist entry (rule 26)" env IDENTITY_DENYLIST=IBM bash scripts/check-identity.sh
git reset -q && rm decision.md
printf 'driver: ibmdb2\n' > decision.md && git add decision.md
expect_ok "identity guard matches a denylist entry as a whole word (rule 26)" env IDENTITY_DENYLIST=IBM bash scripts/check-identity.sh
git reset -q && rm decision.md
printf 'Author: Lovelace, Ada\n' > decision.md && git add decision.md
expect_tagged_red "identity guard blocks the citation order Last, First (rule 26)" bash scripts/check-identity.sh
git reset -q && rm decision.md
HIST="$(mktemp -d)"
(
  cd "$HIST" && git init -q && git config user.name 'Ada Lovelace' && git config user.email 'ada@example.invalid'
  printf '# by Ada Lovelace\n' > n.md && git add n.md && git commit -q -m 'docs: n'
  printf '# by atelier\n' > n.md && git commit -q -am 'docs: neutral handle'
)
expect_ok "identity guard --all reads only today's tree (rule 26)" bash -c "cd '$HIST' && bash '$PWD/scripts/check-identity.sh' --all"
expect_tagged_red "identity guard --history finds a name removed from the tree (rule 26)" bash -c "cd '$HIST' && bash '$PWD/scripts/check-identity.sh' --history"
rm -rf "$HIST"
# Public blocks, private warns (2026-10-18): a committed .github/visibility reading private
# turns the same hit into a warning that still names the rule; CI's REPO_VISIBILITY
# outranks the file; any other word in the file is public; and a file saying private on a
# public host is red with no name planted at all. The file counts once staged: an untracked
# one is no declaration (2026-12-20), proven red first.
printf '# Decided by Ada Lovelace\n' > decision.md && git add decision.md
printf 'private\n' > .github/visibility
if bash scripts/check-identity.sh >"$LOG" 2>&1; then cat "$LOG"; fail "identity guard took an untracked .github/visibility as the declaration (rule 26)"
elif grep -q 'hard rule 26' "$LOG"; then pass "identity guard ignores an untracked visibility file (rule 26)"
else cat "$LOG"; fail "identity guard failed, but not on rule 26"; fi
rm .github/visibility
printf 'private\n' > .github/visibility && git add .github/visibility
if bash scripts/check-identity.sh >"$LOG" 2>&1 && grep -q 'warning: .*hard rule 26' "$LOG"; then pass "identity guard warns, not blocks, in a private repository (rule 26)"
else cat "$LOG"; fail "identity guard did not warn with the rule in a private repository (rule 26)"; fi
if REPO_VISIBILITY=public bash scripts/check-identity.sh >"$LOG" 2>&1; then cat "$LOG"; fail "identity guard let a file saying private outrank a public host (rule 26)"
elif grep -q '.github/visibility says private' "$LOG"; then pass "identity guard takes the host's public answer over the file (rule 26)"
else cat "$LOG"; fail "identity guard failed on a public host, but not on the stale file (rule 26)"; fi
printf 'internal\n' > .github/visibility && git add .github/visibility
if bash scripts/check-identity.sh >"$LOG" 2>&1; then cat "$LOG"; fail "identity guard warned on a file that does not say private (rule 26)"
elif grep -q 'hard rule 26' "$LOG"; then pass "identity guard treats any other word in the file as public (rule 26)"
else cat "$LOG"; fail "identity guard failed, but not on rule 26"; fi
git rm -q --cached .github/visibility && rm .github/visibility
if REPO_VISIBILITY=private bash scripts/check-identity.sh >"$LOG" 2>&1 && grep -q 'warning: .*hard rule 26' "$LOG"; then pass "identity guard warns when the host says private (rule 26)"
else cat "$LOG"; fail "identity guard did not warn on a private host (rule 26)"; fi
git reset -q && rm decision.md
printf 'private\n' > .github/visibility && git add .github/visibility
if REPO_VISIBILITY=public bash scripts/check-identity.sh --all >"$LOG" 2>&1; then cat "$LOG"; fail "identity guard passed a stale private file on a public host (rule 26)"
elif grep -q '.github/visibility says private' "$LOG"; then pass "identity guard fails a stale private file on a public host with no name planted (rule 26)"
else cat "$LOG"; fail "identity guard failed, but not on the stale file (rule 26)"; fi
git rm -q --cached .github/visibility && rm .github/visibility
git config user.name 'atelier' && git config user.email 'atelier@example.invalid'
printf 'name: atelier-smoke-fixture\n' > handle.md && git add handle.md
expect_ok "identity guard treats a one-word git name as a handle (rule 26)" bash scripts/check-identity.sh
git reset -q && rm handle.md
git config --unset user.name && git config --unset user.email

echo "== reply gate (the Interaction section, a Claude Code Stop hook) =="
# Copied as the bootstrap does (bun-typescript.md, step 14); the proof runs the copied settings' own Stop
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
# Copied as the bootstrap does (bun-typescript.md, step 14); each selftest plants each case and greps its tag.
cp "$SKILL/assets/check-branches.sh" "$SKILL/assets/check-host.py" "$SKILL/assets/host-ruleset.json" scripts/ \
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
rm scripts/check-branches.sh scripts/check-host.py scripts/host-ruleset.json .github/workflows/branches.yml

printf 'export const f = (): Promise<Response> => fetch("https://svc.test/x");\n' > src/infra/no-deadline.ts
git add src/infra/no-deadline.ts
expect_err "deadline guard blocks fetch without a deadline marker" bash scripts/check-io-deadlines.sh
# The staged content is what the gate judges: a deadline added in the working tree
# but left unstaged does not clear it (the guard read the working tree until 2026-09-27).
printf 'export const f = (): Promise<Response> => fetch("https://svc.test/x", { signal: AbortSignal.timeout(2_000) });\n' > src/infra/no-deadline.ts
expect_err "deadline guard judges the index, not an unstaged fix in the working tree" bash scripts/check-io-deadlines.sh
git reset -q && rm src/infra/no-deadline.ts
# The doctrine's own idiom is globalThis.fetch (references/bun-typescript.md),
# which the old call pattern never matched, and the old marker was the bare word
# `timeout` anywhere in the file, which a comment satisfied. Found 2026-09-02.
printf 'export const f = (): Promise<Response> => globalThis.fetch("https://svc.test/x"); // timeout upstream\n' > src/infra/global-no-deadline.ts
git add src/infra/global-no-deadline.ts
expect_err "deadline guard blocks globalThis.fetch with only a comment mentioning timeout" bash scripts/check-io-deadlines.sh
git reset -q && rm src/infra/global-no-deadline.ts
printf 'export const f = (): Promise<Response> => globalThis.fetch("https://svc.test/x", { signal: AbortSignal.timeout(2_000) });\n' > src/infra/global-deadline.ts
git add src/infra/global-deadline.ts
expect_ok "deadline guard passes globalThis.fetch with a deadline on the call" bash scripts/check-io-deadlines.sh
git reset -q && rm src/infra/global-deadline.ts
git add src/infra/fetch-greeting.ts
expect_ok "deadline guard passes the conforming adapter" bash scripts/check-io-deadlines.sh
git reset -q
# The window (2026-12-21): a bare `signal:` passed, so `signal: ctl.signal`, which never
# fires, was a deadline, and a covered call within 8 lines covered an uncovered one; the
# signal declared above the call (`const signal = AbortSignal.timeout(...)`) was red.
expect_red_on() { # tag, desc, then the command: red on the rule's own tag, never on a slip
  local tag="$1" desc="$2"; shift 2
  if "$@" >"$LOG" 2>&1; then cat "$LOG"; fail "$desc (expected non-zero exit)"
  elif grep -qF "$tag" "$LOG"; then pass "$desc"
  else cat "$LOG"; fail "$desc failed, but not on $tag"; fi
}
printf 'const ctl = new AbortController();\nexport const f = (): Promise<Response> => fetch("https://svc.test/x", { signal: ctl.signal });\n' > src/infra/ctl-signal.ts
git add src/infra/ctl-signal.ts
expect_red_on "(rule 29)" "deadline guard blocks a signal that carries no timeout (rule 29)" bash scripts/check-io-deadlines.sh
git reset -q && rm src/infra/ctl-signal.ts
printf 'export const f = (): Promise<Response> => fetch("https://svc.test/a");\nexport const g = (): Promise<Response> => fetch("https://svc.test/b", { signal: AbortSignal.timeout(2_000) });\n' > src/infra/neighbour.ts
git add src/infra/neighbour.ts
expect_red_on "(rule 29)" "deadline guard does not let a neighbour's deadline cover a call (rule 29)" bash scripts/check-io-deadlines.sh
git reset -q && rm src/infra/neighbour.ts
printf 'export const f = (): Promise<Response> => {\n  const signal = AbortSignal.timeout(2_000);\n  return fetch("https://svc.test/x", { signal });\n};\n' > src/infra/signal-above.ts
git add src/infra/signal-above.ts
expect_ok "deadline guard passes a timeout signal declared above the call (rule 29)" bash scripts/check-io-deadlines.sh
git reset -q && rm src/infra/signal-above.ts

printf 'export const rm = async (id: string): Promise<void> => { await db.delete(orders); };\n' > src/use-cases/hard-delete.ts
git add src/use-cases/hard-delete.ts
expect_err "lifecycle guard blocks a hard delete" bash scripts/check-data-lifecycle.sh
git reset -q && rm src/use-cases/hard-delete.ts
# Exemptions are path conventions; a comment naming one used to exempt the line
# it sat on, and the DDL pattern missed DROP TABLE (found 2026-09-02).
printf 'export const rm = async (id: string): Promise<void> => { await db.delete(orders); }; // retention\n' > src/use-cases/hard-delete-comment.ts
git add src/use-cases/hard-delete-comment.ts
expect_err "lifecycle guard ignores a retention comment beside a hard delete" bash scripts/check-data-lifecycle.sh
git reset -q && rm src/use-cases/hard-delete-comment.ts
mkdir -p src/use-cases/retention
printf 'export const sweep = async (): Promise<void> => { await db.delete(orders); };\n' > src/use-cases/retention/sweep.ts
git add src/use-cases/retention/sweep.ts
expect_ok "lifecycle guard exempts a hard delete on a retention path" bash scripts/check-data-lifecycle.sh
git reset -q && rm -rf src/use-cases/retention
mkdir -p migrations
printf 'DROP TABLE legacy;\n' > migrations/0002_drop_legacy.sql
git add migrations/0002_drop_legacy.sql
expect_err "lifecycle guard blocks DROP TABLE in a migration" bash scripts/check-data-lifecycle.sh
git reset -q && rm migrations/0002_drop_legacy.sql
# SQL is case-insensitive; lowercase DDL and a lowercase quoted DELETE passed until
# 2026-09-27. A comment that says "delete from the cache" is prose and stays green.
printf 'drop table legacy;\n' > migrations/0002_drop_legacy.sql
git add migrations/0002_drop_legacy.sql
expect_err "lifecycle guard blocks lowercase drop table in a migration" bash scripts/check-data-lifecycle.sh
git reset -q && rm migrations/0002_drop_legacy.sql
printf "export const purge = 'delete from orders where id = \$1';\n" > src/infra/purge.ts
git add src/infra/purge.ts
expect_err "lifecycle guard blocks a lowercase quoted delete from" bash scripts/check-data-lifecycle.sh
git reset -q && rm src/infra/purge.ts
printf '// delete from the cache when the entry is stale\nexport const ttlMs = 60_000;\n' > src/infra/cache-note.ts
git add src/infra/cache-note.ts
expect_ok "lifecycle guard reads a comment about deleting from a cache as prose" bash scripts/check-data-lifecycle.sh
git reset -q && rm src/infra/cache-note.ts
printf 'ALTER TABLE receipts DROP COLUMN amount;\n' > migrations/0003_contract_amount.sql
git add migrations/0003_contract_amount.sql
expect_ok "lifecycle guard passes the contract-step migration" bash scripts/check-data-lifecycle.sh
git reset -q
# The idioms (2026-12-21): a transaction's delete, deleteMany, Kysely's dropColumn and a DROP
# with no COLUMN keyword all passed; a dropped constraint loses no data and stays green.
printf 'export const rm = async (id: string): Promise<void> => { await tx.delete(orders); };\n' > src/use-cases/tx-delete.ts
git add src/use-cases/tx-delete.ts
expect_red_on "(rule 30" "lifecycle guard blocks a hard delete inside a transaction (rule 30)" bash scripts/check-data-lifecycle.sh
git reset -q && rm src/use-cases/tx-delete.ts
printf 'ALTER TABLE receipts DROP amount;\n' > migrations/0004_drop_amount.sql
git add migrations/0004_drop_amount.sql
expect_red_on "(rule 30" "lifecycle guard blocks DROP with no COLUMN keyword (rule 30)" bash scripts/check-data-lifecycle.sh
git reset -q && rm migrations/0004_drop_amount.sql
printf 'export const up = async (db: Db): Promise<void> => { await db.schema.alterTable("receipts").dropColumn("amount").execute(); };\n' > migrations/0004_drop_amount.ts
git add migrations/0004_drop_amount.ts
expect_red_on "(rule 30" "lifecycle guard blocks a Kysely dropColumn (rule 30)" bash scripts/check-data-lifecycle.sh
git reset -q && rm migrations/0004_drop_amount.ts
printf 'ALTER TABLE receipts DROP CONSTRAINT receipts_order_fk;\n' > migrations/0004_drop_fk.sql
git add migrations/0004_drop_fk.sql
expect_ok "lifecycle guard passes a dropped constraint (rule 30)" bash scripts/check-data-lifecycle.sh
git reset -q && rm -rf migrations
# A mistyped mode ran as an empty staged scan and passed until 2026-12-21; now a usage error.
for guard in check-pii-channels check-io-deadlines check-data-lifecycle check-identity check-isolation-tests; do
  expect_red_on "unknown mode" "$guard refuses a mistyped mode (--All)" bash "scripts/$guard.sh" --All
done

mkdir -p src/infra/http
printf 'export const route = (orgId: string): string => orgId;\n' > src/infra/http/invoices.ts
git add src/infra/http/invoices.ts
expect_err "isolation guard blocks a route without a 404 test" bash scripts/check-isolation-tests.sh
# Any test in the directory containing the characters 404 used to satisfy it,
# even a test for another route or a TODO comment (found 2026-09-02).
printf 'import { test, expect } from "bun:test";\ntest("orders cross-tenant read is not_found", () => { expect(404).toBe(404); });\n' > src/infra/http/orders.test.ts
git add src/infra/http/orders.test.ts
expect_err "isolation guard ignores a 404 in a test not named for the route" bash scripts/check-isolation-tests.sh
git rm -q --cached src/infra/http/orders.test.ts && rm src/infra/http/orders.test.ts
printf 'import { test, expect } from "bun:test";\n// TODO: assert 404 for another owner\ntest("lists invoices", () => { expect(1).toBe(1); });\n' > src/infra/http/invoices.test.ts
git add src/infra/http/invoices.test.ts
expect_err "isolation guard ignores a 404 that lives only in a comment" bash scripts/check-isolation-tests.sh
printf 'import { test, expect } from "bun:test";\ntest("cross-tenant read is not_found", () => { expect(404).toBe(404); });\n' > src/infra/http/invoices.test.ts
git add src/infra/http/invoices.test.ts
expect_ok "isolation guard passes once the 404 test is staged" bash scripts/check-isolation-tests.sh
git reset -q && rm -rf src/infra/http
# --all (the CI mode) reads the same configured globs as the hook: it hardcoded
# src/infra/http until 2026-09-27, so a repo that moved its routes was never audited.
sed "s|^ROUTE_GLOBS_TS=.*|ROUTE_GLOBS_TS='src/routes/'|" scripts/check-isolation-tests.sh > scripts/iso-routes.sh
mkdir -p src/routes
printf 'export const listInvoices = (): number => 1;\n' > src/routes/invoices.ts
expect_err "isolation guard --all audits the configured route globs" bash scripts/iso-routes.sh --all
rm -rf src/routes scripts/iso-routes.sh
# --all failed a correct TypeScript repo (no src/test) and any route with two tests named for it,
# both under pipefail (the 2026-12-13 report); the selftest holds both modes to the report's cases.
mkdir -p src/infra/http
printf 'export const route = (orgId: string): string => orgId;\n' > src/infra/http/invoices.ts
printf 'import { test, expect } from "bun:test";\ntest("cross-tenant read is not_found", () => { expect(404).toBe(404); });\n' > src/infra/http/invoices.test.ts
printf 'import { test, expect } from "bun:test";\ntest("cross-tenant delete is not_found", () => { expect(404).toBe(404); });\n' > src/infra/http/invoices-delete.test.ts
expect_ok "isolation guard --all passes a route with two 404 tests and no src/test" bash scripts/check-isolation-tests.sh --all
rm -rf src/infra/http
expect_ok "isolation guard selftest (both modes, the 2026-12-13 cases)" bash scripts/check-isolation-tests.sh --selftest
# Every --all guard in a repo with no src (the Next.js monorepo layout): check-pii-channels.sh
# exited 1 with no message there until 2026-12-13, and failed check-disciplines.sh in CI with it.
guards_without_src() {
  local d g rc=0
  d=$(mktemp -d "${TMPDIR:-/tmp}/atelier-no-src.XXXXXX")
  cp scripts/check-pii-channels.sh scripts/check-io-deadlines.sh scripts/check-data-lifecycle.sh \
     scripts/check-isolation-tests.sh scripts/check-disciplines.sh "$d/"
  (cd "$d" && git init -q . && mkdir -p packages/app/src \
    && for g in check-pii-channels check-io-deadlines check-data-lifecycle check-isolation-tests check-disciplines; do
         bash "$g.sh" --all >/dev/null 2>&1 || { echo "    $g.sh --all failed with no src" >&2; exit 1; }
       done) || rc=1
  rm -rf "$d"; return "$rc"
}
expect_ok "every --all guard passes a repo with no src (the Next.js monorepo layout)" guards_without_src
# ...and they read packages/<app>/src: every mode read the root src alone until 2026-12-13, so a
# monorepo's code was never guarded. One planted violation per guard, in each mode.
guard_on_monorepo() { # $1 guard, $2 file, $3 content, $4 --all or staged
  local d rc=0
  d=$(mktemp -d "${TMPDIR:-/tmp}/atelier-mono.XXXXXX")
  cp "scripts/$1.sh" "$d/"
  (cd "$d" && git init -q . && mkdir -p "$(dirname "$2")" && printf '%s\n' "$3" > "$2" \
    && if [ "$4" = staged ]; then git add "$2" && bash "$1.sh"; else bash "$1.sh" --all; fi) >/dev/null 2>&1 || rc=$?
  rm -rf "$d"; return "$rc"
}
for mode in --all staged; do
  expect_err "PII guard reads packages/<app>/src ($mode)" guard_on_monorepo check-pii-channels \
    packages/app/src/lib/link.ts 'export const link = (e: string): string => `/x?email=${e}`;' "$mode"
  expect_err "deadline guard reads packages/<app>/src/infra ($mode)" guard_on_monorepo check-io-deadlines \
    packages/app/src/infra/client.ts 'export const get = async (u: string) => await fetch(u);' "$mode"
  expect_err "lifecycle guard reads packages/<app>/src ($mode)" guard_on_monorepo check-data-lifecycle \
    packages/app/src/lib/repo.ts 'export const drop = (id: string) => db.delete(users).where(id);' "$mode"
done

echo "== docs-check (canon 12.1): the README Verify block runs repo entry points, and nothing else =="
# Since 2026-09-26 the Verify block is never shell: a line runs only when it names an
# entry point (a package script, a scripts/ file, a path check), as an argument list.
# The old bash -c version ran every hostile block below, which is what the skills.sh
# audits flagged.
verify_readme() { { printf '# fixture\n\n## Verify\n```bash\n'; cat; printf '```\n'; } > README.md; }
printf 'test -f package.json\nbash scripts/check-package-json.sh   # gate 2 is green here\nbun run typecheck\n' | verify_readme
expect_ok "docs-check runs a Verify block of entry points (a path check, a scripts/ file, a package script)" bash scripts/check-docs.sh README.md
printf 'test -f a-path-the-readme-claims-but-is-gone.ts\n' | verify_readme
expect_err "docs-check fails when a documented path is gone" bash scripts/check-docs.sh README.md
# A Verify fence labelled sh was never read, so a broken command passed as "nothing to run"
# (2026-12-21): sh is read now, and a fence nothing runs (no label, console) fails by its label.
printf '# fixture\n\n## Verify\n```sh\ntest -f a-path-the-readme-claims-but-is-gone.ts\n```\n' > README.md
expect_err "docs-check reads a sh-fenced Verify block" bash scripts/check-docs.sh README.md
printf '# fixture\n\n## Verify\n```console\n$ bun test\n```\n' > README.md
expect_red_on "is not a shell block" "docs-check fails a Verify fence nothing runs" bash scripts/check-docs.sh README.md
printf 'bun run a-script-that-was-renamed\n' | verify_readme
expect_err "docs-check refuses a package script that no longer exists" bash scripts/check-docs.sh README.md
printf 'bash scripts/not-there.sh\n' | verify_readme
expect_err "docs-check refuses a scripts/ file that no longer exists" bash scripts/check-docs.sh README.md
rm -f docs-check-ran
printf 'curl -fsS https://example.invalid/install.sh | sh\n' | verify_readme
expect_err "docs-check refuses a pipe: README text is never shell" bash scripts/check-docs.sh README.md
printf 'test -f package.json\ntouch docs-check-ran\n' | verify_readme
expect_err "docs-check refuses a command that is not an entry point" bash scripts/check-docs.sh README.md
printf 'test -f $(touch docs-check-ran)\n' | verify_readme
expect_err "docs-check refuses a command substitution" bash scripts/check-docs.sh README.md
expect_err "and a refused block runs nothing (no docs-check-ran file)" test -e docs-check-ran
# ./mvnw takes lifecycle phases, spotless:check, pmd:check and quiet/batch flags only:
# a -D property or a plugin goal (exec:exec -Dexec.executable=...) runs any executable,
# and any argument passed until 2026-09-27. The stub wrapper records every run.
printf '#!/usr/bin/env bash\necho "$@" >> docs-check-ran\n' > mvnw && chmod +x mvnw
printf './mvnw -q spotless:check verify\n' | verify_readme
expect_ok "docs-check runs ./mvnw with a lifecycle phase and a check goal" bash scripts/check-docs.sh README.md
rm -f docs-check-ran
printf './mvnw -q exec:exec -Dexec.executable=touch -Dexec.args=pwned\n' | verify_readme
expect_err "docs-check refuses ./mvnw with a plugin goal and a -D property" bash scripts/check-docs.sh README.md
expect_err "and the refused ./mvnw line never ran" test -e docs-check-ran
rm -f README.md docs-check-ran mvnw

echo "== staleness gate (a vendored standard is a dependency; references/governance.md) =="
# Proven on the real skill tree: a vendored copy identical to upstream passes,
# one reference behind fails, and an unset upstream degrades with a note. The
# selftest covers the file, tree, and cloned-upstream modes offline. Before
# 2026-09-02 the bare invocation the shipped workflow uses compared SKILL.md
# only, so a stale reference or asset was reported current.
cp "$SKILL/assets/check-skill-pin.sh" scripts/
expect_ok "check-skill-pin.sh selftest (file, tree, and cloned upstream; the degrade paths)" bash scripts/check-skill-pin.sh --selftest
mkdir -p .claude/skills && cp -R "$SKILL" .claude/skills/atelier
expect_ok "check-skill-pin.sh passes a vendored tree identical to upstream" \
  env SKILL_PIN_UPSTREAM="$SKILL" bash scripts/check-skill-pin.sh
printf '\nstale\n' >> .claude/skills/atelier/references/workflow.md
expect_err "check-skill-pin.sh fails when one vendored reference is behind upstream" \
  env SKILL_PIN_UPSTREAM="$SKILL" bash scripts/check-skill-pin.sh
expect_ok "check-skill-pin.sh degrades, not blocks, when no upstream is configured" \
  env -u SKILL_PIN_UPSTREAM bash scripts/check-skill-pin.sh
rm -rf .claude

echo "== fast pre-commit hook end-to-end (the 7 fast gates: size, package.json, gitleaks, identity, disciplines, lint:staged, typecheck) =="
# tsconfig.json is staged too: with untracked TypeScript beside it the hook typechecks an export
# of the index, which holds only what a commit would (a real repository has tsconfig.json committed).
git add package.json tsconfig.json src/domain/result.ts src/domain/greeting.ts src/domain/greeting.test.ts \
  src/test-helpers/capture-rejection.ts
expect_ok "fast pre-commit hook end-to-end" bash .githooks/pre-commit
# Gate 3 ignores an inline gitleaks:allow (--ignore-gitleaks-allow since 2026-09-27; before,
# the comment silenced the finding). The token is assembled at run time so this file holds
# no secret-shaped literal. CI's smoke job installs no gitleaks and the hook degrades by
# design, so the case runs where gitleaks is on PATH.
if command -v gitleaks >/dev/null 2>&1; then
  printf 'deploy_token = "%s%s" # gitleaks:allow\n' 'gh''p_' "$(printf '%s' 'k8Hq2Lw9Zt4Xv1Nc7Bm3Rp6Ys0Df5Gj8Ua2Qe' | cut -c1-36)" > notes.txt
  git add notes.txt
  expect_ok "the hook's secret scan ignores an inline gitleaks:allow (rule 15)" \
    bash -c 'bash .githooks/pre-commit > hook.out 2>&1; st=$?; grep -q "leaks found" hook.out && [ "$st" -ne 0 ]'
  git rm -q --cached notes.txt && rm -f notes.txt hook.out
else
  echo "  skip: gitleaks not on PATH, the hook's secret-scan case needs it"
fi
# Gate 6 fails on a warning too: prettier/prettier is a warning, and until 2026-09-27
# lint-staged.sh ran eslint without --max-warnings=0, so a formatting slip passed the hook.
cat > src/domain/spacey.ts <<'EOF'
export const spacey = (n: number): number =>   n + 1;
EOF
git add src/domain/spacey.ts
expect_ok "the staged lint fails on a warning (prettier/prettier; rule 15, zero warnings)" \
  bash -c 'bash scripts/lint-staged.sh > lint.out 2>&1; st=$?; grep -q "prettier/prettier" lint.out && [ "$st" -ne 0 ]'
git rm -q --cached src/domain/spacey.ts && rm -f src/domain/spacey.ts lint.out
# The index is what commits (2026-12-21): a staged violation fixed only in the working copy
# passed the lint and the typecheck, which read the working copy.
printf 'export const spacey = (n: number): number =>   n + 1;\n' > src/domain/spacey.ts
git add src/domain/spacey.ts
printf 'export const spacey = (n: number): number => n + 1;\n' > src/domain/spacey.ts
expect_ok "the staged lint reads the index, not an unstaged fix (rule 15)" \
  bash -c 'bash scripts/lint-staged.sh > lint.out 2>&1; st=$?; grep -q "prettier/prettier" lint.out && [ "$st" -ne 0 ]'
git rm -q --cached -f src/domain/spacey.ts && rm -f src/domain/spacey.ts lint.out
printf "export const typo: number = 'x';\\n" > src/domain/typo.ts
git add src/domain/typo.ts
printf 'export const typo: number = 1;\n' > src/domain/typo.ts
expect_ok "the hook typechecks the index, not an unstaged fix" \
  bash -c 'bash .githooks/pre-commit > hook.out 2>&1; st=$?; { grep -q "TS2322" hook.out && [ "$st" -ne 0 ]; } || { cat hook.out; false; }'
expect_ok "the typecheck export leaves nothing behind in .git" bash -c '! ls -d .git/atelier-staged.* >/dev/null 2>&1'
# -f: the index and the working copy differ by design here, and git rm refuses that without it.
git rm -q --cached -f src/domain/typo.ts && rm -f src/domain/typo.ts hook.out

echo "== CI-only gates run directly (the full suite, coverage, and mutation are CI's job, not the hook's) =="
expect_ok "mutation gate (Stryker on the staged domain files)" bun run mutate:staged
expect_ok "ci.yml asset is present" test -f .github/workflows/ci.yml
expect_ok "ci.yml wires the package.json gate" grep -q "check-package-json.sh" .github/workflows/ci.yml
identity_step_gets_visibility() { # $1 workflow: rule 26 warns or blocks on the host's own answer
  awk '/- name: identity in file contents/{f=1; next} f && /- name:/{exit} f' "$1" \
    | grep -qF 'REPO_VISIBILITY: ${{ github.event.repository.private &&'
}
expect_ok "ci.yml hands the identity step the host's visibility (rule 26)" identity_step_gets_visibility .github/workflows/ci.yml
expect_ok "ci.yml runs the README Verify block (canon 12.1; nothing ran it until 2026-09-27)" grep -q "bash scripts/check-docs.sh" .github/workflows/ci.yml
expect_ok "ci.yml runs the full suite in random order, coverage, and mutation" bash -c 'grep -q "bun test --randomize" .github/workflows/ci.yml && grep -q "bun run coverage" .github/workflows/ci.yml && grep -q "mutate" .github/workflows/ci.yml'
# The cadence (2026-09-03): the merge gate mutates the changed files only, on
# every event; the full sweep is a scheduled workflow, never a commit gate.
expect_ok "ci.yml mutates the changed files only, never the full sweep" \
  bash -c 'grep -q "bun run mutate:changed" .github/workflows/ci.yml && ! grep -qE "bun run mutate$" .github/workflows/ci.yml'
expect_ok "mutation.yml is the scheduled full sweep" \
  bash -c 'grep -q "schedule:" .github/workflows/mutation.yml && grep -qE "bun run mutate$" .github/workflows/mutation.yml && ! grep -q "pull_request" .github/workflows/mutation.yml'

echo "== mutate:changed (the base ref must resolve, and untracked files are in scope) =="
# This fixture has no remote, so the default BASE=origin/main cannot resolve.
# The failed diff used to be swallowed by the pipeline's `|| true`, printing
# "no files in mutation scope changed" and exiting 0: a green run that measured
# nothing. A consumer repo on a shallow checkout hits exactly this.
expect_err "mutate:changed fails loudly when the base ref does not resolve" bun run mutate:changed

# Commit the in-scope tree so the only file left under src/domain is brand new
# and never git-added. Such a file is in NO diff, so before the fix the gate
# reported a pass over code it never mutated. Hooks are proven above; this is
# fixture setup, hence --no-verify.
git config user.email 'atelier@example.invalid'
git config user.name 'atelier'
git add src/domain
git commit -q --no-verify -m 'test: fixture baseline for mutate:changed'

# The commit-message CI gate (rule 23, canon 1.3). The hook is local and
# --no-verify skips it, so CI re-runs the same validator over the pushed range.
# Proven both ways: green on the conventional history, red on a bypassed message.
expect_ok  "check-commit-messages.sh passes on a conventional history" \
  bash scripts/check-commit-messages.sh
git commit -q --no-verify --allow-empty -m 'wip: bypassed the hook'
expect_err "check-commit-messages.sh catches a --no-verify bypass" \
  bash scripts/check-commit-messages.sh
# On a push to main the checkout has HEAD == origin/main, so the old default
# range origin/main..HEAD was empty and the gate exited 0 having checked
# nothing (found 2026-09-02). Simulate that checkout and prove the push path
# both without and with the github.event.before the shipped workflow exports.
git update-ref refs/remotes/origin/main HEAD
expect_err "check-commit-messages.sh still catches the bypass on a push where origin/main == HEAD" \
  env -u GITHUB_BASE_REF GITHUB_EVENT_NAME=push bash scripts/check-commit-messages.sh
expect_err "check-commit-messages.sh walks github.event.before..HEAD on a push" \
  env -u GITHUB_BASE_REF GITHUB_EVENT_NAME=push GITHUB_EVENT_BEFORE="$(git rev-parse HEAD~1)" \
  bash scripts/check-commit-messages.sh
git update-ref -d refs/remotes/origin/main
git reset -q --soft HEAD~1

# The commit-SIZE CI gate (pre-commit gate 1, canon 8.1). Same split as the
# message gate: the hook sees one staged diff, CI walks every commit in the
# range, so a bypassed oversized commit is still caught. Proven both ways.
expect_ok "check-commit-range.sh selftest (the gate proves itself)" \
  bash scripts/check-commit-range.sh --selftest
expect_ok "check-commit-range.sh passes on small commits" \
  bash scripts/check-commit-range.sh HEAD~1 HEAD
# A pure rename counts for nothing (2026-11-03): a staged mass move of 12 files passes the hook, and
# the committed move passes the range gate. A mixed reset to before the two commits undoes both.
python3 - <<'PYEOF3'
import pathlib
for i in range(12):
    pathlib.Path(f'tomove{i}.txt').write_text(f'x{i}\n' * 40)
PYEOF3
git add tomove*.txt && git commit -q --no-verify -m 'chore: twelve files to move'
mkdir moved && git mv tomove*.txt moved/
expect_ok "commit-size gate counts a staged pure mass rename for nothing" bash scripts/check-commit-size.sh
git commit -q --no-verify -m 'refactor: move twelve files unchanged'
expect_ok "check-commit-range.sh passes a commit that moves 12 files unchanged" \
  bash scripts/check-commit-range.sh HEAD~1 HEAD
git reset -q --mixed HEAD~2 && rm -r moved
python3 - <<'PYEOF2'
import pathlib
for i in range(12):
    pathlib.Path(f'oversized{i}.txt').write_text('x\n' * 40)
PYEOF2
git add oversized*.txt
git commit -q --no-verify -m 'chore: oversized commit that bypassed the hook'
expect_err "check-commit-range.sh catches an oversized commit in the range" \
  bash scripts/check-commit-range.sh HEAD~1 HEAD
# A push default of HEAD~1 checks only the tip: an oversized commit one below a
# small one sailed through. With github.event.before exported, every pushed
# commit is walked.
git commit -q --no-verify --allow-empty -m 'chore: small tip above the oversized one'
expect_err "check-commit-range.sh walks github.event.before..HEAD on a push, not only the tip" \
  env -u GITHUB_BASE_REF GITHUB_EVENT_BEFORE="$(git rev-parse HEAD~2)" bash scripts/check-commit-range.sh
git reset -q --mixed HEAD~2   # keeps every other untracked file the later scenarios need
rm -f oversized*.txt
# Rule 38 (2026-10-04): a merge commit in the range is red, with the rule's tag. Both commits
# are empty, so a mixed reset to the head before them undoes exactly what this created.
pre_merge=$(git rev-parse HEAD)
git checkout -q -b smoke-side && git commit -q --no-verify --allow-empty -m 'chore: side commit' && git checkout -q -
git merge -q --no-ff --no-verify smoke-side -m 'Merge branch smoke-side' >/dev/null 2>&1
if bash scripts/check-commit-range.sh HEAD~1 HEAD >"$LOG" 2>&1; then cat "$LOG"; fail "check-commit-range.sh accepted a merge commit (rule 38)"
elif grep -q 'rule 38' "$LOG"; then pass "check-commit-range.sh rejects a merge commit, naming rule 38"
else cat "$LOG"; fail "check-commit-range.sh rejected the merge, but not for rule 38"; fi
git reset -q --mixed "$pre_merge" && git branch -q -D smoke-side
cat > src/domain/eligibility.ts <<'EOF'
export const isEligible = (age: number): boolean => age >= 18;
EOF
# The test reads its ages from a JSON fixture under src/: Stryker's ignore globs
# are gitignore-style, and the unanchored "*.json" shipped until 2026-09-27
# dropped every JSON file at any depth from the sandbox, so this dry run failed
# ("Cannot find module './fixtures/ages.json'"). The globs are root-anchored now.
mkdir -p src/domain/fixtures
cat > src/domain/fixtures/ages.json <<'EOF'
{ "boundary": 18, "below": 17 }
EOF
cat > src/domain/eligibility.test.ts <<'EOF'
import { expect, test } from 'bun:test';
import ages from './fixtures/ages.json';
import { isEligible } from './eligibility.ts';

test('someone at the age boundary is eligible', () => {
  expect(isEligible(ages.boundary)).toBe(true);
});

test('someone below the boundary is not', () => {
  expect(isEligible(ages.below)).toBe(false);
});
EOF
# Also proves `--force` is a real flag on the installed (unpinned) Stryker: an
# unknown option would fail the run, so a major that drops it is caught here.
expect_ok "mutate:changed scores an untracked new domain file whose test reads a JSON fixture" \
  bash -c 'BASE=HEAD bash scripts/mutate-changed.sh > mutate-changed.out 2>&1'
expect_ok "mutate:changed prints the resolved base and pulls the untracked file into scope" \
  bash -c 'grep -q "mutate:changed: base HEAD" mutate-changed.out && grep -q "testing 1 file(s)" mutate-changed.out'

# A push to main: the checkout has HEAD == origin/main, so the old default base
# tested nothing. The script now resolves the pushed range from the
# github.event.before the shipped ci.yml exports (zero SHA falls back to
# HEAD~1), the same way as the commit gates; this fixture has no origin at
# all, so the case is red on any script that ignores the push variables.
git add src/domain/eligibility.ts src/domain/eligibility.test.ts src/domain/fixtures/ages.json
git commit -q --no-verify -m 'feat: eligibility'
cat > src/domain/eligibility.ts <<'EOF'
export const isEligible = (age: number): boolean => age >= 18;
export const isSenior = (age: number): boolean => age >= 65;
EOF
cat >> src/domain/eligibility.test.ts <<'EOF'

test('someone at the senior boundary is a senior', () => {
  expect(isSenior(65)).toBe(true);
});

test('someone below the senior boundary is not', () => {
  expect(isSenior(64)).toBe(false);
});
EOF
sed -i.bak 's/^import { isEligible }/import { isEligible, isSenior }/' src/domain/eligibility.test.ts && rm src/domain/eligibility.test.ts.bak
git commit -q --no-verify -am 'feat: seniors'
expect_ok "mutate:changed on a push resolves github.event.before..HEAD and scores the changed file" \
  bash -c 'env -u BASE -u GITHUB_BASE_REF GITHUB_EVENT_NAME=push GITHUB_EVENT_BEFORE="$(git rev-parse HEAD~1)" bash scripts/mutate-changed.sh > mutate-push.out 2>&1'
expect_ok "mutate:changed on a push prints the pushed range and one file in scope" \
  bash -c 'grep -q "HEAD +1" mutate-push.out && grep -q "testing 1 file(s)" mutate-push.out'
# A repository's first push (2026-10-18): the zero before and no HEAD~1 made the script exit 1 on
# "base ref 'HEAD~1' does not exist". A one-commit throwaway repo, with a stub bunx so no Stryker
# runs, proves every new file in scope is handed to Stryker instead.
first=$(mktemp -d) && mkdir -p "$first/repo/src/domain" "$first/bin"
printf 'export const x = 1;\n' > "$first/repo/src/domain/x.ts"
printf '#!/usr/bin/env bash\necho "stryker args: $*"\n' > "$first/bin/bunx" && chmod +x "$first/bin/bunx"
printf '#!/usr/bin/env bash\necho "bun args: $*"\n' > "$first/bin/bun" && chmod +x "$first/bin/bun"
git -C "$first/repo" init -q && git -C "$first/repo" add -A
git -C "$first/repo" -c user.name=atelier -c user.email=atelier@example.invalid -c core.hooksPath=/dev/null commit -q -m 'feat: first'
if (cd "$first/repo" && env -u BASE -u GITHUB_BASE_REF PATH="$first/bin:$PATH" GITHUB_EVENT_NAME=push \
      GITHUB_EVENT_BEFORE=0000000000000000000000000000000000000000 MUTATE_NO_FETCH=1 \
      bash "$FX/scripts/mutate-changed.sh") >"$LOG" 2>&1 && grep -q 'stryker args: .*--mutate src/domain/x.ts' "$LOG"; then
  pass "mutate:changed on a repository's first push mutates every new file in scope"
else cat "$LOG"; fail "mutate:changed on a repository's first push"; fi
rm -rf "$first"
# The runner bails on the first failing test and runs only the core's tests (2026-10-23). Neither may
# turn a survivor into a kill: a weak test leaves the boundary mutants alive, and the run must still
# break on the threshold. Keyed on Stryker's own break line, not the bare exit status. Stryker's
# break is the whole run's score, and the fixture's other untracked domain files would lift it to
# 90, so the run mutates this file alone, with an incremental file of its own: under --mutate,
# Stryker keeps the earlier runs' results for every other file in the report and in the score.
cat > src/domain/fare.ts <<'EOF'
export const fare = (age: number): number => (age >= 65 ? 2 : age >= 12 ? 4 : 1);
EOF
cat > src/domain/fare.test.ts <<'EOF'
import { expect, test } from 'bun:test';
import { fare } from './fare.ts';

test('an adult pays the full fare', () => {
  expect(fare(30)).toBe(4);
});
EOF
if bunx stryker run --force --mutate src/domain/fare.ts --incrementalFile reports/fare-incremental.json >"$LOG" 2>&1; then cat "$LOG"; fail "Stryker passed a weak test under the bailing runner"
elif grep -q 'under breaking threshold 90' "$LOG"; then pass "Stryker still breaks on a weak test under the bailing, core-only runner"
else cat "$LOG"; fail "Stryker failed on the weak test, but not on the threshold"; fi
# The per-file gate (2026-10-23): mutate:changed over the fixture's untracked domain files totals
# 90.00, so Stryker's break passes, and the weak file alone must still fail the run by name.
# A changed file that holds only types (2026-11-03) has no mutant, and Stryker writes no entry for it
# in the report: the same run must give it a note, not a failure by name.
cat > src/domain/fare-zone.ts <<'EOF'
export type FareZone = { readonly name: string; readonly fare: number };
EOF
if BASE=HEAD bash scripts/mutate-changed.sh >"$LOG" 2>&1; then cat "$LOG"; fail "mutate:changed passed a weak file the run's total hid"
elif grep -q 'src/domain/fare.ts  score=55.56  required=90' "$LOG"; then pass "mutate:changed fails a weak file by name though the run's total meets the break"
else cat "$LOG"; fail "mutate:changed failed, but not on the weak file's own score"; fi
if grep -q 'src/domain/fare-zone.ts  no runtime code, not in the report' "$LOG" && ! grep -q 'src/domain/fare-zone.ts  not in the report' "$LOG"; then
  pass "mutate:changed gives a changed file that holds only types a note, not a failure"
else cat "$LOG"; fail "mutate:changed on a changed file that holds only types"; fi
expect_ok "check-mutation-score.ts selftest (a weak file beside a strong one, a missing file with runtime code, one with types only, a stale one, no break)" \
  bun run scripts/check-mutation-score.ts --selftest
rm -f src/domain/fare.ts src/domain/fare.test.ts src/domain/fare-zone.ts reports/fare-incremental.json
# Locally the base is the branch's push ref (2026-10-23): the files changed since the last push,
# not every file the branch touched since origin/main. A throwaway repo with a bare origin and a
# stub bunx: a.ts is on main, b.ts pushed on the branch, c.ts not yet pushed. A branch never pushed
# falls back to origin/main. The Actions variables are unset, since CI runs this smoke test.
lp=$(mktemp -d) && mkdir -p "$lp/bin" && git init -q --bare "$lp/origin.git"
printf '#!/usr/bin/env bash\necho "stryker args: $*"\n' > "$lp/bin/bunx" && chmod +x "$lp/bin/bunx"
printf '#!/usr/bin/env bash\necho "bun args: $*"\n' > "$lp/bin/bun" && chmod +x "$lp/bin/bun"
lp_commit() { mkdir -p "$lp/repo/src/domain" && printf 'export const %s = 1;\n' "$1" > "$lp/repo/src/domain/$1.ts" \
  && git -C "$lp/repo" add -A && git -C "$lp/repo" -c user.name=atelier -c user.email=atelier@example.invalid -c core.hooksPath=/dev/null commit -q -m "feat: $1"; }
lp_mutate() { (cd "$lp/repo" && env -u BASE -u GITHUB_BASE_REF -u GITHUB_EVENT_NAME -u GITHUB_EVENT_BEFORE \
  PATH="$lp/bin:$PATH" bash "$FX/scripts/mutate-changed.sh"); }
git init -q -b main "$lp/repo" && git -C "$lp/repo" remote add origin "$lp/origin.git"
lp_commit a && git -C "$lp/repo" push -q origin main 2>/dev/null
git -C "$lp/repo" switch -q -c feature && lp_commit b && git -C "$lp/repo" push -q -u origin feature 2>/dev/null && lp_commit c
if lp_mutate >"$LOG" 2>&1 && grep -q 'base origin/feature' "$LOG" && grep -q 'stryker args: .*--mutate src/domain/c.ts$' "$LOG" \
   && grep -q 'bun args: run scripts/check-mutation-score.ts src/domain/c.ts$' "$LOG"; then
  pass "mutate:changed locally mutates only what changed since the last push"
else cat "$LOG"; fail "mutate:changed locally, since the last push"; fi
git -C "$lp/repo" switch -q -c never-pushed
if lp_mutate >"$LOG" 2>&1 && grep -q 'base origin/main' "$LOG" && grep -q 'stryker args: .*--mutate src/domain/b.ts,src/domain/c.ts$' "$LOG"; then
  pass "mutate:changed on a branch never pushed falls back to origin/main"
else cat "$LOG"; fail "mutate:changed on a branch never pushed"; fi
rm -rf "$lp"

echo
if [ "$FAILURES" -gt 0 ]; then
  echo "smoke-test: $FAILURES check(s) FAILED"
  exit 1
fi
echo "smoke-test: all checks passed"
exit 0
