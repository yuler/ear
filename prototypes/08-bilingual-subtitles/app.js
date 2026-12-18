const SENTENCES = [
  {
    index: 0,
    start: "00:04",
    end: "00:08",
    wpm: 142,
    diff: "i-1",
    en: "How do you explain when things don't go as we assume?",
    zh: "当事情没有按照我们的设想发展时，你要怎么解释？",
  },
  {
    index: 1,
    start: "00:08",
    end: "00:12",
    wpm: 164,
    diff: "i+1",
    en: "Or better, how do you explain when others are able to achieve things that seem to defy all of the assumptions?",
    zh: "或者更进一步，当别人做到那些看似违背所有常理的事情时，你又该如何解释？",
  },
  {
    index: 2,
    start: "00:12",
    end: "00:16",
    wpm: 158,
    diff: "i+1",
    en: "For example: Why is Apple so innovative? Year after year, they are more innovative than all their competition.",
    zh: "举个例子：为什么苹果如此富有创新力？年复一年，他们总是比所有竞争对手更具创新精神。",
  },
  {
    index: 3,
    start: "00:16",
    end: "00:21",
    wpm: 171,
    diff: "i+1",
    en: "And yet, they're just a computer company. They're just like everyone else.",
    zh: "可说到底，他们也只是一家电脑公司，和其他所有人一样。",
  },
  {
    index: 4,
    start: "00:21",
    end: "00:26",
    wpm: 186,
    diff: "Hard",
    en: "They have the same access to the same talent, the same agencies, the same consultants, the same media.",
    zh: "他们能接触到同样的人才、同样的代理商、同样的顾问和同样的媒体。",
  },
  {
    index: 5,
    start: "00:26",
    end: "00:31",
    wpm: 150,
    diff: "i+1",
    en: "Then why is it that they seem to have something different?",
    zh: "那为什么他们看起来就是有些与众不同呢？",
  },
];

const state = {
  activeIndex: 2,
  bilingual: true,
  maskAll: false,
  revealed: new Set(),
  selectedWord: null,
  density: "default",
  size: "md",
  dark: false,
};

function isMasked(index) {
  return state.maskAll && !state.revealed.has(index);
}

function renderStream(containerId) {
  const el = document.getElementById(containerId);
  el.innerHTML = SENTENCES.map((s) => {
    const active = s.index === state.activeIndex;
    const masked = isMasked(s.index);
    return `
      <div class="s-row ${active ? "active" : ""} ${masked ? "masked" : ""}" data-idx="${s.index}">
        <div class="s-bar"></div>
        <div class="s-time">${s.start}</div>
        <div class="s-text-wrap">
          <div class="s-lines">
            <div class="s-pri">${s.en}</div>
            <div class="s-sec">${s.zh}</div>
          </div>
          <div class="s-mask" aria-hidden="true">
            <div class="mask-bar w1"></div>
            <div class="mask-bar w2"></div>
          </div>
        </div>
      </div>
    `;
  }).join("");

  el.querySelectorAll(".s-row").forEach((row) => {
    row.addEventListener("click", () => {
      const idx = Number(row.dataset.idx);
      if (state.maskAll && idx === state.activeIndex) {
        if (state.revealed.has(idx)) state.revealed.delete(idx);
        else state.revealed.add(idx);
      } else {
        state.activeIndex = idx;
        state.selectedWord = null;
      }
      renderAll();
    });
  });
}

