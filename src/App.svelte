<script lang="ts">
  import { onMount } from 'svelte';
  import { invoke } from '@tauri-apps/api/core';
  import './app.css';

  type Pack = { id: string; name: string; author: string; license: string; family?: string; variant?: string };
  type Family = { name: string; variants: Pack[] };
  type Levels = { volume: number; modifiers: number; keys: boolean[]; releases: boolean; device: string | null };
  type Rules = { enabled: boolean; apps: string[] };

  const screens = [
    { id: 'sounds', title: 'Звуки', subtitle: 'Клавиатуры, громкость и пробная печать', icon: 'M3 12h2l2-6 2 12 2-9 2 6h6' },
    { id: 'keys', title: 'Клавиши', subtitle: 'Что звучит и как громко', icon: 'M4 7h16M4 12h16M4 17h10' },
    { id: 'silence', title: 'Тишина', subtitle: 'Молчать в паролях, созвонах и выбранных приложениях', icon: 'M12 4a5 5 0 0 0-5 5v4l-2 3h14l-2-3V9a5 5 0 0 0-5-5zM10 19a2 2 0 0 0 4 0' },
    { id: 'about', title: 'О приложении', subtitle: 'Версия, авторы и лицензии звуков', icon: 'M12 8h.01M11 12h1v6h1' },
  ] as const;

  const groups = ['Буквы и цифры', 'Пробел', 'Enter', 'Backspace', 'Модификаторы', 'Функциональные'];

  let page = $state<typeof screens[number]['id']>('sounds');
  let levels = $state<Levels>({ volume: 0.45, modifiers: 0.65, keys: [true, true, true, true, true, true], releases: true, device: null });
  let rules = $state<Rules>({ enabled: true, apps: [] });
  let devices = $state<string[]>([]);
  let draft = $state('');
  let status = $state('');
  let error = $state('');
  let ready = $state(false);
  let pressing = $state(false);
  let pack = $state('studio');
  let packs = $state<Pack[]>([]);

  const families = $derived.by(() => {
    const order: string[] = [];
    const map = new Map<string, Pack[]>();
    for (const item of packs) {
      const name = item.family || item.name;
      if (!map.has(name)) {
        map.set(name, []);
        order.push(name);
      }
      map.get(name)!.push(item);
    }
    return order.map((name) => ({ name, variants: map.get(name)! })) as Family[];
  });

  const current = $derived(packs.find((item) => item.id === pack) ?? packs[0]);
  const currentFamily = $derived(families.find((family) => family.variants.some((item) => item.id === pack)));
  const screen = $derived(screens.find((item) => item.id === page)!);

  async function action(run: () => Promise<unknown>) {
    try {
      error = '';
      await run();
    } catch (problem) {
      error = String(problem);
    }
  }

  onMount(() => {
    // Быстрый переход к разделу: #keys, #silence, #about
    const hash = location.hash.replace('#', '');
    if (screens.some((item) => item.id === hash)) page = hash as typeof page;

    void action(async () => {
      [levels, rules, status, devices] = await Promise.all([
        invoke<Levels>('get_levels'),
        invoke<Rules>('get_silence'),
        invoke<string>('input_status'),
        invoke<string[]>('output_devices'),
      ]);
      [pack, packs] = await invoke<[string, Pack[]]>('get_packs');
      draft = rules.apps.join('\n');
      ready = true;
    });
  });

  const saveLevels = () => action(() => invoke('set_levels', { levels: $state.snapshot(levels) }));
  const saveRules = () => action(() => invoke('set_silence', { rules: $state.snapshot(rules) }));

  async function preview() {
    pressing = true;
    await action(() => invoke('preview'));
    setTimeout(() => (pressing = false), 150);
  }

  async function choosePack(id: string) {
    pack = id;
    await action(() => invoke('set_pack', { id }));
  }

  async function chooseDevice(event: Event) {
    const device = (event.currentTarget as HTMLSelectElement).value || null;
    await action(async () => {
      await invoke('set_output', { name: device });
      levels.device = device;
    });
  }

  async function importPack(folder: boolean) {
    await action(async () => {
      const id = await invoke<string | null>('import_pack', { folder });
      if (id) {
        await invoke('set_pack', { id });
        [pack, packs] = await invoke<[string, Pack[]]>('get_packs');
      }
    });
  }

  function toggleGroup(index: number) {
    levels.keys[index] = !levels.keys[index];
    void saveLevels();
  }
</script>

