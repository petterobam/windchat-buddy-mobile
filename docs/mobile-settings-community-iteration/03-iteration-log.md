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

1. **本机图像/视频已改为内置 profile bundle，不再依赖市场安装。**
   - 工具注册、MaaS `/queue/*` 代理、可写开关和默认模型均已接通。
   - `dsh-media` 市场插件仍保留为高级自定义路径，但不是移动端产品入口。
2. **搜索 runtime 已成功产出，但升级兼容门禁阻止现有环境采用。**
   - 使用更新后的 Ubuntu deb 锁成功构建 `r15-dsh0.2.2-rc.1-node24.22.1-ubuntu24.04.5-5bc8ff8171c3`，归档中确认存在 provider 文件和 overlay 配置。
   - 安装到已有 Linux 环境时被运行时 base 兼容检查拒绝；已撤回 deb 锁变更并恢复旧兼容 runtime，未发布该 runtime。
   - 需要先完成 runtime base 迁移/兼容策略，再做一次 clean-install 与 upgrade-startup 双路径验收。
3. **Chat 社区页尚未部署到生产。** 本地 `/community` 页面和移动端已认证 WebView 路由已验证；当前真机连接的生产站点尚无该路由，因此显示的是旧 Chat 根页。前端部署后再做最终真机回归。
4. **产品点赞生产接口尚未部署。** Web 本地预览已验证按钮和人数 UI；生产 `/product` 需要后端和前端的下一次部署后生效。

## 2026-12-10 · 第 3 轮：图像与视频改为内置工具

### 决策

- 不要求用户安装插件市场里的 `dsh-media`。
- 复用 PC 客户端的模型侧 `image_generate` / `image_models` 与
  `video_generate` / `video_models` 工具实现，作为移动 runtime 的内置
  profile bundle `@windchat/builtin-generation`。
- 图片、视频仍默认关闭；设置页只提供两个开关和默认模型选择，其他超时、
  模型目录和自定义配置继续保留。
- 内置 bundle 在本地 profile 中由 App 自动选中，不进入用户可见的插件市场安装流程。

### 实现

- `runtime/builtin-generation/`：
  - 收录 PC 客户端图片/视频工具和所需依赖 chunk；
  - MaaS 模型列表、`/queue/*` 提交、状态轮询和结果下载统一改走
    `https://chat.huacemedia.com/api/mobile/model-proxy`；
  - 使用本地凭据 `HUACE_MAAS_API_KEY` 与 `WIND_CHAT_ACCESS_TOKEN`；
  - `cordis.patch.yml` 只注册两个工具模块，工具模块同时提供可写 settings schema，
    避免 overlay 与 settings carrier 重复 namespace。
- `runtime/lib/rtbuild.py`：
  - 将 bundle 装入 `/opt/dsh/node_modules/@windchat/builtin-generation`；
  - 不再把它作为 command-line overlay 行注册，因为 overlay-owned settings 不可写。
- `app/lib/windchat/mobile_product_state.dart`：
  - 登录同步后保存轮换的 `WIND_CHAT_ACCESS_TOKEN` 到本地 Host 凭据；
  - 首次同步自动对本地 profile 执行内置 bundle enable/install；
  - 安装后刷新插件与 engine settings 状态，使设置页立即出现开关。
- `aigc-wind-chat`：
  - 移动模型代理支持 `queue/*` 路径，转发到 MaaS origin 的 `/queue/*`，
    同时保留 `/v1/*` 的既有代理语义。

### 根因修正

- 首次真机仍显示“在此主机上安装”。通过 VM service 检查运行态 provider，
  确认 Host 已返回 `desktop-image-generation` / `desktop-video-generation`，
  且 settings 可写。
- 根因是移动设置页只识别 PC settings carrier 的命名空间
  `desktop-image-generation-settings` / `desktop-video-generation-settings`，
  而内置工具 bundle 暴露的是无 `-settings` 后缀的工具模块命名空间。
- 现已同时识别两套命名空间；PC 远程宿主和移动内置 bundle 共用同一页面。
- Android debug APK 升至 `0.1.7+2030493514` 后重新安装，真机确认两个开关、
  默认模型选择、启停持久化均生效。

