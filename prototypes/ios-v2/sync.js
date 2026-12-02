// PROTOTYPE (throwaway). "正在同步" block above the Library, modeled on desktop/ui/ActiveDownloadRow.tsx:
// grayscale thumbnail base, color revealed left→right with a glowing frontier line, % chip, telemetry, bar.
(() => {
  const F = window.EarFmt;
  const SPEED = 4.8; // MB/s, mock LAN speed

  // Thumbnail with color reveal over a grayscale base. p = 0..1.
  function revealThumb(v, cls) {
    const pct = Math.round((v.progress || 0) * 100);
    const queued = v.status === "queued";
    return `<div class="thumb reveal ${cls}">
        <div class="rv-base" style="${F.art(v)}"></div>
        <div class="rv-color" style="${F.art(v)}-webkit-mask-image:linear-gradient(to right,#000 ${pct}%,transparent ${pct}%);mask-image:linear-gradient(to right,#000 ${pct}%,transparent ${pct}%)"></div>
        ${pct > 0 && pct < 100 ? `<div class="rv-line" style="left:${pct}%"></div>` : ""}
        <div class="rv-badge ${queued ? "idle" : ""}">${queued ? "…" : '<span class="spin white"></span>'}</div>
        <span class="rv-pct">${pct}%</span>
      </div>`;
  }

  function telemetry(v) {
    if (v.status === "queued") return `排队中 · ${F.size(v.size)}`;
    const done = Math.round(v.size * v.progress);
    const eta = Math.max(1, Math.round((v.size - done) / SPEED));
    return `${done} / ${F.size(v.size)} · ${SPEED} MB/s · 约 ${eta} 秒`;
  }

  function row(v) {
    const pct = Math.round((v.progress || 0) * 100);
    return `<div class="sync-row" data-id="${v.id}">
        ${revealThumb(v, "t-sync")}
        <div class="row-body">
          <div class="row-title one">${v.title}</div>
          <div class="sync-tel"><b>${pct}%</b><span>${telemetry(v)}</span></div>
          <div class="bar"><span style="width:${Math.max(2, pct)}%"></span></div>
        </div>
      </div>`;
  }

  function section(list) {
    if (!list.length) return "";
    const left = list.reduce((s, v) => s + v.size * (1 - (v.progress || 0)), 0);
    const eta = Math.max(1, Math.round(left / SPEED));
    const etaText = eta >= 60 ? `约 ${Math.ceil(eta / 60)} 分钟` : `约 ${eta} 秒`;
    return `<div class="sec-h"><span class="sec-t">正在同步</span><span class="sec-m">${list.length} · ${SPEED} MB/s · ${etaText}</span>
        <span class="sec-src">${F.macName("mbp")}</span></div>
      <div class="sync-box">${list.map(row).join("")}</div>`;
  }

  // Advance progress; returns ids that just finished.
  function tick(videos, dt) {
    const finished = [];
    const active = videos.find((v) => v.status === "syncing");
    if (!active) {
      const next = videos.find((v) => v.status === "queued");
      if (next) next.status = "syncing";
      return finished;
    }
    active.progress = Math.min(1, active.progress + (SPEED * dt) / active.size);
    if (active.progress >= 1) {
      active.status = "ready";
      active.watched = 0;
      active.landed = true;
      finished.push(active.id);
      const next = videos.find((v) => v.status === "queued");
      if (next) next.status = "syncing";
    }
    return finished;
  }

  // Update rows in place so entry animations and spinners don't restart every tick.
  function update(slot, list) {
    const ids = list.map((v) => v.id + ":" + v.status).join(",");
    if (slot.dataset.ids !== ids) {
      const prev = new Set((slot.dataset.ids || "").split(",").map((x) => x.split(":")[0]));
      slot.dataset.ids = ids;
      slot.innerHTML = section(list);
      slot.querySelectorAll(".sync-row").forEach((r) => prev.has(r.dataset.id) && r.classList.add("stay"));
      return;
    }
    list.forEach((v) => {
      const el = slot.querySelector(`[data-id="${v.id}"]`);
      const pct = Math.round((v.progress || 0) * 100);
      const mask = `linear-gradient(to right,#000 ${pct}%,transparent ${pct}%)`;
      const color = el.querySelector(".rv-color");
      color.style.webkitMaskImage = mask;
      color.style.maskImage = mask;
      const line = el.querySelector(".rv-line");
      if (line) line.style.left = pct + "%";
      el.querySelector(".rv-pct").textContent = pct + "%";
      el.querySelector(".sync-tel").innerHTML = `<b>${pct}%</b><span>${telemetry(v)}</span>`;
      el.querySelector(".bar span").style.width = Math.max(2, pct) + "%";
    });
    const left = list.reduce((s, v) => s + v.size * (1 - (v.progress || 0)), 0);
    const eta = Math.max(1, Math.round(left / SPEED));
    slot.querySelector(".sec-m").textContent = `${list.length} · ${SPEED} MB/s · ${eta >= 60 ? `约 ${Math.ceil(eta / 60)} 分钟` : `约 ${eta} 秒`}`;
  }

  window.EarSync = { section, update, tick, revealThumb };
})();
