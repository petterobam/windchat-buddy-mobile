# 06. 实施路线与验收

> 状态：建议排期，未承诺交付日期
> 当前内核：DSH `0.2.2-rc.5+windbuddy.1`
> 目标仓库：`git@codeup.aliyun.com:62a01348a61bf880d4ca986c/aigc/windchat-buddy-mobile.git`
> 前提：现有 Auth、Messenger、会议服务可提供移动端接口；Desktop 可新增 Host 插件；至少有 1 名后端/基础设施工程师支持 Relay、推送和会议接口
> 估算口径：工作日；不含法务、App Store/Google Play/国内安卓商店审核等待和真机采购

## 1. 团队与工作流假设

建议最小配置：

| 角色 | 人数 | 责任 |
| --- | ---: | --- |
| 移动端工程师 | 2 | Flutter/Dart、iOS/Android 原生模块、离线/推送、音视频接入 |
| Desktop/Host 工程师 | 1 | DSH Host 插件、Typert 桥接、设备配对、审计 |
| 后端/基础设施 | 1 | Auth、Relay、TURN、推送、会议 API、部署 |
| 设计/产品 | 0.5–1 | 移动信息架构、审批风险表达、会议/消息体验 |
| QA/安全 | 0.5–1 | 真机矩阵、弱网、权限、撤销、发布验收 |

如果只有 1 名移动端工程师，整体周期需要按 1.6–2 倍估算；如果消息/会议接口尚未支持移动端，必须单独立项。

## 2. 阶段总览

| 阶段 | 目标 | 估算 | 关键产出 |
| --- | --- | ---: | --- |
| Phase 0：技术 Spike | 证明候选项目能在当前 Desktop `0.2.2-rc.5` 上完成真实会话，并覆盖 iOS/Android | 1–2 周 | 双端连接/会话/工作区/审批证据、Fork 差异与风险清单 |
| Phase 1：DSH MVP | iOS/Android 连接电脑并可操作工作区/会话 | 6–8 周 | Host 插件、配对、Flutter 会话/工作区页、审批/问题、重连、双端通知 |
| Phase 2：消息 MVP | iOS/Android 收发消息、群聊和通知 | 3–4 周 | Messenger 模块、实时连接、附件、未读/APNs/FCM/OEM 推送 |
| Phase 3：会议 MVP | iOS/Android 加入音频会议并观看投屏 | 3–4 周 | 入会、双端音频、投屏观看、字幕/纪要读取、深链 |
| Phase 4：稳定与发布 | 双端真机、弱网、安全、商店发布 | 4–5 周 | iOS/Android 发布包、验收报告、签名/隐私材料、回滚方案 |

**串行总周期**：约 17–23 周；Phase 1 完成后消息/会议可部分并行，实际约 15–20 周。
以上只适用于已有服务端能支持移动端；如果 Relay、推送、会议信令都要新建，需另加 4–8 周。iOS 的 App Store 审核、签名、APNs 和 Local Network 权限不能压缩到 Android 的尾部。

## 3. Phase 0：技术 Spike（1–2 周）

### 3.1 目标

在一周内回答“哪条路线能在当前 Desktop 上真实跑通”，而不是做产品 UI。

### 3.2 任务

- [ ] 在隔离的 DSH Profile 中安装已发布 `windchat-buddy-mobile` 官方工具插件；
- [ ] 用本仓库 Flutter 客户端分别连接当前 Desktop `0.2.2-rc.5`；
- [ ] 验证：配对、Workspace 列表、Session 创建、`session.events/follow/state/wait`、Prompt、流式回复、取消、审批、问题、断线重连；
- [ ] 验证 4,000+ Session 下列表性能（参考候选 Issue 中的全量扫描问题）；
- [ ] 验证多客户端并发连接、Host 重启、手机切后台、Wi-Fi/5G 切换；
- [ ] 分别验证 iOS Local Network/ATS/Keychain/APNs 和 Android Keystore/FCM/前台服务/Doze；
- [x] 完成 `dsh-Go v1.6.1` 源码导入、WindChat 登录接入和 Android arm64 debug 构建；
- [ ] 用 Android 真机完成 WindChat 登录、二维码配对和默认界面巡检；
- [ ] 记录协议拦截日志、错误码、失败复现步骤和所需修复；
- [ ] 评估是否需要替换候选服务的账号/Relay，还是只抽取协议和客户端核心；
- [ ] 建立 iOS Simulator/真机 CI 骨架；Android 已可本地构建。

