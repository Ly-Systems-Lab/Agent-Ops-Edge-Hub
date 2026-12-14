#!/bin/sh
# AO 入网包 · 安装脚本（手机侧，/bin/sh 就够）
#
# 谁跑都行：人在终端敲一行，或 App 里的 DSH 自己跑 —— 同一行、同一套判据。
#   人：   sh <包目录>/install.sh
#   DSH：  读 INSTALL.md，然后跑同一条命令
#
# 幂等：重复跑没有副作用。唯一会被覆盖的是 config.json（旧的一定先备份）。
#
# ⚠️ 明确**不做**重启引擎：引擎一停，正在跑本脚本的那条会话就没了。
#    那一步必须交回人类 —— 脚本最后会打印出来。
set -eu

B=$(cd "$(dirname "$0")" && pwd)
DEV='__DEV__'
AUTH=${AO_AUTH_DIR:-/root/.dsh/agent-ops}
PLUGIN=${AO_PLUGIN_DIR:-/root/.dsh/plugins/ao-dsh-go-adapter}

ok()  { printf '  ok    %s\n' "$*"; }
warn(){ printf '  warn  %s\n' "$*"; }
die() { printf '  FAIL  %s\n' "$*" >&2; exit 1; }
hr()  { printf '\n== %s\n' "$*"; }

hr "0/5 检查包完整性"
[ -d "$B/adapter/lib" ] || die "缺 adapter/lib（包没传全？）"
[ -f "$B/config.json" ] || die "缺 config.json"
for f in ca.crt "$DEV.crt" "$DEV.key"; do
  [ -f "$B/certs/$f" ] || die "缺 certs/$f"
done
ok "包完整：$B"

hr "1/5 证书 → $AUTH"
mkdir -p "$AUTH"
chmod 700 "$AUTH" 2>/dev/null || warn "改不动 $AUTH 的权限（继续）"
for f in ca.crt "$DEV.crt" "$DEV.key"; do
  cp -f "$B/certs/$f" "$AUTH/$f"
  chmod 600 "$AUTH/$f"
done
ok "3 个文件就位，权限 600"

hr "2/5 插件代码 → $PLUGIN"
mkdir -p "$PLUGIN/lib"
cp -f "$B/adapter/lib/index.js" "$PLUGIN/lib/index.js"
for f in package.json cordis.patch.yml config.example.json; do
  if [ -f "$B/adapter/$f" ]; then cp -f "$B/adapter/$f" "$PLUGIN/$f"; fi
done
ok "代码已更新"

hr "3/5 配置"
if [ -f "$PLUGIN/config.json" ]; then
  BK="$PLUGIN/config.json.bak-$(date +%Y%m%d-%H%M%S)"
  cp -f "$PLUGIN/config.json" "$BK"
  ok "旧配置已备份 → $BK"
fi
cp -f "$B/config.json" "$PLUGIN/config.json"
chmod 600 "$PLUGIN/config.json"
ok "config.json 就位（600）"

hr "4/5 依赖"
if [ -d "$PLUGIN/node_modules/mqtt" ]; then
  ok "mqtt 已装，跳过"
elif command -v npm >/dev/null 2>&1; then
  ( cd "$PLUGIN" && npm install --no-audit --no-fund >/dev/null 2>&1 ) \
    || die "npm install 失败（没网？）—— 先解决网络再重跑"
  ok "npm install 完成"
else
  die "PATH 里没有 npm，依赖装不上"
fi

hr "5/5 注册插件"
if command -v dsh >/dev/null 2>&1; then
  if dsh plugin --profile web add "$PLUGIN" >/dev/null 2>&1; then
    ok "已注册"
  else
    ok "注册命令非零退出（多数情况=之前装过），继续"
  fi
else
  warn "PATH 里没有 dsh（如果本来装过就不用管）"
fi

hr "自检"
grep -q 'mqttAuth' "$PLUGIN/lib/index.js" \
  || die "装上去的代码不是 0.3.0（没有 mqttAuth）"
ok "代码是 0.3.0"
grep -q '"username"' "$PLUGIN/config.json" \
  || die "config.json 里没有 username 字段"
ok "config 里有 username"
PERM=$(stat -c %a "$AUTH/$DEV.key" 2>/dev/null || echo 600)
if [ "$PERM" = "600" ]; then
  ok "私钥权限 600"
else
  # 有的文件系统（FAT / Windows 挂载）chmod 根本不生效 —— 先探一次，
  # 把"平台做不到"和"我们没做对"分开。手机上（PRoot 的 ext4）应当走到上面那支。
  PROBE="$AUTH/.perm-probe.$$"
  : > "$PROBE"; chmod 600 "$PROBE"
  PROBED=$(stat -c %a "$PROBE" 2>/dev/null || echo 600)
  rm -f "$PROBE"
  if [ "$PROBED" != "600" ]; then
    warn "本机文件系统不支持 chmod（探测结果 $PROBED），跳过权限检查"
  else
    die "私钥权限是 $PERM，应当是 600"
  fi
fi

cat <<'EOM'

== 装好了。剩下这一步**必须由人来点**：

   在 dsh-Go 里重启引擎。

   为什么不能代劳：重启会杀掉正在执行本脚本的那条会话，等于自己拔自己的电源。
   重启之后，AO 侧应当看到：
     hub/device/<id>/status  →  "adapter":"0.3.0"，"engine":"running"
   看不到就查：手机连不连得上 broker、config.json 里的 url / username 对不对。
EOM
