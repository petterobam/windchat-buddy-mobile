# 09. `windchat-buddy-mobile` 双端交付方案

> 状态：Flutter 移动工程已导入，Android arm64 debug 已构建；iOS 构建与真机回归待完成
> 目标仓库：`git@codeup.aliyun.com:62a01348a61bf880d4ca986c/aigc/windchat-buddy-mobile.git`
> 当前 Desktop 内核：DSH `0.2.2-rc.5+windbuddy.1`
> 平台目标：iOS 与 Android 同一产品需求、同一协议版本、同一发布节奏；iOS 不做只读 PWA 替代
> 说明：2026-12-01 已完成 `dsh-Go v1.6.1` 源码导入、WindChat Auth 接入、设置入口和 Android debug 构建；CI 与签名配置尚未开始

## 1. 为什么必须使用独立移动端仓库

`windchat-buddy-mobile` 不应作为 `windchat-buddy` Desktop 仓库里的一个 workspace：

- iOS 需要 Xcode、CocoaPods/Swift Package、Provisioning Profile 和 macOS 构建机；
- Android 需要 JDK、Android SDK/NDK、Gradle 和签名 keystore；
- App Store/Google Play/国内安卓商店的发版周期与 Desktop 不同；
- 移动端需要自己的崩溃、推送、权限、后台生命周期和隐私清单；
- 移动端可以独立迭代协议层，而不影响 Desktop 的 Yarn workspace 和 Electron 打包；
- 未来可以把协议包发布成版本化 npm 包供 Desktop Host 和移动端共同使用。

`windchat-buddy` 仓库保留 Host 插件、配对授权、推送事件和 Desktop 对接文档；本仓库拥有 App、原生工程、SDK 适配、签名和商店发布。

## 2. 技术基线

### 2.1 客户端

已选：

- **Flutter 3.50.1 / Dart `^3.13.4`**
- 上游 `ccch1mneyyy/dsh-Go v1.6.1` Fork，AGPL-3.0
- Android：JDK 21、Android SDK/NDK 28.2.13676358、Gradle 9.3.1、AGP 9.1.1
- iOS：Xcode、CocoaPods/Swift Package Manager、Keychain、APNs、Local Network
- WindChat Auth：AIGC Auth App ID `18`，WebView 回调 `windchatbuddy://auth/callback`
- 安全存储：`flutter_secure_storage`，配对凭证按 WindChat 用户 ID 分区
- WebRTC：`flutter_webrtc`
- 协议：`packages/dsh_remote`，复用 DSH Remote 设备配对、Relay/P2P/TURN、Host pin

不建议：

- 只用 WebView 套壳：无法稳定提供后台、推送、音视频和离线体验；
- 继续维护 RN/Expo 原型作为主工程：当前已经选定并导入了可运行的 Flutter 客户端；
- 让 iOS 和 Android 各自维护一套协议/状态机：会造成审批、断线和消息幂等语义分叉。

### 2.2 仓库结构

```text
windchat-buddy-mobile/
  app/
    lib/
      windchat/                 # Auth、secure session、账号隔离
      ui/windchat/              # 登录页、账号卡片
      ui/remote/                # 配对、远程主机、会话入口
      ui/settings/              # 设置首页入口
      remote/relay/             # DSH Remote 后端适配
      state/                    # hosts、session、workspace、审批、问题
    android/                    # Gradle、Manifest、Keystore 适配
    ios/                        # Xcode、entitlements、Keychain 适配
  packages/
    dsh_remote/                 # DSH Remote 协议与传输
    dsh_client/                 # DSH 协议客户端
    dsh_tavern/                 # 上游业务模块
  runtime/                      # 可选本地 DSH 运行时
  docs/                         # 调研、架构、交付、实现记录
  tooling/                      # APK、构建号、许可证和诊断工具
```

### 2.3 工具链

- Flutter：`3.50.1`
- Node：仅上游工具/文档生成使用，`^24.22.3` 或 `>=26.13.1`
- Yarn：`4.18.0` through Corepack（仅上游工具链）
- Android：`flutter build apk --debug --flavor arm64`
- 测试：`flutter analyze --no-fatal-infos` 与 `flutter test`
- 本机 macOS 测试需要 `DSH_TEST_FONT_DIR` 指向可用的 CJK 字体目录

