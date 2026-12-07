/* web/public/hero-stage-ui.js — Mounts Story tabs & Desktop Act 1 / Settings Mirror (Act 3-4) / iPhone overlays */
(function () {
  const QR_SVG =
    `<svg viewBox="0 0 21 21" fill="#0a0a0a">` +
      `<path d="M0 0h7v7H0zM1 1v5h5V1zM2 2h3v3H2zM14 0h7v7h-7zM15 1v5h5V1zM16 2h3v3h-3z` +
      `M0 14h7v7H0zM1 15v5h5v-5zM2 16h3v3H2zM9 1h2v2H9zM9 5h3v2H9zM1 9h2v2H1zM5 9h4v2H5z` +
      `M11 9h3v2h-3zM16 9h4v2h-4zM9 13h2v3H9zM13 13h3v2h-3zM18 13h3v3h-3zM11 17h4v3h-4zM17 18h4v3h-4z"/>` +
    `</svg>`;

  const MAC_OVERLAYS =
    `<div class="mac-import-overlay" aria-hidden="true">` +
      `<div class="import-box">` +
        `<div class="import-url-bar">` +
          `<svg class="i"><use href="/icons.svg#i-link"/></svg>` +
          `<span class="import-url-text">https://youtube.com/watch?v=UF8uR6Z6KLc</span>` +
          `<span class="import-url-pill" id="dl-status-pill" data-i18n="act_dl_ing">下载中</span>` +
        `</div>` +
        `<div class="import-card">` +
          `<div class="import-thumb"><img src="/sample-poster.jpg" alt="" /><span class="import-dur">15:04</span></div>` +
          `<div class="import-meta">` +
            `<div class="import-title">Steve Jobs' 2005 Stanford Commencement Address</div>` +
            `<div class="dl-track">` +
              `<div class="dl-track-head"><span data-i18n="act_dl_video">视频 · 1080p MP4 (46 MB)</span><b id="dl-video-pct">0%</b></div>` +
              `<div class="dl-bar"><div class="dl-bar-fill" id="dl-video-bar"></div></div>` +
            `</div>` +
            `<div class="dl-track">` +
              `<div class="dl-track-head"><span data-i18n="act_dl_sub">字幕 · EN 逐句切分</span><b id="dl-sub-pct">0%</b></div>` +
              `<div class="dl-bar"><div class="dl-bar-fill" id="dl-sub-bar"></div></div>` +
            `</div>` +
          `</div>` +
        `</div>` +
      `</div>` +
    `</div>` +
    `<div class="mac-mirror-sheet" aria-hidden="true">` +
      `<div class="settings-topbar">` +
        `<span class="settings-back"><svg class="i"><use href="/icons.svg#i-chevron-left"/></svg><span data-i18n="ui_back">返回</span></span>` +
        `<span class="settings-title" data-i18n="act_settings_title">设置</span>` +
      `</div>` +
      `<div class="settings-scroll">` +
        `<div class="settings-sec-label"><svg class="i"><use href="/icons.svg#i-link"/></svg><span data-i18n="act_sheet_title">手机镜像 (Phone Mirror · LAN)</span></div>` +
        `<div class="mirror-sheet-card">` +
          `<div class="sheet-head">` +
            `<div class="sheet-head-copy">` +
              `<span class="sheet-head-title" data-i18n="act_mirror_srv">局域网镜像服务 (LAN Mirror Server)</span>` +
              `<span class="sheet-head-desc" data-i18n="act_mirror_desc">同一 Wi-Fi 下的 iPhone 可扫码或输入 4 位配对码，自动同步视频与字幕。</span>` +
            `</div>` +
            `<span class="nsh-switch on" aria-hidden="true"><i></i></span>` +
          `</div>` +
          `<div class="sheet-body">` +
            `<div class="sheet-qr" aria-hidden="true">${QR_SVG}</div>` +
            `<div class="sheet-info">` +
              `<span class="sheet-code-label" data-i18n="act_sheet_code">4 位一次性配对码</span>` +
              `<span class="sheet-code">4829</span>` +
              `<span class="sheet-addr">192.168.1.24:51820 · 1 video</span>` +
            `</div>` +
          `</div>` +
          `<div class="sheet-devices">` +
            `<div class="sheet-dev-head"><span data-i18n="act_paired_head">已配对设备</span><span class="sheet-status" id="sheet-status" data-i18n="act_sheet_wait">等待扫码</span></div>` +
            `<div class="sheet-dev-row" id="sheet-dev-row">` +
              `<div class="sheet-sync-meta"><span id="mac-sync-label" data-i18n="act_sheet_ready">用 iPhone 扫描上方二维码配对</span><b id="mac-sync-pct">0%</b></div>` +
              `<div class="dl-bar"><div class="dl-bar-fill" id="mac-sync-bar"></div></div>` +
            `</div>` +
          `</div>` +
        `</div>` +
      `</div>` +
    `</div>`;

  const IOS_OVERLAYS =
    `<div class="ios-act-overlay ios-scan-overlay" aria-hidden="true">` +
      `<div class="scan-frame"><span class="scan-beam"></span><svg class="i" style="font-size:24px;"><use href="/icons.svg#i-wifi"/></svg></div>` +
      `<div class="ios-ov-title" data-i18n="ios_scan_title">扫描桌面端二维码</div>` +
      `<div class="ios-ov-sub" data-i18n="ios_scan_sub">仅镜像电脑素材 · 免账号</div>` +
    `</div>` +
    `<div class="ios-act-overlay ios-sync-overlay" aria-hidden="true">` +
      `<div class="ios-ov-title" data-i18n="ios_sync_title">正在自动镜像…</div>` +
      `<div class="ios-sync-box">` +
        `<div class="dl-track-head"><span data-i18n="ios_sync_meta">视频 + 字幕 · 46 MB</span><b id="ios-sync-pct">0%</b></div>` +
        `<div class="dl-bar"><div class="dl-bar-fill" id="ios-sync-bar"></div></div>` +
      `</div>` +
      `<div class="ios-ov-sub" data-i18n="ios_sync_sub">零云端上传 · 局域网直传</div>` +
    `</div>`;

  const STORY_TABS =
    `<button class="story-tab active" type="button" role="tab" data-act="1" aria-selected="true"><span class="story-tab-num">01</span><span data-i18n="act_1">下载素材</span><i class="story-tab-bar"></i></button>` +
    `<button class="story-tab" type="button" role="tab" data-act="2" aria-selected="false"><span class="story-tab-num">02</span><span data-i18n="act_2">遮字幕精听</span><i class="story-tab-bar"></i></button>` +
    `<button class="story-tab" type="button" role="tab" data-act="3" aria-selected="false"><span class="story-tab-num">03</span><span data-i18n="act_3">扫码配对</span><i class="story-tab-bar"></i></button>` +
    `<button class="story-tab" type="button" role="tab" data-act="4" aria-selected="false"><span class="story-tab-num">04</span><span data-i18n="act_4">自动镜像</span><i class="story-tab-bar"></i></button>` +
    `<button class="story-tab" type="button" role="tab" data-act="5" aria-selected="false"><span class="story-tab-num">05</span><span data-i18n="act_5">离线播放</span><i class="story-tab-bar"></i></button>`;

  window.initHeroStageUI = function () {
    const tabs = document.getElementById("story-tabs");
    if (tabs) tabs.innerHTML = STORY_TABS;
    const macSlot = document.getElementById("mac-stage-overlays");
    if (macSlot) macSlot.outerHTML = MAC_OVERLAYS;
    const iosSlot = document.getElementById("ios-stage-overlays");
    if (iosSlot) iosSlot.outerHTML = IOS_OVERLAYS;
  };
})();
