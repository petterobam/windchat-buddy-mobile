# 实施计划与验收集

## 1. 分阶段

### Phase 0：可观测性（进行中）

- [x] Buddy Remote 增加安全 frame 诊断：`frameType`、`issueCode`、`issuePath`
- [x] 增加 connection lifecycle 日志和稳定 correlation ID
- [ ] 手机端保存最近 20 次连接失败的安全诊断
- [ ] 导出一个可脱敏的诊断包

验收：

- 下一次 `INVALID_MESSAGE` 能定位到具体 frame 和字段路径；
- 日志不包含 token、ciphertext、SDP、消息正文和工具输出。

### Phase 1：删除配对端到端

- [x] Buddy Remote 增加 `DELETE /api/v1/memberships/{id}`
- [x] 增加鉴权、审计、membership sync 和活动 link 关闭
- [x] `/api/v1/devices` 只返回 active membership，并返回真实 `membershipId`
- [x] `/api/v1/devices/{id}` 与 WebSocket `connect.request` 校验 active membership
- [x] Mobile ServerApi 增加 revokeMembership
- [x] RemoteAccount 增加 revokeMembership + pin 清理
- [x] Host 列表增加删除入口和确认框
- [x] 增加中英文文案和 Widget/API 测试

验收：

- 手机能删除配对；
- Host 设备不被吊销；
- 重新扫码可恢复；
- 不影响其他 Host/其他客户端。

### Phase 2：Relay 先可用 + 后台直连升级

- [x] 修复 WebRTC capability 初始化时序，启动时预热 native factory
- [x] 将直连探测移到 Relay 可用之后，使用 `remote.transport.upgrade.v1` in-band upgrade
- [x] direct 探测不阻塞消息和首屏
- [ ] 增加网络指纹 cooldown，删除全局 45s 跳过
- [x] direct 失败只降级路径，不重连整个 DshClient
- [x] 新增路径状态 UI：LAN/P2P/TURN/Relay + fallback reason

验收：

- 同一 Wi-Fi 下优先 LAN；
- Relay 在线时，直连失败不显示连接失败；
- 网络切换后 5 秒内恢复可用；
- 不再出现 429 次/72h 级别重连风暴。

### Phase 3：本地缓存与增量同步

- [x] Mobile 加密 host/session durable transcript snapshot（4 MiB / 240 events）
- [x] 冷启动立即展示缓存
- [ ] Host `sync.describe/events/snapshot` 协议
- [ ] 删除 tombstone 和 cursor 增量
- [x] 缓存大小/LRU/退出登录/删除配对清理
- [ ] 离线发送幂等 mutation 状态

验收：

- 断网启动 500 ms 内显示上次宿主和会话；
- 重连后只拉增量，不重复全量；
- 删除 Host/配对/身份变化时缓存正确失效。

### Phase 4：Host outbox 与定期快照

- [ ] Host 端有界事件 outbox
- [ ] 定期 compact snapshot
- [ ] cursor 溢出时回退 snapshot
- [ ] Relay 只保留短期 opaque 恢复信息

验收：

- 手机离线 24 小时后，优先增量补齐；
- outbox 过期时自动 snapshot，不出现永久卡死；
- Relay 不保存可解密业务数据。

## 2. 测试矩阵

| 场景 | iOS | Android | 目标 |
| --- | --- | --- | --- |
| 同一 Wi-Fi，Host 正常 | 必测 | 必测 | 优先 LAN |
| 不同 NAT，TURN 正常 | 必测 | 必测 | TURN 可用 |
| 仅 Relay | 必测 | 必测 | 3–5 秒内可用 |
| Wi-Fi ↔ 蜂窝切换 | 必测 | 必测 | 不丢业务 carrier |
| Host 睡眠/唤醒 | 必测 | 必测 | 缓存 + 自动恢复 |
| App 杀进程冷启动 | 必测 | 必测 | 先缓存后同步 |
| 删除配对 | 必测 | 必测 | 无残留 Host |
| 重新配对 | 必测 | 必测 | membership 恢复 |
| 协议版本不兼容 | 必测 | 必测 | 明确提示，不快速循环 |

## 3. 指标

```text
首次可用界面：P95 < 1s（有缓存）
Relay 可用：P95 < 3s
连接成功率：Host online + Server ready 时 > 99%
Relay-only 误判率：直连可用时不得长期停留在 Relay
重连风暴：单设备单小时 < 3 次完整重连
删除配对：成功率 > 99.5%，其他设备 0 影响
INVALID_MESSAGE：正常连接路径为 0
```

## 4. 发布策略

- 先发布 Buddy Remote 诊断和 membership API，再发布 Host/Client。
- 直连升级使用 feature flag，默认先开启 LAN probe，再开启 P2P/TURN 提升。
- 缓存默认只读展示，待一版稳定后再允许离线排队发送。
- 删除配对先做服务端强一致；离线删除作为后续增强。
- 每阶段保留回滚开关：`relay_priority_v1`、`direct_upgrade_v1`、`durable_cache_v1`。
