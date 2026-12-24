import type { StorybookConfig } from '@storybook/react-vite';

const config: StorybookConfig = {
  stories: ['../src/components/**/*.stories.tsx'],
  addons: ['@storybook/addon-a11y'],
  framework: '@storybook/react-vite',
  core: { disableTelemetry: true },
  // Bun hard-links node_modules to its cache, and on Windows the "real path" of a hard link can be the
  // copy in the cache, from where no other package resolves. So Vite keeps the path it found.
  viteFinal: (options) => ({ ...options, resolve: { ...options.resolve, preserveSymlinks: process.platform === 'win32' } }),
};
export default config;
