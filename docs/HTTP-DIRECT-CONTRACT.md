# 直连 HTTP 传输契约

> **一句话**：不经 broker 的点对点控制 —— 接入方直接对设备发 `POST /api/control`，
> 设备用它自己的命令表执行，回一份与 MQTT 同形的回执。
>
> 它是 MQTT 总线的**共存第二传输**，不是替代，也不是本仓的常驻服务：
> **本仓只定义契约**；参考实现在设备固件里（ESP32-P4，组件 `brookesia_http_control`）。
> 语言、进程守护、目录结构由你决定；本文定义的是**信封、端点、回执、安全与语义**。

---

## 0 · 定位与边界

| | MQTT 主线（总线） | 直连 HTTP（第二传输） |
|---|---|---|
| 路径 | 接入方 → broker → 设备 | 接入方 → 设备（点对点） |
| 依赖 | Pi / broker 在线 | **不依赖 broker / Pi** |
| 寻址 | 主题 `hub/command/<设备>` | `http://<device-ip>:<port>` |
| 安全 | TLS + 双向证书 + 账号 + 主题 ACL | 共享 token（Bearer）+ 仅受信局域网 + 可关闭 |
| 适用 | 多设备编排、告警上行、跨机接入、长期在线 | 无 Pi / Pi 关机 / 简单部署 / 手机→控制器→设备 / 调试 |
| 命令表 | 设备自己的 `_execute` | **同一张表**（同一个执行器、同一条队列） |
| 回执形状 | `{v,id,cmd,ok[,closed][,error]}` | **同一形状** |

**它不是什么**

- 不是「MQTT 预警 + HTTP 控制」的混合方案（那是另一个话题）。
- 不是本仓的一个服务 / 网关：**本仓不中转、不代理、不提供 HTTP 服务器**。
- 不改变「指令与契约归设备，不归核心」：核心不认识任何设备；HTTP 层只统一信封与语义。

**这份契约定下的六件事**

1. 与 MQTT **共存**：同一台设备的命令表、错误码、回执形状两边一致；两条路可同时开，也可只开一条。
2. 设备侧**开机常驻**一个轻量 HTTP 控制服务（不是只在某个 app 打开时才在）。
3. 安全 = **每设备一个 token** + **仅受信局域网**（明文 HTTP，不做 TLS）+ **可随时关闭**（清空 token）。
4. 寻址 = **手工配置 IP**；v1 不做 mDNS / 发现。
5. **短动作同步**（请求即等终态回执）；**长动作异步**（受理即回，客户端轮询终态）。
6. 数据面侧只产**契约 + 参考实现**，不绑定任何具体硬件；接入方（Agent / 控制器 / 比特）按契约适配。

---

## 1 · 链路

```mermaid
sequenceDiagram
    participant C as 接入方<br/>Agent / 控制器 / 脚本
    participant D as 设备 · HTTP 控制服务 :8080
    participant E as 设备 · 命令执行器<br/>（与 MQTT 共用）

    C->>D: POST /api/control  Authorization: Bearer <token><br/>{id, cmd, arg}
    D->>D: 鉴权 → 解析 → 幂等查找
    D->>E: 入队（与 MQTT 命令同一个队列）
    E-->>D: 终态回执 {v,id,cmd,ok[,closed][,error]}
    D-->>C: 200 + 同一份回执 JSON
```

一台设备一个端点：**地址本身就是目标**，请求里没有 `target` / `device` 字段。

---

## 2 · 端点

| 方法 | 路径 | 鉴权 | 作用 |
|---|---|---|---|
| `POST` | `/api/control` | ✅ Bearer | 下发一条命令；同步路径直接回终态回执 |
| `GET` | `/api/control/ping` | ❌ | 探活：服务是否活着 + 是否已配置 token |
| `GET` | `/api/control/result?id=<id>` | ✅ Bearer | 异步轮询：取一条已受理命令的终态（契约定义；参考实现暂未实装，见 §5.2） |

