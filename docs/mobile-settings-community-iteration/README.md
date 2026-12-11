# Mobile 设置、插件市场与帮助入口迭代

> 状态：设置、社区、关于、插件展示、媒体生成与登录失效恢复实现完成；runtime base 迁移、生产部署与最终端到端验收待后续执行
> 开始日期：2026-12-09
> 目标仓库：`windchat-buddy-mobile`、`aigc-wind-chat`
> 交付分支：`main` / `master`（按各仓库现有主干）
> 验证设备：Android OnePlus 7 Pro（无线 ADB）

本目录记录一次完整迭代：从移动端设置页的问题复盘、方案设计、跨仓执行，到真机验收和遗留风险。后续每次修改都追加到 `03-iteration-log.md`，不在本目录以外另建临时方案文档。

## 本轮范围

1. **联网搜索**
   - 已登录有风账号时复用华策 MaaS 托管能力。
   - 不对用户暴露 MaaS Key；移动端只使用短期代理凭据。
   - 自动配置移动本机 DSH 的搜索 provider，默认可用。
2. **图像与视频**
   - 从 `/v1/models` 的 `model_type=image|video` 识别账号能力。
   - 自动生成可配置项，但图片、视频都默认关闭。
   - 用户手动开启并选择默认模型。
3. **插件与插件市场**
   - 已安装插件优先显示人类可读名称，不直接显示包 ID。
   - 插件市场接入有风 Chat 的官方插件目录，避免只依赖 `go.dshtui.com` / dshfind。
4. **帮助与关于**
   - 使用帮助改为有风 Buddy Mobile 自己的设置与使用说明。
   - 社区不再跳转到 DSH Go 默认论坛；改到 `aigc-wind-chat` 的社区页。
   - 社区页按 Tab 分层：插件广场、问题反馈、更新动态。
   - 更新动态使用 Chat 版本变更记录，不再引导 GitHub。
   - 关于页只保留产品信息、版本、更新和点赞；移除开源许可和上游作者区块。
   - `/product` 标题旁增加点赞按钮和“多少人赞过”，移动端关于页跳转到该页。
5. **登录失效恢复**
   - Access token 到期前主动刷新，模型同步遇到 401 先刷新再重放一次。
   - Refresh token 真正失效时，聊天和设置页都提供快速重新登录入口。
   - 恢复后重新同步本地模型与内置媒体工具凭据，并继续原失败轮次。

## 文档索引

- [01-current-state-and-gaps.md](01-current-state-and-gaps.md)：现状、根因和风险边界。
- [02-implementation-plan.md](02-implementation-plan.md)：跨仓方案、文件清单、接口与验收标准。
- [03-iteration-log.md](03-iteration-log.md)：按时间记录实现、验证和决策。
- [04-verification-matrix.md](04-verification-matrix.md)：静态检查、单测、Web 构建、Android 真机验收矩阵。

## 完成定义

- 代码和文档在同一主干可追溯。
- 移动端设置入口不跳转默认 DSH Go 论坛或 GitHub 更新页。
- Chat 社区页和产品点赞在 Web 端可构建、可测试。
- 移动端通过 `flutter analyze --no-fatal-infos`、定向测试和 Android 真机构建。
- 真机至少验证：设置首页、联网搜索、图像与视频、插件市场、帮助与关于、Chat 社区页、产品点赞。
- 任何无法完成的模型生成协议适配，必须在本目录明确记为阻塞或后续项，不能以“已支持”表述。
