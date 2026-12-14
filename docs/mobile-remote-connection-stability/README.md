# 移动端远程连接稳定性专项

> 状态：方案已形成；Phase 0 观测与 Phase 1 删除配对开始落地
>
> 基线日期：2026-12-12
>
> 适用范围：`windchat-buddy-mobile`、`windchat-buddy-plugins/dsh-windchat-buddy-mobile`、`buddy-remote`

## 1. 目标

本轮专项不是只修一个连接失败点，而是把“手机连接电脑”提升为可持续迭代的移动体验能力：

1. Buddy Remote 在线时，连接不能被一次直连探测失败拖垮。
2. 优先局域网，其次 P2P、TURN，最后 Relay；任何路径失败都必须快速、可恢复地回到 Relay。
3. 手机冷启动或短时断网时，先用本地缓存进入可用界面，再增量同步。
4. 已配对电脑必须能从手机删除配对，同时不影响电脑端设备本身。
5. 连接失败日志必须能定位到协议 frame、字段和阶段，且不记录业务明文和密钥。

## 2. 当前结论

代码并非完全没有“直连优先”：

- `RemoteAccount._connectTransport()` 已经按 LAN/P2P → TURN → Relay 的顺序尝试。
- Android/iOS 会启用 `flutterPeerConnector`；HarmonyOS 才直接走 Relay。
- 但真实 Buddy Remote 日志显示，同一手机设备在 72 小时内出现了 **429 次 `hello`、960 次 `INVALID_MESSAGE`、429 次连接关闭**。
- 多数 `hello` 只声明 `transport.relay`，少数短暂声明完整 `lan/p2p/turn/relay`，说明 WebRTC 能力存在初始化或重建抖动。
- 当前服务端没有记录错误 frame 类型和字段路径，无法仅凭日志判断 invalid frame 的具体来源。

因此，当前体验问题更像“控制协议错误 + 直连探测时序 + 重连策略 + 缺少本地基线”的叠加，不是简单的 LAN 判断顺序问题。

## 3. 设计决策

### 3.1 Relay 是控制基线，直连是可升级数据面

先建立可用的 Relay Control/Data 通道，让界面和缓存立刻可用；随后在后台探测 LAN/P2P/TURN，只有直连通过认证、Noise 握手和健康检查后才提升。直连失败不关闭当前可用链路。

### 3.2 路径顺序不等于阻塞顺序

用户偏好仍是：

```text
LAN > P2P > TURN > Relay
```

但连接体验顺序是：

```text
本地缓存立即可见
  -> Relay Control 尽快就绪
  -> 后台竞速 LAN / P2P / TURN
  -> 稳定直连才切换
  -> 失败静默降级 Relay
```

### 3.3 缓存不保存业务明文到 Relay

TURN/Relay 只转发端到端密文，不能把聊天正文、工具输出或附件明文缓存在中继层。可靠性缓存分为：

- 手机端 SQLite：本地历史、最近消息、会话投影和同步 cursor。
- Buddy Host 端：有界事件 outbox、增量同步 cursor、定期快照。
- Relay：只保留短期 opaque wake/presence 信息，不承担业务数据持久化。

### 3.4 删除配对是 membership 操作，不是删除 Host 设备

手机端的“删除配对”应撤销当前 `clientDeviceId ↔ hostDeviceId` membership，保留 Host 设备和账号，不调用会吊销 Host 设备的 `DELETE /api/v1/account/devices/{deviceId}`。

## 4. 文档地图

| 文档 | 内容 |
| --- | --- |
| [01-evidence-and-findings.md](01-evidence-and-findings.md) | 线上日志、当前代码事实、根因假设和证据缺口 |
| [02-transport-stability.md](02-transport-stability.md) | 控制面/数据面分离、LAN/P2P/TURN/Relay 状态机与超时策略 |
| [03-cache-and-incremental-sync.md](03-cache-and-incremental-sync.md) | 手机 SQLite 缓存、Host outbox、cursor 和增量同步 |
| [04-pairing-unpair.md](04-pairing-unpair.md) | 删除配对的 API、移动端流程、安全和审计 |
| [05-implementation-and-acceptance.md](05-implementation-and-acceptance.md) | 分阶段实施、跨仓库改动、测试矩阵和验收指标 |
| [06-iteration-log.md](06-iteration-log.md) | 2026-12-12 专项启动、完成项、验证与后续任务 |
| [07-critical-lessons.md](07-critical-lessons.md) | **强制经验：Relay 乱序、连接契约、发布门禁和事故排查顺序** |

## 5. 本轮已先做的观测改动

`buddy-remote` 的 `ws_message_error` 现在会额外记录：

```text
frameType
issueCode
issuePath
```

不会记录 payload、message 原文、token、ciphertext 或业务内容。用途是让下一次复现能直接定位到：

```text
connect.request.preferredTransports.0
hello.capabilities
relay.counter
...
```

## 6. 非目标

- 本专项不重写 DSH 原生 Session/Workspace 协议。
- 不把 Relay 变成通用消息队列或明文缓存服务。
- 不在未确认的新版本协议上强推直连。
- 不以“始终直连成功”为目标；目标是任何网络下都快速得到可用、可恢复的连接。
