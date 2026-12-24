import type { Meta, StoryObj } from '@storybook/react-vite';
import { ActionButton } from './index.tsx';

const meta = { component: ActionButton, args: { label: 'Reload', onPress: () => {} } } satisfies Meta<typeof ActionButton>;
export default meta;

type Story = StoryObj<typeof meta>;

export const Primary: Story = {};
export const Quiet: Story = { args: { tone: 'quiet' } };
export const LongLabel: Story = { args: { label: 'Reload every order of the last twelve months' } };