- 默认端口 **8080**（80 留给设备自己的 Web 控制台）；每台设备可自定端口，由接入方配置。
- 请求 / 响应体一律 `application/json; charset=utf-8`。
- 基址：`http://<device-ip>:8080`；`<device-ip>` 由**人工配置**（路由器 DHCP 固定分配或设备静态 IP）。
- 设备名（`p4` / `car`）只是人看的标签；HTTP 层不存在设备 ID 字段。

### ping

```http
GET /api/control/ping
```
```json
{"ok":true,"service":"p4-http-control","v":1,"configured":true}
```

- 不需要 token，不泄漏任何凭据；`configured` 只表示「是否已设置 token」
  （`false` ⇒ 控制关闭，所有命令一律 `503 not_configured`）。
- `service` 由设备自定（参考实现 = `p4-http-control`）；接入方**不要**靠它做分支。

---

## 3 · 请求信封

```http
POST /api/control HTTP/1.1
Authorization: Bearer <token>
Content-Type: application/json

{"id":"win-0001","cmd":"music","arg":"close"}
```

| 字段 | 类型 | 必填 | 上限（UTF-8 字节） | 说明 |
|---|---|---|---|---|
| `id` | string | 建议 | ≤ 39 | 客户端生成的不透明配对键；回执原样回传，**也是幂等去重的键**（§7）。**不要解析它**；建议带来源前缀（`win-` / `bit-` / `phone-`） |
| `cmd` | string | ✅ | ≤ 15 | 命令名，查设备自己的命令表 |
| `arg` | string | ❌ | ≤ 15 | 参数，语义由设备按命令定义 |
| `v` | number | ❌ | — | 可带；**当前实现忽略**（不校验、不拒绝），保留给后续版本 |

- 上限是**定长缓冲的宽度**：底层字段为 `id[40]` / `cmd[16]` / `arg[16]`（含结尾 `\0`）。
  超长直接 **400 `field_too_long`** —— **不静默截断**（截断 `id` 会让回执对不上）。
- 请求体硬上限 **511 字节**（缓冲 512 含结尾 `\0`）；超过 ⇒ **413 `body_too_large`**。
- 未知字段被忽略（向前兼容靠加字段）。
- `cmd` 为空 / 缺省 ⇒ **400 `missing_cmd`**；`id` / `arg` 缺省按空串。
  无 `id` 的命令**不做幂等**（重发就会重执行）。
- 非字符串类型的字段按缺省处理 —— 不要依赖这个，老老实实发字符串。

---

## 4 · 回执信封

### 4.1 终态回执（与 MQTT 的 ack 同一形状）

