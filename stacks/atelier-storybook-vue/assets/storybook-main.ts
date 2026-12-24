import type { StorybookConfig } from '@storybook/vue3-vite';

const config: StorybookConfig = {
  stories: ['../src/components/**/*.stories.ts'],
  addons: ['@storybook/addon-a11y'],
  framework: '@storybook/vue3-vite',
  core: { disableTelemetry: true },
  // Bun hard-links node_modules to its cache, and on Windows the "real path" of a hard link can be the
  // copy in the cache, from where no other package resolves. So Vite keeps the path it found.
  viteFinal: (options) => ({ ...options, resolve: { ...options.resolve, preserveSymlinks: process.platform === 'win32' } }),
};
export default config;
