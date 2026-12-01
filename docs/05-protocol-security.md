# 05. 移动端协议与安全设计

> 状态：建议协议草案，未实现
> 目标：在不可信网络和不可信 Relay 上，让 iOS/Android 手机安全操作 Host 上的 DSH，同时复用 Buddy 的消息/会议服务
> 当前内核：DSH `0.2.2-rc.5+windbuddy.1`
> 参考：`liguobao/ds-harness-remote` 的 Remote Protocol v1 / Noise 设计；DSH 官方 Connection、API Peer、Gateway、remote-access 与 approval/userQuestions 语义

## 1. 协议分层

```text
Buddy Mobile Protocol
├─ L7 业务：DSH RPC / Events / Buddy IM / Meeting
├─ L6 设备：配对、设备身份、权限、撤销
├─ L5 会话：requestId、streamId、seq/ack、幂等
├─ L4 安全：Noise IK + 设备公钥固定
├─ L3 传输：WebSocket / WebRTC DataChannel / Relay
└─ L2 网络：HTTPS/WSS、TURN、局域网、私有网络
```

上层业务不应感知当前走 LAN、P2P、TURN 还是 Relay；只观察统一的 `RemoteTransport` 状态和 RTT/路径提示。

## 2. 设备、Peer 模式与配对

### 2.0 先确定 Peer 模式

官方 `remote-access` 可以限制非 owner Peer，但当前 **只有 owner Peer 能回答 forwarded Remote event**，因此移动端平面分成两种模式：

| 模式 | 适用 | Peer principal | 审批/问题 | 权限 |
| --- | --- | --- | --- | --- |
| `owner-device` | 主人自己的 iPhone/Android | owner-equivalent Peer，由 Host 插件认证设备后创建 | 支持 | 默认按设备策略限制终端、写入、凭据、本地引擎 |
| `share-viewer` | 同事临时查看/审阅共享 Session | `share-viewer` / guest，注册 `remote-access` policy | 当前不支持完整回答 | 只读或受限写入、方法白名单 |
| `api-peer` | 本地开发/自动化一次性 API | 官方 `/connect` 创建 owner Peer | 由 API caller 自行承担 | 不作为长期手机凭证 |

本项目 P0 只实现 `owner-device`；`share-viewer` 是 P1/P2 的共享协作能力，不应作为主人操作自己电脑的替代方案。

### 2.1 二维码内容

建议二维码只携带短期配对信息：

```json
{
  "v": 1,
  "relay": "wss://relay.example.com",
  "hostId": "host_...",
  "pairingId": "pair_...",
  "pairingSecret": "base64url-random-32-bytes",
  "hostPublicKey": "base64url-x25519-public-key",
  "expiresAt": 1786000000000
}
```

要求：

- 二维码不包含长期 access token、refresh token、Host 私钥；
- `pairingSecret` 一次性、短时（建议 2–5 分钟）；
- `hostPublicKey` 用于首次信任固定，后续指纹变化必须失败关闭；
- 二维码只在 Host 明确进入“配对模式”时显示；
- 生成新码使旧码失效，失败不自动复用。

### 2.2 首次配对流程

```text
1. Desktop 生成 Host 长期身份密钥对（安全存储）
2. Desktop 请求 Relay 创建一次配对会话，得到 pairingId/secret
3. Desktop 展示二维码
4. Mobile 扫描，生成自己的设备密钥对
5. Mobile → Relay: pair.begin(pairingId, proof, devicePublicKey, deviceInfo)
6. Relay → Desktop: pair.request(deviceInfo, deviceFingerprint)
7. Desktop 用户在电脑上确认设备名/平台/指纹
8. Desktop → Relay → Mobile: pair.accepted(deviceId, short-lived access token, refresh token)
9. 双方建立 Noise IK 通道，固定对方公钥
10. Desktop 保存 deviceId/权限/最后在线；Mobile 保存 deviceId/token/公钥指纹
```

