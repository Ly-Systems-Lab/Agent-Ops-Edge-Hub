# Day 1–3 Spike 实测记录（dsh-Go 适配层）

> 目的：证明「手机作为 AO 远端 Agent 端点」这条最小闭环成立，且失败路径可预期。
> 只在 **一台真机 + 本地 broker** 上验证，不代表量产稳定性。

## 环境（实测时）

| 项 | 值 |
|---|---|
| 手机 | 华为/荣耀 JKM-AL00a（Honor 8X），HarmonyOS 2.0.0.263 |
| Android | 9 / SDK 28，Kirin 710F，4 GB RAM |
| dsh-Go | **1.9.0**（`io.github.ccch1mneyyy.dsh_app`，user build，不可 `run-as`） |
| DSH 内核 | **0.3.0-rc.1** |
| Node | **24.22.3**（PRoot 内） |
| 适配层 | `@agent-ops/dsh-go-adapter` **0.3.0**（手机，2026-12-14 20:25 起；此前为 0.2.0） |
| 传输 | `adb reverse tcp:1883 tcp:1883` → Windows 本机 aedes broker（明文，仅本次验收；mTLS 未启） |
| 设备 ID | `phone-01` |

## 安装路径（PRoot 内）

```
/root/.dsh/plugins/ao-dsh-go-adapter     # 源码
/root/.dsh/profiles/web                  # dsh plugin add 写入的 profile
dsh plugin --profile web add /root/.dsh/plugins/ao-dsh-go-adapter
```

注意：`plugins/` 目录初始化时并不存在，需要先 `mkdir -p`。

## 结论表

