import type { StorybookConfig } from '@storybook/react-vite';

const config: StorybookConfig = {
  stories: ['../src/components/**/*.stories.tsx'],
  addons: ['@storybook/addon-a11y'],
  framework: '@storybook/react-vite',
  core: { disableTelemetry: true },
  // Storybook asks the runtime where react-dom lives and forces Vite to use the answer. Bun on Windows
  // answers with its global cache, from where no other package resolves. No answer: Vite looks itself.
  resolvedReact: () => ({}),
};
export default config;
