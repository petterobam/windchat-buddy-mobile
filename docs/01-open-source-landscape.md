# 01. DeepSeek Harness 移动端开源生态

> 统计快照：2026-12-01，Asia/Shanghai
> 统计口径：GitHub REST API 的 `stargazers_count`、`forks_count`、`open_issues_count`、`pushed_at`、`license`，以及各仓库 README/Release/源码中的能力声明
> 说明：Star、下载量与近期提交只能说明关注度和维护活跃度，不等于安全性、兼容性或商业可用性

## 1. 官方 DSH 是否提供移动客户端？

截至本次调研，没有发现 DeepSeek Harness 官方仓库提供第一方 Android/iOS App。官方主要运行形态仍是：

- Web UI：`dsh web`，默认监听 `127.0.0.1:3080`；
- Desktop：官方 Desktop 或社区桌面壳；
- Headless/CLI；
- 通过插件扩展出的 TUI、Web 和其他界面。

官方仓库 [`deepseek-ai/deepseek-harness`](https://github.com/deepseek-ai/deepseek-harness) 的 README、CLI reference、Web bundle 文档和 Release 中没有移动客户端下载入口。内核升级到 `0.2.2-rc.5` 后，Web bundle 已允许绑定一个具体的本机 IP，并支持 `--tls-cert`/`--tls-key`、`--public-url` 和 `--trusted-host`；仍拒绝 `0.0.0.0` 等通配符地址。官方新增了 API Peer（`/connect`）、`api-remote-access` 和实验性 Liveshare，但这些是远程访问基础件，不是现成移动 App。

这并不表示“没有移动方案”。社区已经围绕 DSH 的插件机制、Web carrier 和 Typert Remote 协议做出多个可运行项目。

### 1.1 内核升级后可直接利用的官方能力

| 能力 | 当前事实 | 对移动端的含义 |
| --- | --- | --- |
| 具体 IP + TLS | `dsh web --host <本机IP> --tls-cert/--tls-key` | 局域网可以用受信 HTTPS 暴露给 iOS/Android，但仍需要认证和设备授权 |
| `--public-url` / `--trusted-host` | 支持前缀剥离反向代理和受信 authority | 企业反向代理/Tailscale/网关可以使用官方 Host/Origin fence |
| API Peer | `GET /connect?token=...` 换取 API Cookie 和 owner Peer | 可作为 API 客户端引导方式，但 launch token 不适合作为长期手机凭证 |
| `api-remote-access` | principal/resource/action 的 Host 端 RBAC 与 Client 访问快照 | 可用于 share-viewer/guest 模式；owner-device 仍需 Host 插件认证并处理审批限制 |
| Session events/state | `events`、`observeEvent`、`observeProjections`、`state`、`observeState`、`wait` | 移动端应使用新的基线/流/等待接口，不再依赖旧 `page` 或自造轮询状态 |
| Liveshare（实验） | 独立 Relay、`view`/`write`、fork 开关、插件方法白名单 | 参考其 Relay/租户/权限设计；未成熟到直接作为移动产品底座 |

## 2. 横向矩阵

下表按“是否适合作为有风 Buddy 的二次开发基础”排序，而不是按 Star 排序。

| 项目 | 最新版本/近期提交 | 许可证 | Star / Fork / Open issues（约） | 平台 | 连接方式 | 与 DSH 的关系 | 对本项目的价值 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| [liguobao/ds-harness-remote](https://github.com/liguobao/ds-harness-remote) | `v0.6.8`（最新 tag）；开发基线 `0.2.3-alpha.3` | MIT | 3,863 / 276 / 29（2026-11-27 快照） | Android（React Native/Expo）、Web、HarmonyOS、iOS TestFlight；PC 浏览器扩展 | 登录 Remote 服务后，LAN → WebRTC P2P → TURN → Relay；Host 出站，无需公网端口 | 官方 Typert Remote/Gateway；原生客户端直接驱动 Session/Workspace/审批/问题；不改上游 DSH | **首选 DSH 传输与原生客户端基线** |
| [saya-ch/dsh-mobile](https://github.com/saya-ch/dsh-mobile) | 插件 `v0.9.4`（2026-11-30）；Android App `0.8.5` | Apache-2.0 | 1,013 / 79 / 12（2026-11-27 快照） | Android 10+；iPhone/iPad PWA；Windows 预览；浏览器 | 局域网 HTTPS 网关、Tailscale Funnel、cpolar、cloudflared、自建 FRP、反向代理、iroh（实验） | 独立 DSH 插件 + 移动网页/Android WebView；不修改 DSH 源码；有设备配对、二维码、移动适配、Web Push | **首选 PWA/WebView、配对和推送参考** |
| [zexadev/dsh-tether](https://github.com/zexadev/dsh-tether) | `v0.1.36`（2026-11-30）；iOS 仍为测试版 | MIT | 106 / 13 / 6（2026-11-27 快照） | Android；iOS 未签名测试版；Android 可本地运行 DSH | iroh 打洞直连；失败仅 Relay 密文；6 位码配对；无需账号或自建服务器 | 普通 DSH 插件 + Tauri/Rust sidecar；手机本地回环代理加载 DSH Web UI | **P2P/无中心服务器参考；适合隐私优先分支** |
| [ccch1mneyyy/dsh-Go](https://github.com/ccch1mneyyy/dsh-Go) | `v1.6.1`（2026-12-01） | AGPL-3.0 | 33,018 / 1,596 / 1,032（2026-11-27 快照） | Android 8+、iOS 未签名/开发中、HarmonyOS 开发中 | 手机本地 DSH 引擎，或连接电脑/服务器的 DSH Remote；附带桌宠、语音、通知等 | 大型 Flutter 应用，支持本机引擎和远程访问；大量业务与原生代码 | **产品/交互参考，不建议作为商业闭源底座** |
| [Blank-not-black/dsh-Remote](https://github.com/Blank-not-black/dsh-Remote) | `v0.9.1`（2026-11-27） | MIT | 91 / 10 / 14（2026-11-27 快照） | Android Capacitor、Browser、Windows/Linux、HarmonyOS 源码 | 局域网 / Tailscale 直连；多服务器选择；Token 鉴权；离线聊天缓存 | 自有网关 + DSH Web UI 移动适配；会话、审批、提问、文件传输 | 轻量自托管参考；成熟度和覆盖不如前两项 |
| [WSK-build/DSHBox](https://github.com/WSK-build/DSHBox) | `v1.5.6`（2026-11-30） | GPL-3.0 | 807 / 49 / 25（2026-12-01 快照） | Android | 本地运行 DSH + 远程操控；自带终端、文件管理器、浏览器、手机操控 | Android 原生容器/DSH 本地环境 + 远程操作 | 本地运行、终端和系统集成参考；GPL，集成约束大 |
| [april-jk/dsh-mobile-plugin](https://github.com/april-jk/dsh-mobile-plugin) | `v0.1.9`，2026-09-04；提交 `489a1a2c` | MIT | 1 / 3 / 5 | Android App（独立项目） | 出站 Relay 配对；二维码/配对密钥 | 小型 DSH Host 插件 + E2EE Relay | 协议极简，适合学习配对与 Relay 边界；维护和覆盖面有限 |
| [xiazhi88/dshgo](https://github.com/xiazhi88/dshgo) | 2026-09-18 后无提交 | MIT | 69 / 6 / 16 | Android App + DSH Web 插件 | 局域网 HTTPS + Tailscale；配对密码、令牌注入、二维码、App 小组件 | 轻量局域网网关 + Android 壳 | 安全闸门、Tailscale 暴露和移动壳参考；项目较旧 |

## 3. 结论分组

### 3.1 适合作为“连接电脑端 DSH”的直接基础

**第一梯队：`liguobao/ds-harness-remote`**

优势：

- 许可宽松（MIT），允许改造和商业集成；
- 客户端是原生 React Native/Expo，不是只能依赖 WebView；
- 直接使用官方 Typert Remote/Gateway，覆盖会话、工作区、审批、问题回答、图片、模型选择、重连；
- 当前源码兼容 `0.2.2` 内核，并把开发基线推进到 `0.2.3-alpha.3`；对本次升级后的 Desktop 适配优先级最高；
- Host 只出站连接，支持 LAN/P2P/TURN/Relay，避免在公网开 DSH 端口；
- 代码、协议文档和 Android 文档都明确说明边界，便于做代码审计；
- Android 和 iOS 都有工程入口，适合作为双端共享协议/状态层的第一来源。

风险：

- 依赖其自有 Remote Server/账号体系，需要替换成有风 Buddy 的账号与 Relay；
- 最近仍有连接生命周期、重授权、会话列表全量扫描相关的开放 Bug；
- iOS 仍处于 TestFlight 阶段，不能视为稳定跨平台；
- 原生客户端和历史/工具 UI 的细节需要按有风 Buddy 的品牌与信息架构重做。

**第二梯队：`saya-ch/dsh-mobile`**

优势：

- Apache-2.0，许可比 AGPL/GPL 更适合企业二次开发；
- 插件不修改 DSH，移动页面与配对网关的工程完整度高；
- 对局域网、Tailscale、cpolar、cloudflared、FRP、反向代理、iroh 都有工程化和诊断入口；
- Android App、iPhone/iPad PWA、Web Push、设备管理、二维码配对和移动布局都比较完整；
- 已有多版 DSH 兼容验证记录，包括 `0.2.0-rc.2` 和后续版本。

风险：

- 其核心仍是“移动网页 + 原生壳/配对网关”，不是完全原生的 DSH RPC 客户端；
- 大量功能依赖移动网页和 WebView，原生 IM、会议、后台音频需要额外实现；
- 插件与 Android App 独立版本发布，集成时要额外做版本兼容门槛；
- 远程通道组件较多，部署和故障面比单一 Relay 更大。

### 3.2 适合作为传输或架构参考

**`zexadev/dsh-tether`**

它把“没有账号、没有中心服务器、直连优先”做到极致：iroh 打洞，Relay 只看到密文，手机内还有本地 DSH 模式。适合作为以下问题的参考：

- 企业内网/私有网络下的零服务器方案；
- 设备如何通过 6 位码完成首次配对；
- 直连失败时如何在不降低 E2EE 的前提下回退 Relay；
- Android 上如何用本地回环代理把 Web UI 带进 WebView。

但它目前体量小、iOS 只是 CI 构建测试版，不建议单独承担大规模商业产品的远程接入层。

**`Blank-not-black/dsh-Remote`**

功能覆盖会话、审批、提问、文件传输、离线聊天和局域网/Tailscale，UI 以 WebView/Capacitor 为主。它适合参考“轻量自托管网关门禁”和“离线消息缓存”，但其连接、账户和业务边界没有前两项完整。

### 3.3 不建议直接作为产品底座

**`dsh-Go`**

它是目前最有影响力的 DSH 移动项目之一，交互、桌宠、通知、本机引擎和远程访问都值得研究。但：

- AGPL-3.0 对闭源/商业分发有强约束，除非法务明确接受或有独立授权；
- 代码量和安装包很大，APK 约 233MB；
- Open issues 超过 1,000，说明生态复杂度和维护负担高；
- 本机引擎与远程控制混合，和“连接电脑端 Buddy”的单一目标不一致。

**`DSHBox`**

同样具有 GPL-3.0 和较大的本地运行容器，适合研究 Android 上运行 DSH，不适合作为有风 Buddy 的轻量移动客户端基础。

**`april-jk/dsh-mobile-plugin` / `xiazhi88/dshgo`**

代码量小、思路清楚，但版本和维护活跃度较弱，适合阅读关键片段，不适合直接承担生产协议。

## 4. 候选排序建议

| 排名 | 项目 | 作为本项目的角色 | 建议动作 |
| --- | --- | --- | --- |
| 1 | `liguobao/ds-harness-remote` | DSH 传输、原生客户端骨架、Typert 协议适配 | 先做 Spike；保留 MIT 归属；优先复用协议/传输/客户端核心，不直接照搬产品 UI |
| 2 | `saya-ch/dsh-mobile` | PWA/WebView 回退、配对网关、Web Push、远程通道 | 作为 iPhone/iPad MVP 和配对体验参考；可独立吸收网页适配与推送实现 |
| 3 | `zexadev/dsh-tether` | P2P/私有网络方案 | 作为无中心 Relay 分支和 iroh 传输研究 |
| 4 | `ccch1mneyyy/dsh-Go` | 产品交互与移动端能力参考 | 只做 UX/功能对照；不直接复制主体代码 |
| 5 | `Blank-not-black/dsh-Remote` | 轻量网关和离线缓存参考 | 选读文件传输、离线缓存、统一网关 |
| 6 | `WSK-build/DSHBox` | 本地运行与系统能力参考 | 非目标，暂不投入 |
| 7 | `april-jk/dsh-mobile-plugin` | 最小配对/Relay 参考 | 用于协议对照 |
| 8 | `xiazhi88/dshgo` | 局域网安全闸门参考 | 用于安全设计对照 |

## 5. 需要警惕的“看似可用”问题

- **“能打开 DSH 网页”不等于“能可靠操作会话”**：移动端必须处理流式消息、工具调用、审批、问题、断线和历史分页。
- **“有 WebSocket”不等于“有 E2EE”**：如果 Relay、反向代理或企业代理能读业务明文，就不适合处理源代码、会议内容和工具输出。
- **“有 APK”不等于“可二次开发”**：需要核对许可证、构建链、是否依赖私有服务、是否有可复现 Release、上游 API 版本和测试覆盖。
- **“有账号系统”不等于“能接有风 Buddy 账号”**：多数候选有自己的 Server/设备体系，集成时要替换为统一的 Auth、设备注册、权限与审计。
- **“支持局域网”不等于“可以公网暴露”**：DSH 工具可以执行命令，任何公网入口都必须有设备身份、权限和能力最小化，而不能只是端口转发。
