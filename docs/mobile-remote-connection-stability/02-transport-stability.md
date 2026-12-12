# 连接稳定性设计

## 1. 设计目标

- Buddy Remote 或 Host 在线时，用户不应因为直连探测失败而看到失败页。
- 同一局域网优先使用 LAN；LAN 不可用再 P2P/TURN；最终始终有 Relay 兜底。
- 直连路径应作为“后台升级”，不阻塞首屏和消息发送能力。
- 每次失败都必须产生可定位、无敏感内容的诊断事件。

## 2. 状态机

```text
idle
  -> cache_ready
  -> control_connecting
  -> relay_ready
  -> direct_probing
  -> direct_active
  -> relay_ready       (direct degradation)
  -> reconnecting      (Relay Control lost)
```

关键规则：

1. `cache_ready` 允许 UI 先展示历史。
2. `relay_ready` 是连接可用基线。
3. `direct_probing` 不阻塞消息、会话列表和输入框。
4. 只有在 direct DataChannel + Noise 握手 + 健康探针都成功后，才进入 `direct_active`。
5. direct 路径连续失败或 RTT/丢包恶化时，立即回到 `relay_ready`，不重建整个业务连接。

当前 Mobile 已接入 Host 的 `remote.transport.upgrade.v1`：

```text
Relay Control + Relay Data
  -> 同一 Noise session 的 in-band WebRTC offer/activate
  -> LAN / P2P / TURN DataChannel
  -> 旧 Relay 帧与新 DataChannel 帧按 Noise counter 重排
```

切换使用两阶段 `activate` + `drain`，不重新握手、不重新打开业务 RPC；旧 Relay 在
切换期间保留，避免迟到的密文帧被丢弃。Host 未声明 upgrade capability 时仍保持
原来的 Relay 兼容路径。

## 3. 各阶段时限

| 阶段 | 目标 | 最迟 |
| --- | ---: | ---: |
| 本地缓存展示 | < 200 ms | 500 ms |
| Relay Control 握手 | < 1.5 s | 3 s |
| LAN 探测 | < 800 ms | 1.5 s |
| P2P 探测 | < 2.5 s | 4 s |
| TURN 探测 | < 4 s | 6 s |
| Relay 可用 | < 3 s | 5 s |

“可用”指用户可以打开缓存会话并发送消息，不等于直连已经完成。

## 4. 路径优先级与竞速

推荐策略不是串行等完所有失败，而是：

1. Relay Control 先连。
2. 后续 Host 状态可用时，并发准备 LAN 与 P2P。
3. LAN 结果先返回且签名/身份验证成功，立即使用 LAN。
4. LAN 未命中时使用 P2P；P2P 未命中再 TURN。
5. 任一阶段超时只影响该阶段，不影响已就绪 Relay。

## 5. LAN 方案

### Phase A：现有 WebRTC host candidate

当前第一版使用同一 Noise session 的 in-band WebRTC DataChannel upgrade：

- Relay 先可用，后台再发起 direct upgrade；不阻塞首屏。
- 首轮使用 STUN/direct candidate，TURN 作为下一层；Host 负责验证最终路径 tier。
- LAN 探测不进入业务连接失败状态。
- 若检测到相同私有网段，提高 host candidate 优先级。
- 直连失败不进入 45 秒全局 cooldown，只记录该网络指纹的短期失败。

### Phase B：签名 LAN 入口（推荐）

Host 在配对和 presence 中提供短期签名的局域网入口：

```text
lanEndpoint: {
  host: 192.168.x.x,
  port: 8443,
  identityFingerprint,
  expiresAt,
  nonce
}
```

手机只在该地址属于本机可达私有网段时尝试；端到端仍使用 Noise IK。入口：

- 只在私网地址绑定；
- 由 Host identity 签名；
- 短期有效；
- 不写入公网 DNS；
- 失败不影响 Relay。

## 6. 健康与降级

直连建立后，至少验证：

- Noise 握手成功；
- 连续 2 个业务/健康探针成功；
- DataChannel 发送字节增长；
- RTT 在阈值内。

降级条件：

- 连续 2 次健康探针失败；
- DataChannel 关闭；
- ICE 连接失败；
- 网络接口从 Wi-Fi 切到蜂窝；
- 5 秒内无任何入站数据。

降级动作：

```text
direct_active -> relay_ready
```

保留业务 carrier，不重建 DshClient；只有 Relay Control 也失败时才进入完整重连。

## 7. 重试与 cooldown

- 删除全局 45 秒“跳过直连”逻辑。
- 当前 direct 失败 cooldown 已降为 15 秒，TURN 为 30 秒；network hint 变化会清空。
- 使用网络指纹：

```text
wifi SSID hash + local CIDR + host id + path
```

- cooldown 分阶段：LAN 10–15s，P2P 15–30s，TURN 30s，指数退避最大 60s。
- 用户手动“重新连接”时，强制重试一次 LAN。
- 网络从 Wi-Fi 切蜂窝、VPN 开关、Host 上线等事件必须清空 cooldown。

## 8. 协议错误处理

- 服务端遇到 invalid frame 时，记录 frame type 和字段路径。
- 客户端收到 `PROTOCOL_MISMATCH` 不进行无限快速重连。
- 协议错误应显示“版本不兼容/请更新”，并提供诊断 ID。
- 服务端保留最近 N 条安全诊断事件供客户端上报或管理页查看。

## 9. 关键改动点

### Buddy Remote（已完成第一批）

- 扩展安全日志：`frameType`、`issueCode`、`issuePath`。
- 增加 connection lifecycle event 日志：connect.request / incoming / accepted / transport.selected / handshake / ready。
- 对协议错误回报稳定的 error code，避免泛化成 `INVALID_MESSAGE`。

### Host 插件（Host 已提供 upgrade capability）

- 保持 Relay Control 长连接和 heartbeat。
- 直连 DataChannel 与 Control 独立管理。
- 增加 LAN endpoint 发布和增量同步能力。

### Mobile（已完成 Relay-first + in-band upgrade 第一批）

- 启动时预热 WebRTC factory，避免初始化耗时占用首次探测预算。
- Relay 连接成功后后台调用 `remote.transport.upgrade.v1`。
- 展示当前路径和 fallback reason，但不要用错误弹窗打断已可用 Relay。
