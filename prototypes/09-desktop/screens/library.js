// Row 01: Home / Library (library-default, library-clipboard, library-batch)
(function () {
  const H = window.EAR_HELPERS;

  const SAMPLE_CARDS = [
    { title: 'How to Learn a Language Faster', meta: 'TED-Ed · 2 天前', duration: '12:48', badge: 'EN · 中' },
    { title: 'Inside the Design of Quiet Tools', meta: 'Verge · 5 天前', duration: '18:04', badge: 'EN · 中' },
    { title: 'Morning Shadowing Practice #14', meta: 'BBC Learning · 1 周前', duration: '09:32', badge: 'Audio' },
    { title: 'Why Great Audio Feels Effortless', meta: 'Marques · 2 周前', duration: '15:19', badge: 'EN' },
  ];

  const DISCOVER_STRIP_ITEMS = [
    { title: 'The Science of Deep Listening', meta: 'Kurzgesagt · B2', duration: '11:20', badge: '已下载', badgeTone: 'ready' },
    { title: 'Everyday English in Tokyo Cafes', meta: 'Slow English · A2', duration: '08:45', badge: 'EN' },
    { title: 'Building Calm Software Interfaces', meta: 'Design Matters · C1', duration: '21:10', badge: 'EN' },
    { title: '5-Minute Pronunciation Drill', meta: 'Rachel English · B1', duration: '05:30', badge: 'EN' },
  ];

  function libraryHeader(opts) {
    const o = opts || {};
    return `
      <div class="lib-head">
        <div class="lib-head-row">
          <span class="lib-title">Library</span>
          <span class="lib-count">12</span>
          <div class="seg-pills">
            <span class="seg-pill on">本机</span>
            <span class="seg-pill"><i class="online-dot"></i>iPhone 16 Pro</span>
          </div>
          <span class="chip-btn${o.selectionMode ? ' on' : ''}">
            ${H.icon('listChecks', 12)}
            <span class="ear-kbd${o.selectionMode ? ' brand' : ''}">X</span>
          </span>
          ${o.selectionMode ? `<span class="chip-btn">全选</span><span class="chip-btn on">完成</span>` : ''}
          ${o.pinHeader || ''}
        </div>
        <div class="lib-sub">
          ${H.icon('folder', 12)}
          <span>~/Movies/Ear</span>
          <span>·</span>
          <span>可用 128 GB / 512 GB</span>
        </div>
      </div>
    `;
  }

  function discoverStrip(withPin) {
    return `
      <section class="discover-strip">
        <div class="strip-head">
          <div class="strip-title">${H.icon('compass', 13)} Discover <span>· 精选听说素材</span></div>
          <div class="strip-more">浏览全部 ${H.icon('chevronRight', 12)}</div>
        </div>
        <div class="strip-row">
          ${DISCOVER_STRIP_ITEMS.map((c) => H.posterCard(c)).join('')}
        </div>
        <div class="strip-scrollbar"><i></i></div>
        ${withPin ? H.pin(4, '底部固定 Discover 横向预览条：展示前 12 条推荐并附带自定义横向滚动条，点击「浏览全部」进入 Discover 页；搜索或多选时自动收起。', 'top:6px;right:96px', true) : ''}
      </section>
    `;
  }

  // 01a: Default Library
  window.SCREENS['library-default'] = function () {
    const html = H.frame(`
      ${H.topBar({
        hasUpdate: true,
        pinLogo: H.pin(1, 'Ear Logo 按钮（34×34 圆角方块，Loop Resonance SVG 标识）：位于 macOS 红黄绿右侧，点击返回 Library 首页。', 'top:-6px;right:-8px'),
        pinSearch: H.pin(2, '全局 Omnibar（48px 顶栏内）：同时承担本地检索与 YouTube 链接粘贴解析，默认展示 ⌘L 快捷键徽标。', 'top:-6px;right:48px', true),
        pinSettings: H.pin(3, '设置入口（右上角齿轮）：点击打开左右分栏 SettingsModal，有新版本时右上角显示蓝色圆点。', 'top:-4px;left:-8px', true),
      })}
      <div class="ear-body">
        <div class="ear-scroll">
          ${libraryHeader({
            pinHeader: H.pin(5, 'Library 头部栏：标题 + 数量、Mirror 已配对设备切换器（含在线绿点）、多选开关（快捷键 X），下方紧凑展示下载目录与磁盘剩余空间。', 'top:-6px;left:286px'),
          })}
          <div class="card-grid">
            ${SAMPLE_CARDS.map((c) => H.posterCard(c)).join('')}
          </div>
        </div>
        ${discoverStrip(true)}
      </div>
    `);
    return html + H.noteList([
      '<strong>统一顶栏（48px）</strong>：macOS 交通灯 + Ear Logo + 全局搜索/链接框（⌘L）+ 右侧设置齿轮（含更新蓝点）。',
      '<strong>Library 区</strong>：头部包含本机 / Mirror 设备切换器、多选开关（X）与目录/空间一行摘要，下方为 16:9 卡片网格。',
      '<strong>底部 Discover 条</strong>：固定贴底的横向精选条与滚动条，提供无需离开首页的快速发现入口与「浏览全部」跳转。',
    ]);
  };

  // 01b: ClipboardCard + Active Downloads
  window.SCREENS['library-clipboard'] = function () {
    const html = H.frame(`
      ${H.topBar({
        url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        isLink: true,
        active: true,
      })}
      <div class="ear-body">
        <div class="ear-scroll">
          ${libraryHeader()}
          <div class="dl-row">
            <div class="dl-thumb"></div>
            <div class="dl-info">
              <div style="display:flex;justify-content:space-between;font-size:11.5px;font-weight:500;">
                <span>Designing Calm Audio Interfaces · 1080p</span>
                <span style="font-family:var(--mono);color:var(--ear-brand);">64% · 4.2 MB/s</span>
              </div>
              <div class="dl-track"><i style="width:64%"></i></div>
            </div>
            <div class="dl-actions">
              <span class="btn-sec">暂停</span>
              <span class="btn-sec">取消</span>
            </div>
            ${H.pin(2, 'ActiveDownloadsSection：位于卡片网格上方，实时显示下载进度条、速率，支持暂停/继续与取消。', 'bottom:-10px;right:12px', true)}
          </div>
          <div class="card-grid" style="opacity:0.45;">
            ${SAMPLE_CARDS.map((c) => H.posterCard(c)).join('')}
          </div>
        </div>
      </div>
      <div class="clip-backdrop">
        <div class="clip-card">
          <div class="clip-top">
            <div class="clip-thumb"><span class="v-dur">14:22</span></div>
            <div class="clip-meta">
              <div style="font-size:13px;font-weight:600;color:var(--ear-fg);">How Great Podcasts Structure Storytelling</div>
              <div style="font-size:11px;color:var(--ear-muted);">Studio Notes · YouTube · 720p ≈ 42 MB</div>
            </div>
            <span class="btn-pri">${H.icon('download', 13)} 下载</span>
          </div>
          <div class="clip-row">
            <span class="clip-label">清晰度</span>
            <span class="chip-btn">360p</span>
            <span class="chip-btn on">720p</span>
            <span class="chip-btn">1080p</span>
            <span class="chip-btn">Audio (M4A)</span>
          </div>
          <div class="clip-row">
            <span class="clip-label">主字幕</span>
            <span class="chip-btn on">English (人工)</span>
            <span class="chip-btn">English (自动)</span>
            <span class="chip-btn">日本語</span>
            <span class="chip-btn">更多 ${H.icon('chevronDown', 11)}</span>
          </div>
          <div class="clip-row">
            <span class="clip-label">副字幕</span>
            <span class="chip-btn on">简体中文 (自动翻译)</span>
            <span class="chip-btn">不下载</span>
          </div>
          ${H.pin(1, 'ClipboardCard 下拉预览卡：锚定在 Omnibar 正下方（宽 660px），不遮挡顶栏；提供清晰度、主/副双语字幕胶囊选择与一键下载。', 'top:-8px;right:84px', true)}
        </div>
      </div>
    `);
    return html + H.noteList([
      '<strong>Omnibar 链接解析</strong>：粘贴或剪贴板自动识别链接后，在输入框正下方弹出锚定预览卡，按 Esc 可直接关闭。',
      '<strong>主/副字幕配置</strong>：行内最多展示 3 个优先轨道胶囊，其余收纳进「更多」下拉，下方独立一行选择双语副字幕。',
      '<strong>下载队列衔接</strong>：点击下载后预览卡收起，任务立即出现在 Library 顶部的 ActiveDownloadsSection。',
    ]);
  };

  // 01c: Batch Selection Mode
  window.SCREENS['library-batch'] = function () {
    const batchCards = [
      { ...SAMPLE_CARDS[0], selectionMode: true, selected: true },
      { ...SAMPLE_CARDS[1], selectionMode: true, selected: true },
      { ...SAMPLE_CARDS[2], selectionMode: true, selected: false },
      { ...SAMPLE_CARDS[3], selectionMode: true, selected: false },
      { title: 'Podcast Ep. 42: Deep Focus Habits', meta: 'Cal Newport · 3 周前', duration: '24:15', badge: 'EN', selectionMode: true, selected: false },
      { title: 'Japanese Listening N2 Practice', meta: 'Nihongo · 1 个月前', duration: '10:08', badge: 'JA · 中', selectionMode: true, selected: true },
      { title: 'Minimalist Workspace Setup 2026', meta: 'Optimum · 1 个月前', duration: '13:50', badge: 'EN', selectionMode: true, selected: false },
      { title: 'Acoustic Engineering Basics', meta: 'Sound Lab · 2 个月前', duration: '16:40', badge: 'EN', selectionMode: true, selected: false },
    ];
    const html = H.frame(`
      ${H.topBar()}
      <div class="ear-body">
        <div class="ear-scroll">
          ${libraryHeader({ selectionMode: true })}
          <div class="card-grid">
            ${batchCards.map((c, idx) => H.posterCard(idx === 0 ? {
              ...c,
              pin: H.pin(1, '多选态卡片：左上角显示勾选框，选中卡片描边高亮为 brand 蓝；支持键盘 X 进出多选、Space 勾选当前聚焦项。', 'top:6px;right:6px', true),
            } : c)).join('')}
          </div>
        </div>
      </div>
      <div class="batch-bar">
        <span style="font-size:12px;font-weight:600;color:var(--ear-fg);">已选 3 项</span>
        <span class="disc-sep"></span>
        <span class="btn-sec">${H.icon('languages', 12)} 补抓双语字幕</span>
        <span class="btn-danger">${H.icon('trash', 12)} 删除 3 项</span>
        <span class="btn-sec">取消</span>
        ${H.pin(2, 'LibraryBatchBar：进入多选模式后底部 Discover 条隐藏，改由居中悬浮批量操作条承接补抓字幕与批量删除。', 'top:-10px;right:-8px', true)}
      </div>
    `);
    return html + H.noteList([
      '<strong>无模式切换成本</strong>：按 X 或点击标题旁多选按钮进入；底部 Discover 条自动隐藏，避免与批量操作条打架。',
      '<strong>键盘友好</strong>：方向键移动焦点、Space 切换选中、Esc 退出多选模式。',
    ]);
  };
})();
