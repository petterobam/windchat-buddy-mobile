# 伙伴小屋内置花小呆

## 根因

伙伴小屋的 Live2D 舞台会检查 `app/assets/companion/whale-girl.zip`，但仓库没有随包携带该 zip。结果是：

- 舞台代码存在。
- 首次进入没有可用的默认角色素材。
- 用户会被带到导入 Live2D 包或创意工坊。

工作区已有两套花小呆素材：

- `app/assets/pets/windbuddy/`
- 约 344 KB，29 组动画，继续服务聊天页桌宠、Android 悬浮窗和 iOS 画中画。
- `app/assets/pets/windbuddy-detail/`
- 约 5.1 MB，28 组动画、224 帧，作为伙伴小屋的全屏默认形象。
- `idle`、聆听、思考、说话、输入、开心、欢呼、挥手、跳舞、转圈、伸懒腰、打哈欠、害羞、探头、惊讶、难过、睡觉、起床、坐下、零食、玩球、提醒、错误、搬运、拖拽、拥抱和漫游跳跃均有独立连续动作。

## 方案

新增 `CompanionSpriteStage`，直接复用现有 `PetSprite` 和 `windbuddy-detail` 包作为伙伴小屋默认形象。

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


## 2026-12-08 Utopai 生成动画包

上一版伙伴小屋用 Flutter 实时绘制表情和位移，虽然清晰，但动作连续性和角色细节不足；测试生成的 3D 毛绒版本又与原始像素身份不一致。因此伙伴小屋改用有风 Buddy 内置的 **Utopai Pai Image** 生成动画：

- 在对话的「生成」页选择 `pai-image`，以原始像素花小呆的单帧为参考，逐动作生成 4×2 八帧 sprite sheet。
- 生成后去除纯绿背景和模型附带的英文阶段说明，并按统一 344×384 单元格、脚底线和留白重建图集。
- `app/tool/pet_src/windbuddy-utopai/raw/` 保存 28 张 Utopai 原始输出，`app/tool/build_windbuddy_utopai_pack.py` 负责确定性后处理。
- 最终包是 `pixelArt: true`，保留原始像素块、花瓣配色、红身体和深色描边；不再使用 Flutter 手绘脸、Emoji 或弹簧位移。
- 图集随 App 打包，iOS 与 Android 共用同一套 `PetSprite`；离线、无首启下载，也不依赖 Utopai 网络。

重新构建：

```bash
cd app
/Users/oyjie/ComfyUI/.venv/bin/python tool/build_windbuddy_utopai_pack.py \
  --source-dir tool/pet_src/windbuddy-utopai/raw \
  --out assets/pets/windbuddy-detail
```