首次确认必须在 Desktop 上可见。对于“同一用户已有其他可信设备”的情况，可以采用“已有设备批准新设备”的流程，但仍需在 App 显示设备名和指纹。

### 2.3 设备凭证

建议使用两层 token：

| 凭证 | 生命周期 | 存储 | 用途 |
| --- | --- | --- | --- |
| Access token | 5–15 分钟 | iOS Keychain / Android Keystore-backed SecureStore | 连接 Relay / 申请 Host 通道 |
| Refresh token | 30–90 天，可轮换 | Keychain / Keystore | 换取新 access token |
| Device private key | 长期 | iOS Keychain/Secure Enclave；Android Keystore | 设备身份、Noise 握手、重认证 |
| Host public key | 长期 | iOS Keychain + Android Keystore 的加密存储 | 固定 Host 身份；变化时失败关闭 |

禁止：

- 把 refresh token 放在 URL、日志、崩溃报告或 WebView localStorage；
- 把浏览器 Cookie 当移动 token；
- 多个设备共用一个长期 token；
- 通过“记住密码”代替设备密钥。

### 2.4 撤销与丢失设备

Desktop 设置页必须支持：

- 查看设备名称、平台、最后活跃、创建时间；
- 撤销单台设备；
- 撤销全部移动设备；
- 撤销后立即关闭该设备的 Relay 通道和活动 stream；
- 服务端拒绝该设备的 access/refresh token；
- 重新配对才能恢复。

丢失手机的推荐处置：

1. 在另一台可信设备/Web 管理页撤销丢失设备；
2. 撤销所有 refresh token；
3. 如果设备曾加入会议，结束其会议参与；
4. 检查审计日志中的最近操作，必要时轮换高风险凭据；
5. 如有本地缓存消息，评估远程擦除能力（首版可只保证服务端撤销）。

## 3. 传输与 E2EE

### 3.1 传输抽象

```ts
interface RemoteTransport {
  connect(): Promise<void>
  send(frame: Uint8Array): Promise<void>
  onFrame(handler: (frame: Uint8Array) => void): () => void
  close(): Promise<void>
  readonly path: 'lan' | 'p2p' | 'turn' | 'relay' | 'offline'
  readonly rttMs?: number
}
```

路径优先级建议：

```text
LAN TLS -> WebRTC P2P -> TURN -> WebSocket Relay
```

其中 LAN TLS 可以利用升级后 DSH 的原生能力：

```text
dsh web --host <本机具体IP> \
  --tls-cert <fullchain.pem> --tls-key <private-key.pem> \
  --trusted-host <手机访问的域名或IP> \
  --public-url https://buddy.example.com
```

注意：

- `--public-url` 只负责广告地址，不自动授予 trust；必须同时配置 `--trusted-host`；
- `--host 0.0.0.0`/通配符仍被拒绝；
- DSH 不自带 ACME、证书续期或反向代理，TLS 证书和代理由 Desktop/企业网关负责；
- iOS/Android 都必须校验证书链；私有 CA 需要 App 侧显式信任固定，不能依赖用户“忽略警告”。

企业环境可以固定为：

```text
私有网络直连 -> 企业 Relay -> 公网 Relay（默认禁用）
```

### 3.2 E2EE 建议

参考候选项目的成熟设计，但不要只依赖“WSS 已加密”：

- 使用 Noise IK（或经安全评审的等价 X25519 + AEAD 方案）；
- Host 与 Client 各自持有长期设备密钥；
- 首次配对固定对方公钥，后续变化失败关闭；
- 业务帧在进入 Relay 前加密；
- Relay 只看到连接元数据、帧大小、时序和路由信息；
- 每次连接独立握手，不复用旧 nonce；
- 重连重新握手，业务不自动重放未知结果。

### 3.3 连接元数据

Relay 可以看到的合理范围：

