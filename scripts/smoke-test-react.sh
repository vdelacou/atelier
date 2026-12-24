#!/usr/bin/env bash
#
# End-to-end smoke test of the atelier-react stack skill.
#
# Unpacks the zip a developer receives, builds a small React application from its files alone, on the current toolchain, and proves:
#   - conforming code passes test, lint, typecheck and build;
#   - a wrong expectation in a mounted-page test fails, so the DOM preload really runs;
#   - each planted violation is reported in ITS file, by ITS rule, with ITS message. All are linted
#     in one ESLint run, whose JSON says which fired: a formatting slip cannot pass for a rule;
#   - the shared gate scripts read .tsx files.
#
# Run locally: bash scripts/smoke-test-react.sh   (needs bun, python3 and network for the install)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FX="$(mktemp -d "${TMPDIR:-/tmp}/atelier-react-smoke.XXXXXX")"
LOG="$FX.log"
ZIP="$FX.zip.d"
FAILURES=0
trap 'rm -rf "$FX" "$LOG" "$ZIP" 2>/dev/null || true' EXIT
pass() { echo "  ok:   $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }
expect_ok() { local d="$1"; shift; if "$@" >"$LOG" 2>&1; then pass "$d"; else tail -60 "$LOG"; fail "$d"; fi; }
# red only for the named reason: $2 must appear in the output
expect_red() {
  local d="$1" tag="$2"; shift 2
  if "$@" >"$LOG" 2>&1; then tail -30 "$LOG"; fail "$d (it passed)"
  elif grep -qF -- "$tag" "$LOG"; then pass "$d"
  else tail -30 "$LOG"; fail "$d (failed, but not on '$tag')"; fi
}
put() { mkdir -p "$(dirname "$1")"; cat > "$1"; }

python3 "$REPO_ROOT/scripts/build-skill-zips.py" --out "$ZIP" && (cd "$ZIP" && python3 -m zipfile -e atelier-react.zip .)
SKILL="$ZIP/atelier-react"
STACK="$SKILL/assets"
SHARED="$SKILL/assets"

cd "$FX"
git init -q && git config user.name smoke && git config user.email smoke@example.invalid && git config gc.auto 0
cp "$STACK"/{eslint.config.js,bunfig.toml,tsconfig.json,vite.config.ts} .
sed 's/<project>/atelier-react-smoke/' "$STACK/package.json" > package.json
mkdir -p scripts src/lib
cp "$STACK/dom-preload.ts" "$SHARED"/{lint-staged.sh,check-package-json.sh,check-disciplines.sh,check-pii-channels.sh,check-io-deadlines.sh,check-data-lifecycle.sh} scripts/
cp "$SHARED"/{result.ts,result.test.ts} src/lib/
printf 'node_modules/\ndist/\n' > .gitignore

echo "== conforming application =="
put index.html <<'X'
<!doctype html>
<html lang="en">
  <head><title>Orders</title></head>
  <body><div id="app"></div><script type="module" src="/src/main.tsx"></script></body>
</html>
X
put src/components/atoms/action-button/index.tsx <<'X'
import type { FC } from 'react';

export type ActionButtonProps = { readonly label: string; readonly tone?: 'primary' | 'quiet'; readonly onPress: () => void };

const toneClass: Record<NonNullable<ActionButtonProps['tone']>, string> = { primary: 'button-primary', quiet: 'button-quiet' };

export const ActionButton: FC<ActionButtonProps> = ({ label, tone = 'primary', onPress }) => (
  <button type="button" className={toneClass[tone]} onClick={onPress}>
    {label}
  </button>
);
X
put src/components/organisms/order-list/index.tsx <<'X'
import type { FC } from 'react';
import { ActionButton } from '../../atoms/action-button/index.tsx';

export type OrderListProps = {
  readonly title: string;
  readonly reloadLabel: string;
  readonly references: readonly string[];
  readonly problem?: string;
  readonly onReload: () => void;
};

export const OrderList: FC<OrderListProps> = ({ title, reloadLabel, references, problem, onReload }) => (
  <section aria-label={title}>
    <h1>{title}</h1>
    {problem === undefined ? (
      <ul>
        {references.map((reference) => (
          <li key={reference}>{reference}</li>
        ))}
      </ul>
    ) : (
      <p role="alert">{problem}</p>
    )}
    <ActionButton label={reloadLabel} onPress={onReload} />
  </section>
);
X
put src/lib/gateway/orders.ts <<'X'
import type { Result } from '../result.ts';
import { err, ok } from '../result.ts';

export type OrdersError = { readonly kind: 'unavailable'; readonly message: string };
export type Orders = { readonly references: () => Promise<Result<readonly string[], OrdersError>> };

const isReferences = (value: unknown): value is readonly string[] => Array.isArray(value) && value.every((item) => typeof item === 'string');

export const createOrders = (baseUrl: string): Orders => ({
  references: async () => {
    try {
      const response = await fetch(`${baseUrl}/orders`, { signal: AbortSignal.timeout(5000) });
      const body: unknown = await response.json();
      return response.ok && isReferences(body) ? ok(body) : err({ kind: 'unavailable', message: `status ${response.status}` });
    } catch {
      return err({ kind: 'unavailable', message: 'network' });
    }
  },
});
X
put src/lib/hooks/use-orders.ts <<'X'
import { useState } from 'react';
import type { Orders } from '../gateway/orders.ts';

export type OrdersState = { readonly references: readonly string[]; readonly failed: boolean; readonly reload: () => Promise<void> };

export const useOrders = (orders: Orders): OrdersState => {
  const [references, setReferences] = useState<readonly string[]>([]);
  const [failed, setFailed] = useState(false);
  const reload = async (): Promise<void> => {
    const result = await orders.references();
    setFailed(!result.ok);
    if (result.ok) setReferences(result.value);
  };
  return { references, failed, reload };
};
X
put src/page/orders-page.tsx <<'X'
import type { FC } from 'react';
import { OrderList } from '../components/organisms/order-list/index.tsx';
import type { Orders } from '../lib/gateway/orders.ts';
import { useOrders } from '../lib/hooks/use-orders.ts';

export type OrdersPageProps = { readonly orders: Orders };

export const OrdersPage: FC<OrdersPageProps> = ({ orders }) => {
  const { references, failed, reload } = useOrders(orders);
  return (
    <main>
      <OrderList title="Orders" reloadLabel="Reload" references={references} problem={failed ? 'Orders are unavailable. Try again.' : undefined} onReload={() => void reload()} />
    </main>
  );
};
X
put src/page/orders-page.test.tsx <<'X'
import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { expect, test } from 'bun:test';
import type { Orders } from '../lib/gateway/orders.ts';
import { err, ok } from '../lib/result.ts';
import { OrdersPage } from './orders-page.tsx';

const press = async (orders: Orders): Promise<void> => {
  render(<OrdersPage orders={orders} />);
  await userEvent.click(screen.getByRole('button', { name: 'Reload' }));
};

test('reloading shows the references of the open orders', async () => {
  await press({ references: async () => ok(['A-1', 'A-2']) });
  const items = await screen.findAllByRole('listitem');
  expect(items.map((item) => item.textContent)).toEqual(['A-1', 'A-2']);
});

test('an unavailable order service shows what to do next', async () => {
  await press({ references: async () => err({ kind: 'unavailable', message: 'network' }) });
  const alert = await screen.findByRole('alert');
  expect(alert.textContent).toContain('Try again');
});
X
put src/config/environment.ts <<'X'
export const apiBaseUrl = (): string => String(import.meta.env['VITE_API_BASE_URL'] ?? '/api');
X
put src/main.tsx <<'X'
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { apiBaseUrl } from './config/environment.ts';
import { createOrders } from './lib/gateway/orders.ts';
import { OrdersPage } from './page/orders-page.tsx';

const root = document.querySelector('#app');
if (root) {
  createRoot(root).render(
    <StrictMode>
      <OrdersPage orders={createOrders(apiBaseUrl())} />
    </StrictMode>
  );
}
X
expect_ok "install on current versions" bun install
git add -A
# independent checks, side by side
for step in test lint typecheck build; do
  ( rc=0; bun run "$step" >"$LOG.$step" 2>&1 || rc=$?; echo "$rc" >"$LOG.$step.rc" ) &
done
wait
for step in test lint typecheck build; do
  if [ "$(cat "$LOG.$step.rc")" = 0 ]; then pass "$step passes on conforming code"; else tail -60 "$LOG.$step"; fail "$step on conforming code"; fi
  rm -f "$LOG.$step" "$LOG.$step.rc"
done
expect_ok "package.json gate accepts bunx vite" bash scripts/check-package-json.sh
expect_ok "discipline gates pass" bash scripts/check-disciplines.sh --all

# Bootstrap steps 2-4 copy every script the hook, package.json and CI call, and nothing is missing.
mkdir -p .githooks && cp "$SHARED/pre-commit" "$SHARED/commit-msg" .githooks/ && chmod +x .githooks/*
for name in $(grep -ohE 'scripts/[a-z-]+\.(sh|ts|py)' "$STACK/ci.yml" "$STACK/package.json" "$SHARED/pre-commit" "$SHARED/check-disciplines.sh" "$SHARED/claude-settings.json" | sort -u); do
  file="${name#scripts/}"
  if grep -qF "\`assets/$file\`" "$SKILL/references/react.md" && cp "$SHARED/$file" scripts/; then :; else fail "react.md's bootstrap does not copy $file, which a gate calls"; fi
done
git config core.hooksPath .githooks
git add -A && git reset -q
git add package.json tsconfig.json vite.config.ts .gitignore src/components && expect_ok "the shipped hooks accept a clean commit" git commit -m "chore: project setup"
printf '{ "name": "x", "scripts": { "dev": "vite" } }\n' > package.json && git add package.json
expect_red "the shipped hook rejects a bare vite script" "rule 5" git commit -m "chore: bare vite"
git reset -q --hard HEAD 2>/dev/null; git checkout -q -- . ; git -c core.hooksPath=/dev/null add -A && git -c core.hooksPath=/dev/null commit -qm "chore: fixture"
expect_ok "bundle budget reads the Vite output" env BUDGET_KB=250 bash scripts/check-bundle-size.sh dist/assets

echo "== planted violations =="
sed -i.bak "s/toEqual(\['A-1', 'A-2'\])/toEqual(['A-9'])/" src/page/orders-page.test.tsx && rm src/page/orders-page.test.tsx.bak
expect_red "a wrong expectation on a mounted page fails" "A-9" bun run test
git checkout -q -- src/page/orders-page.test.tsx
printf 'export const n: number = "x";\n' > src/lib/bad-type.ts
printf 'import { ActionButton } from "../components/atoms/action-button/index.tsx";\nexport const a = <ActionButton label={1} onPress={() => {}} />;\n' > src/page/bad-props.tsx
bun run typecheck >"$LOG" 2>&1 || true
if grep -q 'bad-type.ts' "$LOG" && grep -q 'bad-props.tsx' "$LOG"; then pass "typecheck rejects a type error in a script and a wrong prop in JSX"; else tail -20 "$LOG"; fail "typecheck missed a planted type error"; fi
rm src/lib/bad-type.ts src/page/bad-props.tsx

# $1 path, $2 rule id, $3 words of the message, $4 content
: > "$FX.expected"
plant() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$4" > "$1"; printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$FX.expected"; }
S=no-restricted-syntax I=@typescript-eslint/no-restricted-imports A=src/components/atoms P=src/page L=src/lib
plant $L/r01.ts $S 'rule 1' 'export const a = class {};'
plant $P/r01.tsx $S 'rule 1' 'export class A {}'
plant $L/r02.ts func-style '' 'export function a(): number { return 1; }'
plant $L/r03.ts @typescript-eslint/consistent-type-definitions '' 'export interface A { a: string }'
plant $P/r04.tsx no-console '' "console.log('x');"
plant $L/r06.ts @typescript-eslint/explicit-function-return-type '' 'export const a = (n: number) => n;'
plant $L/r07.ts $S 'rule 7' "import { type FC, useState } from 'react'; export const a: [FC, unknown] = [() => null, useState];"
plant $L/r12.ts $S 'rule 12' 'export const a = import.meta.env.VITE_A;'
plant $L/r13.test.ts $I 'rule 13' "import { mock } from 'bun:test'; mock();"
plant $L/r13b.test.tsx $I 'rules 5 and 13' "import { vi } from 'vitest'; vi.fn();"
plant $L/r13c.test.tsx $S 'rule 13' "import { expect } from 'bun:test'; expect(1).toHaveBeenCalledWith(1);"
plant $L/r15.ts @typescript-eslint/ban-ts-comment '' '// @ts-expect-error planted
export const a = 1;'
plant $P/r15.tsx react/no-danger '' '// eslint-disable-next-line react/no-danger
export const A = <p dangerouslySetInnerHTML={{ __html: "x" }} />;'
plant $L/hooks/r17.ts $S 'rule 17' 'export const a = (): void => { try { a(); } catch { a(); } };'
plant $L/r18.ts $S 'rule 18' 'export const a = (x: number) => (y: number): number => x + y;'
plant $A/r21a.tsx $I 'only types and Fragment' "import { useState } from 'react'; useState(1);"
plant $A/r21a2.tsx $S 'No hook' "import * as React from 'react'; React.useState(1);"
plant $A/r21b.tsx $S 'No hook' "useOrders();"
plant $A/r21c.tsx $S 'No hook' "use(context);"
plant $A/r21d.tsx $I 'No router' "import { Link } from 'react-router'; void Link;"
plant $A/r21e.tsx $I 'application code' "import { ok } from '../../lib/result.ts'; ok(1);"
plant $A/r21f.tsx $S 'browser globals' "window.scrollTo(0, 0);"
plant $A/r21g.tsx $S 'fetch is called only' "void fetch('/a');"
plant $P/r21h.tsx $S 'fetch is called only' "void fetch('/a');"
plant $A/r21i.tsx $I 'No translation' "import { useTranslation } from 'react-i18next'; useTranslation();"
plant $P/r22a.tsx $S 'rule 22' 'export const a = <p className="p-4">x</p>;'
plant $P/r22b.tsx $S 'rule 22' 'export const a = <p style={{ margin: 0 }}>x</p>;'
plant $L/r22c.tsx $S 'rule 22' 'export const a = <p className="p-4">x</p>;'
plant $L/r27.ts $S 'rule 27' 'export const to = (email: string): object => ({ path: "/a", query: { email } });'
plant $L/r35.ts complexity '' 'export const a = (n: number): boolean => n === 1 || n === 2 || n === 3 || n === 4 || n === 5 || n === 6 || n === 7 || n === 8 || n === 9 || n === 10 || n === 11;'
plant $A/r37a.tsx $I 'rule 37' "import { OrderList } from '../organisms/order-list/index.tsx'; void OrderList;"
plant src/components/molecules/r37b.tsx $I 'rule 37' "import { OrderList } from '../organisms/order-list/index.tsx'; void OrderList;"
plant $L/r37c.ts $I 'rule 37' "import { OrdersPage } from '../page/orders-page.tsx'; export const a = OrdersPage;"
plant $L/r37d.ts $I 'test-helpers' "import { x } from '../test-helpers/x.ts'; export const a = x;"
plant $L/hooks/use-r1.ts react-hooks/rules-of-hooks '' "import { useState } from 'react'; export const useA = (on: boolean): void => { if (on) useState(1); };"
plant $L/hooks/use-r2.tsx react-hooks/exhaustive-deps '' "import { useEffect } from 'react'; export const useA = (go: () => void): void => { useEffect(() => { go(); }, []); };"
plant $A/key1.tsx react/jsx-key '' 'export const a = [1].map((n) => <p>{n}</p>);'
plant $A/key2.tsx react/no-array-index-key '' 'export const a = [1].map((n, index) => <p key={index}>{n}</p>);'
plant $A/type1.tsx react/button-has-type '' 'export const a = <button>x</button>;'
plant $A/a11y1.tsx jsx-a11y/click-events-have-key-events '' 'export const a = <div onClick={() => {}}>x</div>;'
plant $A/a11y2.tsx jsx-a11y/alt-text '' 'export const a = <img src="/a.png" />;'
plant $A/a11y3.tsx jsx-a11y/control-has-associated-label '' 'export const a = <button type="button" />;'
bun x eslint --format json > "$FX.json" 2>"$LOG" || true
python3 - "$FX.json" "$FX.expected" "$FX" <<'PY' >"$LOG" || FAILURES=$((FAILURES + 1))
import json, os, sys
found = {os.path.relpath(f['filePath'], os.path.realpath(sys.argv[3])).replace(os.sep, '/'): f['messages'] for f in json.load(open(sys.argv[1], encoding='utf-8'))}
bad = 0
for line in open(sys.argv[2], encoding='utf-8'):
    path, rule, words = line.rstrip('\n').split('\t')
    hits = [m for m in found.get(path, []) if m['ruleId'] == rule and words in m['message']]
    bad += not hits
    print(f"  {'ok:  ' if hits else 'FAIL:'} lint rejects {path} ({rule})" + ('' if hits else f" got {sorted({str(m['ruleId']) + ' ' + m['message'][:90] for m in found.get(path, [])})}"))
sys.exit(1 if bad else 0)
PY
cat "$LOG"; rm -f "$FX.json" "$FX.expected"
git clean -fdq src

echo "== shared gates read .tsx files =="
printf 'export const to = `/users?email=${user.email}`;\n' > src/page/leak.tsx && git add src/page/leak.tsx
expect_red "privacy gate, staged" "rule 27" bash scripts/check-disciplines.sh
git reset -q -- src/page/leak.tsx; rm src/page/leak.tsx
printf 'void fetch("/a");\n' > src/lib/gateway/late.ts
expect_red "deadline gate, whole tree" "rule 29" bash scripts/check-disciplines.sh --all
rm src/lib/gateway/late.ts
printf 'console.log(1);\n' > src/page/log.tsx; git add src/page/log.tsx
expect_red "staged lint reads a .tsx file" "no-console" bash scripts/lint-staged.sh

echo
if [ "$FAILURES" -eq 0 ]; then echo "smoke-test-react: all checks passed"; else echo "smoke-test-react: $FAILURES failure(s)"; exit 1; fi
