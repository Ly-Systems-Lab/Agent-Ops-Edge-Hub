# dsh-go · AO 远端 Agent 端点适配层

> 把手机上的 **DSH**（跑在 [DSH Go](https://github.com/ccch1mneyyy/dsh-go) 引擎里）接到 AO 的 MQTT 总线。
> **不改 dsh-Go 源码**；只用它的插件扩展点。我们的代码在自己的仓，Apache-2.0。

---

## 这是什么

- 手机上的 DSH 是一台**远端 Agent 端点**（不是 Nexus 拉起的 Runner）。
- 适配层 = 一个跑在 dsh-Go 引擎里的 DSH 插件：
  - 主动出站连 AO broker（mTLS）；
  - 订阅 `hub/command/phone-<id>`，执行 `ask` / `status` / `stop`；
  - 回 `hub/command/phone-<id>/ack`；
  - 发布 retained `hub/device/phone-<id>/status` + LWT。
- AO 侧只收录：主题、指令表、ACL 片段、清单。**没有 Pi 侧常驻进程。**

---

## 状态

| 项 | 状态 |
|---|---|
| 契约 / 清单 / ACL | ✅ v0.1 草案（[DESIGN.md](docs/DESIGN.md)） |
| 手机侧插件 | ✅ **0.3.0 已真机 + 真 Pi 实测**（dsh-Go 1.9.0 / DSH 0.3.0-rc.1 / Node 24.22.3；2026-12-14：mTLS + 用户名/口令连真 Pi 8883，`status` / `ask` 全通） |
| `status` / `ask` / `stop` | ✅ 端到端通过；含 `busy` / `interrupted` |
| 失败路径 | ✅ 过期 / 超大 / 空参数 / 未知命令 / 重复 id / broker 重启 |
| **mTLS** | ✅ 真机通过：每设备客户端证书，`CN=phone-01` 由证书校验；无证书握手即失败 |
| 审批 / 交接卡 | ✅ 行为已测清：卡片弹在手机上、约 20 s 自动撤回，`ask` 仍回 `done`；**AO 无法代答** |
| 3 天 spike | 🟡 Day 1–3 全过；**后台 + 锁屏 12 h 已通过（插电、未进 Doze）** |
| 入网包 | ✅ Pi 打包 → 人把文件夹弄到手机并说一句 → **DSH 自己装** → 人重启引擎（[enroll/](enroll/README.md)）；**2026-12-14 真 Pi + 真机跑通一轮** |

实测记录（含环境、结论表、复跑方式）：[docs/SPIKE.md](docs/SPIKE.md)。

> **已验证的边界**：单并发、只读工具调用、mTLS + `adb reverse`、
> 退后台 + 锁屏 12 h（**插电、未进 Doze**）、审批 / 交接卡需要**人站在手机前**、
> `max_runtime_ms` 到点取消（用 20 s 替身验证，默认 300 s 未跑真长任务）。
> **broker 用户名/口令**（0.3.0）已在真 Pi 8883（mosquitto，`require_certificate true` +
> `password_file` + `use_identity_as_username false`）上实测通过；ACL 三个主题已随入网包落到真 Pi。
> **不插电 / 进入 Doze / OEM 冻结**属平台侧（取决于引擎与 ROM 省电策略），不在本适配层承诺内。
> **审批卡代答**同样不在内：dsh-Go 没暴露通道，AO 侧只能等人在手机上按。

---

## 真机实录（2026-12-14）

<p align="center">
  <a href="docs/images/phone-install.jpg"><img src="docs/images/phone-install.jpg" alt="手机 App 里 DSH 自己完成入网包安装，底部显示 AO: 在线" width="300"></a>
  &nbsp;&nbsp;
  <a href="docs/images/phone-engine-log.jpg"><img src="docs/images/phone-engine-log.jpg" alt="dsh-Go 本机引擎页与适配层日志：已连 mqtts 并订阅 hub/command/phone-01" width="300"></a>
</p>

- **左图**：在手机 App 里对 DSH 说一句，它自己完成入网包安装与自检（`mqttAuth=2` / `key 权限=600` / `username=1`），底部状态条显示 **`AO: 在线`**。
- **右图**：dsh-Go 的「本机引擎」页（DSH 0.3.0-rc.1 / Node 24.22.3）与适配层日志 —— 客户端证书 + 用户名 `phone-01` + 口令，已连 `mqtts://<broker>:8883` 并订阅 `hub/command/phone-01`。

---

## 快速开始

1. 读 [docs/INSTALL.md](docs/INSTALL.md)，把 `adapter/` 装进手机引擎。
2. 复制 `adapter/config.example.json` 为 `config.json`，填 broker / 证书 / device_id。
3. `dsh plugin --profile web add <适配层目录>`，重启引擎。
4. 用 `mosquitto_sub` 看 status，用 `mosquitto_pub` 发 `status` 命令。

---

## 契约与清单

- 设计 / 报文 / 错误码：[docs/DESIGN.md](docs/DESIGN.md)
- 机器可读清单示例：[manifest/phone-01.example.json](manifest/phone-01.example.json)
- AO 侧主题 / 指令表 / ACL：[bus/](bus/)
- 兼容矩阵：[docs/COMPATIBILITY.md](docs/COMPATIBILITY.md)

---

## 支持边界

| 问题 | 找谁 |
|---|---|
| 适配层装不上 / 连不上 / 回执不对 | **AO 仓**（本目录） |
| dsh-Go 本体、DSH 引擎、插件 API | **上游** |
| 手机操控 / 原生 UI | 不在 v1 范围 |

---

## 许可与边界

- 适配层：**Apache-2.0**（见 [LICENSE](LICENSE)）。
- 不改 dsh-Go 源码、不打包 APK、不碰品牌素材；只用公开插件扩展点。
- 上游贡献：**dsh-Go 不收外部 PR**（见其 `CONTRIBUTING.md`）；spike 通过后只开 Issue 请求一条友情链接。

---

## 硬判据

> 卸载或停用本适配层后，AO 的 MQTT 总线、控制面与物理设备节点仍照常工作，仅少一个移动端 Agent 接入点。AO 不绑定任何单一 Agent Runtime。
