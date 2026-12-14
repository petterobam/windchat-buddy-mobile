# 08. 调研迭代日志与待决事项

> 本文件只记录结论变化和下一步实验，不复制完整方案
> 最新更新：2026-12-01

## 1. 当前决策

| 编号 | 决策 | 状态 | 依据 |
| --- | --- | --- | --- |
| D-001 | 移动端采用“iOS/Android 原生共享代码为主、PWA/WebView 为回退” | 已加强 | 双端原生推送、后台音频、深链、设备安全和可维护性 |
| D-002 | DSH 接入通过 Host 插件 + 官方 Typert Remote/remote-access，不修改上游 | 建议 | 内核 `0.2.2-rc.5` 已提供 API Peer、remote-access 和新 Session API |
| D-003 | DSH 控制面与 Buddy 消息/会议使用双数据面 | 建议 | 消息/会议由 `aigc-wind-chat` 所有，桌面离线不应拖垮手机 |
| D-004 | 以 `liguobao/ds-harness-remote` 作为 DSH 传输/客户端第一参考 | 建议，待 Spike | MIT、原生 RN、官方 Typert、会话/工作区/审批覆盖较完整 |
| D-005 | 以 `saya-ch/dsh-mobile` 作为 PWA、配对网关、推送参考 | 建议 | Apache-2.0、移动页面和通道管理完整 |
| D-006 | 不直接把 `dsh-Go`/`DSHBox` 主体纳入闭源产品 | 建议 | AGPL/GPL 约束、体量和维护成本 |
| D-009 | 移动端独立仓库为 `windchat-buddy-mobile` | 已确认 | 用户提供的 Codeup 远程地址；iOS/Android 构建与 Desktop 分离 |
| D-010 | P0 采用 owner-device Peer，share-viewer 留到 P1/P2 | 建议 | 当前 Gateway 只允许 owner Peer 回答 forwarded Remote event |
| D-011 | 直接使用 `session.events/follow/observeState/wait`，不新建旧 `page` 契约 | 建议 | 内核升级后 Session API 已更新 |
| D-012 | iOS/Android 同为首发目标，不以 PWA 长期替代 iOS 原生 | 已确认 | 用户明确要求双端兼容 |
| D-007 | 不在 P0 支持手机本地运行 DSH | 建议 | 与“连接电脑”目标不同，复杂度和包体过高 |
| D-008 | 不在 P0 默认开放远程终端和工作区写入 | 建议 | 高风险能力；先做会话读取、Prompt、审批和只读文件 |

## 2. 必须在 Spike 中验证的假设

| 编号 | 假设 | 失败后的动作 |
| --- | --- | --- |
| H-001 | `liguobao/ds-harness-remote` 能连接当前 Desktop `0.2.2-rc.5` 并在 iOS/Android 操作真实 Session | 改用官方 remote-access + 自研 Host 插件；或先修兼容性 |
| H-002 | 审批/用户问题在移动端断线后不会产生重复或丢失 | 暂停正式排期，先补协议/幂等 |
| H-003 | Relay 只看到密文，抓包无 Prompt、工具输出和文件路径 | 阻止公网发布，重新做安全设计 |
| H-004 | 4,000+ Session 下列表/打开仍可用 | 修 Session 投影/分页后再扩大范围 |
| H-005 | `saya` 的 PWA/Web Push 可覆盖 iPhone/iPad 回退，但原生 iOS App 仍需独立实现 | iOS 原生首发延后，但 PWA 作为回退 |
| H-006 | 消息和会议 API 可直接被移动端复用，不依赖桌面窗口 | 后端新增移动端 API 与设备注册 |
| H-007 | 会议移动端音频在锁屏/蓝牙/切网下可用 | 会议只做“观看 + 字幕/纪要”，暂不承诺音频 |
| H-008 | 许可证和第三方声明能通过法务审核 | 移除相关依赖或替换实现 |
| H-009 | `windchat-buddy-mobile` 可以在 Codeup 建立 iOS/Android 双端 CI | 使用外部 macOS runner 或独立构建流水线 |
| H-010 | owner-device 模式在当前内核可实现审批/问题回答 | 暂以 `/connect` owner API 做技术验证，另行设计设备认证 |

## 3. 待确认问题

### 产品

