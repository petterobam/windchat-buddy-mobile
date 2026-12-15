# 10. 已选移动端实现与集成说明

> 状态：Android 0.1.2 debug 与 iOS 0.1.2 TestFlight 构建已进入体验验收；消息、会议、文档 Web 工作区已接入
> 更新日期：2026-12-03
> 本仓库：`windchat-buddy-mobile`（Codeup）
> 桌面端仓库：`windchat-buddy`（仅保留 Desktop/Host 对接）

## 1. 最终选型

### 1.1 电脑端官方工具插件

| 项目 | 值 |
| --- | --- |
| 上游 | `liguobao/ds-harness-remote` |
| Fork | `petterobam/dsh-windchat-buddy-mobile` |
| 插件名 | `dsh-windchat-buddy-mobile` |
| 插件 ID | `windchat-buddy-mobile` |
| 类型 | 官方工具插件（官方工具 / tool） |
| 市场摘要 | 客户端 |
| 当前版本 | `0.1.8` |
| 许可证 | MIT，保留上游版权和来源 |
| OSS | `https://aigc-oss.huacemedia.com/upload/wind-chat/plugins/dsh-windchat-buddy-mobile/0.1.8.zip` |
| SHA-256 | `ba8be6ee76515a87ffa15917093731d7e60d466209948ece2a1229427130a7ad` |

电脑端安装该插件后，在插件设置中生成二维码。插件负责 DSH Remote 协议、Host 出站连接、设备配对和会话 RPC；手机端不直接改 DSH 内核。

### 1.2 移动客户端

| 项目 | 值 |
| --- | --- |
| 上游 | `ccch1mneyyy/dsh-Go` `v1.6.1`，commit `9dd1671fb78051451efda7fcee6e5eff98bd5e62` |
| Fork | `petterobam/windchat-buddy-mobile` |
| 本仓库产品名 | 有风 Buddy Mobile |
| 客户端技术 | Flutter/Dart |
| 协议 | 复用 `ds-harness-remote` 的 DSH Remote 设备配对与传输协议 |
| 许可证 | AGPL-3.0；必须保留源码、许可证和第三方声明 |
| Android 包名 | `com.huace.windchatbuddy.mobile` |
| 当前版本 | `0.1.2` |

`dsh-Go` 包含完整的 DSH Remote 客户端、会话页面、工作区入口、审批、问题、文件、终端、通知、WebRTC 与安全存储。选择整仓 Fork 而不是从零重写，是为了先复用已跑通的远程能力，再逐步替换品牌、账号、设置布局和消息/会议模块。

## 2. 集成架构

```text
┌──────────────────────────┐
│ 有风 Buddy Mobile        │
│ Flutter (iOS/Android)    │
│                          │
│  WindChat Auth           │
│  DSH Remote client       │
│  Session/Workspace UI    │
└────────────┬─────────────┘
             │ DSH Remote protocol
             │ Loopback / LAN / P2P / TURN / Relay
┌────────────▼─────────────┐
│ 电脑端有风 Buddy          │
│ dsh-windchat-buddy-mobile│
│ official tool plugin     │
└────────────┬─────────────┘
             │ Typert / DSH Gateway
┌────────────▼─────────────┐
│ DeepSeek Harness kernel  │
│ sessions / projects /    │
│ workspace / approvals    │
└──────────────────────────┘
```

消息和会议后续直接接入 `aigc-wind-chat` 的现有服务端 API；电脑端只负责 DSH 控制面，不成为手机消息/会议的唯一中转。

## 3. 登录与账号

移动端使用 Desktop 同一套 AIGC Auth：

- Auth Origin：`https://aigc-auth.huacemedia.com`
- API Base：`https://aigc-auth.huacemedia.com/aigc-auth/api/v1`
- App ID：`18`
- 登录页：`https://aigc-auth.huacemedia.com/aigc-auth/login`
- 回调：`windchatbuddy://auth/callback`

登录流程：

