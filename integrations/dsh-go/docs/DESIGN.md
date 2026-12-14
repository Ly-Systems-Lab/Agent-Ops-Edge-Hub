# DSH Go × AO 适配层契约（v0.1 草案）

> 记录：**2026-12-12**｜定位：**设计稿**；公开前需过隐私闸与 `integrations/README.md` 的准入规则
> 一句话：把手机上的 DSH 当成 AO 的**远端 Agent 端点**，用**一条 MQTT 主题 + 一份清单**接入；不改 dsh-Go 源码。
>
> 同目录产物：手机侧插件在 [`../adapter/`](../adapter/)，清单示例在 [`../manifest/`](../manifest/)，总线侧契约在 [`../bus/`](../bus/)。

---

## 0. 结论与边界

### 0.1 选型

| 项 | 决定 |
|---|---|
| 通道 | **通道 1**：手机侧装一个**我们写的 DSH 插件**（跑在 dsh-Go 引擎里），主动出站连 AO broker |
| 适配层归属 | **我们的仓**（Apache-2.0）；dsh-Go 零合并、零代码、零 review |
| AO 侧 | `devices/mobile/`：主题、指令表、回执渲染、ACL 片段、清单 |
| 上游 PR | **不提代码**；spike 通过后开 **Issue**（dsh-Go 明确不收外部 PR） |
| 不做 | 手机操控（tap/read_screen）、原生 UI 全家桶、后台常驻优化、跨设备派活、替代 DSHR |

### 0.2 硬判据

> **dsh-Go 明天消失，AO 仍然照常工作** —— 只是少了一个移动端适配层。
>
> 做不到这一点，说明 AO 的核心偷偷依赖了 dsh-Go，那就不是“接入”，是“寄生”。

这条写进适配层 README，也写进 AO 的 `devices/mobile/README.md`。

### 0.3 为什么不是 Runner

Nexus 现在的 OpenCode / Claude Code 是 **Runner**：`exe` / `cwd` / `--model`，进程由 Nexus 拉起、由 Nexus 杀。
手机的 DSH **不能被 Nexus 拉起**，它自己活着，AO 只能“远程跟它说话”。

所以清单里写的是 `transport` / `presence` / `ack`，不是 `exe` / `cwd`。
**这是一类新的接入形态：远端 Agent 端点（Remote Agent Endpoint）。**

---

## 1. 最小闭环：五条验收

| # | 判据 | 怎么验 |
|---|---|---|
| 1 | **一条往返** | AO 发 `{id, task}` → 手机 DSH 执行 → 回 `{id, ok, stage, text}`；`id` 对得上，有 `duration_ms` |
| 2 | **三条失败路径都有明确回执** | App 没开 / 断网 / DSH 报错 —— 分别得到 `offline` / 超时 / `dsh_error`，**不出现“看起来成功”** |
| 3 | **清单能被 AO 读到** | `agent-manifest.json` 通过 schema 校验；AO 能展示 `runtime/platform/version/capabilities` |
| 4 | **同一任务跑两遍** | 手机 DSH 与 Pi OpenCode 各一次，结果结构一致（都是“一段最终文本 + 状态 + 耗时”） |
| 5 | **证据留痕** | 日志 / 录屏 / 抓包能回到原始产物；失败路径也有 |

**明确不做**：手机操控、原生 UI 面板、后台常驻优化、跨设备派活。第一阶段的结论不能被它们污染。

---

## 2. 主题与报文

### 2.1 主题

沿用 AO 现有形态，只换设备名：

| 方向 | 主题 | QoS | retain |
|---|---|---|---|
| AO → 手机 | `hub/command/phone-<id>` | 1 | 否 |
| 手机 → AO | `hub/command/phone-<id>/ack` | 1 | 否 |
| 手机 → AO | `hub/device/phone-<id>/status` | 1 | **是** |
| （可选，二期） | `hub/agent/phone-<id>/event` | 1 | 否 |

`<id>` 建议用 `phone-01` 这种可读名，不用 MAC / 手机号。**一台手机一个 ACL 角色。**

### 2.2 命令

