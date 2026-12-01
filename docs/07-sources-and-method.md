# 07. 来源、方法与维护规则

> 查询日期：2026-12-01
> 本文记录事实来源和统计口径，方便后续迭代时区分“当时证据”和“新的变化”

## 1. 官方 DSH 资料

### 1.1 官方仓库

- <https://github.com/deepseek-ai/deepseek-harness>
- 许可证：MIT
- 2026-12-01 当前 Desktop 内核为 `0.2.2-rc.5+windbuddy.1`；候选项目文档中已出现 `0.2.3-alpha.3` 开发基线
- 官方仓库 README、CLI reference、Web bundle 文档没有第一方移动客户端的发布入口

### 1.2 `windchat-buddy` 当前固定的 DSH

- 子模块：`deepseek-harness/`
- 版本：`0.2.2-rc.5+windbuddy.1`
- 上游来源记录：`upstream.json`
- 关键本地文档：
  - `deepseek-harness/packages/api/gateway/README.md`
  - `deepseek-harness/packages/client/connection/README.md`
  - `deepseek-harness/packages/api/session-controller/README.md`
  - `deepseek-harness/packages/api/session-controller/src/types.ts`
  - `deepseek-harness/packages/api/workspace-controller/README.md`
  - `deepseek-harness/packages/api/workspace-files/README.md`
  - `deepseek-harness/packages/api/terminal-controller/README.md`
  - `deepseek-harness/packages/api/account-controller/README.md`
  - `deepseek-harness/packages/api/settings-controller/README.md`
  - `deepseek-harness/packages/api/remote-access/README.md`
  - `deepseek-harness/packages/experimental/liveshare/README.md`
  - `deepseek-harness/packages/experimental/liveshare-protocol/README.md`
  - `deepseek-harness/packages/interaction/user-approval/README.zh.md`
  - `deepseek-harness/packages/interaction/user-questions/src/index.ts`
  - `deepseek-harness/packages/bundle/web-app/README.md`
  - `deepseek-harness/packages/bundle/web-app/src/startup.ts`
  - `windchat-buddy/docs/architecture.md`

### 1.3 `windchat-buddy` / `aigc-wind-chat` 相关设计

- `docs/architecture.md`：Desktop 是薄 Electron Host，Host 通过 HTTP/WebSocket Web carrier 提供普通 Web UI
- `deepseek-harness/.agents/notes/implemented/architecture/2026-10-12-peer-principal-and-remote-access.md`：Peer principal、owner/non-owner 与 remote-access 设计
- `docs/native-im-research-and-plan.md`：有风 Buddy 消息/IM 的现状与研究
- `docs/meetings/README.md`：会议文档入口
- `docs/meetings/video-meeting-p2p-architecture.md`：音频 mesh + 独立投屏 PeerConnection
- `dsh-plugin-desktop/src/client/messenger/api.ts`
- `dsh-plugin-desktop/src/client/messenger/realtime.ts`
- `dsh-plugin-desktop/src/client/meeting/meeting-api.ts`
- `dsh-plugin-desktop/src/client/meeting/meeting-audio.ts`
- `dsh-plugin-desktop/src/messenger-proxy.ts`
- `aigc-wind-chat/docs/im/05-technical-architecture.md`
- `aigc-wind-chat/docs/im/07-realtime-and-reliability.md`

## 2. 社区项目来源

### 2.1 `liguobao/ds-harness-remote`

- 仓库：<https://github.com/liguobao/ds-harness-remote>
- README：<https://github.com/liguobao/ds-harness-remote/blob/main/README.zh.md>
- Android 文档：<https://github.com/liguobao/ds-harness-remote/blob/main/apps/android/README.md>
- 协议：<https://github.com/liguobao/ds-harness-remote/blob/main/docs/protocol.md>
- 网络：<https://github.com/liguobao/ds-harness-remote/blob/main/docs/network.md>
- 端到端加密：<https://github.com/liguobao/ds-harness-remote/blob/main/docs/end-to-end-encryption.md>
- License：MIT
- 最新 tag：`v0.6.8`；源码 HEAD `a6fa5561`（2026-12-01）；开发基线 `0.2.3-alpha.3`；Star/Fork/Issue 使用 2026-11-27 快照
- 已知开放问题示例：
  - Host 连接约 70–150 秒被服务端关闭
  - DSH Desktop 控制路由/兼容问题
  - Session 全量扫描导致大历史下慢和连接替换
  - P2P lease 续租
- 用途：作为首选协议/客户端/传输参考；必须先做 Spike，不直接视为生产稳定

### 2.2 `saya-ch/dsh-mobile`