- 账号/设备归属、在线状态；
- 连接时间、时长、路径类型；
- 字节数、帧大小、限流信息；
- 错误码和 RTT；
- 加密后的路由字段。

Relay 不应看到：

- Prompt、会话标题、代码、文件路径；
- 工具参数/结果、终端内容；
- 会议音视频帧；
- access/refresh token；
- 设备私钥。

## 3.4 官方 API Peer 与 `/connect` 的边界

当前 DSH Connection 提供：

```text
GET /connect?token=<launch-token>&interactions=answer|none
  -> 302 + signed API Cookie
  -> Peer principal = owner
```

它不是移动设备认证协议，原因是：

- token 是进程启动 token，重启后失效；
- `/connect` 创建 owner Peer，无法表达“只允许某个手机访问某个工作区”；
- API Cookie 与具体 Host 进程/authority 绑定，不应被长期保存；
- 同一 Cookie 的 WebSocket 关闭会清理对应 Peer，HTTP/WS 生命周期耦合。

移动端应把 `/connect` 仅用于：

- Desktop 本地测试；
- Host 插件/自动化进程的短期引导；
- 不涉及长期设备信任的服务间调用。

真正的设备认证由 Host 插件完成：设备签名/短 token → 验证设备 → 在进程内创建带 `principal` 的 Peer → 通过 E2EE Relay 把业务帧转给 Gateway。

## 4. RPC 与事件帧

### 4.1 Envelope

建议使用二进制帧，内部为版本化 CBOR/MessagePack 或受限 JSON；不要在协议中依赖 TypeScript 类型本身。

```json
{
  "v": 1,
  "kind": "request",
  "id": "rpc_01...",
  "streamId": "stream_01...",
  "namespace": "session",
  "method": "prompt",
  "args": {},
  "meta": {
    "deviceId": "dev_...",
    "clientVersion": "0.1.0",
    "sentAt": 1786000000000
  }
}
```

### 4.2 请求/响应

```json
{
  "v": 1,
  "kind": "response",
  "id": "rpc_01...",
  "ok": true,
  "value": { "accepted": true }
}
```

错误：

```json
{
  "v": 1,
  "kind": "response",
  "id": "rpc_01...",
  "ok": false,
  "error": {
    "code": "session/writer-held",
    "message": "Another client owns this session",
    "retryable": false,
    "details": {}
  }
}
```

错误码应尽量保留 DSH 原始错误码（例如 `session/writer-held`、`session/agent-busy`、`workspace/session-active`），不要全部折叠成 `unknown`。

### 4.3 Stream

```json
{
  "v": 1,
  "kind": "stream.open",
  "streamId": "stream_01...",
  "namespace": "session",
  "method": "follow",
  "args": { "sessionId": "..." },
  "uplink": true
}
```

```json
{
  "v": 1,
  "kind": "stream.frame",
  "streamId": "stream_01...",
  "seq": 12,
  "frame": { "type": "baseline", "value": {} }
}
```

```json
{
  "v": 1,
  "kind": "stream.close",
  "streamId": "stream_01...",
  "reason": "client-cancel"
}
```

要求：

- stream 有独立的打开/关闭/取消；
- 重连后重新读基线，不假设断线期间的增量完整；
- 同一 stream 的 seq 单调递增；
- 取消和关闭幂等；
- 每个连接有并发 stream 上限和背压策略。

### 4.4 事件

Host 主动推送的轻量事件：

```json
{
  "v": 1,
  "kind": "event",
  "event": "approval/request",
  "sessionId": "...",
  "callId": "...",
  "risk": {
    "level": "medium",
    "title": "需要执行命令",
    "tool": "bash"
  },
  "expiresAt": 1786000000000
}
```

事件不应携带完整工具输出或 Prompt；完整内容由移动端通过 Session 读取获得。

## 5. 业务操作与幂等

### 5.1 必须幂等的操作