function renderDesktopInspector() {
  const s = SENTENCES[state.activeIndex];
  const masked = isMasked(s.index);
  const tokens = s.en.split(" ");
  const spokenCutoff = Math.floor(tokens.length * 0.55);

  const el = document.getElementById("desktop-inspector");
  const wordHtml = tokens
    .map((tok, i) => {
      const clean = tok.replace(/[.,!?;:]+$/, "");
      const isSelected = state.selectedWord === `${s.index}:${i}`;
      const cls = [
        "w-tok",
        i < spokenCutoff ? "spoken" : "",
        isSelected ? "selected" : "",
      ]
        .filter(Boolean)
        .join(" ");
      return `<span class="${cls}" data-wi="${i}" data-clean="${clean}">${tok}</span>`;
    })
    .join("");

  const selectedLabel = state.selectedWord
    ? tokens[Number(state.selectedWord.split(":")[1])]?.replace(/[.,!?;:]+$/, "")
    : null;

  el.innerHTML = `
    <div class="callout-strip ${selectedLabel ? "word-mode" : ""}">
      <div class="callout-left">
        ${
          selectedLabel
            ? `<strong>${selectedLabel}</strong><span>已选中单词 · 点击取消</span>`
            : `<strong>${s.start} – ${s.end}</strong><span>·</span><span>${s.wpm} wpm</span><span class="diff-tag">${s.diff}</span>`
        }
      </div>
      <span>${s.index + 1} / ${SENTENCES.length}</span>
    </div>

    <div class="progress-track"><div class="progress-fill"></div></div>

    <div class="inspector-card ${masked ? "masked" : ""}">
      <div class="word-flow">${wordHtml}</div>
      <div class="insp-sec">${s.zh}</div>
      <div class="insp-mask-cta">
        <button type="button" class="reveal-btn" id="insp-reveal-btn">点击揭开当前句（双语）</button>
      </div>
    </div>

    <input class="insp-note" type="text" placeholder="记录这句的生词或地道表达..." />

    <div class="insp-actions">
      <div class="insp-btn-group">
        <button type="button" class="insp-btn" id="btn-prev">上一句</button>
        <button type="button" class="insp-btn" id="btn-next">下一句</button>
      </div>
      <div class="insp-btn-group">
        <button type="button" class="insp-btn">复读</button>
        <button type="button" class="insp-btn">复制</button>
      </div>
    </div>
  `;

  el.querySelectorAll(".w-tok").forEach((node) => {
    node.addEventListener("click", () => {
      const key = `${s.index}:${node.dataset.wi}`;
      state.selectedWord = state.selectedWord === key ? null : key;
      renderDesktopInspector();
    });
  });

  const rev = document.getElementById("insp-reveal-btn");
  if (rev) {
    rev.addEventListener("click", () => {
      state.revealed.add(s.index);
      renderAll();
    });
  }
  document.getElementById("btn-prev").addEventListener("click", () => {
    state.activeIndex = Math.max(0, state.activeIndex - 1);
    state.selectedWord = null;
    renderAll();
  });
  document.getElementById("btn-next").addEventListener("click", () => {
    state.activeIndex = Math.min(SENTENCES.length - 1, state.activeIndex + 1);
    state.selectedWord = null;
    renderAll();
  });
}

function renderIosInspectorAndCC() {
  const s = SENTENCES[state.activeIndex];
  const masked = isMasked(s.index);

  const iosInsp = document.getElementById("ios-inspector");
  iosInsp.classList.toggle("masked", masked);
  iosInsp.innerHTML = `
    <div class="ios-insp-pri">${s.en}</div>
    <div class="ios-insp-sec">${s.zh}</div>
  `;

  document.getElementById("cc-primary").textContent = s.en;
  document.getElementById("cc-secondary").textContent = s.zh;
  document.getElementById("ls-mode-badge").textContent = state.bilingual
    ? "CC 双语"
    : "CC 仅主语";
}

function syncChrome() {
  document.body.classList.toggle("dark", state.dark);
  document.body.classList.toggle("light", !state.dark);
  document.body.classList.toggle("only-primary", !state.bilingual);
  document.body.classList.remove("density-compact", "density-default", "density-relaxed");
  document.body.classList.add(`density-${state.density}`);
  document.body.classList.remove("size-sm", "size-md", "size-lg");
  document.body.classList.add(`size-${state.size}`);

  document.querySelectorAll('[data-control="bilingual"] .seg-btn').forEach((b) => {
    b.classList.toggle("active", (b.dataset.val === "dual") === state.bilingual);
  });
  document.querySelectorAll('[data-control="density"] .seg-btn').forEach((b) => {
    b.classList.toggle("active", b.dataset.val === state.density);
  });
  document.querySelectorAll('[data-control="size"] .seg-btn').forEach((b) => {
    b.classList.toggle("active", b.dataset.val === state.size);
  });

  const maskBtn = document.getElementById("btn-mask");
  maskBtn.classList.toggle("active", state.maskAll);

  const themeBtn = document.getElementById("btn-theme");
  themeBtn.innerHTML = `${state.dark ? "浅色模式" : "深色模式"} <kbd>T</kbd>`;

  const winBi = document.getElementById("win-bilingual-btn");
  winBi.textContent = state.bilingual ? "双语" : "仅主语";
  winBi.classList.toggle("active", state.bilingual);

  const winMask = document.getElementById("win-mask-btn");
  winMask.classList.toggle("active", state.maskAll);

  const iosBi = document.getElementById("ios-bilingual-btn");
  iosBi.textContent = state.bilingual ? "双语" : "仅主语";
  iosBi.classList.toggle("active", state.bilingual);

  const iosMask = document.getElementById("ios-mask-btn");
  iosMask.classList.toggle("active", state.maskAll);
}

