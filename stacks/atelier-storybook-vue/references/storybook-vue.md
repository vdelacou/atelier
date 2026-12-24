# Stories in Vue

`references/storybook.md` says what a story is. This is its Vue form.

## The file

`index.stories.ts` sits beside `index.vue` and `index.test.ts`.

```ts
import type { Meta, StoryObj } from '@storybook/vue3-vite';
import ActionButton from './index.vue';

const meta = { component: ActionButton, args: { label: 'Reload' } } satisfies Meta<typeof ActionButton>;
export default meta;

type Story = StoryObj<typeof meta>;

export const Primary: Story = {};
export const Quiet: Story = { args: { tone: 'quiet' } };
export const LongLabel: Story = { args: { label: 'Reload every order of the last twelve months' } };
```

- `satisfies` keeps the args typed: a prop that does not exist fails `vue-tsc`.
- A slot is an arg with the slot's name: `args: { default: 'Text' }`.
- `render` with a `template` string is not checked by `vue-tsc`. Use it only to give the component a container, and keep it to one element.
- An event needs nothing: Storybook lists the emits of the component. That one is raised is proven in `index.test.ts`.
- A form component receives its value as a prop and emits `update:`; the story shows a fixed value.

## Red flags

- `setup()` in a `render` that holds a `ref`: the component needs state from its page, so show each state as a story.
- `app.use(...)` in `.storybook/preview.ts`: a plugin the design system needs is a dependency it must not have.
- A `<style>` in a story.
