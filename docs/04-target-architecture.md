# 04. 有风 Buddy 移动端目标架构

> 状态：已选定 Flutter Fork 路线；等待真机会话/配对 Spike 后冻结细节
> 产品目标：连接电脑端有风 Buddy，操作 DSH 工作区/会话，同时使用 Buddy 消息和会议
> 技术目标：iOS/Android 双端原生体验、可替换传输、最小权限、可离线恢复、与 Desktop 共享协议而不是复制业务逻辑
> 目标仓库：`git@codeup.aliyun.com:62a01348a61bf880d4ca986c/aigc/windchat-buddy-mobile.git`
> 当前内核：`0.2.2-rc.5+windbuddy.1`

## 1. 方案选择

### 1.1 三种候选路线

| 路线 | 形态 | 优点 | 缺点 | 适用 |
| --- | --- | --- | --- | --- |
| A. PWA/WebView 优先 | 直接加载 DSH Mobile 页面或 DSH Web UI | 最快、最接近完整 DSH UI、iPhone/iPad 无需原生 App | 原生推送/后台音频/深链/IM/会议受限；移动插件兼容不可控 | MVP 验证、iOS 回退 |
| B. 原生 DSH RPC 客户端 | Flutter/Dart 或 Kotlin/Swift，直接调用 Typert Remote | 交互和后台生命周期可控；易接入账号、消息、会议、推送 | 工作量大；需要跟踪 DSH 预发布协议 | **主路线** |
| C. 手机本地运行 DSH | 在手机内运行 Node/DSH | 没有电脑时也能用 | 包体、权限、系统限制、维护成本高；不解决“连接电脑”核心需求 | 远期可选 |

### 1.2 建议：B 为主，A 为兼容层

```text
                     ┌──────────────────────┐
                     │ 有风 Buddy Mobile App │
                     │ Flutter / Dart       │
                     └──────────┬───────────┘
                                │
          ┌─────────────────────┼──────────────────────┐
          │                     │                      │
   ┌──────▼──────┐      ┌───────▼────────┐     ┌───────▼────────┐
   │ DSH 原生模块 │      │ Buddy 消息模块  │     │ 会议模块        │
   │ 会话/工作区  │      │ 会话/群聊/附件  │     │ 音频/投屏观看   │
   └──────┬──────┘      └───────┬────────┘     └───────┬────────┘
          │                     │                      │
   ┌──────▼────────┐     ┌──────▼─────────┐     ┌──────▼─────────┐
   │ E2EE Tunnel   │     │ Messenger API  │     │ Meeting API    │
   │ LAN/P2P/TURN  │     │ + Centrifugo   │     │ + WebRTC       │
   │ /Relay        │     │ /local WS      │     │ signaling      │
   └──────┬────────┘     └──────┬─────────┘     └──────┬─────────┘
          │                     │                      │
   ┌──────▼────────┐     ┌──────▼─────────┐     ┌──────▼─────────┐
   │ Desktop Host  │     │ aigc-wind-chat │     │ aigc-wind-chat │
   │ Mobile Plugin │     │ 服务端          │     │ 会议服务        │
   │ DSH Gateway   │     └────────────────┘     └────────────────┘
   └───────────────┘
```

核心原则：

1. **DSH 控制面必须经过电脑端 Host**：Agent、工具、终端、工作区文件都在电脑上，不能由云端伪造。
2. **消息/会议直连 `aigc-wind-chat`**：它们不是 DSH 的私有能力，桌面端只是一个客户端；手机应直接使用现有服务端 API，避免桌面离线时消息/会议全断。
3. **WebView 只承载“复杂但低信任”的第三方 UI**：例如某个业务插件的复杂表单；核心会话、审批、消息和会议使用原生页面。
4. **不做“万能远程桌面”**：只暴露经过裁剪的 DSH 能力，不把整台电脑的鼠标键盘、任意 shell 或任意文件系统交给手机。

## 2. 逻辑组件

### 2.1 移动 App

