// PROTOTYPE (throwaway). Home: continue-learning hero, 正在同步 block (sync.js), 媒体库 with grid/list toggle.
// Empty states: empty.js
(() => {
  const F = window.EarFmt;
  const svg = (d) => `<svg viewBox="0 0 24 24">${d}</svg>`;
  const I = {
    qr: svg('<path d="M4 8V5a1 1 0 0 1 1-1h3M16 4h3a1 1 0 0 1 1 1v3M20 16v3a1 1 0 0 1-1 1h-3M8 20H5a1 1 0 0 1-1-1v-3"/><rect x="8" y="8" width="8" height="8" rx="1"/>'),
    gear: svg('<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>'),
    play: '<svg viewBox="0 0 24 24"><path d="M8 5v14l11-7z" fill="currentColor" stroke="none"/></svg>',
    grid: svg('<rect x="4" y="4" width="7" height="7" rx="1.5"/><rect x="13" y="4" width="7" height="7" rx="1.5"/><rect x="4" y="13" width="7" height="7" rx="1.5"/><rect x="13" y="13" width="7" height="7" rx="1.5"/>'),
    list: svg('<rect x="3" y="5" width="6" height="4" rx="1"/><rect x="3" y="15" width="6" height="4" rx="1"/><path d="M12 7h9M12 17h9"/>'),
    laptop: svg('<rect x="4" y="5" width="16" height="11" rx="1.5"/><path d="M2 19h20"/>'),
  };
  window.EarIcons = I;

  const tools = (paired = true) => `<div class="nav-tools">
      ${paired ? `<button class="icon-btn" aria-label="扫码配对">${I.qr}</button>` : ""}
      <button class="icon-btn" data-goto="settings" aria-label="设置">${I.gear}</button>
    </div>`;

  function pill(v) {
    if (v.status === "away") return `<span class="pill away">电脑离线</span>`;
    if (v.watched >= 1) return `<span class="pill muted">已学完</span>`;
    if (v.watched > 0) return `<span class="pill sync">学到 ${Math.round(v.watched * 100)}%</span>`;
    return `<span class="pill ready">新</span>`;
  }

  function thumb(v, cls) {
    return `<div class="thumb ${cls} ${v.status === "away" ? "off" : ""}" style="${F.art(v)}">
        <span class="t-glyph">${v.channel}</span><span class="dur">${v.dur}</span>
        ${v.watched > 0 && v.watched < 1 ? `<div class="t-prog"><span style="width:${v.watched * 100}%"></span></div>` : ""}
      </div>`;
  }

  function hero(v) {
    if (!v) return "";
    const left = Math.round((1 - v.watched) * 10);
    return `<div class="hero">
        <div class="hero-art" style="${F.art(v)}"><span class="t-glyph big">${v.channel}</span>
          <button class="hero-play" aria-label="继续播放">${I.play}</button></div>
        <div class="hero-body">
          <div class="hero-k">继续学习</div>
          <div class="hero-title">${v.title}</div>
          <div class="hero-meta">第 ${v.sentence} / ${v.sentences} 句 · 约剩 ${left} 分钟</div>
          <div class="bar"><span style="width:${v.watched * 100}%"></span></div>
        </div>
      </div>`;
  }

  function card(v) {
    return `<button class="card-b ${v.landed ? "landed" : ""}">${thumb(v, "t-b")}
        <div class="card-title">${v.title}</div>
        <div class="card-meta">${pill(v)}<span>${F.size(v.size)}</span></div></button>`;
  }

  function listRow(v) {
    return `<button class="row-a ${v.landed ? "landed" : ""}">${thumb(v, "t-a")}
        <div class="row-body"><div class="row-title">${v.title}</div>
        <div class="row-meta">${pill(v)}<span>${v.dur}</span><span class="grow"></span><span>${F.size(v.size)}</span></div></div></button>`;
  }

  function library(s) {
    const items = s.videos.filter((v) => v.status === "ready" || v.status === "away");
    const removed = s.videos.filter((v) => v.status === "removed");
    const bytes = items.filter((v) => v.status === "ready").reduce((n, v) => n + v.size, 0);
    const body = s.mode === "grid"
      ? `<div class="grid-b">${items.map(card).join("")}</div>`
      : `<div class="group list-a">${items.map(listRow).join("")}</div>`;
    return `<div class="sec-h lib-h">
        <span class="sec-t big">媒体库</span><span class="sec-m">${items.length}</span>
        <div class="view-seg" role="radiogroup" aria-label="视图">
          <button data-view="grid" class="${s.mode === "grid" ? "on" : ""}" aria-label="网格">${I.grid}</button>
          <button data-view="list" class="${s.mode === "list" ? "on" : ""}" aria-label="列表">${I.list}</button>
        </div></div>
      <div class="lib-sub">已下载 ${F.size(bytes)} · iPhone 可用 38.2 GB</div>
      <div class="lib-body ${s.anim ? "swap" : ""}">${body}</div>
      ${removed.length ? `<div class="group-f center">另有 ${removed.length} 个视频仅在电脑上 · <a>查看</a></div>` : ""}`;
  }

  function make(root, opts = {}) {
    const s = {
      mode: opts.mode || "grid",
      videos: window.EarData.videos.map((v) => ({ ...v })),
      anim: false,
    };
    const syncing = () => s.videos.filter((v) => v.status === "syncing" || v.status === "queued");

    root.innerHTML = `<div class="status"><span>9:41</span><i>●●● ▮</i></div>${tools()}
      <div class="large-title">Ear</div>
      <div class="scroll">
        ${hero(s.videos.find((v) => v.lastOpened))}
        <div class="sync-slot"></div>
        <div class="lib-slot"></div>
      </div>`;
    const syncSlot = root.querySelector(".sync-slot");
    const libSlot = root.querySelector(".lib-slot");
    const renderSync = () => window.EarSync.update(syncSlot, syncing());
    const renderLib = () => { libSlot.innerHTML = library(s); s.anim = false; };
    renderSync();
    renderLib();

    root.addEventListener("click", (e) => {
      const b = e.target.closest("[data-view]");
      if (!b || b.dataset.view === s.mode) return;
      s.mode = b.dataset.view;
      s.anim = true;
      renderLib();
    });

    if (opts.live) {
      const DT = 0.1, SPEEDUP = 3;
      setInterval(() => {
        if (!syncing().length) return;
        const done = window.EarSync.tick(s.videos, DT * SPEEDUP);
        renderSync();
        if (done.length) {
          renderLib();
          s.videos.forEach((v) => { v.landed = false; });
        }
      }, DT * 1000);
    }
  }

  window.EarHome = { make, tools };
})();