1. 手机打开内置 WebView 登录页。
2. 用户在登录页完成飞书/账号密码登录。
3. Auth 回调到 `windchatbuddy://auth/callback?access_token=...&refresh_token=...`。
4. WebView 在交给系统处理前截获回调，丢弃自定义 scheme 导航。
5. App 调用 `/auth/me?appId=18` 校验身份。
6. `access_token`、`refresh_token` 和展示用用户资料写入 `flutter_secure_storage`；Android 使用 Keystore，iOS 使用 Keychain。
7. Token 过期时通过 `/auth/refresh` 轮换；用户资料缓存在安全存储中，断网时仅用于展示，不当作新授权。

禁止：

- 将 Cookie、access token、refresh token 放入日志、崩溃报告、二维码或普通 `SharedPreferences`；
- 把 DSH 配对 token 与 WindChat 登录 token 混成一个凭证；
- 把桌面浏览器 Cookie 当作长期手机凭证。

## 4. 配对与凭证归属

DSH Remote 的配对是独立的设备授权，安全边界与 WindChat 登录不同：

- WindChat 登录证明“手机属于哪个有风用户”；
- DSH Remote 配对证明“这台手机可以控制哪台电脑”；
- 两者不能互相替代。

本实现做两层绑定：

1. 扫描电脑二维码前必须登录 WindChat；配对请求附带 WindChat 稳定用户 ID 作为账户归属元数据。
2. DSH Remote 的设备身份私钥、Host pin、access token、refresh token 通过 `AccountScopedSecretStore` 按 WindChat 用户 ID 分区后写入安全存储。切换账号不会看到另一个账号的配对电脑；重新登录原账号可恢复。

配对完成后，手机保存电脑的 Host 指纹并要求首次确认，后续指纹变化会失败关闭，避免中间人替换电脑。

## 5. 当前 UI 调整

- 设置首页的主机分组新增“有风 Buddy 移动端”，副标题为“连接电脑端，操作项目、工作区与会话”。
- 进入后顶部显示有风 Buddy 账号：登录、当前用户、离线状态、退出和切换账号。
- 登录后显示“连接电脑”卡片，入口文案为“扫描电脑二维码”，并明确提示二维码在电脑端“有风 Buddy 移动端”插件设置中。
- 已有远程主机、SSH、会话与工作区页面继续复用 `dsh-Go` 的原生能力。
- App 启动名称、Android 包名、iOS 显示名改为 `有风 Buddy Mobile`；内部 Dart package 仍保留 `dsh_app` 以降低一次性重构风险。

### 5.1 已跑通界面截图

以下截图来自 Android 36 arm64 模拟器；WLAN 真机截图保存在 `physical-*.png`。均使用 `com.huace.windchatbuddy.mobile` debug APK：

| 欢迎页 | 设置入口 |
| --- | --- |
| ![有风 Buddy Mobile 欢迎页](assets/mobile/welcome-zh.png) | ![设置中的有风 Buddy 移动端入口](assets/mobile/settings-hosts-zh.png) |

| 账号与连接页 | AIGC Auth 登录页 |
| --- | --- |
| ![有风 Buddy 账号与 DSH Remote 连接页](assets/mobile/remote-account-zh.png) | ![有风 Chat 登录页](assets/mobile/login-zh.png) |

WLAN 真机（OnePlus 7 Pro / Android 12）：

| 设置入口 | 连接页 | 登录页 |
| --- | --- | --- |
| ![真机设置入口](assets/mobile/physical-settings-hosts-zh.png) | ![真机连接页](assets/mobile/physical-remote-account-zh.png) | ![真机登录页](assets/mobile/physical-login-zh.png) |

![真机完成飞书登录后的账号状态](assets/mobile/physical-account-signed-in-zh.png)

## 6. 本机 Android 调试

已验证环境：

```text
Flutter 3.50.1
JDK      Android Studio JBR 21
Android  OnePlus 7 Pro, Android 12 / API 31, arm64
ADB      ~/Library/Android/sdk/platform-tools/adb
```

构建：

```bash
export PATH=/Users/oyjie/tools/flutter/bin:$PATH
export JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home'
export ANDROID_HOME="$HOME/Library/Android/sdk"
export PUB_HOSTED_URL='https://pub.flutter-io.cn'
export FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'

cd app
flutter pub get
flutter build apk --debug --flavor arm64
```

安装：

