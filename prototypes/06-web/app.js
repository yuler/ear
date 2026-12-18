/* Wireframe viewer controller: variant switcher, viewport toggle, annotation toggle, URL hash sync. */
(() => {
  const VARIANTS = {
    a: window.EAR_VARIANT_A,
    b: window.EAR_VARIANT_B,
    c: window.EAR_VARIANT_C,
  };

  const state = {
    variant: 'a',
    viewport: 'desktop',
    notes: 'show',
  };

  const canvas = document.getElementById('canvas');
  const metaBox = document.getElementById('variant-meta');
  const frame = document.getElementById('viewport-frame');
  const browserUrl = document.getElementById('browser-url');
  const browserDim = document.getElementById('browser-dim');

  function syncButtons() {
    document.querySelectorAll('.seg').forEach((seg) => {
      const key = seg.dataset.control;
      seg.querySelectorAll('button').forEach((btn) => {
        const active = btn.dataset.val === state[key];
        btn.classList.toggle('on', active);
        if (btn.getAttribute('role') === 'tab') {
          btn.setAttribute('aria-selected', active ? 'true' : 'false');
        }
      });
    });
  }

  function render() {
    const v = VARIANTS[state.variant] || VARIANTS.a;
    document.body.dataset.notes = state.notes;
    frame.dataset.viewport = state.viewport;

    metaBox.innerHTML = `
      <div class="meta-title">${v.title}</div>
      <div class="meta-desc">${v.summary}</div>
      <div class="meta-flow">${v.flow}</div>
    `;
    browserUrl.textContent = `ear.yuler.dev — ${v.shortLabel}`;
    browserDim.textContent = state.viewport === 'desktop' ? '1200px · Desktop' : '390px · Mobile';

    canvas.innerHTML = v.render();
    syncButtons();
  }

  function applyHash() {
    const h = (location.hash || '').replace('#', '').toLowerCase();
    if (VARIANTS[h]) state.variant = h;
  }

  document.querySelectorAll('.seg button').forEach((btn) => {
    btn.addEventListener('click', () => {
      const key = btn.closest('.seg').dataset.control;
      state[key] = btn.dataset.val;
      if (key === 'variant') {
        history.replaceState(null, '', `#${state.variant}`);
      }
      render();
    });
  });

  window.addEventListener('keydown', (e) => {
    if (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA') return;
    if (e.key === '1') { state.variant = 'a'; history.replaceState(null, '', '#a'); render(); }
    if (e.key === '2') { state.variant = 'b'; history.replaceState(null, '', '#b'); render(); }
    if (e.key === '3') { state.variant = 'c'; history.replaceState(null, '', '#c'); render(); }
  });

  window.addEventListener('hashchange', () => {
    applyHash();
    render();
  });

  applyHash();
  render();
})();
