# mobile · 远端 Agent 端点（指针）

本目录**没有常驻进程、没有 systemd 单元**。

手机上的 DSH 是一个 **self-speaking 设备**：它自己出站连 broker、自己订主题、自己回执。
手机侧适配层和 AO 侧契约都在：

- [`../../integrations/dsh-go/`](../../integrations/dsh-go/)

## 为什么不在 `devices/` 里放代码

`devices/<name>/` 的约定是 **Pi 侧适配器**（有进程、有 systemd 单元）。
手机这一半跑在 dsh-Go 引擎里，属于 **upstream-side adapter**，所以放在 `integrations/`。

## AO 侧看到的契约

| 方向 | 主题 |
|---|---|
| AO → 手机 | `hub/command/phone-<id>` |
| 手机 → AO | `hub/command/phone-<id>/ack` |
| 手机 → AO | `hub/device/phone-<id>/status`（retained + LWT） |

清单：`integrations/dsh-go/manifest/phone-01.example.json`
ACL：`integrations/dsh-go/bus/acl-fragment.conf`
