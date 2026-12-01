<script lang="ts">
  import { invoke } from '@tauri-apps/api/core';
</script>
<h1>Tock</h1>
<button onclick={() => invoke('preview')}>Preview sound</button>