统一信封，和 P4 的 `{v,id,cmd,arg?}` 保持一致；新增两个可选字段：`ts`（发送时刻，ms）与 `ttl_ms`（过期时长）。

```json
{"v":1,"id":"a-0001","cmd":"ask","arg":"用一句话总结今天要做什么","ts":1765500000000,"ttl_ms":60000}
{"v":1,"id":"a-0002","cmd":"status"}
{"v":1,"id":"a-0003","cmd":"stop","arg":"a-0001"}
```

| `cmd` | `arg` | 语义 | 默认超时 |
|---|---|---|---|
| `ask` | 文本（UTF-8，≤ 16 KB） | 新建/复用 DSH 会话，跑一轮；回最终文本 | 300 s |
| `status` | 无 | 立即回当前状态 | 10 s |
| `stop` | 目标 `id`，或 `"all"` | 中断正在跑的 `ask` | 10 s |

- `ask` 的 `conv` 可选：带了就复用会话，不带就新建。v1 默认**不复用**（避免上下文串味）。
- 同一台手机**同时只跑一个 `ask`**；第二个进来回 `busy`（和 P4 的队列语义一致）。`stop` 不排队，直接打断。
- `status` 不排队，任何时刻可回。

### 2.3 回执

```json
{"v":1,"id":"a-0001","cmd":"ask","ok":true,"stage":"accepted","ts":1765500000100}
{"v":1,"id":"a-0001","cmd":"ask","ok":true,"stage":"done","text":"……","duration_ms":8421,"ts":1765500008521}
{"v":1,"id":"a-0001","cmd":"ask","ok":false,"stage":"failed","error":"dsh_error","msg":"模型返回 401","ts":1765500008521}
{"v":1,"id":"a-0001","cmd":"ask","ok":false,"stage":"needs_user","request_id":"ap-01","msg":"请在手机上确认工具权限","ts":1765500002000}
```

- `stage`：`accepted` / `done` / `failed` / `needs_user`；**终态是 `done` / `failed`**。
- `ok` 只在终态有意义；`accepted` 的 `ok:true` 只表示“收到了”。
- 老客户端不认识 `stage` 时，按“收到终态 `done/failed` 才结束”处理 —— 向后兼容。
- `text` 超过 32 KB 截断，带 `"truncated":true`。
- `needs_user` 在 v1 只做**通知**：确认仍在手机 UI 上完成；AO 侧渲染成“请在手机上确认”。二期再做“AO 里点允许”。
- ⚠️ **0.2.0 实现里没有 `needs_user`**（2026-12-14 真机实测）：手机弹审批 / 交接卡时，
  ask 一直停在 `accepted`，卡片约 20 s 自动撤回后照常回 `done ok:true`。
  dsh-Go 没把这张卡暴露到 MQTT 上；将来要发，得先在内核事件里认出 `handoff` 工具调用。

### 2.4 错误码

| `error` | 含义 |
|---|---|
| `unknown_cmd` | 不是 `ask` / `status` / `stop` |
| `bad_arg` | `arg` / `ttl_ms` / `ts` 不合法 |
| `too_large` | 文本超过 16 KB |
| `busy` | 已有 `ask` 在跑 |
| `expired` | `now - ts > ttl_ms`，丢弃不执行 |
| `dsh_error` | DSH 引擎报错（模型 / 工具 / 网络） |
| `timeout` | 超过 `max_runtime_ms`，已中断 |
| `interrupted` | 被 `stop` 中断 |
| `not_running` | 引擎没起来 / 插件没加载 |
| `not_implemented` | v0.1 骨架：`ask` / `stop` 还没接 DSH |
| `adapter_incompatible` | 适配层与 dsh-Go / DSH 版本不匹配；**拒绝执行** |

### 2.5 状态与 LWT

```json
{"v":1,"id":"phone-01","online":true,"ts":1765500000000,
 "app":"dsh-go","adapter":"0.1.0","dsh":"0.2.2-rc.1","engine":"running",
 "job":{"id":"a-0001","cmd":"ask","since":1765500000100},
 "battery":87,"screen":"on"}
```

