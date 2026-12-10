# 迭代日志

## 2026-12-09 · 第 1 轮：问题复盘与方案冻结

- 核对移动端设置页、插件页、社区页、关于页和 Web 工作区实现。
- 核对 `aigc-wind-chat` 移动模型代理、插件目录、版本变更和产品页实现。
- 核对 Desktop 的 MaaS 联网搜索、图片/视频插件设计。
- 确认根因：
  - 移动端搜索页仍绑定上游 provider；
  - 移动模型接口丢弃 `model_type` 和媒体能力；
  - 插件标题缺省回退到 package name；
  - 官方插件区仍读旧 `go.dshtui.com`；
  - 社区/更新仍依赖上游论坛和 GitHub；
  - `/product` 没有点赞后端。
- 方案冻结：见 `02-implementation-plan.md`。

## 2026-12-09 · 第 2 轮：跨仓实现

### `aigc-wind-chat`

- `MaaSClient` 新增 `list_model_records()`，保留 `model_type`、`supported_endpoint_types`、能力与供应商/价格摘要。
- `/api/mobile/model-access/v1/prepare` 现在分开返回：
  - 聊天模型；
  - 图片模型；
  - 视频模型；
  - MaaS 搜索来源和移动代理搜索地址。
- 新增产品点赞与用户反馈表、接口：
  - `GET/PUT/DELETE /api/buddy/product-reactions`；
  - `GET /api/buddy/product-reactions/me`；
  - `POST/GET /api/buddy/feedback`；
  - 管理员反馈列表和状态更新。
- 新增 `/community` 独立页面：插件广场、问题反馈、更新动态三 Tab。
- `/product` 标题旁增加真实点赞按钮和“多少人赞过”。
- 社区页加入公开路由，未登录仍可浏览插件页说明和更新动态入口。
- 验证：
  - `pytest` 社区/模型接口 11 项通过；
  - 前端 TypeScript 检查通过；
  - 前端 195 项既有测试通过；
  - 新增社区测试 5 项通过；
  - Vite 产物构建通过（使用本地 Nexa Node 运行）。

### `windchat-buddy-mobile`

- 新增移动 runtime 的 `windchat-mobile-web-search` provider：
  - 只保存短期代理凭据；
  - 请求移动模型代理的 `/search/web`；
  - 规范化 MaaS `{success,data:{results}}`；
  - overlay 将 `web.searchProvider` 指向 `huace-maas`，关闭上游 DeepSeek 搜索行。
- 「联网搜索」页在有风账号登录后显示自动配置状态、MaaS 来源和移动代理状态。
- 模型同步状态增加图片/视频模型和搜索端点。
- 「图像与视频」页增加账号模型能力卡，即使主机尚未安装媒体插件也显示图片/视频模型数量；明确默认关闭，需用户手动启用和选择默认模型。
- 当当前主机是电脑端有风 Buddy 时，移动设置直接读取 `desktop-image-generation-settings` / `desktop-video-generation-settings`：展示账号图片/视频模型，提供两个默认关闭的开关和默认模型选择，不需要再配置 Key。
- 插件标题引入统一名称解析：
  - native title；
  - bundle meta title；
  - 有风 Chat 官方目录；
  - 旧官方索引；
  - 可读化包名。
- 插件市场增加「有风 Chat 官方目录」区，展示官方/社区插件并可进入 Chat 插件广场。
- 帮助与关于整体调整：
  - 使用帮助改为有风 Buddy Mobile 自己的设置/能力说明；
  - 社区、问题反馈、插件广场、更新动态可通过已认证的 Chat WebView 打开；
  - 「全部功能」不再进入默认 Discourse 论坛；
  - 关于页删除开源许可与上游作者区块；
  - 点赞入口跳到 Chat 产品页。
- 验证：
  - `flutter analyze --no-fatal-infos` 通过（仅 1 条风格 info）；
  - settings/index、插件、媒体、搜索、模型状态、帮助入口、Web workspace 定向测试通过；
  - Android arm64 debug APK 构建、安装、启动通过；
  - 真机确认：设置页帮助分组、使用帮助页、关于页、插件名称、Chat 官方目录区、Desktop 内置图片/视频设置页。
- 真机确认 Desktop 内置图片/视频设置页读取当前电脑配置，显示启停开关、默认模型和超时设置。

## 已知限制与后续项

1. **电脑端内置图片/视频插件已接入移动设置；本机 `dsh-media` 的 MaaS `/queue/*` 协议仍需后续适配。**
   - 远程 Desktop Host：自动读取账号模型、共用 Desktop 托管 Key，提供手动开关和默认模型选择。
   - 手机本机若走 `dsh-media` 插件：仍需把 MaaS 队列协议加入该插件的 profile/adapter 层。
2. **搜索 runtime 已成功产出，但升级兼容门禁阻止现有环境采用。**
   - 使用更新后的 Ubuntu deb 锁成功构建 `r15-dsh0.2.2-rc.1-node24.22.1-ubuntu24.04.5-5bc8ff8171c3`，归档中确认存在 provider 文件和 overlay 配置。
   - 安装到已有 Linux 环境时被运行时 base 兼容检查拒绝；已撤回 deb 锁变更并恢复旧兼容 runtime，未发布该 runtime。
   - 需要先完成 runtime base 迁移/兼容策略，再做一次 clean-install 与 upgrade-startup 双路径验收。
3. **Chat 社区页尚未部署到生产。** 本地 `/community` 页面和移动端已认证 WebView 路由已验证；当前真机连接的生产站点尚无该路由，因此显示的是旧 Chat 根页。前端部署后再做最终真机回归。
4. **产品点赞生产接口尚未部署。** Web 本地预览已验证按钮和人数 UI；生产 `/product` 需要后端和前端的下一次部署后生效。
