# 迭代记录

## 2026-12-12：专项启动

### 已完成

- 读取 Buddy Remote 最近 72 小时日志，确认 `INVALID_MESSAGE` 重连风暴。
- 核对 Mobile `dsh_remote` 当前传输选择逻辑：已有 direct-first，但失败后的 cooldown 和 WebRTC 能力抖动会放大 Relay-only 体验。
- 核对配对数据模型，确认 `memberships` 和 `Store.revokeMembership()` 已存在，但缺少移动端 API/UI。
- Buddy Remote 增加安全协议错误诊断：
  - `frameType`
  - `issueCode`
  - `issuePath`
- Buddy Remote 增加 `DELETE /api/v1/memberships/{id}`：
  - 校验当前 client membership
  - 写审计
  - revoke membership
  - 同步到 Chat 后端
  - 关闭当前 client 活动 Control
- Mobile 增加删除配对：
  - `RemoteServerApi.revokeMembership`
  - `RemoteAccount.revokeMembership`
  - `RelayBackend.removePairing`
  - Host 行菜单、确认框、中英文文案
  - state/widget/API 测试

### 验证

- Buddy Remote：TypeScript check 通过，11 个测试通过。
- Mobile：`flutter analyze --no-fatal-infos` 无问题。
- `hosts_state_test.dart`：34 个测试通过。
- `remote_widgets_test.dart`：16 个测试通过。
- `l10n_merge.py`：83 parts / 9216 keys 通过。

### 待做

- 用新版 Buddy Remote 安全诊断定位当前 `INVALID_MESSAGE` 的具体 frame/path。
- 实现 Relay Control 先可用、后台 LAN/P2P/TURN 升级。
- 修复 WebRTC capability 抖动。
- 落地 SQLite 本地缓存和增量同步。
- 真机回归同 Wi-Fi、蜂窝、网络切换和 Host 睡眠。

## 2026-12-12：连接回退时延收敛

- Buddy Remote 的 WebRTC fallback 预算从 12 秒降为 5 秒；无 TURN 的 direct-only 预算从 3 秒降为 2.5 秒。
- Mobile 的 direct 失败 cooldown 从 45 秒降为 15 秒，TURN 失败 cooldown 降为 30 秒。
- Buddy Remote 新增安全 connection lifecycle 日志：
  - `ws_connect_requested`
  - `ws_connect_accepted`
  - `ws_secure_handshake`
  - `ws_transport_selected`
- 目标：直连失败时更快回到可用 Relay，同时保留后续重新尝试 LAN/P2P/TURN 的机会。

## 2026-12-12：删除配对真实链路修复

- 发现 `/api/v1/devices` 返回的 `membershipId` 是 `account:<hash>` 合成值，移动端删除配对在真实环境会得到 `MEMBERSHIP_NOT_FOUND`。
- Buddy Remote 改为从 `memberships` 表返回 active 的真实 `id`，Host 列表只展示当前 client 尚未删除的配对。
- `/api/v1/devices/{id}` 和 WebSocket `connect.request` 增加 active membership 校验，删除后不能用旧 Host ID 绕过列表直接连接。
- 删除配对只关闭该 Host/client 的逻辑 link，不再断开当前手机的其他 Host 连接。
- Mobile 在 Remote backend 创建时预热 flutter_webrtc，避免冷启动首次直连把 native 初始化耗时算进 5 秒 ICE 预算。
- 增加回归测试：列表返回真实 ID、descriptor 返回真实 ID、删除后列表为空、descriptor 拒绝、撤销后 connect.request 返回 `MEMBERSHIP_REQUIRED`。

验证：

- `pnpm --filter @buddy-remote/control check` 通过。
- `pnpm --filter @buddy-remote/control test`：12 个测试通过。
- 生产 `https://chat.huacemedia.com/remote/healthz` 与 `/ready` 均为 200。

## 2026-12-12：Relay-first 与 in-band 直连升级

- Mobile 连接策略增加 `relayFirst`：先完成 Relay Control/Data 可用，再在 900ms 后尝试 Host 的 `remote.transport.upgrade.v1`。
- Dart 侧新增 upgrade sequence codec、跨路径 reorder buffer、升级 DataChannel leg 和 SecureChannel outbound/inbound leg 切换。
- 升级不重新 handshake、不更换 Noise key、不重开业务 RPC；旧 Relay 保留到 drain，避免切换期间丢帧。
- 修复 native WebRTC 冷启动预热，并保留 Host 不支持 upgrade capability 时的 Relay 兼容路径。
- Mobile 新增加密、按 Host/session 隔离的 durable transcript snapshot：4 MiB / 240 events / 256 files，日志事件恢复后再由 Host follow snapshot 覆盖。
- 删除配对、退出登录、Host key 变化会清理对应缓存；缓存只保存 durable 历史，不保存 streaming draft、审批、token 或附件二进制。

验证：

- Flutter analyze 通过。
- `transport_upgrade_sequence_test.dart` 3 项、`remote_chat_cache_test.dart` 3 项、`hosts_state_test.dart` 34 项、`remote_widgets_test.dart` 16 项通过。
- 下一轮仍需用新版 APK 做同 Wi-Fi、蜂窝、TURN、网络切换和 Host 睡眠真机矩阵。

## 2026-12-12：离线 Host 目录与最终测试

- 新增 Relay Host 目录缓存，按 server/account 隔离；冷启动 host-list 失败时展示离线 Host，成功列表覆盖。
- 删除配对、退出登录和账号失效时清理对应目录缓存。
- 新增 live upgrade fake RPC/peer/channel 测试，覆盖 offer、ICE、activate、drain 和 outbound leg switch。
- 最终测试：Flutter analyze 无问题，transport upgrade、cache、host cache、host state、remote widgets 共 59 项通过。

## 2026-12-14：跨 WiFi Relay 乱序事故与最终验收

- 0.1.12 TestFlight 在跨 WiFi 下仍重连；服务端安全诊断确认 `relayReason=counter-regressed`。
- 典型值：host `2/3`、client `6/8`、client `15/16`，说明同一 Noise 流的 Relay ciphertext 经 Control/Data 不同路径乱序到达。
- Buddy Remote gateway 之前把 counter 回退直接当作 `INVALID_MESSAGE` 并关闭整条连接，导致 Relay 已可用但立即被替换。
- 修复提交 `ccd2b77 fix(remote): forward reordered relay frames`：gateway 使用 256 帧有界乱序窗口，窗口内迟到帧继续转发，由端点 Noise reorder buffer 重排；重复/异密文/超窗口仍 fail closed。
- Mobile 提交 `c810fd98f fix(release): stamp TestFlight app version`，TestFlight 0.1.12 (2030500418) 已验证 `app.version=0.1.12+2030500418`。
- Buddy Remote 15 项测试、control check、healthz/ready 通过；用户真机跨 WiFi 验收通过。
- 强制经验与回归门禁见 [07-critical-lessons.md](07-critical-lessons.md)。