### 移动端 pai-image 失败修正

- 真机历史记录显示 `pai-image` 提交返回 HTTP 404；实际请求已到达移动模型代理，
  但生产后端仍把 `queue/utopai/pai-image` 拼成上游的 `/v1/queue/...`。
- `aigc-wind-chat` 提交 `0a6d371` 将移动代理的 `queue/*` 映射到 MaaS origin
  的真实 `/queue/*`，同时保留原有 `/v1/*` 语义；已推送并部署后端。
- 验证：生产代理对空提交返回 `prompt is required`（400），不再 404；
  Android 真机 `pai-image` 生成成功，历史记录为 1024×1024、76,282 字节，
  上游任务状态 `COMPLETED`。

### 验证

- `flutter analyze --no-fatal-infos`：通过，无问题。
- `flutter test test/windchat/mobile_product_state_test.dart`：通过，12 项。
- `flutter test test/media/media_settings_page_test.dart test/settings/media_settings_test.dart`：
  通过，38 项。
- `node --test runtime/tests/builtin-generation-package.test.mjs`：通过，5 项。
- Chat `tests/test_buddy_usage.py`：通过，9 项。
- ADB OnePlus 7 Pro：
  - 真机装入内置 bundle 后，`pluginManager/listBundles` 显示 bundle enabled；
  - `settings/describe` 只出现 `desktop-image-generation` 和
    `desktop-video-generation` 两个 namespace；
  - 直接 `settings/mutate` 打开图片开关成功，说明 profile bundle 设置可写；
  - 关闭后恢复默认关闭。

## 2026-12-11 · 第 4 轮：保存到 Download 后的登录失效恢复

### 真机现象

- 在 `Generate Simple Cat Image` 会话中再次发送“保存到download”。
- 这一轮约 0.5 秒后失败，界面提示“API Key 无效或已过期”或“这一轮出错了”，但没有重新登录入口。
- 设置页仍显示账号“已登录”，与聊天错误状态矛盾。

### 根因

1. AIGC Auth 的刷新令牌失效响应是 **HTTP 200 + 业务码 `40101`**
   （`{"code":40101,"message":"无效的刷新令牌"}`），不是 HTTP 401。
   移动端只把 HTTP 401/403 和业务码 401/403 归类为登录失效，导致：
   - 没有清理已经不可用的令牌；
   - 被当成普通网络/服务错误；
   - 无法进入需要重新登录的状态。
2. 移动模型同步遇到 401 时只读取已有 access token，没有先用 refresh token
   强制刷新并重放 `registerDevice + prepareModels`。
3. 有风托管模型的 `AUTH` / `INVALID_CREDENTIAL` 被聊天提示行统一映射成
   “API Key 无效或已过期”，并且 `_noticeAction` 明确不给这类错误操作入口。
4. 本地 Host 的 `WIND_CHAT_ACCESS_TOKEN` 与短期模型代理凭据分开轮换；内置
   图像/视频工具保存文件时会使用前者，旧逻辑没有在失败后强制同步新令牌。

### 实现

- `windchat_auth.dart`
  - JWT access token 读取 `exp`，到期前主动刷新。
  - 刷新令牌请求识别业务码 `40101` 为确定失效；网络错误、5xx 仍保留令牌。
  - 登录状态区分 `offline` 与 `sessionExpired`，失效时保留账号展示信息但不再使用旧令牌。
- `mobile_product_state.dart`
  - 模型同步增加“401 后强制刷新并重放一次”的路径，避免无限重试。
  - 等待正在进行的同步结束后，再强制刷新本地 Provider/内置工具凭据，防止登录后立即重试仍读取旧令牌。
- `chat_list.dart` / `notice_row.dart`
  - 有风托管模型认证失败显示“登录已失效，请重新登录”。
  - 提示行提供“重新登录”入口：先静默刷新并同步；只有 refresh token 确定失效时才打开登录页。
  - 恢复成功后自动继续原失败轮次；真实失效登录成功后也会重新同步并重试一次。
