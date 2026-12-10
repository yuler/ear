/* web/public/install-card.js — one-line install card: OS-aware command, tabs, copy */
(function () {
  const CMDS = {
    sh: "curl -fsSL https://ear.yuler.dev/install.sh | sh",
    ps: "irm https://ear.yuler.dev/install.ps1 | iex",
  };
  const ua = navigator.userAgent || "";
  let os = /Windows/i.test(ua) ? "ps" : "sh";
  let timer;

  function select(next, focus) {
    os = next;
    document.getElementById("install-cmd").textContent = CMDS[os];
    document.querySelectorAll(".install-tab").forEach((tab) => {
      const on = tab.dataset.os === os;
      tab.setAttribute("aria-selected", String(on));
      tab.tabIndex = on ? 0 : -1;
      if (on && focus) tab.focus();
    });
  }

  function copiedText(status) {
    const en = document.documentElement.lang === "en";
    return (en && window.I18N?.en?.install_copied) || status.dataset.copiedZh;
  }

  async function copy() {
    const status = document.getElementById("install-status");
    try {
      await navigator.clipboard.writeText(CMDS[os]);
    } catch (_) {
      const sel = window.getSelection();
      const range = document.createRange();
      range.selectNodeContents(document.getElementById("install-cmd"));
      sel.removeAllRanges();
      sel.addRange(range);
      if (!document.execCommand?.("copy")) return;
    }
    status.textContent = copiedText(status);
    clearTimeout(timer);
    timer = setTimeout(() => (status.textContent = ""), 2000);
  }

  document.addEventListener("DOMContentLoaded", () => {
    const card = document.getElementById("install-card");
    if (!card) return;
    select(os, false);
    const tabs = [...card.querySelectorAll(".install-tab")];
    tabs.forEach((tab) => {
      tab.addEventListener("click", () => select(tab.dataset.os, false));
      tab.addEventListener("keydown", (e) => {
        if (e.key !== "ArrowLeft" && e.key !== "ArrowRight") return;
        e.preventDefault();
        select(tabs.find((t) => t !== tab).dataset.os, true);
      });
    });
    document.getElementById("install-copy").addEventListener("click", copy);
  });
})();
