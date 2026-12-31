<p align="center">
  <a href="https://ly-systems-lab.github.io/Agent-Ops-Architecture/">
    <img src="assets/banner.jpg" alt="AO · Edge-Hub" width="100%">
  </a>
</p>

<h1 align="center">Agent-Ops-Edge-Hub</h1>

<p align="center"><b>以 MQTT 为主干、直连 HTTP 为第二传输的边缘通信底座 —— 指令下行到设备，事件上行给 Agent 与人</b></p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" title="许可证：Apache-2.0" src="https://img.shields.io/badge/license-Apache--2.0-2E7D32?style=flat-square"></a>
  <a href="docker/Dockerfile"><img alt="Python 3.11" title="运行时：Python 3.11（参考镜像与部署环境）" src="https://img.shields.io/badge/python-3.11-3776AB?style=flat-square&logo=python&logoColor=white"></a>
  <a href="requirements.txt"><img alt="Dependencies: 4" title="第三方依赖：4 个" src="https://img.shields.io/badge/dependencies-4-lightgrey?style=flat-square"></a>
  <a href="docs/ARCHITECTURE.md"><img alt="Transport: MQTT + HTTP" title="两条传输：MQTT 主干道 + 直连 HTTP 第二传输" src="https://img.shields.io/badge/transport-MQTT%20%2B%20HTTP-660066?style=flat-square"></a>
  <a href="docs/DEVICE-PLUGIN.md"><img alt="Devices: plug-in" title="一切皆插件：设备即自包含目录" src="https://img.shields.io/badge/devices-plug--in-blueviolet?style=flat-square"></a>
  <a href="docker/README.md"><img alt="Docker: headless base" title="底座容器化：镜像只装 core/" src="https://img.shields.io/badge/docker-headless%20base-2496ED?style=flat-square&logo=docker&logoColor=white"></a>
  <a href="integrations/dsh-go/README.md"><img alt="Integration: dsh-Go" title="dsh-Go 插件：手机上的 DSH 作为远端 Agent 端点" src="https://img.shields.io/badge/integration-dsh--go-0078D4?style=flat-square"></a>
</p>

