# 03. DSH 集成边界与能力映射

> 事实基线：`windchat-buddy` Desktop 仓库当前固定的 `deepseek-harness/` 子模块，版本 `0.2.2-rc.5+windbuddy.1`（2026-12-01）
> 候选项目 `liguobao/ds-harness-remote` 的开发基线已推进到 `0.2.3-alpha.3`；本文所有接口都要通过 capability/version 适配层使用，不能把预发布 API 当作永久契约
> 原则：不修改 `deepseek-harness/`；移动端通过 Host 插件和官方扩展点接入

## 1. DSH 的四层结构

```text
Electron / CLI / 其他宿主
        │
        ▼
DSH Host
  ├─ Agent / Model / Tool / Skill / Job
  ├─ Session / Workspace / Settings / Terminal
  ├─ API Controllers（业务 RPC）
  └─ Typert Gateway（Client-to-Host RPC 与 stream）
        │
        ▼
Web carrier / Connection
  ├─ HTTP unary：POST /api/...
  ├─ WebSocket：/api/remote.mux
  ├─ API Peer：GET /connect?token=...
  ├─ Host / Origin / Cookie 校验
  └─ 事件转发 / remote-access 决策
        │
        ▼
DSH Client（浏览器插件、桌面 Client、第三方客户端）
```

对移动端最重要的不是 React 组件，而是 **Connection + Typert Gateway + API Controllers**。只要保持协议兼容，移动端可以不用 React DOM，也可以用 WebView 承载复杂插件 UI。

## 2. Connection 与 Gateway 的协议边界

### 2.1 浏览器当前认证方式

从当前 `packages/client/connection/README.md`、`packages/api/gateway/README.md` 和 `packages/api/remote-access/README.md` 可确认：

- 每个 Host 进程启动时生成随机启动 token；
- 浏览器在 `GET /` 用 `?token=...` 换取 authority-bound 签名 Cookie；
- API caller 可以在 `GET /connect?token=...` 用启动 token 换取独立的 API Cookie 和 owner Peer；HTTP unary 与 `/api/remote.mux` 流都要经过这个认证；
- 每个请求都绑定一个 `PeerScope`，其中 `principal` 由 Host 进程内创建，wire 参数不能覆盖；
- `ctx.connection.createPeer({ principal, interactions })` 是 Host 插件创建非浏览器 Peer 的官方入口；
- `api-remote-access` 在 Gateway 分派前按 principal/resource/action 做决策，非 owner 被拒绝时返回 `remote-access/denied`；
- HTTP unary 走 POST，二进制结果使用 multipart 附件；
- 逻辑 stream 走 `/api/remote.mux` WebSocket，每个逻辑 stream 有自己的上行通道；
- Host 通过网关转发事件，客户端重连时重新读取完整基线，不能假设断线期间的事件不会丢。

**对移动端的结论**：不要把桌面浏览器的 Cookie 复制到 App。更不要把 `/connect` 的短期 owner API token 当成长期手机凭证。Host 插件应：

1. 验证手机设备（配对码、设备公钥、短 token）；
2. 在 Host 进程内为这次连接创建 Peer；
3. 对“主人自己的可信设备”使用 owner-equivalent Peer；
4. 对“共享查看者”使用 `share-viewer`/guest principal 并注册 `remote-access` policy；
5. 所有 wire 请求只带普通业务参数，principal 由 Host 插件注入。

当前 Gateway 有一个关键限制：**只有 owner Peer 可以回答 forwarded Remote event**。因此 non-owner `share-viewer` 能读 Session/发受限 Prompt，但不能完整承担审批和问题的回答；主人的手机必须使用 owner-device 模式，或由 Host 插件另行提供审批代理。

`remote-access` 对移动端的另一项直接价值是 Client 访问快照：

- `remoteAccess/follow` 对所有 principal 放行；
- owner 只收到 `{ type: 'baseline', owner: true }`；
- non-owner 收到按资源聚合的 action grant，UI 可据此隐藏不允许的入口；
- Host 端仍会逐次 `decide()`，前端快照不是授权来源。

### 2.2 为什么不能只做 HTTP 代理

