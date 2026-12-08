# 实现记录

## 2026-12-04

### 移动端

- 新增花小呆像素包 `app/assets/pets/windbuddy/` 与生成脚本。
- 默认宠物改为花小呆，并迁移旧默认 `deepy-whale`。
- 酒馆新增华策托管模型开关、模型同步、短时凭据刷新和渠道选择。
- 伙伴小屋新增 `CompanionSpriteStage`，内置花小呆，不依赖 Live2D zip。
- 语音通话新增两层免 Key 兜底：
  - iOS `SFSpeechURLRecognitionRequest` 识别通话 WAV。
  - Android/其他平台在已下载流式识别模型时，用 sherpa 模型识别整段通话录音。
- 创意工坊默认 origin 改为 `https://chat.huacemedia.com`，接入 WindChat 登录态。
- `ITSAppUsesNonExemptEncryption=false` 写入 iOS Info.plist，避免 TestFlight 处理停在缺失出口合规。

### Chat

- 新增创意工坊数据库表：
  - `creative_workshop_submissions`
  - `creative_workshop_reports`
- 新增 `/api/workshop/v1/capabilities`。
- 新增 `/market/workshop.json` 公共目录。
- 新增投稿、上传、撤回、举报、管理员审核接口。
- 新增 `/creative-workshop` Web 页面。
- OSS 使用内容寻址路径，下载强制 SHA-256。
- 后端单元测试已通过：`backend/tests/test_creative_workshop.py`（3 passed）。
- 后端已部署到 `chat.huacemedia.com`：
  - `/api/workshop/v1/capabilities` 返回 200，账号 origin 为 `https://chat.huacemedia.com`。
  - `/market/workshop.json` 返回 200，当前目录为空。
  - `/creative-workshop` 页面已上线。
- 两次 Chat 提交已推送：`1c6033e`、`5fd83a1`。
- 服务器原有未提交改动已用 `git stash` 保存为 `stash@{0}`，未丢弃。

### 验证状态

- Flutter analyze：通过，0 issues。
- 核心定向 Flutter/Dart 测试：通过，覆盖宠物、酒馆、伙伴小屋、语音通话、酒馆渠道、创意工坊客户端/认证。
- 后端创意工坊定向 pytest：3 passed。
- 前端 TypeScript：通过。
- 前端 Vite 构建：通过（使用临时去签名 Node 运行 Rollup；Codex 内置 Node 原始签名无法加载 Rollup 原生模块）。
- Android：
  - 真机 OnePlus 7 Pro（GM1910，Android 12）安装成功。
  - 版本 `0.1.2 (2030487004)`。
  - 首开与设置页显示花小呆。
  - 伙伴小屋直接进入内置花小呆，可触摸互动。
  - 创意工坊从 Chat 打开成功，显示空目录。
  - 投稿页打开成功，不再要求 GitHub 登录。
  - 下载 198 MB 流式语音模型成功；未配置 DeepSeek Key 时语音通话进入“在听”状态。
- TestFlight：
  - `0.1.2 (2030487006)` 归档、导出、验证、上传成功。
  - Delivery UUID：`90451f6e-ace0-40ef-9e8e-bbfda75452ca`。
  - `processingState=VALID`，`buildAudienceType=APP_STORE_ELIGIBLE`，`usesNonExemptEncryption=false`。
  - 已加入内部组 `Wind Buddy Internal`，`internalBuildState=IN_BETA_TESTING`。

### 2026-12-07 花小呆清晰化与 TestFlight

- `make_windbuddy_pet.py` 将逻辑画布提升到 `138×144`，保留 4× 像素化输出，减低 Retina 屏幕上的大块放大感。
- 动画由 19 组扩展到 29 组，新增 `wave`、`spin`、`dance`、`stretch`、`yawn`、`shy`、`peek`、`cheer`、`sit`、`sneeze`。
- 伙伴小屋把点击、双击、长按、表情和活动映射到新动作；空闲轮换缩短并加入探头、伸懒腰、打哈欠、转圈和跳舞。
- 定向测试：pet pack、pixel sampling、动作映射、伙伴小屋页面全部通过。
- TestFlight `0.1.3 (2030490351)` 已上传、处理为 `VALID`，加入 `Wind Buddy Internal`，状态 `IN_BETA_TESTING`。


## 2026-12-07 小酒馆与伙伴小屋体验补齐

- 酒馆：修正华策托管模式下仍出现 DeepSeek Key 提示的问题；Key 门禁现在只对显式 DeepSeek 渠道生效。
- 酒馆：新增四张内置 CHARX 角色卡和带封面的选择页，空书架可直接挑选，资源库也保留入口。
- 伙伴小屋：高分辨率毛绒身体 + Flutter 实时表情/眨眼/口型 + 连续动作和漂浮表情图标，替换整屏像素放大。
- 伙伴小屋：新增「本机」入口；本机完整会话会显式使用登录后的华策模型，避免旧默认模型导致无法对话。
- 验证：定向 Flutter/Dart 测试、静态分析和资源解码检查。


### 2026-12-07 0.1.4 TestFlight

- 版本 `0.1.4 (2030490782)` 已归档、导出并通过 `altool` 上传。
- Apple 处理状态 `VALID`，Build audience `APP_STORE_ELIGIBLE`，出口合规不加密。
- 已加入内部 TestFlight 组 `Wind Buddy Internal`，内部构建状态 `IN_BETA_TESTING`。
- IPA SHA-256：`afdd1a8e4fed92a1835781d802b270ed4fe481185219ad7fef882f5d9e924a36`。
- 上传仅有一条未来 SDK 要求警告：2027 年 4 月起需使用 iOS 27 SDK。
