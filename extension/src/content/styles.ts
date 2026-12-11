const DARK_THEME_VARS = `
  --pri: #2f7cf6;
  --pri-hover: #256ce0;
  --pri-soft: rgba(47, 124, 246, 0.2);
  --pri-fg: #93c5fd;
  --ready: #2e6f47;
  --ready-soft: rgba(46, 111, 71, 0.22);
  --ready-fg: #86efac;
  --amber: #d99b38;
  --amber-soft: rgba(217, 155, 56, 0.18);
  --amber-fg: #f6c873;
  --danger: #f87171;
  --danger-soft: rgba(248, 113, 113, 0.16);
  --pop-bg: #161618;
  --pop-well: #222226;
  --pop-line: rgba(255, 255, 255, 0.11);
  --pop-hover-line: rgba(255, 255, 255, 0.24);
  --pop-shadow: 0 18px 42px rgba(0, 0, 0, 0.62);
  --fg: #f4f4f6;
  --dim: #a1a1aa;
`;

const LIGHT_THEME_VARS = `
  --pri: #2563eb;
  --pri-hover: #1d4ed8;
  --pri-soft: rgba(37, 99, 235, 0.12);
  --pri-fg: #1d4ed8;
  --ready: #1f6f43;
  --ready-soft: #e9f6ee;
  --ready-fg: #166534;
  --amber: #b45309;
  --amber-soft: #fef3c7;
  --amber-fg: #92400e;
  --danger: #b91c1c;
  --danger-soft: #fee2e2;
  --pop-bg: #ffffff;
  --pop-well: #f4f4f6;
  --pop-line: rgba(15, 23, 42, 0.12);
  --pop-hover-line: rgba(15, 23, 42, 0.26);
  --pop-shadow: 0 14px 36px rgba(15, 23, 42, 0.16), 0 1px 3px rgba(15, 23, 42, 0.08);
  --fg: #18181b;
  --dim: #52525b;
`;