因为移动端需要的不只是 GET/POST：

- Assistant token / tool call / 审批状态是实时 stream；
- 提问回答、取消、终端输入需要双向 stream 上行；
- 断线后需要重新建立基线并恢复订阅；
- 附件可能是二进制 multipart；
- 审批/问题存在“迟到回答”和“已结算”状态。

单纯做反向代理或定期轮询会丢失实时性、重复执行变更，并让移动端状态与 Host 持久日志不一致。

## 3. 当前可用的核心 API 命名空间

下列方法来自当前固定 DSH 源码；移动端应通过生成的 Typert descriptor 或显式协议客户端调用，不直接拼接 HTML 或 DOM。

### 3.1 Session

入口：`packages/api/session-controller/src/index.ts`

| 能力 | Remote 方法 | 说明 |
| --- | --- | --- |
| 列表 | `session.list` | 返回 Session 摘要，包括 running、blank、cwd、parent、projection hints；非 owner 会被 `remoteAccess.allows()` 过滤 |
| 搜索 | `session.search` | 只读搜索，返回 snippet 和 `hasMore`；非 owner 命中逐条过滤 |
| 创建 | `session.create` | 可指定 workspace、cwd、sessionId（显式恢复）和 agentPreset |
| 选择模型 | `session.selectModel` | provider/model/reasoning 等选择 |
| 模型目录 | `session.modelCatalog` | 移动端模型选择器的数据源 |
| 重命名 | `session.rename` | 返回提交后的 seq |
| Fork | `session.fork` | 从某个已提交事件位置 fork；带 `allowMigration` 预检 |
| Prompt | `session.prompt` | `requestId` + `mode: queue/steer` + content；非 owner 会把 principal 写入 source |
| 读取附件 | `session.attachment` | 读取持久化图片附件；授权按 store scope，需谨慎 |
| 更新队列 | `session.updateQueue` | queue 编辑/移除/steer |
| 取消 | `session.cancel` | 只返回“已准入”，不代表 Agent 已经停止 |
| 历史分页 | `session.events` | 冷安全、message-aligned 的历史页；旧 `session.page` 已 deprecated |
| 实时完整跟随 | `session.follow` | opening snapshot + gap-free durable events + assistant stream；**移动端首选** |
| 事件增量 | `session.observeEvent` | 不读 snapshot；适合已有基线的重连恢复 |
| 投影读取/增量 | `session.projections` / `session.observeProjections` | 权限、计划、用户问题等 projection |
| 被动状态 | `session.state` / `session.observeState` | running/active/queue/pendingInput |
| 等待停止 | `session.wait` | 等待 idle/input-required/timeout，并返回有界 assistant output |
| 全局控制 | `session.control` | 全局 Session 成员/状态控制流 |

关键类型：

```ts
interface SessionPromptRequest {
  requestId: SessionRequestId
  sessionId: SessionId
  mode: 'queue' | 'steer'
  content: readonly PromptContentPart[]
  clientTimeZone?: string
}

type SessionPendingInput = 'approval' | 'question' | 'other'
interface SessionState {
  cursor: number
  active: boolean
  running: boolean
  queue: readonly SessionQueuedItem[] | null
  pendingInput: readonly SessionPendingInput[]
}
```

**移动端要求**：

- `requestId` 必须由客户端生成并持久化，重试复用同一个值；
- 不能根据 HTTP 超时猜测 Prompt 是否被接受，恢复后先读 `session.state` / `session.follow`；
- `cancel` 成功只表示请求进入取消流程，UI 必须继续观察 state/follow；
- 历史使用 `session.events` 分页，实时使用 `session.follow`；不要把 `page` 作为新代码契约；
- `pendingInput` 只告诉 UI 有审批/问题，不包含审批内容；完整事件仍来自 forwarded event / projection；
- 断线重连必须重新读 snapshot 或 `state`，不要假设所有增量事件都可以补发。

### 3.2 Workspace

入口：`packages/api/workspace-controller/src/index.ts`