### 3.3 Spike 通过条件

- 当前 Desktop 可以稳定打开并操作至少 3 个已有 Session；
- 能在 10 分钟内完成一次“手机发 Prompt → 电脑执行 → 手机看到结果”；
- 审批和问题回答有明确的 pending/已结算状态；
- 断网 30 秒后能恢复，且不会重复发送 Prompt/审批；
- Host 不需要开放公网端口；
- iOS 和 Android 各自至少一台真机完成同一组核心场景；
- 至少有一个 iPhone/iPad PWA 回退入口；
- 候选代码的许可证和第三方声明可以接受。

### 3.4 Spike 不通过时的处理

- 若 `liguobao` 的协议与当前 Desktop 不兼容：改用 `saya` 的 PWA 方案先做 MVP；
- 若两者都无法稳定操作 Session：暂停产品开发，先修 Host 插件或升级 DSH；
- 若问题只在 iOS：允许 Android 先行灰度，iOS 以 PWA/TestFlight 作为临时回退；但双端稳定版仍必须等 iOS 原生验收完成，不能把 PWA 作为长期替代。

## 4. Phase 1：DSH MVP（4–6 周）

### 4.1 功能范围

必须：

- Host 配对二维码、设备确认、撤销；
- Owner-device Peer 认证与设备策略；
- Host 列表、局域网 TLS/Relay 连接、路径/RTT 状态；
- Workspace 列表与 Session 列表；
- `session.events` 历史、`session.follow` 实时流、`state/observeState`、模型选择；
- 发送文本、取消、流式回复；
- 审批（仅本次允许/拒绝）；
- 用户问题回答；
- 图片附件发送；
- 断线重连、离线缓存、错误提示；
- iOS/Android 通知：运行中、等待审批、完成、失败；
- iOS/Android 设备撤销、Keychain/Keystore、后台恢复。

暂不做：

- 移动端写文件；
- 任意终端；
- 任意第三方插件 UI；
- 本地 DSH 引擎；
- 复杂工作流编辑器。

### 4.2 工作拆解

#### Desktop/Host

- `dsh-plugin-buddy-mobile` 插件骨架；
- 设备密钥、配对、设备存储、撤销；
- Typert Gateway 桥接；
- `ProjectCatalog` 适配器（至少 Workspace → Project 的只读映射）；
- 会话/审批事件的移动投影；
- 审计与脱敏；
- Desktop 设置面板。

#### Relay/账号

- 设备注册、access/refresh token、presence；
- WSS 控制面与密文 Relay；
- 限流、连接租约、心跳、断线清理；
- 局域网直连发现；
- APNs/FCM 设备注册（至少 Android/iOS 的最小链路）。

#### Mobile

- 登录/账号绑定；
- 配对扫描、设备管理；
- Host 选择、连接状态；
- Workspace/Session 列表；
- 会话详情、工具卡、审批/问题；
- 图片上传/预览；
- 本地缓存、错误分类、重试策略；
- 推送路由与通知权限。

### 4.3 验收

