# 02. 重点候选深入评估

> 2026-12-01 选型更新：本文保留候选比较与风险证据。最终选择不是继续新建 RN 原型，而是 Fork `ccch1mneyyy/dsh-Go v1.6.1` 为 `windchat-buddy-mobile`（Flutter/AGPL-3.0），并将 `liguobao/ds-harness-remote` Fork 为官方工具插件 `dsh-windchat-buddy-mobile`（MIT）。当前实现见 [10-selected-mobile-implementation.md](10-selected-mobile-implementation.md)。

> 目的：判断“直接 Fork、抽取模块、协议参考、仅做 UX 参考”四种集成方式
> 事实基线：2026-12-01；具体版本与开放 Issue 以 [07-sources-and-method.md](07-sources-and-method.md) 记录为准

## 1. 评估维度

| 维度 | 权重 | 判断问题 |
| --- | ---: | --- |
| DSH 能力覆盖 | 30% | 是否能可靠操作会话、工作区、审批、问题、文件和历史 |
| 技术可控性 | 25% | 是否有清晰协议、可替换服务、可测试边界，不依赖 DOM 或私有黑盒 |
| 许可证与商业集成 | 15% | 是否允许闭源分发、修改、再发布和静态/动态链接 |
| 维护活跃度 | 15% | 近期提交、Release、Issue 响应、兼容版本记录 |
| 移动体验 | 10% | 原生交互、后台生命周期、推送、离线、输入法、弱网 |
| 部署与运维 | 5% | 是否需要账号服务器、Relay、TURN、证书、推送基础设施 |

这是工程适配评分，不是安全审计或性能基准。

## 2. `liguobao/ds-harness-remote`

### 2.1 事实画像

- GitHub：<https://github.com/liguobao/ds-harness-remote>
- 许可证：MIT
- 当前 Release/tag：`v0.6.8`；源码 HEAD 已继续推进；文档基线为 Harness `0.2.3-alpha.3`
- 代码主语言：TypeScript（约 11.9MB GitHub linguist 统计），另有 Kotlin、Swift、CSS、Shell
- 移动端：React Native / Expo；Android 正式安装包、HarmonyOS、iOS TestFlight；Android/iOS 共用协议与状态层
- 桌面/浏览器：原生 DSH 插件 + Web/浏览器扩展
- 核心协议：官方 Typert Remote carrier；`/api/remote.mux` 上的 unary、stream 和双向事件；兼容 Harness `0.2.2` 的 `remote-access` / Session 新 API
- 加密：Noise IK（X25519 / ChaCha20-Poly1305 / SHA-256），Host/Client 设备身份固定并校验
- 网络：`LAN -> P2P -> TURN -> Relay`，Host 只建立出站连接

### 2.2 已覆盖的 DSH 能力

根据其 Android README 和协议文档，客户端已经覆盖：

- 浏览、创建、fork、重命名、归档/恢复 Session；
- 读取历史和实时 Session 帧；
- 发送文本/图片 Prompt；
- 取消生成、分页历史、选择模型和 reasoning effort；
- 创建、重命名、删除、重排 Workspace；
- 回答审批和用户问题；
- 读取工作区文件、预览和保存文件；
- 远程终端；
- 断线后的重连和 Session 重新打开；
- 多客户端并发连接，RPC/事件按连接隔离；
- 可选 CodeX/ACP 数据面与其他 Agent 后端。

这些能力正好覆盖“操作电脑端工作区会话”的主体。

### 2.3 可以直接复用的部分

建议按以下优先级抽取，而不是直接把整个仓库复制进 Desktop：

| 模块 | 复用方式 | 说明 |
| --- | --- | --- |
| `packages/protocol` | 直接依赖/保留 MIT 归属 | 协议版本、能力协商、帧 schema、错误码 |
| `packages/client-core` | 直接依赖或 vendor | Session/Workspace 状态、连接生命周期、事件折叠 |
| `packages/crypto` + `packages/webrtc` | 直接依赖或 vendor | Noise 握手、设备密钥、P2P/TURN/Relay 适配 |
| `packages/app-core` | 作为 RN 页面/状态层基础 | 聊天、工作区、审批、问题、文件等移动状态 |
| `apps/android` | 作为 Spike 壳或产品原型 | Expo/RN 工程、原生通知、系统选择器、Keystore |
| `packages/plugin` | 研究 Host 侧接入 | 与官方 Typert Gateway 的桥接、能力发现、事件转发 |
| 自有 Remote Server | 不直接复用其托管服务 | 需要替换为有风 Buddy 的账号、Relay、TURN 和审计 |

