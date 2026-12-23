import pluginJs from '@eslint/js';
import prettier from 'eslint-plugin-prettier';
import securityPlugin from 'eslint-plugin-security';
import unicornPlugin from 'eslint-plugin-unicorn';
import vue from 'eslint-plugin-vue';
import vueA11y from 'eslint-plugin-vuejs-accessibility';
import { defineConfig, globalIgnores } from 'eslint/config';
import globals from 'globals';
import tsPlugin from 'typescript-eslint';

// ESLint REPLACES a rule's options when a second block matches the same file, it never merges
// them. So each list below is a constant, and every scoped block spreads all the lists it needs.

const TESTS = ['**/*.test.ts', 'src/test-helpers/**'];

// Hard rules 1, 7, 10, 13, 18: everywhere.
const STYLE_BANS = [
  { selector: 'ClassDeclaration', message: 'No class keyword (hard rule 1; rule 10 for error classes): a module of arrow functions and typed records.' },
  { selector: 'ClassExpression', message: 'No class keyword (hard rule 1): a module of arrow functions and typed records.' },
  { selector: 'ImportSpecifier[importKind="type"]', message: 'Type-only imports on their own line: `import type { Foo } from ...` (hard rule 7).' },
  {
    selector: 'VariableDeclarator[id.name!=/^create[A-Z]/] > ArrowFunctionExpression > ArrowFunctionExpression.body',
    message: 'No curried arrow chains; the DI factory `createX = (deps) => (input) => ...` is the one exemption (hard rule 18).',
  },
  {
    selector: 'MemberExpression[property.name=/^(toHaveBeen(Last|Nth)?Called|toBeCalled|toHave(Last|Nth)?Returned)/]',
    message: 'No call-recording assertions: a hand-written fake records what it received and the test asserts on that record (hard rule 13).',
  },
];
// Hard rule 27: a route query is a query string.
const QUERY_PII_BAN = {
  selector: 'Property[key.name="query"] > ObjectExpression > Property[key.name=/(email|phone|ssn|token|password|secret|iban|birthdate|address|surname|(first|last|full)_?name)$/i]',
  message: 'No personal data in a route query, it is a URL: carry an opaque id, or keep the value in state (hard rule 27).',
};
// Hard rule 12: the environment is read and validated once.
const ENV_BAN = { selector: 'MemberExpression[object.type="MetaProperty"][property.name="env"]', message: 'import.meta.env is read only in src/config, which validates it (hard rule 12).' };
// Hard rules 16, 29: network IO lives in one place, behind a port.
const FETCH_BAN = {
  selector: 'CallExpression[callee.name="fetch"], CallExpression[callee.object.name=/^(window|globalThis|self)$/][callee.property.name="fetch"]',
  message: 'fetch is called only in src/lib/gateway, behind a port that returns a Result (hard rules 16 and 21).',
};
// Hard rule 17.
const TRY_BAN = { selector: 'TryStatement', message: 'try/catch is quarantined to src/lib/gateway; pages, components and composables read the Result (hard rule 17).' };
const APP_BANS = [...STYLE_BANS, QUERY_PII_BAN, ENV_BAN, FETCH_BAN];

