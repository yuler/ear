/* Variant B: Bento Modular Grid (Compact Hero -> 12-Col Bento Capability Matrix -> Philosophy/FAQ -> Symmetric Download). */
window.EAR_VARIANT_B = {
  shortLabel: '方案 B · Bento 网格',
  title: '方案 B · 现代 Bento 模块化网格（Bento Modular Grid）',
  summary: '首屏紧凑直给，中段用大小错落的 Bento 卡片矩阵一屏扫完「播放器、Ear Mirror、素材导入、局域网镜像、可扩展源」全部卖点，现代工具感强。',
  flow: 'NAV → [01 紧凑首屏双栏] → [02 Bento 核心能力矩阵] → [03 四步闭环条] → [04 理念 & FAQ] → [05 对称双端下载] → FOOTER',
  render() {
    return `
      <!-- NAV -->
      <div class="blk blk-nav solid wf-nav">
        <div class="blk-head">
          <span class="blk-tag">NAV</span>
          <strong class="blk-title">Ear</strong>
        </div>
        <div class="wf-nav-links">
          <span class="pill">特性总览</span>
          <span class="pill">Ear Mirror</span>
          <span class="pill">理念</span>
          <span class="pill">FAQ</span>
        </div>
        <div class="pill-row">
          <span class="pill">EN / 中</span>
          <span class="pill fill"><span>下载</span></span>
        </div>
      </div>

      <!-- 01 COMPACT HERO -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">01 / COMPACT SPLIT HERO</span>
          <span class="sec-note">左文右图紧凑首屏：快速建立「Desktop + Mirror」双端认知，不占用过多滚屏高度</span>
        </div>
        <div class="b-hero-bar">
          <div class="blk blk-hero">
            <span class="blk-tag">VALUE PROPOSITION</span>
            <h2 class="blk-title">核心主张占位：电脑导入精听，手机 Ear Mirror 离线通勤</h2>
            <p class="blk-note">简短 2 行定位说明：聚焦可理解输入、本地优先、双端无缝衔接。</p>
            <div class="skel">
              <div class="bar lg w85"></div>
              <div class="bar w70"></div>
            </div>
            <div class="pill-row">
              <span class="pill fill"><span>下载 Ear 桌面端</span></span>
              <span class="pill">获取 Ear Mirror</span>
            </div>
          </div>

          <div class="blk blk-surface">
            <div class="blk-head">
              <span class="blk-tag">DUAL-DEVICE PREVIEW</span>
              <span class="blk-tag">Desktop ⇄ Mirror</span>
            </div>
            <div class="video-box">[ 桌面窗口 + 悬浮手机叠层视觉占位 ]</div>
            <p class="blk-note">用一张叠层视觉把两端的画面关系浓缩在首屏右侧。</p>
          </div>
        </div>
      </section>

      <!-- 02 BENTO MATRIX -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">02 / BENTO CAPABILITY MATRIX</span>
          <span class="sec-note">12 栏模块化网格：按视觉权重排布「播放器体验」「Ear Mirror」「素材导入」「局域网同步」</span>
        </div>

        <div class="b-bento-main">
          <!-- Row 1: Player (7) + Ear Mirror Phone (5) -->
          <div class="blk blk-player solid span-7">
            <div class="blk-head">
              <span class="blk-tag">BENTO · PLAYER &amp; SUBTITLES</span>
              <span class="blk-tag">交互占位</span>
            </div>
            <h3 class="blk-title">盲听遮蔽 · 按需偷看 · 单句循环播放器</h3>
            <p class="blk-note">最大权重卡片：放置可交互或动态演示的字幕遮蔽与循环播放区。</p>
            <div class="video-box">[ 播放器交互演示占位 ]</div>
            <div class="sub-mask-box">•••• •••••• ••••  (Hover / 按 R 揭晓字幕)</div>
          </div>

          <div class="blk blk-mirror span-5">
            <div class="blk-head">
              <span class="blk-tag">BENTO · EAR MIRROR</span>
              <span class="blk-tag">手机端</span>
            </div>
            <h3 class="blk-title">Ear Mirror：纯净通勤镜像播放器</h3>
            <p class="blk-note">只做离线播放与字幕查看，不带下载与管理负担，专为地铁/通勤场景设计。</p>
            <div class="video-box">[ 手机竖屏播放器骨架占位 ]</div>
            <div class="pill-row">
              <span class="pill">离线播放</span>
              <span class="pill">字幕对照</span>
              <span class="pill">极简列表</span>
            </div>
          </div>

          <!-- Row 2: Import (4) + LAN Sync (4) + Extensible Sources (4) -->
          <div class="blk blk-desktop span-4">
            <span class="blk-tag">BENTO · IMPORT</span>
            <h3 class="blk-title">桌面端自由导入素材</h3>
            <p class="blk-note">不止于下载：支持导入本地视频/音频与字幕，或粘贴链接解析，统一沉淀到桌面媒体库。</p>
            <div class="skel"><div class="bar w85"></div><div class="bar sm w55"></div></div>
          </div>

          <div class="blk blk-sync span-4">
            <span class="blk-tag">BENTO · LAN MIRROR</span>
            <h3 class="blk-title">同 Wi-Fi 自动镜像</h3>
            <p class="blk-note">扫码配对一次即可；支持家里与公司多台电脑自动汇聚，断点续传、零云端流量。</p>
            <div class="skel"><div class="bar w85"></div><div class="bar sm w55"></div></div>
          </div>

          <div class="blk blk-mirror span-4">
            <span class="blk-tag">BENTO · EXTENSIBLE</span>
            <h3 class="blk-title">面向未来的镜像架构</h3>
            <p class="blk-note">Ear Mirror 抽象为「镜像终端」，当下镜像 Ear Desktop，未来可扩展接入更多素材源。</p>
            <div class="skel"><div class="bar w85"></div><div class="bar sm w55"></div></div>
          </div>

          <!-- Row 3: Compact 4-step workflow bar (12) -->
          <div class="blk blk-surface span-12">
            <div class="blk-head">
              <span class="blk-tag">WORKFLOW RIBBON</span>
              <span class="blk-note">一条横向闭环带，串联上方 Bento 卡片的先后顺序</span>
            </div>
            <div class="b-sub-grid">
              <div class="mini-row"><strong>01 导入桌面库</strong><span>本地文件 / 链接</span></div>
              <div class="mini-row"><strong>02 精听 &amp; 镜像</strong><span>盲听训练 + LAN 同步</span></div>
              <div class="mini-row"><strong>03 通勤离线听</strong><span>Ear Mirror 随身听</span></div>
            </div>
          </div>
        </div>
      </section>

      <!-- 03 PHILOSOPHY & FAQ -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">03 / PHILOSOPHY &amp; FAQ</span>
          <span class="sec-note">三张精炼原则卡 + 下方折叠 FAQ，保持 Bento 节奏一致</span>
        </div>
        <div class="b-sub-grid">
          <div class="blk blk-theory">
            <span class="blk-tag">PRINCIPLE 01</span>
            <h3 class="blk-title">可理解输入（i+1）</h3>
            <p class="blk-note">用耳朵而非眼睛建立语言反射占位。</p>
          </div>
          <div class="blk blk-theory">
            <span class="blk-tag">PRINCIPLE 02</span>
            <h3 class="blk-title">100% 本地优先</h3>
            <p class="blk-note">无账号、无云端锁定，文件完全归你所有。</p>
          </div>
          <div class="blk blk-theory">
            <span class="blk-tag">PRINCIPLE 03</span>
            <h3 class="blk-title">双端各司其职</h3>
            <p class="blk-note">电脑重整理与精听，手机重通勤与轻播。</p>
          </div>
        </div>

        <div class="blk blk-surface">
          <span class="blk-tag">FAQ LIST</span>
          <div class="mini-list">
            <div class="mini-row"><span>Q1 · 为什么手机端叫 Ear Mirror？</span><span>▾</span></div>
            <div class="mini-row"><span>Q2 · 没有网络时手机能听吗？</span><span>▾</span></div>
            <div class="mini-row"><span>Q3 · 支持导入自己已有的本地视频吗？</span><span>▾</span></div>
          </div>
        </div>
      </section>

      <!-- 04 SYMMETRIC DOWNLOAD -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">04 / SYMMETRIC DOWNLOAD DOCK</span>
          <span class="sec-note">左右等权双端下载卡：桌面客户端 + Ear Mirror 移动端</span>
        </div>
        <div class="b-dl-strip">
          <div class="blk blk-dl">
            <span class="blk-tag">EAR DESKTOP</span>
            <h3 class="blk-title">桌面端（主库与精听）</h3>
            <p class="blk-note">macOS / Windows / Linux 快捷下载按钮组。</p>
            <div class="pill-row">
              <span class="pill fill"><span>macOS</span></span>
              <span class="pill">Windows</span>
              <span class="pill">Linux</span>
            </div>
          </div>
          <div class="blk blk-mirror">
            <span class="blk-tag">EAR MIRROR</span>
            <h3 class="blk-title">手机端（通勤镜像播放器）</h3>
            <p class="blk-note">iOS TestFlight / App Store 入口与二维码占位。</p>
            <div class="pill-row">
              <span class="pill fill"><span>TestFlight</span></span>
              <span class="pill">App Store</span>
              <span class="pill">扫码安装</span>
            </div>
          </div>
        </div>
      </section>

      <!-- FOOTER -->
      <div class="blk blk-nav wf-footer">
        <span class="blk-tag">FOOTER</span>
        <span class="blk-note">Ear + Ear Mirror · Open Source (MIT)</span>
      </div>
    `;
  },
};
