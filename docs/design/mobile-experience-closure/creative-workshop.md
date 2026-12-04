# Chat 创意工坊

## 现状与域名结论

移动端默认配置原为 `https://go.dshtui.com`。

检查结果：

- `dshtui.com` 仍注册，注册商为阿里云/万网，名称服务器为 Cloudflare。
- 注册局状态包含 `clientHold`，公共 DNS 无解析。
- `chat.huacemedia.com` 正常可达。
- Chat 已有插件目录、OSS 上传、作者投稿和管理员审核链路。

因此“创意工坊打不开”不是单一外网问题，而是移动端依赖的独立域名被注册局暂停解析。继续依赖该域名不适合作为移动产品主路径。

## 目标架构

```
Flutter Mobile
  ├─ GET  /market/workshop.json
  ├─ GET  /api/workshop/v1/capabilities
  ├─ POST /api/workshop/v1/submissions
  ├─ PUT  /api/workshop/v1/submissions/{id}/archive
  ├─ POST /api/workshop/v1/submissions/{id}/withdraw
  ├─ POST /api/workshop/v1/reports
  └─ GET  /market/workshop/...（302 → OSS 不可变对象）

有风 Chat Backend
  ├─ WindChat Bearer 身份
  ├─ creative_workshop_submissions
  ├─ creative_workshop_reports
  ├─ Qiniu OSS
  └─ 管理员审核 / 驳回 / 举报处理
```

## 为什么不做成桌面插件包

现有 Chat 插件包校验要求：

- 根目录 `package.json`
- DSH 插件声明 `dsh.wind`
- 桌面平台 `darwin/win32/linux`

这与移动端的 `pet`、`companion`、`theme` ZIP 格式不同。强塞进插件市场会让桌面插件目录和移动素材目录互相污染，也会让移动端承担不必要的 npm 包约束。

因此新增独立表、独立 API、独立 Web 页面，但复用：

- 有风 Chat 登录
- Qiniu OSS
- 管理员权限
- 审核/举报运营流程

## 素材包校验

- 最大上传：50 MiB
- 最大解压：256 MiB
- 最大文件数：4000
- 禁止符号链接和不安全路径
- pet：根目录 `pack.json`，`id` 与投稿一致，只允许 JSON/PNG
- theme：根目录 `theme.json`，`id` 与投稿一致
- companion：至少包含 `character/` 目录
- 预览：PNG，最大 512×512、2 MiB
- 下载以 SHA-256 内容寻址，不覆盖历史版本

## 状态机

- `draft`：已创建元数据，未上传归档
- `pending`：已上传，等待审核（当前首版校验通过自动发布；可按运营需要改为人工审核）
- `approved`：进入公开目录
- `rejected`：审核驳回，附原因
- `withdrawn`：作者撤回

## 移动端认证

默认 origin 改为 `https://chat.huacemedia.com`。

在该 origin 下：

- 不再启动 GitHub Device Flow。
- `WorkshopAccountController` 从 `windChatAuthProvider` 取得登录用户。
- 投稿前使用 `validAccessToken()` 获取最新短期 Bearer Token。
- 首次方可信，无需 GitHub 身份披露页。
- 旧 Worker/GitHub 路径保留在代码中，用于其他部署或历史兼容。

## Web 入口

新增 `/creative-workshop`：

- 浏览、筛选、搜索
- 显示素材预览、作者、许可证、大小和下载
- 展示素材包校验与撤回说明
- 后续可在同一页面加入管理员审核台和移动端投稿说明

## 发布顺序

1. 部署后端数据库表与 `/api/workshop/v1`、`/market/workshop.json`。
2. 部署 Chat 前端 `/creative-workshop`。
3. 发布移动端 `DSH_WORKSHOP_ORIGIN=https://chat.huacemedia.com`。
4. 真机验证：浏览、安装、卸载、投稿、撤回、举报。
5. 评估迁移 `go.dshtui.com` 历史条目；该域名只作为兼容入口。
