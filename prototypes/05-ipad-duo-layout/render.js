// Wireframe renderer for iPad & iPhone Duo layout prototype (pure placeholder blocks).
(() => {
  const DEVICES = [
    {
      id: "ipad-land",
      group: "ipad",
      cls: "dev-ipad-land",
      name: 'iPad 11" 横屏',
      w: 1194,
      h: 834,
      sizeClass: "Regular × Regular",
      homeNote: "顶部 60% 横向 Hero + 40% 正在同步双列并排（无同步时 Hero 限宽 820pt）；媒体库 4 列网格 / 2 列列表。",
      playerNote: "左 58%（视频舞台 + 当前句精听卡 + 底部 Dock）｜ 右 42% 整高字幕流直通底边；9:16 视频时左 44% 放视频+Dock，右 56% 上精听卡+下字幕流。",
      heroMode: "h",
      heroThumbLabel: "16:9 封面",
      syncCount: 2,
      gridCount: 8,
      listCount: 6,
      playerSplit: true,
      ratioLabel169: "左 58% (692pt) ｜ 右 42% (502pt)",
      ratioLabel916: "左 44% (525pt) ｜ 右 56% (669pt)",
      transRows: 11,
    },
    {
      id: "ipad-port",
      group: "ipad",
      cls: "dev-ipad-port",
      name: 'iPad 11" 竖屏',
      w: 834,
      h: 1194,
      sizeClass: "Regular × Regular",
      homeNote: "全宽横向 Hero（高 184pt）压低高度，下方 2 列同步行 + 3 列媒体库网格，首屏直接露出 2 排媒体库。",
      playerNote: "16:9 视频走垂直流：上视频 → 中宽幅精听卡 → 下字幕流 → 底部通栏 Dock；9:16 竖屏视频与精听卡并排占顶部区。",
      heroMode: "h",
      heroThumbLabel: "16:9 封面",
      syncCount: 2,
      gridCount: 9,
      listCount: 6,
      playerSplit: false,
      ratioLabel169: "视频 834×469 · 精听卡 204pt · 字幕流自适应",
      ratioLabel916: "顶部左 42% 竖视频 + 右 58% 精听卡 · 下整宽字幕流",
      transRows: 8,
    },
    {
      id: "ipad-split",
      group: "ipad",
      cls: "dev-split",
      name: "Split View 窄分屏",
      w: 420,
      h: 834,
      sizeClass: "Compact × Regular",
      isSplit: true,
      homeNote: "宽度不足时自动回退至紧凑竖排 Hero + 单列同步 + 2 列媒体库网格，与标准 iPhone 保持一致。",
      playerNote: "窄分屏紧凑垂直流：限高视频舞台 → 可折叠精听卡 → 字幕流 → 通栏底部 Dock。",
      heroMode: "v",
      heroThumbLabel: "16:9 封面（竖排回退）",
      syncCount: 1,
      gridCount: 4,
      listCount: 4,
      playerSplit: false,
      ratioLabel169: "视频限高 236pt (28%) · 垂直流",
      ratioLabel916: "视频限高 276pt (33%) · 垂直流",
      transRows: 6,
    },
    {
      id: "duo-land",
      group: "duo",
      cls: "dev-duo-land",
      name: "iPhone Duo 内屏横屏（书本展开态）",
      w: 951,
      h: 669,
      sizeClass: "Regular × Compact",
      crease: "v",
      homeNote: "竖向中线折痕 x=475.5pt。有同步时顶部正好按 50% / 50% 沿中线分栏；媒体库 3 列网格 / 2 列列表（列表天然沿折痕左右对齐）。",
      playerNote: "严格按中线 50% / 50% 分栏：左半屏（475pt）放视频 + 精听卡 + Dock，完整避开折痕；右半屏（475pt）放整高字幕流。",
      heroMode: "h",
      heroThumbLabel: "16:9 封面",
      syncCount: 2,
      gridCount: 6,
      listCount: 4,
      playerSplit: true,
      ratioLabel169: "折痕对齐 50% (475pt) ｜ 50% (475pt)",
      ratioLabel916: "折痕对齐 50% 竖视频 ｜ 50% 精听卡+字幕流",
      transRows: 9,
    },
    {
      id: "duo-port",
      group: "duo",
      cls: "dev-duo-port",
      name: "iPhone Duo 内屏竖屏",
      w: 669,
      h: 951,
      sizeClass: "Regular × Regular",
      crease: "h",
      homeNote: "横向中线折痕 y=475.5pt。横向 Hero（168pt）+ 2 列同步 + 3 列媒体库网格，保持紧凑信息密度。",
      playerNote: "视频完整落在上半屏（y < 475pt，不跨水平折痕），下半屏放置精听卡 + 字幕流 + 底部通栏 Dock，天然适配半折桌面模式。",
      heroMode: "h",
      heroThumbLabel: "16:9 封面",
      syncCount: 2,
      gridCount: 6,
      listCount: 5,
      playerSplit: false,
      ratioLabel169: "上半屏视频 (447pt) — 折痕 — 下半屏精听+字幕+Dock",
      ratioLabel916: "上半屏竖视频+精听卡 — 折痕 — 下半屏字幕流+Dock",
      transRows: 5,
    },
    {
      id: "duo-outer",
      group: "duo",
      cls: "dev-duo-outer",
      name: "iPhone Duo 外屏（宽短屏）",
      w: 466,
      h: 678,
      sizeClass: "Compact × Regular",
      homeNote: "外屏宽 466pt 但高仅 678pt：采用低高度横向 Hero（118pt），避免传统竖排 16:9 Hero 占满大半屏幕，让媒体库首屏可见。",
      playerNote: "针对 678pt 矮屏压低视频区至 ≤30%（204pt）与紧凑精听卡（124pt），确保外屏也能顺畅看到 3~4 句字幕上下文。",
      heroMode: "h",
      heroThumbLabel: "16:9 紧凑封面",
      syncCount: 1,
      gridCount: 4,
      listCount: 4,
      playerSplit: false,
      ratioLabel169: "矮屏限高视频 204pt (30%) · 紧凑垂直流",
      ratioLabel916: "矮屏限高视频 224pt (33%) · 紧凑垂直流",
      transRows: 4,
    },
  ];

  const state = {
    sync: "on",
    lib: "grid",
    aspect: "16:9",
    crease: "show",
    scale: 0.54,
  };

  function creaseHTML(type, d) {
    if (!type) return "";
    const pos = type === "v" ? `竖向折痕 x=${(d.w / 2).toFixed(1)}pt` : `横向折痕 y=${(d.h / 2).toFixed(1)}pt`;
    return `<div class="crease-${type}"><span class="crease-tag">${pos}</span></div>`;
  }

  function statusBarHTML(d) {
    return `<div class="sys-status"><span>9:41</span><span>${d.w}×${d.h}pt · ${d.sizeClass}</span></div>`;
  }

  function buildHomeInner(d) {
    const heroInner =
      d.heroMode === "h"
        ? `
          <div class="hero-inner-h">
            <div class="hero-thumb">${d.heroThumbLabel}</div>
            <div class="hero-info">
              <div>
                <span class="blk-pill">继续学习 Hero（横向）</span>
                <div class="skel-bar tall w-70" style="margin-top:8px"></div>
                <div class="skel-bar w-50" style="margin-top:6px"></div>
              </div>
              <div class="hero-foot">
                <div class="hero-prog"></div>
                <div class="hero-play">▶</div>
              </div>
            </div>
          </div>`
        : `
          <div class="hero-inner-v">
            <div class="hero-thumb">${d.heroThumbLabel}</div>
            <div class="hero-info">
              <div>
                <span class="blk-pill">继续学习 Hero（竖排）</span>
                <div class="skel-bar tall w-70" style="margin-top:6px"></div>
              </div>
              <div class="hero-foot">
                <div class="hero-prog"></div>
                <div class="hero-play">▶</div>
              </div>
            </div>
          </div>`;

    const syncRows = Array.from({ length: d.syncCount }, (_, i) => `
      <div class="sync-row">
        <div class="sync-thumb"></div>
        <div class="sync-row-meta">
          <div class="skel-bar w-70"></div>
          <div class="skel-bar w-50"></div>
        </div>
        <span class="blk-sub">${i === 0 ? "62%" : "排队"}</span>
      </div>`).join("");

    const gridCards = Array.from({ length: d.gridCount }, (_, i) => `
      <div class="blk blk-lib lib-card">
        <div class="lib-poster">Card ${i + 1}</div>
        <div class="skel-bar w-70"></div>
        <div class="skel-bar w-35"></div>
      </div>`).join("");

    const listRows = Array.from({ length: d.listCount }, (_, i) => `
      <div class="blk blk-lib lib-list-row">
        <div class="lib-list-thumb"></div>
        <div class="lib-list-meta">
          <div class="skel-bar tall w-70"></div>
          <div class="skel-bar w-50"></div>
        </div>
        <span class="blk-sub">#${i + 1}</span>
      </div>`).join("");

    return `
      ${statusBarHTML(d)}
      <div class="blk blk-nav home-nav">
        <div>
          <div class="blk-title">导航栏 · 最近学习</div>
          <div class="blk-sub">NavigationStack（无侧边栏）</div>
        </div>
        <div class="nav-actions">
          <span class="nav-chip">扫</span>
          <span class="nav-chip">选</span>
          <span class="nav-chip">设</span>
        </div>
      </div>

      <div class="home-body">
        <div class="home-top">
          <div class="blk blk-hero hero-slot">${heroInner}</div>
          <div class="blk blk-sync sync-slot">
            <div class="sync-head">
              <span class="blk-title">正在同步队列</span>
              <span class="blk-sub">速度 / 剩余时间</span>
            </div>
            <div class="sync-rows">${syncRows}</div>
          </div>
        </div>

        <div class="lib-section">
          <div class="lib-head">
            <div class="lib-head-left">
              <span class="blk-title">媒体库区块</span>
              <span class="blk-sub">存储占用 · 数量</span>
            </div>
            <div class="lib-toggle">
              <span class="tog-grid">网格</span>
              <span class="tog-list">列表</span>
            </div>
          </div>
          <div class="lib-grid">${gridCards}</div>
          <div class="lib-list">${listRows}</div>
        </div>
      </div>
      ${creaseHTML(d.crease, d)}
      <div class="sys-home-bar"></div>
    `;
  }

  function buildInspectorBlock(extraCls) {
    const widths = [44, 62, 38, 76, 52, 68, 42, 58, 48, 72];
    const tokens = widths.map((w) => `<span class="tok" style="width:${w}px"></span>`).join("");
    return `
      <div class="blk blk-insp insp-slot ${extraCls || ""}">
        <div>
          <div style="display:flex;justify-content:space-between;align-items:center">
            <span class="blk-title">当前句精听卡</span>
            <span class="blk-sub">#12 / 84 · 书签 / 显隐</span>
          </div>
          <div class="insp-tokens">${tokens}</div>
        </div>
        <div class="insp-note">内联笔记占位区（点击单句记笔记 / 词卡）</div>
      </div>`;
  }

  function buildTranscriptBlock(rowCount) {
    const rows = Array.from({ length: rowCount }, (_, i) => {
      const active = i === 2 ? " active" : "";
      return `
        <div class="t-row${active}">
          <span class="t-idx">#${10 + i}</span>
          <div class="t-lines">
            <div class="skel-bar w-70"></div>
            <div class="skel-bar w-50"></div>
          </div>
        </div>`;
    }).join("");
    return `
      <div class="blk blk-trans trans-slot">
        <div style="display:flex;justify-content:space-between;align-items:center">
          <span class="blk-title">完整字幕流</span>
          <span class="blk-sub">可滚动上下文</span>
        </div>
        <div class="trans-rows">${rows}</div>
      </div>`;
  }

  function buildDockBlock(label) {
    return `
      <div class="blk blk-dock dock-slot">
        <div class="dock-inner">
          <span class="dock-btn">盲听</span>
          <span class="dock-btn">上一句</span>
          <span class="dock-btn play">▶</span>
          <span class="dock-btn">复读</span>
          <span class="dock-btn">下一句</span>
          <span class="dock-btn">单句停</span>
          <span class="dock-btn">1.0x</span>
        </div>
      </div>`;
  }

  function buildStageBlock(d) {
    return `
      <div class="blk blk-video stage-box">
        <div class="stage-top-overlay">
          <span class="stage-pill">← 返回</span>
          <span class="stage-pill">标题占位</span>
          <span class="stage-pill">遮挡 / 分句 / 更多</span>
        </div>
        <div class="stage-center">
          <div class="blk-title">视频舞台 Video Stage</div>
          <div class="blk-sub stage-ratio-label" data-r169="${d.ratioLabel169}" data-r916="${d.ratioLabel916}"></div>
        </div>
        <div class="stage-bot-overlay">
          <span class="blk-sub">01:24</span>
          <div class="stage-scrub"></div>
          <span class="blk-sub">06:10 · 全屏</span>
        </div>
      </div>`;
  }

  function buildPlayerInner(d) {
    if (d.playerSplit) {
      return `
        ${statusBarHTML(d)}
        <div class="player-root">
          <div class="player-left">
            ${buildStageBlock(d)}
            ${buildInspectorBlock("insp-in-left")}
            ${buildDockBlock()}
          </div>
          <div class="player-right">
            ${buildInspectorBlock("insp-in-right")}
            ${buildTranscriptBlock(d.transRows)}
          </div>
        </div>
        ${creaseHTML(d.crease, d)}
        <div class="sys-home-bar"></div>
      `;
    }

    return `
      ${statusBarHTML(d)}
      <div class="player-root">
        <div class="port-top-band">
          ${buildStageBlock(d)}
          ${buildInspectorBlock()}
        </div>
        ${buildTranscriptBlock(d.transRows)}
        ${buildDockBlock()}
      </div>
      ${creaseHTML(d.crease, d)}
      <div class="sys-home-bar"></div>
    `;
  }

  function makeCard(d, mode) {
    const card = document.createElement("article");
    card.className = "dev-card";
    const splitCls = d.isSplit ? " is-split" : "";
    const note = mode === "home" ? d.homeNote : d.playerNote;
    const inner = mode === "home" ? buildHomeInner(d) : buildPlayerInner(d);

    card.innerHTML = `
      <div class="dev-meta">
        <h4>${d.name}</h4>
        <span class="dim">${d.w} × ${d.h} pt</span>
      </div>
      <div class="device-stage" data-w="${d.w}" data-h="${d.h}">
        <div class="device-frame ${d.cls}${splitCls}" style="width:${d.w}px;height:${d.h}px">
          ${inner}
        </div>
      </div>
      <div class="dev-note">${note}</div>
    `;
    return card;
  }

  function renderAll() {
    const mounts = {
      "home-ipad": document.getElementById("home-ipad"),
      "home-duo": document.getElementById("home-duo"),
      "player-ipad": document.getElementById("player-ipad"),
      "player-duo": document.getElementById("player-duo"),
    };
    DEVICES.forEach((d) => {
      mounts[`home-${d.group}`].appendChild(makeCard(d, "home"));
      mounts[`player-${d.group}`].appendChild(makeCard(d, "player"));
    });
  }

  function applyState() {
    const root = document.documentElement;
    root.dataset.sync = state.sync;
    root.dataset.lib = state.lib;
    root.dataset.aspect = state.aspect;
    root.dataset.crease = state.crease;

    document.querySelectorAll(".device-stage").forEach((stage) => {
      const w = Number(stage.dataset.w);
      const h = Number(stage.dataset.h);
      const scaledW = Math.round(w * state.scale);
      const scaledH = Math.round(h * state.scale);
      stage.style.width = `${scaledW}px`;
      stage.style.height = `${scaledH}px`;
      stage.firstElementChild.style.transform = `scale(${state.scale})`;
      const card = stage.closest(".dev-card");
      if (card) card.style.width = `${Math.max(scaledW, 210)}px`;
    });

    document.querySelectorAll(".tog-grid").forEach((el) => el.classList.toggle("active", state.lib === "grid"));
    document.querySelectorAll(".tog-list").forEach((el) => el.classList.toggle("active", state.lib === "list"));

    document.querySelectorAll(".stage-ratio-label").forEach((el) => {
      el.textContent = state.aspect === "16:9" ? el.dataset.r169 : el.dataset.r916;
    });
  }

  document.querySelectorAll(".seg[data-control]").forEach((seg) => {
    seg.addEventListener("click", (e) => {
      const btn = e.target.closest("button");
      if (!btn) return;
      const key = seg.dataset.control;
      state[key] = key === "scale" ? Number(btn.dataset.val) : btn.dataset.val;
      seg.querySelectorAll("button").forEach((b) => b.classList.toggle("on", b === btn));
      applyState();
    });
  });

  renderAll();
  applyState();
})();