最终采用 **dsh-Go Flutter Fork（iOS/Android 同一 Flutter 工程）**，对应本仓库 `app/`。选择原因是：

- 上游 `dsh-Go v1.6.1` 已经具备 DSH Remote、二维码配对、会话/工作区、审批/问题、文件、终端、通知和 WebRTC 客户端；
- Flutter 同时覆盖 Android 与 iOS，原生能力可通过 MethodChannel/PlatformView 接入 Keystore/Keychain、推送、音频和后台生命周期；
- `packages/dsh_remote` 已提供可复用的 Dart 协议、Noise、设备配对、Relay/P2P/TURN 和 Host pin；
- `dsh-Go` 的 AGPL-3.0 许可已作为本项目 Fork 的明确约束，源码与许可证随仓库发布；
- 与继续维护 RN/Expo 原型相比，直接复用已跑通的移动客户端能更快进入真实链路调试验证。

当前模块：

```text
app/lib/
  windchat/               # WindChat Auth、token refresh、账号分区安全存储
  ui/windchat/            # 登录页、账号卡片
  ui/remote/              # 设置入口、二维码配对、主机状态、会话入口
  ui/settings/            # “有风 Buddy 移动端”设置入口
  remote/relay/           # DSH Remote Relay/P2P 后端适配
  state/                  # hosts、会话、工作区、审批、问题、设置
packages/dsh_remote/      # 复用 upstream 的 Dart DSH Remote 协议
```

### 2.2 DSH Client Core

建议作为独立包，避免会话页面直接依赖网络库：

```text
packages/dsh-client-core/
  protocol/              # 版本、capability、RPC/Event schema
  transport/             # 多路复用、请求关联、stream、取消
  crypto/                # 设备密钥、Noise、指纹
  session/               # 历史、实时帧、审批、问题、取消
  workspace/             # workspace 投影、排序、归档
  project/               # ProjectCatalog 适配
  access/                # owner-device / share-viewer 权限与能力快照
  cache/                 # 基线缓存、断线恢复
```

协议参考：

- `liguobao/ds-harness-remote` 的 `packages/protocol`、`client-core`、`crypto`、`webrtc`；
- 当前 DSH 的 `packages/api/gateway/README.md`、`packages/client/connection/README.md`、`packages/api/remote-access/README.md`；
- 本地 `deepseek-harness/packages/api/session-controller/src/types.ts`；
- 官方实验 `packages/experimental/liveshare/README.md`（只参考 Relay/peer/权限实现）。

### 2.3 Buddy Cloud Client

消息和会议使用现有 `aigc-wind-chat` API，建议抽成共享包：

```text
packages/buddy-cloud-client/
  auth/                  # access/refresh token、登录态
  messenger/
    api.ts               # /api/messenger/*
    realtime.ts          # Centrifugo 或 local WebSocket
    store.ts             # 会话/消息/未读/草稿
  meetings/
    api.ts               # /api/messenger/meetings/*
    signaling.ts         # 轮询/短周期信令
    audio.ts             # WebRTC mesh
    presentation.ts      # 投屏观看（移动端先只接收）
  notifications/         # 设备注册、推送 token、通知路由
```

可直接参考：

- `dsh-plugin-desktop/src/client/messenger/api.ts`
- `dsh-plugin-desktop/src/client/messenger/realtime.ts`
- `dsh-plugin-desktop/src/client/meeting/meeting-api.ts`
- `dsh-plugin-desktop/src/client/meeting/meeting-audio.ts`
- `aigc-wind-chat/docs/im/05-technical-architecture.md`
- `aigc-wind-chat/docs/im/07-realtime-and-reliability.md`
- `windchat-buddy` 仓库的 `docs/meetings/README.md`、`docs/meetings/video-meeting-p2p-architecture.md`

### 2.4 Buddy Mobile Host Plugin

建议放在 Desktop/Host 一侧，不修改上游；使用内核 `0.2.2-rc.5` 已提供的 API Peer、`remote-access`、`session.events/follow/state/wait`：

