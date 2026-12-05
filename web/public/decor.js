/* web/public/decor.js — Decorative motion: redacted sentence, waveform, scroll reveal, tile glow */
(function () {
  document.documentElement.classList.add("js");

  function initRedacted() {
    const el = document.getElementById("redacted");
    if (!el) return;
    const words = el.textContent.trim().split(/\s+/);
    el.innerHTML = words
      .map((w, i) => `<span class="w" style="--i:${i}" aria-hidden="true">${w}</span>`)
      .join(" ");
  }

  function initWave() {
    const el = document.getElementById("wave");
    if (!el) return;
    const n = 96;
    let html = "";
    for (let i = 0; i < n; i++) {
      const env = Math.sin((i / (n - 1)) * Math.PI);
      const h = Math.round(8 + env * (18 + Math.abs(Math.sin(i * 1.7)) * 38));
      const d = (-(i * 0.09) % 1.4).toFixed(2);
      html += `<i style="--h:${h}px;--d:${d}s"></i>`;
    }
    el.innerHTML = html;
  }

  function initReveal() {
    const items = document.querySelectorAll(".reveal");
    if (!("IntersectionObserver" in window)) {
      items.forEach((n) => n.classList.add("in"));
      return;
    }
    const io = new IntersectionObserver(
      (entries) => {
        entries.forEach((e) => {
          if (!e.isIntersecting) return;
          e.target.classList.add("in");
          io.unobserve(e.target);
        });
      },
      { rootMargin: "0px 0px -8% 0px", threshold: 0.08 }
    );
    items.forEach((n) => io.observe(n));
  }

  function initTileGlow() {
    document.querySelectorAll(".tile").forEach((tile) => {
      tile.addEventListener("pointermove", (e) => {
        const r = tile.getBoundingClientRect();
        tile.style.setProperty("--mx", `${e.clientX - r.left}px`);
        tile.style.setProperty("--my", `${e.clientY - r.top}px`);
      });
    });
  }

  window.initDecor = function () {
    initRedacted();
    initWave();
    initReveal();
    initTileGlow();
  };
})();