const SHARED_UI_STYLES = `
* { box-sizing: border-box; }

.ear-logo {
  width: 15px;
  height: 15px;
  flex: none;
  display: inline-block;
  vertical-align: middle;
}

.pop-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  font-size: 11.5px;
  color: var(--dim);
}

.pop-head-l {
  display: flex;
  align-items: center;
  gap: 6px;
  min-width: 0;
  white-space: nowrap;
}

.pop-head-title {
  color: var(--fg);
  font-weight: 600;
  white-space: nowrap;
}

.badge-mono {
  font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
  font-size: 10.5px;
  padding: 2px 6px;
  border-radius: 5px;
  background: var(--pop-well);
  color: var(--dim);
  white-space: nowrap;
  font-variant-numeric: tabular-nums;
}

.badge-cli {
  font-size: 10.5px;
  padding: 2px 8px;
  border-radius: 999px;
  background: var(--ready-soft);
  color: var(--ready-fg);
  font-weight: 600;
  white-space: nowrap;
  flex: none;
  font-variant-numeric: tabular-nums;
}

.badge-cli.warn {
  background: var(--amber-soft);
  color: var(--amber-fg);
}

.refresh-btn {
  display: inline-flex;
  align-items: center;
  gap: 3px;
  padding: 2px 7px;
  border-radius: 5px;
  border: 1px solid var(--pop-line);
  background: var(--pop-well);
  color: var(--dim);
  font: inherit;
  font-size: 10.5px;
  font-weight: 500;
  cursor: pointer;
  transition: background 120ms ease, color 120ms ease, border-color 120ms ease;
}

.refresh-btn:hover:not(:disabled) {
  color: var(--fg);
  border-color: var(--accent, #2f7cf6);
}

.refresh-btn:disabled {
  opacity: 0.6;
  cursor: default;
}

.badge-dev {
  font-size: 9.5px;
  font-weight: 700;
  letter-spacing: 0.06em;
  padding: 1.5px 5px;
  border-radius: 4px;
  background: #f59e0b;
  color: #09090b;
  text-transform: uppercase;
  white-space: nowrap;
  flex: none;
  line-height: 1.25;
}

.pop-video {
  display: flex;
  gap: 10px;
  align-items: flex-start;
}

.pop-thumb {
  width: 96px;
  height: 54px;
  border-radius: 7px;
  background: var(--pop-well);
  border: 1px solid var(--pop-line);
  position: relative;
  overflow: hidden;
  flex: none;
}

.pop-thumb img {
  width: 100%;
  height: 100%;
  object-fit: cover;
  display: block;
}

.pop-thumb .dur {
  position: absolute;
  right: 4px;
  bottom: 3px;
  font-family: ui-monospace, monospace;
  font-size: 9.5px;
  font-variant-numeric: tabular-nums;
  padding: 1px 4px;
  border-radius: 3px;
  background: rgba(0, 0, 0, 0.78);
  color: #fff;
}

.pop-vmeta {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.pop-vtitle {
  font-size: 12.5px;
  font-weight: 600;
  line-height: 1.35;
  color: var(--fg);
  display: -webkit-box;
  -webkit-line-clamp: 2;
  -webkit-box-orient: vertical;
  overflow: hidden;
}

.pop-vsub {
  font-size: 11px;
  color: var(--dim);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.pop-sec {
  display: flex;
  flex-direction: column;
  gap: 6px;
  border-top: 1px solid var(--pop-line);
  padding-top: 9px;
}

.pop-label {
  font-size: 11px;
  font-weight: 600;
  color: var(--dim);
  display: flex;
  justify-content: space-between;
  gap: 8px;
}

.pill-row {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}

.opt-pill {
  all: unset;
  cursor: pointer;
  font-size: 11px;
  padding: 4px 9px;
  border-radius: 6px;
  background: var(--pop-well);
  border: 1px solid var(--pop-line);
  color: var(--fg);
  font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
  font-variant-numeric: tabular-nums;
  transition: border-color 120ms ease, background 120ms ease;
}

.opt-pill:hover { border-color: var(--pop-hover-line); }

.opt-pill.sel {
  background: var(--pri-soft);
  border-color: var(--pri);
  color: var(--pri-fg);
  font-weight: 600;
}

.opt-pill .tag {
  font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", system-ui, sans-serif;
  font-size: 9.5px;
  opacity: 0.85;
  margin-left: 4px;
}

.pop-body {
  flex: 1 1 auto;
  min-height: 0;
  overflow-y: auto;
  display: flex;
  flex-direction: column;
  gap: 10px;
  margin: 0 -6px;
  padding: 0 6px;
  scrollbar-width: thin;
}

.pop-head,
.pop-foot { flex: none; }

.pop-foot {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding-top: 4px;
}

.chk-label {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  font-size: 11.5px;
  color: var(--dim);
  cursor: pointer;
  white-space: nowrap;
}

.chk-label input { accent-color: var(--pri); }

.btn-pri, .btn-sec {
  all: unset;
  cursor: pointer;
  height: 30px;
  padding: 0 13px;
  border-radius: 7px;
  font-size: 12px;
  font-weight: 600;
  display: inline-flex;
  align-items: center;
  gap: 5px;
  white-space: nowrap;
  transition: background 120ms ease, border-color 120ms ease;
}

.btn-pri {
  background: var(--pri);
  color: #ffffff;
}

.btn-pri:hover { background: var(--pri-hover); }

.btn-pri .ico-dl {
  width: 15px;
  height: 15px;
  flex: none;
  margin-right: 1px;
}

.btn-sec {
  background: var(--pop-well);
  border: 1px solid var(--pop-line);
  color: var(--fg);
  font-weight: 500;
}

.btn-sec:hover { border-color: var(--pop-hover-line); }

.prog-track {
  height: 6px;
  border-radius: 999px;
  background: var(--pop-well);
  overflow: hidden;
}

.prog-track i {
  display: block;
  height: 100%;
  background: var(--pri);
  border-radius: 999px;
  transition: width 160ms ease;
}

.prog-meta {
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 8px;
  font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
  font-variant-numeric: tabular-nums;
  font-size: 11px;
  color: var(--dim);
  white-space: nowrap;
}

.done-banner {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  padding: 8px 10px;
  border-radius: 8px;
  background: var(--ready-soft);
  color: var(--ready-fg);
  font-size: 11.5px;
  font-weight: 600;
}

.done-banner-text {
  white-space: nowrap;
  flex: none;
}

.done-banner .badge-mono {
  overflow: hidden;
  text-overflow: ellipsis;
  min-width: 0;
}

.err-banner {
  padding: 8px 10px;
  border-radius: 8px;
  background: var(--danger-soft);
  color: var(--danger);
  font-size: 11.5px;
  line-height: 1.45;
}

.cmd-box {
  font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
  font-size: 11.5px;
  padding: 8px 10px;
  border-radius: 7px;
  background: var(--pop-well);
  border: 1px solid var(--pop-line);
  color: var(--fg);
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 8px;
}

.copy-btn {
  all: unset;
  cursor: pointer;
  color: var(--pri-fg);
  font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", system-ui, sans-serif;
  font-size: 11.5px;
  font-weight: 600;
  white-space: nowrap;
}
`;

