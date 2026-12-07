# 发布与真机验证

## Android

- 调试设备：OnePlus 7 Pro（`GM1910`，Android 12，无线 ADB）
- 解锁 PIN：753951（仅用于本次调试，不写入仓库或日志）
- 实际安装：`0.1.2 (2030487004)`，安装成功。
- 验证项：
  - 登录有风账号
  - 酒馆选择华策模型并发送消息
  - 伙伴小屋首开显示花小呆
  - 对话内语音通话可启动并进入呼叫界面
  - 创意工坊可打开目录；当前目录为空
  - 创意工坊投稿页可打开，且不要求 GitHub 登录
  - 下载 198 MB 流式识别模型后，无 DeepSeek Key 的语音通话进入“在听”

尚未完成真机验收：当前没有已审核素材，因此无法在移动端执行工坊素材的安装、卸载、撤回和举报全链路；上传首个素材后需补验。

## iOS / TestFlight

- 版本：`0.1.2`
- Build：`2030487006`
- Archive：`app/build/ios/archive/Runner.xcarchive`
- IPA：`app/build/ios/ipa/dsh_app.ipa`
- IPA SHA-256：`b00eee00a245ea812926a9b9d1c5d9ead0a793f82d7cb187c1d2e2e3ca6c298d`
- Delivery UUID：`90451f6e-ace0-40ef-9e8e-bbfda75452ca`
- 处理状态：`VALID`
- Build audience：`APP_STORE_ELIGIBLE`
- 出口合规：`usesNonExemptEncryption=false`
- 内部 TestFlight 组：`Wind Buddy Internal`
- 内部构建状态：`IN_BETA_TESTING`
- 已知问题：该 build 未携带 `dsh-runtime/runtime.zip` 和本机 framework，TestFlight 安装后本机模式不可用；修复与打包门禁见 [iOS 本机模式打包契约](../ios-local-runtime-packaging/README.md)。该构建不能作为本机模式验收证据。

- Xcode：26.6
- Flutter：3.50.1
- 目标：TestFlight 构建与上传
- 需要记录：
  - marketing version
  - build number
  - archive path
  - export/upload 结果
  - App Store Connect 处理状态
  - TestFlight 可用状态

## 已知环境问题

- 本机 `node` 来自 Codex.app，签名 Team ID 与 Rollup 原生模块不一致，导致 Vite 构建 `ERR_DLOPEN_FAILED`。
- Flutter 测试首次运行会尝试下载 sqlite3 原生资产；已从主工作区缓存复用。
- 字体测试需要 `DSH_TEST_FONT_DIR`，当前使用 `/tmp/dsh-test-fonts` 的系统 CJK 字体替身。
