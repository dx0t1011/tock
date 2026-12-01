<script lang="ts">
  import { invoke } from '@tauri-apps/api/core';
  import { onMount } from 'svelte';
  let status = $state('');
  onMount(() => { invoke<string>('input_status').then(value => status = value).catch(e => status = String(e)); });
</script>
<h1>Tock</h1>
<button onclick={() => invoke('preview')}>Preview sound</button>
{#if status}<p role="status">{status}</p>{/if}
