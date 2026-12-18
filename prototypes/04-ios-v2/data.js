// PROTOTYPE (throwaway). Mock library shared by every screen in ios-v2.
window.EarData = {
  macs: [
    { id: "mbp", name: "Yule 的 MacBook Pro", host: "192.168.1.20", port: 7300, online: true, done: 6, total: 8 },
    { id: "imac", name: "书房 iMac", host: "192.168.1.31", port: 7300, online: false, done: 2, total: 2 },
  ],
  // status: ready | syncing | queued | away | removed
  // watched: 0..1 study progress, sentence/total for the resume card
  videos: [
    { id: "v1", title: "How to Speak So That People Want to Listen", channel: "TED", dur: "9:58", size: 412, status: "ready", watched: 0.42, sentence: 51, sentences: 120, mac: "mbp", hue: 212, lastOpened: true },
    { id: "v2", title: "The Secret to Sounding Like a Native Speaker", channel: "English with Lucy", dur: "14:21", size: 538, status: "ready", watched: 1, mac: "mbp", hue: 330 },
    { id: "v3", title: "Steve Jobs' 2005 Stanford Commencement Address", channel: "Stanford", dur: "15:04", size: 296, status: "ready", watched: 0.08, mac: "imac", hue: 28 },
    { id: "v4", title: "A Day in the Life of a London Barista", channel: "Vlog", dur: "11:37", size: 344, status: "syncing", progress: 0.63, mac: "mbp", hue: 160 },
    { id: "v5", title: "Why We Procrastinate — Kurzgesagt", channel: "Kurzgesagt", dur: "7:12", size: 188, status: "queued", progress: 0, mac: "mbp", hue: 265 },
    { id: "v6", title: "Ordering Coffee: Real Conversations", channel: "Easy English", dur: "6:45", size: 152, status: "ready", watched: 0, mac: "imac", hue: 48 },
    { id: "v7", title: "Friends S01E01 — Pilot Clip", channel: "Warner", dur: "4:20", size: 96, status: "away", mac: "imac", hue: 0 },
    { id: "v8", title: "BBC 6 Minute English: Sleep", channel: "BBC", dur: "6:02", size: 120, status: "removed", mac: "mbp", hue: 190 },
  ],
};

window.EarFmt = {
  size(mb) {
    return mb >= 1024 ? (mb / 1024).toFixed(1) + " GB" : mb + " MB";
  },
  // Gradient "thumbnail" art so the prototype needs no network.
  art(v) {
    const h = v.hue;
    return `background:linear-gradient(135deg,hsl(${h} 62% 46%),hsl(${(h + 40) % 360} 58% 26%));`;
  },
  macName(id) {
    const m = window.EarData.macs.find((x) => x.id === id);
    return m ? m.name.replace(/ 的 /, "·") : "";
  },
  readyBytes() {
    return window.EarData.videos.filter((v) => v.status === "ready").reduce((s, v) => s + v.size, 0);
  },
  readyCount() {
    return window.EarData.videos.filter((v) => v.status === "ready").length;
  },
};