```bash
ADB=~/Library/Android/sdk/platform-tools/adb
APK=app/build/app/outputs/flutter-apk/app-arm64-debug.apk
"$ADB" -s 192.168.3.129:42397 install --no-streaming -r -g "$APK"
"$ADB" -s 192.168.3.129:42397 shell monkey \
  -p com.huace.windchatbuddy.mobile \
  -c android.intent.category.LAUNCHER 1
```

本机网络限制的处理记录：

- Gradle wrapper 使用 `gradle-9.3.1-bin.zip`，AGP 最低需 `9.1.1`；
- Gradle 依赖走阿里云 Maven 镜像；
- `sqlite3` 原生资产从 GitHub Release 下载不稳定时，需要预先填充 `.dart_tool/hooks_runner/shared/sqlite3/build/download-*/`，文件 SHA-256 必须与 package 中的清单一致；
- 构建产出约 161 MB，无线 ADB 安装时间较长；设备锁屏时部分厂商 ROM 会阻止安装完成，调试前需解锁。
- Android 36 arm64 模拟器与 WLAN 真机均已完成界面巡检。
- 上游 DSH Go 更新源保持关闭。App 只读取有风 Buddy Mobile 自己的固定清单 `https://aigc-oss.huacemedia.com/upload/wind-chat/install/mobile/update.json`；Gradle 包名固定为 `com.huace.windchatbuddy.mobile`，清单同时约束 APK 的 SHA-256、包名和签名证书 SHA-256。

### 应用内更新

`tooling/release-android.sh` 发布时会同时生成并上传：

- `latest.json`：有风 Chat 产品页读取的展示清单；
- `update.json`：App 内更新读取的 schema 1 清单；
- 固定 APK 地址和按版本/构建号归档的不可变 APK 地址。

`update.json` 的 `assets.arm64` 必须包含 `sha256`、`packageName=com.huace.windchatbuddy.mobile` 和 `signerSha256`。App 下载后先校验 SHA-256，再用 Android 包管理器读取待安装 APK 的包名、版本和证书；包名或证书不匹配时不会交给系统安装器。`update.json` 最后上传，避免版本指针先于 APK 生效。

## 7. 验证记录

已完成：

- [x] 上游 `ds-harness-remote` Fork、改名、插件构建与检查
- [x] 官方工具插件上传、审核/发布、市场回读
- [x] `dsh-Go` 源码导入本仓库
- [x] Flutter 依赖解析
- [x] Android arm64 debug APK 构建成功
- [x] WindChat 回调 token 解析、`/auth/me`、refresh 和账号隔离单测
- [x] Android 模拟器完成默认界面、设置入口、账号/连接页和 AIGC Auth 登录页巡检
- [x] 原版默认界面在 WLAN Android 真机（OnePlus 7 Pro / Android 12）上的启动、设置入口、连接页和登录页巡检
- [x] 新登录页在模拟器和 WLAN 真机正常加载
- [x] WLAN 真机完成一次真实企业飞书授权登录；账号卡显示“欧阳洁”，登录凭据已进入 Secure Storage
- [x] 飞书授权从 App 内跳转飞书客户端，授权后返回 App 并关闭登录页
- [ ] 与已发布 `windchat-buddy-mobile` 插件完成真实二维码配对
- [ ] 会话、工作区、项目、审批、问题、断线恢复回归
- [ ] iOS Simulator/真机构建
- [x] 消息、文档 Web 工作区接入
- [x] 音频会议 Web 工作区与客户端级 P2P 身份接入

## 8. 边界与后续

`windchat-buddy` 仓库继续保留：

- 官方工具插件源码、发布脚本和市场元数据；
- Desktop 插件设置页与二维码；
- Host 侧设备授权、撤销、审计和推送事件；
- 与 Desktop 内核版本绑定的集成测试。

本仓库继续负责：

- Flutter UI、路由、状态、登录、Secure Storage；
- DSH Remote 客户端和移动端网络生命周期；
- 消息、会议、通知、后台音频等移动能力；
- Android/iOS 构建与商店发布材料。

下一步优先完成真机默认界面巡检，再进行真实登录和配对回归；在真实链路通过前不把 UI 截图或文档声明视为完成。
