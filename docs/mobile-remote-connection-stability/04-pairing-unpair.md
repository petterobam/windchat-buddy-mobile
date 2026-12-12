# 配对与删除配对

## 1. 当前问题

手机端已经能扫码配对 Host，但 Host 列表行只有“连接/状态”，没有“删除配对”。

服务端已有：

```text
memberships
  id
  user_id
  host_device_id
  client_device_id
  status
  authorized_at
  revoked_at
```

并且 `Store.revokeMembership()` 已存在，但只有内部 `/internal/v1/...` 路由使用，没有移动端 API。

当前 `DELETE /api/v1/account/devices/{deviceId}` 会吊销设备，不适合“只删除当前手机与这台电脑的配对”。

## 2. 目标语义

```text
删除配对
  = revoke one membership
  != revoke host device
  != logout phone
  != delete Host data
```

删除后：

- 手机 Host 列表不再显示该 Host；
- 手机本地删除该 Host 的 pin 和缓存；
- 当前活动连接关闭；
- Host 设备继续在线，其他已配对客户端不受影响；
- 重新扫码可再次创建/激活同一 membership。

## 3. Server API

新增：

```http
DELETE /api/v1/memberships/{membershipId}
Authorization: Bearer <client access token>
```

要求：

- 只允许 `role=client` 的当前设备操作自己的 membership；
- membership 的 `client_device_id` 必须等于当前设备；
- 只更新该 membership 为 `revoked`，不删除 Host 设备；
- 写审计日志：`membership.revoke`；
- 调用现有 `syncMembership` 同步到 Chat 后端；
- 若该 membership 有活动 link，关闭对应逻辑连接；
- 幂等：已 revoked 返回成功或明确的 `MEMBERSHIP_REVOKED`。

返回：

```json
{
  "status": "revoked",
  "membershipId": "..."
}
```

## 4. Mobile API

`RemoteAccount` 新增：

```dart
Future<void> revokeMembership(String membershipId)
```

`RemoteServerApi` 新增对应 DELETE 方法。

`RelayBackend` / `DshRemoteRelayBackend` 新增：

```dart
Future<void> removePairing(RelayHost host)
```

流程：

```text
用户确认删除
  -> close active connection if active
  -> account.revokeMembership(host.membershipId)
  -> account.forgetHost(host.id)
  -> 清除 host cache
  -> refresh host list
```

离线策略：

- Phase 1：离线时提示“需要联网删除”，不上报假成功。
- Phase 2：本地写 `pending_unpair` tombstone，联网后重试；但在服务端确认前不假装已撤销其他设备访问。

## 5. UI

Host 行增加 overflow / context action：

```text
删除配对
```

二次确认：

```text
删除后，这台手机需要重新扫码才能连接“<Host name>”。
电脑端有风 Buddy 和设备本身不会被删除。
```

状态：

- deleting
- deleted
- failed retryable
- terminal auth error

## 6. 安全与审计

- 不允许删除其他 client 的 membership。
- 不允许通过 membership ID 访问其他账号。
- Host pin 与 membership 同时失效。
- 删除配对不删除 Host 端聊天/工作区数据。
- 审计事件不记录 token、二维码、pairing secret。
- 服务端通知 Host 刷新在线客户端列表，但不需要 Host 做破坏性操作。

## 7. 测试

- 正常删除当前配对。
- 删除后 Host 列表消失。
- 删除后重连返回 `MEMBERSHIP_REQUIRED`。
- 重新扫码后 membership 恢复 active。
- 删除不存在/已 revoke 的 membership 幂等。
- 不同账号、不同设备不能删除他人 membership。
- 活动连接删除时立即断开并进入可重试/重新配对状态。
