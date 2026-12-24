<script setup lang="ts">
export type ActionButtonProps = { readonly label: string; readonly tone?: 'primary' | 'quiet' };
const props = defineProps<ActionButtonProps>();
const emit = defineEmits<{ press: [] }>();
</script>

<template>
  <button type="button" :class="props.tone ?? 'primary'" @click="emit('press')">{{ props.label }}</button>
</template>
