// Ear Desktop Layout Board — manifest (ROWS × VARIANTS)
(function () {
  window.ROWS = [
    {
      id: 'library',
      no: '01',
      title: '首页 · Library',
      group: 'Core Pages',
      notes: [
        '主入口页面：48px 统一顶栏（Logo + Omnibar + 设置入口）+ 本机/Mirror 库网格 + 底部固定 Discover 条。',
        '所有 YouTube 链接解析与下载配置都通过顶栏下拉 ClipboardCard 完成，不跳离首页。',
      ],
      states: [
        { id: 'library-default', label: '常规库视图' },
        { id: 'library-clipboard', label: '粘贴链接预览 + 下载中' },
        { id: 'library-batch', label: '多选批量操作态' },
      ],
    },
    {
      id: 'discover',
      no: '02',
      title: '发现页 · Discover',
      notes: [
        '复用全局 TopBar 与 4 列 16:9 卡片网格，顶部增加「‹ Library」返回按钮（带进行中下载角标）与语言/难度筛选。',
        '未下载卡片点击后直接复用顶栏 ClipboardCard，已下载卡片点击直达播放页。',
      ],
      states: [
        { id: 'discover-browse', label: '分类浏览' },
        { id: 'discover-states', label: '关键词过滤 + 原地下载进度' },
      ],
    },
    {
      id: 'player',
      no: '03',
      title: '播放页 · Video Detail',
      notes: [
        '进入播放页后隐藏全局 TopBar，使用浮层 Liquid Glass 顶栏与底栏控制条，支持上下/左右两种分栏布局。',
        '核心差异化在于双区 SubtitleStudio（字幕流 + 当前句精听卡）、盲听逐词揭开、硬字幕遮挡条与 DLNA 投屏。',
      ],
      states: [
        { id: 'player-default', label: '常规上下布局 + 双区字幕工作台' },
        { id: 'player-study', label: '左右分栏 + 盲听与硬字幕遮挡' },
        { id: 'player-cast', label: 'DLNA 投屏覆盖层' },
      ],
    },
    {
      id: 'settings',
      no: '04',
      title: '设置 · Settings',
      notes: [
        '采用左右分栏模态框（680×500）：左侧 184px Sidebar 分组导航，右侧承载对应偏好表单、Mirror 配对与系统诊断。',
        '入口固定在 TopBar 右上角齿轮按钮（带更新蓝点）与全局快捷键 ⌘,。',
      ],
      states: [
        { id: 'settings-general', label: '通用与下载' },
        { id: 'settings-mirror', label: '局域网同步 (Mirror)' },
        { id: 'settings-system', label: '系统与诊断' },
      ],
    },
  ];

  const screens = {};
  for (const row of window.ROWS) {
    if (row.states) {
      for (const st of row.states) {
        screens[st.id] = () => window.SCREENS[st.id]('baseline');
      }
    } else {
      screens[row.id] = () => window.SCREENS[row.id]('baseline');
    }
  }

  window.VARIANTS = [
    {
      name: 'Baseline · 当前 Desktop (nsh)',
      concept: '1:1 映射现有 desktop/ (nsh) 的页面骨架、色彩层级与交互结构，作为后续原生 macOS 视觉重构与逐项微调的基准。',
      traits: [
        '48px 统一顶栏：红黄绿 + Ear Logo + Omnibar (⌘L) + 设置齿轮',
        '主题色与 desktop/theme.json 完全对齐（白/纯黑底 + #2F7CF6 品牌蓝）',
        '播放页独立沉浸式窗口 + Liquid Glass 浮层控件 + 双区字幕工作台',
        '支持画板 Light / Dark 实时切换（T）与标注针展开（N）',
      ],
      meta: 'macOS Desktop · 960×600',
      screens,
    },
  ];
})();
