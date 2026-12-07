# 伙伴小屋内置花小呆

## 根因

伙伴小屋的 Live2D 舞台会检查 `app/assets/companion/whale-girl.zip`，但仓库没有随包携带该 zip。结果是：

- 舞台代码存在。
- 首次进入没有可用的默认角色素材。
- 用户会被带到导入 Live2D 包或创意工坊。

工作区已经生成花小呆像素宠物包：

- `app/assets/pets/windbuddy/`
- 约 344 KB
- 29 组高密度动画
- 包含 `idle`、`thinking`、`typing`、`sleeping`、`happy`、拖拽和点击反应等

## 方案

新增 `CompanionSpriteStage`，直接复用现有 `PetSprite` 和 `windbuddy` 包作为伙伴小屋默认形象。

关键边界：

- 不把 PNG 序列帧伪装成 Live2D `.moc3`。
- 不引入新的专有运行库。
- 不需要网络、创意工坊或首次下载。
- Live2D 素材仍保留在现有的导入/工坊路径中，作为可选高级形象。
- 内置 sprite 使用独立 source key：`builtin:sprite/windbuddy`，避免和旧的 `builtin:companion/whale-girl` 记忆混淆。

## 舞台命令适配

`CompanionStageController` 增加 live command listener，使 sprite 舞台和 Live2D 舞台共享同一套页面命令：

- `mood`：idle / listening / thinking / speaking
- `emotion`：happy / shy / worried / calm
- `action`：hop / wave / nod / tilt / shake
- `activity`：snack / play / rest
- `vitals`：低能量进入 sleeping
- `pause` / `resume`
- `wake`

sprite 舞台同时提供三个可点击小道具：零食、泡泡球、休息。点击会调用 `onObject` 与 `onActivity`，复用现有伙伴记忆和活动状态。

## 生命周期

- 首次进入且没有已安装 Live2D 包：直接进入 sprite 花小呆，不显示导入向导。
- 用户主动移除内置形象：写入 `_packRemovedKey`，显示首次设置页。
- 再次点“接她回家”：清除移除标记并回到 sprite。
- 用户安装/切换到 Live2D 包：`_spriteActive=false`，继续使用 Live2D 舞台。
- 从创意工坊卸载最后一个 Live2D 包：回落到内置 sprite，而不是空白页。

## 验证

- 新装、清数据、无网络首开进入花小呆。
- 酒馆、伙伴、宠物三处默认素材不互相复制。
- 触摸、双击、长按、道具和语音通话不崩溃。
- Android 悬浮窗与 iOS 画中画继续使用同一像素包。


## 2026-12-07 清晰化与动态表情

像素包继续服务于聊天页桌宠、Android 悬浮窗和 iOS 画中画；伙伴小屋改用独立的清晰舞台：

- 使用 `assets/brand/source/windbuddy-mascot-master.png` 派生的透明毛绒身体，不再把低分辨率像素帧放大到整屏。
- 面部由 Flutter 实时绘制：眼睛、眉毛、嘴型、腮红和高光都按矢量坐标绘制，支持眨眼、说话口型和多种情绪。
- 表情图标使用系统 Emoji 作为清晰的语义提示；动作由连续弹簧式位移、旋转、挤压和漂浮粒子完成，包括挥手、跳舞、转圈、欢呼、害羞、探头、打哈欠和睡觉。
- 高分辨率身体图由 `app/tool/make_windbuddy_companion_art.py` 确定性生成，平台不需要网络或额外下载。
