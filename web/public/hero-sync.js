/* web/public/hero-sync.js — 60fps 5-act interactive storyboard (Mac → LAN Mirror → iPhone Offline) */
(function () {
  const DURATION = 10;
  const ACT_DURATIONS = { 1: 4200, 2: 5200, 3: 3400, 4: 3800, 5: 5600 };
  const SENTENCES = [
    {
      index: 0,
      start: 0.0,
      end: 2.3,
      range: "00:00 – 00:02",
      time: "00:00",
      wpm: 142,
      diff: "A2",
      text: "...a lawyer and his wife.",
    },
    {
      index: 1,
      start: 2.3,
      end: 7.2,
      range: "00:02 – 00:07",
      time: "00:02",
      wpm: 152,
      diff: "B1",
      text: "Except that when I popped out, they decided at the last minute that they really wanted a girl.",
    },
    {
      index: 2,
      start: 7.2,
      end: 10.0,
      range: "00:07 – 00:10",
      time: "00:07",
      wpm: 144,
      diff: "B1",
      text: "So my parents, who were on a waiting list...",
    },
  ];

  const byId = (id) => document.getElementById(id);
  const clamp01 = (v) => (v < 0 ? 0 : v > 1 ? 1 : v);
  const easeOut = (t) => 1 - Math.pow(1 - clamp01(t), 2.4);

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

  function setScaleX(el, ratio) {
    if (el) el.style.transform = `scaleX(${clamp01(ratio).toFixed(4)})`;
  }

  function initHeroSync() {
    const stage = byId("hero-stage");
    const deskVideo = byId("hero-video");
    const iosVideo = byId("ios-video");
    const deskStream = byId("desk-stream");
    const iosStream = byId("ios-stream");
    const deskWords = byId("desk-words");
    const blocker = byId("hero-blocker");
    const blockerCaption = byId("hero-blocker-caption");
    const iosBlocker = byId("ios-blocker");
    const iosBlockerText = byId("ios-blocker-text");
    const iosInspectorBody = byId("ios-inspector-body");
    const tabsWrap = byId("story-tabs");
    if (!deskStream || !iosStream || !deskWords) return;

    const tabs = tabsWrap ? Array.from(tabsWrap.querySelectorAll(".story-tab")) : [];

    const demo = {
      act: 1,
      actElapsed: 0,
      autoAdvance: true,
      time: 0,
      activeIdx: -1,
      lastHidden: null,
      lastSpokenIdx: -1,
      lastTimeText: "",
      maskAll: true,
      revealed: new Set(),
      playing: true,
      wordEls: [],
      rafId: null,
      lastFrameTs: 0,
    };

    const isEn = () => document.documentElement.lang === "en";
    const isMasked = (idx) => demo.maskAll && !demo.revealed.has(idx);

    function playSafe(vid) {
      if (!vid || typeof vid.play !== "function") return;
      const p = vid.play();
      if (p && typeof p.catch === "function") p.catch(() => {});
    }
    function pauseSafe(vid) {
      if (vid && typeof vid.pause === "function") vid.pause();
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

    function renderSentenceStructure(force) {
      const s = SENTENCES[demo.activeIdx < 0 ? 0 : demo.activeIdx];
      const hidden = isMasked(s.index);
      if (!force && hidden === demo.lastHidden && demo.wordEls.length) return;
      demo.lastHidden = hidden;

      const rangeEl = byId("desk-range");
      if (rangeEl) rangeEl.innerHTML = `<strong>${s.range}</strong> · ${s.wpm} wpm`;
      const diffEl = byId("desk-diff");
      if (diffEl) diffEl.textContent = s.diff;
      const counterEl = byId("desk-counter");
      if (counterEl) counterEl.textContent = `${s.index + 1}/${SENTENCES.length} · ${s.wpm} wpm`;

      const tokens = s.text.split(" ");
      deskWords.innerHTML = tokens
        .map((tok) => `<span class="w-chip${hidden ? " hidden" : ""}">${tok}</span>`)
        .join("");
      demo.wordEls = deskWords.querySelectorAll ? Array.from(deskWords.querySelectorAll(".w-chip")) : [];
      demo.lastSpokenIdx = -1;

      byId("desk-eye")?.classList.toggle("active", !hidden);
      byId("hero-mask-btn")?.classList.toggle("active", demo.maskAll);
      byId("ios-dock-mask")?.classList.toggle("on", demo.maskAll);

      blocker?.classList.toggle("revealed", !hidden);
      if (blockerCaption) blockerCaption.textContent = s.text;
      iosBlocker?.classList.toggle("revealed", !hidden);
      if (iosBlockerText) {
        iosBlockerText.textContent = hidden ? (isEn() ? "Subtitles hidden" : "字幕已遮挡") : s.text;
      }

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

    function renderPlaybackFrame() {
      const next = sentenceForTime(demo.time);
      const changed = next.index !== demo.activeIdx;
      if (changed) {
        demo.activeIdx = next.index;
        renderStreams();
        renderSentenceStructure(true);
      }

      const s = SENTENCES[demo.activeIdx];
      const hidden = isMasked(s.index);
      const segDur = Math.max(0.2, s.end - s.start);
      const segRatio = clamp01((demo.time - s.start) / segDur);
      setScaleX(byId("desk-hairline"), segRatio);

      // Update word classes in-place (zero innerHTML rebuilds at 60fps)
      if (demo.wordEls.length) {
        const spokenIdx = Math.min(demo.wordEls.length - 1, Math.floor(segRatio * demo.wordEls.length));
        if (spokenIdx !== demo.lastSpokenIdx) {
          demo.lastSpokenIdx = spokenIdx;
          for (let i = 0; i < demo.wordEls.length; i++) {
            const el = demo.wordEls[i];
            el.classList.toggle("spoken-now", demo.playing && i === spokenIdx);
            el.classList.toggle("upcoming", demo.playing && i > spokenIdx && !hidden);
          }
        }
      }

      const pctRatio = clamp01(demo.time / DURATION);
      setScaleX(byId("hero-seek-fill"), pctRatio);
      const knob = byId("hero-seek-knob");
      if (knob) knob.style.left = `${(pctRatio * 100).toFixed(2)}%`;
      setScaleX(byId("ios-progress-fill"), pctRatio);

      const formatted = fmt(demo.time);
      if (formatted !== demo.lastTimeText) {
        demo.lastTimeText = formatted;
        const timeEl = byId("hero-time");
        if (timeEl) timeEl.innerHTML = `${formatted} <span>/ 00:10</span>`;
      }
    }

    function syncPlayButtons() {
      const symbol = `<svg class="i"><use href="/icons.svg#${demo.playing ? "i-pause" : "i-play"}"/></svg>`;
      const playBtn = byId("hero-play");
      const iosPlay = byId("ios-dock-play");
      if (playBtn) playBtn.innerHTML = symbol;
      if (iosPlay) iosPlay.innerHTML = symbol;
    }

    function renderActLabels() {
      const en = isEn();
      const sheetStatus = byId("sheet-status");
      const macSyncLabel = byId("mac-sync-label");
      const lanBadgeText = byId("lan-badge-text");
      const iosNet = byId("ios-net");
      const iosMirrorBadge = byId("ios-mirror-badge");
      const iosMirrorSrc = byId("ios-mirror-src");

      if (demo.act === 3) {
        if (sheetStatus) sheetStatus.textContent = en ? "Waiting for scan" : "等待扫码";
        if (macSyncLabel) macSyncLabel.textContent = en ? "Ready · 1 video (46 MB)" : "已就绪 · 1 个视频 (46 MB)";
        if (lanBadgeText) lanBadgeText.textContent = "Wi-Fi";
        if (iosNet) iosNet.textContent = "Wi-Fi";
        if (iosMirrorBadge) iosMirrorBadge.textContent = "Mirror";
        if (iosMirrorSrc) iosMirrorSrc.textContent = en ? "Pairing…" : "正在配对…";
      } else if (demo.act === 4) {
        if (sheetStatus) sheetStatus.textContent = en ? "Connected · Mirroring" : "已连接 · 镜像中";
        if (macSyncLabel) macSyncLabel.textContent = en ? "Mirroring to iPhone · 24 MB/s" : "正在镜像到 iPhone · 24 MB/s";
        if (lanBadgeText) lanBadgeText.textContent = "24 MB/s";
        if (iosNet) iosNet.textContent = "Wi-Fi";
        if (iosMirrorBadge) iosMirrorBadge.textContent = "Mirror";
        if (iosMirrorSrc) iosMirrorSrc.textContent = en ? "From MacBook" : "来自 MacBook";
      } else if (demo.act === 5) {
        if (lanBadgeText) lanBadgeText.textContent = en ? "Offline" : "离线";
        if (iosNet) iosNet.textContent = en ? "Offline" : "无网络";
        if (iosMirrorBadge) iosMirrorBadge.textContent = en ? "Offline Ready" : "离线就绪";
        if (iosMirrorSrc) iosMirrorSrc.textContent = en ? "Mirrored · 46 MB" : "已镜像 · 46 MB";
      }
    }

    function renderActProgress(p) {
      // Tab progress bar
      tabs.forEach((tab) => {
        const bar = tab.querySelector?.(".story-tab-bar");
        const isCurrent = Number(tab.dataset.act) === demo.act;
        setScaleX(bar, isCurrent ? p : 0);
      });

      if (demo.act === 1) {
        const vProg = easeOut(p / 0.82);
        const sProg = easeOut((p - 0.16) / 0.72);
        setScaleX(byId("dl-video-bar"), vProg);
        setScaleX(byId("dl-sub-bar"), sProg);
        const vp = byId("dl-video-pct");
        const sp = byId("dl-sub-pct");
        const pill = byId("dl-status-pill");
        if (vp) vp.textContent = `${Math.round(vProg * 100)}%`;
        if (sp) sp.textContent = `${Math.round(sProg * 100)}%`;
        if (pill) pill.textContent = p >= 0.88 ? (isEn() ? "Ready" : "已入库") : (isEn() ? "Downloading" : "下载中");
      } else if (demo.act === 3) {
        setScaleX(byId("mac-sync-bar"), 0);
        const mp = byId("mac-sync-pct");
        if (mp) mp.textContent = "0%";
      } else if (demo.act === 4) {
        const mProg = easeOut(p / 0.88);
        setScaleX(byId("mac-sync-bar"), mProg);
        setScaleX(byId("ios-sync-bar"), mProg);
        const pct = `${Math.round(mProg * 100)}%`;
        const mp = byId("mac-sync-pct");
        const ip = byId("ios-sync-pct");
        if (mp) mp.textContent = pct;
        if (ip) ip.textContent = pct;
      }
    }

    function setAct(nextAct, { manual = false } = {}) {
      demo.act = nextAct;
      demo.actElapsed = 0;
      if (manual) demo.autoAdvance = true;
      if (stage) stage.dataset.act = String(nextAct);

      tabs.forEach((tab) => {
        const on = Number(tab.dataset.act) === nextAct;
        tab.classList.toggle("active", on);
        tab.setAttribute?.("aria-selected", on ? "true" : "false");
      });

      renderActLabels();
      renderActProgress(0);

      if (nextAct === 2) {
        pauseSafe(iosVideo);
        if (demo.playing) playSafe(deskVideo);
      } else if (nextAct === 5) {
        pauseSafe(deskVideo);
        if (iosVideo && Number.isFinite(iosVideo.duration)) {
          try { iosVideo.currentTime = demo.time; } catch (_) {}
        }
        if (demo.playing) playSafe(iosVideo);
      } else {
        pauseSafe(deskVideo);
        pauseSafe(iosVideo);
      }
    }

    function seekTo(sec) {
      demo.time = Math.max(0, Math.min(DURATION - 0.05, sec));
      if (deskVideo && Number.isFinite(deskVideo.duration)) {
        try { deskVideo.currentTime = demo.time; } catch (_) {}
      }
      if (iosVideo && Number.isFinite(iosVideo.duration)) {
        try { iosVideo.currentTime = demo.time; } catch (_) {}
      }
      renderPlaybackFrame();
    }

    function toggleRevealCurrent() {
      const idx = demo.activeIdx < 0 ? 0 : demo.activeIdx;
      if (!demo.maskAll) {
        demo.maskAll = true;
        demo.revealed.clear();
      } else if (demo.revealed.has(idx)) {
        demo.revealed.delete(idx);
      } else {
        demo.revealed.add(idx);
      }
      renderStreams();
      renderSentenceStructure(true);
    }

    function setPlaying(shouldPlay) {
      demo.playing = shouldPlay;
      syncPlayButtons();
      if (demo.act === 2) {
        if (shouldPlay) playSafe(deskVideo);
        else pauseSafe(deskVideo);
      } else if (demo.act === 5) {
        if (shouldPlay) playSafe(iosVideo);
        else pauseSafe(iosVideo);
      }
    }

    function tick(ts) {
      if (!demo.lastFrameTs) demo.lastFrameTs = ts;
      const dt = Math.min(80, Math.max(0, ts - demo.lastFrameTs));
      demo.lastFrameTs = ts;

      if (demo.playing) {
        if (demo.act === 2) {
          if (deskVideo && !deskVideo.paused && Number.isFinite(deskVideo.currentTime)) {
            demo.time = deskVideo.currentTime % DURATION;
          } else {
            demo.time = (demo.time + dt / 1000) % DURATION;
          }
          renderPlaybackFrame();
        } else if (demo.act === 5) {
          if (iosVideo && !iosVideo.paused && Number.isFinite(iosVideo.currentTime)) {
            demo.time = iosVideo.currentTime % DURATION;
          } else {
            demo.time = (demo.time + dt / 1000) % DURATION;
          }
          renderPlaybackFrame();
        }

        if (demo.autoAdvance) {
          const dur = ACT_DURATIONS[demo.act] || 4000;
          demo.actElapsed += dt;
          if (demo.actElapsed >= dur) {
            setAct(demo.act >= 5 ? 1 : demo.act + 1);
          } else {
            renderActProgress(demo.actElapsed / dur);
          }
        }
      }

      if (typeof window.requestAnimationFrame === "function") {
        demo.rafId = window.requestAnimationFrame(tick);
      }
    }

    // Wire events
    tabs.forEach((tab) => {
      tab.addEventListener("click", () => {
        const targetAct = Number(tab.dataset.act);
        if (targetAct >= 1 && targetAct <= 5) {
          demo.playing = true;
          syncPlayButtons();
          setAct(targetAct, { manual: true });
        }
      });
    });

    byId("hero-play")?.addEventListener("click", () => setPlaying(!demo.playing));
    byId("ios-dock-play")?.addEventListener("click", () => setPlaying(!demo.playing));
    byId("hero-prev")?.addEventListener("click", () => {
      const prev = (demo.activeIdx - 1 + SENTENCES.length) % SENTENCES.length;
      seekTo(SENTENCES[prev].start);
    });
    byId("hero-next")?.addEventListener("click", () => {
      const next = (demo.activeIdx + 1) % SENTENCES.length;
      seekTo(SENTENCES[next].start);
    });
    byId("hero-repeat")?.addEventListener("click", () => seekTo(SENTENCES[Math.max(0, demo.activeIdx)].start));
    byId("desk-repeat")?.addEventListener("click", () => seekTo(SENTENCES[Math.max(0, demo.activeIdx)].start));
    byId("desk-eye")?.addEventListener("click", toggleRevealCurrent);
    blocker?.addEventListener("click", toggleRevealCurrent);
    iosBlocker?.addEventListener("click", toggleRevealCurrent);
    deskWords.addEventListener("click", toggleRevealCurrent);
    byId("hero-mask-btn")?.addEventListener("click", () => {
      demo.maskAll = !demo.maskAll;
      demo.revealed.clear();
      renderStreams();
      renderSentenceStructure(true);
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

    // Initial render
    renderPlaybackFrame();
    syncPlayButtons();
    setAct(1);

    const reduced = window.matchMedia?.("(prefers-reduced-motion: reduce)")?.matches;
    if (reduced) {
      demo.playing = false;
      demo.autoAdvance = false;
      syncPlayButtons();
      renderActProgress(1);
    } else if (typeof window.requestAnimationFrame === "function") {
      demo.rafId = window.requestAnimationFrame(tick);
    }

    window.setHeroAct = (act) => setAct(act, { manual: true });
    window.seekHeroDemo = (sec) => seekTo(sec);
    window.refreshHeroSyncLang = () => {
      renderSentenceStructure(true);
      renderActLabels();
    };
  }

  window.initHeroSync = initHeroSync;
  window.EAR_HERO_SENTENCES = SENTENCES;
})();
