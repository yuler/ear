/* Variant A: Linear Narrative Flow (Hero Dual-Device Stage -> 4-Step Loop -> Player -> Mirror -> Philosophy/FAQ -> Download). */
window.EAR_VARIANT_A = {
  shortLabel: '方案 A · 线性叙事流',
  title: '方案 A · 线性叙事流（Linear Narrative Flow）',
  summary: '自上而下完整讲清「电脑导入精听 → 局域网镜像 → 手机 Ear Mirror 通勤听」单主线闭环，理解成本最低、叙事最稳。',
  flow: 'NAV → [01 Hero + 双端舞台] → [02 四步闭环] → [03 播放器/字幕体验] → [04 Ear Mirror 专章] → [05 理念 & FAQ] → [06 双端下载] → FOOTER',
  render() {
    return `
      <!-- NAV -->
      <div class="blk blk-nav solid wf-nav">
        <div class="blk-head">
          <span class="blk-tag">NAV</span>
          <strong class="blk-title">Brand: Ear</strong>
        </div>
        <div class="wf-nav-links">
          <span class="pill">闭环流程</span>
          <span class="pill">播放器</span>
          <span class="pill">Ear Mirror</span>
          <span class="pill">理念与 FAQ</span>
          <span class="pill">下载</span>
        </div>
        <div class="pill-row">
          <span class="pill">EN / 中</span>
          <span class="pill fill"><span>获取双端</span></span>
        </div>
      </div>

      <!-- 01 HERO + DUAL-DEVICE STAGE -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">01 / HERO &amp; DUAL-DEVICE STAGE</span>
          <span class="sec-note">首屏居中主张 + 桌面端与 Ear Mirror 并置的完整闭环舞台</span>
        </div>

        <div class="blk blk-hero a-hero-head">
          <span class="blk-tag">HERO CLAIM</span>
          <h2 class="blk-title">主标题占位：本地优先的听力输入闭环（桌面精听 + 手机 Ear Mirror 通勤听）</h2>
          <p class="blk-note">副标题占位：一句话交代「电脑导入任意音视频素材、遮字幕刻意练习，并自动镜像到手机通勤离线听」。</p>
          <div class="skel">
            <div class="bar lg w85"></div>
            <div class="bar w55"></div>
          </div>
          <div class="pill-row">
            <span class="pill fill"><span>主 CTA：下载 Ear 桌面端</span></span>
            <span class="pill">次 CTA：了解 Ear Mirror</span>
            <span class="pill">GitHub 开源</span>
          </div>
        </div>

        <div class="device-stage">
          <div class="blk blk-desktop device-desktop">
            <div class="blk-head">
              <span class="blk-tag">EAR DESKTOP</span>
              <span class="blk-tag">主库 · 导入 · 精听</span>
            </div>
            <p class="blk-note">桌面端主窗口抽象占位：左侧素材库/导入入口，右侧播放器与字幕遮蔽区。</p>
            <div class="video-box">[ Desktop App 窗口视觉占位 ]</div>
            <div class="skel">
              <div class="bar w70"></div>
              <div class="bar sm w40"></div>
            </div>
          </div>

          <div class="blk blk-sync sync-bridge">
            <span class="blk-tag">LAN SYNC</span>
            <div class="sync-arrow">⇄</div>
            <p class="blk-note">同 Wi-Fi 自动镜像<br/>免云端 · 断点续传</p>
          </div>

          <div class="blk blk-mirror device-phone">
            <div class="blk-head">
              <span class="blk-tag">EAR MIRROR</span>
            </div>
            <p class="blk-note">手机端抽象占位：纯镜像播放器，离线字幕播放。</p>
            <div class="video-box">[ Mobile Player 占位 ]</div>
            <div class="skel">
              <div class="bar w85"></div>
              <div class="bar sm w55"></div>
            </div>
          </div>
        </div>
      </section>

      <!-- 02 CORE LOOP -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">02 / FOUR-STEP LISTENING LOOP</span>
          <span class="sec-note">弱化「下载器」定位，把入口泛化为「导入素材 → 精听 → 镜像 → 通勤」四步闭环</span>
        </div>
        <div class="a-loop-grid">
          <div class="blk blk-desktop">
            <span class="blk-tag">STEP 01</span>
            <h3 class="blk-title">导入素材（Desktop）</h3>
            <p class="blk-note">本地视频/音频导入、链接解析、自动字幕切句占位。</p>
            <div class="skel"><div class="bar w85"></div><div class="bar sm w70"></div></div>
          </div>
          <div class="blk blk-player">
            <span class="blk-tag">STEP 02</span>
            <h3 class="blk-title">桌面精听（Studio）</h3>
            <p class="blk-note">盲听遮蔽、按需偷看、难句单环刻意训练占位。</p>
            <div class="skel"><div class="bar w85"></div><div class="bar sm w70"></div></div>
          </div>
          <div class="blk blk-sync">
            <span class="blk-tag">STEP 03</span>
            <h3 class="blk-title">局域网镜像（Sync）</h3>
            <p class="blk-note">扫码配对一次，回到同一 Wi-Fi 自动把媒体库镜像到手机。</p>
            <div class="skel"><div class="bar w85"></div><div class="bar sm w70"></div></div>
          </div>
          <div class="blk blk-mirror">
            <span class="blk-tag">STEP 04</span>
            <h3 class="blk-title">通勤离线听（Mirror）</h3>
            <p class="blk-note">路上打开 Ear Mirror 直接离线播放，字幕随听随看。</p>
            <div class="skel"><div class="bar w85"></div><div class="bar sm w70"></div></div>
          </div>
        </div>
      </section>

      <!-- 03 INTERACTIVE PLAYER & SUBTITLE -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">03 / PLAYER &amp; SUBTITLE INTERACTION</span>
          <span class="sec-note">交互式体验占位区：让访客直观感受「遮字幕 / 偷看 / 单句循环」的差异</span>
        </div>
        <div class="a-player-shell">
          <div class="blk blk-player solid">
            <div class="blk-head">
              <span class="blk-tag">INTERACTIVE STAGE</span>
              <span class="blk-tag">桌面 / 手机统一播放理念</span>
            </div>
            <div class="video-box">[ 视频画面 + 波形 / 进度条交互占位 ]</div>
            <div class="sub-mask-box">字幕遮蔽占位区：•••• •••• ••••••（悬停/按键揭示原文）</div>
            <div class="pill-row">
              <span class="pill">Space 播放</span>
              <span class="pill">R 偷看字幕</span>
              <span class="pill">A-B 单句循环</span>
              <span class="pill">0.8x / 1.0x</span>
            </div>
          </div>

          <div class="blk blk-surface">
            <span class="blk-tag">MODE SWITCHER</span>
            <h3 class="blk-title">播放机制拆解占位</h3>
            <p class="blk-note">右侧配合 3 个可点击卡片，切换左侧交互演示的不同状态。</p>
            <div class="mini-list">
              <div class="mini-row"><strong>01 · 盲听遮蔽</strong><span>默认隐藏字幕</span></div>
              <div class="mini-row"><strong>02 · 按需揭晓</strong><span>卡住再看一眼</span></div>
              <div class="mini-row"><strong>03 · 难句循环</strong><span>单句切片反复磨</span></div>
            </div>
          </div>
        </div>
      </section>

      <!-- 04 EAR MIRROR SPOTLIGHT -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">04 / EAR MIRROR SPOTLIGHT</span>
          <span class="sec-note">单独澄清手机端新命名「Ear Mirror」的克制边界与未来扩展性</span>
        </div>
        <div class="a-mirror-split">
          <div class="blk blk-mirror">
            <div class="blk-head">
              <span class="blk-tag">WHY "MIRROR"</span>
              <span class="blk-tag">纯镜像播放器</span>
            </div>
            <h3 class="blk-title">手机端不做下载与管理，只做纯净的镜像播放器</h3>
            <p class="blk-note">强调边界：下载与导入交给电脑（及未来可扩展的其他镜像源），手机端专注通勤离线播放与字幕查看。</p>
            <div class="mini-list">
              <div class="mini-row"><strong>定位纯粹</strong><span>无下载负担，打开即听</span></div>
              <div class="mini-row"><strong>多机汇聚</strong><span>家里 + 公司电脑合为一个库</span></div>
              <div class="mini-row"><strong>可扩展源</strong><span>预留未来接入更多镜像来源</span></div>
            </div>
          </div>

          <div class="blk blk-sync">
            <span class="blk-tag">MIRROR TOPOLOGY</span>
            <h3 class="blk-title">镜像拓扑抽象示意占位</h3>
            <p class="blk-note">用抽象节点图展示「多台 Desktop / 未来源 → LAN → Ear Mirror」。</p>
            <div class="mini-list">
              <div class="mini-row"><span>[ 来源 A：家里电脑 ]</span><span>──▶</span></div>
              <div class="mini-row"><span>[ 来源 B：公司电脑 ]</span><span>──▶  <strong>Ear Mirror</strong></span></div>
              <div class="mini-row"><span>[ 未来扩展源占位 ]</span><span>──▶</span></div>
            </div>
          </div>
        </div>
      </section>

      <!-- 05 PHILOSOPHY & FAQ -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">05 / PHILOSOPHY &amp; FAQ</span>
          <span class="sec-note">精简版理念（可理解输入 + 本地优先）与高频疑问解答</span>
        </div>
        <div class="a-theory-grid">
          <div class="blk blk-theory">
            <span class="blk-tag">PHILOSOPHY</span>
            <h3 class="blk-title">为什么这样设计（2~3 条核心原则占位）</h3>
            <p class="blk-note">去说教化：精炼讲清「可理解输入」「先听后看字幕」「100% 本地优先无云端锁定」。</p>
            <div class="skel">
              <div class="bar w85"></div>
              <div class="bar w70"></div>
              <div class="bar sm w55"></div>
            </div>
          </div>
          <div class="blk blk-surface">
            <span class="blk-tag">FAQ ACCORDION</span>
            <h3 class="blk-title">常见问题折叠列表占位</h3>
            <div class="mini-list">
              <div class="mini-row"><span>Q1 · Ear 和 Ear Mirror 是什么关系？</span><span>▾</span></div>
              <div class="mini-row"><span>Q2 · 支持哪些素材导入方式？</span><span>▾</span></div>
              <div class="mini-row"><span>Q3 · 数据存在哪里？需要账号吗？</span><span>▾</span></div>
            </div>
          </div>
        </div>
      </section>

      <!-- 06 DUAL DOWNLOAD -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">06 / DUAL-PLATFORM DOWNLOAD</span>
          <span class="sec-note">清晰区分主端（Ear Desktop）与配套镜像端（Ear Mirror）的获取入口</span>
        </div>
        <div class="a-dl-grid">
          <div class="blk blk-dl">
            <div class="blk-head">
              <span class="blk-tag">EAR DESKTOP</span>
              <span class="blk-tag">开源免费 · 本地优先</span>
            </div>
            <h3 class="blk-title">获取 Ear 桌面端</h3>
            <p class="blk-note">macOS / Windows / Linux 下载卡片占位 + GitHub Releases 入口。</p>
            <div class="pill-row">
              <span class="pill fill"><span>macOS</span></span>
              <span class="pill">Windows</span>
              <span class="pill">Linux</span>
            </div>
          </div>

          <div class="blk blk-mirror">
            <div class="blk-head">
              <span class="blk-tag">EAR MIRROR</span>
              <span class="blk-tag">iOS 配套镜像端</span>
            </div>
            <h3 class="blk-title">获取 Ear Mirror 手机端</h3>
            <p class="blk-note">TestFlight / App Store 按钮 + 扫码直达占位。</p>
            <div class="pill-row">
              <span class="pill fill"><span>Join TestFlight</span></span>
              <span class="pill">App Store (占位)</span>
            </div>
          </div>
        </div>
      </section>

      <!-- FOOTER -->
      <div class="blk blk-nav wf-footer">
        <span class="blk-tag">FOOTER</span>
        <span class="blk-note">Ear + Ear Mirror · MIT Open Source · GitHub / Releases</span>
      </div>
    `;
  },
};
