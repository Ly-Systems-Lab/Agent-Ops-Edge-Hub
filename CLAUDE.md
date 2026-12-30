# Agent-Ops-Edge-Hub（Pi Hub 底座）· 项目工作区

> **AO 系统里的「数据面」**（2026-10-31 用户定的对外命名）：
>
> | 面 | 仓名 | 状态 |
> |---|---|---|
> | 控制面 | `Agent-Ops-Nexus` | 已公开（**曾用名 `Agent-Ops-Console` / `Agent-Ops-WeCom-Bridge`**） |
> | **数据面** | **`Agent-Ops-Edge-Hub`** | 👈 本仓 |
> | 总蓝图 | `Agent-Ops-Architecture` | 已公开（只有文档） |
>
> 仓库：`https://github.com/Ly-Systems-Lab/Agent-Ops-Edge-Hub`
>
> ⚠️ **本文件只做索引 + 记本仓特有的红线/坑**，不写项目细节。
> 那些「怎么量、怎么证、怎么别自己骗自己」的通用判据，属于另一个项目的工作区
> （ESP32-P4 平板），**不在本仓**，别在这里重复搬一遍。

---

## 这是什么（一句话）

树莓派侧的 **MQTT 中控底座**：行情/天气轮询 → 企微推送与指令 → 端侧设备。
上面再挂一层「一人公司」式的分层多智能体协同。

---

## 去哪找

| 要找什么 | 去哪 |
|---|---|
| 对外门面 / AO 系统位置 / 快速上手 | [`README.md`](./README.md) |
| 物理世界数据面规约（可靠 / 安全 / 隔离） | [`docs/DATA-PLANE-CHARTER.md`](./docs/DATA-PLANE-CHARTER.md) |
| 逻辑闭环、可靠性机制、架构边界 | [`docs/ARCHITECTURE.md`](./docs/ARCHITECTURE.md) |
| 直连 HTTP 第二传输契约（信封 / 端点 / 同步异步 / token / 幂等 / 寻址 / 限制） | [`docs/HTTP-DIRECT-CONTRACT.md`](./docs/HTTP-DIRECT-CONTRACT.md) |
| 安全边界、ACL 全文、HTTP 加固路线 | [`docs/SECURITY.md`](./docs/SECURITY.md) |
| 部署实况：单元、端口、配置键、设备清单 | [`deploy/DEPLOY.md`](./deploy/DEPLOY.md)（最厚的一本账） |
| P4 接入契约（主题/报文/超时/反控） | 另一个仓：`Agent-Ops-P4-Terminal` 的 `docs/mqtt-contract.md` |
| P4 ↔ OpenClaw 桥接适配器本身 | [`devices/p4/README.md`](./devices/p4/README.md) |
| 指令源侧客户端（Windows Agent 反控设备） | [`win-agent/README.md`](./win-agent/README.md) |
| 企微接入教程（纯教程，非全量代码） | [`ai-agent-wecom/README.md`](./ai-agent-wecom/README.md) |
| 控制面（企微 ⇄ Claude Code） | 另一个仓：`Agent-Ops-Nexus` |

> 维护者注：本文件只索引**随仓发布**的文件。内部规划、交接台账与脱敏记录不放进本仓，
> 这里也不指向它们 —— 公开镜像里不该出现死链。

---

## 🚨 红线（本仓特有）

1. **公开仓三道闸，顺序固定**：① 我扫隐私/凭据 → ② **用户人工过目** → ③ 才推，
   **GitHub 与 Gitee 两个远端都要**。建仓**第一个文件永远是 `.gitignore`**。
2. 🔴 **从 Pi 侧同步任何文件前，先逐行看过再合，不许整文件覆盖。**
   **根因**：Pi 侧原件可能从来没打码，整文件覆盖会把明文凭据原样带回来、
   并顺手删掉本仓已经做过的订正。**这是结构性复发，不是偶发**。
3. **凭据一个都不进仓**：`.env`、`*.key`、`*.crt`、`passwd`、`*/certs/`（`devices/p4/certs/`）。
   `config/*.example` 只能是**骨架**（键名 + 注释，值全空或 `<REDACTED>`）。
   ⚠️ **轮换过密码也一样** —— 新密码同样不许进仓；仓里永远是 `<REDACTED>`。

   **已定的口径，别再重开**（用户 2026-10-31）：
   - `ai-agent-wecom/assets/c01~c04.jpg` 里的企微昵称「**曼波大王**」（编的）、头像、群名
     **可以展示**，不算隐私；EXIF 已是 0 项、单帧非 MPO，**不用裁也不用打码**。
   - 真实姓名 / userid / 邮箱 local part / 本机用户目录路径 这类**身份串**仍然要扫 ——
     token 扫描抓不到它们，它们"看起来只是个拼音或一串数字"，最容易被放过。
     ⚠️ **提交的作者身份也算**：`git config user.email` 会随每次提交一起公开，
     `.gitignore` 管不到它。**本仓已设成 noreply 邮箱**，别再改回私人邮箱。
