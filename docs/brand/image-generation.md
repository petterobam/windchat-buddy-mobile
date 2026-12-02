# 品牌素材生图记录

> 日期：2026-12-02  
> 模型：`openai/gpt-image-2`  
> 服务：华策 MaaS `https://aigc-models.huacemedia.com/v1`

## 1. API Key 取的是什么

这里使用的不是 `OPENAI_API_KEY`，而是本机 Codex 当前模型提供方的 MaaS 令牌：

```toml
[model_providers.custom]
base_url = "https://aigc-models.huacemedia.com/v1"
experimental_bearer_token = "<不在仓库、日志或文档中保存>"
```

脚本从 `~/.codex/config.toml` 读取 `experimental_bearer_token`，只在本次 HTTP 请求的 `Authorization: Bearer ...` 头里使用。不要把令牌写入仓库、截图、Issue、日志或提交信息。

## 2. 是否失效

没有失效。验证结果：

- `GET /v1/models` 返回 10 个模型，其中包含 `openai/gpt-image-2`；
- 使用同一令牌调用 `POST /v1/images/edits` 成功返回高分辨率 PNG；
- 同一会话里出现的 400/502 分别是模型参数或上游临时错误，不是 Key 失效。

本机访问该内网服务时证书链包含自签名证书，测试脚本使用 `ssl._create_unverified_context()` 完成了本地调用。生产脚本应把公司根证书加入信任链，不应长期关闭证书校验。

## 3. 实际调用方式

### 3.1 读取配置

```python
import os, tomli
cfg = tomli.load(open(os.path.expanduser("~/.codex/config.toml"), "rb"))
provider = cfg["model_providers"]["custom"]
base = provider["base_url"].rstrip("/")
token = provider["experimental_bearer_token"]
```

### 3.2 图片编辑请求

```text
POST /v1/images/edits
Authorization: Bearer <MaaS token>
Content-Type: multipart/form-data

model=openai/gpt-image-2
prompt=<品牌生成提示词>
image=<参考图 PNG>
size=1024x1024
quality=high
background=opaque | transparent
output_format=png
n=1
```

注意：

- `gpt-image-2` 不支持 `input_fidelity` 参数；传入会报 `invalid_input_fidelity_model`。
- `/images/edits` 使用 `n=1` 最稳定；`n=2` 在当前网关上曾返回 `invalid_multipart_form_data`。
- 透明背景使用 `background=transparent`，输出必须为 PNG/WebP。
- 响应中的 `data[0].b64_json` 解码后就是 PNG；不要把完整 base64 写进日志。

## 4. 参考图与提示词原则

参考图使用一张并排参考板：

- 左侧：花小呆毛绒正面图；
- 右侧：华策红色印章。

提示词明确要求：

1. 保留花小呆的毛绒质感和正面识别特征；
2. 去掉大爱心、捧心双手、周围小爱心和所有手持物；
3. 华策印章只作为虚化背景，保持可识别但不抢主体；
4. 深夜蓝绿影视工作室背景、青金风带和克制的胶片齿孔；
5. 不出现任何文字、`DSH`、`DSH Go`、`dsh-go`、水印或额外 Logo；
6. 主体居中、留足安全区、48px 仍可辨识。

## 5. 生成结果

生成母版位于：

- `app/assets/brand/source/windbuddy-icon-master.png`
- `app/assets/brand/source/windbuddy-icon-night-master.png`
- `app/assets/brand/source/windbuddy-icon-frost-master.png`
- `app/assets/brand/source/windbuddy-mascot-master.png`

平台图标和透明应用内标记由 `app/tool/make_windbuddy_brand.py` 派生。生成母版只保存在仓库源目录，不进入 APK 的 Flutter asset bundle。
