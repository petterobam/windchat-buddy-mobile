# 有风 Buddy Mobile：调研与设计

> 状态：调研已完成第一轮；已选定 Flutter Fork 并完成 Android 源码导入与 debug 构建，真机登录/配对回归进行中
> 基线日期：2026-12-01
> Desktop 内核基线：`deepseek-harness/` `0.2.2-rc.5+windbuddy.1`
> 本仓库：`git@codeup.aliyun.com:62a01348a61bf880d4ca986c/aigc/windchat-buddy-mobile.git`
> 目标：让手机连接电脑端有风 Buddy，操作 DSH 工作区与会话，同时使用有风 Buddy 的消息、会议等能力；iOS 与 Android 同为首发平台
> 研究范围：DeepSeek Harness（DSH）及其社区移动项目；本仓库的移动产品、协议与 iOS/Android 双端工程；Desktop Host 对接说明保留在 `windchat-buddy` 仓库

> 当前已选实现：[10-selected-mobile-implementation.md](10-selected-mobile-implementation.md)

## 1. 结论先行

### 1.1 DeepSeek Harness 有没有移动端开源项目？

有，而且不止一个。截至 2026-12-01，在 GitHub 上已经可以找到多个可运行的 DSH 移动访问项目，主要分为三类：

1. **复用 DSH 原生 Web UI 的远程壳**：把电脑上的 DSH 网页通过局域网、反向代理、P2P 或 Relay 带到手机，手机看到的是接近完整的上游界面。
2. **原生 RPC 客户端**：直接使用 DSH 的 Typert Remote / Gateway 协议，在 React Native、Kotlin 或 Swift 中重做移动界面，适合深度集成。
3. **在手机本地运行 DSH**：把 Node/DSH 运行时放进 Android 容器，不依赖电脑；它解决的是“没有电脑时也能用”，不是本项目当前最重要的“连接电脑端 Buddy”。

本项目不是从零发明远程协议。最终选定 **dsh-Go Flutter Fork + dsh-windchat-buddy-mobile Host 插件** 作为原生 RPC 客户端与受控远程通道；WebView/PWA 只作兼容补充。

### 1.1.1 内核升级带来的新事实

2026-12-01 复核 Desktop 仓库固定的 `deepseek-harness/` 子模块，内核版本已从文档初版的 `0.2.0-rc.2` 升级为 `0.2.2-rc.5+windbuddy.1`。这改变了方案中的几个关键判断：

- **Web carrier 不再只能绑定回环地址**：`dsh web` 现在可以绑定一个具体的本机 IPv4/IPv6 地址，`--tls-cert`/`--tls-key` 可直接提供 HTTPS，`--public-url`/`--trusted-host` 支持受信任的反向代理入口；通配符地址仍被拒绝。
- **官方 API Peer 已存在**：Connection 支持 `GET /connect?token=...` 换取独立的 API Cookie/Peer；但该路径创建的是 owner Peer，不能直接当作长期移动设备认证。
- **官方 Remote Access 已存在**：`@deepseek-ai/dsh-api-remote-access` 提供按 principal、resource、action 的 Host 端方法级授权和 Client 端访问快照；这是移动设备权限模型的正式基础。
- **Session API 更完整**：新增 `session.events`、`session.observeEvent`、`session.observeProjections`、`session.state`、`session.observeState`、`session.wait`；旧 `session.page` 保留但已标注 deprecated。移动端应以 `events` + `follow`/`observeState` 为主，不要继续按旧版“一次性 page + 自造状态”设计。
- **官方实验 Liveshare 已出现**：它通过独立 Relay 分享 owner 页面，支持 `view`/`write` Session 层级和远程插件方法白名单，是重要的协议和安全参考；但它不是完整的移动 owner 客户端，也暂不具备完整的 iOS/Android 原生交付。
- **移动端仍不是官方产品**：官方仓库仍没有第一方 Android/iOS App；上述能力是“官方基础件”，不是现成移动产品。

### 1.2 推荐采用哪一个项目？

