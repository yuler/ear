// Row 03: Video Detail / Player (player-default, player-study, player-cast)
(function () {
  const H = window.EAR_HELPERS;

  function videoHeader(opts) {
    const o = opts || {};
    return `
      <div class="v-head-overlay">
        ${H.trafficLights()}
        <span class="glass-circle">${H.icon('chevronLeft', 15)}</span>
        <span style="flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-size:12px;font-weight:500;color:rgba(255,255,255,0.92);">
          How to Learn a Language Faster — TED-Ed
        </span>
        <span class="glass-capsule">
          <span class="glass-cap-item">${H.icon(o.side ? 'layoutStacked' : 'layoutSide', 13)}</span>
          <span style="opacity:0.28;">|</span>
          <span class="glass-cap-item">${H.icon('captions', 13)}</span>
        </span>
        ${o.pinHeader || ''}
      </div>
    `;
  }

  function ctrlIconBtn(iconName, tip, active) {
    return `<span class="glass-ico-btn${active ? ' on' : ''}" data-tip="${tip}" title="${tip}">${H.icon(iconName, 12)}</span>`;
  }

  function videoControls(opts) {
    const o = opts || {};
    return `
      <div class="v-ctrl-overlay">
        <div class="seek-bar">
          <div class="seek-fill"></div>
          <div class="seek-ticks"><i></i><i></i><i></i><i></i><i></i><i></i><i></i><i></i></div>
        </div>
        <div class="ctrl-row">
          <div class="ctrl-group">
            ${ctrlIconBtn('play', '播放 / 暂停 (Space)')}
            ${ctrlIconBtn('rotateCcw', '重播本句 (R)')}
            <span style="font-family:var(--mono);font-size:10.5px;color:rgba(255,255,255,0.85);padding:0 2px;">04:51 / 12:48</span>
            <span class="glass-pill glass-rate" data-tip="切换倍速 ([ / ])" title="切换倍速 ([ / ])">1.0×</span>
            ${ctrlIconBtn('volume2', '静音 (M)')}
          </div>
          <div class="ctrl-group">
            ${ctrlIconBtn('pause', '单句自动暂停', o.sentencePause)}
            ${ctrlIconBtn('eyeOff', '盲听遮罩 (B)', o.maskAll)}
            ${ctrlIconBtn('languages', '双语字幕', true)}
            ${ctrlIconBtn('blocker', '硬字幕遮挡条', o.blocker)}
            ${ctrlIconBtn('cast', 'DLNA 投屏', o.casting)}
          </div>
        </div>
        ${o.pinCtrl || ''}
      </div>
    `;
  }

  function subtitleStream(opts) {
    const o = opts || {};
    const rows = [
      { ts: '04:42', en: 'Most learners focus too early on memorizing isolated rules.', zh: '大多数学习者过早专注于死记孤立的语法规则。' },
      { ts: '04:48', en: 'Instead, train your ear to recognize natural rhythm and phrasing.', zh: '相反，训练耳朵去识别自然的节奏和短语停顿。', active: true },
      { ts: '04:55', en: 'Short daily loops build stronger recall than long passive sessions.', zh: '每天短时间循环精听，比长时间泛听记忆更牢固。' },
    ];
    return `
      <div class="stream-pane">
        ${rows.map((r) => `
          <div class="sent-row${r.active ? ' active' : ''}">
            <div class="sent-top">
              <span class="sent-ts">${r.ts}</span>
              ${o.masked
                ? `<span class="mask-bar" style="width:72%"></span>`
                : `<span>${r.en}</span>`}
            </div>
            <div class="sent-zh">${o.masked ? '<span class="mask-bar" style="width:48%;opacity:0.6;"></span>' : r.zh}</div>
          </div>
        `).join('')}
      </div>
    `;
  }

  function inspectorCard(opts) {
    const o = opts || {};
    const words = ['Instead,', 'train', 'your', 'ear', 'to', 'recognize', 'natural', 'rhythm', 'and', 'phrasing.'];
    return `
      <div class="inspector-pane">
        <div class="insp-head">
          <span>第 18 / 64 句 · 04:48</span>
          <div style="display:flex;gap:6px;">
            <span class="chip-btn">${H.icon('rotateCcw', 11)} 重播</span>
            <span class="chip-btn">${H.icon('star', 11)} 收藏</span>
            <span class="chip-btn">${H.icon('fileText', 11)} 原文</span>
          </div>
        </div>
        <div class="insp-words">
          ${words.map((w, i) => {
            if (o.masked && i > 2) return `<span class="w-tok masked">${w}</span>`;
            const cls = i === 5 ? ' sel' : (i < 5 ? ' spoken' : '');
            return `<span class="w-tok${cls}">${w}</span>`;
          }).join('')}
        </div>
        <div style="font-size:11.5px;color:var(--ear-muted);">
          ${o.masked ? '盲听已开启：点击单个遮罩词逐词揭开，或按空格揭晓整句' : '相反，训练耳朵去识别自然的节奏和短语停顿。'}
        </div>
        <div class="insp-note">记录本句笔记或生词…</div>
        ${o.pinInsp || ''}
      </div>
    `;
  }

  // 03a: Default Stacked Player + Dual-Zone Subtitle Studio
  window.SCREENS['player-default'] = function () {
    const html = H.frame(`
      <div class="player-shell">
        <div class="video-stage">
          ${videoHeader({
            pinHeader: H.pin(1, 'VideoDetailHeader（浮层毛玻璃）：播放页隐藏全局 TopBar；红黄绿右侧为圆形返回按钮（Esc），右上角胶囊切换上下/左右布局与字幕面板显隐。播放时自动淡出，悬停/暂停显现。', 'top:36px;right:90px', true),
          })}
          <span style="font-size:12px;color:rgba(255,255,255,0.45);letter-spacing:0.04em;">16:9 VIDEO STAGE · 占位画面</span>
          ${videoControls({
            sentencePause: true,
            pinCtrl: H.pin(2, 'VideoPlayerControls：全宽蓝色进度条带句子切分刻度 tick；下方控制栏统一为纯图标按钮（无常驻文字），桌面端悬停时通过 Hover Tooltip 提示功能与快捷键。', 'top:-12px;right:120px', true),
          })}
        </div>
        <div class="studio">
          ${subtitleStream()}
          ${inspectorCard({
            pinInsp: H.pin(3, 'SubtitleStudio 双区工作台（上下布局时左右拆分）：左侧双语字幕流跟随播放滚动；右侧 ActiveSentenceInspector 支持逐词高亮、点词标星、书签、笔记与 RawSubtitlesModal 原文入口。', 'top:-10px;right:16px', true),
          })}
        </div>
      </div>
    `);
    return html + H.noteList([
      '<strong>沉浸式播放窗口</strong>：进入播放页后全局 TopBar 退场，顶部改用浮层 Liquid Glass 顶栏（与 iOS 端对齐），保留 macOS 窗口拖拽条。',
      '<strong>双区字幕工作台</strong>：默认上下布局（上视频、下字幕区），字幕区内部左右拆分为「滚动字幕流」+「当前句精听卡」。',
      '<strong>纯图标控制栏 + Hover 提示</strong>：底部全部采用纯 SVG 图标按钮（仅保留时间与倍速数值），桌面端悬停显示功能与快捷键 Tooltip，视觉更克制。',
    ]);
  };

  // 03b: Side-by-Side Layout + Subtitle Blocker + Blind Listen
  window.SCREENS['player-study'] = function () {
    const html = H.frame(`
      <div class="player-shell side">
        <div class="video-stage">
          ${videoHeader({ side: true })}
          <span style="font-size:12px;color:rgba(255,255,255,0.45);">VIDEO STAGE · 左右分栏模式</span>
          <div class="sub-blocker">
            ${H.icon('blocker', 13)}
            <span>硬字幕遮挡条（可拖动位置与高度）</span>
            ${H.pin(1, 'SubtitleBlocker：针对自带硬字幕的视频，可在视频画面上拖放不透明黑条遮住底部硬字幕，配合盲听训练。', 'top:-12px;right:8px', true)}
          </div>
          ${videoControls({ maskAll: true, blocker: true })}
        </div>
        <div class="studio">
          ${subtitleStream({ masked: true })}
          ${inspectorCard({
            masked: true,
            pinInsp: H.pin(2, '左右分栏（side）下字幕工作台自动转为「上流下卡」纵向拆分；开启盲听（maskAll）后字幕以遮罩条隐藏，点击单词可逐词揭开。', 'top:-10px;right:14px', true),
          })}
        </div>
      </div>
    `);
    return html + H.noteList([
      '<strong>自适应双布局</strong>：宽屏或手动切换为左右分栏（side）时，视频舞台占左侧，右侧字幕工作台自动由左右拆分切为上下拆分。',
      '<strong>盲听 + 硬字幕遮挡</strong>：字幕流遮罩与画面硬字幕遮挡条独立开关，兼顾软字幕与内嵌硬字幕素材。',
    ]);
  };

  // 03c: DLNA Cast Overlay
  window.SCREENS['player-cast'] = function () {
    const html = H.frame(`
      <div class="player-shell">
        <div class="video-stage">
          ${videoHeader()}
          <div class="cast-panel">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <strong style="font-size:12.5px;display:inline-flex;align-items:center;gap:6px;">${H.icon('cast', 14)} 投屏到局域网设备 (DLNA)</strong>
              <span style="font-size:10.5px;color:#86b896;">已连接</span>
            </div>
            <div class="cast-dev on">
              <span>Living Room Apple TV / DLNA</span>
              <span style="font-size:10.5px;color:#93c5fd;">播放中</span>
            </div>
            <div class="cast-dev">
              <span>Bedroom Sony TV</span>
              <span style="font-size:10.5px;color:rgba(255,255,255,0.5);">连接</span>
            </div>
            <div style="display:flex;justify-content:flex-end;gap:8px;margin-top:2px;">
              <span class="glass-pill">${H.icon('refresh', 11)} 刷新设备</span>
              <span class="btn-danger" style="padding:3px 9px;">断开投屏</span>
            </div>
            ${H.pin(1, 'CastOverlay：仅对本地 .mp4 视频开放；在视频舞台中央呈现 DLNA 设备列表与连接态，同时下方字幕工作台保持时间轴同步。', 'top:-10px;right:-10px', true)}
          </div>
          ${videoControls({ casting: true })}
        </div>
        <div class="studio">
          ${subtitleStream()}
          ${inspectorCard()}
        </div>
      </div>
    `);
    return html + H.noteList([
      '<strong>投屏不中断学习</strong>：投屏期间桌面端变身遥控器 + 双语字幕提词器，进度、单句重播与笔记均继续可用。',
    ]);
  };
})();
