// Ear Browser Extension — Final Single-Column Prototype (Player Control Bar Split Pill)
(function () {
  const recItems = `
    <div class="yt-rec"><div class="yt-rec-thumb"></div><div class="yt-rec-meta"><div class="bar w110"></div><div class="bar w56"></div></div></div>
    <div class="yt-rec"><div class="yt-rec-thumb"></div><div class="yt-rec-meta"><div class="bar w110"></div><div class="bar w56"></div></div></div>
    <div class="yt-rec"><div class="yt-rec-thumb"></div><div class="yt-rec-meta"><div class="bar w110"></div><div class="bar w56"></div></div></div>
    <div class="yt-rec"><div class="yt-rec-thumb"></div><div class="yt-rec-meta"><div class="bar w110"></div><div class="bar w56"></div></div></div>
  `;

  const splitCtrl = ({ cls = '', label = '⬇ Ear', arrow = '▴', progress = false }) => {
    if (progress) {
      return `
        <div class="ear-ctrl-split progress ${cls}">
          <div class="fill"></div>
          <span class="ear-ctrl-main">64% · 5.2M/s</span>
          <span class="ear-ctrl-arrow">▴</span>
        </div>`;
    }
    return `
      <div class="ear-ctrl-split ${cls}">
        <span class="ear-ctrl-main">${label}</span>
        <span class="ear-ctrl-arrow">${arrow}</span>
      </div>`;
  };

  const browserFrame = ({
    toolbarState = 'active',
    toolbarBadge = '',
    ctrlSplit = splitCtrl({}),
    playerPopover = '',
    pageOverlay = '',
  }) => `
    <div class="browser">
      <div class="chrome-top">
        <div class="dots"><i></i><i></i><i></i></div>
        <div class="url-bar">
          <span class="yt-dot"></span>
          <span>youtube.com/<b>watch?v=9bZkp7q19f0</b></span>
        </div>
        <div class="ext-tray">
          <div class="ext-icon muted">···</div>
          <div class="ext-icon ${toolbarState}">E${toolbarBadge}</div>
        </div>
      </div>
      <div class="yt-page">
        <div class="yt-main">
          <div class="yt-player">
            <div class="yt-play-mark">▶</div>
            ${playerPopover}
            <div class="ytp-bottom">
              <div class="ytp-progress"><i></i></div>
              <div class="ytp-controls">
                <div class="ytp-left">
                  <span class="ytp-btn">▶</span>
                  <span class="ytp-btn">⏭</span>
                  <span class="ytp-btn">🔊</span>
                  <span class="ytp-time">04:52 / 14:28</span>
                </div>
                <div class="ytp-right">
                  <span class="ytp-btn"><span class="ytp-cc">CC</span></span>
                  <span class="ytp-btn">⚙</span>
                  <span class="ytp-btn">▭</span>
                  <span class="ytp-btn">⛶</span>
                  ${ctrlSplit}
                </div>
              </div>
            </div>
          </div>
          <div class="yt-title">How to Build Comprehensible Input Habits with Real Podcasts</div>
          <div class="yt-meta-row">
            <div class="yt-channel">
              <div class="yt-avatar"></div>
              <div class="yt-ch-lines">
                <div class="bar w80"></div>
                <div class="bar w56"></div>
              </div>
            </div>
            <div class="yt-actions">
              <span class="yt-pill">👍 12K</span>
              <span class="yt-pill">↗ Share</span>
              <span class="yt-pill">⋯</span>
            </div>
          </div>
          <div class="yt-desc">
            <div class="bar w140"></div>
            <div class="bar w110"></div>
          </div>
        </div>
        <div class="yt-side">${recItems}</div>
        ${pageOverlay}
      </div>
    </div>
  `;

  const popoverOptions = () => `
    <div class="ear-pop pop-up-ctrl">
      <div class="pop-head">
        <div class="pop-head-l">
          <span>YouTube 当前页</span>
          <span class="badge-mono">9bZkp7q19f0</span>
        </div>
        <span class="badge-cli">● CLI 已连接</span>
      </div>
      <div class="pop-video">
        <div class="pop-thumb"><i>14:28</i></div>
        <div class="pop-vmeta">
          <div class="pop-vtitle">How to Build Comprehensible Input Habits with Real Podcasts</div>
          <div class="pop-vsub">English Podcast Lab · 720p MP4 · 人工 2 / CC 1</div>
        </div>
      </div>
      <div class="pop-sec">
        <div class="pop-label"><span>清晰度 / 格式</span><span>ear parse</span></div>
        <div class="pill-row">
          <span class="opt-pill">360p</span>
          <span class="opt-pill sel">720p · 48 MB</span>
          <span class="opt-pill">1080p</span>
          <span class="opt-pill">Audio M4A</span>
        </div>
      </div>
      <div class="pop-sec">
        <div class="pop-label"><span>字幕轨道</span><span>优先人工字幕</span></div>
        <div class="pill-row">
          <span class="opt-pill sel">English<span class="tag">人工</span></span>
          <span class="opt-pill">English<span class="tag">CC</span></span>
          <span class="opt-pill">中文<span class="tag">人工</span></span>
          <span class="opt-pill">···</span>
        </div>
      </div>
      <div class="pop-foot">
        <span class="chk-default"><span class="chk-box">✓</span>记住为默认快下模式</span>
        <span class="btn-pri">⬇ 下载到 Ear</span>
      </div>
    </div>
  `;

  const popoverProgress = () => `
    <div class="ear-pop pop-toolbar">
      <div class="pop-head">
        <div class="pop-head-l">
          <span>正在调用 ear download</span>
          <span class="badge-mono">720p · EN 人工</span>
        </div>
        <span class="badge-cli">64%</span>
      </div>
      <div class="prog-track"><i></i></div>
      <div class="prog-meta">
        <span>30.7 / 48.0 MB · 5.2 MB/s</span>
        <span>ETA 00:04</span>
      </div>
      <div class="done-banner">
        <span>✓ 完成后自动写入 Ear 本地库</span>
        <span style="opacity:.75;font-family:var(--mono);font-size:10px">library/9bZkp7q19f0</span>
      </div>
    </div>
  `;

  const popoverSetup = () => `
    <div class="ear-pop pop-up-ctrl">
      <div class="pop-head">
        <div class="pop-head-l"><span>Ear Native Host 未注册</span></div>
        <span class="badge-cli warn">● 未连接 CLI</span>
      </div>
      <div style="font-size:11px;color:var(--yt-dim);line-height:1.45">
        插件通过 Native Messaging 调用本地 <span class="badge-mono">ear</span> CLI。在终端运行一次即可绑定当前浏览器：
      </div>
      <div class="cmd-box">
        <span class="code">ear extension install</span>
        <span style="color:var(--pri);font-size:10px;font-weight:600">复制</span>
      </div>
      <div class="pop-foot">
        <span class="btn-sec">去官网下载 Ear</span>
        <span class="btn-pri">↻ 重新检测</span>
      </div>
    </div>
  `;

  // Numbered note list shown under a frame (selectable); pins inside the frame carry the same text in data-note.
  const withNotes = (frame, notes) => `
    <div class="frame-col">
      ${frame}
      <ol class="note">${notes.map((t, i) => `<li><b>${i + 1}</b>${t}</li>`).join('')}</ol>
    </div>`

  window.ROWS = [
    {
      id: 'idle',
      no: '01',
      title: 'YouTube 高亮就绪',
      notes: [
        '识别 YouTube 视频页，浏览器工具栏图标自动亮品牌蓝 + 绿点',
        '悬停视频出现底部控制栏时，全屏按钮（⛶）最右侧展示 26px 品牌蓝 Split Pill',
      ],
    },
    {
      id: 'popover',
      no: '02',
      title: '向上展开弹窗 · 选画质与字幕',
      notes: [
        '点击右侧 ▴ 箭头从按钮正上方「向上展开」弹窗（右对齐播放器边缘）',
        '展开时锁定底部控制栏不自动隐藏；标准 / 剧场 / 全屏模式均不裁切',
      ],
    },
    {
      id: 'downloading',
      no: '03',
      title: '快下进度 & 自动入库',
      notes: [
        '点击左侧「⬇ Ear」立即按默认模式触发 ear download，胶囊内联显示进度',
        '移开鼠标控制栏按 YouTube 习惯自动隐藏，进度同步在工具栏角标与弹窗',
      ],
    },
    {
      id: 'setup',
      no: '04',
      title: '未连接 CLI 引导',
      notes: [
        '未注册 Native Messaging Host 时，按钮变琥珀色提示',
        '点击向上展开一键配置命令 ear extension install 与重新检测',
      ],
    },
  ];

  window.VARIANTS = [
    {
      name: '最终方案 · 播放器控制栏最右侧 Split Pill',
      concept: '注入 YouTube 底部控制栏（.ytp-right-controls）全屏按钮最右侧，26px 品牌蓝高亮胶囊，弹窗向上展开。',
      traits: [
        '紧贴全屏按钮（⛶）最右侧：与 YouTube 控制栏同显同隐，常态零遮挡画面',
        '左侧一键默认模式快下，右侧 ▴ 向上展开 ClipboardCard 风格画质/字幕弹窗',
        '弹窗展开时锁定控制栏常驻；下载中鼠标移开自然隐藏，进度同步工具栏角标',
        '标准 / 剧场 / 全屏三种视图 100% 统一位置与体验',
      ],
      screens: {
        idle: () => withNotes(browserFrame({
          ctrlSplit: splitCtrl({}),
          pageOverlay: `
            <div class="anno r" style="top:2px;right:12px" data-note="工具栏图标高亮（YouTube 命中）"><b>1</b></div>
            <div class="anno r" style="top:288px;right:240px" data-side="top" data-note="全屏 ⛶ 最右侧 · 左侧默认快下 / 右侧 ▴ 展开弹窗"><b>2</b></div>
          `,
        }), ['工具栏图标高亮（YouTube 命中）', '全屏 ⛶ 最右侧 · 左侧默认快下 / 右侧 ▴ 展开弹窗']),
        popover: () => withNotes(browserFrame({
          ctrlSplit: splitCtrl({ cls: 'open', arrow: '▾' }),
          playerPopover: popoverOptions(),
          pageOverlay: `
            <div class="anno" style="top:43px;left:258px" data-note="弹窗从按钮正上方「向上展开」并锁定控制栏不隐藏"><b>1</b></div>
          `,
        }), ['弹窗从按钮正上方「向上展开」并锁定控制栏不隐藏']),
        downloading: () => withNotes(browserFrame({
          toolbarBadge: '<span class="ext-badge">64%</span>',
          ctrlSplit: splitCtrl({ progress: true }),
          pageOverlay: `
            ${popoverProgress()}
            <div class="anno r" style="top:288px;right:240px" data-side="top" data-note="悬停时胶囊内联进度 · 移开鼠标控制栏自然隐藏"><b>1</b></div>
            <div class="anno r" style="top:2px;right:12px" data-note="工具栏角标同步进度，点击查看入库详情"><b>2</b></div>
          `,
        }), ['悬停时胶囊内联进度 · 移开鼠标控制栏自然隐藏', '工具栏角标同步进度，点击查看入库详情']),
        setup: () => browserFrame({
          toolbarState: 'active warn',
          ctrlSplit: splitCtrl({ cls: 'warn open', label: '⚠ 连接 Ear', arrow: '▾' }),
          playerPopover: popoverSetup(),
        }),
      },
    },
  ];
})();
