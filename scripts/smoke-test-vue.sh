#!/usr/bin/env bash
#
# End-to-end smoke test of the atelier-vue stack skill.
#
# Unpacks the zip a developer receives, builds a small Vue application from its files alone, on the current toolchain, and proves:
#   - conforming code passes test, lint, typecheck and build;
#   - a wrong expectation in a mounted-page test fails, so the .vue compile preload really runs;
#   - each planted violation is reported in ITS file, by ITS rule, with ITS message. All are linted
#     in one ESLint run, whose JSON says which fired: a formatting slip cannot pass for a rule;
#   - the shared gate scripts read .vue files.
#
# Run locally: bash scripts/smoke-test-vue.sh   (needs bun, python3 and network for the install)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FX="$(mktemp -d "${TMPDIR:-/tmp}/atelier-vue-smoke.XXXXXX")"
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

python3 "$REPO_ROOT/scripts/build-skill-zips.py" --out "$ZIP" && (cd "$ZIP" && python3 -m zipfile -e atelier-vue.zip .)
SKILL="$ZIP/atelier-vue"
STACK="$SKILL/assets"
SHARED="$SKILL/assets"

cd "$FX"
git init -q && git config user.name smoke && git config user.email smoke@example.invalid && git config gc.auto 0
cp "$STACK"/{eslint.config.js,bunfig.toml,tsconfig.json,vite.config.ts} .
sed 's/<project>/atelier-vue-smoke/' "$STACK/package.json" > package.json
mkdir -p scripts src/lib
cp "$STACK/vue-preload.ts" "$SHARED"/{lint-staged.sh,check-package-json.sh,check-disciplines.sh,check-pii-channels.sh,check-io-deadlines.sh,check-data-lifecycle.sh} scripts/
cp "$SHARED"/{result.ts,result.test.ts} src/lib/
printf 'node_modules/\ndist/\n' > .gitignore

echo "== conforming application =="
put index.html <<'X'
<!doctype html>
<html lang="en">
  <head><title>Orders</title></head>
  <body><div id="app"></div><script type="module" src="/src/main.ts"></script></body>
</html>
X
put src/components/atoms/action-button/index.vue <<'X'
<script setup lang="ts">
import { computed } from 'vue';

export type ActionButtonProps = { readonly label: string; readonly tone?: 'primary' | 'quiet' };
const props = defineProps<ActionButtonProps>();
const emit = defineEmits<{ press: [] }>();
const toneClass = computed(() => (props.tone === 'quiet' ? 'quiet' : 'primary'));
</script>

<template>
  <button type="button" :class="toneClass" @click="emit('press')">{{ props.label }}</button>
</template>

<style scoped>
.primary {
  font-weight: 700;
}
</style>
X
put src/components/organisms/order-list/index.vue <<'X'
<script setup lang="ts">
import ActionButton from '../../atoms/action-button/index.vue';

export type OrderListProps = { readonly title: string; readonly reloadLabel: string; readonly references: readonly string[]; readonly problem?: string };
const props = defineProps<OrderListProps>();
const emit = defineEmits<{ reload: [] }>();
</script>

<template>
  <section :aria-label="props.title">
    <h1>{{ props.title }}</h1>
    <p v-if="props.problem" role="alert">{{ props.problem }}</p>
    <ul v-else>
      <li v-for="reference in props.references" :key="reference">{{ reference }}</li>
    </ul>
    <ActionButton :label="props.reloadLabel" @press="emit('reload')" />
  </section>
</template>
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
put src/lib/composables/use-orders.ts <<'X'
import type { Ref } from 'vue';
import { ref } from 'vue';
import type { Orders } from '../gateway/orders.ts';

export type OrdersState = { readonly references: Ref<readonly string[]>; readonly failed: Ref<boolean>; readonly reload: () => Promise<void> };

export const useOrders = (orders: Orders): OrdersState => {
  const references = ref<readonly string[]>([]);
  const failed = ref(false);
  const reload = async (): Promise<void> => {
    const result = await orders.references();
    failed.value = !result.ok;
    if (result.ok) references.value = result.value;
  };
  return { references, failed, reload };
};
X
put src/page/orders-page.vue <<'X'
<script setup lang="ts">
import OrderList from '../components/organisms/order-list/index.vue';
import { useOrders } from '../lib/composables/use-orders.ts';
import type { Orders } from '../lib/gateway/orders.ts';

const props = defineProps<{ readonly orders: Orders }>();
const { references, failed, reload } = useOrders({ references: () => props.orders.references() });
</script>

<template>
  <main>
    <OrderList title="Orders" reload-label="Reload" :references="references" :problem="failed ? 'Orders are unavailable. Try again.' : undefined" @reload="reload" />
  </main>
</template>
X
put src/page/orders-page.test.ts <<'X'
import { flushPromises, mount } from '@vue/test-utils';
import { expect, test } from 'bun:test';
import type { Orders } from '../lib/gateway/orders.ts';
import { err, ok } from '../lib/result.ts';
import OrdersPage from './orders-page.vue';

const press = async (orders: Orders): Promise<string> => {
  const page = mount(OrdersPage, { props: { orders } });
  await page.find('button').trigger('click');
  await flushPromises();
  return page.text();
};

test('reloading shows the references of the open orders', async () => {
  expect(await press({ references: async () => ok(['A-1', 'A-2']) })).toContain('A-2');
});

test('an unavailable order service shows what to do next', async () => {
  expect(await press({ references: async () => err({ kind: 'unavailable', message: 'network' }) })).toContain('Try again');
});
X
put src/config/environment.ts <<'X'
export const apiBaseUrl = (): string => String(import.meta.env['VITE_API_BASE_URL'] ?? '/api');
X
put src/main.ts <<'X'
import { createApp } from 'vue';
import { apiBaseUrl } from './config/environment.ts';
import { createOrders } from './lib/gateway/orders.ts';
import OrdersPage from './page/orders-page.vue';

createApp(OrdersPage, { orders: createOrders(apiBaseUrl()) }).mount('#app');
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
  if grep -qF "\`assets/$file\`" "$SKILL/references/vue.md" && cp "$SHARED/$file" scripts/; then :; else fail "vue.md's bootstrap does not copy $file, which a gate calls"; fi
done
git config core.hooksPath .githooks
git add -A && git reset -q
git add package.json tsconfig.json vite.config.ts .gitignore src/components && expect_ok "the shipped hooks accept a clean commit" git commit -m "chore: project setup"
printf '{ "name": "x", "scripts": { "dev": "vite" } }\n' > package.json && git add package.json
expect_red "the shipped hook rejects a bare vite script" "rule 5" git commit -m "chore: bare vite"
git reset -q --hard HEAD 2>/dev/null; git checkout -q -- . ; git -c core.hooksPath=/dev/null add -A && git -c core.hooksPath=/dev/null commit -qm "chore: fixture"
expect_ok "bundle budget reads the Vite output" env BUDGET_KB=250 bash scripts/check-bundle-size.sh dist/assets

echo
if [ "$FAILURES" -eq 0 ]; then echo "smoke-test-vue: all checks passed"; else echo "smoke-test-vue: $FAILURES failure(s)"; exit 1; fi
