# 移动端消息、会议、文档 Web 工作区

> 状态：实施中
> 分支：`codex/mobile-web-workspaces`
> 起始基线：`origin/main@5c1aba269`
> 目标：在 `windchat-buddy-mobile` 原生壳内完成消息、会议、文档三个工作区，登录后直接使用，并在 Android 无线调试与 TestFlight 安装包上完成体验验收。

## 1. 目标与边界

- 移动端主界面保留现有原生会话、抽屉和宽屏 rail。
- 在抽屉品牌/新对话下方、搜索与会话列表上方增加“消息 / 会议 / 文档”入口；宽屏 rail 同步提供入口。
- 三个入口打开 `chat.huacemedia.com` 对应工作区，不在 App 内再次登录。
- 消息：复用现有 `/messages` Web 页面。
- 文档：复用现有 `/documents` Web 页面。
- 会议：在 `aigc-wind-chat` Web 前端增加移动端可用的 `/meetings` 页面，并复用会议 API 与 WebRTC 音频链路。
- 会议 P2P 注册必须从“用户级”升级为“客户端级”：
  - AIGC Auth App ID
  - 产品/构建 App ID（兼容 Stable / Beta）
  - 渠道 `stable | beta`
  - 用户设备 ID
  - 安装 ID
  - 用户 ID
  - 每次入会的会话代次
- 会议成员邀请、权限、纪要继续按用户；音频 mesh、投屏信令、同步游标和在线状态按客户端实例。
- 本计划不引入只读 PWA；iOS 与 Android 都使用原生 Flutter 壳和平台 WebView。

## 2. 实施顺序

### M0：契约与骨架

- 建立独立文档目录和迭代记录。
- 定义移动端 Web 工作区状态、路由和菜单入口。
- 定义会议客户端实例信封和向后兼容字段。
- 为 Android 无线调试和 TestFlight 预留验收步骤。

### M1：消息与文档

- 新增 Flutter Web 工作区页面，支持：
  - 当前账号 access/refresh token 注入。
  - 仅允许 `chat.huacemedia.com` 与官方飞书认证域名。
  - 外链系统浏览器打开。
  - WebView history 优先返回。
  - 账号切换时清理 WebView 存储。
- 消息入口加载 `/messages`。
- 文档入口加载 `/documents`。
- 增加 Widget 测试，覆盖菜单可见性、工作区切换和返回行为。

### M2：会议客户端身份

- 后端新增会议客户端表，保留现有参与者行作为成员/邀请兼容层。
- `/join`、`/sync`、`/signals` 增加客户端实例字段，并保留旧客户端字段。
- 同一账号多端同时入会时使用不同客户端实例。
- 同一设备重连时用 `session_generation` 失效旧会话。
- 增加后端测试：Desktop + Mobile、Stable + Beta、同设备重连、旧客户端兼容。

### M3：移动端会议页面

- 在 `aigc-wind-chat/frontend` 增加 `/meetings`：
  - 会议列表、创建会议、会议号加入。
  - 音频 mesh、静音、离开、主持人结束。
  - 参与者状态、会议同步、重连提示。
  - 移动布局和安全区适配。
- P0 只要求音频会议；屏幕共享、摄像头、后台音频和系统级会议通知放到后续迭代。
- 会议页面通过 URL 查询参数接收：
  - `embedded=mobile`
  - `app_id`
  - `channel`
  - `device_id`
  - `installation_id`
  - `surface=mobile`
- 身份参数只用于形成客户端注册键，最终由服务端结合登录 token 和设备注册记录校验。

### M4：移动端联调与体验

- Android 真机无线调试：
  - `adb pair` / `adb connect`
  - 构建 arm64 debug APK
  - 安装、启动、登录、消息、文档、会议逐项验收
  - 记录设备型号、系统版本、无线地址和结果
- iOS Simulator 先完成构建与界面巡检。
- 真机 TestFlight：
  - 更新构建号和版本号。
  - 归档、导出、上传 App Store Connect。
  - 等待 TestFlight 处理完成，记录 build 号和测试入口。
- 用户体验前确认：
  - 三个入口无需二次登录。
  - 消息、文档可正常浏览和返回。
  - 会议可入会、开麦、静音、离会。
  - 同账号手机与 Desktop 同会不串音频信令。

## 3. 验收清单

- [x] 抽屉和 rail 显示消息、会议、文档入口。
- [x] 消息 Web 工作区可打开并保持登录态。
- [x] 文档 Web 工作区可打开并保持登录态。
- [x] 会议 Web 工作区可创建、加入和退出音频会议。
- [ ] 账号切换不串 WebView token、cookie 或会议身份。
- [x] 同一账号多客户端同会时 P2P 信号按客户端隔离。
- [x] 同一设备重连后旧会话代次被拒绝。
- [x] Android 真机无线调试记录完成：OnePlus 7 Pro / Android 12，消息、会议、文档均已登录后直接打开；会议进入双设备房间。
- [x] iOS Simulator 构建与启动巡检完成。
- [x] TestFlight 上传并处理完成：0.1.2 build 2030486341，processingState=VALID，已加入 Wind Buddy Internal。
- [x] 用户可在 TestFlight 安装并体验（内部测试组已有已安装测试员）。

## 4. 风险与回退

- 会议 WebView 的 iOS/Android 麦克风权限、音频路由和后台行为必须真机验证；P0 不承诺后台持续音频。
- 现有 Web 页面使用 localStorage token；首版允许受控注入，但后续应改为一次性 handoff 或原生 auth bridge。
- 会议 Web 页面不存在于当前 `aigc-wind-chat/frontend`，M3 是新增 Web 页面，不是单纯嵌 URL。
- Desktop 会议客户端仍需后续跟进客户端实例字段；本仓库先保证新字段向后兼容。
