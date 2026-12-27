'use strict';

(() => {
  // world.js listens for these to keep the 3D scenes in step with the page.
  const tell = (name, detail) => document.dispatchEvent(new CustomEvent('uai:' + name, { detail }));

  function setupNavigation() {
    const header = document.getElementById('siteHeader');
    const toggle = document.getElementById('mobileMenuToggle');
    const nav = document.getElementById('siteNav');
    if (!header || !toggle || !nav) return;
    const mobile = window.matchMedia('(max-width: 63.999rem)');
    const label = toggle.querySelector('.menu-label');
    let open = false;

    function setOpen(requested) {
      open = mobile.matches && requested;
      nav.hidden = mobile.matches && !open;
      toggle.hidden = !mobile.matches;
      toggle.setAttribute('aria-expanded', String(open));
      toggle.setAttribute('aria-label', open ? 'Close navigation' : 'Open navigation');
      if (label) label.textContent = open ? 'Close' : 'Menu';
    }

    const inside = target => header.contains(target) || nav.contains(target);

    toggle.addEventListener('click', () => setOpen(!open));
    nav.addEventListener('click', event => {
      if (event.target.closest('a')) setOpen(false);
    });
    document.addEventListener('keydown', event => {
      if (event.key === 'Escape' && open) {
        event.preventDefault();
        setOpen(false);
        toggle.focus();
      }
    });
    document.addEventListener('pointerdown', event => {
      if (open && !inside(event.target)) setOpen(false);
    });
    document.addEventListener('focusin', event => {
      if (open && !inside(event.target)) setOpen(false);
    });
    const resized = () => {
      const active = document.activeElement;
      setOpen(false);
      if (mobile.matches && nav.contains(active)) toggle.focus({ preventScroll: true });
      else if (!mobile.matches && active === toggle) nav.querySelector('a')?.focus({ preventScroll: true });
    };
    if (mobile.addEventListener) mobile.addEventListener('change', resized);
    else mobile.addListener(resized);
    setOpen(false);
  }

  function setupDemo() {
    const tabs = document.getElementById('demoTabs');
    if (!tabs) return;
    const buttons = [...tabs.querySelectorAll('[role="tab"]')];
    if (!buttons.length) return;

    function select(index, focus) {
      buttons.forEach((button, position) => {
        const active = position === index;
        button.setAttribute('aria-selected', String(active));
        button.tabIndex = active ? 0 : -1;
        const panel = document.getElementById(button.getAttribute('aria-controls'));
        if (panel) panel.hidden = !active;
      });
      // The character in the scene stands still, then walks, then runs.
      tell('demo', index);
      if (focus) buttons[index].focus();
    }

    tabs.addEventListener('click', event => {
      const button = event.target.closest('[role="tab"]');
      if (!button) return;
      select(buttons.indexOf(button), false);
    });
    tabs.addEventListener('keydown', event => {
      const step = ['ArrowRight', 'ArrowDown'].includes(event.key) ? 1
        : ['ArrowLeft', 'ArrowUp'].includes(event.key) ? -1 : 0;
      if (step) {
        const current = buttons.findIndex(button => button.getAttribute('aria-selected') === 'true');
        event.preventDefault();
        select((current + step + buttons.length) % buttons.length, true);
      } else if (event.key === 'Home' || event.key === 'End') {
        event.preventDefault();
        select(event.key === 'Home' ? 0 : buttons.length - 1, true);
      }
    });
    select(0, false);
    tabs.hidden = false;
  }

  function setupThemes() {
    const picker = document.getElementById('themePicker');
    const preview = document.getElementById('agentDemo');
    if (!picker || !preview) return;
    const buttons = [...picker.querySelectorAll('button')];
    for (const button of buttons) {
      button.addEventListener('click', () => {
        preview.dataset.season = button.dataset.season;
        for (const other of buttons) other.setAttribute('aria-pressed', String(other === button));
        tell('season');
      });
    }
    picker.hidden = false;
  }

  function setupRecording() {
    const details = document.querySelector('.recording-details');
    const video = details?.querySelector('video');
    // Closing the disclosure must not leave a recording playing out of sight.
    details?.addEventListener('toggle', () => { if (!details.open) video.pause(); });
  }

  function copyHint(id) {
    if (id === 'catalogLink') return 'Open the link to restore these filters.';
    if (id === 'loadstringCode') return 'Paste it into your executor.';
    if (id === 'sdkCode') return 'Paste it into your script.';
    return 'Paste it into UAI.';
  }

  function setupCopy() {
    const status = document.getElementById('copyStatus');
    let statusTimer;
    function announce(message, duration) {
      if (!status) return;
      window.clearTimeout(statusTimer);
      status.textContent = message;
      statusTimer = window.setTimeout(() => { status.textContent = ''; }, duration);
    }

    function selectText(target) {
      try {
        const focusTarget = target.closest('pre') || target;
        if (!focusTarget.hasAttribute('tabindex')) focusTarget.setAttribute('tabindex', '-1');
        focusTarget.focus({ preventScroll: true });
        const selection = window.getSelection();
        if (!selection) return false;
        const range = document.createRange();
        range.selectNodeContents(target);
        selection.removeAllRanges();
        selection.addRange(range);
        return true;
      } catch {
        return false;
      }
    }

    document.querySelectorAll('[data-copy]').forEach(button => {
      const target = document.getElementById(button.dataset.copy);
      const label = button.querySelector('[data-copy-label]');
      if (!target || !label) return;
      const defaultLabel = label.textContent;
      const name = button.dataset.copyName || 'Text';
      let resetTimer;
      let copying = false;
      button.addEventListener('click', async () => {
        if (copying) return;
        copying = true;
        window.clearTimeout(resetTimer);
        button.setAttribute('aria-busy', 'true');
        button.setAttribute('aria-disabled', 'true');
        label.textContent = 'Copying…';
        try {
          if (!navigator.clipboard?.writeText) throw new Error('Clipboard unavailable');
          await navigator.clipboard.writeText(target.textContent.trim());
          label.textContent = 'Copied';
          button.dataset.state = 'copied';
          announce(name + ' copied. ' + copyHint(button.dataset.copy), 4000);
        } catch {
          const selected = selectText(target);
          label.textContent = selected ? 'Text selected' : 'Copy manually';
          button.dataset.state = 'manual';
          announce(selected
            ? name + ' selected. Use Ctrl+C, ⌘C, or your device’s Copy command.'
            : 'Clipboard unavailable. Select the ' + name.toLowerCase() + ' text and copy it manually.', 10000);
        } finally {
          copying = false;
          button.removeAttribute('aria-busy');
          button.removeAttribute('aria-disabled');
          resetTimer = window.setTimeout(() => {
            label.textContent = defaultLabel;
            delete button.dataset.state;
          }, 2500);
        }
      });
      button.hidden = false;
    });
  }

  function setupCatalog() {
    const toolbar = document.getElementById('toolFilters');
    const search = document.getElementById('toolSearch');
    const category = document.getElementById('toolCategory');
    const clear = document.getElementById('clearFilters');
    const status = document.getElementById('catalogStatus');
    const empty = document.getElementById('catalogEmpty');
    const catalog = document.getElementById('toolCatalog');
    if (!toolbar || !search || !category || !clear || !status || !empty || !catalog) return;

    const groups = [...catalog.querySelectorAll('.tool-group')].map(element => {
      const label = element.querySelector('.tool-group-label').textContent;
      return {
        element, label, id: element.dataset.group, browsingOpen: element.open,
        count: element.querySelector('.tool-group-count'),
        rows: [...element.querySelectorAll('.tool-row')].map(row => ({
          element: row,
          text: (label + ' ' + row.textContent).toLowerCase(),
          risk: row.querySelector('.risk-danger') ? 'danger'
            : row.querySelector('.risk-write') ? 'write' : 'read',
        })),
      };
    });
    const total = groups.reduce((sum, group) => sum + group.rows.length, 0);
    const chips = [...document.querySelectorAll('#riskFilters .chip')];
    const share = document.getElementById('catalogShare');
    const link = document.getElementById('catalogLink');
    let filter = 'all';
    let filtering = false;
    let timer;

    function syncUrl() {
      const url = new URL(window.location.href);
      const shareUrl = new URL(window.location.href);
      shareUrl.search = '';
      const params = { toolQuery: search.value.trim(), toolGroup: category.value, toolRisk: filter === 'all' ? '' : filter };
      for (const [key, value] of Object.entries(params)) {
        if (value) { url.searchParams.set(key, value); shareUrl.searchParams.set(key, value); }
        else url.searchParams.delete(key);
      }
      shareUrl.hash = 'tools';
      if (link) link.textContent = shareUrl.href;
      // Replace the current entry so typing does not flood the Back button.
      if (url.href !== window.location.href) {
        try { window.history.replaceState(window.history.state, '', url); } catch { /* file previews may forbid history */ }
      }
    }

    function restoreUrl() {
      const params = new URL(window.location.href).searchParams;
      search.value = (params.get('toolQuery') || '').slice(0, 256);
      const wanted = params.get('toolGroup');
      category.value = groups.some(group => group.id === wanted) ? wanted : '';
      const risk = params.get('toolRisk');
      applyFilter(['read', 'write', 'danger'].includes(risk) ? risk : 'all');
    }

    function applyFilters() {
      window.clearTimeout(timer);
      const words = search.value.trim().toLowerCase().split(/\s+/).filter(Boolean);
      const active = words.length > 0 || category.value !== '' || filter !== 'all';
      let found = 0;
      let visibleGroups = 0;
      for (const group of groups) {
        if (active && !filtering) group.browsingOpen = group.element.open;
        let count = 0;
        for (const row of group.rows) {
          const matches = (!category.value || category.value === group.id) &&
            (filter === 'all' || filter === row.risk) &&
            words.every(word => row.text.includes(word));
          row.element.hidden = !matches;
          if (matches) count++;
        }
        group.element.hidden = count === 0;
        group.count.textContent = active
          ? count + ' / ' + group.rows.length + ' tools'
          : group.rows.length + ' tools';
        if (active) group.element.open = count > 0;
        else if (filtering) group.element.open = group.browsingOpen;
        found += count;
        if (count) visibleGroups++;
      }
      filtering = active;
      clear.disabled = !active;
      empty.hidden = found > 0;
      status.textContent = (active ? found + ' of ' + total : total) +
        (found === 1 && !active ? ' tool' : ' tools') + ' across ' + visibleGroups +
        (visibleGroups === 1 ? ' group' : ' groups');
      syncUrl();
      tell('catalog');
    }

    function applyFilter(next) {
      filter = next;
      for (const chip of chips) {
        chip.setAttribute('aria-pressed', String(chip.dataset.risk === (next === 'all' ? '' : next)));
      }
      applyFilters();
    }

    search.addEventListener('input', () => {
      window.clearTimeout(timer);
      timer = window.setTimeout(applyFilters, 80);
    });
    category.addEventListener('change', applyFilters);
    clear.addEventListener('click', () => {
      search.value = '';
      category.value = '';
      filter = 'all';
      for (const chip of chips) chip.setAttribute('aria-pressed', String(chip.dataset.risk === ''));
      applyFilters();
      search.focus();
    });
    for (const chip of chips) chip.addEventListener('click', () => applyFilter(chip.dataset.risk || 'all'));
    document.getElementById('catalogExpandAll')?.addEventListener('click', () => {
      for (const group of groups) if (!group.element.hidden) group.element.open = true;
    });
    document.getElementById('catalogCollapseAll')?.addEventListener('click', () => {
      for (const group of groups) if (!group.element.hidden) group.element.open = false;
    });
    document.addEventListener('keydown', event => {
      if (event.key !== '/' || event.ctrlKey || event.metaKey || event.altKey || event.isComposing) return;
      const tag = document.activeElement?.tagName;
      if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || document.activeElement?.isContentEditable) return;
      event.preventDefault();
      search.focus();
    });
    search.addEventListener('keydown', event => {
      if (event.key !== 'Escape' || !search.value) return;
      event.preventDefault();
      event.stopPropagation();
      search.value = '';
      applyFilters();
    });
    window.addEventListener('pageshow', restoreUrl);
    window.addEventListener('popstate', restoreUrl);
    restoreUrl();
    toolbar.hidden = false;
    document.getElementById('riskFilters').hidden = false;
    document.getElementById('catalogActions').hidden = false;
    if (share) share.hidden = false;
  }


  function setupSectionTracking() {
    if (!('IntersectionObserver' in window)) return;
    const links = [...document.querySelectorAll('.site-nav a[href^="#"]')];
    const sections = links.map(link => document.querySelector(link.getAttribute('href'))).filter(Boolean);
    const observer = new IntersectionObserver(entries => {
      for (const entry of entries) {
        const own = links.find(link => link.getAttribute('href') === '#' + entry.target.id);
        if (!entry.isIntersecting) { own?.removeAttribute('aria-current'); continue; }
        for (const link of links) {
          if (link.getAttribute('href') === '#' + entry.target.id) link.setAttribute('aria-current', 'location');
          else link.removeAttribute('aria-current');
        }
      }
    }, { rootMargin: '-20% 0px -65% 0px' });
    sections.forEach(section => observer.observe(section));
  }

  setupNavigation();
  setupDemo();
  setupThemes();
  setupRecording();
  setupCopy();
  setupCatalog();
  setupSectionTracking();
})();