const MOCK_BANS = [
  { name: 'bun:test', importNames: ['mock', 'spyOn', 'jest', 'vi'], message: 'No mocks: write a fake by hand (hard rule 13).' },
  { name: 'vitest', message: 'The test runner is `bun test` (hard rules 5 and 13).' },
];
// Hard rule 21: a component derives its output from props. `computed` is a pure derivation; every
// other runtime export of vue creates state, an effect or a dependency on the application.
const DESIGN_SYSTEM_PATHS = [
  ...MOCK_BANS,
  {
    name: 'vue',
    allowImportNames: ['computed'],
    allowTypeImports: true,
    message: 'A design-system component imports only `computed` and types from vue: state, effects and inject live in src/lib/composables and arrive as props (hard rule 21).',
  },
];
const DESIGN_SYSTEM_PATTERNS = [
  { group: ['vue-router', 'pinia', '@tanstack/*', '@vueuse/*'], message: 'No router, store or data library inside the design system (hard rule 21).' },
  { group: ['vue-i18n', '**/i18n/**'], message: 'No translation lookup inside the design system: the page passes resolved strings (hard rule 21).' },
  { group: ['**/lib/**', '**/config/**', '**/page/**'], message: 'A design-system component must not import application code (hard rule 21).' },
];
const DESIGN_SYSTEM_SYNTAX = [
  ...APP_BANS,
  TRY_BAN,
  { selector: 'CallExpression[callee.name=/^use[A-Z]/]', message: 'No composable inside the design system: the page calls it and passes props (hard rule 21).' },
  { selector: 'CallExpression[callee.name="defineModel"]', message: 'defineModel holds local state when the parent binds nothing: declare the prop and the `update:` event (hard rule 21).' },
  { selector: 'MemberExpression[object.name=/^(window|document|localStorage|sessionStorage)$/]', message: 'No browser globals inside the design system (hard rule 21).' },
  { selector: 'AwaitExpression', message: 'No async work inside the design system (hard rule 21).' },
];
// Hard rule 37: imports point one way.
const layerZone = (layer, forbidden, designSystem) => ({
  files: [`src/${layer}/**/*.{ts,vue}`],
  ignores: TESTS,
  rules: {
    '@typescript-eslint/no-restricted-imports': [
      'error',
      {
        paths: designSystem ? DESIGN_SYSTEM_PATHS : MOCK_BANS,
        patterns: [
          ...(designSystem ? DESIGN_SYSTEM_PATTERNS : []),
          { group: [...forbidden, 'test-helpers'].flatMap((name) => [`**/${name}`, `**/${name}/**`]), message: `src/${layer} must not import ${[...forbidden, 'test-helpers'].join(', ')} (hard rule 37).` },
        ],
      },
    ],
  },
});

// Hard rule 15: ESLint makes its own directives inert (noInlineConfig), but a template comment is
// read by eslint-plugin-vue and by vue-tsc, which no ESLint option reaches.
const local = {
  rules: {
    'no-template-suppressions': {
      create: (context) => ({
        Program: (node) => {
          for (const [comment] of context.sourceCode.text.matchAll(/<!--[\s\S]*?-->/g)) {
            if (/eslint-|@vue-(ignore|expect-error|nocheck|skip)|prettier-ignore/.test(comment)) context.report({ node, message: `No suppression comment in a template: ${comment} (hard rule 15).` });
          }
        },
      }),
    },
  },
};

