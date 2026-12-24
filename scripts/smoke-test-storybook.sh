#!/usr/bin/env bash
#
# End-to-end smoke test of the atelier-storybook-vue and atelier-storybook-react skills.
#
# Unpacks the zip a developer receives, follows its setup steps on the current toolchain, and proves:
#   - the story file printed in the reference passes lint, typecheck, build and the browser check;
#   - each planted fault is reported by the browser check under its own tag and story, from ONE build;
#   - each planted story mistake is rejected by its own lint rule and message, from ONE ESLint run.
#
# Run locally: bash scripts/smoke-test-storybook.sh vue|react
#   (needs bun, python3, network for the install, and the libraries of a headless Chromium)
set -euo pipefail

FW="${1:-}"
case "$FW" in
  vue) CODE=ts TYPES="vue-tsc" PKG=@storybook/vue3-vite ;;
  react) CODE=tsx TYPES="tsc" PKG=@storybook/react-vite ;;
  *) echo "usage: smoke-test-storybook.sh vue|react" >&2; exit 2 ;;
esac
NAME="atelier-storybook-$FW"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FX="$(mktemp -d "${TMPDIR:-/tmp}/$NAME-smoke.XXXXXX")"
LOG="$FX.log"
ZIP="$FX.zip.d"
FAILURES=0
trap 'rm -rf "$FX" "$LOG" "$ZIP" 2>/dev/null || true' EXIT
pass() { echo "  ok:   $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }
expect_ok() { local d="$1"; shift; if "$@" >"$LOG" 2>&1; then pass "$d"; else tail -60 "$LOG"; fail "$d"; fi; }
put() { mkdir -p "$(dirname "$1")"; cat > "$1"; }

python3 "$REPO_ROOT/scripts/build-skill-zips.py" --out "$ZIP" && (cd "$ZIP" && python3 -m zipfile -e "$NAME.zip" .)
SKILL="$ZIP/$NAME"
A="$SKILL/assets"
cd "$FX"

echo "== setup from the zip =="
mkdir -p scripts .storybook src/lib
cp "$A"/{eslint.config.js,tsconfig.json,vite.config.ts,bunfig.toml,storybook.eslint.js} .
cp "$A"/*-preload.ts "$A"/{check-stories.ts,check-package-json.sh} scripts/
cp "$A/storybook-main.ts" .storybook/main.ts && cp "$A/storybook-preview.ts" .storybook/preview.ts
printf 'node_modules/\ndist/\nstorybook-static/\n' > .gitignore
python3 - "$A" <<'PY'
import json, sys
assets = sys.argv[1]
package = json.load(open(f'{assets}/package.json'))
for key, more in json.load(open(f'{assets}/storybook-package.json')).items():
    package[key].update(more)
package['name'] = 'storybook-smoke'
json.dump(package, open('package.json', 'w', newline='\n'), indent=2)

def edit(path, changes):
    text = open(path, encoding='utf-8').read()
    for old, new in changes:
        assert text.count(old) == 1, f'{path}: {old!r} found {text.count(old)} times'
        text = text.replace(old, new)
    open(path, 'w', encoding='utf-8', newline='\n').write(text)

edit('tsconfig.json', [('"include": ["src"', '"include": [".storybook", "src"')])
edit('eslint.config.js', [("import tsPlugin from 'typescript-eslint';\n", "import tsPlugin from 'typescript-eslint';\nimport stories from './storybook.eslint.js';\n"),
                          ("  layerZone('page', [], false),\n", "  layerZone('page', [], false),\n  ...stories,\n")])
PY
printf ':root {\n  --ink: #1a1a1a;\n  --surface: #fff;\n}\n' > src/components.tmp && mkdir -p src/components && mv src/components.tmp src/components/tokens.css
B=src/components/atoms/action-button
if [ "$FW" = vue ]; then
  put $B/index.vue <<'X'
<script setup lang="ts">
export type ActionButtonProps = { readonly label: string; readonly tone?: 'primary' | 'quiet' };
const props = defineProps<ActionButtonProps>();
const emit = defineEmits<{ press: [] }>();
</script>

<template>
  <button type="button" :class="props.tone ?? 'primary'" @click="emit('press')">{{ props.label }}</button>
</template>

<style scoped>
.primary {
  color: var(--surface);
  background: var(--ink);
}

.quiet {
  color: var(--ink);
  background: var(--surface);
}
</style>
X
else
  put $B/index.tsx <<'X'
import './styles.css';
import type { FC } from 'react';

export type ActionButtonProps = { readonly label: string; readonly tone?: 'primary' | 'quiet'; readonly onPress: () => void };

export const ActionButton: FC<ActionButtonProps> = ({ label, tone = 'primary', onPress }) => (
  <button type="button" className={`button-${tone}`} onClick={onPress}>
    {label}
  </button>
);
X
  printf '.button-primary {\n  color: var(--surface);\n  background: var(--ink);\n}\n\n.button-quiet {\n  color: var(--ink);\n  background: var(--surface);\n}\n' > $B/styles.css
fi
# the reference's own example is the conforming story, so the document cannot drift from working code
awk '/^```ts/{f=1; next} /^```/{if (f) exit} f' "$SKILL/references/storybook-$FW.md" > $B/index.stories.$CODE
bun install >"$LOG" 2>&1 || { tail -30 "$LOG"; exit 1; }
if [ "${CI:-}" = true ] && [ "$(uname -s)" = Linux ]; then DEPS=--with-deps; else DEPS=; fi
bunx --bun playwright install $DEPS --only-shell chromium >"$LOG" 2>&1 || { tail -30 "$LOG"; exit 1; }

echo "== conforming stories =="
expect_ok "package.json passes the shared gate" bash scripts/check-package-json.sh
(rc=0; bun run lint >"$FX.lint" 2>&1 || rc=$?; echo "$rc" >"$FX.lint.rc") &
(rc=0; bunx --bun $TYPES --noEmit >"$FX.types" 2>&1 || rc=$?; echo "$rc" >"$FX.types.rc") &
(rc=0; { bun run storybook:build && bun run storybook:check; } >"$FX.check" 2>&1 || rc=$?; echo "$rc" >"$FX.check.rc") &
wait
for step in lint types check; do
  if [ "$(cat "$FX.$step.rc")" = 0 ]; then pass "the reference's story passes: $step"; else tail -40 "$FX.$step"; fail "the reference's story passes: $step"; fi
done
if grep -q '^check-stories: 3 stories, 0 finding' "$FX.check"; then pass "all three stories were opened"; else fail "the check did not open three stories"; fi
rm -f "$FX".{lint,types,check}*

echo "== planted faults, one build =="
META="satisfies Meta<typeof ActionButton>"
if [ "$FW" = vue ]; then IMPORT="import ActionButton from './index.vue';" ARGS="label: 'Reload'"; else IMPORT="import { ActionButton } from './index.tsx';" ARGS="label: 'Reload', onPress: () => {}"; fi
if [ "$FW" = vue ]; then CRASH="render: () => ({ setup: () => { throw new Error('boom'); }, template: '<p>x</p>' })"; else CRASH="render: () => { throw new Error('boom'); }"; fi
put $B/index.stories.$CODE <<X
import type { Meta, StoryObj } from '$PKG';
import { expect } from 'storybook/test';
$IMPORT
const meta = { component: ActionButton, args: { $ARGS } } $META;
export default meta;
type Story = StoryObj<typeof meta>;
export const Good: Story = {};
export const NoLabel: Story = { args: { label: '' } };
export const TurnedOff: Story = { parameters: { a11y: { test: 'off' } } };
export const Softened: Story = { args: { label: '' }, parameters: { a11y: { test: 'todo' } } };
export const Remote: Story = { play: async () => { await Promise.allSettled([fetch('https://api.example.test/orders')]); } };
export const Missing: Story = { play: async () => { await fetch('/api/orders'); } };
export const WrongPlay: Story = { play: async ({ canvas }) => { await expect(canvas.getByRole('button')).toHaveTextContent('Save'); } };
export const Crash: Story = { $CRASH };
X
# a token that is too faint is a contrast fault of every story that uses it
M=src/components/atoms/faint-note
if [ "$FW" = vue ]; then
  put $M/index.vue <<'X'
<template><p class="faint">Saved</p></template>
<style scoped>.faint { color: #ccc; background: rgb(255 255 255); }</style>
X
  F="import FaintNote from './index.vue';"
  put src/components/atoms/lonely/index.vue <<<'<template><p>Alone</p></template>'
  LONELY=src/components/atoms/lonely/index.vue
else
  put $M/index.tsx <<<"export const FaintNote = () => <p style={{ color: '#ccc', background: 'rgb(255 255 255)' }}>Saved</p>;"
  F="import { FaintNote } from './index.tsx';"
  put src/components/atoms/lonely/index.tsx <<<'export const Lonely = () => <p>Alone</p>;'
  LONELY=src/components/atoms/lonely/index.tsx
fi
put $M/index.stories.$CODE <<X
$F
export default { component: FaintNote };
export const Only = {};
X
bun run storybook:build >"$LOG" 2>&1 || { tail -30 "$LOG"; fail "the planted Storybook builds"; }
rc=0; bun run storybook:check >"$LOG" 2>&1 || rc=$?
if [ "$rc" = 1 ]; then pass "the check fails on the planted Storybook"; else tail -30 "$LOG"; fail "the check exits 1 (it exited $rc)"; fi
found() { if grep -qE "$2" "$LOG"; then pass "$1"; else cat "$LOG"; fail "$1"; fi; }
found "a component with no story" "^no-story $LONELY:"
found "a button without a name" '^a11y button-name: .*\(atoms-action-button--no-label\)'
found "text without contrast" '^a11y color-contrast: .*\(atoms-faint-note--only\)'
found "a story that turns the check off" '^a11y no verdict: .*--turned-off\)'
found "a story that softens the check" '^a11y button-name: .*--softened\)'
found "a request to another host" '^network https://api.example.test/orders .*--remote\)'
found "a request to the application's own API" '^network /api/orders .*--missing\)'
found "a play function that throws" '^play .*--wrong-play\)'
found "a story that throws" '^render boom .*--crash\)'
found "a hex colour in a component" "^raw-colour $M/index\\.[a-z]+: #ccc"
found "a colour function in a component" "^raw-colour $M/index\\.[a-z]+: rgb\\("
if grep -q -- '--good)' "$LOG"; then cat "$LOG"; fail "the good story has a finding"; else pass "the good story beside them has none"; fi
rm -rf storybook-static/index.json && printf '{"v":5,"entries":{}}' > storybook-static/index.json
rm -rf src/components/atoms
rc=0; bun run storybook:check >"$LOG" 2>&1 || rc=$?
if [ "$rc" = 1 ] && grep -q '^check-stories: 0 stories, 0 finding' "$LOG"; then pass "an empty Storybook proves nothing, so it fails"; else tail "$LOG"; fail "an empty Storybook passed"; fi

echo "== planted story mistakes, one lint run =="
: > "$FX.expected"
plant() { put "src/components/atoms/$1/index.stories.$CODE" <<<"$4"; printf '%s\t%s\t%s\n' "atoms/$1/" "$2" "$3" >> "$FX.expected"; }
S=no-restricted-syntax
plant mock $S 'No mock in a story' "import { fn } from 'storybook/test'; export default { component: {}, args: { onPress: fn() } }; export const A = {};"
plant msw $S 'no network, gateway or page' "import { http } from 'msw'; export default { component: {} }; export const A = { args: { http } };"
plant gateway $S 'no network, gateway or page' "import { createOrders } from '../../../lib/gateway/orders.ts'; export default { component: {} }; export const A = { args: { createOrders } };"
plant net $S 'No network in a story' "export default { component: {} }; export const A = { play: async () => { await fetch('/x'); } };"
plant tuned $S 'never tuned or turned off' "export default { component: {} }; export const A = { parameters: { a11y: { disable: true } } };"
plant hidden $S 'No hidden or skipped story' "export default { component: {} }; export const A = { tags: ['!test'] };"
plant untyped storybook/meta-satisfies-type '' "export default { component: {} }; export const A = {};"
plant titled storybook/no-title-property-in-meta '' "export default { title: 'x', component: {} }; export const A = {};"
plant nocomponent storybook/csf-component '' "export default { args: {} }; export const A = {};"
plant suppressed $S 'No network in a story' "export default { component: {} }; /* eslint-disable */ export const A = { play: async () => { await fetch('/x'); } };"
bun node_modules/eslint/bin/eslint.js --format json src > "$FX.json" 2>"$LOG" || true
python3 - "$FX.json" "$FX.expected" <<'PY' >"$FX.verdict"
import json, sys
results = json.load(open(sys.argv[1], encoding='utf-8'))
for line in open(sys.argv[2], encoding='utf-8'):
    where, rule, words = line.rstrip('\n').split('\t')
    messages = [m for r in results if where in r['filePath'].replace('\\', '/') for m in r['messages']]
    hit = any(m['ruleId'] == rule and words in m['message'] for m in messages)
    print(f"{'ok' if hit else 'no'} lint: {where.split('/')[1]}, {rule}" + ('' if hit else f" (got {sorted({str(m['ruleId']) for m in messages})})"))
PY
[ "$(wc -l < "$FX.verdict")" -eq "$(wc -l < "$FX.expected")" ] || { tail -20 "$LOG"; fail "the lint run gave no verdict"; }
while read -r verdict words; do if [ "$verdict" = ok ]; then pass "$words"; else fail "$words"; fi; done < "$FX.verdict"
rm -f "$FX".{json,expected,verdict}

echo
if [ "$FAILURES" -eq 0 ]; then echo "smoke-test-storybook ($FW): all checks passed"; else echo "smoke-test-storybook ($FW): $FAILURES failure(s)"; exit 1; fi