| # | 场景 | 预期 | 实测 | 结果 |
|---|---|---|---|---|
| 1 | 引擎启动 | 适配层主动连 broker，订阅命令主题 | `CONNECT ao-phone-01` + `SUB hub/command/phone-01` | ✅ |
| 2 | 在线状态 | retained `hub/device/phone-01/status` | `{"online":true,"adapter":"0.2.0","engine":"running"}` | ✅ |
| 3 | 引擎停止 | LWT 把 retained 改成 offline | `{"online":false,"reason":"lwt"}` | ✅ |
| 4 | `status` | 回 `done` + status 快照 | `stage:"done"`，含 status 对象 | ✅ |
| 5 | `ask`（普通问题） | `accepted` → `done` + 最终文本 | 6.5 s 内 `done`，文本正确 | ✅ |
| 6 | `ask` 并发 | 第二个回 `busy` | `error:"busy"` | ✅ |
| 7 | `stop` | `stopped:true`，进行中的 ask 变 `interrupted` | 110 ms 内两条 ack 都到 | ✅ |
| 8 | 重复 id | 重发上一条 ack，不重复执行 | ack ts 为旧值（重放） | ✅ |
| 9 | `expired` | `ts` 过旧 + `ttl_ms` 超时 → 不执行 | `error:"expired"` | ✅ |
| 10 | `too_large` | 20 KB 提示 → 拒绝 | `error:"too_large"` | ✅ |
| 11 | `bad_arg` | 空白提示 → 拒绝 | `error:"bad_arg"` | ✅ |
| 12 | `unknown_cmd` | 未知命令 → 拒绝 | `error:"unknown_cmd"` | ✅ |
| 13 | broker 重启 | 适配层 5 s 重连并重发 retained 状态 | broker 恢复后 <1 s 重连 | ✅ |
| 14 | **退后台 + 锁屏 30 min** | 每 2 min 一条 `status` 全部可达 | **15/15 ok，0 fail，延迟 8–43 ms** | ✅ |
| 15 | **退后台 + 锁屏 12 h** | 每 2 min 一条 `status` 全部可达，进程不重启 | **360/360 ok，0 fail，0 timeout，延迟 5–161 ms（均值 33）**；同一进程 ETIME 14 h08m（覆盖全程） | ✅ |
| 16 | **真机 mTLS** | 客户端证书被校验、CN 与设备一致；无证书拒连 | `AUTH ao-phone-01 CN=phone-01`；`status` 40 ms、`ask` 4.4 s 全通；无证书 `certificate required` + `TLS-REJECT` | ✅ |
| 17 | **`ask` 带工具调用（只读 MCP）** | 工具结果进入最终回答 | 调 `mcp__phone__diagnostics` → `done` 3.3 s，答出 `Android 9 / SDK 28 · HUAWEI JKM-AL00a`（与 `adb` 侧一致） | ✅ |
| 18 | **审批 / 交接卡（微信）** | 卡片弹在手机上时，AO 侧能不能收场 | 卡片「DSH Go · 请你操作」带 600 s 预算与 `继续` / `停止任务`；无人应答约 **20 s** 自动撤回，ask 在 41 s 仍回 `done ok:true`；人在手机上按「停止任务」也是 `done ok:true` | ✅ 行为已测清（**AO 无法代答**，见下） |
| 19 | **`max_runtime_ms` 超时** | 到点回 `failed/timeout`、手机侧任务被取消、节点可复用 | 上限临时改成 **20000**（替身值，不是默认 300000）：`accepted` 07:42:43.428 → `failed` **07:43:03.710**（**20.28 s**，`error:"timeout"`）；手机停在第 4 个 App 后不再动；下一条 `ask` **2.06 s** `done` | ✅ 链路通过（默认 300 s 未跑真长任务，见下） |
| 20 | **上限还原** | 改回 300000 后同一条多步任务不再超时 | 同一份 15 个 `open` 的清单：`accepted` 07:54:45.931 → `done` **07:55:18.946**（**33.02 s**），回完整清单，无 `timeout` | ✅ 还原生效 |
| 21 | **broker 用户名/口令（0.3.0）** | 要求「证书 + 口令」的 broker 能连上；只送证书会被拒 | 本地 broker 镜像 Pi 的认证要求：只带证书 → `REJECT(no username)`；口令错 → `REJECT(bad password)`；两者都对 → `OK` 且身份取 **username**；**适配层本体**连上后 `status` → `done`（`adapter:"0.3.0"`、状态条 `AO: 在线`）；去掉口令 ⇒ `Not authorized`、状态条 `AO: 离线` | ✅ 本地通过（**真 Pi 验证见行 23**） |
| 22 | **手机侧 DSH 有没有 shell / 文件工具** | 「让 DSH 自己装插件」这条路成不成 | **App 聊天窗口**的会话：有 bash + write/edit/apply_patch（`pwd`=`/root/workspace`、`uname`=`Linux 4.9.148`）；**适配层建的会话**：只有手机 MCP 那一组，**开了「完全权限」也没有**；`android_shell` 回 `disabled`，且它是 Android `sh`、看不见 `/root` | ✅ 结论明确（**分两种会话**，见下） |
| 23 | **真 Pi 8883 + 入网包闭环（0.3.0）** | 真 mosquitto（证书 + 用户名/口令 + ACL）连得上；入网包一句「让 DSH 自己装」成立；`status`/`ask` 全通 | 手机 `install.sh` 自检 2 / 600 / 1；重启引擎后 mosquitto 日志 `as ao-phone-01 (... u'phone-01')`；retained `adapter:"0.3.0" engine:"running"`；`status` `done`；`ask`「请只回复四个字：真机在线」→ **3.18 s** `done`，`result.text`=`真机在线` | ✅ 2026-12-14 20:2x–20:37（真 Pi + 真机，见下） |

### 后台 30 min 明细（2026-12-13 16:19–16:49 UTC）

- 手机按 Home 退后台并锁屏，屏幕全程熄灭；USB 保持连接。
- 探针每 120 s 发一条 `status`，90 s 无 ack 记 MISSED。
- 结果：`probes=15 ok=15 fail=0`；延迟最小值 8 ms、最大值 43 ms（TLS 未启，仅 adb reverse）。
- 观察：retained status 的 `ts` 未变（适配层只在连接/状态变化时发布），但每次 ack 都是
  新生成的快照 —— 说明引擎和 socket 全程存活，不是缓存重放。

### 后台 12 h 明细（2026-12-13 17:03 → 12-14 05:03 UTC）

- 条件：手机按 Home 退后台并锁屏（结束时 `mWakefulness=Asleep`）；**USB 供电全程插着**；
  未改任何 OEM 省电设置。
- 探针每 120 s 发一条 `status`，90 s 无 ack 记 MISSED；日志落 `soak12h.log`（735 行，45,591 B）。
- 结果：`probes=360 ok=360 fail=0 timeouts=0`；延迟 min **5 ms** / avg **33 ms** / max **161 ms**。
  最慢一条（161 ms）出现在 20:21 UTC，其余全部 <100 ms；没有任何一小时出现异常聚集。
