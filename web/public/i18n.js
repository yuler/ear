/* web/public/i18n.js — Concise English translations (Chinese is default in HTML) */
const I18N = {
  en: {
    nav_features: "Features",
    nav_philosophy: "Philosophy",
    nav_download: "Download",
    nav_faq: "FAQ",

    hero_title: 'Turn off subtitles. <em>Hear English.</em>',
    hero_sub: "Practice sentence by sentence on desktop without subtitle crutches, then auto-mirror over Wi-Fi to iPhone for offline commute listening.",
    hero_mirror_btn: "Ear Mirror for iPhone ↗",

    ui_back: "Back",
    ui_click_reveal: "Click to reveal",
    ui_mask_on: "Blind Mask",
    ui_masked_short: "Subtitles hidden",
    ui_download: "↓ Download ↵",
    ui_drag_blocker: "Drag to cover captions",
    ui_pair_code: "Pair code",
    ui_offline_ready: "Offline · 46 MB",

    why_title: "Subtitles are crutches. Watching with them is reading.",
    why_sub: "Your eyes always outrun your ears. Hide the text so your ears actually engage.",

    f1_title: "Find input at your level",
    f1_desc: "Filter curated videos by CEFR and JLPT so every session stays comprehensible.",
    f2_title: "Paste a link, ready in seconds",
    f2_desc: "Auto-detects YouTube links from your clipboard, picks quality and captions, and downloads locally.",
    f3_title: "Block hardcoded subtitles too",
    f3_desc: "Drag a live frosted mosaic over burned-in captions and click only when you get stuck.",
    f4_title: "Drill only what you miss",
    f4_desc: "Auto-segmented sentences with one-key repeat, word-by-word peek, and sentence pause.",
    f5_title: "Scan once, listen offline",
    f5_desc: "Direct LAN mirroring over the same Wi-Fi brings your library to iPhone with zero cloud.",

    phil_title: "Three things we believe",
    p1_title: "Understand first, speak later",
    p1_desc: "Abundant comprehensible input is the only real shortcut to fluency.",
    p2_title: "Your library stays yours",
    p2_desc: "Local-first. No accounts, no sign-ups, zero cloud uploads.",
    p3_title: "Study on Mac, immerse on iPhone",
    p3_desc: "Desktop handles importing and drilling; Ear Mirror just opens and plays.",

    dl_title: "Start listening in three steps",
    s1_t: "Install Desktop",
    s1_d: "Available for macOS, Windows, and Linux",
    s2_t: "Paste a link or browse",
    s2_d: "Downloads video and splits captions locally",
    s3_t: "Scan to pair iPhone",
    s3_d: "Auto-mirrors over Wi-Fi for offline commutes",
    dl_ios_meta: "Free on TestFlight",

    faq_title: "FAQ",
    faq_1_q: "How do Ear and Ear Mirror work together?",
    faq_1_a: "Ear Desktop manages your local library and blind-listening drills; Ear Mirror syncs those videos and captions to iPhone for offline commutes.",
    faq_2_q: "Do I need an account or cloud storage?",
    faq_2_a: "No. Everything stays on your devices and syncs directly over your local Wi-Fi network.",
    faq_3_q: "What languages and media are supported?",
    faq_3_a: "Import YouTube links or local audio/video with subtitles. Built-in Discover is graded by CEFR (English) and JLPT (Japanese).",
    faq_4_q: "Is Ear free and open source?",
    faq_4_a: "Yes — completely free and open source under the MIT License on GitHub.",

    footer_copy: "Ear · Free & Open Source (MIT)",
  },
};
if (typeof window !== "undefined") window.I18N = I18N;
