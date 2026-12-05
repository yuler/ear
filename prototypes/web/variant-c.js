/* Variant C: Editorial Split Storyboard (Asymmetric Hero -> Alternating Storyboard Chapters -> FAQ -> 3-Col Acquisition). */
window.EAR_VARIANT_C = {
  shortLabel: '方案 C · 编辑分镜',
  title: '方案 C · 编辑杂志 / 沉浸分镜式（Editorial Split Storyboard）',
  summary: '大留白 + 左右交替分镜（每屏只讲一个核心场景），节奏克制高级，适合强调产品哲学与「桌面 → Mirror」的场景切换感。',
  flow: 'NAV → [01 非对称首屏] → [02 分镜一：桌面导入] → [03 分镜二：遮字幕精听] → [04 分镜三：Ear Mirror 镜像] → [05 理念 & FAQ] → [06 获取区] → FOOTER',
  render() {
    return `
      <!-- NAV -->
      <div class="blk blk-nav solid wf-nav">
        <div class="blk-head">
          <span class="blk-tag">NAV</span>
          <strong class="blk-title">Ear · Mirror</strong>
        </div>
        <div class="wf-nav-links">
          <span class="pill">01 导入</span>
          <span class="pill">02 精听</span>
          <span class="pill">03 镜像</span>
          <span class="pill">04 理念</span>
        </div>
        <div class="pill-row">
          <span class="pill">EN / 中</span>
          <span class="pill fill"><span>获取应用</span></span>
        </div>
      </div>

      <!-- 01 EDITORIAL ASYMMETRIC HERO -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">01 / EDITORIAL HERO</span>
          <span class="sec-note">左侧克制宣言 + 右侧纵深分镜卡：一眼看懂「桌上准备、路上收听」的生活场景</span>
        </div>
        <div class="blk blk-surface c-hero">
          <div class="c-chapter-copy" style="padding: 6px 0;">
            <span class="blk-tag" style="align-self:flex-start;">THESIS</span>
            <h2 class="blk-title">宣言式大标题占位：把你的视频变成可理解的耳朵输入</h2>
            <p class="blk-note">简短编辑体导语：在电脑上导入并精听，用 Ear Mirror 把声音带进通勤路。</p>
            <div class="skel">
              <div class="bar lg w100"></div>
              <div class="bar w70"></div>
            </div>
            <div class="pill-row">
              <span class="pill fill"><span>下载 Ear</span></span>
              <span class="pill">了解 Ear Mirror</span>
            </div>
          </div>

          <div class="c-mini-stack">
            <div class="blk blk-desktop">
              <span class="blk-tag">SCENE A · AT DESK</span>
              <p class="blk-note">书桌场景占位：Ear 桌面端导入素材、盲听精炼。</p>
              <div class="bar w70"></div>
            </div>
            <div class="blk blk-sync" style="padding: 10px 14px;">
              <div class="blk-head">
                <span class="blk-tag">LAN MIRROR</span>
                <span class="blk-note">↓ 自动局域网镜像，无云端中转</span>
              </div>
            </div>
            <div class="blk blk-mirror">
              <span class="blk-tag">SCENE B · ON COMMUTE</span>
              <p class="blk-note">通勤场景占位：Ear Mirror 手机端离线播放、随时看字幕。</p>
              <div class="bar w70"></div>
            </div>
          </div>
        </div>
      </section>

      <!-- 02 CHAPTER 01: DESKTOP IMPORT -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">02 / CHAPTER 01 · IMPORT ON DESKTOP</span>
          <span class="sec-note">分镜一（左文右图）：讲清桌面端是素材入口与媒体库中心，不局限于下载</span>
        </div>
        <div class="c-chapter">
          <div class="blk blk-surface c-chapter-copy">
            <span class="blk-tag" style="align-self:flex-start;">CHAPTER 01</span>
            <h3 class="blk-title">把想听的内容，收进你自己的本地媒体库</h3>
            <p class="blk-note">支持本地视频/音频导入、外部链接解析与字幕切片，一切留在你自己的硬盘里。</p>
            <div class="skel"><div class="bar w85"></div><div class="bar sm w55"></div></div>
          </div>
          <div class="blk blk-desktop c-chapter-visual">
            <span class="blk-tag">VISUAL · DESKTOP LIBRARY &amp; IMPORT</span>
            <div class="video-box">[ 拖入本地视频 / 粘贴链接 → 本地媒体库卡片占位 ]</div>
            <div class="pill-row">
              <span class="pill">本地视频导入</span>
              <span class="pill">链接解析</span>
              <span class="pill">自动切句</span>
            </div>
          </div>
        </div>
      </section>

      <!-- 03 CHAPTER 02: BLIND PLAYER -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">03 / CHAPTER 02 · SUBTITLE-FREE PRACTICE</span>
          <span class="sec-note">分镜二（左图右文交替）：聚焦核心播放与字幕遮蔽体验</span>
        </div>
        <div class="c-chapter flip">
          <div class="blk blk-player solid c-chapter-visual">
            <span class="blk-tag">VISUAL · INTERACTIVE PLAYER</span>
            <div class="video-box">[ 沉浸式播放器 + 波形 / 句子轨道占位 ]</div>
            <div class="sub-mask-box">遮蔽字幕占位：•••• •••• ••••••（随时偷看 / 单句循环）</div>
          </div>
          <div class="blk blk-surface c-chapter-copy">
            <span class="blk-tag" style="align-self:flex-start;">CHAPTER 02</span>
            <h3 class="blk-title">遮掉字幕拐杖，只练听不懂的那几句</h3>
            <p class="blk-note">默认盲听、按键偷看、难句无缝单环，桌面端快捷键与手机端手势一脉相承。</p>
            <div class="skel"><div class="bar w85"></div><div class="bar sm w70"></div></div>
          </div>
        </div>
      </section>

      <!-- 04 CHAPTER 03: EAR MIRROR -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">04 / CHAPTER 03 · EAR MIRROR</span>
          <span class="sec-note">分镜三（左文右图）：专章立住「Ear Mirror」的新名字与纯镜像心智</span>
        </div>
        <div class="c-chapter">
          <div class="blk blk-surface c-chapter-copy">
            <span class="blk-tag" style="align-self:flex-start;">CHAPTER 03 · EAR MIRROR</span>
            <h3 class="blk-title">Ear Mirror：你的随身镜像播放器</h3>
            <p class="blk-note">手机端不做下载，只把电脑上的库镜像到掌心——通勤离线听、随时看字幕，未来也支持镜像更多来源。</p>
            <div class="mini-list">
              <div class="mini-row"><span>纯镜像 · 零冗余功能</span><span>✓</span></div>
              <div class="mini-row"><span>同 Wi-Fi 自动后台同步</span><span>✓</span></div>
              <div class="mini-row"><span>可扩展至其他镜像源</span><span>✓</span></div>
            </div>
          </div>
          <div class="blk blk-mirror c-chapter-visual">
            <div class="blk-head">
              <span class="blk-tag">VISUAL · MIRROR EXPERIENCE</span>
              <span class="blk-tag">PC → Phone</span>
            </div>
            <div class="video-box">[ 局域网配对状态条 + 手机离线播放列表占位 ]</div>
            <div class="pill-row">
              <span class="pill">扫码配对</span>
              <span class="pill">多电脑汇聚</span>
              <span class="pill">离线播放</span>
            </div>
          </div>
        </div>
      </section>

      <!-- 05 PHILOSOPHY & FAQ -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">05 / NOTES ON PHILOSOPHY &amp; FAQ</span>
          <span class="sec-note">编辑式收尾：左侧简短理念注记，右侧精简 QA</span>
        </div>
        <div class="a-theory-grid">
          <div class="blk blk-theory">
            <span class="blk-tag">PHILOSOPHY NOTE</span>
            <h3 class="blk-title">可理解输入 · 本地优先</h3>
            <p class="blk-note">不堆砌大段科普，用 1 段核心观点 + 引用金句点题。</p>
            <div class="skel"><div class="bar w85"></div><div class="bar sm w70"></div></div>
          </div>
          <div class="blk blk-surface">
            <span class="blk-tag">QUICK FAQ</span>
            <div class="mini-list">
              <div class="mini-row"><span>Ear 与 Ear Mirror 的分工？</span><span>▾</span></div>
              <div class="mini-row"><span>需要注册或付费云盘吗？</span><span>▾</span></div>
              <div class="mini-row"><span>支持哪些系统与平台？</span><span>▾</span></div>
            </div>
          </div>
        </div>
      </section>

      <!-- 06 ACQUISITION BAND -->
      <section class="sec-wrap">
        <div class="sec-label">
          <span class="sec-idx">06 / GET EAR &amp; EAR MIRROR</span>
          <span class="sec-note">三列行动带：桌面端、Ear Mirror 手机端、开源源码</span>
        </div>
        <div class="c-dl-band">
          <div class="blk blk-dl">
            <span class="blk-tag">01 · DESKTOP</span>
            <h3 class="blk-title">Ear 桌面客户端</h3>
            <p class="blk-note">macOS / Windows / Linux</p>
            <span class="pill fill" style="align-self:flex-start;"><span>下载桌面端</span></span>
          </div>
          <div class="blk blk-mirror">
            <span class="blk-tag">02 · MOBILE</span>
            <h3 class="blk-title">Ear Mirror</h3>
            <p class="blk-note">iOS TestFlight / App Store</p>
            <span class="pill fill" style="align-self:flex-start;"><span>加入 TestFlight</span></span>
          </div>
          <div class="blk blk-nav">
            <span class="blk-tag">03 · OPEN SOURCE</span>
            <h3 class="blk-title">GitHub 源码</h3>
            <p class="blk-note">MIT 开源 · 本地构建</p>
            <span class="pill" style="align-self:flex-start;">查看仓库 ↗</span>
          </div>
        </div>
      </section>

      <!-- FOOTER -->
      <div class="blk blk-nav wf-footer">
        <span class="blk-tag">FOOTER</span>
        <span class="blk-note">Ear + Ear Mirror · Comprehensible Input · MIT</span>
      </div>
    `;
  },
};