- `windchat_account_card.dart`
  - 账号已失效时明确显示“登录已失效，请重新登录”和快速登录按钮，不再显示“已登录”。

### 验证

- `flutter analyze --no-fatal-infos`：通过，无问题。
- `flutter test test/windchat/windchat_auth_test.dart test/windchat/windchat_account_card_test.dart test/windchat/mobile_product_state_test.dart test/chat/notice_action_test.dart`：
  通过。
- ADB OnePlus 7 Pro：
  - 原失败轮次现在显示“登录已失效，请重新登录”与“重新登录”按钮；
  - 点击恢复入口后模型凭据重新同步并重跑“保存到download”；
  - 新轮次完成 1 次工具调用，文件写入
    `/sdcard/Download/有风 Buddy/cat-pai-image.jpg`；
  - `ls -l` 确认真实文件大小 `76,282` 字节。
- Android debug 包升至 `0.1.9+2030495000` 并覆盖安装成功，保留既有登录数据完成上述回归。

## 2026-12-11 · 第 5 轮：iOS 内置图像/视频缺失修正

### 现象与证据

- TestFlight `0.1.9-2030496059` 可以在 iOS 启动本机 DSH，但设置里的图像与视频仍显示“在此主机上安装”。
- 解包 IPA 的 `Payload/Runner.app/dsh-runtime/runtime.zip` 后，manifest 中不存在：
  - `node_modules/@windchat/builtin-generation/package.json`
  - `node_modules/@windchat/builtin-generation/cordis.patch.yml`
  - `lib/image-generation.js` / `lib/video-generation.js`
- Android 与 iOS 的 runtime 构建链不同：Android 走 `runtime/lib/rtbuild.py`，iOS 走
  `runtime/ohos/package/compose-runtime.py` + `tooling/ios/specialize-runtime.py`。
  之前只改了 Android 链，所以 iOS 包没有内置媒体 bundle。

### 修正

- `compose-runtime.py` 现在把 `runtime/builtin-generation/` 注入每个 composed runtime，
  并在 composed DSH 安装清单中声明 `@windchat/builtin-generation` 依赖。
- 该 bundle 作为 installation-owned profile layer 出现，`setBundleEnabled` 只改 profile
  选择，不需要在 iOS 上调用 pnpm 或安装市场插件。
- `ensureBuiltinGenerationBundle` 同时识别 `installed` 与 `availability=installation`；
  已有 TestFlight 用户升级后会在下一次模型同步时自动选中该层。
- iOS 运行时清单和 `verify-engine-payload.py` 都要求 bundle 入口及 DSH dependency
  声明存在，缺任一项都不能归档或发布；`test-engine-payload.py` 增加对应回归用例。

### 当前验证

- `python3 -B tooling/ios/test-engine-payload.py -v`：5 项通过。
- `node --test runtime/tests/builtin-generation-package.test.mjs`：5 项通过。
- `git diff --check`：通过。
- `prepare-engine.sh` 产出 `ios-2d319c3019d939d27378e944`；Simulator app 与
  TestFlight IPA 均通过 `verify-engine-payload.py`，归档中实际存在 16 个
  `@windchat/builtin-generation` 文件，DSH 安装清单声明依赖 `1.0.0`。
- TestFlight `0.1.11 (2030496621)` 上传成功并已加入 `Wind Buddy Internal`
  测试组；App Store Connect 返回 build `287f49dc-ba4b-48ff-b9b0-6c12c08f85c9`
  为 `VALID`。
- 正常 iOS Simulator Debug app 通过 `app-check.mjs --mode launch`：启动 30 秒后
  仍存活且 startup trace 已完成；`ios_local_ui_check` 的调试连接在当前
  Xcode/Flutter 组合下不稳定，本次以正常 App 启动、payload 和 TestFlight
  归档校验为证据。

## 2026-12-18 · 第 6 轮：iOS 本机模型凭据缺失与定向自愈

### 现象与诊断边界

- iPhone 本机模式提示缺少模型 Key，无法对话。
- 用户提供的诊断包为 `0.1.17+2030503604`；生成时间早于
  `fix(mobile): harden managed local model setup`（`88f037ccf`）。
  对应 TestFlight `0.1.18-2030504652` 已上传、`VALID` 并加入
  `Wind Buddy Internal`，但旧诊断包不能证明 `0.1.18` 仍失败。