🔗 **AO 系统** · [🔌 数据面（本仓）](https://github.com/Ly-Systems-Lab/Agent-Ops-Edge-Hub) · [🔭 总蓝图 · Architecture](https://github.com/Ly-Systems-Lab/Agent-Ops-Architecture) · [🧠 控制面 · Nexus](https://github.com/Ly-Systems-Lab/Agent-Ops-Nexus)

> **🎯 一句话定位：MQTT 总线是主干道，直连 HTTP 是并行的第二条传输；其余都是路上的车。**

| 部件 | 类比 | 在这里是什么 |
|---|---|---|
| **MQTT 总线** | **主干道** | 多设备编排、事件上行、跨机接入的公共面：只认主题与 ACL，不认彼此是谁 |
| **直连 HTTP** | **第二传输 · 点对点直达** | 接入方直接对设备 `POST /api/control`：不经 broker、无需部署服务器；每台设备一个 Bearer Token，**在端侧设备上设置** |
| **物理设备** | 路上的车 · **插件上桥** | MCU / 平板 / 小车 / PC —— 协议各说各的，插件翻译成统一指令与回执 |
| **告警 / 通知 / 监控** | 路上的车 · **原生上桥** | 底座自己的节律：轮询、阈值、定时快照、平台级投递，**不需要 Agent 在场** |
| **入口 / 出口** | 路上的车 · **人在这里上车** | 人跟 Agent 说话、Agent 主动说话的地方；两者可以是同一个 |
| **外部系统** | 路上的车 · **网关上桥** | 第三方 API、云服务、别的总线 —— 网关只做协议桥接 |

> **区别只在怎么上桥：插件翻译、原生自带、入口发起、网关桥接 —— 没有一个被写死进底座。**
> 本仓不生产 Agent，也不生产设备 —— 它提供的是**路本身**：谁上来、怎么上桥、上来之后能说什么。
>
> **控制面管「人怎么指挥 Agent」；本仓管「Agent 怎么和物理世界打交道」—— 命令下行，事件上行。**

**两条传输，按需选一条或并用：**

- **直连 HTTP（第二传输）** —— 不想折腾服务器、设备是低性能 MCU（省掉长连接与重连状态机）、局域网内点对点就能控：选它。
  设备固件常驻一个轻量 HTTP 控制服务，接入方直接发 `POST /api/control`，不经 broker；契约见 [docs/HTTP-DIRECT-CONTRACT.md](docs/HTTP-DIRECT-CONTRACT.md)。
- **MQTT 主干道（本仓）** —— 有自建服务器需求、要多设备编排 / 事件上行 / 跨机接入，或对隐私与安全性要求较高（TLS + 双向证书 + 按主题收窄的 ACL）：选它。

两条路的信封、命令表、回执与错误码同一套，可同时启用，接入方按需选路。

| 仓 | 角色 | 一句话 | 状态 |
|---|---|---|---|
| **本仓** · [`Agent-Ops-Edge-Hub`](https://github.com/Ly-Systems-Lab/Agent-Ops-Edge-Hub) | **数据面** · Agent ⇄ 物理世界 | 以 MQTT 为主干、直连 HTTP 为第二传输的边缘通信底座：指令下行到设备，事件上行给 Agent 与人 | 已公开 |
| [`Agent-Ops-Nexus`](https://github.com/Ly-Systems-Lab/Agent-Ops-Nexus) | **控制面** · 人 ⇄ Agent | 把企业微信变成 Agent 的调度台：流式交互、进度管控、权限拦截 | 已公开 |
| [`Agent-Ops-Architecture`](https://github.com/Ly-Systems-Lab/Agent-Ops-Architecture) | **总蓝图** | 分布式 Agent 编排规范：跨越数字与物理边界；《协同宣言》与人机协同约定 | 已公开 |

**控制面与数据面彻底解耦** —— 两个仓之间不互相调用，只共享同一套约定
（同一个 Agent 概念、同一个路由原则、同一条留痕要求）。

---

## 🎬 演示

<p align="center">
  <img src="assets/demo-bit-mobile.jpg" alt="一部手机两条传输：比特（AO Agent）手机端 Web 控制台按需启用 MQTT 或直连 HTTP；企业微信对话控制 P4 面板与平衡小车" width="100%">
</p>

一部手机，两条传输都通：比特（AO Agent）手机端 Web 控制台按需启用「设备控制 MQTT」或「设备控制 · 直连 HTTP」，
企业微信对话里控制 P4 面板（开 / 关小智、放音乐）与平衡小车。

**[▶ 一句话驱动三台端侧设备（36 秒）](https://www.bilibili.com/video/BV18Zx86KEDT/)**

C3 小电视 → P4 触控面板 → 具身智能小车：一条自然语言指令，由 Agent 依次执行。

🖼️ **[更多实图展示 →](https://github.com/Ly-Systems-Lab/Agent-Ops-Architecture/blob/main/docs/showcase/README.md)** · 多设备控制回显、端侧预警推送

---

## 🚀 快速上手

**部署契约（人 + AI Agent 双读者）见 [`deploy/DEPLOY.md`](deploy/DEPLOY.md) §11** ——
最小闭环在 **树莓派 5 · Debian 12 · Python 3.11** 上验证；同一条路对任意
**Linux 主机 / 虚拟机**成立：把部署目录、运行用户、证书与环境变量换成你自己的即可。
也可以把它交给你的 Agent 代做（见本节末尾）。

前置：一台 Linux 主机（Debian/Ubuntu 系为例）+ `sudo apt install -y mosquitto mosquitto-clients python3-venv git`。
下面以参考部署的默认值（用户 `pi`、目录 `/home/pi/cooperate/pihub`、systemd）为例 ——
仓内 systemd 单元也按这两处写死；换目录或用户时按 [`deploy/DEPLOY.md`](deploy/DEPLOY.md) §11 末尾的
「本机特有之处」一起替换。

```bash
git clone <本仓地址> /home/pi/cooperate/pihub && cd /home/pi/cooperate/pihub
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
cp .env.example .env && chmod 600 .env      # 填企微凭据、设备 IP、http_allow
.venv/bin/python core/init_db.py && mkdir -p logs

# 最简：只给本机服务用（不接外部设备）
sudo cp config/mosquitto-localonly.conf /etc/mosquitto/conf.d/pihub.conf
sudo systemctl restart mosquitto

sudo cp systemd/*.service devices/*/systemd/*.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now pihub-api pihub-devctl pihub-monitor pihub-wecom-bot
./acceptance_s9.sh check
```

🔴 **`http_allow` 默认只含 `127.0.0.1`**，照抄不改 ⇒ 设备取数 **403**，
而返回体为空（屏幕只表现为"一直空白"，看不出是权限问题）。
必须写成 `http_allow=127.0.0.1,<你的设备IP>`。

- **接外部设备**（TLS + 双向证书 + ACL）是**一整套**，缺一样 mosquitto 就起不来：
  见 [`config/mosquitto-pihub.conf`](config/mosquitto-pihub.conf) 与
  [DEPLOY.md §5](deploy/DEPLOY.md#5-mosquittobroker)。
- **从零部署的完整契约**（证书生成、白名单、设备适配器）：
  [`deploy/DEPLOY.md`](deploy/DEPLOY.md) §11 复现步骤 + §12 本仓不含哪些东西。
- **把部署交给你的 Agent**：把本仓和 `deploy/DEPLOY.md` 交给你的 Agent（Claude Code / Codex / OpenCode / DSH 等），
  告诉它你的环境（发行版、部署目录、运行用户、要不要接设备/企微），让它按 §11 契约替你改路径/用户、
  生成证书与凭据、起服务，并用 `./acceptance_s9.sh check` 验收。
  **人与 Agent 读的是同一份契约** —— 人照着敲，Agent 照着改。
- **接 ESP32-P4 面板（可选）**：[`devices/p4/README.md`](devices/p4/README.md)；
  主题 / 报文 / 超时契约在 P4 仓：
  [`docs/mqtt-contract.md`](https://github.com/Ly-Systems-Lab/Agent-Ops-P4-Terminal/blob/main/docs/mqtt-contract.md)。
- **只想用直连 HTTP、不搭服务器（可选）**：跳过本节 —— 在设备上设好访问 Token（每台设备在自身配置里设置，
  参考实现：P4 设置页 → `HTTP Token`），接入方按 [`docs/HTTP-DIRECT-CONTRACT.md`](docs/HTTP-DIRECT-CONTRACT.md)
  填设备地址与同一串 Token 即可；**本仓不需要部署**。

### 底座怎么打包

**[`docker/`](docker/) 只打底座**：镜像里装 `core/`，不装 `devices/`、不装任何 bot、
不装 `api(5000)` 与 `devctl`，**也不装入口和出口**。落地方案（Dockerfile / compose /
systemd 第二等 / 冒烟脚本 / 回滚）都在 **[docker/README.md](docker/README.md)**。
`notify` 在镜像里（它负责把事说出来）；它的**出口**（投递命令与凭据）不在 ——
放宿主机，或装进你自己的镜像。

一道必须能过的闸：`bash docker/smoke.sh`。它断言「镜像里没有 `devices/`」
和「`core/` 不反向 import 插件」——**只跑底座也成立，才是「一切皆插件」的证明**。

---

## 🔄 逻辑闭环

一条指令从 Agent 到设备、再从设备回到 Agent，必须**首尾相接**。
下图之外的事（谁下指令、Agent 怎么想）不归数据面管。

```mermaid
sequenceDiagram
    participant A as Agent
    participant B as MQTT broker
    participant H as 适配器
    participant D as 端侧设备

    A->>B: hub/command/设备  {v, id, cmd}
    B->>H: 订阅投递（QoS 1）
    H->>D: 转成设备协议（HTTP / MQTT）
    D-->>H: ack / done / 状态
    H-->>B: hub/command/设备/ack
    B-->>A: 回执
```

| 环节 | 靠什么闭环 | 断了会怎样 |
|---|---|---|
| 指令下发 | QoS 1 + 同一 `id` 去重 | 网络重试不会让设备执行两次 |
| 设备执行 | 设备侧回执（ack / done） | 拿不到回执 ⇒ 明确报超时，不假装成功 |
| 状态回传 | P4 的 `hub/device/p4/status` 置 retained | 新订阅者立刻拿到最后状态 |
| 进程存活 | systemd `Restart=always` + 退避重连 | 单个服务挂掉不影响其它链路 |
| 设备自治 | 固件不依赖总线存活 | 总线断了，设备仍能做本来会做的事 |

**三条流，各自独立**：告警（上游 → 推送）、指令（入口 → 设备）、回执（设备 → 入口）。
通过 MQTT 解耦，任一端重连不影响其它。

**反控是同一条闭环的另一半，而且不只属于 Pi 侧。** 任何持有独立凭据的接入方 ——
另一台电脑上的 Agent、你自己的服务 —— 都能按 broker 授权的范围指挥端侧设备。
**能力边界由 ACL 决定，不由接入方的自觉决定**：一套独立证书、一个独立角色、
一段按主题收窄的授权，缺一样都做不了。见 **[win-agent/](win-agent/)**。

### 第二条传输：直连 HTTP（点对点，不经 broker）

不是每台设备都值得配一台服务器。**低性能 MCU / 不想折腾服务器**时，设备固件可以直接常驻一个
HTTP 控制服务：接入方对 `POST http://<设备IP>:8080/api/control` 发指令，信封与回执和 MQTT 主线同形
（`{v,id,cmd,arg}` → `{v,id,cmd,ok[,closed][,error]}`），命令表、错误码也同一套。
它不经过本仓 —— 本仓只定义契约，**不中转、不代理**。

**访问 Token 归端侧设备**：每台设备在自己的配置里设一个 Token（参考实现：P4 设置页 → `HTTP Token`；
**留空 = 关闭**直连 HTTP），接入方只是把同一串 Token 填进自己的配置 —— 不由本仓或服务器下发、也没有默认值。
它是明文 HTTP + 单个共享 Token（无按客户端分级的 ACL）：**仅限受信局域网，绝不做端口转发**；
要 mTLS、主题级 ACL 与事件上行，走 MQTT 主干道。

契约（端点 / 限长 / 幂等 / 状态码 / 已知限制）：**[docs/HTTP-DIRECT-CONTRACT.md](docs/HTTP-DIRECT-CONTRACT.md)**。

> 逐环详解、可靠性机制清单与架构边界：**[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)**。

---

## 🔌 异构接入：按能力适配，不按型号

接什么设备，这个仓不讲型号，讲**能力**：本地网络里够得着、能双向各说一句话，就能成为一个节点。

| 节点 | 硬件 | 角色 | 接入方式 |
|---|---|---|---|
| 中枢 | 树莓派 5 · 8G | broker + `monitor` / `notify` + 插件宿主 | 本机 |
| 具身终端 | 树莓派 5 · 2G | 小车的车控机：订阅命令、执行、回执 | MQTT |
| 人机界面 | ESP32-P4 | 屏 / 触 / 声 | MQTT + mTLS |
| 输出终端 | ESP32-C3 小电视 | 取数与显示 | 设备 HTTP；插件挂总线 |
| Agent 宿主 | Windows PC | 指令源、重算力执行 | MQTT（`win-agent`） |
| Agent 端点 | Android 手机 · dsh-Go | 远端 DSH：收指令、跑 `ask`、回执、报状态 | MQTT + mTLS（[`integrations/dsh-go/`](integrations/dsh-go/)） |

**同一块树莓派在表里可以是两个角色** —— 算力档位和承担的角色是两轴，不是一根；
中枢也不是特权机器，它只是「额外跑了一个 broker 的节点」。

**接入协议不止一种 —— 同一台设备，设备侧和总线侧可以是两段。**
小电视那台单核、内存和性能都压得很紧，固件索性没有 MQTT 客户端：取数是 HTTP、控制也是 HTTP。
但它在总线上并不缺席：Pi 侧的插件收 `hub/command/smalltv` 的指令，翻译成 HTTP 送进设备；
同一批股票告警则完全走总线 —— `monitor` 发 `hub/alert/stock/*`，底座 `notify` 投递到出口，与这台设备无关。
**MQTT 是主干，不是唯一入口** —— 最后一跳用什么形状，由设备能承受什么决定，插件负责翻译。
**直连 HTTP 是并行的第二条传输**：设备自己提供控制端点，接入方点对点直连，不经 Pi、不经 broker
（见上文「逻辑闭环」的第二条传输）。
这就是「按能力适配」：不是让设备来适配我们。

**门槛不是算力，是开放性。** 只认厂商云 API 的设备、没有 IP 的设备，不是接不进来，
而是接在网关节点后面（网关本身就是上面某一格）。算力再强，厂商锁死就进不来；
算力再小，只要可编程就进得去 —— MCU 级和 PC 级用的是同一套契约。

**判据**：本地可达 + 能收一条指令、回一条回执。

---

## 🧩 底座形态：四层，依赖只有一个方向

先看结构，再看规则 —— 这一节讲**拆成什么样**；只跑底座的打包方式见上面「快速上手 · 底座怎么打包」。

| 层 | 装什么 | 换掉它，谁受影响 |
|---|---|---|
| **总线** | MQTT broker + 按主题收窄的 ACL | 所有经总线的接入方 —— 总线上的公共面 |
| **核心** | `mqtt_guard`（回调异常兜底）、`monitor`（轮询与告警产出）、`notify`（把事推出去）、配置与库 | 没有它照常收发，只是没人看门、没人报事 |
| **设备插件** | `devices/<name>/`：主题、指令解析、回执渲染、凭据、systemd 单元 | 只有它自己 |
| **入口 / 出口** | 人与 Agent 打交道的那一侧：把话递给 Agent、以及 Agent 主动说话 —— **两者可以是同一个地方** | 只有它自己 |

**直连 HTTP 不走这几层**：本仓只定义契约，设备固件自带控制端点，接入方点对点直连（见「逻辑闭环 · 第二条传输」）。

<details>
<summary>四层之间怎么耦合、入口和出口为什么可以重合（展开）</summary>

**依赖只有一个方向：插件可以 import 核心，核心绝不 import 插件。**
层与层之间不直接调用，只通过主题名（`hub/command/<设备>`、`hub/command/<设备>/ack`、
`hub/alert/<类型>`）与核心提供的库耦合。

**入口与设备可以是同一个目录里的两个角色。** 小电视的 `bot.py`（企微入口）与
`command.py` / `http_api.py`（设备一侧）放在一起，因为它们同生共死；但在总线上分工相反 ——
入口只往 `hub/command/<设备>` 发、只读回执，设备只订自己的主题、只回自己的 ack。

**这个镜像是「无头」的：入口、出口都不进 docker。**
容器里只放总线与核心（`core/` 全部：`mqtt_guard` / `monitor` / `notify`），
不放任何设备，也不放任何入口或出口 —— 定位就是「一份干净的底座，几分钟搭起来」。
设备插件、入口、出口都是使用者自己挑的部件：留在同一台机器、放进另一个容器、
一个都不接（只跑底座），都成立。

**入口和出口是同一侧的东西，而且可以重合。**
入口 = 人把话递给 Agent 的地方；出口 = Agent 主动把话送出去的地方。
**人在哪儿跟 Agent 交流，哪儿就可以是入口** —— 参考
[控制面 · Nexus](https://github.com/Ly-Systems-Lab/Agent-Ops-Nexus) 或
[P4 终端](https://github.com/Ly-Systems-Lab/Agent-Ops-P4-Terminal)，都是现成的入口实现。
出口同理，换成飞书、Slack 或你自己的 App 都行。
两者完全可以是同一个：现在这套就用企业微信**同时**当入口和出口 ——
你在企微里跟 Agent 说话，Agent 的告警和定时推送也发回企微。

**`notify` 在底座里，负责「把事说出来」；「送到哪儿」由出口决定。**
`monitor` 轮询行情、按定时产出快照，`notify` 订阅 `hub/alert/#` 把它们渲染成人话再交出去。
真正把消息投递到某个 App 的那条命令（当前参考实现走企业微信）不打包进镜像 ——
放宿主机、或装进你自己的镜像，两种都成立。
推的也不一定只是告警：定时早报、研报摘要、Agent 读完新闻再主动推一条，走的都是同一条路。

**本仓不依赖任何控制面，单独就能跑。** 想让人一句话驱动设备、再收 Agent 的主动推送，
可以配合控制面使用 —— 两个仓之间只共享约定，不互相调用。

- 接一台设备：从 [`devices/_template/`](devices/_template/) 复制，填六处，起服务。
- 只做指令源、不要设备：看 [`win-agent/`](win-agent/) 与 ACL 里的 `user win`。

> 判据与六处清单：**[docs/DEVICE-PLUGIN.md](docs/DEVICE-PLUGIN.md)**。

</details>

---

## 📱 移动端 Agent 端点 · dsh-Go

<details>
<summary>展开：把 Android 手机上的 DSH 接成 AO 的远端 Agent 端点（真机已验证 · 边界 · 实录）</summary>

**Agent 也可以长在别人的运行时里。** 手机上的 **DSH**（跑在 [dsh-Go](https://github.com/ccch1mneyyy/dsh-go) 引擎里）通过一个**只跑在上游公开扩展点上的插件**
接入总线 —— 把 **Android 手机**变成 AO 的远端 Agent 端点，补上 AO 在移动端 Agent 的空白。AO 侧没有常驻进程；
删除或停用适配层，底座照常工作，只是少一个移动端 Agent 接入点。

- **已验证（0.3.0 · 2026-12-14 真机 + 真 Pi）**：`status` / `ask` / `stop` 端到端（含 busy / interrupted）、
  mTLS（每设备客户端证书）+ 用户名/口令、入网包（Pi 打包 → 手机侧 DSH 自己装 → 人重启引擎）、失败路径。
- **边界**：审批 / 交接卡弹在手机上，**需要人站在手机前**（AO 无法代答）；锁屏 12 h 仅在插电、未进 Doze 条件下通过；
  默认 300 s 长任务未真长跑；不插电 / Doze / OEM 冻结取决于引擎与 ROM 省电策略。
- **真机实录**：[App 内安装](integrations/dsh-go/docs/images/phone-install.jpg) ·
  [引擎日志](integrations/dsh-go/docs/images/phone-engine-log.jpg) ·
  详情见 **[integrations/dsh-go/README.md](integrations/dsh-go/README.md)**。

<p align="center">
  <a href="integrations/dsh-go/README.md"><img src="integrations/dsh-go/docs/images/phone-install.jpg" alt="App 内安装：底部显示 AO: 在线" width="260"></a>
  &nbsp;&nbsp;
  <a href="integrations/dsh-go/README.md"><img src="integrations/dsh-go/docs/images/phone-engine-log.jpg" alt="dsh-Go 本机引擎页：已连 mqtts 并订阅 hub/command/phone-01" width="260"></a>
</p>

</details>

---

## 📐 物理世界数据面规约

<details>
<summary>展开：可靠 · 安全 · 隔离 —— 三条铁律与可检验判据</summary>

> 总蓝图仓那份[《协同宣言》](https://github.com/Ly-Systems-Lab/Agent-Ops-Architecture/blob/main/docs/manifesto.md)
> 讲的是「人怎么用 AI」。数据面面对的是另一件事：
> **代码写错不会死，设备动作写错会。**
>
> 所以这里不搬宣言，只留三条铁律。每条都配有可检验的判据 —— 代码可以重构，但物理定律不可妥协。

### 📬 一 · 可靠：每个动作都有回执，每次断连都能自愈

**发出去不等于做到了。** 指令下发后必须能拿到"成没成"；拿不到就如实报错，
不能默认成功 —— 否则人看到的是"已完成"，设备其实没动。

**为什么**：物理世界的动作**不可回滚**，重发一次只会多执行一次；
而"没反应"和"成功了"在人眼里长得一样。

**怎么检验**：同一条指令重复投递只执行一次（去重）；拿不到回执回明确的错误码，
不静默超时；单个进程挂了能自己回来（`Restart=always` + 自动重连）；
总线断了，设备仍能做完本来会做的事。

> 🎬 **[实拍 · 熔断探测 → 降级直连 → 自恢复，C3 无感](https://www.bilibili.com/video/BV1UDh169E3s)**

### 🔐 二 · 安全：唯一被信任的通道，是窄而确定的

**默认不信任任何设备。** 设备通道只走 TLS 1.2 + 双向证书 + 账号密码 +
按主题收窄的 ACL；明文口只绑回环，出不了这台机器。
另有**点对点直连 HTTP 第二传输**（不经 broker）：只在受信局域网、每台设备一个共享 Token、
留空 = 关闭，不是总线的主通道（见 [docs/HTTP-DIRECT-CONTRACT.md](docs/HTTP-DIRECT-CONTRACT.md)）。

**为什么**：端侧设备是"被指挥的一方"，它暴露在局域网里、可能被拆开、可能被换掉。
凭据泄露不该等于整台中控被接管。

**怎么检验**：没有客户端证书连不上 8883；每台设备只能读写自己的主题，
看不见别人的消息；1883 从局域网任何机器都连不上；直连 HTTP 缺 Token / Token 不对 401、设备未设 Token 一律 503。

### 🧱 三 · 隔离：一台设备的失败，关在它自己的主题里

**一切皆插件。** 核心只提供总线、生命周期、回执配对与配置，**不认识任何设备**；
每台设备是一个自包含目录，带自己的主题、指令解析、回执渲染、凭据与 systemd 单元。
一台设备被攻破或写坏，影响面锁死在它自己的主题内。

**为什么**：一是**爆炸半径** —— 一个持有所有设备凭据的进程，攻破即全失；
拆成插件，攻破一个只丢一个。二是**改动半径** —— 新增一台设备只落在一个目录里，
核心代码不跟着长出分支。

**传输方式按设备资源选，不强制**：低性能 MCU 用 HTTP 更划算（省掉长连接与
重连状态机）；跑得动 MQTT 的设备就上 MQTT（拿到 QoS 与按主题收窄的 ACL）。
设备也可以走**直连 HTTP 第二传输**（点对点、不经 broker）—— 指令表与回执仍是它自己那一套，
核心与插件体系一行不改。
**这是选型，不是架构主张** —— 一台走 HTTP 的设备当插件，
和一台走 MQTT 的设备当插件，在架构上是同一件事。

**怎么检验**：新增设备只加「一个插件目录 + 一个 systemd 单元」
（走 MQTT 的设备再加一个 ACL 角色），核心代码不动；删掉一台不影响其余链路。
契约见 [docs/DEVICE-PLUGIN.md](docs/DEVICE-PLUGIN.md)。

> 全文与取舍依据：**[docs/DATA-PLANE-CHARTER.md](docs/DATA-PLANE-CHARTER.md)**。

</details>

---

## ⚠️ 物理安全与边界（Boundaries & Safety）

**这一节不是免责声明，是使用前提。** 与物理世界交互，先把边界划清楚。

| 它是什么 | 它不是什么 |
|---|---|
| 受信任局域网内的**家用 / 桌面中控底座** | 🔐 生产级系统：无冗余、无 SLA、无故障演练 |
| **参考实现**：约定与代码都可照抄 | 🔐 通过任何安全认证或工业标准 |
| 端侧设备的**插件集合** | 🔐 通用 MQTT 框架：核心不认识任何设备，每台设备一个自包含目录；传输方式按设备资源选 |
| 让 Agent **下发指令并拿到回执** | 🔐 安全回路 / 功能安全认证：急停、限位、过流保护不在本仓职责内 |
| 可以编排**人预先写好的固定指令** | 🔐 让模型直接驱动底层硬件：Agent 只做编排与语义理解，能执行什么由人写好的指令脚本决定 |

🔴 **必须知道的五条：**

1. **物理动作不可回滚。** 指令重发不会"更准"，只会多执行一次。
   本仓做幂等与冷却，但**最终责任在使用者**。
2. **AI 会出错。** 指令来自 Agent / 大模型，可能幻觉、可能延迟。
   **请务必在人类监督下使用**；因 AI 幻觉或网络延迟导致的设备损坏或数据泄露，概不负责。
3. **HTTP 接口都不是给公网用的。** `5000` 只有 IP 白名单、没有认证，是**唯一**那道门；
   设备直连 HTTP 的 `:8080` 只有明文 Bearer Token（可留空关闭）。
   两者都仅限受信局域网 + 绑设备固定 IP；**绝不要转发到公网**。
4. **本仓不含固件与硬件资料。** ESP32 固件、外壳、接线属于设备本身，不在本仓。
5. **动力 / 高压 / 运动部件：能接，但务必加装独立的物理急停（E-Stop）。**
   Agent 和本仓**不直接驱动底层硬件**：能执行什么，由人**提前写好的固定指令脚本**决定；
   Agent 只负责编排与语义理解（选哪条指令、什么时候发）。机器人小车这类机械动力设备同样属于此列。
   **本仓不是安全回路** —— 过流、超速、失控、模型误判必须由物理急停 / 限位 / 安全继电器兜底；
   没有独立急停就不要接动力设备，更不要做成“一句话无条件放开驱动”。

> 安全边界、ACL 全文与加固路线：**[docs/SECURITY.md](docs/SECURITY.md)**。

---

## 📚 索引

### 📁 代码与配置

| 路径 | 内容 |
|---|---|
| [`core/`](core/) | **核心**：配置 / 库 / MQTT 回调兜底 / 告警产出 —— 不认识任何设备 |
| [`devices/`](devices/) | **一台设备一个自包含目录**：`smalltv/`（C3，HTTP）、`p4/`（面板，MQTT）、`car/`（小车）；接新设备从 [`devices/_template/`](devices/_template/) 复制 |
| [`integrations/`](integrations/) | **外部项目适配层**：只跑在上游公开扩展点上、不改上游源码；删掉它底座照常工作。当前 [`dsh-go/`](integrations/dsh-go/)：Android 手机上的 DSH 作为远端 Agent 端点（`devices/mobile/` 只是指针） |
| [`config/`](config/) | Mosquitto 配置与 ACL 样例（**脱敏，无真实凭据**） |
| [`systemd/`](systemd/) | 核心服务的单元；**设备单元在各自的 `devices/<name>/systemd/` 里** |
| [`win-agent/`](win-agent/) | **指令源侧**客户端：任何持独立凭据的接入方都能安全反控端侧设备（与 `devices/p4/` 对称） |
| [`ai-agent-wecom/`](ai-agent-wecom/) | 把 AI Agent 接入企业微信的教程（可复现，含实拍） |
| [`docs/`](docs/) | 插件契约、架构 / 安全 / 规约 |
| [`deploy/DEPLOY.md`](deploy/DEPLOY.md) | 部署实况台账 + §11 部署契约（人 + Agent 双读者）：单元、端口、配置键、设备清单 |
| [`acceptance_s9.sh`](acceptance_s9.sh) | S9 验收脚本（只能在部署主机上跑）；**设备专属检查在 `devices/<name>/selfcheck.sh`**，核心不认识任何设备 |
| [`.env.example`](.env.example) | 环境变量样例（**值全空**） |

> ★ **`core/wecom_base.py` 是三个设备机器人共用的基类**（WS 长连接 / 心跳 / 重连退避 /
> 回执配对 / 推送）；`devices/smalltv/bot.py`、`devices/p4/bot.py`、`devices/car/bot.py`
> 各自继承它。看到 `from core.wecom_base import WeComBot` 时，它是**被复用的库**，
> 不是启动服务 —— 正在跑的是各自目录里的 `bot.py`。

### 📖 继续往下读

| 想知道什么 | 去哪 |
|---|---|
| 这套东西为什么长这样、边界在哪 | [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) |
| 可靠 / 安全 / 隔离分别怎么落地 | [docs/DATA-PLANE-CHARTER.md](docs/DATA-PLANE-CHARTER.md) |
| 安全边界、ACL、HTTP 加固路线 | [docs/SECURITY.md](docs/SECURITY.md) |
| 从零部署、端口、配置键 | [deploy/DEPLOY.md](deploy/DEPLOY.md) |
| 怎么接一台新设备（插件边界） | [docs/DEVICE-PLUGIN.md](docs/DEVICE-PLUGIN.md) |
| 直连 HTTP 第二传输（点对点、不经 broker）：信封 / 端点 / token / 幂等 / 限制 | [docs/HTTP-DIRECT-CONTRACT.md](docs/HTTP-DIRECT-CONTRACT.md) |
| 把手机上的 DSH 接成远端 Agent 端点（dsh-Go 插件） | [integrations/dsh-go/README.md](integrations/dsh-go/README.md) |
| P4 的主题 / 报文 / 超时契约 | P4 仓 [`docs/mqtt-contract.md`](https://github.com/Ly-Systems-Lab/Agent-Ops-P4-Terminal/blob/main/docs/mqtt-contract.md) |
| 企微机器人怎么建、怎么接 | [ai-agent-wecom/README.md](ai-agent-wecom/README.md) |
| AO 系统的顶层设计与协同约定 | [Agent-Ops-Architecture](https://github.com/Ly-Systems-Lab/Agent-Ops-Architecture) |

运行时生成、**不进仓**：`data/pihub.db`、`logs/*.log`、`backup/`、`.venv/`、任何 `*.key` / `*.crt`。

---

## 📜 许可

**Apache License 2.0** —— 全文见 [`LICENSE`](LICENSE)。

作为连接数字与物理世界的数据面底座，我们深知底层基础设施的重要性。
在遵守许可证条款的前提下，你可以自由使用、修改、分发本项目（包括商业用途），
甚至将其闭源集成到你的商业产品中。我们唯一的期望是：
**保留原作者的版权与许可声明。**

**我们开源的不仅是一套通信协议，更是 AI 安全通往物理世界的底层轨道。**
期待这套底座，能成为具身智能时代坚实的数字神经。