export default defineConfig([
  globalIgnores(['dist/**', 'storybook-static/**', 'coverage/**', 'node_modules/**', 'eslint.config.js']),
  pluginJs.configs.recommended,
  ...tsPlugin.configs.recommended,
  securityPlugin.configs.recommended,
  unicornPlugin.configs.recommended,
  ...vue.configs['flat/essential'],
  ...vueA11y.configs['flat/recommended'],
  { linterOptions: { noInlineConfig: true }, languageOptions: { globals: globals.browser } },
  { files: ['**/*.vue'], languageOptions: { parserOptions: { parser: tsPlugin.parser } } },
  {
    files: ['**/*.{ts,vue}'],
    plugins: { local, prettier },
    rules: {
      'func-style': ['error', 'expression'],
      complexity: ['error', 10],
      'no-console': 'error',
      // vue-tsc resolves names; the core rule does not know TypeScript's.
      'no-undef': 'off',
      'no-restricted-syntax': ['error', ...APP_BANS],
      '@typescript-eslint/no-restricted-imports': ['error', { paths: MOCK_BANS }],
      '@typescript-eslint/explicit-function-return-type': ['error', { allowExpressions: true, allowTypedFunctionExpressions: true }],
      '@typescript-eslint/consistent-type-definitions': ['error', 'type'],
      '@typescript-eslint/consistent-type-imports': ['error', { prefer: 'type-imports', fixStyle: 'separate-type-imports' }],
      '@typescript-eslint/ban-ts-comment': ['error', { 'ts-expect-error': true, 'ts-ignore': true, 'ts-nocheck': true, 'ts-check': false }],
      'no-warning-comments': ['error', { terms: ['prettier-ignore', 'nosonar', 'biome-ignore', 'oxlint-disable', 'istanbul ignore', 'gitleaks:allow'], location: 'anywhere' }],
      'local/no-template-suppressions': 'error',
      'prettier/prettier': ['error', { endOfLine: 'lf', printWidth: 180, semi: true, singleQuote: true, tabWidth: 2, trailingComma: 'es5' }],
      // False positives on this codebase's idioms (a Record lookup, a bounded regex).
      'security/detect-object-injection': 'off',
      'security/detect-unsafe-regex': 'off',
      // unicorn rules that contradict the standard or prettier, each for its reason.
      'unicorn/empty-brace-spaces': 'off',
      'unicorn/no-nested-ternary': 'off',
      'unicorn/number-literal-case': 'off',
      'unicorn/no-null': 'off',
      'unicorn/prevent-abbreviations': 'off',
      'unicorn/name-replacements': 'off',
      'unicorn/prefer-ternary': 'off',
      'unicorn/no-array-reduce': 'off',
      'unicorn/consistent-boolean-name': 'off',
      'unicorn/no-useless-undefined': ['error', { checkArguments: false }],
    },
  },
  {
    files: ['**/*.vue'],
    rules: {
      // eslint-plugin-vue's own reader of `<!-- eslint-disable -->`, which noInlineConfig does not stop.
      'vue/comment-directive': 'off',
      'vue/component-api-style': ['error', ['script-setup']],
      'vue/block-lang': ['error', { script: { lang: 'ts' } }],
      'vue/block-order': ['error', { order: ['script', 'template', 'style'] }],
      'vue/define-props-declaration': ['error', 'type-based'],
      'vue/define-emits-declaration': ['error', 'type-based'],
      'vue/no-setup-props-reactivity-loss': 'error',
      'vue/no-v-html': 'error',
      'vue/html-button-has-type': 'error',
      'vue/no-template-target-blank': 'error',
      // The folder carries the name: button/index.vue.
      'vue/multi-word-component-names': 'off',
      // One of nesting or `for`, not both.
      'vuejs-accessibility/label-has-for': ['error', { required: { some: ['nesting', 'id'] } }],
    },
  },
  // Mounting the application and compiling an SFC are side effects by nature.
  { files: ['src/main.ts', '**/*.vue'], rules: { 'unicorn/no-top-level-side-effects': 'off' } },
  // The gateway is the one adapter: it owns fetch and try/catch. src/config owns the environment.
  { files: ['src/lib/gateway/**/*.ts'], rules: { 'no-restricted-syntax': ['error', ...STYLE_BANS, QUERY_PII_BAN, ENV_BAN] } },
  { files: ['src/config/**/*.ts'], rules: { 'no-restricted-syntax': ['error', ...STYLE_BANS, QUERY_PII_BAN, FETCH_BAN] } },
  { files: ['src/page/**/*.{ts,vue}', 'src/lib/composables/**/*.ts'], ignores: TESTS, rules: { 'no-restricted-syntax': ['error', ...APP_BANS, TRY_BAN] } },
  { files: TESTS, rules: { 'no-restricted-syntax': ['error', ...STYLE_BANS], 'unicorn/no-global-object-property-assignment': 'off' } },
  {
    // Hard rule 22: styling is sealed inside the design system.
    files: ['src/**/*.vue'],
    ignores: ['src/components/**'],
    rules: {
      'vue/no-restricted-syntax': [
        'error',
        { selector: 'VAttribute[directive=false][key.name=/^(class|style)$/]', message: 'No class or style outside src/components: add a typed variant to the component (hard rule 22).' },
        { selector: 'VAttribute[directive=true][key.name.name="bind"][key.argument.name=/^(class|style)$/]', message: 'No bound class or style outside src/components (hard rule 22).' },
      ],
      'vue/no-restricted-block': ['error', { element: 'style', message: 'No style block outside src/components (hard rule 22).' }],
    },
  },
  { files: ['src/components/**/*.{ts,vue}'], ignores: TESTS, rules: { 'no-restricted-syntax': ['error', ...DESIGN_SYSTEM_SYNTAX] } },
  layerZone('components', [], true),
  layerZone('components/atoms', ['molecules', 'organisms'], true),
  layerZone('components/molecules', ['organisms'], true),
  layerZone('lib', ['page', 'components'], false),
  layerZone('config', ['page', 'lib'], false),
  layerZone('page', [], false),
]);
