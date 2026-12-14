# integrations · 外部项目适配层

> **只放“跑在上游扩展点上、不改上游源码”的适配层。**
>
> 一句话判据：**删掉这个目录，AO 照常工作。**

---

## 1. 准入规则

一个目录能进 `integrations/`，必须同时满足：

| # | 规则 | 反例 |
|---|---|---|
| 1 | 上游是**第三方项目**，我们不控制它的代码 | 我们自己写的 `core/` / `devices/` |
| 2 | 只用**公开扩展点**，不 fork、不 patch 上游源码 | 改 `vendor/`、改上游 `node_modules` |
| 3 | AO 核心**零 import** 这个目录 | `core/` 里 `from integrations...` |
| 4 | 适配层**可选**：删掉它，AO 的总线 / 账本 / 设备照常跑 | 把 MQTT 连接写进 `core/` |
| 5 | 每个集成**自包含**：README + LICENSE + 清单 + 兼容矩阵 + 支持边界 | 只有一段脚本，没有文档 |
| 6 | 不放密钥、不放上游二进制、不放原始日志 | `*.key` / `*.crt` / `vendor/` |
| 7 | 支持边界写清：适配层问题找我们，上游问题找上游 | 让上游替我们背锅 |

> 需要 **Pi 侧常驻进程**的适配器，仍然按 [`devices/<name>/`](../docs/DEVICE-PLUGIN.md) 写；
> `integrations/` 放的是**上游运行时里跑的那一半** + 它的清单/文档。

---

## 2. 目录约定

```text
integrations/
└── <project>/
    ├── README.md          # 是什么 / 装与卸 / 兼容矩阵 / 支持边界
    ├── LICENSE            # 我们的适配层许可
    ├── adapter/           # 上游运行时里跑的代码（如果有）
    ├── manifest/          # 机器可读清单（ao.device/v1）
    ├── bus/               # AO 侧契约：主题 / 指令表 / ACL 片段
    └── docs/              # 设计、安装、兼容性
```

---

## 3. 当前集成

| 目录 | 上游 | 状态 |
|---|---|---|
| [`dsh-go/`](dsh-go/) | [DSH Go](https://github.com/ccch1mneyyy/dsh-go)（Android 上的 DSH） | ✅ **0.3.0 真机 + 真 Pi 实测**（`status` / `ask` / `stop`、mTLS + 用户名口令、入网包） |

---

## 4. 公开仓边界

- `integrations/` 按集成逐个决定是否公开：该集成 spike 通过 + 隐私闸过完才随仓公开。
- 公开时按集成单独决定：可以只公开 `adapter/` + `docs/`，把 `bus/`、测试证据、证书留在私有侧。
- 任何情况下都不公开：`config.json`、`*.key`、`*.crt`、`test-certs/`、原始日志。
