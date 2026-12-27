'use strict';

// The 3D world behind the whole page. A city of tool bricks, read from the generated
// catalog, stands in the middle; every section has its own brick scene in a ring around
// it. Scrolling flies the camera from scene to scene and swings each section's slab
// into place. Plain WebGL 2: no libraries or assets. Without it the page still reads
// normally, and the slabs still tilt.
(() => {
  const root = document.getElementById('toolMap');
  const catalog = document.getElementById('toolCatalog');
  const canvas = document.getElementById('mapCanvas');
  if (!root || !catalog || !canvas) return;

  const RISK = {
    read: { label: 'Read', height: 0.5, color: [0.93, 0.915, 0.87] },
    write: { label: 'Write', height: 1.0, color: [0.40, 0.62, 0.82] },
    danger: { label: 'High impact', height: 1.7, color: [0.851, 0.467, 0.341] },
  };
  // Mirrors the permission matrix in src/agent/permissions.lua.
  const MODES = {
    readonly: { label: 'Read only', read: 'allow', write: 'deny', danger: 'deny' },
    ask: { label: 'Ask first', read: 'allow', write: 'ask', danger: 'ask' },
    auto: { label: 'Auto', read: 'allow', write: 'allow', danger: 'ask' },
    full: { label: 'Allow everything', read: 'allow', write: 'allow', danger: 'allow' },
  };
  const VERDICT = { allow: 'Runs straight away.', ask: 'Waits for your approval.', deny: 'Blocked.' };
  const PLATE = 0.16;
  const TURN = Math.PI * 2;

  const groups = [...catalog.querySelectorAll('.tool-group')].map((element, index) => ({
    index,
    id: element.dataset.group,
    label: element.querySelector('.tool-group-label').textContent,
    tools: [...element.querySelectorAll('.tool-row')].map(row => ({
      name: row.dataset.toolName,
      description: row.querySelector('p').textContent,
      needs: row.querySelector('.tool-needs')?.textContent || '',
      risk: row.querySelector('.risk-danger') ? 'danger' : row.querySelector('.risk-write') ? 'write' : 'read',
    })),
  }));
  if (!groups.length) return;
  const order = { danger: 0, write: 1, read: 2 };
  for (const group of groups) {
    group.tools.sort((a, b) => order[a.risk] - order[b.risk] || a.name.localeCompare(b.name, 'en'));
    for (const tool of group.tools) tool.group = group;
  }
  const tools = groups.flatMap(group => group.tools);
  tools.forEach((tool, index) => { tool.index = index; });

  // Largest plates first, each in the free position closest to the middle.
  function layout() {
    const placed = [];
    const gap = 0.55;
    for (const group of [...groups].sort((a, b) => b.tools.length - a.tools.length || a.index - b.index)) {
      const count = group.tools.length;
      const columns = Math.ceil(Math.sqrt(count));
      const rows = Math.ceil(count / columns);
      group.hx = columns / 2 + 0.18;
      group.hz = rows / 2 + 0.18;
      let best;
      for (let gx = -40; gx <= 40; gx++) {
        for (let gz = -40; gz <= 40; gz++) {
          const x = gx / 2;
          const z = gz / 2;
          const score = Math.hypot(x, z * 1.12) + Math.max(group.hx, group.hz) * 0.01;
          if (best && score >= best.score) continue;
          if (placed.some(other => Math.abs(other.x - x) < other.hx + group.hx + gap &&
              Math.abs(other.z - z) < other.hz + group.hz + gap)) continue;
          best = { x, z, score };
        }
      }
      group.x = best.x;
      group.z = best.z;
      placed.push(group);
      group.tools.forEach((tool, index) => {
        const row = Math.floor(index / columns);
        const inRow = Math.min(columns, count - row * columns);
        tool.x = group.x + (index % columns) - (inRow - 1) / 2;
        tool.z = group.z + row - (rows - 1) / 2;
      });
    }
    return Math.max(...groups.map(group => Math.hypot(Math.abs(group.x) + group.hx, Math.abs(group.z) + group.hz)));
  }
  const worldRadius = layout();

  const byId = id => document.getElementById(id);
  const labels = byId('mapLabels');
  const panel = byId('mapPanelBody');
  const select = byId('mapGroup');
  const readout = byId('mapReadout');
  const spin = byId('mapSpin');
  const demo = byId('agentDemo');
  const modeInputs = [...root.querySelectorAll('input[name="mapMode"]')];
  const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const clamp = (value, low, high) => Math.min(high, Math.max(low, value));
  const mix = (a, b, t) => a + (b - a) * t;
  const smooth = t => t * t * (3 - 2 * t);

  const state = { mode: 'full', group: null, tool: null, hover: null };
  let playing = !reducedMotion.matches;
  let wake = () => {};
  const verdictOf = tool => MODES[state.mode][tool.risk];

  // ---- Tool details ------------------------------------------------------

  function node(tag, className, text) {
    const element = document.createElement(tag);
    if (className) element.className = className;
    if (text !== undefined) element.textContent = text;
    return element;
  }

  function button(className, text, action) {
    const element = node('button', className, text);
    element.type = 'button';
    element.addEventListener('click', action);
    return element;
  }

  function openInCatalog(tool) {
    const search = byId('toolSearch');
    const category = byId('toolCategory');
    if (!search || !category) return;
    byId('riskAll')?.click();
    search.value = tool.name;
    category.value = tool.group.id;
    category.dispatchEvent(new Event('change'));
  }

  function renderPanel(focus) {
    const parts = [];
    if (state.tool) {
      const tool = state.tool;
      const heading = node('h3', 'map-tool-name');
      heading.append(node('code', '', tool.name));
      const link = node('a', '', 'Show in the catalog');
      link.href = '#tools';
      link.addEventListener('click', () => openInCatalog(tool));
      const verdict = node('p', 'map-verdict');
      verdict.append(node('b', '', MODES[state.mode].label + ': '), VERDICT[verdictOf(tool)]);
      parts.push(
        button('map-back', '← ' + tool.group.label, () => choose(tool.group, null, true)),
        heading,
        node('span', 'risk risk-' + tool.risk, RISK[tool.risk].label),
        node('p', 'map-description', tool.description));
      if (tool.needs) parts.push(node('p', 'map-needs', tool.needs));
      parts.push(verdict, link);
    } else if (state.group) {
      const group = state.group;
      const list = node('ul', 'map-tools');
      for (const tool of group.tools) {
        const item = node('li');
        const entry = button('', '', () => choose(group, tool, true));
        const swatch = node('i', 'swatch swatch-' + tool.risk);
        swatch.setAttribute('aria-hidden', 'true');
        entry.append(swatch, node('code', '', tool.name), node('span', 'sr', ', ' + RISK[tool.risk].label));
        entry.addEventListener('pointerenter', () => setHover(tool));
        entry.addEventListener('pointerleave', () => setHover(null));
        entry.addEventListener('focus', () => setHover(tool));
        entry.addEventListener('blur', () => setHover(null));
        item.append(entry);
        list.append(item);
      }
      parts.push(button('map-back', '← All groups', () => choose(null, null, true)),
        node('h3', '', group.label + ', ' + group.tools.length + (group.tools.length === 1 ? ' tool' : ' tools')), list);
    }
    panel.hidden = !parts.length;
    panel.replaceChildren(...parts);
    if (focus) (parts.length ? panel : select).focus({ preventScroll: true });
  }

  function renderMode() {
    const total = { allow: 0, ask: 0, deny: 0 };
    for (const tool of tools) total[verdictOf(tool)]++;
    readout.textContent = MODES[state.mode].label + ': ' + total.allow + ' run straight away, ' +
      total.ask + ' ask you first, ' + total.deny + ' are blocked.';
    for (const input of modeInputs) input.checked = input.value === state.mode;
    for (const row of rows) {
      row.button.setAttribute('aria-pressed', String(row.mode === state.mode));
      row.element.classList.toggle('is-current', row.mode === state.mode);
    }
  }

  function setMode(mode) {
    state.mode = mode;
    renderMode();
    renderPanel(false);
    wake();
  }

  function choose(group, tool, focus) {
    state.group = group;
    state.tool = tool;
    state.hover = null;
    select.value = group ? group.id : '';
    renderPanel(focus);
    wake();
  }

  function setHover(tool) {
    if (state.hover === tool) return;
    state.hover = tool;
    wake();
  }

  for (const group of [...groups].sort((a, b) => a.label.localeCompare(b.label, 'en'))) {
    const option = node('option', '', group.label + ' (' + group.tools.length + ')');
    option.value = group.id;
    select.append(option);
  }
  select.addEventListener('change', () => choose(groups.find(group => group.id === select.value) || null, null, false));
  for (const input of modeInputs) {
    // Browsers can restore a form choice on reload.
    if (input.checked) state.mode = input.value;
    input.addEventListener('change', () => { if (input.checked) setMode(input.value); });
  }
  // The permission table works the same switch, so its rows drive the gates beside it.
  const rows = [...document.querySelectorAll('#control tr[data-mode]')].map(element => {
    const heading = element.querySelector('th');
    const control = button('row-button', heading.textContent, () => setMode(element.dataset.mode));
    heading.replaceChildren(control);
    return { element, mode: element.dataset.mode, button: control };
  });

  // The city also answers the catalog filters.
  const rowOf = new Map([...catalog.querySelectorAll('.tool-row')].map(row => [row.dataset.toolName, row]));
  for (const tool of tools) tool.row = rowOf.get(tool.name);

  // ---- Scenes ------------------------------------------------------------

  const COLOR = {
    c: [0.93, 0.915, 0.87], b: [0.40, 0.62, 0.82], o: 'accent', g: [0.44, 0.71, 0.47], y: [0.93, 0.74, 0.33],
    k: [0.15, 0.15, 0.145], s: [0.42, 0.41, 0.385], p: [0.30, 0.295, 0.275], v: [0.55, 0.43, 0.82], r: [0.62, 0.42, 0.28],
  };
  const RING = 41;
  const SLOT = TURN / 9;
  const scenes = [];

  // Scenes are built in local units: x to the right, y up, z towards the visitor.
  function scene(id, slot, view, build) {
    const angle = 0.9 + slot * SLOT;
    const made = { id, angle, x: Math.sin(angle) * RING, z: Math.cos(angle) * RING, bricks: [], tags: [], view, built: 0 };
    const add = (x, y, z, w, h, d, color, extra) => {
      made.bricks.push({ x, y, z, w, h, d, color: COLOR[color], yaw: 0, studs: true, ...extra });
    };
    // Rows of letters become one brick per run, with studs only where the top is open.
    const picture = (art, x, y, z, size = 1, depth = 1, extra) => {
      const width = Math.max(...art.map(row => row.length));
      art.forEach((row, line) => {
        const up = art.length - 1 - line;
        for (let from = 0; from < row.length;) {
          let to = from + 1;
          while (to < row.length && row[to] === row[from]) to++;
          if (row[from] !== '.') {
            const open = [];
            for (let i = from; i < to; i++) if (((art[line - 1] || '')[i] || '.') === '.') open.push(i);
            add(x + ((from + to) / 2 - width / 2) * size, y + up * size, z, (to - from) * size, size, depth * size, row[from],
              { studs: open.map(i => [(i + 0.5 - (from + to) / 2) * size, 0]), knob: size, ...extra });
          }
          from = to;
        }
      });
    };
    const person = (x, y, z, shirt, move, scale = 1) => {
      const part = (px, py, pz, w, h, d, color, extra) =>
        add(x + px * scale, y + py * scale, z + pz * scale, w * scale, h * scale, d * scale, color, { studs: false, move, ...extra });
      part(-0.27, 0, 0, 0.48, 1, 0.5, 'k', { step: 1 });
      part(0.27, 0, 0, 0.48, 1, 0.5, 'k', { step: -1 });
      part(0, 1, 0, 1.04, 1.05, 0.54, shirt);
      part(-0.78, 1.02, 0, 0.44, 1, 0.48, 'y', { step: -1 });
      part(0.78, 1.02, 0, 0.44, 1, 0.48, 'y', { step: 1 });
      part(0, 2.08, 0, 0.7, 0.66, 0.66, 'y', { studs: [[0, 0]], knob: scale });
      part(-0.16, 2.38, 0.34, 0.09, 0.14, 0.04, 'k');
      part(0.16, 2.38, 0.34, 0.09, 0.14, 0.04, 'k');
    };
    const tag = (text, x, y, z) => { made.tags.push({ text, x, y, z }); };
    const plate = (w, d, x = 0, z = 0, color = 'p') => add(x, 0, z, w, PLATE, d, color, { studs: false });
    build({ add, picture, person, tag, plate });
    // A short road of tiles leads back to the city.
    for (let step = 0; step < 5; step++) add(0, 0, -9.5 - step * 2.4, 1.9, 0.1, 1.9, 'p', { studs: false });
    const sin = Math.sin(angle);
    const cos = Math.cos(angle);
    made.world = (x, z) => [made.x + x * cos + z * sin, made.z - x * sin + z * cos];
    made.bricks.forEach(brick => { brick.delay = 0.1 + (brick.x + 10) * 0.018 + brick.y * 0.075; });
    scenes.push(made);
    return made;
  }

  let pace = 0;
  const live = { clock: 0, walk: 0, stride: 0 };
  const gates = { read: 1, write: 1, danger: 1 };

  scene('showcase', 0, { hw: 8.6, hh: 5.6, y: 2.7, el: 0.3 }, ({ add, picture, person, tag, plate }) => {
    plate(16, 10);
    picture(['ccccccccccccccc', 'ccccccccccccccc', 'ccccccccccccccc', 'ccc...ccc...ccc', 'ccc...ccc...ccc',
      'ccc...ccc...ccc', 'ccc...ccc...ccc', 'ccc...ccc...ccc'], 0, PLATE, -2.4, 0.95, 1);
    add(-2.85, PLATE, -2.4, 2.75, 4.7, 0.5, 'o', { studs: false });
    add(-1.95, PLATE + 2, -2.05, 0.7, 0.62, 0.4, 'y', { studs: false });
    add(-1.95, PLATE + 2.62, -2.05, 0.42, 0.34, 0.2, 's', { studs: false });
    add(1.95, PLATE, -1.35, 2.75, 4.7, 0.4, 'g', { studs: false, yaw: -1.15 });
    plate(6, 4, 4.2, -5.6, 'g');
    add(4.6, PLATE, -5.4, 0.8, 5.6, 0.8, 'r', { studs: false });
    for (const [x, y, z, w] of [[4.6, 5.4, -5.4, 4], [4.6, 6.4, -5.4, 3], [4.6, 7.4, -5.4, 2]]) add(x, y, z, w, 1, w, 'g');
    person(0, PLATE, 1.7, 'b', brick => {
      const x = Math.sin(live.walk * 0.55) * 5 * Math.min(1, live.stride);
      return [x, brick.step ? Math.max(0, Math.sin(live.walk * 4.4) * brick.step) * 0.16 * live.stride : 0,
        brick.step ? Math.sin(live.walk * 4.4) * brick.step * 0.3 * live.stride : 0];
    }, 1.15);
    tag('Lobby.Door, locked', -2.85, 6, -1.6);
    tag('Garden.Door, unlocked', 3.1, 6, -1.6);
  });

  scene('workspace', 1, { hw: 9.4, hh: 6.8, y: 1.2, el: 0.5 }, ({ add, picture, person, tag, plate }) => {
    plate(19, 12);
    const spot = (index, title, make) => {
      const x = (index % 4 - 1.5) * 4.6;
      const z = index < 4 ? -2.8 : 2.8;
      add(x, PLATE, z, 3.2, 0.5, 3.2, 's', { studs: false });
      make(x, PLATE + 0.5, z);
      tag(title, x, 0.35, z + 1.9);
    };
    spot(0, 'Conversations', (x, y, z) => picture(['ccccc', 'ckkkc', 'ccccc', '.c...'], x, y, z, 0.55));
    spot(1, 'Code', (x, y, z) => picture(['sssss', 'sbbks', 'sbkks', 'sssss', '..s..'], x, y, z, 0.52));
    spot(2, 'Master Vault', (x, y, z) => ['o', 'c', 'b', 'c'].forEach((color, i) =>
      add(x + (i % 2 ? 0.2 : -0.1), y + i * 0.5, z, 2, 0.48, 1.5, color, { studs: false, yaw: i * 0.12 })));
    spot(3, 'Micro-goals', (x, y, z) => {
      for (let i = 0; i < 4; i++) add(x - 1.05 + i * 0.7, y, z, 0.68, 0.4 + i * 0.42, 1.2, i === 3 ? 'o' : 'c', { studs: false });
      add(x + 1.05, y + 1.66, z, 0.12, 1.1, 0.12, 'k', { studs: false });
      add(x + 0.72, y + 2.3, z, 0.6, 0.42, 0.08, 'g', { studs: false });
    });
    spot(4, 'Subagents', (x, y, z) => ['b', 'o', 'g'].forEach((shirt, i) => person(x - 0.95 + i * 0.95, y, z + (i === 1 ? 0.4 : -0.2), shirt, null, 0.62)));
    spot(5, 'UI mods', (x, y, z) => [...'obgyvcobg'].forEach((color, i) =>
      add(x - 0.8 + i % 3 * 0.8, y, z - 0.8 + Math.floor(i / 3) * 0.8, 0.76, 0.3 + (i * 7 % 4) * 0.28, 0.76, color, { studs: [[0, 0]] })));
    spot(6, 'Obsidian', (x, y, z) => picture(['.vv.', 'vvvv', 'vvvv', 'vvv.', '.v..'], x, y, z, 0.55, 1.4));
    spot(7, 'Host check', (x, y, z) => picture(['.....g', '....gg', 'g..gg.', 'gggg..', '.gg...'], x, y, z, 0.46));
  });

  const lanes = [['read', -5], ['write', 0], ['danger', 5]];
  scene('control', 2, { hw: 8.4, hh: 6, y: 1.9, el: 0.42 }, ({ add, tag, plate }) => {
    plate(17, 13);
    for (const [risk, x] of lanes) {
      add(x, PLATE, 0, 2.6, 0.06, 12, 'k', { studs: false });
      for (const side of [-1, 1]) add(x + side * 1.75, PLATE, 0, 0.7, 4.4, 0.9, 's');
      add(x, PLATE + 4.4, 0, 4.2, 0.6, 0.9, 's');
      for (let bar = 0; bar < 3; bar++) {
        add(x, PLATE + 0.35 + bar * 0.62, 0, 2.7, 0.4, 0.3, bar === 1 ? 'k' : 'y', { studs: false, move: () => [0, gates[risk] * 2.55, 0] });
      }
      for (let unit = 0; unit < 3; unit++) {
        add(x, PLATE + 0.06, 0, 1.5, RISK[risk].height, 1.5, 'c', {
          paint: RISK[risk].color, studs: [[-0.38, -0.38], [0.38, -0.38], [-0.38, 0.38], [0.38, 0.38]],
          // Allowed work flows through the gate; everything else queues in front of it.
          move: () => {
            const free = smooth(clamp(gates[risk] * 2 - 1, 0, 1));
            const loop = (live.clock * 0.16 + unit / 3) % 1;
            return [0, 0, mix(1.7 + unit * 1.75, 5 - loop * 10, free)];
          },
        });
      }
      tag(RISK[risk].label, x, 6.1, 0);
    }
  });

  const tierCount = ['free', 'paid', 'local'].map(tier => Number(document.querySelector('[data-tier="' + tier + '"]')?.textContent.trim()) || 0);
  scene('connect', 3, { hw: 7.8, hh: 6.6, y: 3.9, el: 0.3 }, ({ add, tag, plate }) => {
    plate(16, 8);
    // One brick for each provider, four to a layer.
    tierCount.forEach((count, tier) => {
      const x = (tier - 1) * 4.9;
      for (let i = 0; i < count; i++) {
        add(x + (i % 2 ? 0.76 : -0.76), PLATE + Math.floor(i / 4) * 0.68, i % 4 < 2 ? 0.76 : -0.76, 1.5, 0.66, 1.5, ['c', 'b', 'o'][tier],
          { studs: i >= count - 4 ? [[-0.36, -0.36], [0.36, -0.36], [-0.36, 0.36], [0.36, 0.36]] : false });
      }
      tag(count + [' free to start', ' paid', ' on your machine'][tier], x, PLATE + Math.ceil(count / 4) * 0.68 + 0.9, 0);
    });
  });

  scene('quickstart', 4, { hw: 7.4, hh: 6, y: 3, el: 0.34 }, ({ add, picture, person, tag, plate }) => {
    plate(15, 8);
    const digits = [['.o.', 'oo.', '.o.', '.o.', 'ooo'], ['oo.', '..o', '.o.', 'o..', 'ooo'], ['oo.', '..o', 'oo.', '..o', 'oo.']];
    digits.forEach((digit, i) => {
      const x = (i - 1) * 4.2;
      const top = 1.9 + i * 1.3;
      add(x, PLATE, 0, 4.1, top, 4, 'c');
      picture(digit, x, PLATE + 0.25, 2.12, 0.32, 0.6, { studs: false });
    });
    add(5.7, PLATE + 4.5, -1.2, 0.16, 3.6, 0.16, 'k', { studs: false });
    add(4.9, PLATE + 7, -1.2, 1.5, 1, 0.12, 'o', { studs: false });
    const heights = [1.9, 3.2, 4.5];
    person(0, PLATE, 0.6, 'b', brick => {
      const beat = live.clock * 0.42 % 4;
      const at = Math.min(2, Math.floor(beat));
      const hop = at < 2 ? smooth(clamp((beat - at - 0.55) / 0.45, 0, 1)) : 0;
      const next = Math.min(2, at + 1);
      return [mix(at - 1, next - 1, hop) * 4.2, mix(heights[at], heights[next], hop) + Math.sin(hop * Math.PI) * 1.1, brick.step ? Math.sin(hop * Math.PI) * brick.step * 0.25 : 0];
    }, 0.95);
    tag('Loader', -4.2, 2.1, 1.9);
    tag('Provider', 0, 3.4, 1.9);
    tag('First message', 4.2, 4.7, 1.9);
  });

  scene('downloads', 5, { hw: 8, hh: 5.8, y: 3.1, el: 0.28 }, ({ add, picture, tag, plate }) => {
    plate(17, 8);
    picture(['sssssssssss', 'skkkkkkkkks', 'skccccckkks', 'skkkkkkkkks', 'skkkooookks', 'skkkkkkkkks', 'sssssssssss'], -2.9, PLATE + 1.7, 0, 0.8, 0.8);
    add(-2.9, PLATE, 0, 1.4, 1.7, 0.8, 's', { studs: false });
    add(-2.9, PLATE, 0.2, 4.4, 0.3, 2.2, 's', { studs: false });
    picture(['sssss', 'skkks', 'scccs', 'skkks', 'skoos', 'skkks', 'sskss'], 5.2, PLATE, 0.6, 0.78, 0.7);
    for (let unit = 0; unit < 4; unit++) {
      add(0, PLATE, 0, 0.55, 0.4, 0.55, unit % 2 ? 'o' : 'b', { studs: [[0, 0]], move: () => {
        const t = (live.clock * 0.22 + unit / 4) % 1;
        return [mix(-0.6, 3.6, t), 0.1, 2.6 + Math.sin(t * Math.PI) * 0.4];
      } });
    }
    tag('UAI Bridge', -2.9, 7.9, 0);
    tag('UAI Relay', 5.2, 6.2, 0.6);
  });

  scene('build', 6, { hw: 7.2, hh: 5.8, y: 3.2, el: 0.3 }, ({ add, picture, tag, plate }) => {
    plate(15, 8);
    picture(['..bb', '.b..', '.b..', 'b...', '.b..', '.b..', '..bb'], -4.7, PLATE, 0, 0.92, 1.3);
    picture(['bb..', '..b.', '..b.', '...b', '..b.', '..b.', 'bb..'], 4.7, PLATE, 0, 0.92, 1.3);
    add(0, PLATE, 0, 4, 1.1, 3, 'c');
    add(0, PLATE + 1.1, 0, 4, 1.1, 3, 'c');
    const drop = () => {
      const t = live.clock * 0.3 % 1;
      const down = t < 0.35 ? smooth(t / 0.35) : t > 0.85 ? 1 - smooth((t - 0.85) / 0.15) : 1;
      return [0, (1 - down) * 2.2, 0];
    };
    add(0, PLATE + 2.2, 0, 4, 1.1, 3, 'o', { move: drop });
    tag('Your script', 0, 0.9, 1.7);
    tag('UAI', 0, 4.3, 1.4);
  });

  scene('release', 7, { hw: 10.6, hh: 5.4, y: 2.8, el: 0.3 }, ({ picture, person, plate }) => {
    const glyphs = {
      0: ['###', '#.#', '#.#', '#.#', '###'], 1: ['.#.', '##.', '.#.', '.#.', '###'], 2: ['###', '..#', '###', '#..', '###'],
      3: ['###', '..#', '.##', '..#', '###'], 4: ['#.#', '#.#', '###', '..#', '..#'], 5: ['###', '#..', '###', '..#', '###'],
      6: ['###', '#..', '###', '#.#', '###'], 7: ['###', '..#', '.#.', '.#.', '.#.'], 8: ['###', '#.#', '###', '#.#', '###'],
      9: ['###', '#.#', '###', '..#', '###'], '.': ['.', '.', '.', '.', '#'],
    };
    const text = [...document.querySelector('.release-version').textContent.trim()].filter(letter => glyphs[letter]);
    const total = text.reduce((sum, letter) => sum + glyphs[letter][0].length + 0.6, -0.6);
    const size = Math.min(1.15, 16 / total);
    const edge = total * size / 2 + 1.2;
    plate(edge * 2 + 2.4, 7);
    let at = -total / 2;
    text.forEach((letter, i) => {
      const width = glyphs[letter][0].length;
      picture(glyphs[letter].map(row => row.replaceAll('#', letter === '.' ? 'c' : 'obc'[i / 2 % 3])), (at + width / 2) * size, PLATE, -0.6, size, 1.3);
      at += width + 0.6;
    });
    person(-edge, PLATE, 1.2, 'o', () => [0, Math.abs(Math.sin(live.clock * 3)) * 0.3, 0], 0.8);
    person(edge, PLATE, 1.2, 'b', () => [0, Math.abs(Math.sin(live.clock * 3 + 1)) * 0.3, 0], 0.8);
  });

  scene('faq', 8, { hw: 6, hh: 6.4, y: 4, el: 0.28 }, ({ picture, person, tag, plate }) => {
    plate(13, 8);
    picture(['.oooo.', 'oo..oo', '....oo', '...oo.', '..oo..', '..oo..', '......', '..oo..'], 0, PLATE, -0.8, 1.02, 1.5);
    person(-4, PLATE, 1.6, 'b', null, 0.95);
    person(4.1, PLATE, 1.4, 'g', null, 0.95);
  });

  // ---- Stops: one per section, in page order -----------------------------

  const footer = byId('worldEnd');
  const city = (angle, view) => ({ angle, x: 0, z: 0, view, city: true });
  const stops = [
    { element: document.querySelector('.hero'), at: city(0.25, { hw: worldRadius * 0.98, hh: worldRadius * 0.74, y: -0.4, el: 0.68, size: 46 }) },
    { element: root, at: city(0.6, { hw: worldRadius * 0.86, hh: worldRadius * 0.62, y: 0, el: 0.52, size: 46 }) },
    ...['showcase', 'workspace', 'control'].map(id => ({ element: byId(id), at: scenes.find(item => item.id === id) })),
    { element: byId('tools'), at: city(0.9 + 2.5 * SLOT, { hw: worldRadius * 0.9, hh: worldRadius * 0.8, y: 0, el: 0.95, size: 46 }) },
    ...['connect', 'quickstart', 'downloads', 'build', 'release', 'faq'].map(id => ({ element: byId(id), at: scenes.find(item => item.id === id) })),
    { element: footer, at: city(0.9 + 8.8 * SLOT, { hw: RING + 9, hh: RING * 0.62 + 6, y: 0, el: 0.6, size: 150 }) },
  ];
  for (const stop of stops) stop.slab = stop.element.querySelector('.slab');

  const eye = { width: 1, height: 1, aspect: 1, stacked: false };
  const FOV = 30 * Math.PI / 180;
  const RISE = Math.tan(FOV / 2);

  // offsetTop ignores transforms, so a tilting slab never feeds back into the layout.
  function measure() {
    eye.width = document.documentElement.clientWidth;
    eye.height = window.innerHeight;
    eye.aspect = eye.width / eye.height;
    const pageTop = element => {
      let top = 0;
      for (let at = element; at; at = at.offsetParent) top += at.offsetTop;
      return top;
    };
    let previous = 0;
    for (const stop of stops) {
      stop.top = pageTop(stop.element);
      stop.bottom = stop.top + stop.element.offsetHeight;
      const block = stop.slab || stop.element.querySelector('.hero-copy');
      const left = block ? block.offsetLeft : 0;
      const right = block ? left + block.offsetWidth : 0;
      stop.box = { left, right, top: stop.top, bottom: stop.bottom };
      const room = Math.max(left, eye.width - right);
      // Matches the stylesheet: narrower pages stack every scene above its slab.
      const beside = !block || (window.innerWidth > 1023 && room > eye.width * 0.3);
      stop.beside = beside;
      if (beside) {
        const from = left > eye.width - right ? 0 : right;
        stop.wide = block ? room / eye.width : 0.94;
        stop.across = (from + room / 2) / eye.width * 2 - 1;
        stop.free = null;
      } else {
        // Without room beside the slab the scene plays in the gap above it.
        stop.wide = 0.94;
        stop.across = 0;
        stop.free = stop.slab ? [previous, stop.top] : [pageTop(block) + block.offsetHeight, stop.bottom];
      }
      previous = stop.bottom;
    }
    eye.stacked = !stops[1].beside;
  }

  function progress(scroll) {
    let sum = 0;
    for (let i = 0; i < stops.length - 1; i++) {
      // Beside a slab the flight waits until it has been read; in a gap it comes sooner.
      const from = eye.stacked || !i ? 0.95 : 0.5;
      sum += smooth(clamp((from - (stops[i].bottom - scroll) / eye.height) / 0.5, 0, 1));
    }
    return sum;
  }

  function poseOf(index, scroll) {
    const stop = stops[index];
    const { at } = stop;
    const view = at.view;
    const pose = { angle: at.angle, ring: at.city ? 0 : RING, x: 0, z: 0, y: view.y, el: view.el, size: view.size || 92,
      across: stop.across, up: index && index < stops.length - 1 ? -0.14 : -0.04, distance: 0 };
    let { hw, hh } = view;
    if (index === 1 && state.group) {
      pose.x = state.group.x;
      pose.z = state.group.z;
      hw = hh = Math.hypot(state.group.hx, state.group.hz) + 1.6;
    }
    let tall = 0.84;
    if (stop.free) {
      const middle = ((stop.free[0] + stop.free[1]) / 2 - scroll) / eye.height;
      tall = clamp((stop.free[1] - stop.free[0]) / eye.height, 0.3, 0.8);
      pose.up = clamp(1 - middle * 2, -0.5, 0.35);
    }
    pose.distance = Math.max(hw / (RISE * eye.aspect * stop.wide), hh / (RISE * tall)) + hw * 0.35;
    // The camera keeps drifting while a section is read.
    const read = clamp((scroll + eye.height * 0.6 - stop.top) / (stop.bottom - stop.top + eye.height * 0.4), 0, 1);
    pose.lean = index ? (read - 0.5) * -0.34 : 0;
    return pose;
  }

  const travel = { s: 0, zoom: 1, turn: 0, tilt: 0 };
  let zoom = 1;
  const camera = {};

  function follow(scroll, delta, instant) {
    const goal = progress(scroll);
    const ease = rate => instant ? 1 : 1 - Math.exp(-rate * delta);
    const before = travel.s;
    travel.s = Math.abs(goal - travel.s) < 0.0004 ? goal : mix(travel.s, goal, ease(5.5));
    const low = clamp(Math.floor(travel.s), 0, stops.length - 2);
    const t = travel.s - low;
    const a = poseOf(low, scroll);
    const b = poseOf(low + 1, scroll);
    const fly = Math.sin(t * Math.PI);
    const hop = Math.abs(b.angle - a.angle) * 9 * fly;
    let moving = before !== travel.s;
    for (const key of Object.keys(a)) {
      const next = mix(a[key], b[key], t) + (key === 'distance' ? hop : key === 'el' ? fly * 0.12 : 0);
      if (camera[key] === undefined) camera[key] = next;
      const gap = next - camera[key];
      if (Math.abs(gap) < 0.0006) camera[key] = next;
      else { camera[key] += gap * ease(key === 'up' ? 16 : 9); moving = true; }
    }
    // A dragged view stays put over the city and springs back everywhere else.
    const roaming = travel.s < 1.02;
    if (!roaming && !pointers.size) {
      travel.turn = ((travel.turn + Math.PI) % TURN + TURN) % TURN - Math.PI;
      if (Math.abs(travel.turn) + Math.abs(travel.tilt) > 0.0006) {
        travel.turn *= 1 - ease(3);
        travel.tilt *= 1 - ease(3);
        moving = true;
      } else travel.turn = travel.tilt = 0;
    }
    if (Math.abs(zoom - travel.zoom) > 0.001) { travel.zoom = mix(travel.zoom, zoom, ease(9)); moving = true; }
    return moving;
  }

  const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  const normalize = a => { const length = Math.hypot(...a); return a.map(value => value / length); };

  // Column-major 4x4 matrices.
  function multiply(a, b) {
    const out = new Float32Array(16);
    for (let column = 0; column < 4; column++) {
      for (let row = 0; row < 4; row++) {
        for (let k = 0; k < 4; k++) out[column * 4 + row] += a[k * 4 + row] * b[column * 4 + k];
      }
    }
    return out;
  }
  function lookAt(eye, center) {
    const back = normalize(sub(eye, center));
    const right = normalize(cross([0, 1, 0], back));
    const up = cross(back, right);
    return new Float32Array([
      right[0], up[0], back[0], 0, right[1], up[1], back[1], 0, right[2], up[2], back[2], 0,
      -dot(right, eye), -dot(up, eye), -dot(back, eye), 1,
    ]);
  }
  function perspective(near, far) {
    const f = 1 / RISE;
    return new Float32Array([f / eye.aspect, 0, 0, 0, 0, f, 0, 0,
      -camera.across, -camera.up, (far + near) / (near - far), -1, 0, 0, 2 * far * near / (near - far), 0]);
  }
  function orthographic(size, near, far) {
    return new Float32Array([1 / size, 0, 0, 0, 0, 1 / size, 0, 0,
      0, 0, -2 / (far - near), 0, 0, 0, -(far + near) / (far - near), 1]);
  }

  let view;
  function updateView() {
    const azimuth = camera.angle + camera.lean + travel.turn;
    const elevation = clamp(camera.el + travel.tilt, 0.12, 1.45);
    const distance = camera.distance / travel.zoom;
    const center = [Math.sin(camera.angle) * camera.ring + camera.x, camera.y, Math.cos(camera.angle) * camera.ring + camera.z];
    const flat = Math.cos(elevation) * distance;
    const position = [center[0] + Math.sin(azimuth) * flat, center[1] + Math.sin(elevation) * distance, center[2] + Math.cos(azimuth) * flat];
    // The sun travels with the visitor, so every scene is lit from its front left.
    const [sx, sy, sz] = normalize([-0.62, 1.05, 0.55]);
    const sin = Math.sin(camera.angle);
    const cos = Math.cos(camera.angle);
    const sun = [sx * cos + sz * sin, sy, -sx * sin + sz * cos];
    const reach = camera.size > 100 ? 64 : worldRadius + 5;
    view = { eye: position, center, sun,
      matrix: multiply(perspective(Math.max(0.5, distance * 0.25), distance + camera.size * 2), lookAt(position, center)),
      light: multiply(orthographic(reach, 10, 190), lookAt(center.map((value, axis) => value + sun[axis] * 100), center)) };
  }

  function project(x, y, z) {
    const m = view.matrix;
    const w = m[3] * x + m[7] * y + m[11] * z + m[15];
    return {
      x: ((m[0] * x + m[4] * y + m[8] * z + m[12]) / w * 0.5 + 0.5) * eye.width,
      y: (0.5 - (m[1] * x + m[5] * y + m[9] * z + m[13]) / w * 0.5) * eye.height,
    };
  }

  function pick(clientX, clientY) {
    if (!view || !cityOpen()) return null;
    const px = (clientX / eye.width * 2 - 1 - camera.across) * RISE * eye.aspect;
    const py = (1 - clientY / eye.height * 2 - camera.up) * RISE;
    const forward = normalize(sub(view.center, view.eye));
    const right = normalize(cross(forward, [0, 1, 0]));
    const up = cross(right, forward);
    const ray = forward.map((value, axis) => value + right[axis] * px + up[axis] * py);
    const hit = (low, high) => {
      let near = 0;
      let far = Infinity;
      for (let axis = 0; axis < 3; axis++) {
        const a = (low[axis] - view.eye[axis]) / ray[axis];
        const b = (high[axis] - view.eye[axis]) / ray[axis];
        near = Math.max(near, Math.min(a, b));
        far = Math.min(far, Math.max(a, b));
      }
      return near <= far ? near : Infinity;
    };
    let best = null;
    let distance = Infinity;
    for (const tool of tools) {
      const block = blocks[tool.index];
      const at = hit([tool.x - 0.42, block.y, tool.z - 0.42], [tool.x + 0.42, block.y + block.h + 0.1, tool.z + 0.42]);
      if (at < distance) { distance = at; best = { group: tool.group, tool }; }
    }
    for (const group of groups) {
      const at = hit([group.x - group.hx, 0, group.z - group.hz], [group.x + group.hx, PLATE, group.z + group.hz]);
      if (at < distance) { distance = at; best = { group, tool: null }; }
    }
    return best;
  }

  // ---- Motion ------------------------------------------------------------

  const near = index => Math.abs(travel.s - index) < 0.35;
  const exploring = () => travel.s < 1.35;
  const cityOpen = () => exploring() || near(5);
  const blocks = tools.map(tool => ({ h: 0.01, y: PLATE, dim: 0, lift: 0, delay: Math.hypot(tool.x, tool.z) * 0.045 }));
  const plates = groups.map(() => ({ dim: 0 }));
  let revealed = 0;

  // Allowed blocks stand on their plate, asking blocks float above it, and denied
  // blocks sink into it, so the permission result never depends on colour alone.
  function settle(delta, instant) {
    let moving = false;
    const ease = (from, to, rate) => {
      if (Math.abs(to - from) < 0.002) return to;
      moving = true;
      return instant ? to : from + (to - from) * (1 - Math.exp(-rate * delta));
    };
    revealed += delta;
    const filtering = near(5);
    const focus = exploring() ? state.group : null;
    tools.forEach((tool, index) => {
      const block = blocks[index];
      if (!instant && revealed < block.delay) { moving = true; return; }
      const verdict = verdictOf(tool);
      const outside = (focus && focus !== tool.group) || (filtering && tool.row.hidden);
      block.h = ease(block.h, verdict === 'deny' ? 0.07 : RISK[tool.risk].height, 7);
      block.y = ease(block.y, PLATE + (verdict === 'ask' ? 0.55 : 0) + (state.tool === tool ? 0.3 : 0), 7);
      block.dim = ease(block.dim, outside ? 0.86 : verdict === 'deny' ? 0.55 : 0, 9);
      block.lift = ease(block.lift, state.hover === tool || state.tool === tool ? 1 : 0, 14);
    });
    groups.forEach((group, index) => {
      plates[index].dim = ease(plates[index].dim, focus && focus !== group ? 0.7 : 0, 9);
    });
    for (const [risk] of lanes) {
      gates[risk] = ease(gates[risk], { allow: 1, ask: 0.42, deny: 0 }[MODES[state.mode][risk]], 5);
    }
    live.stride = ease(live.stride, pace, 3);
    for (const [index, stop] of stops.entries()) {
      if (stop.at.city || (Math.abs(travel.s - index) > 0.75 && travel.s < stops.length - 1.7)) continue;
      if (stop.at.built < 4) { stop.at.built = instant ? 4 : stop.at.built + delta; moving = true; }
    }
    for (let axis = 0; axis < 3; axis++) {
      shade.stage[axis] = ease(shade.stage[axis], shade.wantStage[axis], 4);
      shade.accent[axis] = ease(shade.accent[axis], shade.wantAccent[axis], 4);
    }
    return moving;
  }

  // The season picker recolours the whole world, not only the example window.
  const shade = { stage: [23 / 255, 23 / 255, 22 / 255], accent: [...RISK.danger.color] };
  function readSeason() {
    const style = window.getComputedStyle(demo);
    const parse = name => {
      const hex = parseInt(style.getPropertyValue(name).trim().slice(1), 16);
      return [hex >> 16 & 255, hex >> 8 & 255, hex & 255].map(value => value / 255);
    };
    shade.wantStage = parse('--w0');
    shade.wantAccent = parse('--wa');
  }
  readSeason();

  // ---- Renderer ----------------------------------------------------------

  const VERTEX = `#version 300 es
    layout(location=0) in vec3 aCorner;
    layout(location=1) in vec3 aNormal;
    layout(location=2) in vec4 iPlace;   // x, base y, z, height
    layout(location=3) in vec4 iColor;   // rgb, dim
    layout(location=4) in vec4 iShape;   // half width, half depth, highlight, yaw
    uniform mat4 uView, uLight;
    uniform float uStud;
    out vec3 vNormal, vWorld, vColor;
    out vec4 vShadow;
    out float vDim, vGlow;
    void main() {
      vec3 local;
      if (uStud > .5) {
        local = vec3(0., iPlace.w * .055, 0.) + aCorner * vec3(iShape.x, iPlace.w, iShape.x);
      } else {
        vec3 half3 = vec3(iShape.x, iPlace.w * .5, iShape.y);
        float r = min(.055, min(half3.y, min(half3.x, half3.z)));
        local = vec3(0., half3.y, 0.) + aCorner * (half3 - r) + aNormal * r;
      }
      float s = sin(iShape.w), c = cos(iShape.w);
      mat3 turn = mat3(c, 0., -s, 0., 1., 0., s, 0., c);
      vec3 world = iPlace.xyz + turn * local;
      vNormal = turn * aNormal; vWorld = world; vColor = iColor.rgb; vDim = iColor.a; vGlow = iShape.z;
      vShadow = uLight * vec4(world, 1.);
      gl_Position = uView * vec4(world, 1.);
    }`;
  const SHADOW = `
    uniform highp sampler2DShadow uShadow;
    float lit(vec4 place, float bias) {
      vec3 p = place.xyz / place.w * .5 + .5;
      if (any(lessThan(p, vec3(0.))) || any(greaterThan(p, vec3(1.)))) return 1.;
      float sum = 0.;
      for (int x = 0; x < 4; x++) for (int y = 0; y < 4; y++)
        sum += texture(uShadow, vec3(p.xy + (vec2(x, y) - 1.5) * 1.35 / 2048., p.z - bias));
      return sum / 16.;
    }`;
  const FRAGMENT = `#version 300 es
    precision highp float;
    in vec3 vNormal, vWorld, vColor;
    in vec4 vShadow;
    in float vDim, vGlow;
    uniform vec3 uSun, uEye, uStage, uFocus;
    uniform float uSize;
    out vec4 outColor;
    ${SHADOW}
    void main() {
      vec3 n = normalize(vNormal);
      float facing = max(dot(n, uSun), 0.);
      float sun = facing * lit(vShadow, .0008 + .0016 * (1. - facing));
      float ground = mix(.62, 1., smoothstep(0., .8, vWorld.y));
      vec3 sky = mix(vec3(.30, .29, .28), vec3(.50, .52, .55), n.y * .5 + .5) * ground;
      vec3 albedo = pow(vColor, vec3(2.2));
      albedo = mix(albedo, min(albedo * 1.25 + .06, 1.), vGlow);
      vec3 color = albedo * (sky + vec3(.74, .72, .68) * sun);
      vec3 h = normalize(uSun + normalize(uEye - vWorld));
      color += .10 * pow(max(dot(n, h), 0.), 42.) * sun;
      color = pow(color, vec3(1. / 2.2));
      color = mix(color, uStage * 1.7 * (.75 + .5 * sun), vDim);
      float fade = 1. - smoothstep(uSize * .3, uSize * .82, length(vWorld.xz - uFocus.xz));
      outColor = vec4(mix(uStage, color, fade), 1.);
    }`;
  const FLOOR_VERTEX = `#version 300 es
    uniform mat4 uView, uLight;
    uniform float uSize;
    uniform vec3 uFocus;
    out vec4 vShadow;
    out vec2 vGround;
    void main() {
      vec2 corner = vec2(gl_VertexID & 1, gl_VertexID >> 1) * 2. - 1.;
      vec4 world = vec4(corner.x * uSize + uFocus.x, 0., corner.y * uSize + uFocus.z, 1.);
      vGround = world.xz;
      vShadow = uLight * world;
      gl_Position = uView * world;
    }`;
  const FLOOR_FRAGMENT = `#version 300 es
    precision highp float;
    in vec4 vShadow;
    in vec2 vGround;
    uniform vec3 uStage, uFocus, uSun;
    uniform float uSize;
    out vec4 outColor;
    ${SHADOW}
    void main() {
      vec2 cell = fract(vGround) - .5;
      float r = length(cell);
      vec2 step2 = fwidth(vGround);
      float blur = max(step2.x, step2.y);
      float soft = max(blur, .015);
      float detail = 1. - smoothstep(.22, .6, blur);
      vec2 toSun = normalize(uSun.xz);
      float top = 1. - smoothstep(.29 - soft, .29 + soft, r);
      float rim = top * smoothstep(.29 - soft * 3., .29, r) * dot(normalize(cell + 1e-5), toSun);
      float shade = (1. - top) * (1. - smoothstep(.27, .36, length(cell + toSun * .11)));
      vec3 base = uStage * 2.2 * (1. + (.08 * top + .34 * rim - .24 * shade) * detail);
      base *= mix(.42, 1., lit(vShadow, .0009));
      float fade = 1. - smoothstep(uSize * .24, uSize * .82, length(vGround - uFocus.xz));
      outColor = vec4(mix(uStage, base, fade), 1.);
    }`;
  const DEPTH_FRAGMENT = `#version 300 es
    precision highp float;
    void main() {}`;

  // A cube whose edges are rounded by a constant radius at any block size.
  function roundedBox() {
    const steps = [[-1, -1], [-1, -0.45], [-1, 0], [1, 0], [1, 0.45], [1, 1]];
    const vertices = [];
    const indices = [];
    for (let axis = 0; axis < 3; axis++) {
      for (const sign of [-1, 1]) {
        const base = vertices.length / 6;
        for (const [cu, tu] of steps) {
          for (const [cv, tv] of steps) {
            const corner = [];
            const normal = [];
            corner[axis] = sign; normal[axis] = sign;
            corner[(axis + 1) % 3] = cu; normal[(axis + 1) % 3] = tu;
            corner[(axis + 2) % 3] = cv; normal[(axis + 2) % 3] = tv;
            vertices.push(...corner, ...normalize(normal));
          }
        }
        for (let u = 0; u < 5; u++) {
          for (let v = 0; v < 5; v++) {
            const a = base + u * 6 + v;
            const quad = [a, a + 6, a + 7, a, a + 7, a + 1];
            indices.push(...(sign > 0 ? quad : quad.reverse()));
          }
        }
      }
    }
    return { vertices, indices };
  }

  function stud() {
    const sides = 24;
    const vertices = [];
    const indices = [];
    for (let side = 0; side <= sides; side++) {
      const angle = side / sides * Math.PI * 2;
      const x = Math.cos(angle);
      const z = Math.sin(angle);
      vertices.push(x, 0, z, x, 0, z, x, 1, z, x, 0, z, x, 1, z, 0, 1, 0);
    }
    const top = vertices.length / 6;
    vertices.push(0, 1, 0, 0, 1, 0);
    for (let side = 0; side < sides; side++) {
      const a = side * 3;
      indices.push(a, a + 1, a + 4, a, a + 4, a + 3, a + 2, top, a + 5);
    }
    return { vertices, indices };
  }

  function createRenderer() {
    const gl = canvas.getContext('webgl2', { antialias: true, alpha: false, powerPreference: 'low-power' });
    if (!gl) return null;

    function program(vertex, fragment) {
      const result = gl.createProgram();
      for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
        const shader = gl.createShader(type);
        gl.shaderSource(shader, source);
        gl.compileShader(shader);
        gl.attachShader(result, shader);
        if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS) && !gl.isContextLost()) {
          throw new Error('World shader: ' + gl.getShaderInfoLog(shader));
        }
      }
      gl.linkProgram(result);
      if (!gl.getProgramParameter(result, gl.LINK_STATUS) && !gl.isContextLost()) {
        throw new Error('World program: ' + gl.getProgramInfoLog(result));
      }
      const uniforms = new Map();
      return { use: () => gl.useProgram(result), at: name => {
        if (!uniforms.has(name)) uniforms.set(name, gl.getUniformLocation(result, name));
        return uniforms.get(name);
      } };
    }

    const FLOATS = 12;
    let boxTotal = tools.length + groups.length;
    let studTotal = tools.length;
    for (const { bricks } of scenes) {
      for (const brick of bricks) {
        boxTotal++;
        // Whole-unit bricks get one stud per unit unless the scene placed its own.
        if (brick.studs === true) {
          brick.studs = [];
          const across = Math.max(1, Math.round(brick.w));
          const deep = Math.max(1, Math.round(brick.d));
          for (let i = 0; i < across; i++) {
            for (let j = 0; j < deep; j++) brick.studs.push([((i + 0.5) / across - 0.5) * brick.w, ((j + 0.5) / deep - 0.5) * brick.d]);
          }
        }
        brick.studs = brick.studs || [];
        studTotal += brick.studs.length;
      }
    }

    function batch(size) {
      const data = new Float32Array(size * FLOATS);
      const buffer = gl.createBuffer();
      gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
      gl.bufferData(gl.ARRAY_BUFFER, data.byteLength, gl.DYNAMIC_DRAW);
      return { data, buffer, count: 0, push(x, y, z, h, color, dim, hx, hz, glow, yaw) {
        const at = this.count++ * FLOATS;
        data[at] = x; data[at + 1] = y; data[at + 2] = z; data[at + 3] = h;
        data[at + 4] = color[0]; data[at + 5] = color[1]; data[at + 6] = color[2]; data[at + 7] = dim;
        data[at + 8] = hx; data[at + 9] = hz; data[at + 10] = glow; data[at + 11] = yaw;
      } };
    }

    function mesh({ vertices, indices }, instances) {
      const vao = gl.createVertexArray();
      gl.bindVertexArray(vao);
      gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
      gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(vertices), gl.STATIC_DRAW);
      for (let slot = 0; slot < 2; slot++) {
        gl.enableVertexAttribArray(slot);
        gl.vertexAttribPointer(slot, 3, gl.FLOAT, false, 24, slot * 12);
      }
      gl.bindBuffer(gl.ARRAY_BUFFER, instances.buffer);
      for (let slot = 2; slot < 5; slot++) {
        gl.enableVertexAttribArray(slot);
        gl.vertexAttribPointer(slot, 4, gl.FLOAT, false, FLOATS * 4, (slot - 2) * 16);
        gl.vertexAttribDivisor(slot, 1);
      }
      gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer());
      gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, new Uint16Array(indices), gl.STATIC_DRAW);
      gl.bindVertexArray(null);
      return { vao, count: indices.length };
    }

    const solid = program(VERTEX, FRAGMENT);
    const depth = program(VERTEX, DEPTH_FRAGMENT);
    const floor = program(FLOOR_VERTEX, FLOOR_FRAGMENT);
    const boxes = batch(boxTotal);
    const studs = batch(studTotal);
    const box = mesh(roundedBox(), boxes);
    const knob = mesh(stud(), studs);
    const empty = gl.createVertexArray();

    const shadow = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, shadow);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.DEPTH_COMPONENT24, 2048, 2048);
    for (const [key, value] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR],
      [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE],
      [gl.TEXTURE_COMPARE_MODE, gl.COMPARE_REF_TO_TEXTURE], [gl.TEXTURE_COMPARE_FUNC, gl.LEQUAL]]) {
      gl.texParameteri(gl.TEXTURE_2D, key, value);
    }
    const target2D = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, target2D);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, shadow, 0);
    gl.drawBuffers([gl.NONE]);
    gl.readBuffer(gl.NONE);
    gl.enable(gl.DEPTH_TEST);
    gl.enable(gl.CULL_FACE);

    const still = [0, 0, 0];
    function fill() {
      boxes.count = studs.count = 0;
      const reach = camera.size * 0.82 + 12;
      const seen = (x, z) => Math.hypot(x - view.center[0], z - view.center[2]) < reach;
      if (seen(0, 0)) {
        tools.forEach((tool, index) => {
          const block = blocks[index];
          const color = tool.risk === 'danger' ? shade.accent : RISK[tool.risk].color;
          boxes.push(tool.x, block.y, tool.z, block.h, color, block.dim, 0.42, 0.42, block.lift, 0);
          studs.push(tool.x, block.y + block.h, tool.z, 0.11, color, block.dim, 0.23, 0, block.lift, 0);
        });
        groups.forEach((group, index) => boxes.push(group.x, 0, group.z, PLATE, COLOR.p, plates[index].dim, group.hx, group.hz, 0, 0));
      }
      for (const made of scenes) {
        if (!seen(made.x, made.z)) continue;
        for (const brick of made.bricks) {
          // Bricks drop into place in order the first time a scene is visited.
          const age = clamp((made.built - brick.delay) / 0.55, 0, 1);
          if (!age) continue;
          const fall = (1 - age) * (1 - age) * 5;
          const [dx, dy, dz] = brick.move ? brick.move(brick) : still;
          const color = brick.paint === RISK.danger.color || brick.color === 'accent' ? shade.accent : brick.paint || brick.color;
          const x = brick.x + dx;
          const y = brick.y + dy + fall;
          const z = brick.z + dz;
          const [wx, wz] = made.world(x, z);
          boxes.push(wx, y, wz, brick.h, color, 0, brick.w / 2 - 0.015, brick.d / 2 - 0.015, 0, made.angle + brick.yaw);
          const size = brick.knob || 1;
          for (const [sx, sz] of brick.studs) {
            const [px, pz] = made.world(x + sx, z + sz);
            studs.push(px, y + brick.h, pz, 0.12 * size, color, 0, 0.25 * size, 0, 0, 0);
          }
        }
      }
      for (const { buffer, data, count } of [boxes, studs]) {
        gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
        gl.bufferSubData(gl.ARRAY_BUFFER, 0, data, 0, count * FLOATS);
      }
    }

    function drawBricks(shader, matrix) {
      gl.uniformMatrix4fv(shader.at('uView'), false, matrix);
      gl.uniformMatrix4fv(shader.at('uLight'), false, view.light);
      gl.uniform1f(shader.at('uStud'), 0);
      gl.bindVertexArray(box.vao);
      gl.drawElementsInstanced(gl.TRIANGLES, box.count, gl.UNSIGNED_SHORT, 0, boxes.count);
      gl.uniform1f(shader.at('uStud'), 1);
      gl.bindVertexArray(knob.vao);
      gl.drawElementsInstanced(gl.TRIANGLES, knob.count, gl.UNSIGNED_SHORT, 0, studs.count);
    }

    function light(shader) {
      shader.use();
      gl.uniform3fv(shader.at('uSun'), view.sun);
      gl.uniform3fv(shader.at('uStage'), shade.stage);
      gl.uniform3fv(shader.at('uFocus'), view.center);
      gl.uniform1f(shader.at('uSize'), camera.size);
    }

    return { draw() {
      fill();
      gl.bindTexture(gl.TEXTURE_2D, null);
      gl.bindFramebuffer(gl.FRAMEBUFFER, target2D);
      gl.viewport(0, 0, 2048, 2048);
      gl.clear(gl.DEPTH_BUFFER_BIT);
      depth.use();
      drawBricks(depth, view.light);
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      gl.viewport(0, 0, canvas.width, canvas.height);
      gl.clearColor(...shade.stage, 1);
      gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
      gl.bindTexture(gl.TEXTURE_2D, shadow);
      light(solid);
      gl.uniform3fv(solid.at('uEye'), view.eye);
      drawBricks(solid, view.matrix);
      light(floor);
      gl.uniformMatrix4fv(floor.at('uView'), false, view.matrix);
      gl.uniformMatrix4fv(floor.at('uLight'), false, view.light);
      gl.disable(gl.CULL_FACE);
      gl.bindVertexArray(empty);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
      gl.enable(gl.CULL_FACE);
    } };
  }

  // ---- Labels ------------------------------------------------------------

  const tag = text => {
    const element = node('span', 'map-tag', text);
    labels.append(element);
    return { element, width: 0, height: 0 };
  };
  // The biggest groups come first and win when names would overlap.
  const tags = [...groups].sort((a, b) => b.tools.length - a.tools.length).map(group => ({ ...tag(group.label), group,
    at: [group.x, PLATE + 2.4, group.z] }));
  stops.forEach((stop, index) => {
    for (const item of stop.at.tags || []) {
      const [x, z] = stop.at.world(item.x, item.z);
      tags.push({ ...tag(item.text), stop: index, at: [x, item.y, z] });
    }
  });
  const pointerTag = node('span', 'map-tag map-tag-tool');
  labels.append(pointerTag);

  function measureTags() {
    for (const item of tags) {
      item.width = item.element.offsetWidth;
      item.height = item.element.offsetHeight;
    }
  }

  function placeLabels(scroll) {
    const taken = [];
    const named = cityOpen() ? state.hover || (exploring() ? state.tool : null) : null;
    pointerTag.classList.toggle('is-visible', Boolean(named));
    if (named) {
      const block = blocks[named.index];
      const at = project(named.x, block.y + block.h + 0.25, named.z);
      if (pointerTag.textContent !== named.name) pointerTag.textContent = named.name;
      const half = pointerTag.offsetWidth / 2 + 6;
      const x = clamp(at.x, half, Math.max(half, eye.width - half));
      const y = Math.max(100, at.y);
      pointerTag.style.transform = 'translate(' + x.toFixed(1) + 'px,' + y.toFixed(1) + 'px) translate(-50%,-100%)';
      taken.push({ x, y: y - 14, w: half * 2, h: 30 });
    }
    // Names stay out of the hero text, which has no slab behind it.
    const copy = stops[0].box;
    const heroTextRight = eye.stacked ? 0 : copy.right - 10;
    const heroTextBottom = eye.stacked && stops[0].free ? stops[0].free[0] - scroll : 0;
    const current = stops[Math.round(travel.s)];
    const wall = current.slab && current.beside && current.top - scroll < eye.height ? current.box : null;
    for (const item of tags) {
      const open = item.group
        ? cityOpen() && (!exploring() || !state.group || (state.group === item.group && !state.tool))
        : near(item.stop) && stops[item.stop].at.built > 1.2;
      let show = open;
      if (open) {
        const at = project(...item.at);
        const box = { x: at.x, y: at.y, w: item.width + 8, h: item.height + 5 };
        show = box.x > box.w / 2 && box.x < eye.width - box.w / 2 && box.y > 76 && box.y < eye.height - box.h &&
          !(wall && box.x + box.w / 2 > wall.left && box.x - box.w / 2 < wall.right) &&
          !(travel.s < 0.6 && (box.x - box.w / 2 < heroTextRight || box.y - box.h < heroTextBottom)) &&
          !taken.some(other => Math.abs(other.x - box.x) < (other.w + box.w) / 2 && Math.abs(other.y - box.y) < (other.h + box.h) / 2);
        if (show) {
          taken.push(box);
          item.element.style.transform = 'translate(' + at.x.toFixed(1) + 'px,' + at.y.toFixed(1) + 'px) translate(-50%,-50%)';
        }
      }
      item.element.classList.toggle('is-visible', show);
    }
  }

  // ---- Slabs -------------------------------------------------------------

  // Each slab swings in from below, lies flat while it is read, and swings away above.
  function tiltSlabs(scroll) {
    for (const stop of stops) {
      const { slab } = stop;
      if (!slab) continue;
      const above = (stop.top - scroll) / eye.height;
      const below = (stop.bottom - scroll) / eye.height;
      if (above > 1.6 || below < -0.6) continue;
      const arriving = clamp((above - 0.42) / 0.6, 0, 1.2);
      const leaving = clamp((0.5 - below) / 0.55, 0, 1.2);
      const amount = reducedMotion.matches ? 0 : arriving - leaving;
      let transform = '';
      if (!reducedMotion.matches) {
        const side = stop.box.left > eye.width - stop.box.right ? -1 : 1;
        const strength = eye.stacked ? 0.55 : 1;
        const away = Math.abs(amount);
        // Everything turns about the slab edge nearest the middle of the screen, as
        // seen from the centre of the window.
        const hingeY = amount > 0 ? stop.top - scroll : stop.bottom - scroll;
        const originX = eye.width / 2 - stop.box.left;
        const originY = eye.height / 2 - (stop.top - scroll);
        slab.style.transformOrigin = originX.toFixed(1) + 'px ' + originY.toFixed(1) + 'px';
        const hx = (stop.box.left + stop.box.right) / 2 - eye.width / 2;
        const hy = hingeY - eye.height / 2;
        // Past the edges a slab moves off faster, so no corner lingers in view.
        const clear = eye.height * (clamp(above - 0.72, 0, 0.9) * 0.8 - clamp(0.28 - below, 0, 0.9) * 1.1);
        transform = 'perspective(1200px) translate3d(' + hx.toFixed(1) + 'px,' + (hy + clear).toFixed(1) + 'px,' + (-260 * away * strength).toFixed(1) + 'px) ' +
          'rotateX(' + (-24 * amount * strength).toFixed(2) + 'deg) rotateY(' + (30 * away * side * strength).toFixed(2) + 'deg) ' +
          'translate3d(' + (-hx).toFixed(1) + 'px,' + (-hy).toFixed(1) + 'px,0)';
      }
      if (slab.style.transform !== transform) slab.style.transform = transform;
    }
  }

  // ---- Input -------------------------------------------------------------

  const pointers = new Map();
  let travelled = 0;
  let pinch = 0;

  const spread = () => {
    const [a, b] = [...pointers.values()];
    return Math.hypot(a.x - b.x, a.y - b.y);
  };
  // The view buttons keep to the side the current slab leaves free.
  const controls = byId('mapControls');
  function placeControls() {
    const slab = stops[Math.round(travel.s)].element.dataset.side;
    const side = slab === 'right' && !eye.stacked ? 'left' : 'right';
    if (controls.dataset.at !== side) controls.dataset.at = side;
  }
  function setZoom(next) {
    zoom = clamp(next, 0.6, 3.5);
    wake();
  }
  function setPlaying(next) {
    playing = next;
    spin.setAttribute('aria-pressed', String(playing));
    wake();
  }
  function turnBy(turn, tilt) {
    travel.turn += turn;
    travel.tilt = clamp(travel.tilt + tilt, -1.1, 1.1);
    wake();
  }

  function bindInput() {
    let dragging = false;
    canvas.addEventListener('pointerdown', event => {
      if (event.button !== 0) return;
      if (!pointers.size) travelled = 0;
      pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
      canvas.setPointerCapture(event.pointerId);
      if (pointers.size === 2) { pinch = spread(); travelled = Infinity; }
    });
    canvas.addEventListener('pointermove', event => {
      const last = pointers.get(event.pointerId);
      if (!last) {
        const found = event.pointerType === 'touch' ? null : pick(event.clientX, event.clientY);
        canvas.style.cursor = found ? 'pointer' : 'grab';
        setHover(found?.tool || null);
        return;
      }
      const dx = event.clientX - last.x;
      const dy = event.clientY - last.y;
      last.x = event.clientX;
      last.y = event.clientY;
      if (pointers.size === 2) {
        const next = spread();
        if (pinch > 0) setZoom(zoom * next / pinch);
        pinch = next;
        return;
      }
      travelled += Math.abs(dx) + Math.abs(dy);
      if (travelled < 6) return;
      dragging = true;
      canvas.style.cursor = 'grabbing';
      turnBy(-dx * 0.006, dy * 0.005);
    });
    const release = event => {
      if (!pointers.delete(event.pointerId)) return;
      canvas.style.cursor = 'grab';
      wake();
      const clicked = event.type === 'pointerup' && !dragging && travelled < 6;
      if (!pointers.size) dragging = false;
      if (!clicked) return;
      const found = pick(event.clientX, event.clientY);
      if (near(5)) {
        if (found?.tool) openInCatalog(found.tool);
        return;
      }
      if (!exploring()) return;
      choose(found?.group || null, found?.tool || null, false);
      // The details live on the slab below the opening view.
      if (found && travel.s < 0.6) root.scrollIntoView();
    };
    canvas.addEventListener('pointerup', release);
    canvas.addEventListener('pointercancel', release);
    canvas.addEventListener('pointerleave', () => { if (!pointers.size) setHover(null); });
    // Plain scrolling belongs to the page; trackpad pinches also arrive with Ctrl.
    canvas.addEventListener('wheel', event => {
      if (!event.ctrlKey) return;
      event.preventDefault();
      setZoom(zoom * Math.exp(-event.deltaY * 0.004));
    }, { passive: false });
    canvas.addEventListener('keydown', event => {
      if (event.ctrlKey || event.metaKey || event.altKey) return;
      const turn = { ArrowLeft: -0.18, ArrowRight: 0.18 }[event.key];
      if (turn) turnBy(turn, 0);
      else if (event.key === '+' || event.key === '=') setZoom(zoom * 1.25);
      else if (event.key === '-') setZoom(zoom / 1.25);
      else if (event.key === 'Escape' && state.group) choose(state.tool ? state.group : null, null, false);
      else return;
      event.preventDefault();
    });
    byId('mapZoomIn').addEventListener('click', () => setZoom(zoom * 1.35));
    byId('mapZoomOut').addEventListener('click', () => setZoom(zoom / 1.35));
    byId('mapReset').addEventListener('click', () => {
      zoom = 1;
      travel.turn = travel.tilt = 0;
      choose(null, null, false);
    });
    spin.addEventListener('click', () => setPlaying(!playing));
  }

  // ---- Start -------------------------------------------------------------

  function showFallback() {
    document.documentElement.classList.remove('world');
    byId('mapFallback').hidden = false;
    byId('mapControls').hidden = true;
  }

  function start() {
    let renderer = null;
    document.documentElement.classList.add('world');
    try { renderer = createRenderer(); } catch (error) { console.warn(error.message); }
    if (!renderer) showFallback();

    let frame = 0;
    let last = 0;
    let calm = 0;
    let quality = 1;
    let slow = 0;

    // Slower graphics cards get fewer pixels until the world moves smoothly. Very long
    // frames are a background tab or a page load, not the card.
    function watchSpeed(gap) {
      if (gap > 160) return;
      slow = Math.max(0, slow + (gap > 26 ? 1 : -1));
      if (slow < 24 || quality < 0.5) return;
      slow = 0;
      quality *= 0.8;
      resize();
    }

    function resize() {
      measure();
      // Large screens render at fewer pixels rather than fewer frames.
      const ratio = Math.min(window.devicePixelRatio || 1, 2, Math.sqrt(3.4e6 / (eye.width * eye.height))) * quality;
      const width = Math.round(eye.width * ratio);
      const height = Math.round(eye.height * ratio);
      if (canvas.width !== width || canvas.height !== height) { canvas.width = width; canvas.height = height; }
      measureTags();
      wake();
    }

    // On phones a slab can fill the screen; nothing behind it needs drawing.
    function covered(scroll) {
      return eye.stacked && stops.some(stop => stop.slab && stop.top - scroll < 60 && stop.bottom - scroll > eye.height);
    }

    function tick(now) {
      frame = 0;
      if (document.hidden) return;
      const scroll = window.scrollY;
      const delta = last ? clamp((now - last) / 1000, 0, 0.1) : 1 / 60;
      const instant = reducedMotion.matches;
      tiltSlabs(scroll);
      if (!renderer) return;
      if (playing) {
        live.clock += delta;
        live.walk += delta * (0.4 + live.stride);
        if (travel.s < 1.02 && !state.group && !pointers.size) travel.turn += delta * 0.07;
      }
      if (last) watchSpeed(now - last);
      const travelling = follow(scroll, delta, instant);
      const moving = settle(delta, instant);
      const hidden = covered(scroll);
      if (!hidden) {
        updateView();
        renderer.draw();
        placeLabels(scroll);
      }
      placeControls();
      calm = travelling || moving ? 0 : calm + 1;
      if (calm < 3 || (playing && !hidden)) {
        last = now;
        frame = window.requestAnimationFrame(tick);
      } else last = 0;
    }
    wake = () => { calm = 0; if (!frame && !document.hidden) frame = window.requestAnimationFrame(tick); };

    canvas.addEventListener('webglcontextlost', event => { event.preventDefault(); renderer = null; });
    canvas.addEventListener('webglcontextrestored', () => {
      try { renderer = createRenderer(); } catch { renderer = null; }
      if (!renderer) showFallback();
      wake();
    });
    document.addEventListener('visibilitychange', () => { last = 0; wake(); });
    window.addEventListener('scroll', () => wake(), { passive: true });
    window.addEventListener('resize', resize);
    reducedMotion.addEventListener?.('change', () => setPlaying(!reducedMotion.matches));
    if ('ResizeObserver' in window) new ResizeObserver(resize).observe(byId('mainContent'));
    document.fonts?.ready.then(resize);
    document.addEventListener('uai:catalog', () => wake());
    document.addEventListener('uai:season', () => { readSeason(); wake(); });
    document.addEventListener('uai:demo', event => { pace = event.detail; wake(); });
    if (renderer) {
      bindInput();
      byId('mapControls').hidden = false;
      setPlaying(playing);
    }
    resize();
    // A deep link starts at its own scene instead of flying there from the city.
    travel.s = progress(window.scrollY);
  }

  renderMode();
  renderPanel(false);
  byId('mapBar').hidden = false;
  start();
})();