export const CONTENT_STYLES = `
:host {
  all: initial;
  display: inline-flex;
  align-items: center;
  position: relative;
  margin-left: 6px;
  font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", "Noto Sans SC", system-ui, sans-serif;
  ${DARK_THEME_VARS}
}

:host([data-theme="light"]) {
  ${LIGHT_THEME_VARS}
}

${SHARED_UI_STYLES}

/* Translucent wells so the glass popover shows the video through every layer */
:host {
  --pop-glass: rgba(20, 20, 24, 0.55);
  --pop-glass-line: rgba(255, 255, 255, 0.18);
  --pop-glass-highlight: rgba(255, 255, 255, 0.14);
  --pop-well: rgba(255, 255, 255, 0.08);
}

:host([data-theme="light"]) {
  --pop-glass: rgba(255, 255, 255, 0.62);
  --pop-glass-line: rgba(255, 255, 255, 0.7);
  --pop-glass-highlight: rgba(255, 255, 255, 0.85);
  --pop-well: rgba(15, 23, 42, 0.06);
}

/* Player pill: fixed width across idle / downloading / done, white outline like YouTube's white icons */
.ear-split {
  display: inline-flex;
  align-items: stretch;
  width: 110px;
  height: 28px;
  border-radius: 999px;
  background: rgba(0, 0, 0, 0.32);
  color: #ffffff;
  font-size: 12px;
  font-weight: 600;
  line-height: 1;
  font-variant-numeric: tabular-nums;
  border: 1.5px solid rgba(255, 255, 255, 0.82);
  overflow: hidden;
  white-space: nowrap;
  position: relative;
  user-select: none;
  transition: background 140ms ease, border-color 140ms ease, color 140ms ease;
}

.ear-split:hover {
  background: rgba(255, 255, 255, 0.12);
  border-color: #ffffff;
}

.ear-split.done {
  border-color: rgba(134, 239, 172, 0.9);
  color: #86efac;
}

.ear-split.warn {
  border-color: rgba(253, 200, 90, 0.9);
  color: #fcd34d;
}

.ear-split.downloading {
  border-color: rgba(96, 165, 250, 0.95);
}

.ear-split .prog-fill {
  position: absolute;
  inset: 0;
  width: 0%;
  background: rgba(47, 124, 246, 0.78);
  transition: width 160ms ease;
  z-index: 0;
}

.ear-split button {
  all: unset;
  position: relative;
  z-index: 1;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  color: inherit;
  font: inherit;
}

.ear-split .ear-main-btn {
  flex: 1;
  min-width: 0;
  gap: 5px;
  padding: 0 5px 0 8px;
}

/* Presses always target the button itself, never a child node that may be re-rendered */
.ear-split button * { pointer-events: none; }

.ear-main-btn .ear-logo {
  width: 16px;
  height: 16px;
}

.ear-split .ear-main-btn:hover { background: rgba(255, 255, 255, 0.1); }

.ear-prog-text {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 1px;
  font-variant-numeric: tabular-nums;
  line-height: 1;
}

.ear-prog-pct {
  font-size: 10px;
  font-weight: 700;
}

.ear-prog-speed {
  font-size: 8.5px;
  font-weight: 500;
  opacity: 0.9;
}

.ear-split .ear-arrow-btn {
  width: 26px;
  flex: none;
  border-left: 1.5px solid rgba(255, 255, 255, 0.4);
}

.ear-arrow-btn .ear-chevron {
  width: 16px;
  height: 16px;
  display: block;
  margin: 2px 8px 0 0;
}

.ear-split .ear-arrow-btn:hover,
.ear-split.open .ear-arrow-btn { background: rgba(255, 255, 255, 0.16); }

/* Diagonal amber DEV sash across the top-right corner */
.ear-dev-ribbon {
  position: absolute;
  top: 4px;
  right: -10px;
  width: 38px;
  height: 9px;
  transform: rotate(45deg);
  background: #f59e0b;
  border-top: 1px solid #fde047;
  border-bottom: 1px solid #fde047;
  color: #09090b;
  font-size: 6px;
  font-weight: 800;
  letter-spacing: 0.08em;
  line-height: 7px;
  text-align: center;
  pointer-events: none;
  z-index: 2;
}

/* Upward glass popover anchored above the right-edge split pill */
.ear-pop {
  position: absolute;
  right: 0;
  bottom: 0;
  box-sizing: border-box;
  overflow: hidden;
  width: 380px;
  border-radius: 14px;
  background: var(--pop-glass);
  border: 1px solid var(--pop-glass-line);
  box-shadow: var(--pop-shadow), inset 0 1px 0 var(--pop-glass-highlight);
  -webkit-backdrop-filter: blur(20px) saturate(160%);
  backdrop-filter: blur(20px) saturate(160%);
  padding: 13px 14px;
  display: flex;
  flex-direction: column;
  gap: 10px;
  color: var(--fg);
  z-index: 2147483647;
}

.ear-pop[hidden] { display: none; }
`;

