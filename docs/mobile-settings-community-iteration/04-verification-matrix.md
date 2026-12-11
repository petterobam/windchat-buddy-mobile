# 验证矩阵

| 范围 | 验证项 | 命令/证据 | 状态 |
| --- | --- | --- | --- |
| Docs | 文档结构与交叉引用 | 本目录文件齐全 | 通过 |
| Chat 后端 | 模型元数据与代理契约 | `backend/.venv/bin/python -m pytest -q backend/tests/test_buddy_usage.py` | 通过，9 项 |
| Chat 后端 | MaaS media queue 代理 | 生产空提交命中 `/queue/utopai/pai-image`，返回 prompt required 而非 404 | 通过 |
| Chat 后端 | 产品点赞幂等 | `test_community.py` | 通过 |
| Chat 后端 | 反馈提交/列表/权限 | `test_community.py` | 通过 |
| Chat 前端 | 社区三 Tab 静态契约 | `node --test frontend/tests/community.test.ts` | 通过，5 项 |
| Chat 前端 | TypeScript | `frontend/node_modules/.bin/tsc --noEmit -p frontend/tsconfig.json` | 通过 |
| Chat 前端 | 前端回归 | `node --test frontend/tests/*.test.ts` | 通过，200 项 |
| Chat 前端 | Vite 产物 | `nexa-node frontend/node_modules/vite/bin/vite.js build` | 通过 |
| Chat 前端 | 本地 `/community` 预览 | In-app browser 127.0.0.1:4173 | 通过三 Tab 视觉检查 |
| Chat 前端 | 本地 `/product` 点赞 UI | In-app browser 127.0.0.1:4173/product | 通过视觉检查 |
| Mobile runtime | MaaS 搜索 provider | `node --test runtime/tests/maas-web-search.test.mjs runtime/tests/bridge-package.test.mjs` | 通过，5 项 |
| Mobile runtime | runtime overlay 配置 | `maas-web-search.test.mjs` | 通过 |
| Mobile runtime | arm64 runtime 构建 | `runtime/build-runtime.sh arm64-v8a` | 构建通过；已有环境升级兼容检查拒绝，未发布 |
| Mobile runtime | snapshot 内容 | 检查 rootfs 内 provider 与 overlay | 通过 |
| Mobile runtime | 内置图像/视频 bundle | `node --test runtime/tests/builtin-generation-package.test.mjs` | 通过，5 项 |
| iOS runtime | 内置图像/视频进入 composed runtime | `prepare-engine.sh` 产出 `ios-2d319c3019d939d27378e944`；Simulator/TestFlight payload 均通过 | 通过，16 个文件 |
| iOS runtime | 缺 bundle 或 DSH dependency 时拒绝归档 | `python3 -B tooling/ios/test-engine-payload.py -v` | 通过，5 项 |
| iOS TestFlight | 0.1.11 上传与测试组 | build `2030496621` 已加入 `Wind Buddy Internal`，状态 `VALID` | 通过 |
| iOS 本机启动 | 正常 Simulator Debug app | `app-check.mjs --mode launch`：30 秒后存活、startup trace 完成 | 通过 |
| iOS 本机 UI | Simulator integration runner | `ios_local_ui_check.dart` 当前调试连接不稳定 | 未完成，不作为通过证据 |
| Mobile | 自动配置状态与模型元数据 | `flutter test test/windchat/mobile_product_state_test.dart` | 通过，13 项 |
| Mobile | Access token 到期刷新与 refresh token 失效分类 | `flutter test test/windchat/windchat_auth_test.dart` | 通过，9 项 |
| Mobile | 有风账号失效卡与快速登录入口 | `flutter test test/windchat/windchat_account_card_test.dart` | 通过，1 项 |
| Mobile | 托管模型 AUTH 提示与恢复入口 | `flutter test test/chat/notice_action_test.dart` | 通过 |
| Mobile | 内置媒体 bundle 自动启用 | 同上，bundle enabled/installed 分支 | 通过 |
| Mobile | 插件名称与 Chat 目录 | `flutter test test/state/chat_plugin_catalog_test.dart` | 通过，2 项 |
| Mobile | 帮助/关于入口 | `flutter test test/common/ask_ai_test.dart test/settings/index/index_sync_test.dart` | 通过 |
| Mobile | 本次改动定向回归 | settings/plugins/media/search/model/workspace 定向测试 | 通过，149 项 |
| Mobile | 插件/市场回归 | 插件定向测试 | 通过 |
| Mobile | 媒体设置回归 | 媒体定向测试，含账号能力卡、内置工具 namespace、开关和默认模型选择 | 通过，50 项 |
| Mobile | WebView 入口 query | `workspace_identity_test.dart` | 通过，2 项 |
| Mobile | 静态检查 | `flutter analyze --no-fatal-infos` | 通过，无问题 |
| Mobile | 全量测试 | `flutter test` | 未完成：无关 bots golden 在当前字体环境下有既有像素差异；已中止 |
| Security | 设备 PIN 不落盘 | 搜索仓库无明文解锁 PIN | 通过 |
| Android | arm64 debug 构建 | `flutter build apk --debug --flavor arm64` | 通过 |
| Android | 安装与启动 | ADB OnePlus 7 Pro | 通过 |
| Android | 设置帮助分组/关于页 | ADB 截图 | 通过 |
| Android | 内置图像/视频设置可写开关 | `0.1.7+2030493514` ADB 页面截图、启停与默认模型重启持久化 | 通过 |
| Android | pai-image 真机生成 | 图片 1024×1024、76,282 字节，history success，上游 COMPLETED | 通过 |
| Android | 登录失效后的模型恢复 | ADB 点击“重新登录”后自动同步并重试保存轮次 | 通过 |
| Android | 保存图片到 Download | `/sdcard/Download/有风 Buddy/cat-pai-image.jpg`，`ls -l` 为 76,282 字节 | 通过 |
| Android | 插件名称和 Chat 官方目录 | ADB 截图 | 通过 |
| Android | 生产社区页最终跳转 | 待本次 Chat 前端部署 | 阻塞 |
| Android | 生产点赞 | 待 Chat 前端/后端部署 | 阻塞 |
| 仓库 | 空白/格式 | `git diff --check` | 待最终检查 |
