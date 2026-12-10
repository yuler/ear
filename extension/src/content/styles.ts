export const CONTENT_STYLES = `
:host {
  all: initial;
  display: inline-flex;
  align-items: center;
  position: relative;
  margin-left: 6px;
  font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", "Noto Sans SC", system-ui, sans-serif;
  --pri: #2f7cf6;
  --pri-hover: #256ce0;
  --ready: #3f7a52;
  --ready-soft: #14201a;
  --ready-fg: #86b896;
  --amber: #e2a94b;
  --amber-soft: #241d11;
  --danger: #d0806f;
  --pop-bg: #141414;
  --pop-well: #1e1e22;
  --pop-line: #2e2e34;
  --fg: #f5f5f7;
  --dim: #a1a1aa;
}

* { box-sizing: border-box; }

.ear-split {
  display: inline-flex;
  align-items: stretch;
  height: 26px;
  border-radius: 999px;
  background: var(--pri);
  color: #fff;
  font-size: 11.5px;
  font-weight: 600;
  line-height: 1;
  box-shadow: 0 0 0 1.5px rgba(124, 178, 255, 0.42), 0 4px 12px rgba(47, 124, 246, 0.4);
  overflow: hidden;
  white-space: nowrap;
  position: relative;
  user-select: none;
}

.ear-split.done {
  background: var(--ready);
  box-shadow: 0 0 0 1.5px rgba(134, 184, 150, 0.45);
}

.ear-split.warn {
  background: var(--amber);
  color: #111;
  box-shadow: 0 0 0 1.5px rgba(226, 169, 75, 0.45);
}

.ear-split.downloading {
  background: #172540;
  border: 1px solid var(--pri);
}

.ear-split .prog-fill {
  position: absolute;
  inset: 0;
  width: 0%;
  background: var(--pri);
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

.ear-main-btn {
  gap: 4px;
  padding: 0 8px 0 10px;
}

.ear-main-btn:hover { background: rgba(255, 255, 255, 0.12); }

.ear-arrow-btn {
  width: 22px;
  border-left: 1px solid rgba(255, 255, 255, 0.28);
  font-size: 10px;
}

.ear-arrow-btn:hover,
.ear-split.open .ear-arrow-btn { background: rgba(0, 0, 0, 0.22); }

/* Upward Popover anchored above the right-edge split pill */
.ear-pop {
  position: absolute;
  right: 0;
  bottom: 38px;
  width: 348px;
  border-radius: 12px;
  background: var(--pop-bg);
  border: 1px solid var(--pop-line);
  box-shadow: 0 18px 44px rgba(0, 0, 0, 0.65), 0 0 0 1px rgba(47, 124, 246, 0.25);
  padding: 12px 13px;
  display: flex;
  flex-direction: column;
  gap: 10px;
  color: var(--fg);
  z-index: 2147483647;
}

.ear-pop[hidden] { display: none; }

.pop-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 6px;
  font-size: 11px;
  color: var(--dim);
}

.pop-head-l { display: flex; align-items: center; gap: 6px; min-width: 0; }

.badge-mono {
  font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
  font-size: 10px;
  padding: 2px 6px;
  border-radius: 4px;
  background: var(--pop-well);
  color: var(--dim);
}

.badge-cli {
  font-size: 10px;
  padding: 2px 7px;
  border-radius: 999px;
  background: var(--ready-soft);
  color: var(--ready-fg);
  font-weight: 600;
}

.badge-cli.warn { background: var(--amber-soft); color: var(--amber); }

.pop-video { display: flex; gap: 10px; align-items: flex-start; }

.pop-thumb {
  width: 88px;
  height: 50px;
  border-radius: 6px;
  background: #1c2434;
  border: 1px solid var(--pop-line);
  position: relative;
  overflow: hidden;
  flex: none;
}

.pop-thumb img { width: 100%; height: 100%; object-fit: cover; display: block; }
.pop-thumb .dur {
  position: absolute;
  right: 4px;
  bottom: 3px;
  font-family: ui-monospace, monospace;
  font-size: 9.5px;
  padding: 1px 4px;
  border-radius: 3px;
  background: rgba(0, 0, 0, 0.8);
  color: #fff;
}

.pop-vmeta { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 3px; }
.pop-vtitle {
  font-size: 12px;
  font-weight: 600;
  line-height: 1.3;
  display: -webkit-box;
  -webkit-line-clamp: 2;
  -webkit-box-orient: vertical;
  overflow: hidden;
}
.pop-vsub { font-size: 10.5px; color: var(--dim); }

.pop-sec {
  display: flex;
  flex-direction: column;
  gap: 6px;
  border-top: 1px solid var(--pop-line);
  padding-top: 8px;
}

.pop-label {
  font-size: 10.5px;
  font-weight: 600;
  color: var(--dim);
  display: flex;
  justify-content: space-between;
}

.pill-row { display: flex; flex-wrap: wrap; gap: 5px; }

.opt-pill {
  all: unset;
  cursor: pointer;
  font-size: 11px;
  padding: 4px 8px;
  border-radius: 6px;
  background: var(--pop-well);
  border: 1px solid var(--pop-line);
  color: var(--fg);
  font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
}

.opt-pill:hover { border-color: #52525b; }
.opt-pill.sel {
  background: rgba(47, 124, 246, 0.22);
  border-color: var(--pri);
  color: #8cc0ff;
  font-weight: 600;
}

.opt-pill .tag {
  font-family: -apple-system, sans-serif;
  font-size: 9.5px;
  opacity: 0.85;
  margin-left: 4px;
}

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
  font-size: 11px;
  color: var(--dim);
  cursor: pointer;
}

.btn-pri, .btn-sec {
  all: unset;
  cursor: pointer;
  height: 28px;
  padding: 0 12px;
  border-radius: 7px;
  font-size: 11.5px;
  font-weight: 600;
  display: inline-flex;
  align-items: center;
  gap: 5px;
}

.btn-pri { background: var(--pri); color: #fff; box-shadow: 0 0 12px rgba(47, 124, 246, 0.35); }
.btn-pri:hover { background: var(--pri-hover); }
.btn-sec { background: var(--pop-well); border: 1px solid var(--pop-line); color: var(--fg); font-weight: 500; }

.prog-track { height: 6px; border-radius: 999px; background: var(--pop-well); overflow: hidden; }
.prog-track i { display: block; height: 100%; background: var(--pri); border-radius: 999px; transition: width 160ms ease; }
.prog-meta { display: flex; justify-content: space-between; font-family: ui-monospace, monospace; font-size: 10.5px; color: var(--dim); }

.done-banner {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 7px 9px;
  border-radius: 8px;
  background: var(--ready-soft);
  color: var(--ready-fg);
  font-size: 11px;
  font-weight: 600;
}

.err-banner {
  padding: 7px 9px;
  border-radius: 8px;
  background: #241614;
  color: var(--danger);
  font-size: 11px;
}

.cmd-box {
  font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
  font-size: 11px;
  padding: 7px 9px;
  border-radius: 7px;
  background: var(--pop-well);
  border: 1px solid var(--pop-line);
  color: var(--fg);
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.copy-btn {
  all: unset;
  cursor: pointer;
  color: #7cb2ff;
  font-family: -apple-system, sans-serif;
  font-size: 11px;
  font-weight: 600;
}
`;
