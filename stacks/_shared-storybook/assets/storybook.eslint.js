// The story rules. In eslint.config.js: `import stories from './storybook.eslint.js';`, then
// `...stories` as the LAST entry, because ESLint keeps only the last matching block's options.
import storybook from 'eslint-plugin-storybook';

const STORY_BANS = [
  { selector: 'ClassDeclaration, ClassExpression', message: 'No class keyword (hard rule 1).' },
  { selector: 'ImportSpecifier[importKind="type"]', message: 'Type-only imports on their own line (hard rule 7).' },
  {
    selector: 'ImportDeclaration[source.value="storybook/test"] > ImportSpecifier[imported.name=/^(fn|spyOn|mocked|sb|mockInstance)$/]',
    message: 'No mock in a story: a story shows a state, `bun test` proves the event (hard rule 13).',
  },
  { selector: String.raw`ImportDeclaration[source.value=/^msw/], ImportDeclaration[source.value=/(^|\/)(lib|page|config)\//]`, message: 'A story passes hardcoded args: no network, gateway or page (hard rule 21).' },
  { selector: 'CallExpression[callee.name="fetch"], CallExpression[callee.property.name="fetch"]', message: 'No network in a story (hard rule 21).' },
  { selector: 'Property[key.name="a11y"], Property[key.value="a11y"]', message: 'The accessibility check is never tuned or turned off in a story: fix the component (hard rule 15).' },
  { selector: 'MemberExpression[property.name="skip"], Literal[value="!dev"], Literal[value="!test"]', message: 'No hidden or skipped story: delete it or fix it (hard rule 15).' },
];

export default [
  ...storybook.configs['flat/recommended'],
  {
    files: ['**/*.stories.{ts,tsx}'],
    rules: {
      'no-restricted-syntax': ['error', ...STORY_BANS],
      'storybook/csf-component': 'error',
      'storybook/meta-satisfies-type': 'error',
      'storybook/no-title-property-in-meta': 'error',
      'storybook/no-redundant-story-name': 'error',
    },
  },
  // Storybook reads the default export of these files, and names them itself.
  { files: ['.storybook/**/*.ts'], rules: { 'storybook/no-uninstalled-addons': 'error' } },
];