- broker 侧：全程只有 **2 次 CONNECT**（适配层、探针各一次），**零断连、零重连、零 error**；
  适配层没有再发布 retained status（`status` 消息只出现 1 条）⇒ 连接中途没断过。
- 手机侧：App 进程 `pid 27222`、`ETIME 14:07:53` ⇒ **进程在测试开始之前就起来，一直活到结束后**，
  中途没有重启；结束时电量 100%、温度 23.0 ℃、屏幕 Asleep。
- ⚠️ **必须一起读的前提**：手机全程在充电（`mCharging=true`），所以 **Doze 从未进入**
  （`dumpsys deviceidle` 的 `mState=ACTIVE`）；且这个 App 在 AOSP deviceidle 的 user 白名单里。
  ⇒ 本项证明的是「**退后台 + 锁屏 + 充电**时连续 12 h 不被冻结」，
  **不等于**「不插电、进入 Doze、被 OEM 省电策略管辖时也活」。

### 真机 mTLS 明细（2026-12-14 14:33 本地）

- 材料：自签 CA（`CN=AO-Spike-CA`）+ 服务器证书（SAN `IP:127.0.0.1`，EKU serverAuth）
  + 每设备客户端证书（`CN=phone-01`，EKU clientAuth）。**CA 私钥与服务器私钥只留在电脑**，
  手机只拿到 `ca.crt` / `phone-01.crt` / `phone-01.key`（`chmod 600`，放 `/root/.dsh/agent-ops/`）。
- broker：aedes 跑在 `tls.createServer({requestCert:true, rejectUnauthorized:true})` 上，
  `aedes.authenticate` 从握手里读 `getPeerCertificate().subject.CN` 并记日志。
- 正例（真机）：换配置重启引擎后 `AUTH ao-phone-01 CN=phone-01` → `SUB hub/command/phone-01`
  → retained `online:true`；`status` 往返 **40 ms**，`ask` accepted 56 ms、done **4.4 s**。
  时间线核对：06:32:49 明文 broker 收到 `DISCONNECT` + LWT → 06:33:07 TLS broker 上
  `AUTH ... CONNECT` —— 是真切过去了，不是两边同时连着。
- 反例：不带客户端证书连接 → 客户端 `tlsv13 alert certificate required`，
  broker 侧 `TLS-REJECT peer did not return a certificate`，连 MQTT 都没到。
- 未做：证书轮换 / 吊销 / 过期处理（自签、10 年有效期，够 spike 用）。

### 工具调用明细（2026-12-14 14:41 本地）

- 这个 profile 里**没有文件 / shell 工具**，可用工具共 20 个，全是 dsh-Go 注入的手机 MCP：
  `mcp__phone__{android_shell, apps, open, intent, screen, tap, tap_xy, key, type,
  scroll, collect, run, clipboard, calendar_list, diagnostics, notify, handoff}`
  + 3 个 `*_mcp_resource*`。想让它读文件得另配工具，不是缺配置。
- 只读工具 `mcp__phone__diagnostics` 跑通：`accepted` → **3.3 s** → `done`，
  答出 `Android 9 / SDK 28 · HUAWEI JKM-AL00a`，与 `adb shell getprop` 一致
  ⇒ 工具调用不破坏「取最后一条 assistant 文本」这条抽取逻辑。
- 会触发审批的工具（写、点击、打开 App）当时未测；2026-12-14 15:04 补测，见下一节。

### 审批 / 交接卡明细（2026-12-14 15:04–15:09 本地）

**前置：无障碍服务原本是关的。** `accessibility_enabled=0`、
`enabled_accessibility_services=[]` ⇒ `tap` / `tap_xy` / `type` 全部不可用
（工具直接回「无障碍没开，暂时看不了屏幕」）。用 `adb` 打开
`io.github.ccch1mneyyy.dsh_app/.phone.a11y.PhoneA11yService` 之后，
`dumpsys accessibility` 里出现 `Service[label=DSH 手机操控 ...]`，这些工具才生效。
⇒ 适配层本身不依赖它；**要跑手机自动化才需要**，且是**手机侧权限**，与本适配层无关。

**策略在 App 里配，不在 AO 里配**（设置 → 权限 → 手机 →「手机操控确认」）：