### 2.4 主要风险

1. **账号与 Relay 绑定**：候选项目有自己的 Remote Server 和设备注册体系。接入有风 Buddy 时要替换或代理认证，不能把两套账号同时暴露给用户；官方 `/connect` 创建的是 owner Peer，不能直接替代设备级授权。
2. **开放 Issue 显示移动端稳定性仍在收敛**：2026-11-27 至 2026-12-01 可观察到长连接关闭、P2P lease 续租、Session 全量扫描、Android 切后台/息屏后 WebRTC DataChannel 被冻结、`workspaceFiles/read` 路径拒绝、移动端 `present` 文件卡不显示等问题。不能把“项目有 Release”误认为“生产稳定”。
3. **iOS 非正式发布**：TestFlight 内测不代表可以上架；iOS 后台、Keychain、APNs、WebRTC 音频路由、Local Network 权限仍需独立验收。Android 的 FCM/国内 OEM 推送和后台保活也不能直接复用 iOS 逻辑。
4. **体量与构建复杂度**：完整原生客户端包含大量业务/原生/多平台代码，直接 Fork 会引入较高的上游跟踪成本。
5. **产品界面不是有风 Buddy**：品牌、设计语言、IM/会议入口和账号流程都要重做，不能只替换图标。

### 2.5 结论

**最适合作为“DSH 远程控制内核 + iOS/Android 共享客户端核心”的 MIT 基线。**
建议先以原型方式运行，验证当前 Desktop 的 `0.2.2-rc.5`，再抽取协议/传输/客户端核心，避免直接整体 Fork 造成长期分叉。官方 `remote-access` 和 `/connect` 应作为协议边界，而不是把候选项目的旧 ApiProxy 或自定义业务协议固化进新 App。

---

## 3. `saya-ch/dsh-mobile`

### 3.1 事实画像

- GitHub：<https://github.com/saya-ch/dsh-mobile>
- 许可证：Apache-2.0
- 插件当前版本：`0.9.4`（2026-11-30）
- Android App：`0.8.5`，与插件独立发版
- iOS/iPadOS：主路径是 PWA/主屏幕 Web App（iOS 18.4+ 才支持其 Web Push 目标）
- 平台：Android 10+；iPhone/iPad PWA；Windows 10/11 x64 预览；浏览器
- 形态：DSH 插件 + 独立 HTTPS 网关 + 移动网页/Android WebView
- 连接：局域网 HTTPS、Tailscale Funnel、cpolar、cloudflared、自建 FRP、自有反向代理、iroh（实验）
- 附加能力：二维码/链接/密钥配对、设备管理、移动布局、Web Push、诊断、扩展系统和第三方插件适配

### 3.2 适合复用的部分

| 模块/设计 | 价值 | 建议 |
| --- | --- | --- |
| 局域网 HTTPS 网关 | 新版 DSH 已支持具体本机 IP + TLS，但设备配对、来源网络、Cookie/Token 边界仍需网关 | 作为 Host 插件安全模型参考 |
| 配对二维码、短时配对码、设备撤销 | 用户体验接近消费级产品 | 直接吸收到 Buddy Mobile Host 插件 |
| 远程通道抽象 | Tailscale、FRP、cloudflare、cpolar、反向代理、iroh 的统一状态和诊断 | 参考其通道状态机，但只保留有风 Buddy 需要的两到三种 |
| 移动页面适配 | 会话抽屉、工具详情、设置、提问卡片、输入栏和软键盘处理 | 作为 PWA 回退和 WebView 分支 |
| Web Push | iPhone/iPad PWA 的主屏幕通知，不依赖原生 App | 仅作为 iOS 原生 App 的回退/应急方案，不作为长期主路径 |
| 扩展/自定义资源 | 手机端通过 DSH agent 修改 CSS/JS/扩展，适合快速试验 | 不适合作为核心协议；可参考其热更新与版本校验 |
| 第三方插件兼容 | 明确移动端插件适配、路径放行和错误分类 | 用于处理业务插件在移动端的渲染退化 |

### 3.3 主要风险

