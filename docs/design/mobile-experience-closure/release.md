# 发布与真机验证

## Android

- 调试设备：OnePlus 7 Pro（`GM1910`，Android 12，无线 ADB）
- 解锁 PIN：753951（仅用于本次调试，不写入仓库或日志）
- 实际安装：`0.1.2 (2030487003)`，安装成功。
- 验证项：
  - 登录有风账号
  - 酒馆选择华策模型并发送消息
  - 伙伴小屋首开显示花小呆
  - 对话内语音通话可启动并完成一轮
  - 创意工坊可打开目录，至少完成一次安装
  - 下载 198 MB 流式识别模型后，无 DeepSeek Key 的语音通话进入“在听”

## iOS / TestFlight

- 版本：`0.1.2`
- Build：`2030487005`
- Archive：`app/build/ios/archive/Runner.xcarchive`
- IPA：`app/build/ios/ipa/dsh_app.ipa`
- IPA SHA-256：`34381965b8a17567eabf4bc2be03b7500f967465daffbebd74658f253deecae3`
- Delivery UUID：`72630f4b-20b7-4aca-8790-1429c5b80de1`
- 处理状态：`VALID`
- Build audience：`APP_STORE_ELIGIBLE`
- 出口合规：`usesNonExemptEncryption=false`
- 内部 TestFlight 组：`Wind Buddy Internal`
- 内部构建状态：`IN_BETA_TESTING`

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
