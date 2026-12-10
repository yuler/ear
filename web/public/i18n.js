/* web/public/i18n.js — Concise English translations (Chinese is default in HTML) */
const I18N = {
  en: {
    nav_philosophy: "Philosophy",
    nav_download: "Download",
    nav_faq: "FAQ",

    hero_title: 'Turn off subtitles. <span class="grad-text">Hear English.</span>',
    hero_alt_ios: "iPhone (TestFlight)",
    hero_alt_other: "Other platforms",

    ui_back: "Back",
    ui_click_reveal: "Click to reveal",
    ui_mask_on: "Blind Mask",
    ui_masked_short: "Subtitles hidden",

    act_1: "Download",
    act_2: "Blind Study",
    act_3: "Scan Pair",
    act_4: "LAN Mirror",
    act_5: "Offline Play",
    act_dl_ing: "Downloading",
    act_dl_video: "Video · 1080p MP4 (46 MB)",
    act_dl_sub: "Subtitles · EN segmented",
    act_settings_title: "Settings",
    act_sheet_title: "Phone Mirror · LAN",
    act_mirror_srv: "LAN Mirror Server",
    act_mirror_desc: "Scan QR or enter the 4-digit code on the same Wi-Fi to mirror videos & captions.",
    act_sheet_wait: "Waiting for scan",
    act_sheet_code: "4-digit one-time pair code",
    act_paired_head: "Paired devices",
    act_sheet_ready: "Scan the QR code above with iPhone",
    ios_badge_mirror: "Mirror",
    ios_src_mac: "From MacBook",
    ios_scan_title: "Scan Desktop QR",
    ios_scan_sub: "Read-only mirror · No account",
    ios_sync_title: "Mirroring…",
    ios_sync_meta: "Video + Captions · 46 MB",
    ios_sync_sub: "Zero cloud · Direct LAN",

    why_kicker: "Subtitles are crutches",
    why_sub: "Hide the text. Tap any masked word to peek, or listen first.",
    stmt_listen: "Listen (5s)",
    stmt_reveal: "Reveal sentence",

    p1_title: "Understand first, speak later",
    p1_desc: "Abundant comprehensible input is the only real shortcut.",
    p2_title: "Your library stays yours",
    p2_desc: "Local-first. No accounts, zero cloud uploads.",
    p3_title: "Study on desktop, immerse on iPhone",
    p3_desc: "Desktop imports and drills; Ear Mirror just plays.",

    dl_title: 'Start now. <span class="grad-text">Learn by ear.</span>',
    install_title: "Install with one command",
    install_copy: "Copy",
    install_copied: "Copied",
    install_note: "Installs Ear Desktop and the ear CLI together. No admin rights needed.",
    ext_title: "Browser Extension",
    ext_sub: "Download directly from the YouTube player bar into your local Ear library via Ear CLI",
    ext_note: "Requires ear CLI. Auto-detects Chrome / Edge / Brave / Firefox, downloads the unpacked extension, and registers the host.",
    ext_guide_summary: "3-step setup guide & manual .zip links",
    ext_guide_steps:
      "<li>Run <code>ear extension install</code> in your terminal to download, unpack, and register the native host</li>" +
      "<li>Open your browser extensions page (Chrome / Edge / Brave: <code>chrome://extensions</code> → Developer Mode → Load unpacked; Firefox: <code>about:debugging#/runtime/this-firefox</code> → Load Temporary Add-on → <code>manifest.json</code>) and pick the printed folder</li>" +
      "<li>Open any YouTube video and click <code>⬇ Ear</code> on the player bar to quick-download or choose quality/subtitles</li>",
    ext_fallback_label: "Manual .zip download:",

    faq_title: "FAQ",
    faq_1_q: "How do Ear and Ear Mirror work together?",
    faq_1_a: "Ear Desktop manages your library and blind-listening drills; Ear Mirror syncs videos and captions to iPhone for offline commutes.",
    faq_2_q: "Do I need an account or cloud storage?",
    faq_2_a: "No. Everything stays on your devices and syncs directly over local Wi-Fi.",
    faq_3_q: "What languages and media are supported?",
    faq_3_a: "YouTube links or local audio/video with subtitles. Discover is graded by CEFR (English) and JLPT (Japanese).",
    faq_4_q: "Is Ear free and open source?",
    faq_4_a: "Yes — free and MIT-licensed on GitHub.",

    footer_copy: "Ear · Free & Open Source (MIT)",
  },
};
if (typeof window !== "undefined") window.I18N = I18N;