```text
dsh-plugin-buddy-mobile/          # 名称暂定
  src/host/
    plugin.ts                     # DSH Host 插件入口
    pairing.ts                    # 二维码/一次性配对
    device-store.ts               # 设备、公钥、权限、撤销
    gateway-bridge.ts             # 到官方 Typert Gateway 的桥
    capability.ts                 # 版本/能力/项目适配
    push-events.ts                # 会话完成/审批等待的元数据事件
    audit.ts                      # 脱敏审计
  src/client/
    settings-panel.tsx            # Desktop 端“移动访问”设置面板
  cordis.patch.yml
```

职责：

- 让电脑端 DSH 能生成配对二维码；
- 维护设备信任和权限；
- 将移动 RPC/事件桥接到官方 Typert Gateway；
- 对主人手机创建 owner-equivalent Peer，对共享观看者创建 non-owner Peer 并注册 `remote-access` policy；
- 处理 owner/devices 的审批、问题回答和会话状态；
- 暴露 `ProjectCatalog`（如业务插件存在项目模型）；
- 在没有公网监听的前提下建立出站 Relay/iroh 连接；
- 产生通知事件（默认只包含元数据，不包含正文）；
- 所有设备操作写入本地审计，提供撤销和清理。

### 2.5 Relay / 账号服务

建议由有风 Buddy 后端团队维护，至少包含：

- 用户登录、设备注册、设备公钥/指纹；
- 短时访问 token + 轮换 refresh token；
- Host/Client presence；
- WebSocket/WebRTC 信令；
- 短期 TURN 凭证；
- 密文 Relay（无法读取业务明文）；
- APNs/FCM 设备 token 注册；
- 设备撤销、审计、限流和异常告警。

不建议首版同时支持所有候选项目的通道。建议首发只提供：

1. 局域网直连（同一 Wi-Fi）；
2. 有风 Buddy Relay（跨网络，出站 WebSocket + 密文）；
3. 企业内网可选：Tailscale 或其他私有网络直连。

TURN/P2P 可以作为 Relay 无法直连时的优化项，不应阻塞 P0。

## 3. 移动信息架构

### 3.1 底部一级导航

```text
┌──────────────────────────────────────────┐
│                 有风 Buddy               │
├──────────────────────────────────────────┤
│                                          │
│  当前工作台（主机/工作区）                │
│  ├─ 当前会话与运行状态                    │
│  ├─ 最近项目/工作区                      │
│  └─ 待审批 / 待回答 / 失败任务            │
│                                          │
├──────────────────────────────────────────┤
│ 工作台    会话    消息    会议    我的    │
└──────────────────────────────────────────┘
```

建议页面：

| 页面 | 主要能力 | 数据面 |
| --- | --- | --- |
| 工作台 | Host 切换、当前 workspace、最近 Session、运行/待处理状态 | DSH |
| 会话 | 新建 Session、历史、流式回复、工具卡、审批、问题、附件、模型 | DSH |
| 消息 | 会话列表、群聊、私聊、未读、搜索、附件、实时消息 | Buddy Cloud |
| 会议 | 加入/预约、音频、成员、投屏观看、字幕/纪要、邀请 | Buddy Cloud + WebRTC |
| 我的 | 账号、设备、配对、通知、网络、安全、登出 | 两者共享 |

### 3.2 会话页结构

```text
┌──────────────────────────────────┐
│ <  工作区名 / 会话名       ⋯      │
├──────────────────────────────────┤
│ [运行中] [模型] [上下文/工作区]   │
│                                  │
│  用户消息                         │
│  Agent 回复（流式）               │
│  ┌ 工具调用卡 ─────────────────┐  │
│  │ 命令摘要 / 文件变更 / 状态   │  │
│  └─────────────────────────────┘  │
│  ┌ 待审批 ─────────────────────┐  │
│  │ 风险摘要                     │  │
│  │ [拒绝]             [仅本次允许]│
│  └─────────────────────────────┘  │
│  ┌ 待回答问题 ─────────────────┐  │
│  │ 选项 / 补充输入 / 提交       │  │
│  └─────────────────────────────┘  │
├──────────────────────────────────┤
│ 输入框 [附件] [斜杠命令] [发送]   │
└──────────────────────────────────┘
```