export const POPUP_STYLES = `
:root {
  color-scheme: dark light;
  ${DARK_THEME_VARS}
}

@media (prefers-color-scheme: light) {
  :root {
    ${LIGHT_THEME_VARS}
  }
}

${SHARED_UI_STYLES}

html, body {
  width: 400px;
  min-width: 400px;
  margin: 0;
  padding: 0;
  background: var(--pop-bg);
  color: var(--fg);
  font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", "Noto Sans SC", system-ui, sans-serif;
}

body {
  padding: 14px 16px;
}

#app,
#pop-main,
#pop-extra {
  display: flex;
  flex-direction: column;
  gap: 11px;
  width: 100%;
}

.empty {
  font-size: 12px;
  color: var(--dim);
  line-height: 1.55;
  display: flex;
  flex-direction: column;
  gap: 9px;
}

.empty strong {
  color: var(--fg);
  font-size: 13px;
}

.badge-cli.err {
  background: var(--danger-soft);
  color: var(--danger);
}

.prog-track.done i {
  background: var(--ready);
}

.prog-track.err i {
  background: var(--danger);
}

.task-sec {
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.task-sec.with-divider {
  border-top: 1px solid var(--pop-line);
  padding-top: 10px;
}

.task-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

.task-head-l {
  display: flex;
  align-items: center;
  gap: 6px;
}

.task-head-title {
  font-size: 11.5px;
  font-weight: 600;
  color: var(--dim);
}

.task-clear {
  all: unset;
  cursor: pointer;
  font-size: 11px;
  color: var(--dim);
  transition: color 120ms ease;
}

.task-clear:hover {
  color: var(--fg);
}

.task-list {
  display: flex;
  flex-direction: column;
  gap: 7px;
  max-height: 240px;
  overflow-y: auto;
  scrollbar-width: thin;
}

.task-item {
  position: relative;
  display: flex;
  flex-direction: column;
  gap: 6px;
  padding: 8px 10px;
  border-radius: 8px;
  background: var(--pop-well);
  border: 1px solid var(--pop-line);
  transition: border-color 120ms ease, background 120ms ease;
}

.task-item.is-clickable {
  cursor: pointer;
}

.task-item.is-clickable:hover {
  border-color: var(--pop-hover-line);
}

.task-item.is-current {
  border-color: var(--pri);
  border-left: 3px solid var(--pri);
  background: var(--pri-soft);
  padding-left: 9px;
}

.task-row-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

.task-title-wrap {
  display: flex;
  align-items: center;
  gap: 5px;
  min-width: 0;
  flex: 1;
}

.task-title {
  font-size: 12px;
  font-weight: 600;
  color: var(--fg);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  min-width: 0;
}

.badge-cur {
  flex: none;
  font-size: 9.5px;
  font-weight: 700;
  padding: 1px 5px;
  border-radius: 4px;
  background: var(--pri);
  color: #ffffff;
  line-height: 1.35;
}

.task-meta-l {
  overflow: hidden;
  text-overflow: ellipsis;
  min-width: 0;
}

.pop-info-bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  border-top: 1px solid var(--pop-line);
  padding-top: 8px;
  font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
  font-size: 10.5px;
  font-variant-numeric: tabular-nums;
  color: var(--dim);
}

.info-vers {
  white-space: nowrap;
  flex: none;
}

.info-path {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  min-width: 0;
  opacity: 0.85;
}
`;
