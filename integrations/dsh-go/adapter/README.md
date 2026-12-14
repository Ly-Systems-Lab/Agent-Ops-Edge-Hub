# @agent-ops/dsh-go-adapter

AO 远端 Agent 端点适配层（手机侧，跑在 dsh-Go 引擎里）。

> **状态：0.3.0 已真机 + 真 Pi 实测**（2026-12-14；0.3.0 相对 0.2.0 只多了可选的
> broker 用户名/口令，其余一字未改）。真机实测环境：dsh-Go 1.9.0 / DSH 0.3.0-rc.1 /
> Node 24.22.3；`status` / `ask` / `stop` 端到端通过，失败路径见
> [`../docs/SPIKE.md`](../docs/SPIKE.md)。
> 后台 + 锁屏 **12 h 已实测**（插电、未进 Doze）；**mTLS 真机已通过**（每设备客户端证书）；
> **不插电 / Doze / OEM 冻结**属平台侧，不在承诺内。
> **连真 Pi 8883**（证书 + 用户名 + 口令）：`status` → `done`、`ask` → `done`（3.18 s）、
> retained status `adapter:"0.3.0"`，入网包流程见 [`../enroll/`](../enroll/README.md)。

## 安装

```sh
mkdir -p /root/.dsh/plugins
cd /root/.dsh/plugins/ao-dsh-go-adapter
npm install
cp config.example.json config.json
# 编辑 config.json：broker / 证书 / device_id
dsh plugin --profile web add /root/.dsh/plugins/ao-dsh-go-adapter
```

完整步骤见 [`../docs/INSTALL.md`](../docs/INSTALL.md)。

## 配置

`config.example.json` → `config.json`。`config.json` 已被 `.gitignore` 挡住，**不要提交**。

- `broker.url`：`mqtts://...:8883`
- `broker.ca/cert/key`：证书路径（建议 `/root/.dsh/agent-ops/`，600）
- `broker.username` / `broker.password`：**可选**。不填就只送客户端证书（本地 aedes / 纯 mTLS broker）。
  真 Edge-Hub 的 8883 是 `allow_anonymous false` + `password_file` + `use_identity_as_username false`
  ⇒ 必须填，用户名要和 `mosquitto_passwd` 建的那个一致。空串视同没填。
  ⚠️ 填了口令之后 `config.json` 里就有明文口令：`chmod 600 config.json`。
- `device_id`：`phone-01` 这类可读名
- `topics`：默认按 `device_id` 推导，可覆盖

## 测试

```sh
npm test
```

8 项，全部离线：清单结构、`mqttAuth()` 的四条规约（不填 / 只填用户名 / 只填口令 / 空串）、
以及「代码里的 VERSION == package.json」这道防漂移。

连 broker 的验证不在这里，是本地 spike 脚本（见 [`../docs/SPIKE.md`](../docs/SPIKE.md)
「认证路径」一节）。

## 设计

见 [`../docs/DESIGN.md`](../docs/DESIGN.md)。