- 仓库：<https://github.com/saya-ch/dsh-mobile>
- README：<https://github.com/saya-ch/dsh-mobile/blob/main/README.md>
- npm：<https://www.npmjs.com/package/dsh-mobile>
- License：Apache-2.0
- 2026-12-01：插件 `0.9.4`（2026-11-30）、Android App `0.8.5`；源码 HEAD `f236895e`；Star/Fork/Issue 使用 2026-11-27 快照
- 重点证据：
  - README 明确插件不修改 DSH 源码
  - 支持局域网 HTTPS 网关、Tailscale Funnel、cpolar、cloudflared、自建 FRP、反向代理、iroh（实验）
  - 支持 iPhone/iPad PWA、Web Push、设备配对、移动页面
  - README 兼容表记录 `0.2.0-rc.2` 及后续版本的验证
- 用途：PWA/WebView 回退、配对网关、推送、通道管理参考

### 2.3 `zexadev/dsh-tether`

- 仓库：<https://github.com/zexadev/dsh-tether>
- README：<https://github.com/zexadev/dsh-tether/blob/main/README.zh.md>
- License：MIT
- 2026-12-01：最新 Release `v0.1.36`（2026-11-30）；源码 HEAD `f8dd31c7`；Star/Fork/Issue 使用 2026-11-27 快照
- 重点证据：
  - iroh P2P，失败 Relay 只见密文
  - 6 位码配对
  - Android/iOS App；Android 可本地运行 DSH
  - 不改 DSH 上游，作为普通插件接入

### 2.4 `ccch1mneyyy/dsh-Go`

- 仓库：<https://github.com/ccch1mneyyy/dsh-Go>
- README：<https://github.com/ccch1mneyyy/dsh-Go/blob/main/README.md>
- License：AGPL-3.0
- 2026-12-01：最新 Release `v1.6.1`（2026-12-01）；Star/Fork/Issue 使用 2026-11-27 快照
- 重点证据：
  - Flutter/Dart 主体
  - 手机本机运行与远程控制
  - Android/iOS/HarmonyOS 多平台
  - APK 约 233MB
- 用途：UX/功能参考，不进入商业闭源主体

### 2.5 `Blank-not-black/dsh-Remote`

- 仓库：<https://github.com/Blank-not-black/dsh-Remote>
- License：MIT
- 2026-12-01：最新 Release `v0.9.1`（2026-11-27）；Star/Fork/Issue 使用 2026-11-27 快照
- 重点：Capacitor/Web UI、局域网/Tailscale、多服务器、Token 鉴权、离线聊天缓存、文件传输

### 2.6 `WSK-build/DSHBox`

- 仓库：<https://github.com/WSK-build/DSHBox>
- License：GPL-3.0
- 2026-12-01：最新 Release `v1.5.6`（2026-11-30）；Star/Fork/Issue 使用 2026-12-01 快照
- 重点：Android 本地运行 DSH、终端、文件管理器、浏览器、手机操控

### 2.7 `april-jk/dsh-mobile-plugin`

- 仓库：<https://github.com/april-jk/dsh-mobile-plugin>
- License：MIT
- 2026-11-27 快照：1 Star / 3 Fork / 5 open issues；最新 Release `v0.1.9`（2026-09-04）；HEAD `489a1a2c`
- 重点：出站 Relay 配对、二维码、E2EE、设备管理

### 2.8 `xiazhi88/dshgo`

- 仓库：<https://github.com/xiazhi88/dshgo>
- License：MIT
- 2026-11-27 快照：69 Star / 6 Fork / 16 open issues；最后提交 2026-09-18；HEAD `f213fb4b`
- 重点：局域网 HTTPS、Tailscale、密码闸门、启动 token 注入前的校验、二维码、移动 App

## 3. 统计方法

### 3.1 数据来源

使用 GitHub REST API：

```text
GET /repos/{owner}/{repo}
GET /repos/{owner}/{repo}/releases/latest
GET /repos/{owner}/{repo}/releases
GET /repos/{owner}/{repo}/commits/{branch}
GET /repos/{owner}/{repo}/issues?state=open
```

辅助阅读：

- 仓库 README、LICENSE、Release notes
- Android/协议/网络/加密文档
- 关键源码目录（`packages/protocol`、`apps/android`、`packages/app-core` 等）

### 3.2 口径限制

- Star 数、Fork 数、下载量、Open issues 会随时间变化；
- Open issues 包含功能建议、用户误用和重复问题，不能直接视为缺陷数量；
- 不能仅凭 README 声明认定功能已实现；关键能力以源码、Release 和 Spike 结果为准；
- 不能仅凭 GitHub 仓库根许可证判断所有依赖的许可证；
- 不能将候选项目的兼容声明直接等同于当前 Desktop 已验证；
- 本调研没有对每个项目做独立安全审计，也没有下载所有 Release 做逆向分析。

## 3.3 移动端仓库