| 能力 | Remote 方法 |
| --- | --- |
| 创建 | `workspace.create` |
| 默认 workspace | `workspace.initializeDefault` |
| 重命名 | `workspace.rename` |
| 删除 | `workspace.delete` |
| 排序 | `workspace.insertBefore` |
| Session 排序 | `workspace.insertSessionBefore` |
| 归档 Session | `workspace.archiveSession` |
| 恢复 Session | `workspace.unarchiveSession` |
| 置顶/取消置顶 | `workspace.pinSession` / `workspace.unpinSession` |
| 完整投影流 | `workspace.follow` |

`workspace.follow` 是 Workspace 导航的事实源：首帧是完整基线，之后是 `upsert`、`remove`、`order`、`archived`、`pinned` 增量。重连后重新读取基线，不依赖断线期间增量完整到达。

### 3.3 Workspace 文件

入口：`packages/api/workspace-files/src/index.ts`

| 能力 | 方法 | 安全边界 |
| --- | --- | --- |
| 文本读取 | `workspaceFiles.read` | 以 Session 身份定位 workspace，分页读取 UTF-8 |
| 二进制读取 | `workspaceFiles.readBytes` | 有界字节窗口 |
| 元数据 | `workspaceFiles.stat` | 路径必须经过 Session/workspace 解析 |
| 目录列表 | `workspaceFiles.list` | 目录列表限定在 workspace 根 |
| 文件/目录变更 | `workspaceFiles.changes` | stream；断线后重新建立 watch |

当前服务不提供任意写文件；移动端如果要“上传/保存到工作区”，应通过附件上传或专用 Host 插件能力，而不是把本地绝对路径交给客户端。

### 3.4 Terminal

入口：`packages/api/terminal-controller/src/index.ts`

| 能力 | 方法 |
| --- | --- |
| 环境/可用 shell | `terminal.environment` / `terminal.shells` |
| 列表/创建 | `terminal.list` / `terminal.create` |
| 保持/跟随 | `terminal.retain` / `terminal.follow` |
| 输入/调整大小 | `terminal.write` / `terminal.resize` |
| 重命名/关闭 | `terminal.rename` / `terminal.close` |

终端是高风险能力：它通常以 Host 用户身份运行，独立于 Agent 审批。移动端 P0 不应默认开放终端；如果开放，必须有单独的权限、设备绑定、可撤销能力和明显警示。

### 3.5 审批与用户问题

当前 DSH 的交互不是统一的一个 `approval.answer` HTTP 接口，而是：

- Host 发出 `approval/request`，通过客户端事件/waterfall 让 UI 应答；
- 应答结果词汇包括 `allowed-once`、`rejected` 等；
- 用户问题由 `userQuestions.answer` 回答，`userQuestions.attachWait` 是 stream；
- 问题回答可能迟到，已结算后可能只能只读查看；
- 客户端的 UI 面板必须按 Host 事件和问题投影恢复，不能只在本地内存中维护；
- 当前 Gateway 只允许 owner Peer 回答 `REMOTE_EVENT_RESULT_ENDPOINT`；实验 Liveshare 也明确把交互式审批和问题留在 Host，因此 share-viewer 不能直接承担审批/问题；主人手机必须走 owner-device 模式，或由 Host 插件实现受控审批代理。

移动端必须：

- 支持审批的“仅本次允许/拒绝”，不默认“永久允许”；
- 支持问题回答的幂等和超时；
- 断线重连后重新读取 pending 状态；
- 通知只展示工具名/会话名/风险摘要，不把完整工具输入或文件路径默认推送到第三方推送服务。

### 3.6 Settings、Account、Jobs

当前 DSH 还有 `settings.*`、`account.*`、`job.*` 以及各业务插件自己的 Remote 命名空间。

- 移动端 P0 只需要模型目录、会话/工作区、审批/问题；
- P1 可增加设置（模型、通知、语言）、后台 job 只读观察；
- 不在 P0 允许移动端修改任意 Host 设置或暴露凭据；
- `job.follow` 是只读观测流，不能把 job 输出当作普通聊天消息写回。

## 4. “项目会话”与“工作区会话”的映射

目前 DSH API 没有独立的 `Project` 实体。可确认的一等对象是：