- 首发是否同时做 Android 和 iOS，还是 Android 首发 + iOS PWA？
- “项目”在产品中的定义是 Workspace、业务插件项目，还是两者都要？
- 手机端是否需要远程终端？如果需要，是只读观测还是可输入命令？
- 会议首版是否只允许观看电脑投屏，还是必须支持手机摄像头/手机屏幕共享？
- 通知是否允许显示消息正文/工具名/会话标题？默认策略是什么？

### 技术

- Remote Relay 是复用 `liguobao` 的 Server，还是由有风 Buddy 后端重写？
- 设备身份使用 Secure Enclave/Keystore、软件密钥还是企业 MDM 托管？
- 局域网发现使用 mDNS、二维码还是手动地址？
- 是否支持企业代理、私有 CA、Tailscale 和自建 Relay？
- DSH 继续升级到 `0.2.3-alpha.3` 或正式版后，移动端是否需要同步升级？
- `ProjectCatalog` 由 Host 插件统一聚合，还是由各业务插件分别注册 adapter？
- 会议 WebRTC 是否复用现有 `aigc-wind-chat` TURN/信令，还是走独立的移动媒体服务？

### 法务与合规

- `dsh-Go` 的 AGPL 代码仅做阅读/交互参考是否可以接受？
- `liguobao` 的 MIT 代码抽取后如何保留版权/NOTICE？
- `saya` 的 Apache-2.0 NOTICE、专利条款和第三方组件如何处理？
- 会议录制、字幕、AI 纪要的隐私告知和数据处理边界是什么？
- 企业客户是否需要数据驻留、审计导出和设备白名单？

## 4. 下一步实验清单

- [ ] 在隔离 Profile 中安装 `liguobao/ds-harness-remote` Host 插件；
- [ ] 用 Android 真机完成配对、会话、工作区、审批、问题、断网恢复；
- [ ] 抓取 Relay/TURN 流量，确认业务明文不可见；
- [ ] 用 4,000+ Session 的测试库测试列表和搜索；
- [ ] 用 iPhone/iPad 测试 `saya` PWA、主屏幕和 Web Push；
- [ ] 用现有 Desktop 会议创建一场会议，测试手机仅观看投屏；
- [ ] 评估消息 API 在移动端的 token 刷新、ticket 和推送链路；
- [ ] 输出 Spike 报告，逐条修订 [06-roadmap-and-acceptance.md](06-roadmap-and-acceptance.md)。

## 4.1 2026-12-01 内核升级记录

### 新证据

- Desktop 内核从 `0.2.0-rc.2` 升级到 `0.2.2-rc.5+windbuddy.1`。
- 官方 Web carrier 支持具体本机 IP、TLS、`public-url`、`trusted-host`，仍拒绝通配符绑定。
- 官方新增 API Peer `/connect`、`api-remote-access`、Session `events/observeState/wait` 和实验性 Liveshare。
- `liguobao/ds-harness-remote` 文档已对齐 `0.2.3-alpha.3`；`dsh-mobile` 升到 `0.9.4`；`dsh-tether` 升到 `0.1.36`。
- `windchat-buddy-mobile` 已创建远程仓库并完成首次方案文档迁移；工程骨架仍待初始化。

### 结论变化

- 移动端从“Android 先行的 RN 原型”升级为“iOS/Android 同代码库、同协议、同发布等级”。
- P0 使用 owner-device Peer；non-owner `remote-access` 作为共享观看者/P1 能力，不承担主人审批。
- Session 实时层从旧 `session.page + 自造轮询` 迁移到 `session.events + follow + observeState + wait`。
- 增加独立仓库结构、iOS/Android CI、APNs/FCM/OEM 推送和平台权限设计。
- 移动端调研/方案整体迁移至 `windchat-buddy-mobile/docs/`；`windchat-buddy` 仅保留 Host/Desktop 对接说明。

### 影响文档

- [x] 01-open-source-landscape.md
- [x] 02-candidate-evaluation.md
- [x] 03-dsh-integration-boundaries.md
- [x] 04-target-architecture.md
- [x] 05-protocol-security.md
- [x] 06-roadmap-and-acceptance.md
- [x] 07-sources-and-method.md
- [x] 09-cross-platform-delivery.md

### 未决事项

- 官方 `/connect` 的 owner Peer 是否能安全地由 Host 插件按设备创建并关闭。
- 当前 Codeup 是否有 macOS runner；没有时的 iOS 构建/签名路径。
- iOS 私有 CA / Local Network / ATS 的最终方案。
- 国内 Android OEM 推送选择。
- 会议移动端是否只做观看/音频，还是把手机屏幕共享放入 P1。


