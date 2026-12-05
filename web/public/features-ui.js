/* web/public/features-ui.js — 1:1 UI mockup frames for the 5 Feature rows */
(function () {
  const TEMPLATES = {
    "fv-discover": `
      <div class="ui-frame">
        <div class="disc-filters">
          <div class="disc-seg">
            <span class="disc-chip on">English</span>
            <span class="disc-chip">日本語</span>
          </div>
          <span class="disc-chip">A2</span>
          <span class="disc-chip on">B1</span>
          <span class="disc-chip">B2</span>
          <span class="disc-chip">C1</span>
        </div>
        <div class="disc-grid">
          <div class="disc-card">
            <div class="disc-poster p1">
              <div class="disc-poster-bg">16:9</div>
              <span class="disc-badge-lvl">B1</span>
              <span class="disc-badge-dur">15:04</span>
              <span class="disc-check"><svg class="i"><use href="/icons.svg#i-check"/></svg></span>
            </div>
            <div class="disc-card-title">Stanford Commencement 2005</div>
          </div>
          <div class="disc-card">
            <div class="disc-poster p2">
              <div class="disc-poster-bg">16:9</div>
              <span class="disc-badge-lvl">B1</span>
              <span class="disc-badge-dur">08:42</span>
            </div>
            <div class="disc-card-title">How Your Brain Learns a Language</div>
          </div>
          <div class="disc-card">
            <div class="disc-poster p3">
              <div class="disc-poster-bg">16:9</div>
              <span class="disc-badge-lvl">B2</span>
              <span class="disc-badge-dur">12:18</span>
            </div>
            <div class="disc-card-title">Why Simplicity Beats Complexity</div>
          </div>
        </div>
      </div>`,
    "fv-import": `
      <div class="ui-frame">
        <div class="omni-bar">
          <span class="omni-url"><svg class="i"><use href="/icons.svg#i-link"/></svg>https://youtube.com/watch?v=UF8uR6Z6KLc</span>
          <span class="omni-kbd">⌘ L</span>
        </div>
        <div class="clip-card">
          <div class="clip-top">
            <div class="clip-thumb"><img src="/sample-poster.jpg" alt="Preview" /></div>
            <div class="clip-meta">
              <strong>Steve Jobs' 2005 Stanford Address</strong>
              <span>Stanford · 15:04</span>
            </div>
            <span class="clip-dl-btn"><svg class="i"><use href="/icons.svg#i-download"/></svg><span data-i18n="ui_download">下载</span><svg class="i"><use href="/icons.svg#i-enter"/></svg></span>
          </div>
          <div class="clip-pills-row">
            <span class="clip-label">QUALITY</span>
            <span class="clip-pill on">1080p · 46 MB</span>
            <span class="clip-pill">720p · 24 MB</span>
            <span class="clip-pill">Audio · 11 MB</span>
          </div>
          <div class="clip-pills-row">
            <span class="clip-label">CAPTIONS</span>
            <span class="clip-pill on">English · Manual</span>
            <span class="clip-pill">English · CC</span>
          </div>
        </div>
      </div>`,
    "fv-blocker": `
      <div class="ui-frame">
        <div class="blocker-closeup">
          <img src="/sample-poster.jpg" alt="Subtitle Blocker" />
          <div class="blocker-tab">
            <span>BLUR</span>
            <span class="blocker-slider"></span>
            <span>72%</span>
          </div>
          <div class="blocker-box-demo">
            <span class="video-blocker-pill"><svg class="i"><use href="/icons.svg#i-eye-off"/></svg><span data-i18n="ui_drag_blocker">拖动调整遮挡区域</span></span>
          </div>
        </div>
      </div>`,
    "fv-studio": `
      <div class="ui-frame">
        <div class="inspector-pane">
          <div class="inspector-callout">
            <span><strong>01:20 – 01:28</strong> · 142 wpm</span>
            <span class="callout-badge">B1</span>
          </div>
          <div class="inspector-card">
            <div class="speech-hairline"><div class="speech-hairline-fill" style="width:62%"></div></div>
            <div class="inspector-inner">
              <div class="word-chips" style="min-height:auto;cursor:default">
                <span class="w-chip">You</span>
                <span class="w-chip">have</span>
                <span class="w-chip">to</span>
                <span class="w-chip spoken-now">trust</span>
                <span class="w-chip hidden">that</span>
                <span class="w-chip hidden">the</span>
                <span class="w-chip hidden">dots</span>
                <span class="w-chip hidden">will</span>
                <span class="w-chip hidden">connect.</span>
              </div>
              <div class="inspector-actions">
                <div class="micro-btns">
                  <span class="micro-btn active"><svg class="i"><use href="/icons.svg#i-repeat"/></svg></span>
                  <span class="micro-btn"><svg class="i"><use href="/icons.svg#i-eye"/></svg></span>
                </div>
                <span>08/142 · 142 wpm</span>
              </div>
            </div>
          </div>
        </div>
      </div>`,
    "fv-mirror": `
      <div class="ui-frame">
        <div class="mirror-pair-grid">
          <div class="qr-card">
            <span class="card-kicker">EAR DESKTOP · LAN</span>
            <div class="qr-row">
              <svg class="qr-box" viewBox="0 0 21 21" fill="#08070b" aria-hidden="true">
                <path d="M0 0h7v7H0zm1 1v5h5V1zm1 1h3v3H2zm12-2h7v7h-7zm1 1v5h5V1zm1 1h3v3h-3zM0 14h7v7H0zm1 1v5h5v-5zm1 1h3v3H2zm7-14h2v2H9zm3 2h1v3h-1zm-3 3h2v2H9zm-7 4h3v1H2zm5 0h2v2H7zm4 0h3v2h-3zm5 1h3v2h-3zm-7 3h2v2H9zm4 0h2v3h-2zm4 2h3v3h-3zm-8 2h2v3H9zm4 1h2v2h-2z"/>
              </svg>
              <div>
                <div class="card-kicker" data-i18n="ui_pair_code">配对码</div>
                <div class="qr-code-num">4829</div>
              </div>
            </div>
            <span class="sync-meta"><svg class="i"><use href="/icons.svg#i-wifi"/></svg> 192.168.1.24</span>
          </div>
          <div class="sync-card">
            <span class="card-kicker">EAR MIRROR · IPHONE</span>
            <div class="sync-item">
              <div class="sync-item-top">
                <span>Stanford Address 2005</span>
                <span class="sync-pct">100%</span>
              </div>
              <div class="sync-bar"><i style="width:100%"></i></div>
              <span class="sync-meta" data-i18n="ui_offline_ready">已离线 · 46 MB</span>
            </div>
            <div class="sync-item">
              <div class="sync-item-top">
                <span>Lex Fridman #412</span>
                <span class="sync-pct">76%</span>
              </div>
              <div class="sync-bar"><i style="width:76%"></i></div>
              <span class="sync-meta">28.4 MB/s · LAN</span>
            </div>
          </div>
        </div>
      </div>`,
  };

  window.initFeaturesUI = function () {
    for (const [id, html] of Object.entries(TEMPLATES)) {
      const el = document.getElementById(id);
      if (el) el.innerHTML = html;
    }
  };
})();