## 3. iOS/Android 能力矩阵

| 能力 | iOS | Android | P0 |
| --- | --- | --- | --- |
| 设备配对/设备撤销 | Keychain + 原生签名 | Keystore + 原生签名 | 是 |
| DSH Session/Workspace | 原生 API 客户端 | 原生 API 客户端 | 是 |
| 审批/问题回答 | 原生卡片 | 原生卡片 | 是 |
| 消息/群聊 | Messenger API + APNs | Messenger API + FCM/OEM | 是 |
| 会议音频 | AVAudioSession + WebRTC | AudioFocus + WebRTC + 前台服务 | 是 |
| 观看电脑投屏 | WebRTC receiver | WebRTC receiver | 是 |
| 手机摄像头 | WebRTC | WebRTC | P1 |
| 手机屏幕共享 | ReplayKit/广播扩展 | MediaProjection + 前台服务 | P2 |
| 本地 DSH 引擎 | 用户可选；arm64 Simulator/真机必须保留，阻塞发布 | 用户可选；必须保留，阻塞发布 | 是 |
| 深度链接 | Universal Links | App Links | 是 |
| 离线缓存 | SQLite/文件缓存 | SQLite/文件缓存 | 是 |
| 后台长连接 | 只在受支持场景保持；依赖 APNs 唤醒/通知 | 前台服务仅用于明确的活跃场景；后台依赖 FCM/OEM | 按场景 |

## 4. iOS 专项

### 4.1 必须配置

- `NSLocalNetworkUsageDescription`：首次局域网连接时向用户解释用途；
- 如使用 Bonjour/mDNS 发现：声明对应的 `NSBonjourServices`；
- ATS：优先使用系统信任的 TLS 证书；不要为了自签证书打开 `NSAllowsArbitraryLoads`；
- Universal Links：`windbuddy://meeting/<code>` 和 `https://.../meeting/<code>` 双入口；
- Keychain：设备私钥/refresh token 使用可访问性和生物识别策略；
- Privacy Manifest：说明通知、麦克风、网络、文件、诊断数据用途；
- 后台音频：只有会议/语音场景声明音频后台模式，不能用来维持后台数据长连接。

### 4.2 限制与策略

- iOS 不允许像 Android 一样无限期后台运行任意 Socket；App 进入后台后应依赖服务端推送，回到前台再重连并读取基线；
- 标准 APNs 通知用于“需要审批/任务完成/会议邀请”；不要为了实时性使用不合规的 PushKit；
- 私有 CA 的局域网入口需要原生 URLSession/WebSocket 层显式信任固定，或使用公网/企业受信证书；
- iOS 文件保存使用系统 document picker / Files，不静默写入应用私有目录外的路径；
- 会议屏幕观看需要验证 WebRTC 解码、音频路由、锁屏和来电中断。

### 4.3 iOS 验收

- 真机：Local Network、ATS、Keychain、APNs、Universal Links；
- 蓝牙耳机、有线耳机、静音开关、锁屏、来电中断；
- 冷启动、从后台恢复、App 被系统回收后重新登录/恢复配对；
- 旧设备/旧 iOS 版本的最低系统门槛。

## 5. Android 专项

### 5.1 必须配置

- `usesCleartextTraffic=false`；只允许 HTTPS/WSS；
- 网络变更监听（Wi-Fi/5G）和重连；
- Keystore-backed SecureStore；
- 通知渠道、Android 13+ 通知权限；
- Android 14+ 前台服务类型和权限（音频/麦克风/数据同步按实际场景选择）；
- FCM 或国内 OEM 推送通道；
- App Links（`https://.../meeting/<code>`）；
- 文件选择使用 Storage Access Framework/MediaStore，不申请不必要的全盘存储权限。

### 5.2 限制与策略

- Doze/省电模式会冻结后台 WebSocket；不要依赖长期后台链路；
- 会议音频/屏幕共享需要明确前台服务常驻通知；
- 后台恢复要重新读取 `session.follow`/`state`，不假设断线期间事件完整；
- 旧 WebView/系统版本不能成为核心链路依赖；原生 API 客户端优先；
- 不同厂商的推送到达率要分开统计，不能只以 FCM 成功率代表全部用户。

### 5.3 Android 验收

