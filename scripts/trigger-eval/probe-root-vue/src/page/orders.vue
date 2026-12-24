<script setup lang="ts">
import { onMounted, ref } from 'vue';

const references = ref<string[]>([]);
onMounted(async () => {
  references.value = await (await fetch('/api/orders')).json();
});
</script>

<template>
  <ul>
    <li v-for="reference in references" :key="reference">{{ reference }}</li>
  </ul>
</template>
