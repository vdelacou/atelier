import '../src/components/tokens.css';
import type { Preview } from '@storybook/react-vite';

// 'error': a violation fails scripts/check-stories.ts, and shows red in the panel.
const preview: Preview = { parameters: { a11y: { test: 'error' } } };
export default preview;