- Android 8/10/12/13/14+ 的权限与通知行为；
- 小米/华为/OPPO/vivo 等国内设备的后台/推送；
- 锁屏、息屏、Wi-Fi/5G 切换、蓝牙耳机；
- 前台服务、通知权限、Keystore、App Links；
- 低内存/进程被杀后的恢复。

## 6. 推送设计

推送是双端一致的能力，但不能假设同一底层：

```text
Host / Buddy Cloud
  ├─ APNs ──────────────── iOS
  ├─ FCM ──────────────── Android 海外/GMS
  ├─ 华为/小米/OPPO/vivo ─ Android 国内
  └─ 应用内 WebSocket/轮询 ─ 前台补偿
```

推送 payload 默认只包含：

```json
{
  "type": "approval-waiting",
  "hostId": "host_...",
  "sessionId": "session_...",
  "title": "有任务等待确认",
  "riskLevel": "medium",
  "deepLink": "windbuddy://session/..."
}
```

默认不发送 Prompt、工具输出、文件路径或会议字幕正文。用户可在“设置 → 通知”中选择是否显示摘要。

推送设备注册必须与登录账号、设备 ID、平台和 App 版本绑定；退出登录或撤销设备后，服务端立即删除/失效对应 token。

## 7. 会议与音频

- 复用 `aigc-wind-chat` 的会议控制面、短时 TURN 凭据和 WebRTC 信令；
- 音频 mesh 继续使用“较小 participant id 发起 offer”的既有规则；
- 手机 P0 只加入音频 + 观看桌面投屏；
- iOS 使用 AVAudioSession，Android 使用 AudioFocus/前台服务；
- 手机屏幕共享、摄像头和会议录制不进入 P0；
- 会议邀请使用 Universal Links/App Links，不接受未登录匿名入口；
- 屏幕帧不经过 DSH Relay 或消息服务。

## 8. 构建与 CI

### 8.1 共享检查

```text
yarn lint
yarn typecheck
yarn test
yarn build:shared
```

### 8.2 Android

- Linux runner
- JDK 21
- Android SDK/NDK
- Gradle cache
- 签名作为 CI secret，不进入仓库
- 产物：AAB/APK、mapping、symbols（用于崩溃还原）

### 8.3 iOS

- macOS runner + Xcode
- CocoaPods/SPM 依赖缓存
- Apple Development/Distribution 证书与 Provisioning Profile 通过 secret 注入
- 构建 Simulator 测试 + Archive
- 产物：xcarchive、dSYM、TestFlight/App Store 上传凭证

如果 Codeup 不能提供 macOS runner，必须单独使用 macOS CI（例如公司 Jenkins Mac、Xcode Cloud 或其他受控 macOS 环境），不能把“Linux Android CI”误认为双端 CI。

### 8.4 发布门禁

- iOS/Android 两端协议 capability 列表一致；
- DSH 内核版本与移动端兼容矩阵一致；
- Host 插件版本、Relay 协议版本和 App 版本互相可拒绝；
- 设备撤销、token 过期、重放、证书变化测试通过；
- 隐私政策、权限说明、隐私清单、第三方 SDK 清单通过审核；
- 任何一端不满足条件，不允许把双端版本标记为同一稳定 Release。

## 9. 开发顺序

1. 固化已导入的 Flutter 工程、WindChat Auth 和账号分区安全存储；
2. 建立 Android debug build（已完成）和 iOS simulator build；
3. 验证已发布的 `windchat-buddy-mobile` 官方工具插件和 DSH Remote 配对（MIT，保留归属）；
4. 实现 Host 插件配对、设备撤销和 owner-device Peer；
5. 实现 Session/Workspace 基础页；
6. 接入审批/问题、通知和后台恢复；
7. 接入 Messenger API；
8. 接入会议音频 + 观看投屏；
9. 双端真机验收、商店隐私/权限材料、灰度发布。

## 10. 明确不做的事

- 不修改 `deepseek-harness/`；
- 不把 iOS 本机模式静默降级为仅远程构建；
- 不把 PWA 作为长期唯一 iOS 方案；
- 不把 WebView 当作核心会话/审批实现；
- 不把 `dsh-Go`/`DSHBox` 主体复制进闭源仓库；
- 不把浏览器 Cookie、启动 token 或长期 refresh token 写进 URL/日志；
- 不在未经用户明确确认时执行签名、打包或商店发布。
