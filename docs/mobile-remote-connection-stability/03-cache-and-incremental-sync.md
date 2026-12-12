# 本地缓存与增量同步

## 1. 为什么要做

当前断线重连会重新获取会话列表、投影和历史。网络抖动时，用户看到的是：

```text
连接中 -> 失败 -> 重试 -> 重新读取 -> 再次失败
```

目标改为：

```text
立即显示上次缓存
  -> 后台建立 Relay
  -> 增量补齐
  -> 直连可用后静默升级
```

## 2. 三层缓存

### 2.1 Mobile SQLite Cache

使用现有 `sqlite3` 依赖，按以下 key 隔离：

```text
accountId + serverUrl + hostDeviceId + hostIdentityFingerprint
```

建议表：

```sql
host_profile(host_id, name, fingerprint, last_connected_at, last_path)
session_summary(host_id, session_id, title, updated_at, archived, cursor, deleted_at)
session_message(host_id, session_id, message_id, role, content_json, created_at)
session_projection(host_id, session_id, projection_json, revision)
sync_state(host_id, cursor, last_full_sync_at, last_incremental_sync_at)
pending_mutation(id, host_id, session_id, method, payload_hash, state)
```

内容限制：

- 默认只缓存最近 30 天/每会话 200 条消息；
- 单会话最大 20 MB，总缓存最大 256 MB；
- LRU 淘汰非当前会话；
- 工具输出/附件只缓存摘要和可重新获取的引用，不默认缓存大二进制；
- 退出登录、删除配对、Host 指纹变化时清除对应缓存。

### 2.2 Host Outbox / Snapshot

Host 端维护：

- 每会话最近 N 条事件 outbox；
- 单调递增 `eventSeq`；
- 定期 compact snapshot；
- `sync.describe(cursor)` 和 `sync.events(afterCursor)`；
- 快照 revision + tombstone。

推荐同步协议：

```text
GET session.list?changedAfter=<cursor>
GET session.events?after=<cursor>&limit=<n>
GET session.snapshot?sessionId=<id>&revision=<r>
```

手机可以只请求：

- 会话元数据变化；
- 最近消息变化；
- 当前会话的增量事件；
- 过期/删除 tombstone。

### 2.3 Relay Cache

Relay 不应保存业务明文。允许的缓存只有：

- 设备 presence；
- Host 在线状态；
- 短期 wake hint；
- 不透明连接恢复票据；
- 绑定 connection epoch 的有限 ciphertext 队列（仅在协议明确支持 replay-safe epoch 时）。

在没有 replay-safe 加密 epoch 设计前，不在 Relay 缓存聊天正文或工具结果。

## 3. 启动同步流程

```text
App launch
  -> load SQLite snapshot
  -> render host/session/message cache immediately
  -> restore Relay Control
  -> fetch sync.describe(cursor)
  -> apply deltas or snapshot
  -> mark cache current
  -> background direct probe
```

如果 Host 暂时离线：

- 显示离线缓存并标记“离线/可能不是最新”；
- 输入框可显示待发送状态，但不能假装消息已送达；
- 重连后使用幂等 `clientMutationId` 重试。

## 4. 增量语义

- `eventSeq` 单调递增。
- 删除使用 tombstone，不靠“全量列表里没出现”推断删除。
- 同一消息/事件重复下发必须幂等。
- 未知 mutation 结果不自动重放；只允许幂等 mutation 在用户授权/重试语义下重发。
- full snapshot 与 incremental 不能混用同一 revision；类似现有 transcript cache 的 compact/full baseline 隔离。

## 5. UI 体验

- 首屏显示 `缓存 · 正在更新`，不是空白 loading。
- 连接完成后状态变为 `已连接 · LAN/P2P/TURN/Relay`。
- Relay 状态不展示“失败”弹窗；仅在服务端不可达时显示可重试页。
- 缓存落后时保留旧消息并显示“正在补齐”，不阻断进入会话。
- 用户可以手动切 Host；切换时先展示目标 Host 的缓存，再后台连接。

## 6. 安全

- 缓存内容使用 App sandbox + SQLite 文件权限保护。
- 设备 token 不进缓存数据库，仍走 Keychain/Keystore。
- Host identity 变化时，缓存必须 fail closed，不能复用旧 Host 内容。
- 删除配对时删除对应 Host 缓存。
- Relay 不获得解密后的消息内容。
