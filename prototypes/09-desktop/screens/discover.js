// Row 02: Discover Page (discover-browse, discover-states)
(function () {
  const H = window.EAR_HELPERS;

  const DISCOVER_CARDS = [
    { title: 'The Science of Deep Listening', meta: 'Kurzgesagt · EN · B2', duration: '11:20', badge: '已下载', badgeTone: 'ready' },
    { title: 'Everyday English in Tokyo Cafes', meta: 'Slow English · EN · A2', duration: '08:45', badge: 'EN' },
    { title: 'Building Calm Software Interfaces', meta: 'Design Matters · EN · C1', duration: '21:10', badge: 'EN' },
    { title: '5-Minute Pronunciation Drill', meta: 'Rachel English · EN · B1', duration: '05:30', badge: 'EN' },
    { title: 'Why Great Stories Hook Your Brain', meta: 'Vox · EN · B2', duration: '13:05', badge: 'EN' },
    { title: 'Natural Conversation at the Airport', meta: 'RealLife · EN · A2', duration: '09:18', badge: '已下载', badgeTone: 'ready' },
    { title: 'Minimalist Sound Design Explained', meta: 'Polyphonic · EN · C1', duration: '16:42', badge: 'EN' },
    { title: 'Daily News Listening Breakdown', meta: 'BBC 6-Min · EN · B1', duration: '06:12', badge: 'EN' },
  ];

  function discoverToolbar(opts) {
    const o = opts || {};
    return `
      <div class="disc-bar">
        <div class="disc-left">
          <span class="chip-btn" style="color:var(--ear-fg);">
            ${H.icon('chevronLeft', 13)}
            <span>Library</span>
            ${o.activeDownloads ? `<span class="badge-count">${o.activeDownloads}</span>` : ''}
          </span>
          <span class="disc-sep"></span>
          <div class="seg-pills">
            <span class="seg-pill on">English</span>
            <span class="seg-pill">日本語</span>
            <span class="seg-pill">中文</span>
          </div>
          <div class="seg-pills">
            <span class="seg-pill on">全部难度</span>
            <span class="seg-pill">A2</span>
            <span class="seg-pill">B1</span>
            <span class="seg-pill">B2</span>
            <span class="seg-pill">C1</span>
          </div>
          ${o.pinBar || ''}
        </div>
        <span class="chip-btn" title="刷新">${H.icon('refresh', 12)}</span>
      </div>
    `;
  }

  // 02a: Discover Browse
  window.SCREENS['discover-browse'] = function () {
    const html = H.frame(`
      ${H.topBar()}
      <div class="ear-body">
        <div class="ear-scroll">
          ${discoverToolbar({
            activeDownloads: 1,
            pinBar: H.pin(1, 'Discover 顶部工具条：左侧「Library」返回按钮（有进行中下载时显示蓝色计数角标），分隔线后依次是语言与 CEFR 难度筛选胶囊，最右为刷新按钮。', 'top:-10px;left:420px'),
          })}
          <div class="card-grid">
            ${DISCOVER_CARDS.map((c, idx) => H.posterCard(idx === 0 ? {
              ...c,
              pin: H.pin(2, '已下载卡片标有绿色「已下载」徽标，点击直接打开播放页；未下载卡片点击后载入顶部 Omnibar 呼出配置预览卡。', 'top:6px;right:6px', true),
            } : c)).join('')}
          </div>
        </div>
      </div>
    `);
    return html + H.noteList([
      '<strong>复用全局 TopBar</strong>：与 Library 共用同一 48px 顶栏，输入框在 Discover 页直接对当前推荐列表做实时关键词过滤。',
      '<strong>返回与下载感知</strong>：「Library」返回按钮附带进行中下载计数角标，在 Discover 浏览时也能感知后台下载状态。',
      '<strong>4 列 16:9 网格</strong>：与 Library 共用 POSTER_GRID_STYLE，支持方向键导航与 Enter 打开/预览。',
    ]);
  };

  // 02b: Filtering & Download Progress
  window.SCREENS['discover-states'] = function () {
    const filteredCards = [
      { title: 'The Science of Deep Listening', meta: 'Kurzgesagt · EN · B2', duration: '11:20', badge: '已下载', badgeTone: 'ready' },
      { title: 'Building Calm Software Interfaces', meta: 'Design Matters · EN · C1', duration: '21:10', badge: '下载中 48%', badgeTone: 'brand', progress: 48 },
      { title: 'Minimalist Sound Design Explained', meta: 'Polyphonic · EN · C1', duration: '16:42', badge: 'EN' },
      { title: 'Daily News Listening Breakdown', meta: 'BBC 6-Min · EN · B1', duration: '06:12', badge: 'EN' },
    ];
    const html = H.frame(`
      ${H.topBar({ url: 'listening', active: true })}
      <div class="ear-body">
        <div class="ear-scroll">
          ${discoverToolbar({ activeDownloads: 1 })}
          <div class="card-grid">
            ${filteredCards.map((c, idx) => H.posterCard(idx === 1 ? {
              ...c,
              pin: H.pin(1, '下载中状态直接叠加在 Discover 卡片封面上（蓝色徽标 + 底部 3px 进度条），无需切回首页查看进度。', 'top:6px;right:6px', true),
            } : c)).join('')}
          </div>
          <div style="margin-top:auto;padding:10px 12px;border-radius:10px;border:1px dashed var(--ear-line);color:var(--ear-muted);font-size:11px;display:flex;justify-content:space-between;align-items:center;">
            <span>交互说明：点击未下载卡片 → 顶部 Omnibar 自动填入链接并弹出 ClipboardCard（复用 01b 逻辑）</span>
            <span class="ear-kbd">↑ ↓ ← → / Enter</span>
          </div>
        </div>
      </div>
    `);
    return html + H.noteList([
      '<strong>原地进度反馈</strong>：在 Discover 发起下载后，对应卡片实时呈现进度条与百分比，下载完成后自动变为绿色「已下载」。',
      '<strong>统一配置链路</strong>：Discover 不另造独立下载弹窗，统一复用顶部 ClipboardCard 完成清晰度与双语字幕选择。',
    ]);
  };
})();
