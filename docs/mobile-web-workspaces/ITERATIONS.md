# 迭代记录

## 2026-12-04

- 从 `origin/main@5c1aba269` 建立独立 worktree 与分支 `codex/mobile-web-workspaces`，避免覆盖主工作区中的宠物、抽屉和本地化未提交改动。
- 核查 Desktop 当前实现：消息、会议为原生主面板，文档为隔离 WebView。
- 核查 `aigc-wind-chat/frontend`：现有 Web 路由为 `/messages` 和 `/documents`，没有独立 `/meetings` 页面。
- 核查会议服务端：`ImMeetingParticipant` 当前唯一键为 `(meeting_id, user_id)`，同账号多端会共用参与者和信号游标。
- 确认 `/meetings` 在生产站点只是 SPA fallback，不包含会议实现。
- 建立本目录和上述实施/验收计划。

### M1 移动端工作区骨架

- 新增 `WebWorkspaceSurface` 状态与抽屉/宽屏 rail 入口。
- 新增 `WebWorkspacePage`：原生标题栏、优先使用菜单/关闭按钮、WebView 返回与账号切换按 surface 重建。
- 接入消息 `/messages`、文档 `/documents`，并预置会议 `/meetings` 入口。
- WebView 仅允许有风 Chat 与官方飞书认证域名；外站交给系统浏览器。
- 注入短生命周期 Web 登录态，并通过 `WindBuddyTokenSync` 将 Web 页面轮换后的 refresh token 写回原生安全存储。
- WebView 麦克风请求接入现有 `VoiceBridge.requestPermission()`，为会议页面准备 Android/iOS 权限路径。
- 新增工作区状态、身份参数和菜单测试；`flutter analyze --no-fatal-infos` 通过，3 个工作区测试通过，抽屉流与返回测试通过。

### M2/M3 会议客户端身份与 Web 会议页

- `aigc-wind-chat` 分支 `codex/meeting-client-identity`：
  - 新增 `im_meeting_clients`，客户端键包含 Auth App ID、产品 App ID、渠道、设备 ID、安装 ID、surface 和用户 ID。
  - 同步游标、静音、网络和 WebRTC 信号改为按客户端实例隔离。
  - `/join`、`/sync`、`/signals`、`/leave` 保留旧字段兼容，并返回 `client_id` / `client_session_generation`。
  - 同一设备重新入会会轮换 `session_generation`，旧代次同步返回 `MEETING_CLIENT_SESSION_REPLACED`。
  - 新增 `/meetings` 移动优先 Web 页面：列表、创建、会议号加入、音频 mesh、静音、离开、主持人结束。
  - 后端会议/数据库测试 34 项通过；前端 TypeScript 检查通过，前端测试 187 项通过。
- 移动端账号 token 注释更新为“Web 工作区使用受控副本并回写轮换”。

### 部署与发布

- `aigc-wind-chat@7396248072b6` 已推送到 `origin/master`。
- 生产前端已部署；`https://chat.huacemedia.com/meetings` 加载新的 `MeetingPage` bundle。
- 生产后端 3 个 API 副本已切到独立 clean release 挂载并健康；数据库 schema 已迁移到 `31`，`im_meeting_clients` 存在。
- Android arm64 debug APK 构建成功；无线设备 `192.168.3.129:39481` 已连接。设备锁屏导致安装/验收等待用户解锁。
- iOS 0.1.2 archive 和 IPA 导出成功，`altool --validate-app` 通过。
- TestFlight 首次上传 build `2` 后未出现在 builds 列表，改用高于历史构建号的 `2030486341` 重新归档并上传。
- TestFlight 0.1.2 build `2030486341` 已处理为 `VALID`，build ID `39e7ffbc-fee8-4fb0-b16d-0715308ba644`，并加入 `Wind Buddy Internal` 内部测试组；测试员 `petterobam@icloud.com` 状态为 `INSTALLED`。
- IPA：`app/build/ios/ipa-0.1.2-2030486341/dsh_app.ipa`，SHA-256 `3f3ad04bc4f8f25567113be2d3edc36965c27342a724eb8f31efa5ea3e954f83`（待最终复核）。
- 已将 build `2030486341` 加入 `Wind Buddy Internal`，并写入中英文 TestFlight “新增内容”。
- 生产复核：`/api/health` 返回 `{"ok":true}`；`/meetings` 返回 200 且加载 `MeetingPage` bundle。
- iOS Simulator arm64/x86_64 构建通过并安装启动 `Runner.app`；启动日志到达 `launch screen: gone` / `dsh-startup finished`，首屏正常渲染。
- Android 阻塞复核：连续三轮检查 `192.168.3.129:39481` 均为 `isKeyguardShowing=true`；`pm install` 长时间等待后已取消。APK 已保留在 `/data/local/tmp/app-arm64-debug.apk`，设备解锁后直接重试安装即可。