1. **WebView/网页为主**：对于消息、会议、后台音频、推送、深度链接、离线缓存和原生账号体系，仍需要额外的原生层。
2. **通道组合太多**：Tailscale、FRP、cloudflared、cpolar、反向代理、iroh 同时维护，会增加部署、证书、诊断和合规成本；有风 Buddy 首版应缩减。
3. **插件和 App 版本独立**：必须建立最低 App 版本、插件版本和能力协商，否则很容易出现“插件更新了但手机端仍是旧页面”的问题。
4. **网页安全边界依赖网关**：必须验证 Host/Origin、Cookie、来源网段、TLS、设备凭据和第三方插件路径，不能只靠前端隐藏入口。
5. **不是原生的 DSH API 客户端**：如果产品目标包含高质量审批、后台任务、低延迟流和深度 IM/会议整合，最终仍需要原生协议层。

### 3.4 结论

**最适合作为 PWA/WebView 回退、配对网关、推送和通道管理的参考。**
如果首发要最快覆盖 iPhone/iPad，可先采用其 PWA 思路作为临时回退；但产品目标已明确 iOS 与 Android 双端兼容，长期必须有原生 iOS App，不应把它作为唯一架构。

---

## 4. `zexadev/dsh-tether`

### 4.1 事实画像

- GitHub：<https://github.com/zexadev/dsh-tether>
- 许可证：MIT
- 当前 Release：`v0.1.36`（2026-11-30）
- 技术：Rust/Tauri sidecar + iroh QUIC；Android 原生壳 + WebView；iOS 未签名测试版
- 连接：6 位码配对，iroh 打洞直连；失败退回 Relay，Relay 只转发密文
- 特色：不注册账号、不架服务器；Android 本地模式内置 DSH

### 4.2 可复用的设计

- 6 位码首次配对与设备身份固定；
- 直连优先、Relay 回退的传输状态机；
- 手机本地回环代理，把 DSH Web UI 注入 WebView；
- 路径选择与连接状态展示（直连/中转）；
- “手机端不运行通用 shell，只代理 Host 上的 DSH” 的权限边界。

### 4.3 风险与限制

- 项目仍很年轻，Android/iOS 真机验收范围有限；
- 依赖 iroh 地址发现与公共 Relay，企业网络/国内网络可达性需要实测；
- WebView 架构同样不解决原生 IM/会议和深度推送；
- 本地运行模式引入 Node/DSH 运行时、包体和 Android 生命周期问题，不是本项目 P0 的需求。

### 4.4 结论

**作为 P2P/私有网络备选传输参考，不作为首发唯一架构。**
如果法务/安全要求“不经过中心服务器”或企业客户要求纯内网，可基于 iroh 设计一条可选通道。

---

## 5. `ccch1mneyyy/dsh-Go`

### 5.1 事实画像

- GitHub：<https://github.com/ccch1mneyyy/dsh-Go>
- 许可证：AGPL-3.0
- 当前 Release：`v1.6.1`（2026-12-01）
- 技术：Flutter/Dart 主体，Android/iOS/HarmonyOS 多平台，内部有本地 DSH 运行环境和远程连接
- 特色：桌宠、语音、通知、本机引擎、任务状态、远程主机切换、插件生态
- 规模：GitHub 语言统计约 47.8MB Dart、10.5MB JavaScript、5.75MB Kotlin；APK 约 233MB

### 5.2 适合研究的内容

- 移动端如何呈现 Agent 运行中、等待审批、完成和失败；
- 手机本地引擎与远程 Host 的统一入口；
- 多电脑切换、连接状态、长任务通知和桌宠反馈；
- 如何把 DSH 的能力映射成移动导航。

### 5.3 为什么不适合直接作为底座

- **AGPL-3.0**：如果分发修改后的客户端或提供网络服务，可能触发源代码开放义务；需要法务明确评估。
- **规模过大**：Flutter + 多平台原生 + 本地运行时，和“连接桌面 Buddy”的轻量目标不一致。
- **维护面大**：大量开放 issue、快速迭代和自定义能力；直接 Fork 后很难跟上。
- **产品耦合**：桌宠、本机引擎和第三方生态会分散项目重点。

### 5.4 结论

**只做 UX/功能参考。**
除非公司明确接受 AGPL 或作者提供其他授权，否则不要把 `dsh-Go` 作为商业客户端主体。

---

## 6. 官方实验 Liveshare

