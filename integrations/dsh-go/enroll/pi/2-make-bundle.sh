#!/usr/bin/env bash
# AO 入网包 · 第 2 步（在 Pi 上跑）：打包
#
#   sudo bash 2-make-bundle.sh --dev phone-01 --url mqtts://192.168.1.50:8883
#
# 输入：
#   $CERTS_DIR/ca.crt  $CERTS_DIR/<dev>.crt  $CERTS_DIR/<dev>.key   （第 1 步产物）
#   $STAGE/<dev>.pass                                               （第 1 步产物）
#   <repo>/integrations/dsh-go/adapter/                             （插件源码，0.3.0）
#
# 输出 $OUT/（默认 ./out/enroll-<dev>/）：
#   README.md  INSTALL.md  install.sh  adapter/  certs/  config.json  SHA256SUMS
#
# ⚠️ 产物里有私钥和明文口令 ⇒ 已被 .gitignore 挡、权限收到 600；
#    传完手机就删（脚本最后会提醒，并给出删法）。
set -euo pipefail

DEV=phone-01
URL=""
USER_NAME=""
CERTS_DIR=/etc/mosquitto/certs
HERE=$(cd "$(dirname "$0")" && pwd)
STAGE=$HERE/out
REPO=$(cd "$HERE/../../../.." && pwd)
ADAPTER=$REPO/integrations/dsh-go/adapter
TPL=$HERE/../templates
OUT=""

while [ $# -gt 0 ]; do
  case "$1" in
    --dev)  DEV=$2; shift 2 ;;
    --url)  URL=$2; shift 2 ;;
    --user) USER_NAME=$2; shift 2 ;;
    --certs-dir) CERTS_DIR=$2; shift 2 ;;
    --stage) STAGE=$2; shift 2 ;;
    --out)  OUT=$2; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

[ -n "$URL" ] || { echo "必须给 --url mqtts://<host>:8883" >&2; exit 2; }
[ -n "$USER_NAME" ] || USER_NAME=$DEV
OUT=${OUT:-$HERE/out/enroll-$DEV}

for f in ca.crt "$DEV.crt" "$DEV.key"; do
  [ -f "$CERTS_DIR/$f" ] || { echo "缺 $CERTS_DIR/$f（先跑 1-make-certs.sh）" >&2; exit 1; }
done
[ -f "$STAGE/$DEV.pass" ] || { echo "缺口令 $STAGE/$DEV.pass（先跑 1-make-certs.sh）" >&2; exit 1; }
[ -d "$ADAPTER/lib" ] || { echo "找不到插件源码：$ADAPTER" >&2; exit 1; }

PASS=$(cat "$STAGE/$DEV.pass")
case "$PASS" in
  *'"'*|*\\*) echo "口令里有引号或反斜杠，会破坏 config.json —— 换一个（或删掉 $STAGE/$DEV.pass 让第 1 步重新生成）" >&2; exit 1 ;;
esac
say() { printf '  %s\n' "$*"; }

rm -rf "$OUT"
mkdir -p "$OUT/certs" "$OUT/adapter/lib"
umask 077

# ---- 插件源码（不带 node_modules / 不带 config.json）----
cp -f "$ADAPTER"/lib/*.js "$OUT/adapter/lib/"
for f in package.json cordis.patch.yml config.example.json; do
  [ -f "$ADAPTER/$f" ] && cp -f "$ADAPTER/$f" "$OUT/adapter/$f"
done
say "插件源码 $(grep -o "VERSION = '[^']*'" "$OUT/adapter/lib/index.js" | head -1)"

# ---- 证书 ----
for f in ca.crt "$DEV.crt" "$DEV.key"; do
  cp -f "$CERTS_DIR/$f" "$OUT/certs/$f"
  chmod 600 "$OUT/certs/$f"
done
say "证书 3 个（600）"

# ---- config.json（路径是**手机侧**的落点，不是 Pi 上的）----
AUTH=/root/.dsh/agent-ops
cat > "$OUT/config.json" <<EOF
{
  "device_id": "$DEV",
  "broker": {
    "url": "$URL",
    "ca": "$AUTH/ca.crt",
    "cert": "$AUTH/$DEV.crt",
    "key": "$AUTH/$DEV.key",
    "rejectUnauthorized": true,
    "username": "$USER_NAME",
    "password": "$PASS"
  },
  "topics": {
    "command": "hub/command/$DEV",
    "ack": "hub/command/$DEV/ack",
    "status": "hub/device/$DEV/status"
  },
  "limits": {
    "max_prompt_bytes": 16384,
    "max_result_bytes": 32768,
    "max_runtime_ms": 300000,
    "ack_dedup_ms": 600000
  }
}
EOF
chmod 600 "$OUT/config.json"
say "config.json（600）"

# ---- 模板（只替换设备名）----
for f in README.md INSTALL.md install.sh; do
  sed "s/__DEV__/$DEV/g" "$TPL/$f" > "$OUT/$f"
done
chmod 755 "$OUT/install.sh"
say "INSTALL.md / README.md / install.sh"

# ---- 校验和（传完手机可比一次）----
( cd "$OUT" && find . -type f ! -name SHA256SUMS -print0 | sort -z \
    | xargs -0 sha256sum > SHA256SUMS )
say "SHA256SUMS"

cat <<EOF

== 打包完成：$OUT
   体积 $(du -sh "$OUT" | cut -f1)

== 把这个文件夹弄到手机上（方式随意：USB / 微信 / 文件管理器 / 局域网 / 让 Pi 上的 Agent 代传）

  整目录拷过去即可，不限路径；记住手机上的实际位置。

== 然后在 App 的聊天窗里对 DSH 说

  读 <手机上的实际路径>/INSTALL.md，按它把 AO 入网包装上。

== 传完记得删 Pi 上的中间产物（含口令与私钥副本）

  rm -rf "$OUT" "$STAGE/$DEV.pass"

  ⚠️ $CERTS_DIR 里那份是 broker 自己的，别删。
EOF