### Android 真机验收完成

- 设备：OnePlus 7 Pro（GM1910），无线 ADB `192.168.3.129:39481`。
- 使用完整 runtime bundle 重新构建 arm64 debug APK（build `2030487001`），安装启动成功。
- 飞书授权登录成功，账号为欧阳洁；无需额外网页登录。
- 抽屉顶部已显示“消息 / 会议 / 文档”，三者均能打开真实生产 Web 工作区。
- 消息页加载历史会议群聊和实时连接；文档页显示飞书云文档已连接；会议页加载 9 场历史/进行中会议。
- 加入“快速投屏会”成功，会场显示手机与电脑两个设备。
- 首次会议麦克风失败，定位为 Android 清单移除了 `MODIFY_AUDIO_SETTINGS`；恢复该权限后重新构建，会场不再出现麦克风启动错误。
- `flutter analyze --no-fatal-infos`、iOS Simulator、Android debug 构建和 `git diff --check` 均通过。

### 底部工作区导航（2026-12-07）

- 将消息、会议、文档入口从抽屉顶部移到固定底部菜单。
- 底部顺序固定为“对话 / 消息 / 会议 / 文档”，对话在最左侧并作为默认选中项。
- 对话页、消息页、会议页、文档页共享同一底部导航；键盘弹出时底部菜单自动隐藏。
- 宽屏 rail 不再重复放置三个 Web 工作区入口；抽屉只保留会话与工作区内容。
- Android 真机验证：对话默认高亮，消息/会议/文档可切换且持续保持底部导航；返回对话正常。
- 新增底部导航 Widget 测试，并更新相关 shell、drawer、workspace、quick-panel goldens。

### 文档与消息移动端适配（2026-12-07）

- `aigc-wind-chat@7b5c10a`：文档列表在手机端优先展示正文，飞书连接、偏好和管理员设置收进右上角全屏底部 Sheet；文档详情协作者面板改为覆盖式面板，正文编辑器占满剩余视口。
- 消息页新增移动端长按消息操作 Sheet，支持回复和复制文本；表情包改为响应式尺寸，并移除手机端常驻回复按钮。
- 全局搜索切换为独立的移动搜索模式，包含返回、关闭和全屏结果区；当前会话搜索、会话详情和回复输入区同步改为移动触控尺寸。
- 原生 WebView 在软键盘弹出时按 `viewInsets.bottom` 收缩，避免输入框和发送按钮被键盘覆盖。
- 前端 TypeScript 检查通过，190 项前端测试通过；Flutter 全量分析无问题，底部导航与工作区状态定向测试通过。
- 生产前端已部署；Android 真机断连前验证文档列表、设置 Sheet、文档正文详情，以及消息表情包和长按操作 Sheet。iOS 26.5 Simulator 验证消息工作区加载、底部导航和表情包长按操作 Sheet。会议工作区与 iOS 文档工作区仍需后续设备回归。

### 嵌入认证与缓存兜底（2026-12-08）

- Web 认证启动器支持从一次性 URL fragment 读取 access/refresh token，写入 localStorage 后立即从地址栏和历史记录中移除；移动端不再把 token 放进会发送到服务器的 query。
- WebView 通过 `WindBuddyWorkspaceAuth` 桥接 401：原生端强制刷新旋转 token、重建 WebView 并重新加载，而不是先清空登录态后留下重试页。
- token 回写桥会在页面加载后比较 WebView 与原生 token；Web 端先完成刷新时，新 token 会回写原生安全存储，避免下次打开使用旧 refresh token。
- 消息和文档增加账号隔离的 localStorage 缓存，`cache_scope` 使用当前有风用户 ID。接口网络失败但页面资源已加载时，优先展示最近缓存并明确提示处于离线缓存状态。
- Web 端 194 项测试、TypeScript 检查和生产 Vite 构建通过；移动端 Flutter 全量分析及工作区定向测试通过。
- Android 真机安装 `0.1.4 (2030492289)` 后验证消息、文档工作区均能通过一次 token bootstrap 正常加载，URL 日志中不再出现 token。
