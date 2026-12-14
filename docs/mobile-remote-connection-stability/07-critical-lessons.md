# Buddy Remote 连接稳定性重要经验

> 状态：强制经验，后续涉及远程连接、Relay、传输升级、Host 插件或 TestFlight 的迭代必须遵守
>
> 首次沉淀：2026-12-14
>
> 关联组件：`windchat-buddy-mobile`、`buddy-remote`、`dsh-windchat-buddy-mobile` Host 插件

## 1. 这次事故的真实根因

跨 WiFi 时 WebRTC 直连失败，Relay 已经成为可用控制基线；但 Buddy Remote gateway 在 Relay frame 的 `counter` 出现回退时直接抛出 `INVALID_MESSAGE` 并关闭整条连接。

生产日志中的典型证据：

```text
host:   relayCounter=2,  relayLastCounter=3
client: relayCounter=6,  relayLastCounter=8
client: relayCounter=15, relayLastCounter=16
relayReason=counter-regressed
relayStage=ready
```

根因不是 WiFi、不是 TURN 服务宕机，也不是 Noise 握手失败。同一 Noise 流的部分 ciphertext 经 Control/Data 不同路径到达 gateway 时可能发生乱序；gateway 把“乱序”误判成“非法帧”，提前杀死了仍然可恢复的连接。

修复原则：gateway 对 Relay counter 使用有界乱序窗口，只转发 opaque ciphertext；真正的重复、同 counter 异密文、超窗口跳变仍 fail closed。端点自己的 Noise reorder buffer 负责最终解密顺序。

## 2. 不可回退的连接契约

后续任何迭代都不得破坏以下不变量：

1. **Relay 是控制基线。** 直连探测、WebRTC 协商、TURN 获取或 in-band upgrade 失败，都不能关闭已经可用的 Relay 链路。
2. **Gateway 不解释业务明文。** Relay 只转发 opaque ciphertext；禁止解密、解析 Prompt、文件、终端或会话内容，禁止记录 ciphertext。
3. **Gateway 必须容忍有界乱序。** `counter < highest` 不能单独作为断链条件；窗口内的迟到帧应继续转发，由端点 reorder buffer 重排。
4. **重复与伪造仍要 fail closed。** 完全相同的 counter + ciphertext 摘要可以忽略；同 counter 不同密文、超出有界窗口、错误 target/connection 必须拒绝。
5. **握手阶段允许早到 Relay 帧。** `accepted`/`handshake` 阶段的 Relay ciphertext 先有界排队，`secure.handshake step 2` 后再按序释放；不能因为早到帧直接断链。
6. **端点负责最终顺序。** Mobile、Host 插件都必须保留 Noise ciphertext reorder buffer、gap timeout、重复/乱序拒绝和 secure channel fail-closed 语义。
7. **升级不能换掉身份。** Relay-first 后的 LAN/P2P/TURN 升级必须复用同一 Noise session；切换期间旧 Relay 先 draining，不能重放 mutation 或重置业务 RPC。
8. **版本必须可观测。** TestFlight/release 构建必须注入 `DSH_APP_VERSION=$VERSION+$BUILD_NUMBER`；不能再用编译默认值冒充实际版本。
9. **诊断必须安全。** 只记录 `relayReason`、`relayCounter`、`relayLastCounter`、`relayStage`、`senderRole` 等有限字段；禁止 payload、message 原文、token、私钥、业务明文和 ciphertext。

## 3. 必须保留的回归矩阵

任何触及以下区域的改动都必须增加或运行对应测试：

| 场景 | 期望 |
| --- | --- |
| Host 在 `accepted` 阶段提前发 Relay ciphertext | 排队，step 2 后按序转发 |
| 同一 counter/ciphertext 重复到达 | 忽略重复，不关闭连接 |
| 同 counter 不同密文 | fail closed |
| 窗口内 late frame（如 3 后到 2） | gateway 转发，端点 reorder 后继续 |
| 超出乱序窗口的跳变 | fail closed |
| 同一 Noise session 的 Relay→WebRTC upgrade | 不重开业务 RPC，旧 leg draining，不丢帧 |
| 跨 WiFi、蜂窝、TURN 失败 | 快速回到 Relay，连接保持可用 |
| TestFlight 更新 | 服务端看到实际 `clientVersion`，诊断包 `app.version` 与 build 一致 |

## 4. 发布门禁

### Buddy Remote

```bash
pnpm --filter @buddy-remote/control check
pnpm --filter @buddy-remote/control test
```

至少覆盖：

- early Relay frame before handshake；
- exact duplicate ignored；
- late frame within reorder window forwarded；
- same-counter different-ciphertext rejected；
- out-of-window rejected；
- `ws_message_error` 保留安全的 `relayReason/relayCounter/relayLastCounter/relayStage/senderRole`。

### Mobile

至少执行：

```bash
python3 tooling/test_release_testflight.py
python3 tooling/test_build_number.py
bash -n tooling/release-testflight.sh
flutter analyze --no-fatal-infos
```

涉及 transport、重连、缓存或升级时，再运行对应 `dsh_remote` 与远端界面定向测试。

### Host 插件

至少执行插件仓库的：

```bash
pnpm -r check
pnpm -r test
node scripts/verify-dsh-plugin.mjs
node scripts/verify-packed-webrtc.mjs
```

### 真机验收

发布前必须至少覆盖：

1. 同一 WiFi；
2. 手机与电脑处于不同网络；
3. WebRTC/TURN 不可用、只能使用 Relay；
4. App 杀进程重开；
5. Host 短暂睡眠/恢复；
6. TestFlight 实际安装版本在服务端日志和诊断包中一致。

只通过单元测试、只验证 LAN、只验证 Relay 控制连接、或只看到“连接中”都不算完成。

## 5. 排查顺序

出现“连不上”时按以下顺序定位，禁止先猜 WiFi：

1. 服务端 `ws_hello_authenticated` 的 `clientVersion/capabilities`；
2. `ws_secure_handshake` 是否完成 step 1 → step 2 → ready；
3. `ws_message_error` 的 `frameType` 与 `relayReason`；
4. `relayCounter/relayLastCounter/relayStage/senderRole`；
5. Host 日志的 `authenticated peer channel ready`、`CONNECTION_REPLACED`、`Relay tunnel closed`；
6. Mobile 诊断包的 `connection.history` 与 `fallbackReason`；
7. 最后才检查 NAT、TURN、frpc、端口和 WiFi 隔离。

## 6. 事故记录

- 2026-12-14：跨 WiFi Relay 被 gateway 严格 counter 校验误断；Buddy Remote 提交 `ccd2b77` 改为 256 帧有界乱序窗口。
- Mobile 提交 `c810fd98f`：修复 TestFlight `DSH_APP_VERSION` 注入。
- TestFlight `0.1.12 (2030500418)` 真机跨 WiFi 验收通过。
