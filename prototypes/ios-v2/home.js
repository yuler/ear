// PROTOTYPE (throwaway). Home screen variants A/B/C + unpaired empty state.
(() => {
  const { videos, macs } = window.EarData;
  const F = window.EarFmt;

  const svg = (d) => `<svg viewBox="0 0 24 24">${d}</svg>`;
  const I = {
    qr: svg('<path d="M4 8V5a1 1 0 0 1 1-1h3M16 4h3a1 1 0 0 1 1 1v3M20 16v3a1 1 0 0 1-1 1h-3M8 20H5a1 1 0 0 1-1-1v-3"/><rect x="8" y="8" width="8" height="8" rx="1"/>'),
    gear: svg('<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>'),
    laptop: svg('<rect x="4" y="5" width="16" height="11" rx="1.5"/><path d="M2 19h20"/>'),
    play: '<svg viewBox="0 0 24 24"><path d="M8 5v14l11-7z" fill="currentColor" stroke="none"/></svg>',
    head: svg('<path d="M4 15v-3a8 8 0 0 1 16 0v3"/><rect x="3" y="14" width="4" height="6" rx="1.5"/><rect x="17" y="14" width="4" height="6" rx="1.5"/>'),
  };
  window.EarIcons = I;

  const active = videos.filter((v) => v.status !== "removed");
  const removed = videos.filter((v) => v.status === "removed");
  const ready = videos.filter((v) => v.status === "ready");
  const pending = videos.filter((v) => v.status === "syncing" || v.status === "queued");
  const away = videos.filter((v) => v.status === "away");
  const syncDone = macs[0].done;
  const syncTotal = macs[0].total;

  const tools = `<div class="nav-tools">
      <button class="icon-btn" aria-label="扫码配对">${I.qr}</button>
      <button class="icon-btn" data-goto="settings" aria-label="设置">${I.gear}</button>
    </div>`;

  function pill(v) {
    if (v.status === "ready") return v.watched >= 1 ? `<span class="pill muted">已学完</span>` : `<span class="pill ready">已就绪</span>`;
    if (v.status === "syncing") return `<span class="pill sync">同步中 ${Math.round(v.progress * 100)}%</span>`;
    if (v.status === "queued") return `<span class="pill muted">排队中</span>`;
    if (v.status === "away") return `<span class="pill away">电脑离线</span>`;
    return `<span class="pill muted">仅在电脑上</span>`;
  }

  function ring(p) {
    const c = 2 * Math.PI * 13;
    return `<svg class="ring" viewBox="0 0 32 32"><circle cx="16" cy="16" r="13"/><circle class="fg" cx="16" cy="16" r="13" stroke-dasharray="${c}" stroke-dashoffset="${c * (1 - p)}"/></svg>`;
  }

  function thumb(v, cls) {
    const busy = v.status === "syncing" || v.status === "queued";
    const off = v.status === "away" || v.status === "removed";
    return `<div class="thumb ${cls} ${off ? "off" : ""}" style="${F.art(v)}">
        <span class="t-glyph">${v.channel}</span>
        ${busy ? `<div class="t-veil">${ring(v.progress || 0)}</div>` : `<span class="dur">${v.dur}</span>`}
        ${v.status === "ready" && v.watched > 0 && v.watched < 1 ? `<div class="t-prog"><span style="width:${v.watched * 100}%"></span></div>` : ""}
      </div>`;
  }

  // Thin one-line sync status shared by A and C.
  const syncLine = `<div class="sync-line">
      <span class="spin"></span>
      <span>正在同步 ${syncDone}/${syncTotal} · ${F.macName("mbp")}</span>
      <span class="sync-pct">63%</span>
    </div>`;

  // ---------- A: refined list ----------
  function homeA() {
    const rows = active.map((v) => `<button class="row-a">
        ${thumb(v, "t-a")}
        <div class="row-body">
          <div class="row-title">${v.title}</div>
          <div class="row-meta">${pill(v)}<span>${F.macName(v.mac)}</span><span class="grow"></span><span>${F.size(v.size)}</span></div>
        </div>
      </button>`).join("");
    return `${tools}<div class="large-title">Ear</div>
      <div class="scroll">
        ${syncLine}
        <div class="group list-a">${rows}</div>
        <div class="group-h"><span>仅在电脑上 · ${removed.length}</span></div>
        <div class="group">${removed.map((v) => `<div class="cell"><span class="lbl small">${v.title}<br><em>${F.size(v.size)}</em></span><button class="btn-tinted sm">重新镜像</button></div>`).join("")}</div>
      </div>`;
  }

  // ---------- B: poster grid ----------
  function homeB() {
    const chips = ["全部 " + active.length, "已就绪 " + ready.length, "同步中 " + pending.length, "离线 " + away.length];
    const cards = active.map((v) => `<button class="card-b">
        ${thumb(v, "t-b")}
        <div class="card-title">${v.title}</div>
        <div class="card-meta">${pill(v)}<span>${F.size(v.size)}</span></div>
      </button>`).join("");
    return `${tools}
      <div class="title-b"><div class="large-title">Ear</div>
        <div class="sync-chip"><span class="spin"></span>${syncDone}/${syncTotal}</div></div>
      <div class="chips">${chips.map((c, i) => `<button class="chip ${i ? "" : "on"}">${c}</button>`).join("")}</div>
      <div class="scroll"><div class="grid-b">${cards}</div>
        <div class="group-f center">另有 ${removed.length} 个视频仅在电脑上 · <a>查看</a></div>
      </div>`;
  }

  // ---------- C: continue learning ----------
  function homeC() {
    const hero = videos.find((v) => v.lastOpened);
    const left = Math.round((1 - hero.watched) * 10);
    const compact = (v) => `<button class="cell row-c">${thumb(v, "t-c")}
        <span class="lbl"><span class="row-title one">${v.title}</span>
        <span class="row-meta">${pill(v)}<span>${v.dur}</span><span class="grow"></span><span>${F.size(v.size)}</span></span></span></button>`;
    const sec = (title, list) => list.length ? `<div class="group-h"><span>${title}</span><span>${list.length}</span></div><div class="group">${list.map(compact).join("")}</div>` : "";
    return `${tools}<div class="large-title">Ear</div>
      <div class="scroll">
        <div class="hero">
          <div class="hero-art" style="${F.art(hero)}"><span class="t-glyph big">${hero.channel}</span>
            <button class="hero-play">${I.play}</button></div>
          <div class="hero-body">
            <div class="hero-k">继续学习</div>
            <div class="hero-title">${hero.title}</div>
            <div class="hero-meta">第 ${hero.sentence} / ${hero.sentences} 句 · 约剩 ${left} 分钟</div>
            <div class="bar"><span style="width:${hero.watched * 100}%"></span></div>
          </div>
        </div>
        ${syncLine}
        ${sec("已就绪", ready.filter((v) => v !== hero))}
        ${sec("同步中", pending)}
        ${sec("电脑离线", away)}
        ${sec("仅在电脑上", removed)}
      </div>`;
  }

  // ---------- Empty: unpaired ----------
  function homeEmpty() {
    return `<div class="nav-tools"><button class="icon-btn" data-goto="settings">${I.gear}</button></div>
      <div class="large-title">Ear</div>
      <div class="empty">
        <div class="empty-ico">${I.head}</div>
        <h3>连接你的电脑</h3>
        <p>在 Mac 上打开 Ear，点「配对手机」，然后扫描屏幕上的二维码。视频会通过局域网同步到这台 iPhone，离线也能学。</p>
        <button class="btn-primary">${I.qr}<span>扫码配对</span></button>
        <button class="link-btn">手动输入配对码</button>
      </div>`;
  }

  window.EarHome = { A: homeA, B: homeB, C: homeC, empty: homeEmpty };
})();