function renderAll() {
  syncChrome();
  renderStream("desktop-stream");
  renderStream("ios-stream");
  renderDesktopInspector();
  renderIosInspectorAndCC();
}

/* Wire toolbar & shortcuts */
document.querySelectorAll('[data-control="bilingual"] .seg-btn').forEach((b) => {
  b.addEventListener("click", () => {
    state.bilingual = b.dataset.val === "dual";
    renderAll();
  });
});
document.querySelectorAll('[data-control="density"] .seg-btn').forEach((b) => {
  b.addEventListener("click", () => {
    state.density = b.dataset.val;
    renderAll();
  });
});
document.querySelectorAll('[data-control="size"] .seg-btn').forEach((b) => {
  b.addEventListener("click", () => {
    state.size = b.dataset.val;
    renderAll();
  });
});

function toggleMask() {
  state.maskAll = !state.maskAll;
  state.revealed.clear();
  renderAll();
}
function toggleBilingual() {
  state.bilingual = !state.bilingual;
  renderAll();
}
function toggleTheme() {
  state.dark = !state.dark;
  renderAll();
}

document.getElementById("btn-mask").addEventListener("click", toggleMask);
document.getElementById("btn-theme").addEventListener("click", toggleTheme);
document.getElementById("win-bilingual-btn").addEventListener("click", toggleBilingual);
document.getElementById("win-mask-btn").addEventListener("click", toggleMask);
document.getElementById("ios-bilingual-btn").addEventListener("click", toggleBilingual);
document.getElementById("ios-mask-btn").addEventListener("click", toggleMask);

/* Download card pill interactions */
["dl-quality", "dl-primary"].forEach((id) => {
  const group = document.getElementById(id);
  group.querySelectorAll(".pill:not(.pill-more)").forEach((p) => {
    p.addEventListener("click", () => {
      group.querySelectorAll(".pill").forEach((x) => x.classList.remove("active"));
      p.classList.add("active");
    });
  });
});

const SEC_HINTS = {
  "zh-manual": "已按母语偏好自动匹配人工轨道",
  "zh-tlang": "视频无中文轨道时，自动使用 YouTube 机翻（tlang=zh-Hans）补齐",
  none: "本次仅下载主字幕（单语模式）",
};
const secGroup = document.getElementById("dl-secondary");
secGroup.querySelectorAll(".pill-sec").forEach((p) => {
  p.addEventListener("click", () => {
    secGroup.querySelectorAll(".pill-sec").forEach((x) => x.classList.remove("active"));
    p.classList.add("active");
    document.getElementById("dl-sec-hint").textContent = SEC_HINTS[p.dataset.sec] || "";
  });
});

/* Draggable CC bubble inside landscape stage */
const ccBubble = document.getElementById("cc-bubble");
const lsStage = document.getElementById("landscape-stage");
let dragState = null;

ccBubble.addEventListener("pointerdown", (e) => {
  const stageRect = lsStage.getBoundingClientRect();
  const bubbleRect = ccBubble.getBoundingClientRect();
  dragState = {
    offsetX: e.clientX - (bubbleRect.left + bubbleRect.width / 2),
    offsetY: e.clientY - (bubbleRect.top + bubbleRect.height / 2),
    stageRect,
    halfW: bubbleRect.width / 2,
    halfH: bubbleRect.height / 2,
  };
  ccBubble.setPointerCapture(e.pointerId);
});

ccBubble.addEventListener("pointermove", (e) => {
  if (!dragState) return;
  const { stageRect, offsetX, offsetY, halfW, halfH } = dragState;
  const cx = Math.min(
    stageRect.width - halfW - 16,
    Math.max(halfW + 16, e.clientX - stageRect.left - offsetX),
  );
  const cy = Math.min(
    stageRect.height - halfH - 36,
    Math.max(halfH + 40, e.clientY - stageRect.top - offsetY),
  );
  ccBubble.style.left = `${cx}px`;
  ccBubble.style.top = `${cy}px`;
  ccBubble.style.bottom = "auto";
  ccBubble.style.transform = "translate(-50%, -50%)";
});

ccBubble.addEventListener("pointerup", () => {
  dragState = null;
});

window.addEventListener("keydown", (e) => {
  if (e.target.tagName === "INPUT" || e.target.tagName === "TEXTAREA") return;
  const k = e.key.toLowerCase();
  if (k === "m") toggleMask();
  if (k === "b") toggleBilingual();
  if (k === "t") toggleTheme();
});

renderAll();