- `应用名单` 分两档：**不碰 29 个**（支付宝 / 云闪付 / 各银行 / 券商等）、
  **每一步都确认 1 个（微信）**；页面原话「没列出的 App 照常处理，敏感操作仍先问你」。
- `确认方式：每次都询问`；`解除限制` / `始终允许` 均未开启。
- 页脚：「密码、验证码、付款和系统设置都由你来」。

**实测行为：**

- `open 微信` → 成功，**不弹卡**（6.2 s）。
- `tap` 在微信 → 读屏返回 **0 项**（微信屏蔽无障碍），且本机 Android 9
  不支持无障碍截图 ⇒ 既定位不到元素、也拿不到坐标依据。模型于是转 **`handoff`**，卡片弹出。
- 卡片内容（裁图 `shot-approval-card.png`，只截卡片区域，原图含个人账号信息不保留）：
  标题「DSH Go · 请你操作」、正文带 `session-<id>`、
  倒计时「**剩余 594 秒 · 未回应不会授权**」、按钮 `继续` / `停止任务`；
  屏幕顶部另有一条横幅「等你在下方确认」/「DSH 正在看屏幕」+ App 名 + 计时。
- 卡片在发出的 **13–16 s** 出现；**无人应答时约 20 s 自行消失**（`shot-wx2-6.png`；
  原图是整屏、含个人账号信息，**只在本地，不进任何仓**），
  那条 ask 在 **41 s**（07:07:13.6 → 07:07:54.7）回 `done ok:true`，正文如实写「没做成」。
- 有人在手机上按「继续」⇒ 模型继续同一轮（本轮由用户手动点了微信「我」标签后，任务继续）。
- 有人在手机上按「停止任务」（本轮用 `adb shell input tap` 代按，等价于人手按）⇒
  那条 ask 在 **21 s** 回 `done ok:true`，正文写「你停止了本轮手机操作」。
- **AO 侧的 `stop` 帮不上忙**：卡片没有 MQTT 通道；这一轮 `stop` 到的时候 ask 已结束，
  回 `stopped:false / 当前没有任务`。

**结论（这条要记住）：审批 / 交接这一层不出现在协议里。** 三种结局 ——
无人应答、人按「继续」、人按「停止任务」—— 在 ack 上都可能是 `done ok:true`，
差别只在 `result.text`。AO 侧目前**既不能代答、也不能可靠区分**这三种结局。

**顺带的两个边界：**

- 非受限 App 的普通点击**不弹卡**：计算器上点数字「1」直接生效（13 s / 3 步 / `done`）。
- 「设置」这类系统页面被 App 级限制：工具回「「设置」限制此操作 …… 需点击或输入时用 handoff」。


### 长任务与超时边界明细（2026-12-14 15:20 / 15:42 本地）

**多步长任务本身并不慢。** 15 个 `mcp__phone__open` 连作：07:20:34.6 → 07:21:06.4，**31.8 s**
就 `done`（≈ **2.1 s/步**，含模型轮次）。想靠堆步数撞到默认的 300 s 上限要 ~140 步，不现实 ——
所以超时分支只能用**替身值**测。

**替身测试：`max_runtime_ms` 300000 → 20000**（改 `config.json` + 重启引擎；
这个值在 `start()` 时读一次，不重启不生效）。

| 观测 | 结果 |
|---|---|
| 触发用时 | `accepted` 07:42:43.428 → `failed` **07:43:03.710** = **20.28 s** |
| ack 形状 | `ok:false, stage:"failed", error:"timeout", msg:"timeout"`，`session_id` 与 accepted 一致 |
| 手机侧是否真停 | 超时发生在第 4 个 App（计算器）；+26 s、+60 s 两次拍屏**都停在计算器** ⇒ 任务没继续跑 |
| 节点是否可复用 | 紧接着一条 `ask`（"只回答两个字：收到"）→ `accepted` → **2.06 s** `done` ⇒ 运行位已释放，无残留 busy |

⚠️ **口径**：验证的是「到点 → `failed/timeout` → 取消手机侧任务 → 可复用」这条**链**；
默认 **300000** 那个数值**没有**被一条真跑满 5 分钟的任务验证过。两者共用同一段代码，
但对外不能写成「5 分钟长任务已验」。

未核对：这次被取消的会话，在 App 自己的会话页上显示成什么（没截）。

