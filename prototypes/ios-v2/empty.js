// PROTOTYPE (throwaway). Home empty states: unpaired, and paired but the Mac has no videos yet.
(() => {
  const I = window.EarIcons;
  const svg = (d) => `<svg viewBox="0 0 24 24">${d}</svg>`;
  const phone = svg('<rect x="7" y="3" width="10" height="18" rx="2.5"/><path d="M11 18h2"/>');
  const wifi = svg('<path d="M5 12.5a10 10 0 0 1 14 0M8.5 16a5 5 0 0 1 7 0"/><circle cx="12" cy="19" r=".8" fill="currentColor"/>');
  const status = '<div class="status"><span>9:41</span><i>●●● ▮</i></div>';

  const steps = [
    ["在 Mac 上打开 Ear", "菜单栏或设置里点「配对手机」，屏幕上会出现二维码"],
    ["用这台 iPhone 扫码", "两台设备连同一个 Wi‑Fi，不经过任何服务器"],
    ["视频自动同步", "Mac 上下载好的视频会出现在这里，离线也能学"],
  ];

  function unpaired() {
    return `${status}${window.EarHome.tools(false)}
      <div class="large-title">Ear</div>
      <div class="scroll"><div class="empty">
        <div class="link-art" aria-hidden="true">
          <div class="la-node mac">${I.laptop}</div>
          <div class="la-wire"><i></i><i></i><i></i><span class="la-wifi">${wifi}</span></div>
          <div class="la-node ph">${phone}</div>
        </div>
        <h3>把 Mac 上的视频带到 iPhone</h3>
        <p>配对一次，之后在同一个 Wi‑Fi 下自动同步。</p>
        <div class="group steps">
          ${steps.map(([t, d], i) => `<div class="cell step"><span class="step-n">${i + 1}</span>
            <span class="lbl"><span class="step-t">${t}</span><span class="step-d">${d}</span></span></div>`).join("")}
        </div>
        <button class="btn-primary wide">${I.qr}<span>扫码配对</span></button>
        <button class="link-btn">没有相机？手动输入配对码</button>
      </div></div>`;
  }

  function noVideos() {
    const ghosts = Array.from({ length: 4 }, (_, i) => `<div class="ghost" style="animation-delay:${i * 0.15}s"><div class="g-art"></div><div class="g-line"></div><div class="g-line short"></div></div>`).join("");
    return `${status}${window.EarHome.tools(true)}
      <div class="large-title">Ear</div>
      <div class="scroll">
        <div class="conn-chip"><span class="dot on"></span>已连接 Yule 的 MacBook Pro<span class="grow"></span><span class="faint">刚刚</span></div>
        <div class="sec-h lib-h"><span class="sec-t big">媒体库</span><span class="sec-m">0</span></div>
        <div class="ghost-wrap">
          <div class="grid-b ghosts">${ghosts}</div>
          <div class="ghost-msg">
            <h3>Mac 上还没有视频</h3>
            <p>在 Mac 的 Ear 里粘贴 YouTube 链接 <kbd>⌘V</kbd>，下载完成后会自动同步到这里。</p>
            <button class="btn-tinted">下拉或点此刷新</button>
          </div>
        </div>
      </div>`;
  }

  window.EarEmpty = { unpaired, noVideos };
})();
