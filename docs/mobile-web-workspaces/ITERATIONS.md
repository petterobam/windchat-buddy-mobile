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