| 编号 | 场景 | 通过标准 |
| --- | --- | --- |
| M-01 | 首次配对 | 电脑端显示设备名/指纹并确认；手机保存设备凭证；拒绝/超时无残留信任 |
| M-02 | 连接 | 局域网内 10 秒内可进入工作台；跨网 Relay 可建立；不开放公网监听 |
| M-03 | 会话 | 打开 100+ 消息历史；流式回复持续更新；滚动/输入不丢 |
| M-04 | Prompt | 发送成功；断线重连后不重复；失败可明确重试 |
| M-05 | 取消 | 取消后 UI 进入取消中/已结束，不假装立即停止 |
| M-06 | 审批 | 仅本次允许/拒绝；已结算不可重复；高风险内容二次确认 |
| M-07 | 问题 | 选项/自由输入可提交；超时/断线后可恢复 pending 状态 |
| M-08 | 图片 | 选择/上传/预览/发送；断线后不重复生成附件 |
| M-09 | 工作区 | 列表、切换、归档/恢复；权限不足有明确错误 |
| M-10 | 撤销设备 | 撤销后 access/refresh 立即失效；活动 stream 关闭 |
| M-11 | 多客户端 | 手机与 Desktop 同时操作不互相覆盖；冲突有提示 |
| M-12 | 弱网 | 30 秒断网恢复；不重复写；不丢失已提交基线 |
| M-13 | 安全 | Relay 抓包看不到 Prompt/工具内容/文件路径；日志无 token/正文 |
| M-14 | 版本 | 旧 App/旧 Host 被能力门禁拒绝，不静默降级 |
| M-15 | iOS 真机 | Local Network、ATS、Keychain、APNs、后台恢复均通过 |
| M-16 | Android 真机 | Keystore、FCM/厂商推送、前台服务、Doze/切后台均通过 |
| M-17 | 双端一致性 | 同一 Session/Workspace 在 iOS/Android 上看到相同基线和审批状态 |

## 5. Phase 2：消息 MVP（3–4 周，iOS/Android 同步）

### 5.1 功能范围

- 登录态与消息模块共享；
- 会话列表、私聊/群聊、未读数；
- 历史消息、增量消息、`after_seq` 补拉；
- 发送文本、图片/文件（按现有 API 能力）；
- 实时连接（Centrifugo 或 local WebSocket）；
- 草稿、失败重试、离线缓存；
- 消息通知与深链；
- 消息内会议邀请卡片；
- 会议纪要消息卡片可打开。

### 5.2 接口落点

- `/api/messenger/session`：短期 ticket；
- `/api/messenger/conversations`：会话列表；
- `/api/messenger/conversations/{id}/messages`：历史/增量；
- `/api/messenger/conversations/{id}/messages` POST：发送；
- `client_msg_id`：发送幂等；
- 实时事件：`message.created`、`receipt.updated`、`conversation.updated`。

### 5.3 验收

| 编号 | 场景 | 通过标准 |
| --- | --- | --- |
| I-01 | 首次登录 | 消息和 DSH 使用同一账号；过期 token 可刷新 |
| I-02 | 会话列表 | 私聊/群聊/未读/最后消息正确 |
| I-03 | 实时消息 | 另一设备发送后 2 秒内到达；断线后补拉不重复 |
| I-04 | 发送幂等 | 网络超时重试不产生重复消息 |
| I-05 | 附件 | 上传/下载/预览受成员权限约束 |
| I-06 | 通知 | 点击通知进入正确会话；后台/前台行为一致 |
| I-07 | 会议邀请 | 消息卡片可进入会议深链；无权限有明确提示 |

## 6. Phase 3：会议 MVP（3–4 周，iOS/Android 同步）

### 6.1 功能范围

- 会议列表/预约/加入；
- 会议码和 `windbuddy://meeting/<code>`/Universal Link；
- 音频 mesh：麦克风、静音、成员、离开；
- 观看电脑端主讲人的投屏；
- 字幕开关、会议纪要读取；
- 会议结束/被移除/网络失败的状态；
- 音频路由、锁屏、蓝牙、耳机切换、后台恢复。

### 6.2 不在 P0 的范围

- 手机摄像头；
- 手机屏幕共享；
- 移动端录制；
- 多主讲人/多人同时投屏；
- 移动端编辑 AI 纪要（可先只读）。

### 6.3 验收

