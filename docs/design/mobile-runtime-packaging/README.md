# 移动端本机模式打包契约

> 日期：2026-12-07
> 问题构建：iOS `0.1.2 (2030487006)`；Android `0.1.2 (2030487004)`
> 结论：源码和模型复用修复已经合并；失效原因是安装包没有携带本机运行时载荷。iOS 是 Release 漏打包，Android 是误装了无 runtime 的 debug APK。

## 1. 现象

iOS TestFlight 和 Android 真机都显示本机模式不可用，或提示“App 内的运行环境包不完整”。远程主机仍可使用。

## 2. iOS 根因

本机 DSH 依赖三层内容：

1. `app/ios/Engine/runtime.zip`：由 `tooling/ios/prepare-engine.sh` 生成。
2. `NodeMobile`、`DshNodeHost`、`DshFlock`、`DshRequireBuiltin`、`DshGuest`、`DshGuestBridge` framework：由 Xcode 的 `Embed DSH Engine` 阶段编译/嵌入。
3. `dsh-runtime/phone/`：iOS 手机工具后端脚本。

`app/ios/Engine/` 是有意不提交的构建输入。原 `tooling/ios/embed-engine.sh` 在 `.ready` 不存在时只打印：

```text
note: app/ios/Engine isn't prepared; this build connects to remote hosts only.
```

然后以成功退出。直接执行 `flutter build ipa` 或 Xcode archive 时，如果没有先运行 `prepare-engine.sh`，Release 包会构建成功，但缺少全部本机运行时。`EngineChannel.isBundled` 因此为 false，移动端按设计把本机模式灰掉。

对 `2030487006` 的 IPA 复核也确认：

- 没有 `Payload/Runner.app/dsh-runtime/runtime.zip`
- 没有 `NodeMobile.framework`
- 没有 `DshNodeHost.framework`
- 没有 `DshGuest.framework`

因此不是代码分支漏合并，也不是模型或登录逻辑回归，而是“可遗漏的构建步骤 + 静默降级”导致的新包功能丢失。

## 3. Android 根因

Android debug APK `0.1.2 (2030487004)` 共 171 MB，检查后没有：

- `assets/runtime/manifest.json`
- `assets/runtime/rootfs-arm64-v8a.tar.xz`
- `lib/arm64-v8a/libproot.so`
- `lib/arm64-v8a/libtawcroot.so`

手机设置里因此显示“本机未安装运行环境”；点击安装后又显示“App 内的运行环境包不完整”。这不是运行时安装失败，而是 APK 中根本没有安装源。

Android 的 release 构建本来有 `runtime/out` 预检，但 debug 构建允许不带 runtime，之前为了调试直接安装了这个 debug APK。真机测试必须安装带 runtime 的 release APK。

## 4. 固化措施

### 4.1 iOS 所有构建硬失败，不再允许 remote-only

`tooling/ios/build.sh` 会在调用 Flutter 前检查 `app/ios/Engine/.ready`，缺失时自动运行 `tooling/ios/prepare-engine.sh`。直接调用 Flutter/Xcode 时，`tooling/ios/embed-engine.sh` 对 Debug、Simulator、真机和 Release 一律失败并提示准备运行时。

不能再出现“构建成功、安装后本机模式消失”。本机模式是阻塞产品不变量，不是发布包才需要的可选能力。

### 4.2 iOS 发布命令自动准备运行时

`tooling/package-mobile.sh --ios --release` 现在会先运行 `prepare-engine.sh`，再执行 `flutter build ipa`。发布不再依赖操作者手动记得某个前置命令。

### 4.3 iOS IPA/App 载荷校验

新增 `tooling/ios/verify-engine-payload.py`，检查：

- `dsh-runtime/runtime.zip` 存在且达到最小体积
- manifest 为 schema 1、Node 固定为 `24.22.1`
- 固定启动入口和 manifest 声明的文件都在 ZIP 内
- 六个本机 framework 都存在
- iOS 手机工具脚本完整

