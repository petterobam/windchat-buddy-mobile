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