4. **内部规划与交接文档不进公开仓**（导出时排除）。公开镜像里不该出现死链。
5. **`config/aclfile.example` 与 `docs/SECURITY.md` 里的 ACL 片段必须同源** ——
   一处改了，另一处**同一个提交里**改完。它们已经开始漂移过一次（见坑 1）。
6. **重要决策事前提问**（架构 / 选型 / 取舍 / 方案分叉）。用户明确说过不会嫌麻烦。

---

## 已踩过的坑（**只记本仓特有、且真花过时间的**）

1. 🚨 **ACL 少一行 = 「反复重连、没有明确报错」。**
   `user p4` 缺 `read hub/command/p4` + `write hub/command/p4/ack` 时，
   MQTT 3.1.1 下订阅被拒，mosquitto 默认**直接断连** ⇒ 现象是反复重连、日志里没有一句
   "权限不足"。**排查顺序：反复重连先查 ACL，别先查网络。**
   （2026-10-31 发现：部署侧有这两行，仓里的 `config/aclfile.example` 没有 ——
   照仓部署的人会撞上。）

2. 🚨 **`http_allow` 默认只含 `127.0.0.1` ⇒ 设备取数 403，而返回体为空。**
   设备只看状态码，所以**屏幕上只表现为"一直空白/取不到数据"**，
   从任何日志都看不出是权限问题。**新增设备的第一件事是把它的 IP 加进白名单。**

3. 🚨 **三套企微凭据（C3 / P4 / 小车）不可复用。**
   复用同一对 `BOT_ID/SECRET` 会让"这条消息该谁处理"变得不可预测；
   而且一个泄露就连带三台设备。`devices/{smalltv,p4,car}/bot.py` 各读自己那对。

4. 🎯 **两台设备的应答模型不同，是刻意的，别"统一"掉。**
   - P4：**同步等回执，5 s 超时**（开 app 基本秒开）。
   - 小车：**收到即回「已受理」**，动作结束再由车侧补一条 `done`（异步通知）——
     因为「露一手」≈ 转 3 圈 + 21 s 音乐，同步等必然超时。
   照抄适配器时最容易"顺手改成一致"，那样小车那边就永远回"暂无响应"。

5. 🚨 **`hub/command/#` 是 `pihub` 账号的特权，不是订阅约定。**
   `devctl.py` **只订 `hub/command/smalltv`**。写成"订阅 `hub/command/#`"会让人以为
   它也在消化 `hub/command/p4` / `hub/command/car` —— 实际不会。
   而**一旦真去订**，小车的 `{v,id,cmd}` 没有 `action` 字段 ⇒ `execute(None, None)`
   走 else 分支，往 `hub/command/smalltv/ack` 回一条「未知指令: None」，
   还顺带占掉 1.5 s 冷却 —— 看起来像"设备坏了"，其实是订错了主题。

6. **`p4_bot.py` / `car_bot.py` 在本机跑，用的是 `pihub` 账号**（1883 回环，全权限）。
   ACL 里的 `agent` 角色是给**跨机器的外部 Agent** 用的（8883 + 证书）。
   在本地机器人上套 `agent` 凭据会连不上 —— 它是给另一台机器的。

7. 🎯 **"文档说没有" ≠ "没有"；"手上的副本有" ≠ "部署有"。**
   本仓两次栽在这上面：
   - 旧版 SPEC 写着「反控 v1 不实现，别先用」，而 Pi 侧 **2026-10-28 就已经在用了**；
   - 以为同步齐了，其实 `p4_bot.py` / `p4_command.py` **压根没拉进来**（但 README 已经在讲它们）。
   ⇒ **判断"某能力有没有"，先去部署侧核，别只看文档或副本。**

8. **自述型数字（行数、单元数、服务数）会悄悄过期。**
   「单文件 383 行」实际 483；「4 个 unit」实际 6 个；「5 个服务」实际 7 个。
   ⇒ **改完文件顺手核一遍数字**，比事后被读者发现便宜。

9. **`per_listener_settings true` ⇒ 认证 / ACL 必须每个 listener 各写一遍**，不继承全局。
   这是 `config/mosquitto-pihub.conf` 里最容易漏的一处。

10. **systemd + paho：`loop_forever()` 不响应 SIGTERM** ⇒ `systemctl stop` 必然等到超时。
    `devices/p4/bridge.py` 用的是 `loop_start()` + 事件等待。**新写的常驻进程照这个来。**

11. 🚨 **paho 2.x 不捕获 `on_message` 里的异常**，同一个根因两种静默坏法：
    - `loop_start()`（三个机器人）：只有网络线程死，**进程还活着** ⇒ WS 还连着、
      心跳还在发，但再也收不到 MQTT 消息；设备机器人表现为"每条指令都等到超时"。
    - `loop_forever()`（devctl）：异常抛到 main ⇒ 进程退出 ⇒ systemd 拉起。
    典型触发：**合法 JSON 但不是对象**（`[]` / `123` / `"x"`），下一行 `.get()` 就炸。
    特别注意 `payload.get("extra") or {}` —— **数组是 truthy，`or {}` 兜不住**，
    `{"extra":[1]}` 会一路炸到 `extra.get("tid")`。
    ⇒ 边界层 `core/mqtt_guard.py` 包住所有回调；类型层显式 `isinstance(dict)`。

