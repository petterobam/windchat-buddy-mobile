# iOS 本机模式打包契约

> 日期：2026-12-07
> 问题构建：`0.1.2 (2030487006)`
> 结论：源码和模型复用修复已经合并；失效原因是发布包没有携带被 `.gitignore` 排除的本机运行时载荷。

## 1. 现象

TestFlight 安装后，首次进入和主机列表都显示本机模式不可用，无法安装/启动本机 DSH。远程主机仍可使用。

## 2. 根因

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

## 3. 固化措施

### 3.1 Release/真机构建硬失败

`tooling/ios/embed-engine.sh` 保留 Debug/Simulator 的 remote-only 开发模式；但 `CONFIGURATION=Release` 或 `PLATFORM_NAME=iphoneos` 且未准备运行时，现在直接失败，并提示运行 `tooling/ios/prepare-engine.sh`。

不能再出现“Archive 成功、TestFlight 上传成功、安装后本机模式消失”。

### 3.2 发布命令自动准备运行时

`tooling/package-mobile.sh --ios --release` 现在会先运行 `prepare-engine.sh`，再执行 `flutter build ipa`。发布不再依赖操作者手动记得某个前置命令。

### 3.3 IPA/App 载荷校验

新增 `tooling/ios/verify-engine-payload.py`，检查：

- `dsh-runtime/runtime.zip` 存在且达到最小体积
- manifest 为 schema 1、Node 固定为 `24.22.1`
- 固定启动入口和 manifest 声明的文件都在 ZIP 内
- 六个本机 framework 都存在
- iOS 手机工具脚本完整

`tooling/ios/check-archive.sh` 和 `tooling/package-mobile.sh` 都调用此校验。只要本机模式再次丢失，Archive 或 IPA 阶段就会失败。

### 3.4 回归测试

- `tooling/ios/test-engine-payload.py`：覆盖完整 App/IPA、缺少 framework、缺少 runtime 成员。
- `tooling/ios/test-channel-contract.py`：锁定 Release/device 硬失败、发布前准备和两处载荷校验。

## 4. 标准发布命令

推荐统一使用：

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

## 5. 验收标准

- `verify-engine-payload.py` 对最终 IPA 返回成功。
- 首次启动仍显示“本机”可选。
- 选择本机后能完成运行时安装并启动 DSH。
- 断网时仍能进入已安装的本机运行时；首次安装依赖包内 ZIP，不依赖外网下载。
- Debug/Simulator 未准备 Engine 时仍可远程开发，但不能作为 TestFlight 候选。

## 6. 当前状态

`0.1.2 (2030487006)` 是缺少本机载荷的问题包，不能作为本机模式验收证据。修复提交后需要重新生成新的 build number 和 IPA；旧包不会因为客户端逻辑变化自动获得运行时。
