// Row 04: Settings Modal — Left Sidebar + Right Content (settings-general, settings-mirror, settings-system)
(function () {
  const H = window.EAR_HELPERS;

  function dimmedLibraryBackdrop() {
    return `
      ${H.topBar({ settingsOpen: true, hasUpdate: true })}
      <div class="ear-body" style="opacity:0.32;filter:blur(1px);">
        <div class="ear-scroll">
          <div class="lib-head">
            <div class="lib-head-row"><span class="lib-title">Library</span><span class="lib-count">12</span></div>
          </div>
          <div class="card-grid">
            <div class="v-card"><div class="v-poster"></div><div class="v-title">Video 01</div></div>
            <div class="v-card"><div class="v-poster"></div><div class="v-title">Video 02</div></div>
            <div class="v-card"><div class="v-poster"></div><div class="v-title">Video 03</div></div>
            <div class="v-card"><div class="v-poster"></div><div class="v-title">Video 04</div></div>
          </div>
        </div>
      </div>
    `;
  }

  const NAV_ITEMS = [
    { id: 'general', icon: 'sliders', label: '通用与下载' },
    { id: 'mirror', icon: 'smartphone', label: '局域网同步' },
    { id: 'system', icon: 'terminal', label: '系统与诊断', dot: true },
    { id: 'shortcuts', icon: 'keyboard', label: '快捷键', kbd: '?' },
  ];

  function settingsModal(opts) {
    const navHtml = NAV_ITEMS.map((item) => {
      const active = item.id === opts.activeTab ? ' on' : '';
      return `
        <div class="s-nav-item${active}">
          ${H.icon(item.icon, 14)}
          <span class="s-nav-text">${item.label}</span>
          ${item.dot ? '<i class="s-nav-dot"></i>' : ''}
          ${item.kbd ? `<span class="ear-kbd">${item.kbd}</span>` : ''}
        </div>
      `;
    }).join('');

    return H.frame(`
      ${dimmedLibraryBackdrop()}
      <div class="modal-scrim">
        <div class="settings-dialog split">
          <aside class="settings-sidebar">
            <div class="settings-side-head">
              ${H.icon('settings', 14)}
              <span>设置</span>
            </div>
            <nav class="s-nav">
              ${navHtml}
            </nav>
            <div class="settings-side-foot">Ear v0.8.2</div>
            ${opts.pinSidebar || ''}
          </aside>
          <section class="settings-main">
            <div class="settings-head">
              <strong style="font-size:13.5px;">${opts.title}</strong>
              <span class="btn-sec" style="width:28px;height:28px;padding:0;">${H.icon('x', 13)}</span>
            </div>
            <div class="settings-body">
              ${opts.body}
            </div>
          </section>
        </div>
      </div>
    `);
  }

  // 04a: Settings Modal — General & Download
  window.SCREENS['settings-general'] = function () {
    const html = settingsModal({
      activeTab: 'general',
      title: '通用与下载',
      pinSidebar: H.pin(1, '左侧 Sidebar 导航（184px）：将原有长列表拆分为「通用与下载 / 局域网同步 / 系统与诊断 / 快捷键」4 个分区，视觉更贴近原生 macOS 设置。', 'top:62px;right:-10px'),
      body: `
        <div class="s-row">
          <div class="s-lbl"><strong>下载目录</strong></div>
          <div class="s-ctrl">
            <span class="s-input">~/Movies/Ear</span>
            <span class="btn-sec">${H.icon('folder', 12)} 打开</span>
          </div>
        </div>
        <div class="s-row">
          <div class="s-lbl">
            <strong>Library 数据目录</strong>
            <span>~/Library/Application Support/Ear</span>
          </div>
          <div class="s-ctrl"><span class="btn-sec">${H.icon('folder', 12)} 打开</span></div>
        </div>
        <div class="s-row">
          <div class="s-lbl"><strong>外观</strong></div>
          <div class="s-ctrl">
            <div class="seg-pills">
              <span class="seg-pill on">跟随系统</span>
              <span class="seg-pill">浅色</span>
              <span class="seg-pill">深色</span>
            </div>
          </div>
        </div>
        <div class="s-row">
          <div class="s-lbl"><strong>界面语言</strong></div>
          <div class="s-ctrl">
            <div class="seg-pills">
              <span class="seg-pill on">简体中文</span>
              <span class="seg-pill">English</span>
            </div>
          </div>
        </div>
        <div class="s-row">
          <div class="s-lbl"><strong>默认清晰度</strong></div>
          <div class="s-ctrl">
            <div class="seg-pills">
              <span class="seg-pill">360p</span>
              <span class="seg-pill on">720p</span>
              <span class="seg-pill">1080p</span>
              <span class="seg-pill">仅音频</span>
            </div>
          </div>
        </div>
        <div class="s-row">
          <div class="s-lbl"><strong>默认副字幕语言</strong></div>
          <div class="s-ctrl">
            <span class="btn-sec" style="min-width:136px;justify-content:space-between;"><span>自动（简体中文）</span>${H.icon('chevronRight', 12)}</span>
          </div>
          ${H.pin(2, '右侧内容区保留简洁单列表单（左标题/说明 + 右控件），无需再在单一长弹窗里上下滚动寻找分组。', 'top:8px;right:150px', true)}
        </div>
        <div class="s-row">
          <div class="s-lbl">
            <strong>剪贴板自动识别</strong>
            <span>复制 YouTube 链接切回应用时自动解析</span>
          </div>
          <div class="s-ctrl"><span class="s-switch"><i></i></span></div>
        </div>
      `,
    });
    return html + H.noteList([
      '<strong>左右分栏弹窗（680×500）</strong>：左 184px Sidebar 分组导航，右内容区自带分组标题与关闭按钮；由 TopBar 右上角齿轮或 ⌘, 呼出，按 ? 直接打开并定位到「快捷键」Tab。',
      '<strong>通用与下载</strong>：聚焦目录、外观、语言、清晰度、副字幕与剪贴板开关，一屏完整展示。',
    ]);
  };

  // 04b: Settings Modal — Mirror LAN Sync
  window.SCREENS['settings-mirror'] = function () {
    const html = settingsModal({
      activeTab: 'mirror',
      title: '局域网同步 · Ear Mirror',
      body: `
        <div class="mirror-card">
          <div style="display:flex;flex-direction:column;gap:4px;min-width:0;">
            <div style="display:flex;align-items:center;gap:6px;">
              <strong style="font-size:12.5px;">Ear Mirror 服务</strong>
              <span class="chip-btn on" style="padding:1px 6px;font-size:10px;">运行中 · 配对码 4829</span>
            </div>
            <span style="font-size:11px;color:var(--ear-muted);">同一 Wi-Fi 下用 iPhone 端 Ear 扫码，自动镜像本地视频库</span>
          </div>
          <div class="mirror-qr"></div>
          ${H.pin(1, 'Mirror 独立分区：给配对二维码、4 位配对码与已配对设备列表更充裕的留白，扫码体验更直观。', 'top:-8px;right:84px', true)}
        </div>
        <div class="s-row">
          <div class="s-lbl">
            <strong>已配对设备</strong>
            <span>管理可访问本机视频库的 iOS 设备</span>
          </div>
          <div class="s-ctrl">
            <span class="chip-btn"><i class="online-dot"></i> iPhone 16 Pro · 在线</span>
          </div>
        </div>
        <div class="s-row">
          <div class="s-lbl">
            <strong>后台自动同步</strong>
            <span>新下载视频自动推送到在线的已配对设备</span>
          </div>
          <div class="s-ctrl"><span class="s-switch"><i></i></span></div>
        </div>
      `,
    });
    return html + H.noteList([
      '<strong>局域网同步独立成页</strong>：把 Mirror 二维码、设备在线状态与同步开关收敛到独立导航项，不再夹杂在通用表单中间。',
    ]);
  };

  // 04c: Settings Modal — System & Diagnostics
  window.SCREENS['settings-system'] = function () {
    const html = settingsModal({
      activeTab: 'system',
      title: '系统与诊断',
      body: `
        <div class="s-row">
          <div class="s-lbl">
            <strong>FFmpeg</strong>
            <span style="color:var(--ear-ready);">已就绪 · /opt/homebrew/bin/ffmpeg</span>
          </div>
          <div class="s-ctrl"><span class="btn-sec">${H.icon('refresh', 12)} 重新检测</span></div>
        </div>
        <div class="s-row">
          <div class="s-lbl">
            <strong>Ear CLI</strong>
            <span>已链接当前版本 v0.8.2</span>
          </div>
          <div class="s-ctrl"><span class="btn-sec">重新链接</span></div>
        </div>
        <div class="s-row">
          <div class="s-lbl">
            <strong>版本与更新</strong>
            <span style="color:var(--ear-fg);">v0.8.2 · 发现新版本 v0.9.0</span>
          </div>
          <div class="s-ctrl"><span class="btn-pri">查看更新</span></div>
          ${H.pin(1, '更新状态联动：有新版本时，TopBar 齿轮与左侧 Sidebar「系统与诊断」同步显示蓝色提示点。', 'top:8px;right:96px', true)}
        </div>
        <div class="s-row">
          <div class="s-lbl">
            <strong>诊断日志</strong>
            <span>导出本地运行日志用于排查下载或投屏问题</span>
          </div>
          <div class="s-ctrl"><span class="btn-sec">${H.icon('folder', 12)} 打开日志目录</span></div>
        </div>
      `,
    });
    return html + H.noteList([
      '<strong>低频维护项收口</strong>：FFmpeg、Ear CLI 与版本更新集中到「系统与诊断」，有新版本时在 Sidebar 对应项显示蓝点提示。',
    ]);
  };
})();
