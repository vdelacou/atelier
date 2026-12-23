// Gives `bun test` a DOM and unmounts each test's tree: bunfig.toml preloads this file.
import { GlobalRegistrator } from '@happy-dom/global-registrator';
import { afterEach } from 'bun:test';

GlobalRegistrator.register();
// Testing Library looks for a DOM when it loads, so it is imported after the line above.
const { cleanup } = await import('@testing-library/react');
afterEach(cleanup);