- retained；新订阅者立刻拿到“最后已知”。
- **LWT**（遗嘱）：`{"v":1,"id":"phone-01","online":false,"ts":...,"reason":"lwt"}`，retained。
- 消费方必须看 `ts`：超过 `stale_after_ms`（建议 90 s）就当作“不知道”，不能当成在线。
- 正常退出时主动发 `online:false`；LWT 只兜底异常断线。

### 2.6 大小 / 超时 / 去重 / 过期

| 项 | 值 | 说明 |
|---|---|---|
| 最大 prompt | 16 KB | 超了回 `too_large`，不截断执行 |
| 最大结果 | 32 KB | 超了截断 + `truncated:true` |
| 最大单轮时长 | 300 s | 超了 `agent.interrupt()` 再回 `timeout` |
| 去重窗口 | 10 min | 同 `id` 重投：**重发上一条 ack，不重复执行** |
| 过期 | `ttl_ms`（默认 60 s） | `now - ts > ttl_ms` ⇒ `expired`，不执行 |
| 并发 | 1 个 `ask` | 第二个回 `busy` |

> ⚠️ 手机是**间歇节点**：离线期间 broker 会按 QoS 1 排队，重连后旧命令可能才到。
> **没有 `ttl_ms` 就会出现“两小时前的任务现在才跑”**。这是 AO 现有契约没有的，必须加。

---

## 3. 清单 schema（`ao.device/v1`）

适配层包里放一份 `agent-manifest.json`；AO 侧 `devices/mobile/` 只引用它。

```json
{
  "schema": "ao.device/v1",
  "id": "phone-01",
  "kind": "agent",
  "runtime": "dsh",
  "platform": "android",
  "transport": "mqtt",
  "topics": {
    "command": "hub/command/phone-01",
    "ack": "hub/command/phone-01/ack",
    "status": "hub/device/phone-01/status"
  },
  "commands": {
    "ask":    {"arg": "text", "timeout_ms": 300000, "max_bytes": 16384},
    "status": {"timeout_ms": 10000},
    "stop":   {"timeout_ms": 10000}
  },
  "ack": {
    "stages": ["accepted", "done", "failed", "needs_user"],
    "terminal": ["done", "failed"]
  },
  "presence": {
    "retained": true,
    "lwt": true,
    "stale_after_ms": 90000
  },
  "limits": {
    "max_prompt_bytes": 16384,
    "max_result_bytes": 32768,
    "max_runtime_ms": 300000,
    "concurrency": 1
  },
  "versions": {
    "adapter": "0.3.0",
    "dsh_go": ">=1.9.0 <2.0.0-0",
    "dsh": ">=0.2.1-rc.2 <0.4.0-0"
  },
  "capabilities": ["ask", "status", "stop"],
  "install": "dsh plugin --profile web add <适配层目录>",
  "support": "适配层问题 → AO 仓；dsh-Go 本体问题 → 上游"
}
```

> `dsh_go` 的版本范围在 spike 时按真机安装版本填；`minApp` 以插件清单为准。
> `stages` 里的 `needs_user` **是规划项**：0.2.0 / 0.3.0 实际只发 `accepted` / `done` / `failed`
> （真机实测见 SPIKE「审批 / 交接卡明细」）。
> `adapter` 这一栏填**这台端点实际装的版本**；仓里 HEAD 是 0.3.0，手机自 2026-12-14 20:25
> 起（经入网包）也是 0.3.0（此前为 0.2.0）。

**清单的作用**：
1. AO 能“收录”一台新端点，而不是靠人记；
2. 兼容矩阵有地方落；
3. 支持边界写死在数据里，不靠口头约定。

---

## 4. 安全

| 项 | 做法 |
|---|---|
| 传输 | mTLS（TLS 1.2+，双向证书），手机主动出站；不开入站端口 |
| 身份 | 一台手机一套账号 + 一套证书；ACL 角色 `phone-<id>` |
| 授权 | 只读写自己的 `hub/command/phone-<id>`、`.../ack`、`hub/device/phone-<id>/status`；**不给 `#`** |
| 证书存放 | `/root/.dsh/agent-ops/`（600）；不放包内、不进 git |
| 日志 | prompt / 结果只记 `id`、长度、sha256；**不记正文** |
| 权限 | v1 的 `ask` 只跑**只读/无工具**任务；要动文件/命令的，走手机自带审批，不由 AO 代答 |
| 失败 | 证书错 / ACL 错 / 版本不匹配 ⇒ **明确拒绝并报错**，不降级成明文 |