| 操作 | 幂等键 | 策略 |
| --- | --- | --- |
| 发送 Prompt | `requestId` | 重试复用；Host 已记录则返回原 acceptance |
| 发送消息 | `client_msg_id` | 服务端唯一约束；重试复用 |
| 审批回答 | `callId` + `decisionId` | 已结算返回只读结果或明确 conflict |
| 问题回答 | `callId` + `answerId` | 已结算/超时不可重复写入 |
| 会议加入 | `meetingId` + `deviceId` | 重复加入返回现有 participant |
| 文件上传 | `uploadId` + content hash | 重复上传复用已完成结果 |

### 5.2 明确禁止自动重试

- 远程终端命令：没有通用幂等语义；
- 任意工具执行：可能重复写文件/发请求；
- 审批“允许”：可能重复放行；
- 会议结束/录制开始：可能改变其他参与者状态；
- 插件安装/更新：应由用户在桌面端确认。

### 5.3 断线恢复

```text
连接断
  -> 不自动重发 unknown mutation
  -> 重新认证
  -> 重新建立 E2EE
  -> 读取 workspace/session baseline
  -> 重开需要的 streams
  -> UI 标记可能过期的本地状态
```

移动端应显示“已重连，请确认待处理变更”，而不是假装连续。

## 6. 附件与文件传输

### 6.1 图片 Prompt

- 手机从系统选择器选择图片；
- 客户端在本地进行尺寸/类型预检（与 Host 能力一致）；
- 分块上传或经同一 E2EE 通道传输；
- Host 保存附件并返回 attachmentId；
- `session.prompt` 引用附件；
- 断线后按 `uploadId` 恢复已完成上传，不能重复生成附件。

### 6.2 文件预览

- 移动端通过 `workspaceFiles.read/readBytes/stat/list` 读取；
- 默认只读；
- 大文件分页/流式读取；
- 第三方文件预览（Office/PDF）可在 WebView/原生查看器中打开，但不能把文件直接交给公网预览服务；
- 下载到手机时使用系统文件选择器/MediaStore，不能静默写入任意目录。

## 7. 消息与会议安全

### 7.0 iOS/Android 平台安全差异

- **iOS**：Keychain、APNs、Local Network Privacy、ATS、Universal Links、`AVAudioSession` 后台音频、WebRTC 音频路由；私有 CA 需要通过原生网络层显式固定。
- **Android**：Keystore、FCM/国内 OEM 推送、前台服务、Doze/省电策略、`usesCleartextTraffic=false`、WebRTC 后台冻结、通知权限和通知渠道。
- 不允许用 WebView localStorage 保存设备私钥/refresh token；不支持“为了兼容”降级为 HTTP 或跳过证书校验。
- 同一份业务协议在两端都要经过相同的能力协商和安全测试；不能把 Android 实现默认为 iOS 可复用。

### 7.1 消息

- 使用现有 AIGC Auth access token / refresh token；
- `/api/messenger/session` 返回短期 ticket；
- ticket 只用于实时连接，不进入日志或 URL（当前接口设计需要继续保持）；
- 401 时集中刷新 token，多个并发请求复用一次刷新；
- 消息附件必须校验会话成员权限；
- 推送只展示服务端允许的摘要。

### 7.2 会议

- 音频/投屏使用 WebRTC，不经过 DSH Relay；
- 服务端只保存会议控制状态和短期信令，不保存屏幕帧/共享音频；
- TURN 使用短期凭证，不能把固定长期 username/password 下发到客户端；
- 移动端默认不开启摄像头、不开启屏幕共享、不本地录制；
- 会议邀请深链接进入前要校验登录态和会议成员权限；
- 锁屏、蓝牙、音频路由、回声消除、后台恢复需要真机验收。

## 8. 威胁模型