- 包：`@deepseek-ai/dsh-experimental-liveshare`
- 当前内核状态：默认 Web profile 不包含，属于 opt-in bundle
- 能力：通过独立 Liveshare Relay 分享 owner 的 Session，支持 `view`/`write`、fork 开关、受限文件工具、插件方法白名单
- 重要限制：默认用于共享观看/协作，不等于完整的移动 owner 客户端；共享写权限、PTC 沙箱、插件方法授权和最终快照验证仍有未完成项
- 对本项目的价值：参考 Relay、`share-viewer` principal、服务端身份、访问快照、断线恢复和审计设计；不要把 Liveshare 直接改造成有风 Buddy 移动端

## 7. 其他项目

### 7.1 `Blank-not-black/dsh-Remote`

- MIT、Capacitor/Web UI、局域网/Tailscale、多服务器选择、离线缓存、文件传输。
- 适合参考“网关 + 离线消息 + 多端连接”的轻量实现。
- 不建议直接承担原生 IM/会议与 DSH 协议深度整合。

### 7.2 `WSK-build/DSHBox`

- GPL-3.0、Android 原生、本地运行 DSH、终端/文件/浏览器/手机操控。
- 适合研究 Android 上运行 DSH 的容器、文件系统和系统能力。
- 与“连接电脑端 Buddy”目标不一致，且 GPL 约束较大。

### 7.3 `april-jk/dsh-mobile-plugin`

- MIT、极小体积，包含 QR 配对、E2EE、Relay client、设备管理。
- 适合快速理解配对和 Relay 握手；但维护、功能和兼容范围都有限。

### 7.4 `xiazhi88/dshgo`

- MIT、局域网 HTTPS + Tailscale、密码闸门、令牌注入、二维码、移动 App。
- 其“密码/令牌必须在注入启动 token 之前校验”“改密码轮换签名密钥”等安全思想值得借鉴。
- 但 2026-09-18 后无提交，不能作为活跃基础。

## 8. 综合决策

### 8.1 不建议“整仓 Fork 一个项目然后加 IM/会议”

原因：

- 每个候选的账号、网络、WebView、移动页面和业务状态都高度耦合；
- 同时维护 DSH 协议、IM、会议和自有品牌会出现三套生命周期；
- AGPL/GPL 项目会改变分发策略；
- 候选项目的移动 UI 不是有风 Buddy 的信息架构。

### 8.2 推荐“内核复用 + 自有产品壳”

```text
                 ┌─────────────────────────────┐
                 │ wind-buddy-mobile（自有）    │
                 │ 品牌 / 导航 / 账号 / 消息会议 │
                 └──────────────┬──────────────┘
                                │
             ┌──────────────────┴──────────────────┐
             │                                     │
   ┌─────────▼─────────┐                 ┌─────────▼─────────┐
   │ DSH Client Core    │                 │ Buddy Cloud Client │
   │（MIT 参考/抽取）   │                 │（现有 IM/会议 API）│
   └─────────┬─────────┘                 └─────────┬─────────┘
             │                                     │
   ┌─────────▼─────────┐                 ┌─────────▼─────────┐
   │ E2EE Remote Tunnel │                 │ aigc-wind-chat     │
   │（自有 Relay/TURN） │                 │ Auth/IM/Meeting    │
   └─────────┬─────────┘                 └────────────────────┘
             │
   ┌─────────▼─────────┐
   │ Buddy Mobile Host  │
   │ DSH 官方 Gateway   │
   └───────────────────┘
```

### 8.3 许可证策略

| 来源 | 许可证 | 建议 |
| --- | --- | --- |
| `liguobao/ds-harness-remote` | MIT | 可用于商业产品；保留版权、许可证和第三方声明，记录抽取的 commit |
| `saya-ch/dsh-mobile` | Apache-2.0 | 可用于商业产品；保留 NOTICE、修改说明、专利/商标边界 |
| `zexadev/dsh-tether` | MIT | 可用于传输研究；保留归属 |
| `dsh-Go` | AGPL-3.0 | 不进入闭源客户端主体；仅做行为/UX 参考，必要时单独评估 |
| `DSHBox` | GPL-3.0 | 不进入闭源客户端主体 |
| `april-jk` / `xiazhi88` | MIT | 可用于小范围参考；仍需核对依赖许可证 |
| DSH 上游 | MIT | 通过官方扩展点集成，保持子模块不可修改 |

> 许可证不是只看仓库根目录：还要审计二进制依赖、字体、图标、第三方 SDK、WebView 内置资源和会议/推送 SDK 的许可证。
