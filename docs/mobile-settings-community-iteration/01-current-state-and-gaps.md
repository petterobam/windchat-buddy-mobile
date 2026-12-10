# 现状、根因与边界

## 1. 联网搜索

### 现状

- 移动端 `WebSearchSettingsPage` 仍编辑上游 `web-search-deepseek` / `web-deepseek-api` 两套 provider。
- 已登录移动端会把短期模型代理凭据保存为 `HUACE_MAAS_API_KEY`，但该凭据没有接到移动本机 DSH 的搜索 provider。
- 华策 MaaS 搜索接口是 `POST /v1/search/web`，不是上游 DeepSeek Messages 搜索协议。
- `aigc-wind-chat` 的移动模型代理已经能把 Bearer 短期凭据换成服务端 MaaS Key 后转发请求。

### 根因

搜索 provider 与聊天模型 provider 是两条 DSH seam。只配置模型代理不会让 `web_search` 工具自动工作，必须：

1. 注册一个使用有风移动代理凭据的 DSH search provider；
2. 把 `web.searchProvider` 指向它；
3. 在未登录或凭据未就绪时失败关闭，不退回错误 provider。

### 方案边界

- 不把 MaaS Key 下发到手机。
- 手机存的是短期 JWT 代理凭据；服务端持有真正的 MaaS Key。
- 展示文案仍说明服务来自 `https://aigc-models.huacemedia.com/v1/search/web`，实际请求经 `chat.huacemedia.com` 的受控代理转发。
- 搜索默认可用；用户不需要再次填写 Key。

## 2. 图像与视频

### 现状

- 移动端已有「图像与视频」设置页，读取 `@dsh-go/media` / `dsh-media` 的 namespace。
- 该页面可以手动添加供应商、Key、模型、默认模型和预算。
- 移动端模型同步目前只暴露模型 ID / name，没有把 `model_type=image|video` 和能力元数据传给 UI。
- 当前本地运行时没有把图片/视频工具作为默认托管能力接线；插件不存在时页面只提供安装入口。

### 根因

- `aigc-wind-chat` 的 `/api/mobile/model-access/v1/prepare` 丢弃了 MaaS 模型对象中的 `model_type`、`supported_endpoint_types`、能力与价格信息。
- 移动端没有“账号能力 -> 媒体配置”的映射层。
- 媒体工具必须默认关闭；自动发现不能等同于自动启用。

### 方案边界

- 第一层目标：识别账号是否有图片/视频模型，并自动准备配置项、默认模型和凭据引用。
- 图片与视频开关必须默认关闭，用户必须手动开启。
- 默认模型必须由用户确认或选择；自动值只作为建议，不静默替代用户选择。
- 如果某类模型的协议尚未被当前 `dsh-media` 实现覆盖，设置页必须明确显示“能力已发现，协议待适配”，不能宣称可生成。

## 3. 插件名称与官方目录

### 现状

- 已安装插件标题的最终 fallback 是 `PluginBundle.name`，所以缺少 native title / bundle meta title 时会显示包 ID。
- 市场官方区读 `https://go.dshtui.com/market/index.json` + sidecar；这不是有风 Chat 当前官方插件目录。
- `aigc-wind-chat` 已有 `GET /api/buddy/plugins`，返回官方 / 社区插件名称、包名、版本、图标、描述、平台和 ZIP 地址。
- 移动端已有 dshfind format-1 市场和本地 `.tgz` 导入。

### 根因

- 显示名称没有利用 Chat 插件目录。
- 官方区数据源与产品实际插件广场脱节。
- Chat 插件发布包是 ZIP（根目录 `package.json`），移动端本地导入目前只接受 npm `.tgz`。

### 方案边界

- 名称解析优先级：原生插件 title > bundle meta title > Chat 官方目录名称 > 已知官方组件中文名 > 可读化包名。
- 官方区以 Chat 目录为主，dshfind 继续服务社区插件发现。
- 本机可安装时，下载 Chat ZIP、校验 SHA-256、解包到 DSH guest 的受控目录后再交给 pluginManager；远端主机不能直接从手机路径安装，应展示到电脑端安装的说明。
- 不允许绕过 ZIP 路径检查、大小限制和校验和。

## 4. 帮助、社区、更新、关于

### 现状

- 「使用帮助」走 `dsh-go-guide` 技能或附件，页面内容仍带较强 DSH Go 上游语义。
- 「社区」页和「全部功能」里的「论坛」会进入 `forum.dshtui.com`。
- 社区内容包含精选插件、玩法、交流群和 GitHub 更新链接。
- 关于页包含开源许可和上游作者社交链接。
- 产品页 `/product` 没有点赞能力。

### 根因

- 上游 Fork 的产品信息没有完全替换为有风 Buddy Mobile。
- 社区与更新仍依赖上游论坛 / GitHub。
- Chat 没有面向 Buddy 用户的统一社区页和反馈落库接口。

### 方案边界

- 移动端使用帮助改成产品自己的帮助页，并保留“问 AI”入口作为辅助。
- 社区入口统一指向 Chat `/community`，不再默认打开 Discourse。
- Chat 社区页使用三层 Tab：
  1. 插件广场：读取 Chat 官方插件目录；
  2. 问题反馈：登录用户提交反馈，自动带 Web/移动端版本与平台信息；
  3. 更新动态：读取 Chat 版本变更接口。
- 关于页移除许可证和上游作者区块；保留版本、更新检查、产品点赞。
- `/product` 增加幂等点赞：同一用户只计一次，可取消；显示总人数。

## 5. 风险与约束

- 不得记录或展示 access token、refresh token、MaaS Key、代理 JWT。
- 移动端模型代理凭据过期后必须重新同步；搜索失败应提示重新登录或重试模型同步。
- 插件 ZIP 安装只允许本机可安装宿主；relay / 只读宿主必须降级为说明或网页入口。
- 媒体生成属于计费能力，没有显式用户开启和默认模型确认前不得注册可用工具。
- 任何涉及 runtime/profile/onboarding 的改动都必须遵守仓库 AGENTS.md 的本地模式门禁。