```json
{"v":1,"id":"win-0001","cmd":"music","ok":true}
{"v":1,"id":"win-0002","cmd":"aichat","ok":false,"error":"not_installed"}
{"v":1,"id":"win-0003","cmd":"close_all","ok":true,"closed":2}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `v` | number | 恒为 1 |
| `id` | string | 原样回传（无 `id` 时为空串） |
| `cmd` | string | 原样回传 |
| `ok` | bool | **`true` = 命令已执行到位**（app 已打开 / 已关掉 / 动作已受理），**不是**「正在出声 / 动作已跑完」 |
| `closed` | number | 仅 `close_all` 类命令带：这一下关了几个 |
| `error` | string | 仅失败时带（见 §4.3） |

- 命令名、参数、错误码都**归设备**；P4 的命令表见 P4 仓
  [`docs/mqtt-contract.md` §11](https://github.com/Ly-Systems-Lab/Agent-Ops-P4-Terminal/blob/main/docs/mqtt-contract.md#11-反控命令)。
- 接入方**同一套解析**就能解 MQTT 与 HTTP 的回执。

### 4.2 HTTP 状态码

**两类失败分开看：HTTP 层（请求没收下）用非 2xx；命令层（执行没成）用 200 + ack `ok:false`。**

| HTTP | body | 含义 | 客户端该做什么 |
|---|---|---|---|
| 200 | 终态回执 `ok:true` | 完成 | — |
| 200 | 终态回执 `ok:false` + 设备错误码（§4.3） | 命令被执行器拒绝 / 失败 | 看 `error`，别盲目重试 |
| 200 | 回执 `ok:false` + `busy` | 执行器队列满或未就绪 | 稍后重试（换新 `id`） |
| 202 | `{"v":1,"id","cmd","ok":true,"accepted":true}` | **异步已受理**（§5.2；契约定义） | 轮询 `GET /api/control/result?id=` |
| 400 | `empty_body` / `bad_json` / `missing_cmd` / `field_too_long` | 请求不合法 | 改请求；重发无意义 |
| 401 | `unauthorized` | 缺 `Authorization` 或 token 不对 | 查 token |
| 413 | `body_too_large` | 请求体 ≥ 512 字节 | 改请求 |
| 503 | `not_configured` | 设备没设 token（直连控制关闭） | 去设备上配置 token |
| 503 | `no_mem` | 设备侧临时分配失败 | 稍后重试 |
| 504 | `{"v":1,"id","cmd","ok":false,"error":"timeout"}` | 等执行器超过上限（参考实现 5 s） | **命令可能仍在执行**，见 §5.1 |

- HTTP 层错误的 body 只有 `{"ok":false,"error":"..."}`，**没有** `v` / `id` / `cmd`。
- **判「成没成」的判据是 `HTTP == 200 && body.ok == true`** —— 不是只看状态码。

### 4.3 错误码

设备层（HTTP 200 + 回执，与 MQTT 的 ack 错误码逐条一致；P4 的取值）：

| error | 含义 |
|---|---|
| `unknown_cmd` | 不在设备的命令表里（不做任何事） |
| `bad_arg` | `arg` 不认识 |
| `not_installed` | 找不到对应 app / 执行件 |
| `event_failed` | 给框架发事件失败 |
| `start_failed` | 事件发出去了但没起来 |
| `close_failed` | 事件发出去了但没关掉 |
| `no_track` | 设备侧资源缺失（P4：一首歌都没扫到） |
| `busy` | 队列满 / 执行器未就绪 |

HTTP 传输层（§4.2）：`not_configured` / `unauthorized` / `body_too_large` / `empty_body` /
`bad_json` / `missing_cmd` / `field_too_long` / `no_mem` / `timeout`（`accepted` 不是错误）。

- 设备可以有自己的错误码（命令表归设备）；接入方对**不认识**的 `error` 一律按「命令失败」原样上报，别猜。

---

## 5 · 同步与异步

短动作（查状态、开关 app、清理后台）**同步**；长动作（小车动作、数十秒以上的执行）**异步**。
**由设备按命令决定走哪条**，接入方看状态码区分。

### 5.1 同步（默认；P4 参考实现已实装 ✅）

- `POST /api/control` 一直等到执行器给出终态回执，或等满**设备上限**（参考实现 **5 s**）。
- 时限内完成 ⇒ `200` + 终态回执。
- 等满还没完 ⇒ `504` + `{"v":1,"id":"…","cmd":"…","ok":false,"error":"timeout"}`。
  - ⚠️ **`timeout` ≠ 「没执行」**：命令已经入队，执行器**仍可能接着把它做完**。
    客户端不得据此认定「未执行」，也不要换个新 `id` 重发。
  - 参考实现当前**没有**超时后的终态查询，且超时分支**不进幂等缓存** ⇒ 同 `id` 重发会再执行一次（§11）。
- 客户端**应当**给 HTTP 请求设超时 ≥ 设备上限 + 余量（建议 6~8 s）。

### 5.2 异步（长动作；契约 v1 定义，尚无参考实现 ⏳）

适合执行时间可能超过同步上限的命令：

1. **受理**：`POST /api/control` 立即返回 **202 Accepted**：

   ```json
   {"v":1,"id":"win-0007","cmd":"showoff","ok":true,"accepted":true}
   ```

   `accepted:true` = 已入队，**不是**已完成。

2. **轮询**：用同一 token 查 `GET /api/control/result?id=<id>`（建议 500 ms ~ 2 s 一次），
   直到拿到终态或客户端自己的总时限用完：

   | HTTP | body | 含义 |
   |---|---|---|
   | 200 | 终态回执（与 §4.1 同形） | 做完了（`ok` 真伪照常看） |
   | 202 | `{"v":1,"id":"…","cmd":"…","ok":true,"pending":true}` | 还在跑 |
   | 404 | `{"ok":false,"error":"unknown_id"}` | 从没受理过 / 已过期（设备只保留一段时间，**建议 ≥ 60 s**） |

3. **设备侧约定**
   - 终态落进与幂等缓存**同一个**按 `id` 索引的存储，保留 ≥ 60 s；期间再 `POST` 同 `id`
     直接回同一份终态（幂等，不重跑）。
   - 受理后立刻可查（在跑 ⇒ `pending`）；从没受理过 ⇒ `404 unknown_id`。
   - `GET /api/control/result` 要同样的 `Authorization: Bearer <token>`：
     未带 / 错 token ⇒ 401；未配置 token ⇒ 503。
4. **客户端侧约定**
   - 轮询要有自己的总时限与退避；超时如实报「未知 / 未完成」，**不许谎报成功**。
   - `202 accepted` 之后**不要**重发同一条命令（同 `id` 重发只是取缓存 / 查询）。

> ⏳ **状态**：202 / `result` 这半边**只有契约、没有参考实现** —— P4 固件当前只有 §5.1 同步路径
> （它的三条命令都是短动作）。等第一台长动作设备（小车）上直连 HTTP 时按本节实装、真机验收；
> 在那之前，接入方遇到长动作**不要**假定 202 会到来。

---

## 6 · 鉴权与安全

- 请求头：`Authorization: Bearer <token>`（scheme 大小写不敏感；参考实现 header 上限 128 字节）。
- token 是**每台设备一个的共享密钥**：
  - 在设备上配置（P4：Hub 设置 → `HTTP Token`，存 NVS `httpctl/token`；**不进仓、不进日志**）。
  - 字符集：可见 ASCII（0x21~0x7E，不许空格 / 控制符 / 非 ASCII），长度 **1~63**。
  - **留空 = 关闭**：token 为空时所有命令请求一律 `503 not_configured`（ping 仍回 `configured:false`）。
  - 改 token 立即生效（参考实现热加载，**不用重启**）。
  - 生成建议：≥ 16 字符随机串，**每台设备不同**；泄露时先改设备、再改接入方配置。
- 比较：常数时间比较（参考实现）；失败日志只说「鉴权失败」，**绝不打印 token 值**。
- **只在受信任局域网使用**（明文 HTTP、无 TLS）：
  - token 明文过网，同网段抓包可见；无防重放（除 §7 的 60 s 幂等外）；
  - **绝不做端口转发 / 公网暴露**；跨网请走 VPN，或回到 MQTT 主线（TLS + 双向证书）；
  - 一个 token = 整张命令表（**没有**按客户端 / 按命令分级的 ACL）；要分级就上 MQTT。
- ping 不需要 token，只回 `configured` 布尔值，不泄漏其它。

---

## 7 · 幂等与重试

| 项 | 参考实现取值 | 说明 |
|---|---|---|
| 去重键 | `id`（空 `id` 不去重） | 重试同一条命令时**必须用同一个 `id`** |
| 窗口 | 60 s | 过期清掉 |
| 槽位 | **4 个**（顶掉最老的） | 只存最近 4 条的终态回执 |
| 内容 | 终态回执的 JSON（≤ 256 B） | 重复到达时**原样重放**上次回执，不重复执行 |
| 存储 | RAM，断电 / 重启丢 | 重启后同 `id` 会再执行一次 |
| 不入缓存 | HTTP 层错误、`busy`、`timeout` | 这些没有终态；超时后同 `id` 重试**会再执行**（§5.1） |

- 缓存只在拿到**终态回执之后**写入。参考实现的 httpd 是单任务串行（§11），不会出现「同 `id` 并发在途」。
- P4 的 **MQTT 反控没有这层幂等**（设备侧靠命令自身幂等）；直连 HTTP 有。两者不同，别混。

---

## 8 · 与 MQTT 主线的关系

| | MQTT 主线 | 直连 HTTP |
|---|---|---|
| 下行 | `hub/command/<设备>`，QoS 1 | `POST /api/control` |
| 上行回执 | `hub/command/<设备>/ack` | HTTP 响应体（同一形状） |
| 鉴权 | mTLS + 账号 + 主题 ACL | Bearer token |
| 传输 | 经 broker（Pi） | 点对点 |

- 参考实现里两条路的命令进**同一个队列、同一个执行器、同一张命令表**
  （P4 `HubCommands`：队列 4，执行器由 LVGL 任务 100 ms 轮询消费）。
- **回执不串台**：HTTP 进来的命令只回给 HTTP（**不**发布 MQTT ack）；MQTT 进来的照旧发 ack。
- 两入口共用一条队列 ⇒ 一边连发打满队列，另一边拿到 `busy`。
- 同一条命令在两条路上语义相同、错误码相同；**区别只在传输与鉴权**。
- ⚠️ **不要同时用两条路控同一台设备的同一条命令** —— 没有跨传输的去重。

---

## 9 · 寻址与配置

- **手工 IP**：接入方按设备存 `{name, host, port(默认 8080), token}`；
  设备 IP 建议在路由器上 DHCP 固定（或设备侧静态）。
- **无 mDNS / 无发现**（v1）：没有服务发现、没有广播、没有「列出局域网设备」。
- 设备换 IP ⇒ 接入方配置跟着改；设备上没有「注册到 Pi」这一说。
- 接入方侧：比特（AO Agent）的 Web 控制台已提供「设备控制 · 直连 HTTP」开关与设备地址 / Token 配置，
  可与 MQTT 同时启用并按设备选路；控制器同理。手机不直连设备时走控制器。
- 端口：参考实现用 **8080**（设备自有 Web Console 占 80）—— 两个是**独立的 HTTP 服务**，各自端口。
- 命令表（能发哪些 `cmd` / `arg`）**归设备**：接一台新设备前先读它的命令表文档。

---

## 10 · 参考实现（ESP32-P4 终端）

- 位置：P4 固件组件 `brookesia_http_control`（`brookesia_hub_commands` 的 HTTP 入口，
  与 MQTT 共用执行器）；与 P4 仓 `docs/mqtt-contract.md` §11 的命令表同源。
- 开机即起（常驻）：`esp_http_server` 监听 `:8080`，栈 6144 B，最多 4 条路由 / 4 个连接；
  实测常驻代价约 **8 KB 内部 RAM**（对照：未加服务时开机 108/59、周期 111/64 KB；
  加上后 MQTT 启动前 99/50、周期 102/50 KB；free/largest）。
- 配置：Hub ⚙ 设置页 → `HTTP Token` 栏（掩码显示；留空保存 = 关闭），
  写 NVS 并热生效；日志只报「已配置（N 字符）/ 未配置（命令一律 503）」。
- 已实测（2026-12-28，接入方直连设备，不经 Pi）：
  - ping 200 `configured:true`；无 / 错 token 401；未知命令 200 `unknown_cmd`；
  - `close_all` / `music` / `music close` 200 `ok:true`；同 `id` 重放命中缓存、不重复执行；
  - 设置页改 token 后旧 token 401、新 token 200（热生效，不重启）。
- 实装范围：**§5.1 同步 + §6 token + §7 幂等** 已实装；**§5.2 异步（202 / result）未实装**。

---

## 11 · 已知限制

| 限制 | 说明 |
|---|---|
| **明文、无 TLS** | 仅受信任局域网；token 过网可见；不给公网 |
| **单 token、无分级** | 拿到 token = 整张命令表；无 per-client ACL、无审计 |
| **单任务串行** | 参考实现 httpd 单任务：一个请求在等（最长 5 s）时，其它请求（**含 ping**）排队；`max_open_sockets=4` |
| **同步上限 5 s** | 超过即 504；此时命令可能仍在跑，且无终态可查、同 `id` 重试会重复执行（§5.1） |
| **异步只有契约** | 202 / `GET /api/control/result` 未实装；长动作（小车）目前仍走 MQTT |
| **幂等窗口小且易失** | 4 槽 / 60 s / RAM / 仅终态后写入；超 4 条或重启即失效 |
| **无主动推送** | 纯请求-响应；设备不能主动推事件 / 告警（上行仍走 MQTT） |
| **无发现** | 手工 IP；无 mDNS |
| **字段窄** | 请求体 ≤ 511 B；`id` ≤ 39 / `cmd` ≤ 15 / `arg` ≤ 15 字节（UTF-8） |
| **无版本协商** | `v` 被忽略；兼容靠「忽略不认识的字段」 |
| **只有 P4 有参考实现** | C3 小电视的 HTTP（`/set?` 等）是设备内部 / 插件路径，**不是**本契约端点；小车未做；接入方（比特）未做 transport 适配 |
| **无跨传输去重** | 同一条命令别 MQTT、HTTP 同时发 |
| **无时钟 / 重放防护** | 无时间戳校验、无签名；只靠 token + 60 s `id` 幂等 |

---

## 12 · 自验清单（curl）

```bash
# 1) 探活（不需要 token）
curl -s http://<device-ip>:8080/api/control/ping
# 期望 {"ok":true,"service":"p4-http-control","v":1,"configured":true}

