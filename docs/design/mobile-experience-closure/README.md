# 有风 Buddy 移动端体验闭环

更新时间：2026-12-04

本目录记录移动端三项体验问题的完整方案、实现边界和发布证据：

1. 酒馆不再要求用户单独配置 DeepSeek API Key，登录后复用有风 Chat 同步的华策 MaaS 托管模型。
2. 对话内的语音通话不再被 DeepSeek Key 卡住；对话模型走当前会话模型，语音识别/合成走可用语音路由。
3. 伙伴小屋内置花小呆素材形象，首次进入不依赖创意工坊或外网素材包。
4. 创意工坊迁到 `chat.huacemedia.com`，复用有风账号、OSS 与审核能力，形成移动端浏览、安装、投稿、撤回、举报闭环。

## 目录

- [model-and-voice.md](model-and-voice.md)：模型同步、酒馆接入、通话语音路由。
- [companion.md](companion.md)：伙伴小屋花小呆 sprite 方案与 Live2D 兼容边界。
- [creative-workshop.md](creative-workshop.md)：Chat 创意工坊 API、存储、审核和移动端协议。
- [implementation-log.md](implementation-log.md)：逐项实现与验证记录。
- [release.md](release.md)：Android 安装、调试与 TestFlight 发布状态。

## 关键决策

- 酒馆的默认主渠道是“华策模型”，不是 DeepSeek。DeepSeek 和自定义渠道继续保留为显式高级选项。
- 移动端不保存个人 MaaS API Key。只持有 Chat 签发的短时模型代理凭据，登录失效时清理。
- 语音通话的“对话模型”和“语音服务”分开：即使没有 DeepSeek Key，也必须有系统/本机语音兜底。
- 伙伴小屋不把 PNG 像素包伪装成 Live2D。花小呆先使用 sprite 渲染；Live2D 仍作为可选高级素材。
- 创意工坊不再以 `go.dshtui.com` 为默认入口。移动端使用 `chat.huacemedia.com` 与有风账号登录。
- 创意工坊素材包使用内容寻址 SHA-256、不可变 OSS 对象和独立审核状态；不把移动素材塞进桌面插件包格式。

## 验收基线

- Android 真机安装并完成登录、酒馆消息、伙伴小屋、语音通话和创意工坊访问。
- iOS Simulator 构建通过；TestFlight 构建与上传状态可追溯。
- `flutter analyze --no-fatal-infos`、定向 Flutter/Dart 测试、后端 pytest、前端 TypeScript 检查通过。
- 发布记录中保留版本号、构建号、设备、归档路径、上传结果和未解决项。
