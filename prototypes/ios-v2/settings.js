// PROTOTYPE (throwaway). Settings sheet: appearance/language menus, storage actions, clear-all alert, Files app.
(() => {
  const { macs } = window.EarData;
  const F = window.EarFmt;
  const svg = (d) => `<svg viewBox="0 0 24 24">${d}</svg>`;
  const I = {
    sun: svg('<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>'),
    globe: svg('<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18"/>'),
    sync: svg('<path d="M20 11a8 8 0 0 0-14.6-4.5L4 8M4 4v4h4M4 13a8 8 0 0 0 14.6 4.5L20 16M20 20v-4h-4"/>'),
    disk: svg('<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 14h18M7 17h.01"/>'),
    folder: svg('<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>'),
    ud: svg('<path d="M8 9l4-4 4 4M8 15l4 4 4-4"/>'),
    trash: svg('<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/>'),
  };
  const APPEAR = [["system", "跟随系统"], ["light", "浅色"], ["dark", "深色"]];
  const LANG = [["zh", "中文"], ["en", "English"]];

  function make(root, opts = {}) {
    if (opts.alert || opts.files) root.classList.add("frozen");
    const s = { appearance: window.EarTheme.mode, lang: "zh", bg: true, bytes: F.readyBytes(), count: F.readyCount(), menu: null, alert: !!opts.alert, files: !!opts.files, toast: null };
    const label = (list, k) => list.find((x) => x[0] === k)[1];

    function menuHtml() {
      if (!s.menu) return "";
      const list = s.menu === "appearance" ? APPEAR : LANG;
      const cur = s.menu === "appearance" ? s.appearance : s.lang;
      const top = s.menu === "appearance" ? 200 : 246;
      return `<div class="menu" style="top:${top}px;right:28px">${list.map(([k, t]) =>
        `<button data-pick="${k}"><span class="ck">${k === cur ? "✓" : ""}</span>${t}</button>`).join("")}</div>`;
    }

    function settingsHtml() {
      const empty = s.count === 0;
      const ratio = Math.min(1, s.bytes / 4096);
      return `<div class="inline-nav"><span></span><span class="title">设置</span><button class="act" data-act="done">完成</button></div>
      <div class="scroll" data-menu-close>
        <div class="group-h"><span>通用</span></div>
        <div class="group">
          <button class="cell indent" data-menu="appearance"><span class="ico" style="background:#5856d6">${I.sun}</span><span class="lbl">外观</span><span class="val">${label(APPEAR, s.appearance)} <span class="chev ud">${I.ud}</span></span></button>
          <button class="cell indent" data-menu="lang"><span class="ico" style="background:#2f7cf6">${I.globe}</span><span class="lbl">语言</span><span class="val">${label(LANG, s.lang)} <span class="chev ud">${I.ud}</span></span></button>
        </div>

        <div class="group-h"><span>同步</span></div>
        <div class="group">
          <button class="cell indent" data-act="bg"><span class="ico" style="background:#34c759">${I.sync}</span><span class="lbl">后台同步</span><span class="switch ${s.bg ? "on" : ""}"></span></button>
        </div>
        <div class="group-f">切到后台时继续下载，系统可能会暂停较大的任务。</div>

        <div class="group-h"><span>离线存储</span></div>
        <div class="group">
          <div class="cell storage">
            <div class="st-top"><span class="lbl">已下载 ${s.count} 个视频</span><span class="val">${F.size(s.bytes)}</span></div>
            <div class="st-bar"><span style="width:${ratio * 100}%"></span></div>
            <div class="st-legend"><span><i></i>Ear ${F.size(s.bytes)}</span><span>iPhone 可用 38.2 GB</span></div>
          </div>
          <div class="cell indent"><span class="ico" style="background:#8e8e93">${I.folder}</span><span class="lbl">存放位置</span><span class="val path">我的 iPhone › Ear</span></div>
          <button class="cell indent link" data-act="files"><span class="ico" style="background:#2f7cf6">${I.folder}</span><span class="lbl">在「文件」中打开</span><span class="chev">›</span></button>
          <button class="cell indent destructive ${empty ? "disabled" : ""}" data-act="clear"><span class="ico" style="background:#ff3b30">${I.trash}</span><span class="lbl">清除全部下载</span></button>
        </div>
        <div class="group-f">视频保存在「文件」App 的「我的 iPhone › Ear」里。用数据线连接 Mac 后，也可以在 Finder 侧边栏选中这台 iPhone，在「文件」标签页里找到 Ear。清除后视频会移到「仅在电脑上」，不会自动重新下载。</div>

        <div class="group-h"><span>已配对的电脑</span></div>
        <div class="group">
          ${macs.map((m) => `<div class="cell mac"><span class="dot ${m.online ? "on" : ""}"></span>
            <span class="lbl"><span class="mac-n">${m.name}</span><span class="mac-d">${m.online ? "在线" : "离线"} · ${m.host}:${m.port} · ${m.done}/${m.total}</span></span>
            <button class="btn-tinted sm red">断开</button></div>`).join("")}
          <button class="cell link"><span class="plus">＋</span><span class="lbl">配对新电脑</span></button>
        </div>
        <div class="group-f">一台 iPhone 可以同时配对多台电脑，视频按电脑分别同步。</div>
      </div>`;
    }

    function alertHtml() {
      if (!s.alert) return "";
      return `<div class="dim-layer"><div class="alert">
        <h3>清除全部下载？</h3>
        <p>将从这台 iPhone 删除 ${s.count} 个视频，释放 ${F.size(s.bytes)}。学习进度和电脑配对会保留，之后可以随时重新镜像。</p>
        <div class="btns"><button data-act="cancel">取消</button><button class="red" data-act="confirm">清除</button></div>
      </div></div>`;
    }

    function filesHtml() {
      if (!s.files) return "";
      const items = window.EarData.videos.filter((v) => v.status === "ready" && s.count);
      return `<div class="files">
        <div class="status"><span>9:41</span><i>●●● ▮</i></div>
        <div class="inline-nav"><button class="back" data-act="files-back">‹ 我的 iPhone</button><span class="title"></span><span class="act">选择</span></div>
        <div class="large-title">Ear</div>
        <div class="files-search">⌕ 搜索</div>
        <div class="files-grid">
          ${items.map((v) => `<div class="f-item"><div class="f-thumb" style="${F.art(v)}"></div><div class="f-name">${v.id}-${v.channel.replace(/\s/g, "")}.mp4</div><div class="f-meta">${F.size(v.size)}</div></div>`).join("")}
          <div class="f-item"><div class="f-folder">${I.folder}</div><div class="f-name">subtitles</div><div class="f-meta">${s.count} 项</div></div>
        </div>
        <div class="files-foot">${s.count + 1} 项 · iPhone 可用 38.2 GB</div>
      </div>`;
    }

    function toastHtml() {
      return s.toast ? `<div class="toast">${s.toast}</div>` : "";
    }

    function render() {
      root.innerHTML = `<div class="status"><span>9:41</span><i>●●● ▮</i></div>${settingsHtml()}${menuHtml()}${alertHtml()}${filesHtml()}${toastHtml()}`;
    }

    function toast(t) {
      s.toast = t;
      render();
      clearTimeout(s.tt);
      s.tt = setTimeout(() => { s.toast = null; render(); }, 2400);
    }

    root.addEventListener("click", (e) => {
      const el = e.target.closest("[data-menu],[data-pick],[data-act]");
      if (!el) { if (s.menu) { s.menu = null; render(); } return; }
      if (el.dataset.menu) { s.menu = s.menu === el.dataset.menu ? null : el.dataset.menu; return render(); }
      if (el.dataset.pick) {
        if (s.menu === "appearance") { s.appearance = el.dataset.pick; window.EarTheme.set(s.appearance); }
        else s.lang = el.dataset.pick;
        s.menu = null;
        return render();
      }
      s.menu = null;
      const a = el.dataset.act;
      if (a === "bg") s.bg = !s.bg;
      if (a === "clear" && s.count) s.alert = true;
      if (a === "cancel") s.alert = false;
      if (a === "confirm") { const freed = F.size(s.bytes); s.alert = false; s.count = 0; s.bytes = 0; return toast(`已清除，释放 ${freed}`); }
      if (a === "files") s.files = true;
      if (a === "files-back") s.files = false;
      if (a === "done") return toast("（原型）关闭设置，回到首页");
      render();
    });

    window.addEventListener("ear-theme", () => { s.appearance = window.EarTheme.mode; render(); });
    render();
  }

  window.EarSettings = { make };
})();
