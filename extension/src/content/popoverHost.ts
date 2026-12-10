import { CONTENT_STYLES } from "./styles";

const POP_HOST_ID = "ear-yt-popover";
const GAP_PX = 8;

/**
 * The popover lives directly under the player root (`.html5-video-player`), not inside
 * `.ytp-chrome-bottom`, so YouTube's progress bar and seek tooltip can't stack above it.
 * The host is a zero-size anchor at the button's top-right; the popover grows up-left from it.
 */
export function createPopoverHost() {
  const host = document.createElement("div");
  host.id = POP_HOST_ID;
  host.style.cssText = "position:absolute;width:0;height:0;margin:0;z-index:2147483647;display:block;";
  const root = host.attachShadow({ mode: "open" });

  const style = document.createElement("style");
  style.textContent = CONTENT_STYLES;
  root.appendChild(style);

  const popEl = document.createElement("div");
  popEl.className = "ear-pop";
  popEl.hidden = true;
  popEl.addEventListener("click", (e) => e.stopPropagation());
  root.appendChild(popEl);

  let player: HTMLElement | null = null;
  let anchor: HTMLElement | null = null;
  const resizeObserver = new ResizeObserver(() => position());

  function position() {
    if (!player || !anchor || popEl.hidden) return;
    const p = player.getBoundingClientRect();
    const a = anchor.getBoundingClientRect();
    const top = a.top - p.top - GAP_PX;
    host.style.left = `${a.right - p.left}px`;
    host.style.top = `${top}px`;
    popEl.style.maxHeight = `${Math.max(120, top - GAP_PX)}px`;
  }

  return {
    host,
    popEl,
    contains: (path: EventTarget[]) => path.includes(host),
    /** Keep the host under the current player; YouTube may swap the player element. */
    attach(nextPlayer: HTMLElement, nextAnchor: HTMLElement) {
      anchor = nextAnchor;
      if (player !== nextPlayer || !nextPlayer.contains(host)) {
        if (player) resizeObserver.unobserve(player);
        document.getElementById(POP_HOST_ID)?.remove();
        player = nextPlayer;
        player.appendChild(host);
        resizeObserver.observe(player);
      }
      position();
    },
    setTheme(theme: string) {
      host.setAttribute("data-theme", theme);
    },
    position,
    detach() {
      if (player) resizeObserver.unobserve(player);
      host.remove();
      player = null;
      anchor = null;
    },
  };
}