没有单一项目能同时覆盖“DSH 会话/工作区 + 有风 Buddy 消息/会议 + 品牌与账号体系”。最合适的组合是：

| 角色 | 推荐来源 | 原因 |
| --- | --- | --- |
| 已选电脑端官方工具插件 | `windchat-buddy-plugins/dsh-windchat-buddy-mobile`；Codeup `aigc/dsh-windchat-buddy-mobile`；GitHub [petterobam/dsh-windchat-buddy-mobile](https://github.com/petterobam/dsh-windchat-buddy-mobile) | 从 `liguobao/ds-harness-remote` Fork；MIT；插件 ID `windchat-buddy-mobile`；已发布为有风 Chat 官方工具“客户端”；覆盖设备配对、会话、工作区、审批、问题、文件、终端和重连 |
| PWA、移动网页适配、配对二维码、局域网 HTTPS 网关、远程通道与推送参考 | [saya-ch/dsh-mobile](https://github.com/saya-ch/dsh-mobile) | Apache-2.0；插件 `0.9.4`、Android App `0.8.5`；插件形态不修改 DSH 源码；Android App、iPhone/iPad PWA、Tailscale/cpolar/cloudflared/FRP/反向代理/iroh 多种通道；移动端页面、推送和设备管理做得较完整 |
| 无账号、无中心服务器、iroh P2P 的轻量参考 | [zexadev/dsh-tether](https://github.com/zexadev/dsh-tether) | MIT；`v0.1.36`；Tauri + Rust + iroh，直连优先、Relay 只见密文；Android/iOS 均提供客户端（iOS 仍是测试版）；适合评估企业内网或隐私优先方案 |
| 移动 UX 和“手机遥控电脑”的产品参考 | [ccch1mneyyy/dsh-Go](https://github.com/ccch1mneyyy/dsh-Go) | `v1.6.1`；功能与交互最有参考价值，但 AGPL-3.0、代码体量和问题数量都不适合直接作为闭源商业产品底座 |
| 轻量局域网、Tailscale、配对和权限边界参考 | [xiazhi88/dshgo](https://github.com/xiazhi88/dshgo) | MIT；小体量，适合阅读配对闸门、密码/令牌和 Tailscale 暴露方式，但维护活跃度不足 |

**建议的产品路线**：

- 移动端代码进入独立仓库 `windchat-buddy-mobile`，不把 iOS/Android 工程塞进 Desktop 仓库；
- 以 `liguobao/ds-harness-remote` Fork 出的 `dsh-windchat-buddy-mobile` 作为电脑端官方工具插件与传输/设备配对基线；
- 以官方 `remote-access`、API Peer、`session.events/follow/observeState/wait` 作为 Host 侧正式集成面，以 `liguobao` 的协议实现补齐设备认证与 Relay；
- 以 `saya-ch/dsh-mobile` 的 PWA/网页适配、推送、配对网关和通道管理作为第二参考；
- 参考官方实验 Liveshare 的 Relay/`share-viewer` 权限模式，但不把它当作完整移动 owner 客户端；
- 移动客户端已按要求从 `dsh-Go` Fork 为 `windchat-buddy-mobile`，保留 AGPL-3.0 源码与归属；`DSHBox` 不纳入；
- 不修改 `deepseek-harness/`，移动能力通过 Host 插件和官方扩展点实现。

### 1.3 推荐架构：双数据面，不要把所有流量都塞进 DSH

推荐采用两个相互独立、共享登录态的数据面：

```text
┌──────────────────────────── 手机 App ────────────────────────────┐
│ 工作区/会话/审批/文件       消息/群聊/会议                         │
│        │                         │                                 │
│  DSH 移动客户端              Buddy Cloud 客户端                    │
└────────┼─────────────────────────┼─────────────────────────────────┘
         │                         │
         │ 加密的 DSH 控制面        │ HTTPS / WSS
         ▼                         ▼
  有风 Buddy Relay / P2P      aigc-wind-chat
  （账号、设备、信令、TURN、   （Auth、Messenger、
    密文 Relay）               会议 API、会议信令）
         │
         │ 电脑主动出站连接
         ▼
  电脑端有风 Buddy
  └─ Buddy Mobile Host 插件
     └─ 官方 DSH Typert Gateway
```

这样做有三个直接收益：

1. DSH 会话必须控制电脑上的 Agent、工具和工作区，因此应走电脑端 Host 的加密控制面；
2. 消息和会议本来就由 `aigc-wind-chat` 服务端拥有，手机直连服务端可以离线于电脑工作，避免桌面端成为消息/会议的单点故障；
3. 会议屏幕共享继续使用现有 WebRTC 音频 mesh + 独立投屏 PeerConnection，不需要把视频帧塞进 DSH WebSocket 或 Relay 业务明文。

### 1.3.1 两种 Peer 模式必须区分

内核升级后，官方 `remote-access` 已能为非 owner Peer 做方法级授权，但当前 Gateway 仍只允许 owner Peer 回答 forwarded Remote event（包括审批/问题结果）。因此移动端不能把“共享观看者”和“自己的可信设备”混为一种身份：

| 模式 | principal | 能做什么 | 用途 |
| --- | --- | --- | --- |
| **可信 owner-device** | Host 插件验证设备后创建 owner-equivalent Peer | 进入自己的工作区、会话，发送 Prompt，处理审批/问题，读取文件和状态 | 有风 Buddy 的主人自己使用手机控制电脑；P0 主模式 |
| **share-viewer / guest** | `remote-access` 策略授予的非 owner principal | 只读/受限写入、有限 Session、插件方法白名单；当前不能完整回答审批/问题 | 同事临时查看、审阅、共享 Session；P1/P2 可选 |

可信 owner-device 不是把启动 token 永久塞进手机，而是：

1. 手机首次扫码，电脑端确认设备名和公钥指纹；
2. Host 插件保存设备公钥、权限和撤销状态；
3. 手机每次连接先做设备签名/短 token 认证；
4. Host 插件验证成功后，在该设备连接生命周期内创建 owner-equivalent Peer；
5. 即使使用 owner principal，Host 插件仍按设备策略限制终端、文件写入、会议等高风险能力，并在 Desktop 审计。

这样才能同时满足“手机能处理审批/问题”和“丢失设备可撤销”的产品要求。

### 1.4 关键限制

- **“项目”不是 DSH 官方的一等对象**。当前 DSH API 的核心是 Workspace 和 Session；有风 Buddy 业务插件自己的“项目”需要在移动端通过 `ProjectCatalog` 适配层暴露，不能假设官方 API 已存在。
- **不能把 DSH Web 绑定到通配符地址**。当前上游 Web bundle 接受一个具体的本机 IP 并支持 TLS，但仍拒绝 `--host 0.0.0.0`；移动端应使用具体地址 + TLS/受信代理，或由 Host 插件提供受控 Relay，不能把裸 HTTP 暴露到公网。
- **不能直接把浏览器 Cookie 当移动 API Token**。官方 Connection 使用一次性启动 token 或 `/connect` API token 换取受 Host/Origin 约束的签名 Cookie；`/connect` 当前创建 owner Peer，移动端应使用独立的设备凭证和短期访问令牌，并由 Host 插件为设备创建受控 Peer。
- **不能自动重放未知结果的变更**。Prompt、审批、文件写入、会议状态变更都必须幂等；断线后只能重新读取基线，不能盲目重发。
- **上游 API 仍在快速变化**。Desktop 仓库当前固定 DSH 为 `0.2.2-rc.5`；候选项目 `liguobao` 已把开发基线推进到 `0.2.3-alpha.3`。移动端必须通过 capability/version 适配层隔离，不要把某个候选项目的协议常量写死在各页面。

## 2. 文档地图

| 文档 | 内容 |
| --- | --- |
| [01-open-source-landscape.md](01-open-source-landscape.md) | 官方能力边界、8 个开源项目的横向矩阵、评分与筛选结论 |
| [02-candidate-evaluation.md](02-candidate-evaluation.md) | 重点候选的源码/协议/许可证/风险深入评估，以及可复用部分 |
| [03-dsh-integration-boundaries.md](03-dsh-integration-boundaries.md) | DSH Host/Client、Typert Gateway、Session/Workspace/文件/终端/审批接口的集成边界 |
| [04-target-architecture.md](04-target-architecture.md) | 推荐的双数据面架构、模块划分、移动信息架构和消息/会议接入方式 |
| [05-protocol-security.md](05-protocol-security.md) | 建议的配对、设备凭证、RPC/事件、附件和推送协议，以及威胁模型 |
| [06-roadmap-and-acceptance.md](06-roadmap-and-acceptance.md) | 分阶段交付、验收矩阵、人员/时间估算和 Go/No-Go 条件 |
| [07-sources-and-method.md](07-sources-and-method.md) | 来源、查询方法、统计快照、研究缺口和后续更新规则 |
| [08-iteration-log.md](08-iteration-log.md) | 当前决策、待验证假设、待确认问题和每次迭代的记录模板 |
| [09-cross-platform-delivery.md](09-cross-platform-delivery.md) | `windchat-buddy-mobile` 仓库结构、iOS/Android 双端工程、平台权限、推送、签名与 CI 交付要求 |
| [brand/README.md](brand/README.md) | 花小呆品牌标记、华策虚化印章、图标变体、开场动画与资源再生成规范 |
| [mobile-settings-community-iteration/](mobile-settings-community-iteration/README.md) | 2026-12-09 移动设置、联网搜索、图像与视频、插件市场、社区与关于页迭代 |
| [design/mobile-runtime-packaging/README.md](design/mobile-runtime-packaging/README.md) | iOS/Android 本机模式运行时准备、Release 硬门禁、IPA/APK 载荷校验和新包发布契约 |
| [mobile-remote-connection-stability/](mobile-remote-connection-stability/README.md) | 2026-12-12 移动端连接电脑稳定性、LAN/P2P/TURN/Relay、本地缓存、增量同步和删除配对专项 |

## 3. 建议的下一步

1. **先做 1–2 周技术 Spike**：用当前 Desktop 的 `0.2.2-rc.5` 验证 `liguobao/ds-harness-remote` 的 Android 与 iOS 客户端/协议实现，记录配对、会话、工作区、审批、断线恢复和消息/会议并存的端到端证据。
2. **同时验证 `saya-ch/dsh-mobile` 的 PWA 方案**：确认 iOS/iPadOS 无原生 App 时能否作为回退入口，以及 Web Push 是否满足会议提醒和会话完成提醒；但 iOS 原生 App 仍是目标，不作为长期替代。
3. **已进入真实链路 Spike**：Flutter 客户端源码已导入本仓库，Android debug 已构建；下一步在真机完成 WindChat 登录、二维码配对、会话/工作区/审批回归，再冻结协议边界。移动端不直接依赖 DSH 内部文件格式，不依赖 DOM，不修改 `deepseek-harness/`。
4. **消息/会议先接现有服务端 API**：不要在桌面端和手机端各自维护一套消息数据；IM 使用 `/api/messenger/session` 短期 ticket，会议使用 `aigc-wind-chat` 的 Auth、Messenger 和会议 API。
5. **按 [06-roadmap-and-acceptance.md](06-roadmap-and-acceptance.md) 再决定是否进入正式研发**。

## 4. 迭代约定

- `docs/` 是本仓库移动端调研与设计的唯一入口；新增结论先改这里，再同步到实现 issue、SDK 或接口文档。
- `windchat-buddy` 仓库只保留 Desktop Host、配对、设备授权和推送事件等对接说明；不要在 Desktop 仓库继续扩散移动产品/双端 UI 方案。
- 涉及开源项目的数据必须写明查询日期；Star 数、下载量和版本会变化，不作为质量承诺。
- 涉及 DSH API 的事实必须优先引用当前固定子模块的源码/README，并明确版本；候选项目 README 只能作为候选行为证据。
- 任何“支持项目会话/工作区会话”的需求，都要先回答：它属于 DSH Workspace/Session，还是业务插件自己的 Project 对象？两者不能混为一谈。