- **Workspace**：路径、显示名、Session 排序；
- **Session**：持久事件日志、cwd、parent、模型选择、运行状态；
- **Agent**：由 Session 激活的运行时；
- **Job/Subagent/Workflow**：由具体能力插件扩展。

有风 Buddy 业务插件中的“项目”可能是：

1. 一个 Workspace；
2. 一个带有业务元数据的 Session group；
3. 插件自己的数据库对象（例如后期送审、知识库、影视项目）；
4. 由 Agent preset 或工作流生成的一组 Session。

### 4.1 推荐做法：增加 `ProjectCatalog` 能力适配

在 Host 插件中定义一个可选的、版本化能力：

```ts
interface BuddyProject {
  id: string
  title: string
  kind: 'workspace' | 'business-plugin'
  workspaceId?: WorkspaceId
  ownerPluginId?: string
  sessionIds: SessionId[]
  updatedAt: number
  capabilityVersion: string
}
```

移动端只消费 `ProjectCatalog.list()` / `ProjectCatalog.follow()`，底层可以：

- 对普通 DSH：映射为 Workspace + 其 Session；
- 对业务插件：由插件注册 adapter；
- 对 Codex/ACP 等外部项目：由 Remote Host 的适配层提供只读投影。

### 4.2 不要在移动端猜测“项目”

不要在 App 中通过解析工作区标题、文件路径或 SQLite 来拼“项目”。这会导致：

- 业务插件改名后移动端失效；
- 权限边界绕过；
- 项目与 Session 的关系无法解释；
- 升级 DSH 后结构变化。

## 5. 版本与兼容策略

### 5.1 当前版本矩阵

| 层 | 当前固定/参考版本 | 说明 |
| --- | --- | --- |
| `windchat-buddy` DSH 子模块 | `0.2.2-rc.5+windbuddy.1` | 当前 Desktop 和生产基线 |
| DSH 上游/社区候选基线 | `0.2.3-alpha.3` | `liguobao` 当前源码文档基线；不能直接假设与当前 Desktop 完全兼容 |
| `liguobao/ds-harness-remote` | `0.6.8` | 文档声明兼容 `0.2.2`，开发基线 `0.2.3-alpha.3`；当前 Desktop 需 Spike 验证 |
| `saya-ch/dsh-mobile` | 插件 `0.9.4` / App `0.8.5` | 有 `0.2.0-rc.2` 及后续版本的兼容记录；当前内核需真机验证 |

### 5.2 移动端版本门禁

建议移动 App 的握手包含：

```json
{
  "protocol": "buddy-mobile/1",
  "dsh": {
    "version": "0.2.2-rc.5",
    "capabilities": ["session", "workspace", "workspaceFiles", "userQuestions"]
  },
  "host": {
    "pluginVersion": "0.1.0",
    "platform": "darwin-arm64"
  },
  "client": {
    "version": "0.1.0",
    "platform": "android",
    "capabilities": ["imageUpload", "notifications", "meetingViewer"]
  }
}
```

规则：

- 缺少必需 capability → 连接失败并给出明确升级提示；
- 未知 capability → 忽略，不由客户端猜测；
- 协议 major 不匹配 → 拒绝，不做静默降级；
- Host 插件版本低于最低支持 → 不允许进入会话页面；
- App 版本低于 Host 要求 → 提示升级 App，而不是伪装成功。

## 6. 结论

DSH 已经提供了足够的扩展点，能够让移动端实现“原生操作会话和工作区”，但官方并没有现成的移动端安全边界。正确的集成方式是：

1. 用 Host 插件封装官方 Typert Gateway 和 Connection；
2. 用 E2EE Remote Tunnel 把 Host 能力安全地暴露给设备；
3. 用 `ProjectCatalog` 适配器解决“业务项目不是 DSH 一等对象”的问题；
4. 用版本化 capability/version 协商隔离 DSH 预发布 API 变化；
5. 主人手机使用 owner-device Peer，共享观看者使用 `remote-access` 的非 owner 模式；两者不能混用；
6. 不修改上游、不开放通配符地址、不把启动 token 当长期设备凭证、不暴露通用 shell RPC。
