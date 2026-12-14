# 入网包（enroll）

把「一台手机接进 AO」这件事压成 **一个文件夹 + 一句话**，而且那句话是说给
**手机上的 DSH** 的，不是给用户敲的。

```
Pi：生成凭证 → 打包          用户：传文件 + 对 DSH 说一句 → 人重启引擎 → AO 验收
```

## 为什么不是「设置窗口」

用户不会开终端填 `config.json`，但**证书是文件** —— 任何窗口都省不掉「把文件放进手机」
这一步。既然文件一定要拷，就把 `config.json` 一起拷进同一个文件夹：零打字、零错配。

而「让 DSH 自己装」为什么不靠 App 内的设置页：**dsh-Go 的插件面板 API 我们只用过
`text` 节点**，有没有输入控件未验证；装插件本身也还是终端命令。与其等上游，不如把
安装动作做成**一条 agent 能读懂的说明 + 一个幂等脚本**。

## 实测出来的三条硬边界（2026-12-14，真机）

| 事实 | 影响 |
|---|---|
| **App 聊天窗口的 DSH** 有 bash + write/edit/apply_patch（`pwd`=`/root/workspace`） | ✅ 「让 DSH 自己装」成立 |
| **AO 通过适配层建的会话**只有手机 MCP 工具，**开了「完全权限」也没有** | ❌ AO 远程代装走不通 —— 必须人在 App 里说那句话 |
| 重启引擎会杀掉正在执行安装的那条会话 | ⚠️ **最后一步永远留给人** |

## 目录

```
enroll/
├── pi/1-make-certs.sh      Pi 上：CA + broker 证书 + 客户端证书 + 口令 + ACL 段
├── pi/2-make-bundle.sh     Pi 上：打包成 out/enroll-<dev>/
├── pi/smoke-test-install.sh  本机自测 install.sh 的逻辑（不需要手机）
└── templates/              进包的三份文本（__DEV__ 由打包脚本替换）
    ├── README.md           给人看的
    ├── INSTALL.md          给 agent 看的（含红线与验收判据）
    └── install.sh          幂等安装
```

`out/` 是产物目录：**含私钥与明文口令**，已被 `.gitignore` 挡。

## Pi 侧（两条命令 —— 这是 Pi 侧的事）

Windows 只提供模板与脚本；**证书与打包都在 Pi 上做**。人可以自己敲，也可以直接把
这两步交给 Pi 上的 Agent（2026-12-14 实测就是由 Pi 侧 Agent 完成的）。

```sh
cd integrations/dsh-go/enroll
sudo bash pi/1-make-certs.sh --dev phone-01 --host <broker 的 LAN IP>
sudo bash pi/2-make-bundle.sh --dev phone-01 --url mqtts://<broker 的 LAN IP>:8883
```

- 第 1 步**幂等**：已有的 CA / 证书 / 账号一律复用，不会覆盖。
- 第 1 步**不 reload mosquitto** —— 打印出核对命令，人看一眼再执行。
- 口令自动生成，存在 `pi/out/<dev>.pass`（600）。
- 两个脚本都**不依赖 adb**（adb 只曾经是手机传输方式之一，不是入网包的依赖）。

## 手机侧

**怎么把 `pi/out/enroll-<dev>/` 整个文件夹弄到手机上，随意**（USB / 微信 / 文件管理器 /
局域网 / 让 Pi 上的 Agent 代传都行）。不限路径、不要求 adb；记住放的位置即可。

然后在 **dsh-Go 的 App 聊天窗口**里对 DSH 说一句：

> 读 `<手机上的路径>/INSTALL.md`，按它把 AO 入网包装上。

装完把手机上那个目录删掉（包里有私钥与明文口令）。

## 验收

三条 agent 侧自证（`install.sh` 自己会跑，`INSTALL.md` 要求它贴出来）：

1. `grep -c mqttAuth lib/index.js` ≥ 1 → 装上的是 0.3.0
2. `stat -c %a /root/.dsh/agent-ops/<dev>.key` = 600
3. `config.json` 里有 `username`

AO 侧验收（人重启引擎之后，在 **Pi 上**走本机 1883 明文 listener 看）：

```sh
# retained 状态：期望 "adapter":"0.3.0"、"engine":"running"
mosquitto_sub -h 127.0.0.1 -p 1883 -t 'hub/device/<dev>/status' -C 1 -W 5 -v

# status 往返：期望 3 s 内回 ack，stage=done
mosquitto_sub -h 127.0.0.1 -p 1883 -t 'hub/command/<dev>/ack' -C 1 -W 8 -v &
mosquitto_pub -h 127.0.0.1 -p 1883 -t hub/command/<dev> -m '{"v":1,"id":"t1","cmd":"status"}'
```

## 实测（2026-12-14 20:2x–20:37，真 Pi + 真机）

- 手机手动拷入 `/sdcard/MQTT/enroll-phone-01`（用户自建目录），App 聊天窗口一句
  「读 …/INSTALL.md，按它把 AO 入网包装上」→ DSH 装完，自检原始输出 **2 / 600 / 1**；
  旧配置备份 `config.json.bak-20261214-202458`；**它没有打印私钥与口令**。
- 人重启引擎后，引擎日志：`[ao-adapter] broker 认证：客户端证书 + 用户名 phone-01 + 口令`
  → `已连 mqtts://<Pi>:8883，订阅 hub/command/phone-01`，状态条 `AO: 在线`。
- Pi 侧 mosquitto 日志：`New client connected from <手机 IP> as ao-phone-01 (p2, c1, k60, u'phone-01')`。
- AO 侧验收：retained status `adapter:"0.3.0"`、`engine:"running"`；`status` 回 ack `done`
  （带同样状态对象）；`ask` 「请只回复四个字：真机在线」→ **3.18 s** `done`，`result.text` = `真机在线`。
- 手机上的入网包目录已删除；Pi 侧 `pi/out/` 已清空。

## 没做到的

- ACL 只写了三个主题（命令 / 回执 / 状态）。mosquitto 被 ACL 拒时**仍回
  SUBACK granted**，只在投递时静默丢弃 —— 所以「连上了但收不到」要按 ACL 查。
- 证书轮换 / 吊销没有做：过期就重跑第 1 步（同名文件存在会复用，需先删）。
- `1-make-certs.sh` 对已存在的 broker 证书直接复用；换了 `--host` 得先手动删旧文件。
- 只在**一台**真机 + 一台真 Pi 上跑过一轮；多设备并发 / 批量入网未验证。
