# 手机指令表（AO 侧）

> 主题 / 报文 / 回执的规范定义在 [`../docs/DESIGN.md`](../docs/DESIGN.md)。
> 本文只给 AO 侧实现者看：发什么、收什么、怎么渲染。

---

## 1. 主题

| 方向 | 主题 | QoS | retain |
|---|---|---|---|
| AO → 手机 | `hub/command/phone-<id>` | 1 | 否 |
| 手机 → AO | `hub/command/phone-<id>/ack` | 1 | 否 |
| 手机 → AO | `hub/device/phone-<id>/status` | 1 | **是** |

ACL 片段：[`acl-fragment.conf`](acl-fragment.conf)。

---

## 2. 命令

### `ask`

```json
{"v":1,"id":"a-0001","cmd":"ask","arg":"用一句话总结今天要做什么","ts":1765500000000,"ttl_ms":60000}
```

- `arg`：文本，UTF-8，≤ 16 KB。
- `ts` / `ttl_ms`：可选；带了就按“过期不执行”处理。
- 同一台手机同时只跑一个 `ask`；第二个回 `busy`。

### `status`

```json
{"v":1,"id":"a-0002","cmd":"status"}
```

### `stop`

```json
{"v":1,"id":"a-0003","cmd":"stop","arg":"a-0001"}
```

`arg` 可以是目标 `id`，或 `"all"`。

---

## 3. 回执

```json
{"v":1,"id":"a-0001","cmd":"ask","ok":true,"stage":"accepted","ts":1765500000100}
{"v":1,"id":"a-0001","cmd":"ask","ok":true,"stage":"done","text":"……","duration_ms":8421,"ts":1765500008521}
{"v":1,"id":"a-0001","cmd":"ask","ok":false,"stage":"failed","error":"dsh_error","msg":"模型返回 401","ts":1765500008521}
{"v":1,"id":"a-0001","cmd":"ask","ok":false,"stage":"needs_user","request_id":"ap-01","msg":"请在手机上确认工具权限","ts":1765500002000}
```

- 终态：`done` / `failed`；`accepted` 是非终态。
- ⚠️ **`needs_user` 只留在契约里，适配层 0.2.0 不发**（2026-12-14 真机实测）：手机上弹出审批 /
  交接卡时，ask 一直停在 `accepted`，卡片约 20 s 自动撤回后照常回 `done ok:true`，
  正文里说明「没做成」。dsh-Go 没把这张卡暴露到 MQTT 的任何通道上 ——
  真要发这个 stage，得先在内核事件里认出 `handoff` 工具调用（未做）。
- 老客户端不认识 `stage`：按“收到 `done`/`failed` 才结束”处理。
- `text` 超过 32 KB 截断，带 `truncated:true`。

### 错误码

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
| `dsh_unavailable` | 内核 `agents` / `sessions` 服务不可用（版本不兼容） |
| `adapter_incompatible` | 适配层与 dsh-Go / DSH 版本不匹配；拒绝执行 |

> 0.2.0 起 `ask` / `stop` 已实现，`not_implemented` 不再出现。`timeout` 与 `dsh_error`
> 的 `msg` 会带上原始错误信息（截断 500 字符）。

---

## 4. AO 侧渲染

| `stage` | 渲染 |
|---|---|
| `accepted` | “已收到，正在跑” |
| `done` | 结果气泡 + 耗时 |
| `failed` | 错误气泡 + `error` / `msg` |
| `needs_user` | “请在手机上确认”（**0.2.0 尚未发这个 stage**；真机实测时卡片期间一直是 `accepted`，最后 `done`） |

`status` 的 ack 里带 `status` 对象，可直接展示：`online` / `job` / `dsh` / `adapter`。

---

## 5. 手工验收

```bash
# 看状态（retained，订阅即得）
mosquitto_sub -h <broker> -p 8883 --cafile ca.crt --cert agent.crt --key agent.key \
  -q 1 -t 'hub/device/phone-01/status' -v

# 发 status
mosquitto_pub -h <broker> -p 8883 --cafile ca.crt --cert agent.crt --key agent.key \
  -q 1 -t hub/command/phone-01 \
  -m '{"v":1,"id":"t1","cmd":"status"}'

# 看 ack
mosquitto_sub -h <broker> -p 8883 --cafile ca.crt --cert agent.crt --key agent.key \
  -q 1 -t 'hub/command/phone-01/ack' -v
```

**判据**：发 `status` 后 3 秒内收到 `{"id":"t1","cmd":"status","ok":true,"stage":"done",...}`。