### 3.3 消息页

- 直接复用 `aigc-wind-chat` 的会话/消息模型；
- 基于 `/api/messenger/session` 获取短期 ticket，再连接 Centrifugo 或 local WebSocket；
- 使用 `client_msg_id` 做发送幂等；
- 断线重连后按 `after_seq` 补消息；
- 草稿、失败消息、未读位置可本地持久化；
- 消息推送只显示服务端允许的摘要，不默认把正文推给第三方推送服务。

### 3.4 会议页

首版建议：

- 通过 `windbuddy://meeting/<code>` 或 Universal Link 进入；
- 加入会议后先加入音频 mesh；
- 观看电脑端主讲人的投屏；
- 支持静音、成员、离开、字幕开关、纪要查看；
- 不在手机端发起屏幕共享（P0）；
- 不把会议屏幕帧上传到 Relay 或消息服务；
- 会议信令使用现有 `meeting-api.ts` 的 REST/短期信令轮询，媒体走 WebRTC。

手机端未来再评估：

- 手机摄像头；
- 手机屏幕共享；
- 移动端会议录制（默认不建议）；
- 移动端 AI 纪要触发和编辑。

## 4. 关键数据流

### 4.1 首次配对

```text
Desktop                         Relay                         Mobile
   │                              │                             │
   │ 生成 hostId + 设备密钥对     │                             │
   │ 生成一次性 pairingCode       │                             │
   │── 注册 Host presence ───────▶│                             │
   │                              │◀── 扫描二维码/输入码 ───────│
   │◀── pairing request ──────────│                             │
   │ 展示设备名/指纹，用户确认    │                             │
   │── 绑定设备公钥 + token ─────▶│                             │
   │                              │── 设备凭证 ────────────────▶│
   │◀══════ E2EE channel ═══════════════════════════════════════▶│
```

要求：

- 二维码只包含 relay URL、hostId、一次性 pairing token、Host 公钥指纹；
- 不包含长期 access token；
- 首次配对必须在 Desktop 端可见并确认；
- 设备名、平台、公钥指纹可审计；
- 失败/过期只能重新生成，不复用旧码。

### 4.2 打开会话

```text
Mobile → Host: hello(protocol, capabilities, deviceProof)
Host → Mobile: hello.ack(hostVersion, capabilities, sessionBaseline?)
Mobile → Host: workspace.follow
Mobile → Host: session.list / session.events
Mobile → Host: session.state / session.observeState
Mobile → Host: session.follow(sessionId)
Host → Mobile: baseline + incremental frames
```

### 4.3 发送 Prompt

```text
Mobile: 生成 requestId + 保存 pending local message
Mobile → Host: session.prompt(requestId, sessionId, mode, content)
Host → Mobile: accepted
Host → Mobile: session.follow 产生 assistant/tool 事件
Mobile: 用 requestId 去重并更新本地消息状态
```

断线时：

- 不自动重发已经发出但结果未知的 prompt；
- 重连后先读基线；
- 如果 Host 已记录 `requestId`，复用原结果；
- 如果 Host 未记录，再提示用户确认重试。

### 4.4 审批

```text
Host → Mobile: approval/request(risk summary, callId, timeout)
Mobile: 显示“仅本次允许 / 拒绝”
Mobile → Host: answer(allowed-once | rejected)
Host → Mobile: approval result / session.follow 状态更新
```

通知 payload 只包含：

```json
{
  "type": "approval-waiting",
  "sessionId": "...",
  "sessionTitle": "...",
  "tool": "bash",
  "riskLevel": "medium",
  "expiresAt": 1234567890
}
```

不包含完整命令、文件内容、访问令牌。

## 5. 仓库与发布建议

### 5.1 目录建议