# 2) 没带 token ⇒ 401
curl -s -i -X POST http://<device-ip>:8080/api/control \
  -H 'Content-Type: application/json' -d '{"id":"t1","cmd":"close_all"}'
# 期望 401 {"ok":false,"error":"unauthorized"}

# 3) 正确 token ⇒ 200 终态回执
curl -s -X POST http://<device-ip>:8080/api/control \
  -H 'Authorization: Bearer <token>' -H 'Content-Type: application/json' \
  -d '{"id":"t1","cmd":"close_all"}'
# 期望 {"v":1,"id":"t1","cmd":"close_all","ok":true,"closed":0}

# 4) 同 id 重放 ⇒ 同一份回执，设备不重复执行
curl -s -X POST http://<device-ip>:8080/api/control -H 'Authorization: Bearer <token>' \
  -H 'Content-Type: application/json' -d '{"id":"t1","cmd":"close_all"}'

# 5) 未知命令 ⇒ 200 + ok:false + unknown_cmd
curl -s -X POST http://<device-ip>:8080/api/control -H 'Authorization: Bearer <token>' \
  -H 'Content-Type: application/json' -d '{"id":"t2","cmd":"nope"}'

# 6) 字段超长 / body 过大 ⇒ 400 field_too_long / 413 body_too_large
```

**判据**：3 之后设备屏幕**自己**切到对应 app（或按命令动作）；4 的设备串口出现
「重复到达（60s 内）⇒ 回上次结果，不重复执行」。

---

## 13 · 继续往下读

| 想知道什么 | 去哪 |
|---|---|
| 怎么接一台设备（插件契约、六格表） | [DEVICE-PLUGIN.md](DEVICE-PLUGIN.md) |
| 数据面架构、边界与已知限制 | [ARCHITECTURE.md](ARCHITECTURE.md) |
| 安全边界、ACL、HTTP 加固路线 | [SECURITY.md](SECURITY.md) |
| 三条规约（可靠 / 安全 / 隔离） | [DATA-PLANE-CHARTER.md](DATA-PLANE-CHARTER.md) |
| P4 的主题 / 报文 / 超时契约与命令表 | P4 仓 [`docs/mqtt-contract.md`](https://github.com/Ly-Systems-Lab/Agent-Ops-P4-Terminal/blob/main/docs/mqtt-contract.md) |
| 外部接入方怎么经 MQTT 反控设备 | [`win-agent/`](../win-agent/README.md) |