12. 🚨 **多进程共用一个 SQLite 库时，"全局 config 键"就是竞争资源。**
    三个机器人各写自己的 `wecom_chat_id` ⇒ 谁最后收到消息，谁改掉**告警**的推送目标。
    同群时看不出来（chatid 相同），分群就静默发错群 —— 而 `send_markdown` 的返回值
    **只看 websocket 发出去没有，不看企微 errcode**，所以连报错都没有。
    ⇒ 按进程/角色分键（`*_p4` / `*_car`），并且**别为了"整齐"再合并回去**。

13. 🚨 **socket 的 `timeout=` 不是"总耗时上限"，是"每一次读写"的上限。**
    `for raw in r` 是阻塞读：第 149 秒来一行，之后还能再阻塞 150 秒。
    ⇒ 要"总截止时间"就自己造一个（工作线程 + `Event.wait(deadline)`），
      到点发终结帧并**放掉资源/信号量**，别指望底层超时。

14. 🎯 **算"帧多大"要按序列化之后算，不是按原始字符算。**
    `"` → `\"`、`\` → `\\`（各 +1），控制字符 → `\u00XX`（+5）。
    按原始 UTF-8 切出来的"3500 字节预算"，实际发出去能到 7000 ⇒ 撞硬上限被丢弃。
    敏感点是 `devices/p4/bridge.py` 的 `split_deltas` / `_esc_len`。

15. 🚨 **自检脚本本身会污染被测系统。**
    `acceptance_s9.sh` 从 Pi 自己的 wlan0 IP 发 GET，源地址就是 Pi 的 WiFi IP
    （**不是回环**）—— 被动学习把它当成一台新设备，把 `smalltv_ip` 改写成 Pi 自己，
    于是所有控制指令打回本机。**"跑个检查"就能把线上弄坏。**
    ⇒ 学习逻辑里必须排除"本机地址"（`_local_ipv4_set()` + 比对 `request.host`），
      自检脚本也尽量打**不参与学习**的端点（`/api/health`）。

---

## 怎么干活

- **本仓没有自动化测试。** 能跑的只有：
  ```bash
  bash -n acceptance_s9.sh                 # shell 语法
  python -I -W error::SyntaxWarning -c "import ast,glob;[ast.parse(open(f,encoding='utf-8').read(),f) for f in glob.glob('core/*.py')+glob.glob('devices/*/*.py')]"
  python -X utf8 devices/car/command.py     # 指令表自测（唯一带自测样例的；
                                            # 其余文件的 __main__ 都是服务入口，别乱跑。
                                            # devices/p4/command.py / core/mqtt_guard.py 没有 __main__）
  ```
  ⚠️ 别用 `-I` 跑带中文输出的脚本 —— `-I` 隐含 `-E`，会忽略 `PYTHONIOENCODING`，
  本机 GBK 控制台下全是乱码。**要中文输出用 `-X utf8`。**
- **`acceptance_s9.sh` 只能在 Pi 上跑**（它查 systemd / ss / 真实设备可达性）。
- **改 Python 之后**：`core/` 与 `devices/` 是**在 Pi 上跑的**，本机只做静态检查；
  真正的验收永远是"在 Pi 上重启服务 + 看日志"。
- **改文档之后**：核一遍**同类数字**（见坑 8）和**跨文件引用**（ACL 片段、§ 编号、行号）。
  ⚠️ 写 `file.py:123` 这种行号引用前，**先 grep 确认那行到底是什么** ——
  今天就把 `CMD_TOPIC` 的 40-41 写成了 44-45（凭印象推的），事后才核出来。
- **改 `.md` 用 Write/Edit 就行**（`.gitattributes` 是 `* text=auto eol=lf`，git 会归一化）；
  但**用 Python 改文件要按字节读写**，否则 `Path.write_text` 在 Windows 上会写出 CRLF，
  让 `git diff` 从"改了 20 行"变成"整文件都变了"。

---

## 留痕分工（本仓）

| 写在哪 | 放什么 | 不放什么 |
|---|---|---|
| **`CLAUDE.md`**（本文件） | 索引 + **本仓特有**的红线/坑 | ❌ 通用判据（在别的项目）、❌ 项目细节 |
| `deploy/` | 部署实况台账（单元、端口、配置键、设备清单） | ❌ 真实凭据/IP |
| `docs/` | 设备接入契约、交接与自验清单 | ❌ 真实凭据/IP |
| `README.md` | 对外门面：是什么、怎么用、边界在哪 | ❌ 内部权衡过程 |
| 内部规划 / 交接 | **不在本仓**（导出时排除） | — |

---

## 当前状态

**内容已与 Pi 实机部署对齐**（三台设备：C3 小电视 / P4 面板 / 曼波小车），
剩下的是发布流程本身（建公开仓、三个仓互加索引）。
进度与待办以内部交接文档为准，不在本仓。