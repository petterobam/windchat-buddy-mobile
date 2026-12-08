# 有风 Buddy Mobile 品牌与花小呆视觉系统

> 状态：首版已落地到移动端启动图标、应用内标记与电脑端连接插件  
> 基准日期：2026-12-02  
> 设计载体：华策影视 / 有风 Buddy / 花小呆

![有风 Buddy Mobile 图标](assets/windbuddy-icon.png)

## 1. 设计结论

有风 Buddy 不是单一聊天工具，而是贯穿**办公、制片、协作**的用户 Agent。品牌图形因此不采用“鲸鱼/远程工具/DeepSeek”这类单一功能隐喻，而采用：

1. **花小呆**作为用户熟悉的情绪入口：圆脸、花瓣、爱心，表达陪伴、响应与把事情接住。
2. **华策红印章**作为虚化底图：保留影视公司的文化来源，但不与主图形争夺识别度。
3. **青绿到金色的风带**：表达 Agent 在项目、工作区和会话之间调度信息与动作。
4. **胶片齿孔**：只在边缘以极低对比出现，提示影视制片场景，不把产品做成摄影器材图标。
5. **暖金节点**：表达任务、审批、会议与连接状态；青色节点表达实时协作。

图形中不出现 `DSH`、`Remote`、`DeepSeek`、鲸鱼或文字。桌面端能力仍然是底座，但移动端首先呈现“有风 Buddy”。

## 2. 色彩

| 角色 | 色值 | 用途 |
| --- | --- | --- |
| 深夜蓝绿 | `#06131F` | 默认图标底色、开场背景 |
| 影视青 | `#0E3A45` | 背景高光、品牌氛围 |
| 华策印章红 | `#CC1F33` | 虚化底图、花小呆主色 |
| 花瓣橙 | `#F08A2B` | 花小呆花瓣 |
| 花瓣蓝 | `#58A3D9` | 花小呆花瓣 |
| 花瓣绿 | `#75B66D` | 花小呆花瓣 |
| 花瓣紫 | `#A27ACA` | 花小呆花瓣 |
| 风带青 | `#52DCCF` | Agent 路径、实时状态 |
| 暖金 | `#F2C566` | 任务节点、连接完成 |

背景对比遵循一条原则：**花小呆脸部是画面最亮处**；华策印章只做红色环境光，不与脸部和爱心抢焦点。

## 3. 图形结构

### 3.1 App Icon

- 安全区：主体花小呆保持在图标中央约 66% 的范围内。
- 华策印章以 12 px 左右高斯模糊、约 31% 明度混入背景。
- 上下边缘的胶片齿孔透明度不高于 23%。
- 风带从左下穿过主体右侧，以青色为主、金色节点收尾。
- 图标不依赖文字；缩小到 48 px 仍应辨认出“花脸 + 爱心”。

### 3.2 In-app Mark

应用内使用透明背景的 `windbuddy-mark.png`，不带印章底图，避免在抽屉、分享卡、二维码中心重复红色背景。  
单色场景使用 `BrandMark(color: ...)` 对透明图形做 `srcIn` 着色。

### 3.3 Connector Plugin Icon

插件图标保留同一套背景与花小呆，右下增加**手机 + 连接弧线**徽章，明确这是“把手机连接到电脑端 Buddy”的入口。  
插件与移动端共享底色、花瓣和风带，不另起一套视觉语言。

## 4. 使用规范

- 最小尺寸：应用内彩色标记不低于 `18 px`；主 Logo 不低于 `32 px`。
- 清空区：Logo 四周至少保留图形高度的 `1/6`。
- 不拉伸、不裁切花小呆脸部，不把爱心单独作为主 Logo。
- 不把华策印章改为清晰前景；它始终是虚化底图。
- 不在图标上叠加 `DSH`、`Remote`、`Buddy` 等文字。
- 不将花瓣改成单色渐变；单色只用于脚注、禁用态等辅助场景。
- 深色底使用默认图标；浅色底使用 `windbuddy-icon-frost.png`；需要更沉稳的演出/放映场景使用 `windbuddy-icon-ink.png`。

## 5. 开场动画

默认冷启动动画位于：

- `app/lib/launch/brand_motion.dart`
- `app/lib/ui/launch/brand_launch_motion.dart`

时间线：