```text
windchat-buddy/                       # Desktop 仓库（当前）
  docs/buddy-mobile/                  # 调研/设计入口
  dsh-plugin-desktop/                 # Desktop Host
  dsh-plugin-buddy-mobile/            # 新增 Host 插件（后续）

windchat-buddy-mobile/                # 独立移动端仓库（已确定远程地址）
  apps/mobile/
    ios/                              # Xcode 工程/签名/Privacy Manifest
    android/                          # Gradle 工程/签名/Manifest
    src/
  packages/dsh-client-core/           # 官方 Typert 适配 + 设备认证
  packages/buddy-cloud-client/        # Auth/Messenger/Meeting
  packages/protocol/                  # 版本、能力、配对、帧 schema
  packages/design-system/             # iOS/Android 共享视觉与组件约束
  packages/test-fixtures/             # 协议/事件/Session fixture
  docs/                               # 移动端 ADR、平台验收、发布记录
  .github/ 或 CI 配置                  # macOS iOS + Linux Android
```

独立仓库的理由：

- 移动端构建、签名、发版周期与 Desktop 不同；
- iOS/Android 原生工具链不应污染 Desktop 的 Yarn workspace；
- 可独立接入 CI、App Store/Google Play、TestFlight；
- 协议包可通过版本化 npm/Git tag 被 Desktop 和移动端共同消费。

### 5.2 发布边界

- Desktop：继续负责 Host、插件、Relay、账号、更新；
- Mobile：独立版本号、独立签名、独立商店审核，iOS 和 Android 同一需求/同一协议版本；
- Relay：独立部署和滚动升级；
- DSH 版本：Desktop 升级时同步更新移动端兼容矩阵；
- 不允许移动端 hot-patch Host 业务代码；
- 任何“只在一个平台实现”的功能都要在能力矩阵中明确标记，不得默认另一个平台自动支持。

## 6. 为什么不选择另外两种简化方案

### 6.1 只做 PWA

适合快速验证和 iOS 首发，但：

- 后台音频、锁屏会议、原生推送、深度链接和文件系统能力弱；
- 无法保证低延迟原生审批交互；
- 第三方 DSH 插件 UI 在手机上的兼容性不可控；
- 账号、设备和消息缓存难以达到原生体验。

### 6.2 只做 WebView 套壳

适合短期 Demo，但：

- 仍然依赖网页布局和 Cookie，不是稳定的移动 API；
- 无法可靠支持离线、后台、通知和会议音频；
- 遇到 DSH UI 升级容易整体失效；
- 安全边界仍要自建，不能因为“是 WebView”就省略设备认证。

### 6.3 在手机本地运行 DSH

可以作为未来“没有电脑也能用”的独立功能，但不是本项目的 P0：

- 需要 Node/DSH 运行时、文件系统、进程、原生 ABI 和包体；
- 与电脑端工作区/模型/插件配置不同步；
- 会分散移动端远程控制的核心目标。

## 7. 架构决策摘要

| 决策 | 结论 | 原因 |
| --- | --- | --- |
| 主客户端 | dsh-Go Flutter Fork（iOS + Android） | 已具备远程控制能力；原生后台、推送、音频、文件可通过平台通道接入；Dart 共享协议与状态 |
| DSH 接入 | Host 插件 + Typert Remote + remote-access | 不修改上游，复用官方协议和权限边界；主人手机使用 owner-device Peer |
| 传输 | 局域网 + 自有 Relay；P2P/TURN 可选 | 先保证可用和安全，再优化路径 |
| 消息/会议 | 直连 `aigc-wind-chat` | 服务端是数据所有者，桌面离线不影响手机 |
| 项目模型 | `ProjectCatalog` 适配 | DSH 没有一等 Project API，业务插件项目需显式适配 |
| WebView | 仅作第三方/复杂插件回退 | 不能把核心体验建立在 DOM 上 |
| 手机本地 DSH | 远期可选项 | 与“连接电脑”目标不同，先不承担复杂度 |