- 远程地址：`git@codeup.aliyun.com:62a01348a61bf880d4ca986c/aigc/windchat-buddy-mobile.git`
- 2026-12-01 首次初始化并迁移本调研目录；远程 `main` 由本次迁移建立
- 目标结构见 [09-cross-platform-delivery.md](09-cross-platform-delivery.md)
- 本仓库拥有 iOS/Android 原生工程、共享协议包、签名/发布配置和平台验收记录；`windchat-buddy` 仓库只保留 Desktop Host 对接说明

## 3.4 内核升级后的新增证据

- `deepseek-harness/packages/api/remote-access/README.md`：non-owner principal 的 role/binding/policy、`remoteAccess/follow`、方法级拒绝
- `deepseek-harness/packages/client/connection/README.md`：`/connect` API Peer、owner principal、API Cookie 生命周期
- `deepseek-harness/packages/api/session-controller/src/index.ts`：`events`、`observeEvent`、`observeProjections`、`state`、`observeState`、`wait`
- `deepseek-harness/packages/experimental/liveshare/README.md`：实验性 Relay、view/write、share-viewer、已知限制
- `deepseek-harness/packages/bundle/web-app/README.md`：具体本机 IP、TLS、public-url、trusted-host；仍拒绝通配符
- `deepseek-harness/.agents/notes/implemented/architecture/2026-10-12-peer-principal-and-remote-access.md`：principal/Peer 分离，wire 不可设置 principal

## 4. 研究缺口

后续需要补充的证据：

1. 用当前 Desktop `0.2.2-rc.5` 对 `liguobao` 和 `saya` 做 iOS/Android 实测，记录成功率与错误码；
2. 对比 Android/iOS 真机上的后台、锁屏、蓝牙、音频路由、APNs/FCM/国内 OEM 推送；
3. 评估 `liguobao` 的 Remote Server 是否可以替换为有风 Buddy 自有 Relay，还是只能抽取客户端；
4. 评估 `saya` 的 Web Push 在企业网络、iOS 18.4+ 和 Android 上的真实到达率；
5. 评估 `dsh-Go` 的交互中哪些适合借用，哪些会构成 AGPL 衍生风险；
6. 审计所有候选依赖的许可证、字体、图标、第三方 SDK；
7. 确认 `aigc-wind-chat` 是否已有移动端推送、设备注册和会议移动端 API，还是需要新增；
8. 确认会议移动端是否允许以“观看者”为主，手机屏幕共享是否进入 P1/P2；
9. 确认 Codeup 是否提供 macOS CI，若不提供则确定 iOS 构建/签名流水线；
10. 按 09 推进仓库结构、CI 和平台验收，并开始插桩代码。

## 5. 更新规则

每次更新本目录时：

1. 先记录日期和查询命令/来源；
2. 更新 `01-open-source-landscape.md` 的统计快照；
3. 如果候选版本或兼容范围变化，更新 `02-candidate-evaluation.md` 和 `03-dsh-integration-boundaries.md`；
4. 如果推荐架构或协议变化，更新 `04-target-architecture.md` 和 `05-protocol-security.md`；
5. 如果排期/验收变化，更新 `06-roadmap-and-acceptance.md`；
6. 在 PR/任务评论中记录：修改了哪些结论、证据是什么、哪些结论仍待 Spike。

## 6. 参考链接汇总

### 官方与社区项目

- [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)
- [ds-harness-remote](https://github.com/liguobao/ds-harness-remote)
- [dsh-mobile](https://github.com/saya-ch/dsh-mobile)
- [dsh-tether](https://github.com/zexadev/dsh-tether)
- [dsh-Go](https://github.com/ccch1mneyyy/dsh-Go)
- [dsh-Remote](https://github.com/Blank-not-black/dsh-Remote)
- [DSHBox](https://github.com/WSK-build/DSHBox)
- [dsh-mobile-plugin](https://github.com/april-jk/dsh-mobile-plugin)
- [dshgo](https://github.com/xiazhi88/dshgo)

### 外部仓库来源

以下内容位于 `windchat-buddy` 或 `aigc-wind-chat` 仓库，不在本仓库复制：

- `windchat-buddy/docs/architecture.md`：DSH Desktop 架构
- `windchat-buddy/docs/plugin-modular-development-guide.md`：插件与模块化开发参考
- `windchat-buddy/docs/native-im-research-and-plan.md`：原生 IM 调研与规划
- `windchat-buddy/docs/meetings/README.md`：会议文档
- `windchat-buddy/docs/meetings/video-meeting-p2p-architecture.md`：投屏视频会议 P2P 架构
- `windchat-buddy/docs/deepseek-harness-kernel-upgrade-plan.md`：DSH 内核升级计划
- `aigc-wind-chat/docs/im/05-technical-architecture.md`：IM 技术架构
- `aigc-wind-chat/docs/im/07-realtime-and-reliability.md`：IM 实时可靠性

### 本仓库文档

- [移动端双端交付方案](09-cross-platform-delivery.md)
- [迭代日志](08-iteration-log.md)