<div class="panel">
  <nav class="rail" aria-label="Разделы">
    <span class="logo" aria-hidden="true"><i></i></span>
    {#each screens as item}
      <button
        aria-current={page === item.id ? 'page' : undefined}
        aria-label={item.title}
        title={item.title}
        onclick={() => (page = item.id)}
      >
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">
          <path d={item.icon} />
        </svg>
      </button>
    {/each}
    <span class="spacer"></span>
    <span class="version">1.1</span>
  </nav>

  <section class="content" aria-label={screen.title}>
    <h1>{screen.title}</h1>
    <p class="subtitle">{screen.subtitle}</p>

    {#if error}<p class="notice" role="alert">{error}</p>{/if}

    {#if page === 'sounds'}
      <button class="preview" class:pressing onclick={preview} disabled={!ready}>
        <span class="preview-copy">
          <strong>{currentFamily?.name ?? current?.name ?? 'Клавиатура не выбрана'}</strong>
          <span>{current?.variant ?? current?.name ?? ''} · нажми, чтобы услышать</span>
        </span>
        <span class="keycap" aria-hidden="true">T</span>
      </button>

      <div class="card">
        <div class="slider">
          <label class="head" for="volume"><span>Громкость</span><output>{Math.round(levels.volume * 100)}%</output></label>
          <input id="volume" type="range" min="0" max="1" step="0.01" bind:value={levels.volume} onchange={saveLevels} />
        </div>
        <div class="row">
          <span class="label"><b>Вывод звука</b><small>Куда играть удары</small></span>
          <select id="device" value={levels.device ?? ''} onchange={chooseDevice}>
            <option value="">Системный по умолчанию</option>
            {#each devices as device}<option>{device}</option>{/each}
          </select>
        </div>
      </div>

      <p class="section-label">Клавиатуры</p>
      {#each families as family (family.name)}
        <div class="keyboard" class:current={family.variants.some((item) => item.id === pack)}>
          <span class="glyph" aria-hidden="true">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6">
              <rect x="2.5" y="6" width="19" height="12" rx="3" />
              <path d="M7 10h.01M11 10h.01M15 10h.01M7 14h10" stroke-linecap="round" />
            </svg>
          </span>
          <span class="meta">
            <b>{family.name}</b>
            <small>{family.variants[0]?.author ?? ''}{family.variants[0]?.license ? ' · ' + family.variants[0].license : ''}</small>
          </span>
          <span class="variants">
            {#if family.variants.length > 1}
            {#each family.variants as variant (variant.id)}
              <button
                class="chip"
                class:active={variant.id === pack}
                onclick={() => choosePack(variant.id)}
              >{variant.variant ?? variant.name}</button>
            {/each}
            {/if}
          </span>
        </div>
      {/each}

      <div class="actions">
        <span class="grow"></span>
        <button class="pill" onclick={() => importPack(true)} disabled={!ready}>Папка</button>
        <button class="pill" onclick={() => importPack(false)} disabled={!ready}>ZIP</button>
      </div>
      {#if status}<p class="hint">{status}</p>{/if}
    {:else if page === 'keys'}
      <div class="card">
        {#each groups as group, index}
          <div class="row">
            <span class="label"><b>{group}</b></span>
            <button
              class="switch"
              role="switch"
              aria-checked={levels.keys[index]}
              aria-label={group}
              onclick={() => toggleGroup(index)}
            ></button>
          </div>
        {/each}
        <div class="row">
          <span class="label"><b>Звук отпускания</b><small>Тихий отклик, когда клавиша идёт вверх</small></span>
          <button
            class="switch"
            role="switch"
            aria-checked={levels.releases}
            aria-label="Звук отпускания"
            onclick={() => { levels.releases = !levels.releases; void saveLevels(); }}
          ></button>
        </div>
        <div class="slider">
          <label class="head" for="modifiers"><span>Громкость модификаторов</span><output>{Math.round(levels.modifiers * 100)}%</output></label>
          <input id="modifiers" type="range" min="0" max="1" step="0.01" bind:value={levels.modifiers} onchange={saveLevels} />
        </div>
      </div>
      <p class="hint">Видно только положение клавиш. Текст не читается и никуда не отправляется.</p>
    {:else if page === 'silence'}
      <div class="card">
        <div class="row">
          <span class="label"><b>Автоматическая тишина</b><small>Пароли, созвоны, показ экрана</small></span>
          <button
            class="switch"
            role="switch"
            aria-checked={rules.enabled}
            aria-label="Автоматическая тишина"
            onclick={() => { rules.enabled = !rules.enabled; void saveRules(); }}
          ></button>
        </div>
        <div class="row" style="display:grid;gap:6px">
          <span class="label"><b>Приложения, где молчим</b><small>По одному bundle id или .exe в строке</small></span>
          <textarea id="apps" rows="6" bind:value={draft}></textarea>
        </div>
        <div class="actions">
          <span class="grow"></span>
          <button class="pill accent" onclick={() => { rules.apps = draft.split('\n').map((line) => line.trim()).filter(Boolean); void saveRules(); }}>Сохранить список</button>
        </div>
      </div>
    {:else}
      <div class="card">
        <div class="row">
          <span class="label"><b>Tock 1.1</b><small>Звуки механических клавиатур для macOS и Windows</small></span>
          <button class="pill" onclick={() => action(() => invoke('open_project'))}>GitHub ↗</button>
        </div>
        <div class="row">
          <span class="label"><b>Вернуть настройки по умолчанию</b><small>Громкость, клавиши и правила тишины</small></span>
          <button class="pill" onclick={() => action(async () => {
            await invoke('reset_settings');
            levels = await invoke<Levels>('get_levels');
            rules = await invoke<Rules>('get_silence');
            [pack, packs] = await invoke<[string, Pack[]]>('get_packs');
            draft = rules.apps.join('\n');
          })}>Сбросить</button>
        </div>
      </div>
      <p class="section-label">Авторы записей</p>
      <div class="card tight">
        {#each families as family (family.name)}
          {#each family.variants as variant (variant.id)}
            <div class="credit">
              <b>{family.name}{variant.variant ? ' · ' + variant.variant : ''}</b>
              <small>{variant.author} · {variant.license}</small>
            </div>
          {/each}
        {/each}
      </div>
    {/if}
  </section>
</div>