**还原验证（2026-12-14 07:54 本地）**：把 `max_runtime_ms` 改回 300000 并重启引擎后，重跑**同一份**
15 个 `open` 的清单：`accepted` 07:54:45.931 → `done` **07:55:18.946** = **33.02 s**，回完整清单、
无 `timeout`。与上面 31.8 s 的基线一致 ⇒ 上限确实不再是 20 s。
（`restore-test.log`）

### 认证路径：证书之外还要口令（2026-12-14 15:58–16:01 本地）

**背景**：Pi 的 8883 是 `allow_anonymous false` + `password_file` + `use_identity_as_username false`，
而 0.2.0 只送客户端证书 ⇒ 上真机会在 CONNACK 阶段被拒。0.3.0 加了可选
`broker.username` / `broker.password`（不填 = 0.2.0 逐字行为）。

broker 用 `broker-tls-auth.mjs`（127.0.0.1:8884）：mTLS + 必须给用户名口令，
**身份取 username 而不是证书 CN** —— 也就是把 Pi 那三条开关原样搬过来。

| 步 | 做法 | 结果 |
|---|---|---|
| ① 契约 | `tls-probe.mjs` 三种形态连 8884：只带证书 / 口令错 / 都对 | `REJECT(no username)` / `REJECT(bad password)` / `OK`（三行都在 `broker-auth.log`，07:58:59 / 07:59:07 / 07:59:16） |
| ② 适配层本体 | 按 DSH 的方式调 `apply(fakeCtx)`，临时 config 填用户名口令，连 8884 | 适配层日志「broker 认证：客户端证书 + 用户名 phone-01 + 口令」→ retained status `online:true, adapter:"0.3.0"` → 发 `status` 回 `done` → 状态条 `AO: 在线`（`adapter-auth-test.log`，退出码 **0**） |
| ③ 反面对照 | 同一个脚本去掉用户名口令（`NO_CRED=1`） | `mqtt error: Connection refused: Not authorized`；无 retained 在线状态、无 ack；状态条 `AO: 离线`（`adapter-auth-nocred.log`，退出码 **1**） |

`mqttAuth()` 的四条规约（都有单元测试）：不配 ⇒ 空；空串 ⇒ 视同没填；只配 username ⇒ 只送用户名；
**只配 password ⇒ 丢掉口令并告警**（MQTT 的「匿名 + 口令」在 `allow_anonymous false` 上必被拒，
静默带着只会让排障更难）。

⚠️ **口径**：
- ② 里**假的是内核**（`ctx.get()` 全返回 undefined），所以只测了 `status`（它不需要内核）；
  `ask` / `stop` 的内核路径在 0.2.0 真机上单独验过。
- 这是 **aedes 不是 mosquitto** ⇒ 证明的是「认证形状」，不是 mosquitto 的 ACL 语义
  （ACL 被拒时 mosquitto 仍回 SUBACK granted、只在投递时静默丢弃，这条 aedes 复现不了）。
- ~~没有连过真 Pi 8883，也没在手机上跑过 0.3.0~~ → **2026-12-14 20:2x 已补上真 Pi + 真机验证**，
  见下一节「真 Pi 8883 + 入网包闭环」。

### 手机侧 DSH 的工具面（2026-12-14 16:27–16:35 本地）

要回答的是「能不能让手机上的 DSH 自己装插件」。结论**取决于谁发起这条会话**：

| 会话来源 | 工具 | 证据 |
|---|---|---|
| **适配层建的**（AO 经 MQTT 发 `ask` → `agents.create`） | **没有** bash，也没有读写文件的工具；只有 `mcp__phone__*`（UI 自动化）+ 3 个 MCP 资源读取 | 三次提问（16:27 / 16:29 / 16:31），每次模型都明确说「没有」并拒绝编造输出；用户开「完全权限」后**再问一次（16:35）仍然没有** |
| **App 聊天窗口**（人直接跟 DSH 说） | **有** bash + write/edit/apply_patch | 16:34 用户手测：`pwd` → `/root/workspace`、`uname -sr` → `Linux 4.9.148`，退出码 0 |

顺带摸清的两件事：

- `run` 是 **UI 自动化执行器**（`steps` 里只有 `open/tap/type/scroll/key/wait/collect/read`），
  不是 shell —— 不能拿它当命令执行面。
- `android_shell` 是唯一的命令通道，但**是关的**（要 Shizuku / 自连 ADB），而且它是
  Android 的 `sh`、**看不见 PRoot 的 `/root`** ⇒ 就算打开也装不了插件。

