# 安装 · dsh-go 适配层（手机侧）

> 目标：把 `adapter/` 装进 dsh-Go 的本机引擎，让它连上 AO broker。
> **状态：0.3.0 已真机 + 真 Pi 实测**（2026-12-14，dsh-Go 1.9.0 / DSH 0.3.0-rc.1 / Node 24.22.3）。
> 更省事的路子是入网包 [`../enroll/README.md`](../enroll/README.md)：Pi 侧建凭证 + 打包，
> 手机 App 里让 DSH 自己装。本文是手工安装 / 排障用。

---

## 0. 前置

- Android 手机，已装 dsh-Go，**本机引擎已启动**；
- 手机能打开 App 的「终端」（本机环境里的 shell）；
- 一个能用的模型（`ask` 阶段要真跑一轮）；
- AO broker 的地址 + CA + 客户端证书 / 私钥；
- 手机能访问 broker（同 LAN，或 VPN / 公网 8883）。

> 只连远程主机、不跑本机引擎的手机，用不了这个适配层 —— 它跑在**本机引擎**里。

---

## 1. 把 `adapter/` 放进手机

**方式 A：手机终端里拉**（如果手机能访问你的仓）

```sh
mkdir -p /root/.dsh/plugins
# git clone / scp / curl 任选，最终目录名建议 ao-dsh-go-adapter
```

**方式 B：从电脑推**

```sh
adb push integrations/dsh-go/adapter /sdcard/Download/ao-dsh-go-adapter
```

然后在手机终端：

```sh
mkdir -p /root/.dsh/plugins
cp -r /sdcard/Download/ao-dsh-go-adapter /root/.dsh/plugins/
```

> `/root/.dsh/plugins/` 是**实测可用**的位置（dsh-Go 1.9.0 上 `dsh-go/` 目录默认是空的，需自己 `mkdir -p`）；「重置引擎」时默认保留。

---

## 2. 装依赖

```sh
cd /root/.dsh/plugins/ao-dsh-go-adapter
npm install
```

`mqtt` 是唯一运行时依赖。没有 `npm install` 时，插件会报“缺依赖”，不会连 broker。

---

## 3. 放证书

```sh
mkdir -p /root/.dsh/agent-ops
chmod 700 /root/.dsh/agent-ops
# 把 ca.crt / phone-01.crt / phone-01.key 放进去
chmod 600 /root/.dsh/agent-ops/*
```

> 证书不要放进插件目录，也不要提交到仓里。
>
> ✅ 这条路径已在真机验证（2026-12-14）：证书放这里、配置指向它们，broker 侧能看到
> `AUTH <clientId> CN=phone-01`；证书缺失或不受信时握手就断，不会进到 MQTT 层。

---

## 4. 写配置

```sh
cd /root/.dsh/plugins/ao-dsh-go-adapter
cp config.example.json config.json
vi config.json
```

至少改三处：

- `device_id`：`phone-01`（和 ACL 角色一致）；
- `broker.url`：`mqtts://<broker>:8883`；
- `broker.ca/cert/key`：上一步的路径。

如果 broker 是 Edge-Hub 的 8883（`allow_anonymous false` + `password_file`
+ `use_identity_as_username false`），**还要填两处**，否则会在 CONNACK 阶段被拒
（表现是 `mqtt error: Connection refused: Not authorized`，状态条一直「AO: 离线」）：

```sh
# Pi 上建账号（用户名 = device_id = ACL 里的 user，三者要一致）
sudo mosquitto_passwd /etc/mosquitto/passwd phone-01
sudo systemctl reload mosquitto
```

```json
"broker": { "username": "phone-01", "password": "<刚输的口令>" }
```

> `username` / `password` 是 0.3.0 新增的可选字段；**不填 = 0.2.0 的行为**（只送证书）。
> 填了口令之后 `config.json` 里就是明文口令 ⇒ `chmod 600 config.json`。
>
> ✅ 2026-12-14 20:2x 已在**真 Pi 8883 + 真机**上通过（证书 + 用户名/口令）：
> `status` → `done`、`ask` → `done`（3.18 s）；入网包流程见 [`../enroll/`](../enroll/README.md)，
> 明细见 [`SPIKE.md`](./SPIKE.md) 的「真 Pi 8883 + 入网包闭环」一节。

`config.json` 已被 `.gitignore` 挡住。

---

## 5. 装插件

```sh
dsh plugin --profile web add /root/.dsh/plugins/ao-dsh-go-adapter
```

- 装的是**指向这个目录的链接**；目录要留着。
- 改 `package.json` 的 `dshGo` 会自动重读；改 `lib/` 代码要重启引擎。

---

## 6. 重启引擎

在 dsh-Go 的「引擎」页重启本机引擎。
重启后，输入框上方应出现 **AO 状态条**（`AO: 在线` / `AO: 离线` / `AO: 未配置`）。

---

## 7. 验收

在 Pi（或任何能连 broker 的机器）上：

```bash
mosquitto_sub -h <broker> -p 8883 --cafile ca.crt --cert agent.crt --key agent.key \
  -q 1 -t 'hub/device/phone-01/status' -v
```

应看到 retained 的 `online:true`。

```bash
mosquitto_pub -h <broker> -p 8883 --cafile ca.crt --cert agent.crt --key agent.key \
  -q 1 -t hub/command/phone-01 -m '{"v":1,"id":"t1","cmd":"status"}'

mosquitto_sub -h <broker> -p 8883 --cafile ca.crt --cert agent.crt --key agent.key \
  -q 1 -t 'hub/command/phone-01/ack' -v
```

**判据**：收到 `{"id":"t1","cmd":"status","ok":true,"stage":"done",...}`。

---

## 8. 卸载

```sh
dsh plugin --profile web remove @agent-ops/dsh-go-adapter
rm -rf /root/.dsh/plugins/ao-dsh-go-adapter
```

证书和 `config.json` 按需保留。

---

## 9. 排障

| 现象 | 先查 |
|---|---|
| 状态条显示 `AO: 未配置` | `config.json` 是否存在、JSON 是否合法 |
| 状态条显示 `AO: 缺依赖` | 在插件目录里跑 `npm install` |
| 状态条一直 `AO: 离线` | broker 地址 / 端口 / 证书 / 手机网络 |
| 连上但收不到命令 | ACL 是否给了 `topic read hub/command/phone-01` |
| 收到 `adapter_incompatible` | dsh-Go / DSH 版本不在兼容矩阵里 |
| 收到 `not_implemented` | v0.1 骨架的正常行为；`ask`/`stop` 待 Day 2 |

> ⚠️ **不承诺永远在线**：App 没开、被系统冻结、断网时不可达。AO 侧按 `status.ts` 判断新鲜度。
