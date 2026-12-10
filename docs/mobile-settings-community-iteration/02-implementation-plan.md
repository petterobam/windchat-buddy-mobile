# 实施方案

## A. `aigc-wind-chat`：移动模型能力与社区接口

### A1. 扩展 MaaS 模型元数据

- `backend/app/maas_client.py`
  - 新增读取原始模型对象的方法，保留 `id`、`model_type`、`vendor`、`supported_endpoint_types`、`capabilities`、`pricing` 等公开字段。
  - 现有 `list_models()` 保持兼容，只从新方法派生 ID。
- `backend/app/mobile_routes.py`
  - `/api/mobile/model-access/v1/prepare` 返回：
    - `models[]`：聊天模型结构，至少包含 `id`、`name`、`model_type`、`supported_endpoint_types`、`capabilities`；
    - `image_models[]`、`video_models[]`：同一个账号的媒体模型；
    - `search`：`available`、`maas_endpoint`、`proxy_endpoint`；
    - 代理凭据与 `proxy_base_url` 保持原字段兼容。
  - 过滤聊天模型时不把 image/video 模型塞进聊天选择器。
- 测试：
  - 文本、图片、视频混合模型；
  - 旧接口字段缺失时兼容；
  - 不泄露真实 Key。

### A2. Chat 社区和反馈

- 新增 `backend/app/community_routes.py`：
  - `GET /api/buddy/product-reactions`：公开总点赞数；
  - `GET /api/buddy/product-reactions/me`：当前用户是否已点赞；
  - `PUT /api/buddy/product-reactions`：幂等点赞；
  - `DELETE /api/buddy/product-reactions`：取消点赞；
  - `POST /api/buddy/feedback`：提交反馈；
  - `GET /api/buddy/feedback/mine`：查看自己的反馈；
  - `GET /api/admin/buddy/feedback`：管理员列表。
- 新增模型：产品点赞、产品反馈。输入限制长度、类别和状态；反馈元数据只存白名单字段。
- 数据库沿用 `Base.metadata.create_all` 与现有轻量迁移方式。
- 前端：
  - 新增 `/community` 独立页面：插件、反馈、更新三 Tab。
  - `/product` 标题旁增加点赞按钮和总人数。
  - 复用插件目录、版本变更 API；反馈表单自动读取登录用户、版本查询参数和 UA 平台。

## B. `windchat-buddy-mobile`：设置与入口

### B1. 搜索自动配置

- 在本地 runtime overlay 增加轻量 MaaS search provider：
  - provider id：`huace-maas`；
  - `inject: ['web', 'credentials']`；
  - 读取 `HUACE_MAAS_API_KEY` 短期代理凭据；
  - 请求 `chat.huacemedia.com/api/mobile/model-proxy/v1/search/web`；
  - 规范化 `{success,data:{results}}`，只保留 HTTP(S) 链接；
  - `web.searchProvider=huace-maas`，`fetchProvider=http`；
  - 上游 `web-search-deepseek` 保持关闭。
- 移动端「联网搜索」页在本机 + 已登录时改为状态页：
  - 显示“已随有风账号自动配置”；
  - 显示实际代理端点和 MaaS 来源；
  - 未登录/同步失败时给出重新登录或同步按钮；
  - 不再要求用户填写 MaaS Key。

### B2. 媒体能力发现

- `MobileModelAccessState` 增加 `imageModels`、`videoModels`、`searchProxyEndpoint`。
- 在「图像与视频」页顶部增加账号能力卡：
  - 分别显示检测到的图片模型数和视频模型数；
  - 默认状态均为关闭；
  - 用户可在现有媒体配置页手动开启服务并选择默认模型。
- 自动配置只创建/更新有风托管候选，不自动启用工具。
- 协议未覆盖的模型在 UI 明确标注，并保留现有手动供应商配置能力。

### B3. 插件名称与 Chat 官方目录

- 新增 Chat 插件目录客户端：
  - 通过 `windChatAuthProvider` 的 access token 调 `/api/buddy/plugins?channel=all`；
  - 缓存 revision 与条目；
  - 未登录时返回空并显示登录说明。
- 新增统一标题 provider，修掉包 ID fallback。
- 市场新增「有风 Chat 官方」区：
  - 名称、图标、摘要、版本、官方/社区标签；
  - 本机可安装时支持 ZIP 下载、SHA-256 校验、解包、pluginManager 安装；
  - 远端只读宿主显示到 Chat 插件页/主机安装的说明。
- 本地插件导入扩展到 Chat ZIP 包，复用同一路径安全检查。

### B4. 帮助与关于

- 新增移动端产品帮助页，内容只描述有风 Buddy Mobile 的设置、登录、模型、搜索、媒体、插件、主机与反馈。
- 设置首页「帮助与关于」调整为：
  - 使用帮助；
  - 社区与反馈（打开 Chat `/community`）；
  - 更新动态（打开 Chat `/releases`）;
  - 插件广场（打开 Chat `/plugins`）；
  - 诊断；
  - 关于有风 Buddy Mobile。
- 社区页不再默认打开 `forum.dshtui.com`；上游 Forum UI 保留为底层能力但不在产品入口暴露。
- 关于页删除许可证和上游作者区块。
- “给有风 Buddy 点赞”打开 Chat `/product`；产品页提供真实点赞操作与人数。

## C. 文档和发布

- 本轮所有设计、执行、验证写在本目录。
- 不执行客户端签名、打包上传或商店发布；Android 只做本地 debug/release 验证。
- 插件发布若涉及 `windchat-buddy-plugins`，必须走 Chat marketplace 发布流程；本轮若未改插件包则不触发。

## D. 验收

### 静态与单测

- Chat：
  - `pytest` 定向：模型准备、社区反馈、产品点赞；
  - `npm test` / TypeScript 检查；
  - Vite 构建。
- Mobile：
  - `flutter analyze --no-fatal-infos`；
  - 定向 Dart/Flutter 测试；
  - runtime Node tests（搜索 provider）；
  - `git diff --check`。

### Android 真机

1. 首次进入设置，确认帮助与关于分组。
2. 已登录状态下打开联网搜索，确认自动配置状态。
3. 打开图像与视频，确认检测到图片/视频模型，且默认关闭。
4. 手动开启并选择默认模型，确认配置写入后重启仍保留。
5. 打开插件页，确认已安装插件名称可读。
6. 打开插件市场，确认有风 Chat 官方插件出现。
7. 从社区入口打开 Chat `/community`，验证三个 Tab。
8. 从关于页打开 `/product`，点赞、取消点赞，人数变化。