⇒ 所以「让 DSH 自己装」只在**人跟 App 聊天窗口说话**时成立；AO 远程建的会话不行。
入网包（[`../enroll/`](../enroll/README.md)）就是按这个结论设计的：
人只负责传文件 + 说一句话，安装由 App 里的 DSH 执行，**重启引擎那一步仍留给人**。

### 真 Pi 8883 + 入网包闭环（2026-12-14 20:25–20:37，真 Pi + 真机）

这一节补上「认证路径」「手机侧工具面」两节都标着未做的两件事：**连真 Pi 8883** 与
**0.3.0 上真机**，并且是**经入网包（[`../enroll/`](../enroll/README.md)）装上的**。

- **手机侧**：用户把 Pi 打好的 `enroll-phone-01/` 手动拷到 `/sdcard/MQTT/enroll-phone-01`
  （目录自建，**不用 adb**；Pi 侧由 Pi 上的 Agent 建凭证并打包）。在 **App 聊天窗口**对 DSH 说
  一句「读 …/INSTALL.md，按它把 AO 入网包装上」→ DSH 装完并汇报：工具调用 15 次，
  自检原始输出 **`2 / 600 / 1`**（`mqttAuth=2`、私钥权限 `600`、`username=1`）；
  旧配置备份为 `config.json.bak-20261214-202458`；**没有打印私钥与口令**。
  最后人按提示重启引擎。
- **手机引擎日志**（用户截图）：`[ao-adapter] broker 认证：客户端证书 + 用户名 phone-01 + 口令`
  → `[ao-adapter] 已连 mqtts://<Pi>:8883，订阅 hub/command/phone-01`；聊天页状态条 `AO: 在线`。
- **Pi mosquitto 日志**：`1797251162: New client connected from <手机 LAN IP>:46722
  as ao-phone-01 (p2, c1, k60, u'phone-01')`（用户名/口令 + 客户端证书都过了）。
- **Pi ACL 已落盘**：`user phone-01` 三行（`read hub/command/phone-01`、
  `write hub/command/phone-01/ack`、`write hub/device/phone-01/status`）。
- **AO 侧验收**（在 Pi 上走本机 1883 明文 listener，同一 broker）：
  - retained `hub/device/phone-01/status`：
    `{"v":1,"id":"phone-01","online":true,"ts":1797251163139,"app":"dsh-go","adapter":"0.3.0","engine":"running","job":null}`
    （`ts` = **20:26:03**，与 mosquitto 日志的 CONNECT 20:26:02 对上）。
  - `status`（id `ao-verify-status-1`）：ack `done`，`ts` 20:36:15，带同一 status 对象
    （`adapter:"0.3.0"`、`engine:"running"`）。
  - `ask`（id `ao-verify-ask-1`，「请只回复四个字：真机在线」）：
    `accepted` 20:36:47.993 → `done` 20:36:51.177 = **3.18 s**，`result.text` = **`真机在线`**，
    `truncated:false`。
- **清理**：手机上的包目录已删（adb `ls` 报不存在）；Pi 侧 `enroll/pi/out/` 为空。

⚠️ **口径**：
- 真 Pi 上的 `ask` / `status` 各只跑了 **1 条**；失败路径（`busy` / `expired` / `too_large` /
  `timeout` / `stop`）的证据仍是 0.2.0 真机 + 本地 broker（见结论表 5–13、19–20），本次未重跑。
- 探针是从 Pi 本机 1883 匿名 listener 发的（与手机连的 8883 是同一个 mosquitto 实例），
  不是从 Windows 跨网连 8883。

### 平台侧观察：拔线后引擎卡死（2026-12-14，单次，未定位）

为试「不插电」先把 adb 切到无线（`adb tcpip 5555`），结果：

- 拔线后 `<手机 LAN IP>:5555` 被拒绝，但 `ping` 3/3 通 ⇒ WiFi 正常、**手机侧 adbd 已停**；
  这台是 Android 9（SDK 28），没有无线调试可用。
- 05:24:43 拔线：隧道消失，适配层按预期发 LWT `online:false`（这一条是**正确行为**）。
- 13 分钟后复查：引擎进程 `state=D`、20 s 内 CPU 零增长、`127.0.0.1:3080` 15 s 无响应，
  手机侧 1883 上没有任何连接尝试 ⇒ **是引擎卡死，不是适配层停止重连**。
