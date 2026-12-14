# 兼容性 · dsh-go 适配层

> 原则：**只承诺测过的组合；没测过的组合 fail-closed，不猜。**

---

## 1. 矩阵

| 适配层 | dsh-Go | DSH | Node | 结果 |
|---|---|---|---|---|
| 0.2.0 | **1.9.0** | **0.3.0-rc.1** | **24.22.3** | ✅ 2026-12-13 真机（status / ask / stop / busy / expired / too_large / bad_arg / unknown_cmd / 重连） |
| 0.3.0 | **1.9.0** | **0.3.0-rc.1** | **24.22.3** | ✅ **2026-12-14 真机 + 真 Pi 8883**（mTLS + 用户名/口令：retained status、`status`、`ask` 3.18 s；经入网包安装） |
| 0.1.0 | 1.9.0 | 0.3.0-rc.1 | 24.22.3 | ⚠️ 仅 status 通过（历史记录） |
| 0.2.0 / 0.3.0 | 其它 | 其它 | — | ❌ 未验证 |

复跑记录见 [SPIKE.md](./SPIKE.md)。

---

## 2. 版本范围

- 插件清单：`engines.dsh` = `>=0.2.1-rc.2 <0.4.0-0`（实测 0.3.0-rc.1 在范围内；
  最初写 `<0.3.0-0` 会被 DSH 安装器拒绝）。
- `dshGo` 清单：`v: 1`；状态条与面板已在 dsh-Go 1.9.0 上实测显示。
- **DSH 核心 API**（`agents.create` / `agent.followup` / `agent.whenIdle` /
  `agent.cancel` / `session.snapshotEvents`）**不在** `dshGo` v1 的稳定性承诺里 ——
  它们跟 DSH 版本走，每次升级 dsh-Go 都要重跑矩阵。
- 会话读取在 0.3.x 是 `session.snapshotEvents()`，0.2.x 是 `session.events`；
  适配层做了兼容分支。

---

## 3. 失败策略

| 情况 | 行为 |
|---|---|
| 版本不匹配 | DSH 安装器直接拒绝安装（`--allow-version` 可强制，未采用） |
| 插件没装 / 没启用 | `status.engine = no_plugin`；AO 侧显示“未接入” |
| broker 连不上 | LWT / `online:false`；AO 侧按离线处理；adapter 每 5 s 重连 |
| 证书缺失 / 不受信 | TLS 握手失败，broker 记 `TLS-REJECT`；**MQTT 层根本没连上**，所以连 LWT 都不会触发，AO 侧看到的是「一直是离线」 |
| 内核服务缺失 | `error:"dsh_unavailable"`，**不执行** |
| DSH 报错 | `error:"dsh_error"` + `msg`，不包装成成功 |
| 手机上弹了审批 / 交接卡 | **协议层看不出来**：卡片没有 MQTT 通道，AO 不能代答；无人应答约 20 s 自动撤回，人按「继续」或「停止任务」之后 ask 都一样回 `done ok:true`，差别只在 `result.text` |

---

## 4. 已知限制（0.2.0 / 0.3.0）

- 手机是**间歇节点**：App 没开 / 被 OEM 冻结 / 断网时不可达。
- 后台 + 锁屏 **12 h 已实测**（360/360 probe、0 失败、5–161 ms、同一进程未重启）；
  条件是**插着电、未进入 Doze**，明细见 [`SPIKE.md`](./SPIKE.md)。
- **不插电 / 进入 Doze / OEM 冻结属于平台侧，不在本适配层承诺内** —— 它取决于 dsh-Go 引擎
  生命周期与 ROM 省电策略，换机即变；本次也未改任何 OEM 设置。平台侧观察见 [`SPIKE.md`](./SPIKE.md)。
- 单并发：一个 ask 未结束时新 ask 回 `busy`；`stop` 会打断当前任务。
- **`max_runtime_ms` 到点会取消任务**并回 `failed` + `error:"timeout"`；实测用 20 s 替身验证过
  （20.28 s 触发、手机侧任务停住、下一条 ask 2.06 s 正常）。默认 `300000` 本身**没有**被一条
  真跑满 5 分钟的任务验证过，明细见 [`SPIKE.md`](./SPIKE.md)。
- `ask` 走默认模型与默认审批策略；**只读手机 MCP 工具已跑通**（`diagnostics`，3.3 s）。
- **审批 / 交接卡已在真机摸清**：策略配在 dsh-Go 里（`应用名单`：支付/银行/券商 29 个「不碰」，
  微信「每一步都确认」，其余照常但敏感操作仍问）。卡片「DSH Go · 请你操作」带
  `继续` / `停止任务` 与 600 s 预算，实测**无人应答约 20 s 自动撤回**，ask 照常 `done ok:true`。
  ⇒ **AO 侧既不能代答、也不能从 ack 上区分「做成了 / 没做成 / 被人停掉」**，
  需要结构化结果的调用方只能读 `result.text`。要真代答得等 dsh-Go 暴露通道。
- 手机自动化（`tap` / `tap_xy` / `type`）另需手机侧**无障碍服务**；关着时工具直接回
  「无障碍没开」。适配层本身不依赖它。
- 结果只取最后一条非空 `assistant/message` 文本，超过 `max_result_bytes` 截断并置 `truncated:true`。
- 证书放 `/root/.dsh/agent-ops/`；引擎重置 / 升级后可能丢失，需重装。
- ✅ **真实 Edge-Hub broker（Pi 8883）已连上（2026-12-14）**：Pi 的 8883 是
  `allow_anonymous false` + `password_file` + `require_certificate true` +
  `use_identity_as_username false`（[config/mosquitto-pihub.conf](../../../config/mosquitto-pihub.conf)）。
  适配层 0.3.0 的 `broker.username` / `broker.password`（不填则行为与 0.2.0 逐字一致）
  + 每设备客户端证书走通：mosquitto 日志 `New client connected from <手机 IP> as ao-phone-01 (... u'phone-01')`；
  入网包落到 `/etc/mosquitto/aclfile` 的 `user phone-01` 三个主题生效；retained status
  `adapter:"0.3.0"`、`engine:"running"`；`status` → `done`；`ask` → `done` **3.18 s**（`result.text`=`真机在线`）。
  2026-12-14 15:58–16:01 的本地 aedes 镜像（`broker-tls-auth.mjs`，8884）只作为前置验证，
  口径：① 单元测试 8/8；② 适配层本体 + `status`；③ 去掉口令被拒的反面对照。
  ACL 语义（`SUBACK` 仍 granted、被拒时投递静默丢弃）仍以 mosquitto 行为为准。
- **mTLS 已真机验证**：自签 CA + 每设备客户端证书，broker 侧 `requestCert` + `rejectUnauthorized`，
  `AUTH ... CN=phone-01` 取自证书本身；不带证书则握手即失败。证书轮换 / 吊销未做。

---

## 5. 每次升级 dsh-Go 后怎么验

1. 看 App 版本、DSH 版本，更新矩阵；
2. 重装 / 重启引擎，确认状态条是「AO: 在线」；
3. 发 `status`，确认 3 秒内回 ack；
4. `ask` 跑一句无工具的提示，确认 `done` + `text`；
5. 跑一次 `stop-probe`（打断 + busy）与 `edge-probe`（过期 / 超大 / 空参数）；
6. 把结果追加到本表。