| 编号 | 场景 | 通过标准 |
| --- | --- | --- |
| C-01 | 入会 | 会议码/深链 5 秒内进入等待或会议；权限错误明确 |
| C-02 | 音频 | 双向可听；静音状态同步；音频路由正确 |
| C-03 | 投屏观看 | 首帧 P95 局域网 ≤2 秒；公网 ≤4 秒（沿用现有目标） |
| C-04 | 网络切换 | Wi-Fi/5G 切换后可恢复；不伪造成功 |
| C-05 | 后台 | 锁屏/切后台后音频策略符合产品预期；恢复不重复入会 |
| C-06 | 安全 | 非成员不能入会；TURN 凭证短时有效；屏幕帧不落服务端 |
| C-07 | 纪要 | 有权限成员可打开纪要；无权限被拒绝 |

## 7. Phase 4：稳定与发布（4–5 周）

### 7.1 工作项

- Android/iOS 真机矩阵（低端机、蓝牙耳机、刘海/手势、旧 WebView）；
- 弱网/切网/后台/锁屏/来电中断；
- 安全测试：设备撤销、token 过期、重放、证书变化、恶意 Relay；
- 性能：启动、首屏、长会话滚动、内存、耗电、音频延迟；
- 可观测性：崩溃、连接错误、推送到达率、会议加入失败；
- 灰度、回滚、商店元数据和隐私说明；
- 法务/开源许可证/NOTICE。

### 7.2 发布门槛

- Phase 1 验收全部通过；
- 消息/会议至少达到“可用”而不是“演示”；
- 设备撤销和账号退出可验证；
- Relay 抓包无业务明文；
- 关键崩溃率、连接成功率、推送到达率达到产品门槛；
- 有明确的旧版本兼容和强制升级策略。

## 8. 关键指标

这些是建议目标，不是当前实测值。Spike 后要用实际基线修订。

| 指标 | 建议目标 |
| --- | --- |
| 首次配对成功率 | ≥95%（受网络影响单独统计） |
| 连接建立 P95 | 局域网 ≤3 秒；跨网 Relay ≤8 秒 |
| 会话打开 P95 | ≤2 秒（100 条历史以内） |
| Prompt 接受可见 | ≤1 秒（不含模型推理） |
| 断网恢复 | 30 秒内恢复；不重复 mutation |
| 崩溃率 | 灰度期 <0.5% 会话 |
| 会议入会成功率 | ≥95%（受 TURN/网络影响单独统计） |
| 会议音频卡顿 | 5 分钟卡顿占比 <2% |
| 推送到达率 | 按平台/厂商单独统计，不以单指标掩盖差异 |

## 9. Go / No-Go 决策点

### Gate 0：Spike 后

- 若当前 Desktop 无法稳定完成会话/审批，暂停正式排期；
- 若候选许可证不可接受，改用 MIT/Apache 组合；
- 若 Relay 账号体系无法接入现有 Auth，先做局域网 MVP，不强行公网发布。

### Gate 1：DSH MVP 后

- 若连接/审批/断线可靠性不达标，不进入消息/会议并行开发；
- 若 Session 列表性能在大规模数据下不可接受，先修 Host 投影/分页；
- 若 iOS 无法达到最低可用标准，先发 Android + PWA。

### Gate 2：发布前

- 设备撤销、重放、明文泄露、权限绕过任何一项失败，阻止发布；
- 会议音频/隐私/锁屏不达标，不把会议作为首发主卖点；
- 消息/会议服务端未完成容量评估，不做大规模推广。

## 10. 首批 issue 建议

1. `[mobile] 建立 buddy-mobile 协议与 capability 草案`
2. `[desktop] 新增 Buddy Mobile Host 插件骨架与设备配对`
3. `[desktop] Typert Gateway 到移动协议的最小桥接`
4. `[mobile] Flutter 工程、WindChat 登录、Host 列表与连接状态`
5. `[mobile] Session 列表/历史/流式消息/取消`
6. `[mobile] 审批与用户问题卡片`
7. `[backend] 移动设备注册、撤销与 APNs/FCM token`
8. `[backend] Relay presence/lease/限流与 E2EE 帧转发`
9. `[mobile] Messenger API 与实时连接`
10. `[mobile] 会议加入、音频与投屏观看`
11. `[qa] 弱网/后台/设备撤销验收矩阵`
12. `[legal] MIT/Apache/AGPL 依赖与 NOTICE 审核`
