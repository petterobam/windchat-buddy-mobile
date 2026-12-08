# 品牌与吉祥物素材

有风 Buddy Mobile 的源码以 AGPL-3.0 发布（见 [LICENSE](LICENSE)）。品牌图形与角色素材的发布权、商标权和角色授权独立于代码许可证，正式上架前应由项目方按华策品牌规范确认。

## 当前品牌（有风 Buddy Mobile）

| 素材 | 位置 | 说明 |
|---|---|---|
| 有风 Buddy / 花小呆毛绒图标 | `app/assets/brand/windbuddy-*.png`；生成母版 `app/assets/brand/source/`；启动图标 `app/android/app/src/main/res/mipmap-*/`、`drawable/ic_launcher_*`；iOS AppIcon / LaunchIcon；鸿蒙图标 `app/ohos/` | 以花小呆为角色入口，华策红印章虚化为底图，青金风带表达 Agent 调度。设计与使用规则见 [docs/brand/README.md](docs/brand/README.md) |
| 华策印章参考图 | `app/assets/brand/source/huace-seal.jpg` | 项目方提供的公司标识参考；正式图标中作为虚化背景使用 |
| 电脑端连接插件图标 | `icon.png`、`packages/plugin/icon.png`、插件仓库 `docs/logo.png` | 与移动端共享底色和花小呆，右下为手机连接徽章 |
| 花小呆伙伴小屋动画包 | `app/assets/pets/windbuddy-detail/`；原始 Utopai 图集 `app/tool/pet_src/windbuddy-utopai/raw/`；构建脚本 `app/tool/build_windbuddy_utopai_pack.py` | 28 组、224 帧连续像素动画，伙伴小屋 iOS/Android 共用；由有风 Buddy 内置 Utopai Pai Image 基于原始像素身份生成 |

品牌栅格母版由华策 MaaS 生图模型 `openai/gpt-image-2` 根据项目方提供的花小呆与华策印章参考图生成；`app/tool/make_windbuddy_brand.py` 只做裁切、留白、插件徽章和平台尺寸派生。生图参数、Key 来源和失败排查见 [docs/brand/image-generation.md](docs/brand/image-generation.md)。

## 上游遗留素材

以下素材来自 DSH-TUI / DeepSeek 生态，不属于有风 Buddy 的新品牌，也不在本项目的商标授权范围内。移动端已不再用它们作为启动动画、应用图标或运行中的活动指示器；仍保留在源码中的部分仅供上游兼容、测试或历史参考。

| 素材 | 位置 | 来源与处理 |
|---|---|---|
| 旧花小呆伙伴舞台中间产物 | `app/tool/make_windbuddy_companion_art.py`、`app/assets/companion/windbuddy/body.png` | 不再作为伙伴小屋运行时；当前伙伴小屋使用 `windbuddy-detail` Utopai 动画包 |
| 酒馆内置角色卡 | `app/assets/tavern/starter_*.charx`、`starter_*.png` | 四张完整 CHARX 角色卡及封面，由 `make_windbuddy_companion_art.py` 生成 |
| Deepy 小鲸鱼（像素桌宠） | `app/tool/pet_src/deepy-whale/`、`app/assets/pets/deepy-whale/` | DSH-TUI 吉祥物；后续由花小呆官方角色素材替换 |
| 小粉鱼（半身桌宠） | `app/tool/pet_src/pink-fish/`、`app/assets/pets/pink-fish/` | ccch1mneyyy 的原创形象；后续由花小呆表情/动作包替换 |
| 鲸娘（像素鲸鱼娘表情） | `app/tool/pet_src/whale-girl/`、`app/assets/pets/whale-girl/`、`app/assets/star/star_whale.webp`、`star_month1.webp` | DSH-TUI 吉祥物；新品牌不再新增使用，待花小呆授权素材替换 |
| 旧 DSH Go 鱼尾品牌 | Git 历史中的 `app/assets/brand/glyph-*.svg`、`tile.svg`、`brand_glyph.g.dart`、`make_brand_mark.py` | 已从当前工作树移除；不再作为有风 Buddy 的启动、侧栏或分享图形 |

旧鲸鱼素材的版权归各自作者，具体第三方声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。如果继续保留用于兼容测试，不得在对外发布的 App、商店截图、官网或插件广场中作为有风 Buddy 品牌出现。

go.dshtui.com 首页（`site/home/`）由社区开发者 ClayGao233 / 采云师烧饼制作，网页本身的来源和使用条件见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。其中的旧版 DSH Go 品牌图形、`dist/assets/dsh-go-pop.svg`、`dist/assets/author/share.png`（`docs/assets/social-preview.png` 的副本）和功能展示图里的鲸娘形象同样适用本页的条件；它们不得用于有风 Buddy Mobile 的新品牌物料。

仓库首页 README 用到的展示素材 `docs/assets/`（首图、社交预览图、桌宠动图、社群二维码）同样适用本页的条件：可以随本仓库一起查看和转载介绍，不要用在你自己发布的产品上。

像素宠物包由 `app/tool/make_pet_pack.py` 从 `app/tool/pet_src/` 生成；伙伴小屋的 Utopai 动画包由 `app/tool/build_windbuddy_utopai_pack.py` 重建。当前品牌图形母版保存在 `app/assets/brand/source/`，平台文件由 `app/tool/make_windbuddy_brand.py` 派生。工具脚本本身和其他源码一样，以 AGPL-3.0 发布。

伙伴小屋的 Live2D 素材不在这个仓库和 APK 里：Cubism Core（Live2D 专有许可）、Cubism Web Framework（Live2D Open Software License）和角色模型都打成单独的素材包，用时才放进手机，见 [docs/design/companion.md](docs/design/companion.md)。模型的作者和授权写在素材包的 `character.json` 里，App 菜单底部原样显示。

第三方的代码、字体、图标和运行时组件见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 端上语音模型

语音通话的判停模型放在 `app/android/app/src/main/assets/speech/`，随 APK 打包，按各自的许可证使用，不受上面的品牌素材限制。
要重新下载并校验，运行 `python3 app/tool/fetch_speech_models.py`。

| 文件 / 版本 | 固定来源 | SHA256 | 许可 |
|---|---|---|---|
| `silero_vad.onnx` / Silero VAD v6.2 | [snakers4/silero-vad, be95df9](https://raw.githubusercontent.com/snakers4/silero-vad/be95df9152c0d7618fa1edfeb296fc3dae32376f/src/silero_vad/data/silero_vad.onnx) | `1a153a22f4509e292a94e67d6f9b85e8deb25b4988682b7e174c65279d8788e3` | MIT；同目录 `silero-LICENSE.txt` |
| `smart-turn-v3.2-cpu.onnx` / smart-turn v3.2 int8 | [pipecat-ai/smart-turn-v3, f766f81](https://huggingface.co/pipecat-ai/smart-turn-v3/resolve/f766f81d3cfdf7737ac64aad813d91bbfd56bf93/smart-turn-v3.2-cpu.onnx) | `2bb026316b14a660486a75b1733cd3fbab8c2fd0314dc9af7be49f8cca967e4f` | BSD-2-Clause；同目录 `smart-turn-LICENSE.txt` |

前端按 [smart-turn 的官方推理示例](https://github.com/pipecat-ai/smart-turn/blob/main/inference.py)
使用 Whisper 8 秒特征，含补齐后的波形标准化 `do_normalize=True`。
Android / JVM 的 ONNX Runtime 均固定 1.27.0（MIT）。
