# 有风 Buddy Mobile

<img src="docs/brand/assets/windbuddy-icon.png" width="128" alt="有风 Buddy Mobile 图标">

> 状态：Android 0.1.4 已发布到官网 OSS；飞书企业登录、模型代理、`/remote` 反向代理扫码配对、设备撤销/重连拒绝、离线备份导出与重新配对均已真机验收
> 仓库：`git@codeup.aliyun.com:62a01348a61bf880d4ca986c/aigc/windchat-buddy-mobile.git`
> Desktop 对接仓库：`git@codeup.aliyun.com:62a01348a61bf880d4ca986c/aigc/windchat-buddy.git`
> 配套电脑端插件仓库：`git@codeup.aliyun.com:62a01348a61bf880d4ca986c/aigc/dsh-windchat-buddy-mobile.git`
> 插件本地工作区：`../windchat-buddy-plugins/dsh-windchat-buddy-mobile`
> 当前实现说明：[docs/10-selected-mobile-implementation.md](docs/10-selected-mobile-implementation.md)

`windchat-buddy-mobile` 是连接电脑端有风 Buddy 的 iOS/Android 原生客户端。手机通过 `dsh-windchat-buddy-mobile` 官方工具插件连接电脑端有风 Buddy，操作项目、工作区、会话和审批；后续直接接入有风 Buddy 的消息、群聊、会议、字幕和纪要服务。

## 当前实现

- 客户端基于 [ccch1mneyyy/dsh-Go](https://github.com/ccch1mneyyy/dsh-Go) `v1.6.1` Fork，Flutter/Dart，AGPL-3.0。
- 电脑端插件基于 [liguobao/ds-harness-remote](https://github.com/liguobao/ds-harness-remote) Fork，插件 ID 为 `windchat-buddy-mobile`，已作为“官方工具 / 客户端”发布到有风 Chat 插件广场。
- Android 包名：`com.huace.windchatbuddy.mobile`。
- 设置页“主机”分组提供“有风 Buddy 移动端”入口，内含 WindChat 登录、切换账号、扫描电脑二维码和远程主机管理。
- WindChat Auth 使用 Desktop 同一套 AIGC Auth（App ID `18`），登录 token 写入 Android Keystore / iOS Keychain。
- DSH Remote 的设备身份、Host pin 和 token 按 WindChat 用户账号分区加密保存；切换账号不会串用配对关系。
- 已保存的对话备份可在断网或设备被撤销后离线导出为 ZIP（`backup.json` + `session.dsh.gz`），支持系统分享与保存到下载目录。
- 电脑端撤销设备会立即关闭 Peer/stream 并持久拒绝自动重连；重新扫码配对成功后解除撤销。
- 登录后可从抽屉和宽屏 rail 打开消息、会议、文档三个 Web 工作区；会议 P2P 按应用、渠道、设备、安装和用户隔离，支持同一账号多端同时入会。

## 配套电脑端插件

`windchat-buddy-mobile` 与电脑端官方工具插件 `dsh-windchat-buddy-mobile` 是一组配套交付：

- 插件仓库：`git@codeup.aliyun.com:62a01348a61bf880d4ca986c/aigc/dsh-windchat-buddy-mobile.git`
- 本地工作区：`../windchat-buddy-plugins/dsh-windchat-buddy-mobile`
- 插件负责：电脑端 Host/Client bundle、设备配对、二维码、设备登记与撤销、远程连接和移动端下载 Guide。
- 移动端负责：Flutter iOS/Android 客户端、WindChat 登录、安全存储、扫码配对、会话/工作区/审批 UI 与安装包发布。
- 插件入口只保留在 Desktop 设置页的“移动端”；侧边栏旧入口已移除。

## 目录

```text
app/                     Flutter 移动应用（Android/iOS）
  lib/windchat/          WindChat Auth、secure session 和账号隔离
  lib/ui/windchat/       登录页与账号卡片
  lib/ui/remote/         设置中的连接、二维码配对和主机状态
  lib/ui/settings/       设置首页入口
packages/                dsh-Go 的 Dart/Flutter 共享包
packages/dsh_remote/     DSH Remote 协议、配对、传输与 WebRTC
runtime/                 可选手机本地 DSH 运行时（当前远程优先）
docs/                    调研、架构、协议、交付和本轮实现记录
docs/upstream-dsh-go/    上游文档快照
```

## 快速开始

环境：

```text
Flutter  3.50.1
JDK      Android Studio JBR 21
Android SDK / NDK 28.2.13676358
Node.js  ^24.22.3 || >=26.13.1（仅上游工具链）
```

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

调试设备：

```bash
ADB=~/Library/Android/sdk/platform-tools/adb
APK=app/build/app/outputs/flutter-apk/app-arm64-debug.apk
"$ADB" -s 192.168.3.129:42397 install --no-streaming -r -g "$APK"
"$ADB" -s 192.168.3.129:42397 shell monkey \
  -p com.huace.windchatbuddy.mobile \
  -c android.intent.category.LAUNCHER 1
```

首次使用：

1. 在电脑端有风 Buddy 安装并启用“有风 Buddy 移动端”官方工具插件。
2. 在手机设置 → 主机 → 有风 Buddy 移动端中登录有风账号。
3. 在电脑插件设置中打开配对二维码。
4. 手机点“扫描电脑二维码”，确认电脑指纹并输入电脑端显示的数字。
5. 配对成功后选择电脑，进入其项目/工作区/会话。

界面截图与当前验证状态见 [已选实现说明](docs/10-selected-mobile-implementation.md)。

## 验证

```bash
cd app
flutter analyze --no-fatal-infos
DSH_TEST_FONT_DIR=/tmp/dsh-test-fonts flutter test test/windchat/windchat_auth_test.dart
flutter test
```

本机 macOS 测试需要 CJK 字体。可以临时把系统 `STHeiti` 映射为测试器期望的 `NotoSansCJK-*.ttc` 文件名，或把 `DSH_TEST_FONT_DIR` 指向实际 Noto Sans CJK 目录。

## 仓库边界

`windchat-buddy-plugins/dsh-windchat-buddy-mobile` 保留：Desktop Host/Client 插件、设备配对、二维码、Host 设备授权/撤销、审计和移动端下载 Guide。

`windchat-buddy` 保留：Desktop 外壳、设置页承载、插件管理和 Desktop 集成测试。

`windchat-buddy-mobile` 保留：移动 UI、路由、WindChat 登录、Secure Storage、DSH Remote 客户端、消息/会议/通知、iOS/Android 构建和商店发布材料。

## 文档

- [调研与设计入口](docs/README.md)
- [本轮已选实现](docs/10-selected-mobile-implementation.md)
- [上游与 Fork 来源](UPSTREAM.md)
- [许可证](LICENSE)
- [第三方声明](THIRD_PARTY_NOTICES.md)