> 手机在公网漫游时，broker 必须开在 8883（mTLS）；没有条件就用 VPN/Tailscale，**不要开明文 1883**。

---

## 5. 兼容性与失败模式

### 5.1 兼容矩阵（spike 时填第一行）

| 适配层 | dsh-Go | DSH | 结果 |
|---|---|---|---|
| 0.1.0 | `<真机版本>` | `<引擎版本>` | ⏳ 待测 |
| 0.1.0 | 其它 | 其它 | ❌ 未验证 |

### 5.2 失败要响

- 版本不匹配：状态里 `adapter_incompatible`，命令回 `adapter_incompatible`，**不执行**。
- 插件没装 / 没启用：`status` 的 `engine` 字段报 `no_plugin`；AO 侧显示“手机未接入”。
- broker 连不上：LWT 触发 `online:false`；AO 侧按离线处理，不重试堆积。
- DSH 报错：原样带 `error` + `msg`，不包装成成功。

### 5.3 已知限制（写进 README）

- 手机是**间歇节点**：App 没开 / 被系统冻结 / 断网时不可达。
- Android OEM 省电策略可能杀后台；**不承诺“永远在线”**。
- 插件 API 与 DSH 版本耦合；升级 dsh-Go 后要先跑兼容矩阵。
- v1 不做手机操控；`ask` 只跑只读/无工具任务。

---

## 6. Spike 计划（3 天）

> **实测进展（2026-12-13/14，dsh-Go 1.9.0 / DSH 0.3.0-rc.1）**：Day 1 + Day 2 全过；
> Day 3 的失败路径全过，**后台 + 锁屏 12 h 已跑**（插电、未进 Doze），
> **真机 mTLS 已通过**。明细见 [`SPIKE.md`](./SPIKE.md)。

### Day 1：骨架 + 连通

- 建插件包（`package.json` + `dshGo` 清单 + `cordis.patch.yml` + `lib/index.js`）。
- `dsh plugin --profile web add <目录>` 装进手机引擎；确认 App 能拉到清单。
- 插件连 broker，发布 retained status，订阅 `hub/command/phone-01`。
- **通过判据**：能看到 status；一条 `status` 能收到 ack。→ ✅ 已通过。

### Day 2：`ask` 往返

- 用 `agents.create()` + `agent.followup()` + `agent.whenIdle()` 跑一轮；回 `done` + `text`。
- `stop` 调 `agent.cancel({kind:'user'})`；进行中的 ask 回 `interrupted`。
- **通过判据**：`id` 对得上；`stop` 能在 5 s 内打断。→ ✅ 已通过（`stop` 110 ms 内两条 ack 都到）。
- 实现与草案的差异：0.3.0 的接口是 `followup()` / `cancel()`，不是 `send()` / `interrupt()`；
  结果读取用 `session.snapshotEvents()`。

### Day 3：失败路径 + 后台

- App 杀掉 / 断网 / 重复 `id` / 过期 `ttl_ms` / 超长 prompt。→ ✅ 除“后台存活”外全过；
  引擎停止时的 LWT、broker 重启后的重连也已验证。
- 屏幕熄灭 30 min；有条件再跑 8 h，记录 socket 是否还在。→ ✅ 实际跑到 **12 h**（360/360；
  插电、Doze 未进入）。不插电 / Doze 属平台侧，不列入本适配层验收。

### 交付物

1. 适配层分支（最小可运行）；→ ✅ `adapter/` 0.2.0
2. `SPIKE.md`：一张“通过/失败”表 + 原始日志/录屏；→ ✅ [`SPIKE.md`](./SPIKE.md)
3. 一页安装/卸载说明；→ ✅ [`INSTALL.md`](./INSTALL.md)
4. 如果通过：再写 Issue 草稿（附录 A）。→ ⏳ 存活已测完，草稿可以写（尚未提交）

### 止损

