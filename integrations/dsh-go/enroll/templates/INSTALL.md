# AO 入网包 · 安装说明（给 DSH 执行）

这个目录是一台 **AO 端点**（AO 总线上的一台设备）的入网包：证书、填好的配置、
以及要装进 dsh-Go 引擎的插件代码。你要做的只有一件事 —— **把它装上，并自证装对了**。

设备名：`__DEV__`　插件目录：`/root/.dsh/plugins/ao-dsh-go-adapter`

---

## 0. 先确认你手里有执行能力

这条命令要用 shell。如果你现在**没有** bash / shell 工具（例如这条会话只挂了手机
MCP 那一组），**立刻停下**，原样告诉人类：

> 这条会话没有 shell 工具，我装不了。请在 App 的聊天窗口里再说一次这句话。

不要改用 `android_shell` 之类的东西硬凑 —— 那是 Android 的 `sh`，看不见
`/root`，装了也没用。

---

## 1. 装（一条命令）

```sh
sh <本目录>/install.sh
```

把 `<本目录>` 换成你实际看到的路径（例如 `sh /sdcard/enroll-__DEV__/install.sh`）。
退出码 0 = 成功。

---

## 2. 自证（三条，自己跑，别猜）

```sh
grep -c mqttAuth /root/.dsh/plugins/ao-dsh-go-adapter/lib/index.js    # 期望 ≥1
stat -c %a /root/.dsh/agent-ops/__DEV__.key                          # 期望 600
grep -c '"username"' /root/.dsh/plugins/ao-dsh-go-adapter/config.json # 期望 1
```

三条都对，才算装好。任何一条不对，**不要报告成功**，把原始输出贴出来。

---

## 3. 你做不到的那一步（必须交回人类）

**重启引擎。** 你能跑命令之后也不要做这件事：引擎一停，你这条会话就没了
（自己拔自己的电源），而且重启后你也没有机会再汇报结果。

所以在汇报里明确请人类去点，并告诉他重启后看什么：

> AO 侧应当看到 `hub/device/__DEV__/status` 里 `"adapter":"0.3.0"`、`"engine":"running"`。

---

## 红线（这几条比装成功更重要）

1. **不要** `cat` / `head` / `base64` / 打印 `certs/` 下的私钥，也不要贴出
   `config.json` 里的 `password`。这些内容一旦进了对话记录，就等于泄漏。
   要看文件在不在，用 `ls -l`；要看配置对不对，用 `grep -c` 数条目，不要打印全文。
2. **不要**把包里的任何文件传到网络上（包括"帮我看看这个证书"这类操作）。
3. **不要**改 `config.json` 里的 `url` / `username` / `device_id` —— 那是 AO 侧
   按这台设备配好的，改了就接不上。
4. **不要** `npm install` 别的包；包里唯一需要的依赖是 `mqtt`，`install.sh` 自己会装。
5. 包里带的是**这一台设备**的凭据。不要复制给别的设备，也不要留在公共目录。

---

## 失败对照

| 现象 | 含义 | 你该做什么 |
|---|---|---|
| `缺 certs/xxx` | 包没传全 | 让人类重新传一次整个目录 |
| `npm install 失败` | 没网 / npm 源不通 | 停下来告诉人类；不要换镜像源自己试 |
| `code 不是 0.3.0` | 包里带的不是新代码 | 停下来，让人类重新打包 |
| `注册命令非零退出` | 多半是之前已注册过 | **不用管**，继续（`install.sh` 已按这个处理） |
| 一切正常但重启后 AO 侧仍离线 | broker 地址 / 口令 / 证书三者之一不对 | 让人类核对：`config.json` 的 `url` 能不能通则先 ping，`username` 是否和 Pi 上 `mosquitto_passwd` 建的一致（不要贴口令） |

---

## 汇报格式（请照这个写给人类）

```
装好了 / 没装好
自证：mqttAuth=…  key权限=…  username=…
需要你做的：在 dsh-Go 里重启引擎
```