| 时间 | 动作 |
| --- | --- |
| 0–420 ms | 系统启动图交接到深夜蓝绿背景 |
| 120–1050 ms | 华策印章红色虚影从中心散开 |
| 180–980 ms | 启动图标轻微呼吸，落回系统图标原尺寸 |
| 420–1450 ms | 花瓣光点与青金风带轨道展开 |
| 1050–1850 ms | “有风 Buddy / 办公 · 制片 · 协作”出现 |
| 1550–2250 ms | 一道低对比光扫过图标 |
| 2350 ms | 动画结束，界面可用后 300 ms 淡出 |

减少动画模式下不播放整段动画，只保留静止图标。

## 6. 资源清单

| 文件 | 用途 |
| --- | --- |
| [assets/windbuddy-icon.png](assets/windbuddy-icon.png) | 默认 1024 px 启动图标 / iOS AppIcon |
| [assets/windbuddy-icon-frost.png](assets/windbuddy-icon-frost.png) | 浅色图标 |
| [assets/windbuddy-icon-ink.png](assets/windbuddy-icon-ink.png) | 深墨/演出图案 |
| [assets/windbuddy-mark.png](assets/windbuddy-mark.png) | 透明应用内标记 |
| [assets/windbuddy-plugin.png](assets/windbuddy-plugin.png) | 电脑端连接插件图标 |
| [assets/windbuddy-icon-night.png](assets/windbuddy-icon-night.png) | 深蓝备用图标 |
| `app/assets/pets/windbuddy/` | 花小呆像素宠物动画包（聊天页、Android 悬浮窗、iOS 画中画共用） |
| `app/assets/pets/windbuddy-detail/` | 伙伴小屋 28 组、224 帧 Utopai 生成像素动画包（iOS/Android 共用） |

移动端源文件位于 `app/assets/brand/`。栅格主稿由 MaaS 生图模型 `openai/gpt-image-2` 依据项目方提供的花小呆与华策印章参考图生成，保存在 `app/assets/brand/source/`；`app/tool/make_windbuddy_brand.py` 只做裁切、留白、插件徽章和平台尺寸派生，不调用网络。

```bash
python3 app/tool/make_windbuddy_brand.py
```

生图请求、API Key 来源、参数和失败排查记录在 [image-generation.md](image-generation.md)。脚本只负责确定性裁切与尺寸派生，不替代正式品牌审批。

## 7. 后续替换原则

伙伴小屋动画由有风 Buddy 的「生成」页调用内置 **Utopai Pai Image**（`pai-image`）制作：以原始像素花小呆单帧为参考，每个动作生成一张 4×2 八帧图集，再去除模型附带的英文说明并统一脚底线、留白和透明背景。原始输出保存在 `app/tool/pet_src/windbuddy-utopai/raw/`，最终 28 组动作写入 `app/assets/pets/windbuddy-detail/`。重新构建：

```bash
cd app
/Users/oyjie/ComfyUI/.venv/bin/python tool/build_windbuddy_utopai_pack.py \
  --source-dir tool/pet_src/windbuddy-utopai/raw \
  --out assets/pets/windbuddy-detail
```

对应的内置角色封面与四张 CHARX 卡仍由 `python3 tool/make_windbuddy_companion_art.py` 生成；该脚本不再负责伙伴小屋运行时形象。

聊天输入框上方默认显示的花小呆宠物包由 `app/tool/make_windbuddy_pet.py` 从 `windbuddy-mark.png` 确定性生成，包含 idle、思考、输入、完成、提醒、睡眠、拖拽、挥手、转圈、跳舞、伸懒腰、打哈欠、害羞、探头、欢呼、坐下和打喷嚏等 29 组高密度像素动画。重新生成：

```bash
cd app
uv run --with pillow python tool/make_windbuddy_pet.py
```

移动端里仍可能存在上游遗留的鲸鱼尾活动指示器、伙伴小屋角色或示例动画。它们不代表新的移动端品牌，后续按以下顺序替换：

1. 启动动画、启动图标、侧栏 Lockup、关于页、分享卡、二维码中心。
2. 聊天等待/输入/完成的活动指示器，使用花小呆花瓣脉冲；输入框上方的互动宠物已替换为花小呆像素动画。
3. 伙伴/陪伴角色，改为花小呆官方立绘或其授权变体。
4. 示例内容里的鲸鱼文案和素材，统一改为“花小呆”。

在取得官方角色素材前，不在公开商店物料中声称当前图形是最终官方花小呆形象；本仓库先使用其提炼版品牌标记完成产品化验证。