- 恢复：`am force-stop` 后重新打开 App，再手动启动引擎（起来后 24 ms 内回 ack）。
  App 里有「随 App 启动引擎」的开关，**默认关闭**（不是 bug）—— 打开它才能免掉这一步。

结论：根因在 dsh-Go 引擎 + PRoot，不在适配层。部署时要按「机会型 / 需外部看护」对待，
`presence.mode` 先维持现状，等有第二种设备再定。

## 关键实现事实（0.3.0-rc.1）

- 插件里拿内核：`ctx.get('agents')` / `ctx.get('sessions')` / `ctx.get('agentDefaultModel')`。
- 建 Agent：`agents.create({ sessionId, meta:{cwd}, agentOptions:{provider,model} })` → `{ agent, dispose }`。
- 发提示：`agent.followup({ id, role:'user', content:[{type:'text',text}], source:{kind:'user'} })`。
- 等结束：`agent.whenIdle()`（`followup` 之后调用）。
- 取结果：`agent.session.snapshotEvents()`（**0.3.x**；0.2.x 是 `session.events` 数组），
  取 `type === 'assistant/message'` 的 `data.message.content` 文本块。
- 打断：`agent.cancel({ kind:'user' })`。
- 会话落盘：`sessions.flush(agent.session)`（失败只记日志，不影响 ack）。

## 尚未验证（Day 3 剩余）

- ~~后台存活 30 分钟~~ → ✅ 15/15 通过（见上）。
- ~~后台 8 小时~~ → ✅ 实际跑到 **12 h**（360/360；条件是**插电、未进 Doze**，见上）。
- **不插电 / 进入 Doze / OEM 冻结：判定为范围外（平台侧）。**
  它取决于 dsh-Go 引擎的生命周期与 ROM 的省电策略，不是本适配层的契约；换一台手机结论就会变，
  测出来的数字不可迁移。用户 2026-12-14 明确：30 min + 带电 12 h 已足以说明问题，
  不再为一条平台属性再烧 12 小时。常驻端点本来就是插电部署，带电才是真实工况。
- ~~真机 mTLS~~ → ✅ 已通过（见上）。仍未做：证书轮换 / 吊销 / 过期。
- ~~模型侧长任务 / `max_runtime_ms` 边界~~ → ✅ 链路已测（见「长任务与超时边界明细」），
  但用的是 **20 s 替身值**。仍未做：一条**真跑满默认 300 s** 的 ask（要 ~140 步工具调用才够长）；
  以及被取消会话在 App 会话页上的显示。
- ~~工具调用~~ → ✅ 只读 MCP 工具已跑通（见上）。
- ~~审批卡~~ → ✅ 机制已测清（见「审批 / 交接卡明细」）：卡片弹在手机屏上、
  约 20 s 自动撤回，**三种结局在 ack 上都是 `done ok:true`**。
  仍未做：**AO 侧代答通道**（dsh-Go 没有暴露，只能靠人站在手机前）；
  以及「非受限 App 的敏感按钮审批」（只测到微信这一档 + 计算器的普通点击）。
- OEM 省电策略：本次未改任何 OEM 设置；App 在 AOSP deviceidle 的 user 白名单里 ——
  这恰恰说明长时间测试还有一条更严的路没走（撤白名单 + 不插电）。
- ~~0.3.0 上真机 / 连真 Pi 8883~~ → ✅ **2026-12-14 20:2x 经入网包在真 Pi + 真机上通过**（见上节）。
  只剩：真 Pi 上未重跑失败路径 / `stop` / 超时边界（证据仍来自 0.2.0 真机 + 本地 broker）。

## 复跑方式

1. Windows：`node broker.mjs`（aedes，监听 127.0.0.1:1883）。
2. `adb reverse tcp:1883 tcp:1883`。
3. 手机：`dsh plugin --profile web add /root/.dsh/plugins/ao-dsh-go-adapter`，重启引擎。
4. 基线：`node probe.mjs status`；`node probe.mjs ask "你好"`。
5. 打断/并发：`node stop-probe.mjs`。
6. 失败路径：`node edge-probe.mjs`。
7. 长跑存活：`DURATION_MS=<毫秒> LOG_FILE=soak12h.log node soak.mjs`（默认 120 s 一条、90 s 超时，
   每小时打一行 `SUMMARY`，结束时打 `SOAK END`）。
   ⚠️ 长跑时 broker 与探针都要**用独立进程**启动（`Start-Process` / `nohup`），
   否则会话结束会把它们一起杀掉，测试中途蒸发。
