# Stories in React

`references/storybook.md` says what a story is. This is its React form.

## The file

`index.stories.tsx` sits beside `index.tsx` and `index.test.tsx`.

```tsx
import type { Meta, StoryObj } from '@storybook/react-vite';
import { ActionButton } from './index.tsx';

const meta = { component: ActionButton, args: { label: 'Reload', onPress: () => {} } } satisfies Meta<typeof ActionButton>;
export default meta;

type Story = StoryObj<typeof meta>;

export const Primary: Story = {};
export const Quiet: Story = { args: { tone: 'quiet' } };
export const LongLabel: Story = { args: { label: 'Reload every order of the last twelve months' } };
```

- `satisfies` keeps the args typed: a prop that does not exist, or a required one that is missing, fails `tsc`.
- A required callback gets an empty function in `meta.args`. That it is called is proven in `index.test.tsx`.
- `children` is an arg like another.
- Use `render` only to give the component a container, and keep it to one element.
- A form component is controlled: the story shows a fixed `value`.

## Red flags

- `useState` in a `render`: show each state as a story.
- A provider in a decorator: context reached the design system, and it must arrive as props.
- A `style` or a `className` in a story.
