/* web/public/decor.js — Interactive blind-listening statement, waveform, and scroll reveal */
(function () {
  document.documentElement.classList.add("js");

  const CLIP_START = 2.3;
  const CLIP_END = 6.95;

  function initStatement() {
    const el = document.getElementById("redacted");
    const wave = document.getElementById("wave");
    const listenBtn = document.getElementById("stmt-listen");
    const listenIcon = document.getElementById("stmt-listen-icon");
    const listenLabel = document.getElementById("stmt-listen-label");
    const revealBtn = document.getElementById("stmt-reveal");
    const revealIcon = document.getElementById("stmt-reveal-icon");
    const revealLabel = document.getElementById("stmt-reveal-label");
    const audio = document.getElementById("stmt-audio");
    if (!el) return;

    const words = el.textContent.trim().split(/\s+/);
    el.innerHTML = words
      .map((w, i) => `<button type="button" class="w" style="--i:${i}">${w}</button>`)
      .join(" ");

    const wordBtns = Array.from(el.querySelectorAll(".w"));
    let allRevealed = false;
    let playing = false;
    let stopTimer = null;

    const isEn = () => document.documentElement.lang === "en";

    function syncRevealUI() {
      el.classList.toggle("revealed", allRevealed);
      revealBtn?.classList.toggle("active", allRevealed);
      if (revealIcon) revealIcon.setAttribute("href", allRevealed ? "/icons.svg#i-eye-off" : "/icons.svg#i-eye");
      if (revealLabel) {
        revealLabel.textContent = allRevealed
          ? (isEn() ? "Hide captions" : "重新遮住")
          : (isEn() ? "Reveal sentence" : "揭晓整句");
      }
    }

    function stopClip() {
      playing = false;
      if (stopTimer) {
        clearTimeout(stopTimer);
        stopTimer = null;
      }
      if (audio) {
        audio.pause();
        try { audio.currentTime = CLIP_START; } catch (_) {}
      }
      wave?.classList.remove("active");
      listenBtn?.classList.remove("playing");
      if (listenIcon) listenIcon.setAttribute("href", "/icons.svg#i-play");
      if (listenLabel) listenLabel.textContent = isEn() ? "Listen (5s)" : "听原声 (5s)";
    }

    function playClip() {
      playing = true;
      wave?.classList.add("active");
      listenBtn?.classList.add("playing");
      if (listenIcon) listenIcon.setAttribute("href", "/icons.svg#i-pause");
      if (listenLabel) listenLabel.textContent = isEn() ? "Playing…" : "正在播放…";

      if (audio) {
        const startAtClip = () => {
          try { audio.currentTime = CLIP_START; } catch (_) {}
          const p = audio.play?.();
          if (p && typeof p.then === "function") {
            p.then(() => {
              if (audio.currentTime < CLIP_START - 0.15) {
                try { audio.currentTime = CLIP_START; } catch (_) {}
              }
            }).catch(() => {});
          }
        };
        if (audio.readyState >= 1) startAtClip();
        else {
          audio.addEventListener("loadedmetadata", startAtClip, { once: true });
          audio.load?.();
        }
      }
      stopTimer = setTimeout(stopClip, (CLIP_END - CLIP_START + 0.6) * 1000);
    }

    audio?.addEventListener("timeupdate", () => {
      if (playing && audio.currentTime >= CLIP_END) stopClip();
    });

    wordBtns.forEach((btn) => {
      btn.addEventListener("click", () => {
        if (allRevealed) {
          allRevealed = false;
          wordBtns.forEach((b) => b.classList.remove("peek"));
          btn.classList.add("peek");
          syncRevealUI();
          return;
        }
        btn.classList.toggle("peek");
        if (wordBtns.every((b) => b.classList.contains("peek"))) {
          allRevealed = true;
          syncRevealUI();
        }
      });
    });

    revealBtn?.addEventListener("click", () => {
      allRevealed = !allRevealed;
      wordBtns.forEach((b) => b.classList.toggle("peek", allRevealed));
      syncRevealUI();
    });

    listenBtn?.addEventListener("click", () => {
      if (playing) stopClip();
      else playClip();
    });

    window.refreshStatementLang = () => {
      syncRevealUI();
      if (!playing && listenLabel) listenLabel.textContent = isEn() ? "Listen (5s)" : "听原声 (5s)";
    };
  }

  function initWave() {
    const el = document.getElementById("wave");
    if (!el) return;
    const n = 72;
    let html = "";
    for (let i = 0; i < n; i++) {
      const env = Math.sin((i / (n - 1)) * Math.PI);
      const h = Math.round(6 + env * (14 + Math.abs(Math.sin(i * 1.7)) * 28));
      const d = (-(i * 0.08) % 1.1).toFixed(2);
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

  window.initDecor = function () {
    initWave();
    initStatement();
    initReveal();
  };
})();
