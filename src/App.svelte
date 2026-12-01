<script lang="ts">
  import { onMount } from 'svelte';
  import { invoke } from '@tauri-apps/api/core';
  import './app.css';
  const screens = ['Sounds', 'Keys', 'Silence', 'About'] as const;
  const groups = ['Typing keys','Space','Enter','Backspace','Modifiers','Function keys'];
  let page = $state<typeof screens[number]>('Sounds');
  let levels = $state({volume:.45, modifiers:.65, keys:groups.map(()=>true), releases:true, device:null as string|null});
  let rules = $state({enabled:true, apps:[] as string[]});
  let devices = $state<string[]>([]);
  let draft = $state('');
  let status = $state('');
  let error = $state('');
  let ready = $state(false);
  let pressing = $state(false);
  let pack = $state('studio');
  let packs = $state([{id:'studio',name:'Studio click',author:'Tock',license:'MIT'}]);
  let selected = $derived(packs.find(p => p.id===pack) ?? packs[0]);
  async function action(run:()=>Promise<unknown>) {
    try { error=''; await run(); } catch(e) { error=String(e); }
  }
  onMount(() => { void action(async () => {
    [levels,rules,status,devices] = await Promise.all([invoke<typeof levels>('get_levels'), invoke<typeof rules>('get_silence'), invoke<string>('input_status'), invoke<string[]>('output_devices')]);
    [pack,packs]=await invoke<[string,typeof packs]>('get_packs');
    draft=rules.apps.join('\n'); ready=true;
  }); });
  const saveLevels = () => action(()=>invoke('set_levels',{levels:$state.snapshot(levels)}));
  const saveRules = () => action(()=>invoke('set_silence',{rules:$state.snapshot(rules)}));
  async function preview() {
    pressing=true; await action(()=>invoke('preview')); setTimeout(()=>pressing=false,150);
  }
  async function importPack(folder:boolean) {
    await action(async()=>{
      const id=await invoke<string|null>('import_pack',{folder});
      if(id) {await invoke('set_pack',{id}); [pack,packs]=await invoke<[string,typeof packs]>('get_packs');}
    });
  }
  async function choosePack(event:Event) {
    const target=event.currentTarget as HTMLSelectElement;
    const id=target.value; await action(async()=>{await invoke('set_pack',{id});pack=id;}); target.value=pack;
  }
  async function chooseDevice(event:Event) {
    const device = (event.currentTarget as HTMLSelectElement).value || null;
    await action(async()=>{ await invoke('set_output',{name:device}); levels.device=device; });
  }
</script>

<div class="panel">
  <header><span class="mark" aria-hidden="true"><i></i><i></i><i></i><i></i></span><strong>Tock</strong>
    <button class="close" aria-label="Close panel" onclick={()=>action(()=>invoke('close_panel'))}>×</button></header>
  <nav aria-label="Settings">{#each screens as name}<button aria-current={page===name?'page':undefined} onclick={()=>page=name}>{name}</button>{/each}</nav>
  <section class="content" aria-label={page}>
    <h1>{page}</h1>
    {#if error}<p class="notice" role="alert">{error}</p>{/if}
    {#if status && page==='Sounds'}<p class="notice">{status}</p>{/if}
    {#if page==='Sounds'}
      <button class="preview" class:pressing onclick={preview} disabled={!ready}>
        <span class="preview-copy"><strong>{selected.name}</strong><span>▶ &nbsp; Preview sound</span></span>
        <span class="keycap" aria-hidden="true">T</span>
      </button>
      <fieldset disabled={!ready}><legend>Playback</legend>
        <div class="row"><label for="pack">Sound pack</label><select id="pack" value={pack} onchange={choosePack}>{#each packs as item}<option value={item.id}>{item.name}</option>{/each}</select></div>
        <div class="slider"><label for="volume">Volume <output>{Math.round(levels.volume*100)}%</output></label><input id="volume" type="range" min="0" max="1" step=".01" bind:value={levels.volume} onchange={saveLevels}></div>
        <div class="row"><label for="device">Output</label><select id="device" value={levels.device??''} onchange={chooseDevice}><option value="">System default</option>{#each devices as device}<option>{device}</option>{/each}</select></div>
      </fieldset>
      <div class="imports"><span>Import pack</span><button class="secondary" onclick={()=>importPack(true)}>Folder</button><button class="secondary" onclick={()=>importPack(false)}>ZIP</button></div>
    {:else if page==='Keys'}
      <fieldset disabled={!ready}><legend>Play sounds for</legend>
        {#each groups as group,i}<div class="row"><label for={'group'+i}>{group}</label><input id={'group'+i} type="checkbox" bind:checked={levels.keys[i]} onchange={saveLevels}></div>{/each}
        <div class="row"><label for="releases">Key releases</label><input id="releases" type="checkbox" bind:checked={levels.releases} onchange={saveLevels}></div>
        <div class="slider"><label for="modifiers">Modifier volume <output>{Math.round(levels.modifiers*100)}%</output></label><input id="modifiers" type="range" min="0" max="1" step=".01" bind:value={levels.modifiers} onchange={saveLevels}></div>
      </fieldset>
    {:else if page==='Silence'}
      <fieldset disabled={!ready}><legend>Automatic silence</legend>
        <div class="row"><label for="automatic">Enable automatic silence</label><input id="automatic" type="checkbox" bind:checked={rules.enabled} onchange={saveRules}></div>
        <p>Mute in password fields, listed apps and supported presentation modes.</p>
        <label for="apps">Quiet applications</label><small>One bundle ID or .exe name per line.</small>
        <textarea id="apps" rows="6" bind:value={draft}></textarea>
        <button class="secondary" onclick={()=>{rules.apps=draft.split('\n').map(s=>s.trim()).filter(Boolean);void saveRules();}}>Save applications</button>
      </fieldset>
    {:else}
      <fieldset><legend>Tock 0.1.0</legend><p>Mechanical keyboard sounds for macOS and Windows.</p><button class="secondary" onclick={()=>action(()=>invoke('open_project'))}>View on GitHub ↗</button></fieldset>
      <button class="secondary" onclick={()=>action(async()=>{await invoke('reset_settings');levels=await invoke('get_levels');rules=await invoke('get_silence');[pack,packs]=await invoke('get_packs');draft=rules.apps.join('\n');})}>Restore default settings</button>
      <fieldset><legend>Sound credits</legend>{#each packs as item}<div class="credit"><b>{item.name}</b><small>{item.author} · {item.license}</small></div>{/each}</fieldset>
    {/if}
  </section>
</div>