8. mTLS：`bash gen-certs.sh`（生成 CA / 服务器 / `phone-01` 客户端证书）→ `node broker-tls.mjs`
   （127.0.0.1:8883，`requestCert` + `rejectUnauthorized`）→ `adb reverse tcp:8883 tcp:8883`
   → 手机装证书并改配置 → 重启引擎 → `node tls-probe.mjs status`。
   反例用 `NO_CERT=1 node tls-probe.mjs status`（应当握手失败）。
9. 手机侧「引擎随 App 启动」默认是**关**的，重启 App 后记得手动启动引擎（或打开该开关）。
10. 审批 / 交接卡：
    - 先开无障碍（只影响手机自动化，与适配层无关）：
      `adb shell settings put secure enabled_accessibility_services io.github.ccch1mneyyy.dsh_app/.phone.a11y.PhoneA11yService`
      + `adb shell settings put secure accessibility_enabled 1`；关回去把 `accessibility_enabled` 置 0。
    - 触发：`node tls-probe.mjs ask "请调用 mcp__phone__tap 点击微信底部标签「通讯录」……"`。
    - 观察：卡片在 **13–16 s** 出现、约 **20 s** 自动撤回；用
      `adb exec-out screencap -p > shot.png` 抓，或直接 `adb shell input tap <x> <y>` 代按。
    - 卡片坐标（1080×2340）：`继续` ≈ (539,1907)、`停止任务` ≈ (539,2025)。
11. 超时边界：把 `config.json` 的 `max_runtime_ms` 临时改小（如 20000）→ **重启引擎** →
    发一个已知更长的任务（15 个 `open` ≈ 32 s）→ 预期 `accepted` 之后到点回
    `failed / error:"timeout"` → 紧接着发一条短 `ask`，确认还能 `done`（运行位已释放）。
    测完把 `config.json` 还原并再重启引擎。
    ⚠️ `limits` 只在插件 `start()` 时读一次，不重启引擎改了也不生效。
    ✅ 还原也要验一次：重跑同一条任务，应当是 `done`（≈33 s）而不是 `timeout`。
12. broker 认证（0.3.0，不需要手机）：
    ```sh
    # 终端 A：镜像 Pi 认证要求的 broker
    AUTH_USER=phone-01 AUTH_PASS=test-pp node broker-tls-auth.mjs        # 8884
    # 契约三连（期望：Not authorized / Not authorized / tls connected）
    URL=mqtts://127.0.0.1:8884 node tls-probe.mjs status
    URL=mqtts://127.0.0.1:8884 MQTT_USER=phone-01 MQTT_PASS=wrong node tls-probe.mjs status
    URL=mqtts://127.0.0.1:8884 MQTT_USER=phone-01 MQTT_PASS=test-pp node tls-probe.mjs status
    # 适配层本体（退出码 0 = 通过；加 NO_CRED=1 应当是 1）
    node adapter-auth-test.mjs
    ```
    ⚠️ 前提：`adapter/` 里 `npm install` 过（`import('mqtt')` 从适配层目录解析，
    装在 spike 目录里不算数）。
13. 真 Pi 8883 + 入网包（在 Pi 上）：
    - 把 `integrations/dsh-go/{adapter,enroll}` 放到 Pi（仓内或独立目录均可；
      `2-make-bundle.sh` 靠相对路径 `../../adapter` 找源码）。
    - `sudo bash enroll/pi/1-make-certs.sh --dev phone-01 --host <Pi LAN IP>` →
      核对证书与 ACL → `sudo systemctl reload mosquitto`。
    - `sudo bash enroll/pi/2-make-bundle.sh --dev phone-01 --url mqtts://<Pi LAN IP>:8883`
      → 把 `out/enroll-phone-01/` 整目录用任意方式放到手机 → App 聊天窗口说
      「读 <路径>/INSTALL.md，按它把 AO 入网包装上」→ 人重启引擎。
    - 验收（Pi 本机 1883）：
      `mosquitto_sub -h 127.0.0.1 -p 1883 -t 'hub/device/phone-01/status' -C 1 -W 5 -v`；
      发 `status` / `ask` 同 §5 `bus/commands.md`（不经过 8883 的证书参数）。