`tooling/ios/check-archive.sh` 和 `tooling/package-mobile.sh` 都调用此校验。只要本机模式再次丢失，Archive 或 IPA 阶段就会失败。

### 4.4 iOS 回归测试

- `tooling/ios/test-engine-payload.py`：覆盖完整 App/IPA、缺少 framework、缺少 runtime 成员。
- `tooling/ios/test-channel-contract.py`：锁定所有 iOS 构建硬失败、发布前准备和两处载荷校验。
- `tooling/ios/test-local-mode-contract.py`：锁定 Agent 规则、构建前自动准备、禁止 remote-only 旁路，以及 CI 必须运行真实首启本机模式测试。
- `app/integration_test/ios_local_ui_check.dart`：在 iOS Simulator 上走真实首启 UI，确认「本机」可选、嵌入式 DSH 到达 `running` 且首屏可用。

### 4.5 Android 完成包载荷校验

新增 `tooling/check_apk_runtime.py`，在 release APK 产出后直接检查 APK：

- `assets/runtime/manifest.json`
- manifest 声明的 rootfs/layer 存在、字节数和 SHA-256 一致
- `libproot.so`、`libproot-loader.so`、`libtalloc.so`、`libandroid-shmem.so` 存在且摘要一致
- `libtawcroot.so` 存在且未截断

`tooling/build-apk.sh` 对每个 release flavor 调用该检查；即使预检通过、最终 APK 漏打包，构建也会失败。

Android 真机统一使用 release：

```bash
tooling/build-apk.sh --release -f arm64 --build-name 0.1.2 --no-companion
adb install -r app/build/app/outputs/flutter-apk/app-arm64-release.apk
```

不要把 `app-arm64-debug.apk` 当作本机模式验收包，除非构建时 `runtime/out` 已经存在并另行确认 APK 内 runtime 完整。

### 4.6 Android 回归测试

- `tooling/test_check_apk_runtime.py`：覆盖完整 APK、缺少 runtime manifest、缺少 tawcroot。
- `tooling/check_runtime_bundle.py`：构建前检查 runtime/out。
- `tooling/check_apk_runtime.py`：构建后检查最终 APK。

## 5. 标准发布命令

iOS 推荐统一使用：

```bash
tooling/package-mobile.sh --ios --release \
  --version 0.1.2 \
  --build-number <new-build-number>
```

该命令会：

1. 生成/复用 `app/ios/Engine/`。
2. 构建并签名 IPA。
3. 校验 IPA 中真实存在本机 DSH 载荷。
4. 复制到 `dist/mobile/<version>/ios/`。

若必须直接执行 Flutter/Xcode，也必须先运行：

```bash
tooling/ios/prepare-engine.sh
```

然后对最终 IPA 执行：

```bash
python3 -I -B tooling/ios/verify-engine-payload.py <path-to.ipa>
```

## 6. 验收标准

- iOS：`verify-engine-payload.py` 对最终 IPA 返回成功。
- Android：`check_apk_runtime.py` 对最终 release APK 返回成功。
- 首次启动仍显示“本机”可选。
- 选择本机后能完成运行时安装并启动 DSH。
- 断网时仍能进入已安装的本机运行时；首次安装依赖包内归档，不依赖外网下载。
- iOS Debug/Simulator、真机和 Release 构建都必须携带本机运行时；任何构建缺少 `runtime.zip` 或本机 framework 都直接失败。
- Android debug 包不能作为本机模式真机验收包。

## 7. 当前状态

- 2026-12-08：iOS 构建规则收紧为全配置携带本机运行时；干净 checkout、Simulator 和 Debug 构建不再静默降级为 remote-only，CI 增加真实首启本机模式 UI 回归。
- iOS `0.1.2 (2030487006)` 缺本机载荷，不能作为本机模式验收证据；必须重新打包。
- Android `0.1.2 (2030487004)` 是无 runtime 的 debug 包，已确认异常。
- Android release `0.1.2 (2030490282)` 已包含完整 runtime，安装到 OnePlus 7 Pro 后完成运行环境安装并启动 DSH 工作区。
- 旧包不会因为客户端逻辑变化自动获得运行时。
