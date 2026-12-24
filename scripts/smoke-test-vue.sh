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

echo "== planted violations =="
sed -i.bak "s/'A-2')/'A-9')/" src/page/orders-page.test.ts && rm src/page/orders-page.test.ts.bak
expect_red "a wrong expectation on a mounted page fails" "A-9" bun run test
git checkout -q -- src/page/orders-page.test.ts
printf 'export const n: number = "x";\n' > src/lib/bad-type.ts
printf '<script setup lang="ts">\nimport ActionButton from "../components/atoms/action-button/index.vue";\n</script>\n<template><ActionButton :label="1" /></template>\n' > src/page/bad-props.vue
bun run typecheck >"$LOG" 2>&1 || true
if grep -q 'bad-type.ts' "$LOG" && grep -q 'bad-props.vue' "$LOG"; then pass "typecheck rejects a type error in a script and a wrong prop in a template"; else tail -20 "$LOG"; fail "typecheck missed a planted type error"; fi
rm src/lib/bad-type.ts src/page/bad-props.vue

# $1 path, $2 rule id, $3 words of the message, $4 content (script body, or a whole SFC)
: > "$FX.expected"
plant() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$4" > "$1"; printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$FX.expected"; }
script() { printf '<script setup lang="ts">\n%s\n</script>\n\n<template>\n  <p>x</p>\n</template>' "$1"; }
template() { printf '<script setup lang="ts"></script>\n\n<template>\n  %s\n</template>' "$1"; }
S=no-restricted-syntax I=@typescript-eslint/no-restricted-imports A=src/components/atoms P=src/page L=src/lib
plant $L/r01.ts $S 'rule 1' 'export const a = class {};'
plant $P/r01.vue $S 'rule 1' "$(script 'class A {}
const a = new A();')"
plant $L/r02.ts func-style '' 'export function a(): number { return 1; }'
plant $L/r03.ts @typescript-eslint/consistent-type-definitions '' 'export interface A { a: string }'
plant $P/r04.vue no-console '' "$(script "console.log('x');")"
plant $L/r06.ts @typescript-eslint/explicit-function-return-type '' 'export const a = (n: number) => n;'
plant $L/r07.ts $S 'rule 7' "import { type Ref, ref } from 'vue'; export const a: Ref = ref(1);"
plant $L/r12.ts $S 'rule 12' 'export const a = import.meta.env.VITE_A;'
plant $L/r13.test.ts $I 'rule 13' "import { mock } from 'bun:test'; mock();"
plant $L/r13b.test.ts $I 'rules 5 and 13' "import { vi } from 'vitest'; vi.fn();"
plant $L/r13c.test.ts $S 'rule 13' "import { expect } from 'bun:test'; expect(1).toHaveBeenCalledWith(1);"
plant $L/r15.ts @typescript-eslint/ban-ts-comment '' '// @ts-expect-error planted
export const a = 1;'
plant $P/r15a.vue local/no-template-suppressions 'rule 15' "$(template '<!-- @vue-ignore --><p>x</p>')"
plant $P/r15b.vue vue/no-v-html '' "$(template '<!-- eslint-disable-next-line vue/no-v-html -->
  <p v-html="1" />')"