- Day 2 跑不通 `create/send` ⇒ **停**，回到“只做 status/通知”的方案重新评估。
- Day 3 后台不可达 ⇒ 不放弃，但把节点定义为**机会型**（App 打开才收活），并在清单里写死 `presence.mode: "opportunistic"`。
- 证书/安装无法在真机落地 ⇒ 停，先解决分发，不进入功能开发。

---

## 7. 需要 AO 跟着改的五处

这五处不是“为手机特设”，是接任何**远端 Agent 端点**都会遇到的：

| # | 改动 | 为什么 |
|---|---|---|
| 1 | 命令里加 `src`（发送方标识） | 多 Agent 上线后，“谁发的”必须可归责；`win-agent` 已经指出这个缺口 |
| 2 | 命令里加 `ts` + `ttl_ms` | 手机离线数小时后，旧命令不能执行 |
| 3 | 承认 **self-speaking device** | 设备自己订 broker，不需要 Pi 侧 systemd 适配器；`devices/mobile/` 只提供主题/指令表/ACL/文档 |
| 4 | `needs_user` 回执阶段 | 手机的确认请求 → AO 审批卡（二期）。**前提没成立**：2026-12-14 实测，卡片期间 ask 一直是 `accepted`，dsh-Go 没把它暴露到 MQTT；要先能认出 `handoff` 工具调用才谈得上发这个 stage |
| 5 | （可选）`hub/agent/<id>/event` | Agent 主动上报，不是设备告警；AO 现在只有 alert 和 chat |

> 顺序：**先改契约，再改代码**。否则就是“坏基线上调试”。

---

## 8. 未知与风险

| 风险 | 杀伤力 | 处置 |
|---|---|---|
| Android 后台 / Doze 杀 socket | 高 | Day 3 实测；不行就做机会型节点 |
| `AgentRegistry.create/send` 在 dsh-Go 的 DSH 版本不可用 | 高 | Day 2 实测；不行就停 |
| 插件 API 与 DSH 版本耦合 | 中 | `engines.dsh` + 兼容矩阵 + fail-closed |
| 证书安装 / 引擎重置后丢失 | 中 | 文档化重装步骤；必要时做一次性配对码 |
| 上游自己做（phone-bridge / remote-bridge） | 中 | 我们只做“总线适配”，不和它们抢“手机互联” |
| AGPL | 低（当前用法） | 不 fork、不打包 APK、不碰品牌；只用插件扩展点 |
| 支持负担 | 中 | 支持边界写进清单；适配层问题找我们 |

---

## 附录 A：上游 Issue 草稿（spike 通过后再发）

> **标题**：外部 MQTT 总线适配层（第三方，不改 dsh-Go 源码）
>
> 我们做了一个跑在 dsh-Go 插件扩展点上的适配层，让手机上的 DSH 可以作为外部 Agent 总线的一个端点（`ask` / `status` / `stop`，带回执和离线状态）。
>
> - 不改 dsh-Go 源码，不打包 APK，不碰品牌素材；
> - 适配层在我们自己的仓，Apache-2.0，兼容矩阵和已知限制都写在 README；
> - 如果你们觉得对社区有用，是否愿意在「友情链接」或插件文档里加一条？不愿意也完全理解，我们只在自己的文档里挂。
>
> 附：仓库链接 + 一段实测记录（任务往返 / 断网 / App 未开三条路径）。

**只问“愿不愿意挂一条链接”，不问“要不要合并”。**

---

## 附录 B：参考

- 上游仓：[ccch1mneyyy/dsh-go](https://github.com/ccch1mneyyy/dsh-go)
  · 插件开发 `docs/plugins/README.md` · 能力边界 `docs/plugins/capabilities.md`
  · 主机覆盖 `docs/plugins/hosts.md` · 原生插件协议 `docs/design/native-plugins-protocol.md`
  · 贡献规则 `CONTRIBUTING.md`（**不收外部 PR**）
- AO 设备插件契约：[DEVICE-PLUGIN.md](../../../docs/DEVICE-PLUGIN.md)
- AO 数据面规约：[DATA-PLANE-CHARTER.md](../../../docs/DATA-PLANE-CHARTER.md)
- AO 指令源样本：[win-agent/README.md](../../../win-agent/README.md)
