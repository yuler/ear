/* web/public/hero-sync.js — Synced Ear Desktop + iPhone Ear Mirror light interaction */
(function () {
  const DURATION = 10;
  const SENTENCES = [
    {
      index: 0,
      start: 0.0,
      end: 3.3,
      range: "00:00 – 00:03",
      time: "00:00",
      wpm: 148,
      diff: "B1",
      text: "My second story is about love and loss.",
    },
    {
      index: 1,
      start: 3.3,
      end: 6.7,
      range: "00:03 – 00:06",
      time: "00:03",
      wpm: 152,
      diff: "B1",
      text: "I was lucky — I found what I loved to do early in life.",
    },
    {
      index: 2,
      start: 6.7,
      end: 10.0,
      range: "00:06 – 00:10",
      time: "00:06",
      wpm: 144,
      diff: "A2",
      text: "Woz and I started Apple in my parents' garage when I was 20.",
    },
  ];

  const byId = (id) => document.getElementById(id);

  function fmt(sec) {
    const s = Math.max(0, Math.floor(sec));
    const m = Math.floor(s / 60);
    const r = s % 60;
    return `${String(m).padStart(2, "0")}:${String(r).padStart(2, "0")}`;
  }

  function sentenceForTime(t) {
    for (let i = SENTENCES.length - 1; i >= 0; i--) {
      if (t >= SENTENCES[i].start) return SENTENCES[i];
    }
    return SENTENCES[0];
  }

  function initHeroSync() {
    const video = byId("hero-video");
    const deskStream = byId("desk-stream");
    const iosStream = byId("ios-stream");
    const deskWords = byId("desk-words");
    const blocker = byId("hero-blocker");
    const blockerCaption = byId("hero-blocker-caption");
    const iosBlocker = byId("ios-blocker");
    const iosBlockerText = byId("ios-blocker-text");
    const iosInspectorBody = byId("ios-inspector-body");
    if (!deskStream || !iosStream || !deskWords) return;

    const demo = {
      time: 0,
      activeIdx: 0,
      maskAll: true,
      revealed: new Set(),
      playing: false,
      timerId: null,
    };

    function isMasked(idx) {
      return demo.maskAll && !demo.revealed.has(idx);
    }

    function renderStreams() {
      deskStream.innerHTML = SENTENCES.map((s) => {
        const active = s.index === demo.activeIdx ? " active" : "";
        const masked = isMasked(s.index) ? " masked" : "";
        return (
          `<div class="s-row${active}${masked}" data-idx="${s.index}">` +
            `<span class="s-bar"></span>` +
            `<span class="s-time">${s.time}</span>` +
            `<span class="s-text-wrap">` +
              `<span class="s-text">${s.text}</span>` +
              `<span class="s-mask"><i></i><i></i></span>` +
            `</span>` +
          `</div>`
        );
      }).join("");

      iosStream.innerHTML = SENTENCES.map((s) => {
        const active = s.index === demo.activeIdx ? " active" : "";
        const line = isMasked(s.index) ? "•••••••• ••••• •••••" : s.text;
        return (
          `<div class="ios-row${active}">` +
            `<span class="ios-row-bar"></span>` +
            `<span class="ios-row-time">${s.time}</span>` +
            `<span class="ios-row-line">${line}</span>` +
          `</div>`
        );
      }).join("");
    }

    function renderInspector() {
      const s = SENTENCES[demo.activeIdx];
      const hidden = isMasked(s.index);
      const tokens = s.text.split(" ");
      const segDur = Math.max(0.2, s.end - s.start);
      const ratio = Math.min(1, Math.max(0, (demo.time - s.start) / segDur));
      const spokenIdx = Math.min(tokens.length - 1, Math.floor(ratio * tokens.length));

      const rangeEl = byId("desk-range");
      if (rangeEl) rangeEl.innerHTML = `<strong>${s.range}</strong> · ${s.wpm} wpm`;
      const diffEl = byId("desk-diff");
      if (diffEl) diffEl.textContent = s.diff;
      const counterEl = byId("desk-counter");
      if (counterEl) counterEl.textContent = `${s.index + 1}/${SENTENCES.length} · ${s.wpm} wpm`;
      const hairline = byId("desk-hairline");
      if (hairline) hairline.style.width = `${Math.round(ratio * 100)}%`;

      deskWords.innerHTML = tokens.map((tok, i) => {
        const cls = ["w-chip"];
        if (hidden) cls.push("hidden");
        if (demo.playing && i === spokenIdx) cls.push("spoken-now");
        else if (demo.playing && i > spokenIdx && !hidden) cls.push("upcoming");
        return `<span class="${cls.join(" ")}">${tok}</span>`;
      }).join("");

      const eyeBtn = byId("desk-eye");
      if (eyeBtn) eyeBtn.classList.toggle("active", !hidden);
      const maskBtn = byId("hero-mask-btn");
      if (maskBtn) maskBtn.classList.toggle("active", demo.maskAll);
      const iosDockMask = byId("ios-dock-mask");
      if (iosDockMask) iosDockMask.classList.toggle("on", demo.maskAll);

      // Sync video blocker + iPhone blocker
      if (blocker) blocker.classList.toggle("revealed", !hidden);
      if (blockerCaption) blockerCaption.textContent = s.text;
      if (iosBlocker) iosBlocker.classList.toggle("revealed", !hidden);
      if (iosBlockerText) {
        const isEn = document.documentElement.lang === "en";
        iosBlockerText.textContent = hidden ? (isEn ? "Subtitles hidden" : "字幕已遮挡") : s.text;
      }

      // Sync iPhone inspector
      const iosRange = byId("ios-range");
      if (iosRange) iosRange.textContent = s.range;
      const iosCounter = byId("ios-counter");
      if (iosCounter) iosCounter.textContent = `${s.index + 1}/${SENTENCES.length}`;
      if (iosInspectorBody) {
        iosInspectorBody.innerHTML = hidden
          ? `<div class="ios-inspector-mask"><i></i><i></i></div>`
          : s.text;
      }
    }

    function renderProgress() {
      const pct = Math.min(100, Math.max(0, (demo.time / DURATION) * 100));
      const fill = byId("hero-seek-fill");
      const knob = byId("hero-seek-knob");
      const iosFill = byId("ios-progress-fill");
      const timeEl = byId("hero-time");
      if (fill) fill.style.width = `${pct}%`;
      if (knob) knob.style.left = `${pct}%`;
      if (iosFill) iosFill.style.width = `${pct}%`;
      if (timeEl) timeEl.innerHTML = `${fmt(demo.time)} <span>/ 00:10</span>`;
    }

    function syncPlayButtons() {
      const symbol = `<svg class="i"><use href="/icons.svg#${demo.playing ? "i-pause" : "i-play"}"/></svg>`;
      const playBtn = byId("hero-play");
      const iosPlay = byId("ios-dock-play");
      if (playBtn) playBtn.innerHTML = symbol;
      if (iosPlay) iosPlay.innerHTML = symbol;
    }

    function updateAll(forceStreams) {
      const next = sentenceForTime(demo.time);
      const changed = next.index !== demo.activeIdx;
      demo.activeIdx = next.index;
      if (forceStreams || changed) renderStreams();
      renderInspector();
      renderProgress();
    }

    function seekTo(sec) {
      demo.time = Math.max(0, Math.min(DURATION - 0.05, sec));
      if (video && Number.isFinite(video.duration)) {
        try { video.currentTime = demo.time; } catch (_) {}
      }
      updateAll(true);
    }

    function toggleRevealCurrent() {
      const idx = demo.activeIdx;
      if (!demo.maskAll) {
        demo.maskAll = true;
        demo.revealed.clear();
      } else if (demo.revealed.has(idx)) {
        demo.revealed.delete(idx);
      } else {
        demo.revealed.add(idx);
      }
      updateAll(true);
    }

    function startFallbackTimer() {
      if (demo.timerId) return;
      demo.timerId = setInterval(() => {
        if (!demo.playing) return;
        demo.time = (demo.time + 0.12) % DURATION;
        updateAll(false);
      }, 120);
    }

    function setPlaying(shouldPlay) {
      demo.playing = shouldPlay;
      syncPlayButtons();
      if (!video) {
        if (shouldPlay) startFallbackTimer();
        return;
      }
      if (shouldPlay) {
        const p = video.play?.();
        if (p && typeof p.catch === "function") {
          p.catch(() => startFallbackTimer());
        }
      } else {
        video.pause?.();
      }
    }

    // Wire events
    byId("hero-play")?.addEventListener("click", () => setPlaying(!demo.playing));
    byId("hero-prev")?.addEventListener("click", () => {
      const prev = (demo.activeIdx - 1 + SENTENCES.length) % SENTENCES.length;
      seekTo(SENTENCES[prev].start);
    });
    byId("hero-next")?.addEventListener("click", () => {
      const next = (demo.activeIdx + 1) % SENTENCES.length;
      seekTo(SENTENCES[next].start);
    });
    byId("hero-repeat")?.addEventListener("click", () => seekTo(SENTENCES[demo.activeIdx].start));
    byId("desk-repeat")?.addEventListener("click", () => seekTo(SENTENCES[demo.activeIdx].start));
    byId("desk-eye")?.addEventListener("click", toggleRevealCurrent);
    blocker?.addEventListener("click", toggleRevealCurrent);
    deskWords.addEventListener("click", toggleRevealCurrent);
    byId("hero-mask-btn")?.addEventListener("click", () => {
      demo.maskAll = !demo.maskAll;
      demo.revealed.clear();
      updateAll(true);
    });
    deskStream.addEventListener("click", (e) => {
      const row = e.target.closest?.(".s-row");
      if (!row) return;
      const idx = Number(row.dataset.idx);
      if (Number.isInteger(idx) && SENTENCES[idx]) {
        if (idx === demo.activeIdx) toggleRevealCurrent();
        else seekTo(SENTENCES[idx].start);
      }
    });
    byId("hero-seek")?.addEventListener("click", (e) => {
      const rect = e.currentTarget.getBoundingClientRect?.();
      if (!rect || rect.width <= 0) return;
      seekTo(((e.clientX - rect.left) / rect.width) * DURATION);
    });

    if (video) {
      video.addEventListener("timeupdate", () => {
        if (demo.timerId) {
          clearInterval(demo.timerId);
          demo.timerId = null;
        }
        demo.time = video.currentTime % DURATION;
        updateAll(false);
      });
    }

    // Initial render
    updateAll(true);
    syncPlayButtons();

    // Autoplay gently unless user prefers reduced motion
    const reduced = window.matchMedia?.("(prefers-reduced-motion: reduce)")?.matches;
    if (!reduced) setPlaying(true);

    window.refreshHeroSyncLang = () => renderInspector();
  }

  window.initHeroSync = initHeroSync;
  window.EAR_HERO_SENTENCES = SENTENCES;
})();