plant $L/composables/r17.ts $S 'rule 17' 'export const a = (): void => { try { a(); } catch { a(); } };'
plant $L/r18.ts $S 'rule 18' 'export const a = (x: number) => (y: number): number => x + y;'
plant $A/r21a.vue $I 'only `computed`' "$(script "import { ref } from 'vue'; ref(1);")"
plant $A/r21b.vue $S 'No composable' "$(script 'useOrders();')"
plant $A/r21c.vue $S 'defineModel' "$(script 'defineModel<string>();')"
plant $A/r21d.vue $I 'No router' "$(script "import { useRouter } from 'vue-router'; useRouter();")"
plant $A/r21e.vue $I 'application code' "$(script "import { ok } from '../../lib/result.ts'; ok(1);")"
plant $A/r21f.vue $S 'browser globals' "$(script "window.scrollTo(0, 0);")"
plant $A/r21g.vue $S 'fetch is called only' "$(script "void fetch('/a');")"
plant $P/r21h.vue $S 'fetch is called only' "$(script "void fetch('/a');")"
plant $A/r21i.vue $I 'No translation' "$(script "import { useI18n } from 'vue-i18n'; useI18n();")"
plant $P/r22a.vue vue/no-restricted-syntax 'rule 22' "$(template '<p class="p-4">x</p>')"
plant $P/r22b.vue vue/no-restricted-syntax 'rule 22' "$(template '<p :style="{ margin: 0 }">x</p>')"
plant $P/r22c.vue vue/no-restricted-block 'rule 22' "$(template '<p>x</p>')
<style>p { margin: 0; }</style>"
plant $L/r27.ts $S 'rule 27' 'export const to = (email: string): object => ({ path: "/a", query: { email } });'
plant $L/r35.ts complexity '' 'export const a = (n: number): boolean => n === 1 || n === 2 || n === 3 || n === 4 || n === 5 || n === 6 || n === 7 || n === 8 || n === 9 || n === 10 || n === 11;'
plant $A/r37a.vue $I 'rule 37' "$(script "import X from '../organisms/order-list/index.vue'; void X;")"
plant src/components/molecules/r37b.vue $I 'rule 37' "$(script "import X from '../organisms/order-list/index.vue'; void X;")"
plant $L/r37c.ts $I 'rule 37' "import X from '../page/orders-page.vue'; export const a = X;"
plant $L/r37d.ts $I 'test-helpers' "import { x } from '../test-helpers/x.ts'; export const a = x;"
plant $P/sfc1.vue vue/component-api-style '' '<script lang="ts">
export default { data: () => ({ a: 1 }) };
</script>'
plant $P/sfc2.vue vue/block-lang '' '<script setup>
const a = 1;
</script>'
plant $P/sfc3.vue vue/define-props-declaration '' "$(script "defineProps({ a: String });")"
plant $P/sfc4.vue vue/no-setup-props-reactivity-loss '' "$(script 'const props = defineProps<{ a: string }>();
const a = props.a;')"
plant $A/a11y1.vue vuejs-accessibility/click-events-have-key-events '' "$(template '<div @click="() => {}">x</div>')"
plant $A/a11y2.vue vuejs-accessibility/alt-text '' "$(template '<img src="/a.png" />')"
plant $A/a11y3.vue vuejs-accessibility/form-control-has-label '' "$(template '<input type="text" />')"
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

echo "== shared gates read .vue files =="
mkdir -p src/lib/gateway
printf '<script setup lang="ts">\nconst to = `/users?email=${user.email}`;\n</script>\n' > src/page/leak.vue
expect_red "privacy gate, whole tree" "rule 27" bash scripts/check-disciplines.sh --all
git add src/page/leak.vue; expect_red "privacy gate, staged" "rule 27" bash scripts/check-disciplines.sh
git reset -q -- src/page/leak.vue; rm src/page/leak.vue
printf '<script setup lang="ts">\nvoid fetch("/a");\n</script>\n' > src/lib/gateway/late.vue
expect_red "deadline gate, whole tree" "rule 29" bash scripts/check-disciplines.sh --all
git add src/lib/gateway/late.vue; expect_red "deadline gate, staged" "rule 29" bash scripts/check-disciplines.sh
git reset -q -- src/lib/gateway/late.vue; rm src/lib/gateway/late.vue
printf '<script setup lang="ts">\nvoid db.delete(users);\n</script>\n' > src/page/drop.vue
expect_red "data lifecycle gate, whole tree" "rule 30" bash scripts/check-disciplines.sh --all
rm src/page/drop.vue
printf '<script setup lang="ts">\nconsole.log(1);\n</script>\n' > src/page/log.vue; git add src/page/log.vue
expect_red "staged lint reads a .vue file" "no-console" bash scripts/lint-staged.sh

echo
if [ "$FAILURES" -eq 0 ]; then echo "smoke-test-vue: all checks passed"; else echo "smoke-test-vue: $FAILURES failure(s)"; exit 1; fi
