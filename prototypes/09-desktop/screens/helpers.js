// Shared chrome, SVG icons & helpers for Ear Desktop Layout Board
(function () {
  window.SCREENS = window.SCREENS || {};

  function esc(str) {
    return String(str).replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;');
  }

  const SVG_PATHS = {
    search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
    link: '<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>',
    settings: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33h.01a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82v.01a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>',
    x: '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>',
    folder: '<path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"/>',
    listChecks: '<path d="m3 17 2 2 4-4"/><path d="m3 7 2 2 4-4"/><path d="M13 6h8"/><path d="M13 12h8"/><path d="M13 18h8"/>',
    check: '<path d="M20 6 9 17l-5-5"/>',
    compass: '<circle cx="12" cy="12" r="10"/><polygon points="16.24 7.76 14.12 14.12 7.76 16.24 9.88 9.88 16.24 7.76"/>',
    chevronRight: '<path d="m9 18 6-6-6-6"/>',
    chevronLeft: '<path d="m15 18-6-6 6-6"/>',
    chevronDown: '<path d="m6 9 6 6 6-6"/>',
    download: '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" x2="12" y1="15" y2="3"/>',
    refresh: '<path d="M21 12a9 9 0 1 1-2.64-6.36L21 8"/><path d="M21 3v5h-5"/>',
    play: '<polygon points="6 4 20 12 6 20 6 4"/>',
    rotateCcw: '<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/>',
    volume2: '<polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><path d="M15.54 8.46a5 5 0 0 1 0 7.07"/><path d="M19.07 4.93a10 10 0 0 1 0 14.14"/>',
    pause: '<rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/>',
    eyeOff: '<path d="M10.733 5.076a10.744 10.744 0 0 1 11.205 6.575 1 1 0 0 1 0 .696 10.747 10.747 0 0 1-1.444 2.49"/><path d="M14.084 14.158a3 3 0 0 1-4.242-4.242"/><path d="M17.479 17.499a10.75 10.75 0 0 1-15.417-5.151 1 1 0 0 1 0-.696 10.75 10.75 0 0 1 4.446-5.143"/><path d="m2 2 20 20"/>',
    languages: '<path d="m5 8 6 6"/><path d="m4 14 6-6 2-3"/><path d="M2 5h12"/><path d="M7 2h1"/><path d="m22 22-5-10-5 10"/><path d="M14 18h6"/>',
    blocker: '<rect x="3" y="4" width="18" height="16" rx="2"/><rect x="6" y="13" width="12" height="4" rx="1"/>',
    cast: '<path d="M2 8V6a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-6"/><path d="M2 12a9 9 0 0 1 8 8"/><path d="M2 16a5 5 0 0 1 4 4"/><line x1="2" x2="2.01" y1="20" y2="20"/>',
    layoutStacked: '<rect x="3" y="3" width="18" height="18" rx="2"/><line x1="3" x2="21" y1="12" y2="12"/>',
    layoutSide: '<rect x="3" y="3" width="18" height="18" rx="2"/><line x1="12" x2="12" y1="3" y2="21"/>',
    captions: '<rect x="2" y="4" width="20" height="16" rx="2"/><path d="M7 15h4M15 15h2M7 11h2M13 11h4"/>',
    star: '<polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2"/>',
    fileText: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/><line x1="16" x2="8" y1="13" y2="13"/><line x1="16" x2="8" y1="17" y2="17"/>',
    sliders: '<line x1="4" x2="20" y1="6" y2="6"/><circle cx="9" cy="6" r="2"/><line x1="4" x2="20" y1="12" y2="12"/><circle cx="15" cy="12" r="2"/><line x1="4" x2="20" y1="18" y2="18"/><circle cx="11" cy="18" r="2"/>',
    smartphone: '<rect x="5" y="2" width="14" height="20" rx="2"/><line x1="12" x2="12.01" y1="18" y2="18"/>',
    terminal: '<polyline points="4 17 10 11 4 5"/><line x1="12" x2="20" y1="19" y2="19"/>',
    keyboard: '<rect x="2" y="4" width="20" height="16" rx="2"/><path d="M6 8h.01M10 8h.01M14 8h.01M18 8h.01M8 12h.01M12 12h.01M16 12h.01M7 16h10"/>',
    trash: '<polyline points="3 6 5 6 21 6"/><path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6m3 0V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/>',
  };

  function icon(name, size) {
    const s = size || 14;
    if (name === 'ear') {
      return `<svg class="svg-ico" width="${s}" height="${s}" viewBox="0 0 26 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4.5 12h11.5a5.8 5.8 0 1 0-1.7 4.1"/><path d="M19.2 6.8a9.2 9.2 0 0 1 0 10.4" stroke="var(--ear-brand)"/></svg>`;
    }
    const body = SVG_PATHS[name] || '';
    return `<svg class="svg-ico" width="${s}" height="${s}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${body}</svg>`;
  }

  function pin(n, note, style, right) {
    const cls = right ? 'pin-r' : 'pin';
    return `<span class="${cls}" style="${style}" data-note="${esc(note)}"><span class="pin-dot">${n}</span></span>`;
  }

  function frame(innerHtml) {
    return window.BOARD.frame('desktop', `<div class="ear-win">${innerHtml}</div>`, { chrome: false });
  }

  function trafficLights() {
    return `<span class="mac-dots" aria-hidden="true"><i class="r"></i><i class="y"></i><i class="g"></i></span>`;
  }

  function topBar(opts) {
    const o = opts || {};
    const urlText = o.url || '搜索本地视频，或粘贴 YouTube 链接…';
    const filled = Boolean(o.url);
    const activeCls = o.active ? ' active' : '';
    const leadIcon = o.isLink ? icon('link', 14) : icon('search', 14);
    const rightSlot = filled
      ? (o.parsing ? `<span class="ear-kbd">解析中…</span>` : `<span class="ear-kbd ear-kbd-ico">${icon('x', 10)}</span>`)
      : `<span class="ear-kbd">⌘L</span>`;
    return `
      <header class="ear-topbar">
        ${trafficLights()}
        <div class="ear-logo-btn">
          ${icon('ear', 18)}
          ${o.pinLogo || ''}
        </div>
        <div class="ear-omnibar${activeCls}">
          <span class="ob-icon">${leadIcon}</span>
          <span class="ob-text${filled ? ' filled' : ''}">${urlText}</span>
          ${rightSlot}
          ${o.pinSearch || ''}
        </div>
        <div class="ear-settings-btn${o.settingsOpen ? ' on' : ''}">
          ${icon('settings', 16)}
          ${o.hasUpdate ? '<i class="ear-update-dot"></i>' : ''}
          ${o.pinSettings || ''}
        </div>
      </header>
    `;
  }

  function posterCard(c) {
    const badgeCls = c.badgeTone ? ` ${c.badgeTone}` : '';
    const selCls = c.selected ? ' selected' : '';
    return `
      <div class="v-card${selCls}">
        <div class="v-poster">
          <span class="v-poster-ph"></span>
          ${c.selectionMode ? `<span class="v-check${c.selected ? ' on' : ''}">${c.selected ? icon('check', 11) : ''}</span>` : ''}
          ${c.badge ? `<span class="v-badge${badgeCls}">${c.badge}</span>` : ''}
          ${c.duration ? `<span class="v-dur">${c.duration}</span>` : ''}
          ${typeof c.progress === 'number' ? `<span class="v-dl-bar"><i style="width:${c.progress}%"></i></span>` : ''}
          ${c.pin || ''}
        </div>
        <div class="v-title">${c.title}</div>
        <div class="v-meta">${c.meta}</div>
      </div>
    `;
  }

  function noteList(items) {
    return `<ol class="note">${items.map((it) => `<li>${it}</li>`).join('')}</ol>`;
  }

  window.EAR_HELPERS = { icon, pin, frame, trafficLights, topBar, posterCard, noteList };
})();