## 2026-12-01 最终依赖与 Android 构建

### 新证据

- `liguobao/ds-harness-remote` 已 Fork 为 `petterobam/dsh-windchat-buddy-mobile`，插件 ID `windchat-buddy-mobile`，作为官方工具插件发布；市场摘要为“客户端”，版本 `0.1.0`。
- `ccch1mneyyy/dsh-Go v1.6.1`（commit `9dd1671fb78051451efda7fcee6e5eff98bd5e62`）已导入本仓库，保留 AGPL-3.0 与上游文档。
- Android arm64 debug APK 已构建成功；Flutter 3.50.1、AGP 9.1.1、Gradle 9.3.1 在本机可用。
- WindChat Auth 已按 Desktop 的 AIGC Auth App ID `18` 接入；登录回调 token 写入 Keystore/Keychain，配对 DSH Remote secrets 按 WindChat 用户 ID 分区。

### 结论变化

- 移动端主工程从“建议 RN/Expo”改为“已采用的 Flutter Fork”。
- 电脑端不再新建候选协议实现，直接维护 `dsh-windchat-buddy-mobile` 官方工具插件。
- 桌面端仓库只保留 Desktop/Host 插件、二维码、设备授权和集成；移动端 UI、登录、配对存储和会话客户端全部在本仓库。

### 影响文档

- [x] README.md
- [x] AGENTS.md
- [x] docs/README.md
- [x] docs/04-target-architecture.md
- [x] docs/06-roadmap-and-acceptance.md
- [x] docs/09-cross-platform-delivery.md
- [x] docs/10-selected-mobile-implementation.md
- [x] UPSTREAM.md

### 未决事项

- 使用真实 WindChat 账号完成登录并验证回调和 Secure Storage（需要账号凭据或由用户完成登录）。
- 电脑端安装 `windchat-buddy-mobile` 后完成真实二维码配对和会话/工作区回归。
- iOS Simulator/真机构建。
- 消息、会议和推送服务端移动接口接入。

### 补充验证

- WLAN OnePlus 7 Pro（Android 12）已安装 `com.huace.windchatbuddy.mobile`，启动、设置入口、连接页和 AIGC Auth 登录页均正常。
- 上游 DSH Go 自带更新源已默认关闭，避免安装未改名的 DSH Go 覆盖本 Fork；缓存的上游更新提示也会在启动时清除。

## 2026-12-12 iOS 运行时升级迁移修复

### 新证据

- 诊断包 `dsh-go-diagnostics-20261212-112926.zip` 显示 `0.1.11` 在旧安装记录上启动时返回 `ios_manifest_invalid`：「运行时缺少固定启动入口」。
- `0.1.11` 新增了内置图片/视频生成包的固定入口，但 `RuntimeInstaller.previous()` 用当前包的完整入口表重新校验旧 `installed.json`，导致已有本机运行时的用户无法进入升级安装。
- 同一校验还把旧安装的 Node 版本与当前 App 的固定版本绑定；未来 Node 升级会再次造成同类阻塞。

### 结论变化

- 旧安装记录只做结构、路径、摘要字段和冲突校验，不再要求满足当前随包运行时的入口表与 Node 版本。
- 当前随包 `runtime.zip` 仍必须通过完整的固定入口和 Node 版本校验；放宽只作用于迁移所需的旧安装所有权记录。
- 新增 `EngineRuntimeTests`，覆盖旧运行时可读、当前载荷仍拒绝缺失入口、旧记录仍拒绝越界路径。

### 影响文件

- `app/ios/Runner/EngineRuntime.swift`
- `app/ios/RunnerTests/EngineRuntimeTests.swift`
- `app/ios/Runner.xcodeproj/project.pbxproj`

## 5. 变更记录模板

```md
## YYYY-MM-DD

### 新证据
-

### 结论变化
-

### 影响文档
- [ ] 01-open-source-landscape.md
- [ ] 02-candidate-evaluation.md
- [ ] 03-dsh-integration-boundaries.md
- [ ] 04-target-architecture.md
- [ ] 05-protocol-security.md
- [ ] 06-roadmap-and-acceptance.md
- [ ] 07-sources-and-method.md

### 未决事项
-
```
