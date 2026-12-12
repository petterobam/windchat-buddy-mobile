# 当前证据与根因分析

## 1. Buddy Remote 日志证据

统计窗口：2026-12-12 最近 72 小时。

```text
ws_hello_authenticated: 429
ws_connection_closed:   429
ws_peer_disconnected:   429
ws_message_error:       960
```

错误分类全部为：

```text
INVALID_MESSAGE
```

角色分布：

```text
client hello: 848
host hello:   10
```

主要重复设备：

```text
client 01a25a37-0f07-777b-b9cc-008249c70a90
```

该设备在短时间内频繁出现：

```text
hello
connect.request / protocol frame
INVALID_MESSAGE
connection close
立即重连
```

部分日志显示 client 只声明：

```text
capabilities: ["transport.relay"]
```

另一些重连又短暂声明：

```text
capabilities: ["transport.lan", "transport.p2p", "transport.turn", "transport.relay"]
```

## 2. 当前代码事实

### 2.1 已有直连优先逻辑

`packages/dsh_remote/lib/src/account/remote_account.dart` 已经实现：

```text
LAN/P2P attempt
  -> TURN attempt
  -> Relay fallback
```

并且 Android/iOS 默认启用 WebRTC；HarmonyOS 因无 `flutter_webrtc` 实现直接走 Relay。

### 2.2 Relay 控制通道已经用于信令

`RelayTransport` 已经是 Control WebSocket；WebRTC 的 offer/answer/ICE 通过它转发。因此不需要从零增加一个控制连接。

### 2.3 直连失败会进入 45 秒 cooldown

当前代码在直连失败后记录：

```text
_directCooldown[hostId] = now + 45s
```

TURN 失败也进入 45 秒 cooldown。用户快速重试时可能直接走 Relay，导致“怎么连都是 Relay”的感知。

### 2.4 手机端没有持久历史基线

App 内有内存状态和会话投影缓存，但远程连接没有按“账号 + Server + Host + identity fingerprint”持久化：

- 最近会话列表
- 最近消息
- 最后同步 cursor
- 上次成功传输路径

因此冷启动、进程被杀或断网后，只能重新从 Host 拉取。

### 2.5 删除配对缺少用户入口

Buddy Remote 服务已有内部 `revokeMembership()`，但没有面向移动端的 membership 删除 API。

当前可用的：

```text
DELETE /api/v1/account/devices/{deviceId}
```

会吊销设备，语义过重。手机端 UI 也没有删除配对入口。

## 3. 根因假设

### H1：协议 frame 不一致导致连接被服务端关闭（高概率）

证据：

- `INVALID_MESSAGE` 在 hello 后立即出现。
- 服务端没有记录具体 frame type 和字段路径。
- 同一客户端重连模式稳定复现。

需要新日志确认具体是 `connect.request`、`relay`、`secure.handshake` 还是其他 frame。

### H2：WebRTC 能力初始化抖动（中高概率）

同一个 client 设备有时只声明 `transport.relay`，有时声明完整直连能力。可能是：

- `webRtcAvailableProvider` 在平台识别完成前构建了 backend；
- `peerConnector` 被旧 Provider 实例持有；
- App 生命周期切换导致 backend 重建；
- WebRTC 原生初始化失败后被降级。

### H3：45 秒直连 cooldown 放大“总是 Relay”（高概率）

一次 ICE/P2P 失败后，用户短时间重试不会重新尝试 LAN/P2P。即便网络环境已经变化，也可能在 cooldown 内直接走 Relay。

### H4：无本地基线导致重连成本高（确定）

每次重连都要重新获取会话列表和历史投影，任何控制面抖动都会被放大成 UI 等待。

### H5：Host 与 Client 版本兼容边界不清（待验证）

线上 Host 版本曾出现 `0.2.1`，Client 版本为 `0.1.4`。需要确认两端生成的 protocol frame 是否由同一 schema 版本产生。

## 4. 证据缺口

- 还缺 invalid frame 的具体 `type` / Zod path；现已加入安全日志，等待下一次复现。
- 还缺手机端 ICE candidate、data channel 打开耗时、Noise 握手失败阶段。
- 还缺 Host 端是否收到 `connect.incoming`、是否创建 SDP、是否打开 DataChannel。
- 还缺手机是否处于同 Wi-Fi、蜂窝网络或 Wi-Fi/蜂窝切换状态。

这些缺口不应靠猜测补齐。下一次专项验证必须先绑定一个可复现设备、网络和 Host 版本。