| 威胁 | 场景 | 缓解 |
| --- | --- | --- |
| 恶意 Relay | Relay 被攻破/运营方好奇 | E2EE；Relay 只见密文和控制元数据 |
| 窃取手机 | 手机丢失、备份泄露 | Keychain/Keystore；短 token；设备撤销；生物识别解锁 |
| 中间人 | 公共 Wi-Fi、DNS/证书攻击 | 固定 Host 公钥；TLS + Noise；首次配对指纹确认 |
| 重放 | 攻击者捕获旧帧 | 每次连接独立握手/nonce；seq/ack；过期时间 |
| 恶意 Host 插件 | 第三方插件读取/转发数据 | 权限最小化；插件清单；能力白名单；审计 |
| 审批滥用 | 手机误点“永久允许” | 默认仅本次允许；高风险工具二次确认；不提供永久授权快捷入口 |
| 命令注入 | 移动端传入路径/参数 | Host 端 schema 校验；路径 canonicalization；不暴露任意 shell RPC |
| 会议窃听 | 会议链接泄露、TURN 日志 | 成员校验；短期 TURN；不落盘媒体；链接过期/权限校验 |
| 推送泄露 | 通知栏暴露代码/消息正文 | 推送默认只含元数据；正文摘要可配置；敏感会话可关闭通知 |
| 日志泄露 | 客户端/Relay 记录敏感字段 | 白名单日志；脱敏；禁止 token/Prompt/文件内容进入崩溃报告 |
| 版本降级 | 旧客户端绕过新安全策略 | 最低版本门禁；capability 协商；服务端拒绝旧协议 |

## 9. 权限矩阵

| 能力 | 默认 | 需 Desktop 确认 | 需每次审批 |
| --- | --- | --- | --- |
| 查看工作区/Session 列表 | 允许 | 否 | 否 |
| 查看 Session 历史 | 允许（按设备权限） | 首次配对 | 否 |
| 发送 Prompt | 允许 | 否 | 否 |
| 查看工具状态 | 允许（脱敏） | 否 | 否 |
| 查看工具完整输入/输出 | 受业务插件权限控制 | 可选 | 否 |
| 审批工具执行 | 允许按 DSH 策略 | 首次设备授权 | 仅本次允许 |
| 文件预览 | 只读 | 否 | 否 |
| 文件下载到手机 | 允许 | 否 | 否 |
| 写工作区文件 | 默认关闭 | 打开时 | 按操作 |
| 远程终端 | 默认关闭 | 打开时 | 每次会话/命令按策略 |
| 修改设置/凭据 | 默认关闭 | 打开时 | 是 |
| 发起/结束会议 | 按会议权限 | 否 | 否 |
| 手机屏幕共享 | 默认关闭 | 打开时 | 是 |
| 本地 DSH 引擎 | 不纳入 P0 | 不适用 | 不适用 |

## 10. 审计与可观测性

必须记录：

- 设备配对/撤销；
- 连接建立/断开、路径、RTT、错误码；
- 会话打开、Prompt、取消、审批/问题回答；
- 工作区创建/重命名/删除；
- 会议加入/离开/结束；
- 权限变更和敏感操作。

不得记录：

- 消息正文、Prompt 全文、工具完整参数/结果；
- 文件内容、路径（默认脱敏）；
- 会议音视频、字幕全文；
- access/refresh token、设备私钥、配对 secret。

审计事件应包含 `deviceId`、`sessionId`（可哈希/短 ID）、操作类型、结果、时间、客户端版本；默认不包含业务内容。

## 11. 待确认的安全产品决策

1. 是否允许手机端发起“永久允许”类审批？建议不允许。
2. 是否允许手机端远程终端？建议 P1 默认关闭，且单独授权。
3. 是否允许手机端修改工作区文件？建议 P1 后评估，首版只读。
4. 消息/会议通知能否显示正文摘要？建议默认只显示发送者和“有新消息”，用户可开启摘要。
5. 是否需要企业管理员集中管控移动设备？建议在账号/设备服务中预留策略字段，但不在 P0 实现复杂 MDM。
6. 是否允许跨账号共享 Host？建议不允许；Host/Client 必须同账号或显式组织成员关系。
