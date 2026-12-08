# 模型与语音通话

## 现状根因

### 酒馆

本机 DSH 已经能把 Chat 返回的短期模型代理凭据安装成 `huace-default` provider；但酒馆由独立 `TavernModelConfig` 驱动，默认仍读取 `settingsProvider.apiKey` 并访问 DeepSeek。因此：

- 本机聊天登录即可用华策模型。
- 酒馆仍要求 DeepSeek API Key。

### 语音通话

通话的对话消息本身走当前会话模型。真正依赖 DeepSeek 的是语音链路：

- 通话识别默认优先 DeepSeek ASR，再尝试本机 SenseVoice。
- 如果既没有 DeepSeek Key，也没有本机语音模型，通话会在识别阶段结束。
- iOS 没有本机 SenseVoice 时尤其明显。
- TTS 在 DeepSeek 不可用时可回落系统音色，但识别端没有同等兜底。

## 实现方案

### 酒馆华策渠道

- 新增酒馆设置字段 `useWindChatManaged`，新装和未显式选择渠道的用户默认开启。
- 启用时，酒馆直接使用 `MobileModelAccessState`：
  - `proxyBaseUrl`
  - 短时 `credential`
  - 从 Chat 同步的模型列表
  - 模型代理的 OpenAI-compatible `/chat/completions`
- `apiKey` 回调在每次生成前检查过期时间，小于 60 秒时请求 `refreshIfNeeded(force: true)`。
- 辅助模型请求复用同一托管渠道，默认关闭 thinking。
- 用户选择 DeepSeek 或自定义渠道后持久化 `useWindChatManaged=false`；再次选择“华策模型”时恢复。
- DeepSeek API Key 行只在显式选择 DeepSeek 且没有自定义渠道时显示。

### 通话语音路由

目标顺序：

1. 用户显式选择的云端 ASR。
2. 用户显式选择的 DeepSeek ASR（有 DeepSeek 账号或 Key 时）。
3. 本机引擎 SenseVoice（可用时）。
4. 已下载的流式识别模型（sherpa，Android 等平台可在设置 › 语音下载约 198 MB）。
5. 系统文件识别（iOS `SFSpeechURLRecognitionRequest`）。

TTS：

1. 用户选择的语音服务。
2. DeepSeek TTS（有凭据时）。
3. 系统语音（已有的 `_settleVoice` 回退）。

实现上新增 `VoiceBridge.transcribeRecording`：

- iOS 用 `SFSpeechURLRecognitionRequest` 识别通话录下的 WAV。
- Android 保留本机 SenseVoice 为主；没有引擎时返回 null，由用户配置云端 ASR。
- `SystemVoiceCloud` 把平台文件识别包装成通话可用的 `VoiceCloud`。
- `StreamingAsrVoiceCloud` 用已下载的 sherpa 流式模型识别整段 WAV；真机已验证下载模型后、无 DeepSeek Key 时通话进入“在听”。
- 登录后、无 DeepSeek Key 时，通话仍能使用本机识别 + 当前华策对话模型 + 系统 TTS。

## 后续确认项

华策 MaaS 是否提供可用的 ASR/TTS 模型与代理配额。确认前不假设“文本模型代理=语音能力”；系统/本机语音是登录即用的兜底。


## 2026-12-07 回归修正

- 酒馆的 DeepSeek Key 提示条件改为只检查“显式选择 DeepSeek 且没有 Key”；华策托管渠道不再触发该提示。
- 伙伴小屋新增显式的「本机」入口：选择后切到本机 Host、启动本机引擎，并刷新华策模型访问。
- 本机完整模式的伙伴新会话会显式指定 `huace-default` / 当前华策模型，避免继承引擎里旧的 DeepSeek 默认模型；该选择只影响伙伴会话，不改写全局默认。