- 该诊断中的 `hasApiKey:false`、`customProviders:0` 不能直接判定底层数据损坏：
  华策托管模式本来不把 MaaS Key 写进 App 的 DeepSeek Key 字段，也不把
  `huace-default` 放进 App 的自定义渠道安全副本。真正证据应读取本机 DSH 的
  `llm-pi-ai` 路由和 `HUACE_MAAS_API_KEY` 的 `configured` 状态。

### 根因与修复

1. 本机连接可能早于 `llm-pi-ai` 设置可用。旧实现遇到
   `providerSettings()` / `settingsSection()` 返回 `null` 时直接返回，既没有写入
   Provider，也没有写入短期凭据，但界面仍可能显示“模型已同步”。
   现在缺失设置会明确作为可重试的 provisioning failure，进入 1s/3s 重试，
   而不是静默成功。
2. `credentials/set` 成功不再被视为最终成功。本机模型安装后会通过
   `credentials/describe` 回读 `HUACE_MAAS_API_KEY.configured`；若 Provider 路由
   仍在但凭据文件丢失，会定向重写一次短期凭据，仍失败才展示错误。
3. 新增「重新修复本机模型」入口。修复只覆盖：
   - `huace-default` Provider；
   - `HUACE_MAAS_API_KEY` 和可选的 `WIND_CHAT_ACCESS_TOKEN`；
   - 尚未设置过用户选择时的默认模型。
   不清空账号、会话、工作区、其他 Provider、插件或媒体数据。
4. 修复路径强制重写相同的 `huace-default` 配置，用于覆盖残留的损坏路由；
   App 恢复前台时会重新断言托管路由与凭据。并发 apply 增加屏障，确保修复
   等待正在运行的 provisioning 完成，而不是提前返回。

### 验证

- `flutter test test/windchat/mobile_product_state_test.dart`：25 项通过，
  覆盖设置未就绪、缺失凭据二次写入、持续缺失失败、无关 Provider 与用户模型
  选择保留、相同路由强制重写。
- `flutter test test/providers/providers_pages_test.dart`：14 项通过，覆盖
  `huace-default` 只提供“重新修复本机模型”，不暴露手工 Key 编辑或删除。
- iOS 26.5 Simulator 真实本机运行时集成测试通过：实际创建无关 Provider，
  写入 `HUACE_MAAS_API_KEY`，删除凭据后执行定向修复，回读确认凭据恢复，
  且无关 Provider 仍存在。
- `flutter build ios --simulator --debug --no-pub`：通过。
- `flutter analyze`（本次涉及文件）：无问题。
- `tooling/ios/test-local-mode-contract.py`、`test-engine-payload.py`、
  `test-guest-embedding.py`：全部通过。

## 2026-12-18 · 第 7 轮：账号卡常驻入口与防回归记忆

- Provider 详情页的修复入口不足以覆盖真实故障：用户可能停留在账号设置页，
  无法先找到 `huace-default` 渠道详情。`0b4f3c482` 在有效登录账号卡中增加
  常驻「重新修复本机模型」，保留 Provider 详情页入口作为第二路径。
- TestFlight `0.1.20+2030506245` 基于 `b12f11220`，只包含
  `4def31c8c` 的凭据自愈，不包含后提交的账号卡入口
  `0b4f3c482`。这验证了一个发布事实：构建流程成功不等于用户安装包包含
  最新修复，必须以 tag/build 的提交祖先关系和安装包源码为准。
- 验证：账号卡测试 2 项通过；账号卡、模型状态与 Provider 页面合计 41 项
  通过；涉及文件 `flutter analyze` 无问题；iOS Simulator Debug 构建通过。
- 防回归：`AGENTS.md` 新增本机托管模型自愈的发布阻断约束；新增
  `wind-buddy-mobile-development` Codex skill，后续移动端研发必须在模型同步、
  凭据写入、账号卡恢复入口和 TestFlight 来源核验上执行同一门禁。
