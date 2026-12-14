#!/usr/bin/env bash
# AO 入网包 · 第 1 步（在 Pi 上跑）：建凭证
#
#   sudo bash 1-make-certs.sh --dev phone-01 --host 192.168.1.50
#
# 产出（幂等：已存在就复用，不会覆盖）：
#   $CERTS_DIR/ca.crt  ca.key                    自签 CA
#   $CERTS_DIR/broker.crt  broker.key            broker 的服务端证书（SAN 带 --host）
#   $CERTS_DIR/<dev>.crt   <dev>.key             这台手机的客户端证书（CN=<dev>）
#   /etc/mosquitto/passwd                        + <dev> 账号（口令随机生成或 --pass 指定）
#   /etc/mosquitto/aclfile                       + <dev> 的 ACL 段（只碰自己的三个主题）
#   $STAGE/<dev>.pass                            口令存一份（600），给第 2 步打包用
#
# ⚠️ 这个脚本**不会** reload mosquitto —— 最后一步留给人看一眼再执行（会打印命令）。
set -euo pipefail

DEV=phone-01
HOST=""
PASS=""
CERTS_DIR=/etc/mosquitto/certs
PASSWD_FILE=/etc/mosquitto/passwd
ACL_FILE=/etc/mosquitto/aclfile
STAGE=$(cd "$(dirname "$0")" && pwd)/out

while [ $# -gt 0 ]; do
  case "$1" in
    --dev)  DEV=$2; shift 2 ;;
    --host) HOST=$2; shift 2 ;;
    --pass) PASS=$2; shift 2 ;;
    --certs-dir) CERTS_DIR=$2; shift 2 ;;
    --stage) STAGE=$2; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

[ -n "$HOST" ] || { echo "必须给 --host <broker 的 IP 或域名>" >&2; exit 2; }
command -v openssl >/dev/null || { echo "缺 openssl" >&2; exit 1; }
command -v mosquitto_passwd >/dev/null || { echo "缺 mosquitto_passwd" >&2; exit 1; }
[ "$(id -u)" = "0" ] || echo "⚠️ 不是 root：写 /etc/mosquitto 可能失败"

mkdir -p "$CERTS_DIR" "$STAGE"
chmod 700 "$CERTS_DIR"
umask 077

say() { printf '  %s\n' "$*"; }
hr()  { printf '\n== %s\n' "$*"; }

# ---- SAN：--host 是 IP 就写 IP，否则写 DNS ----
if printf '%s' "$HOST" | grep -Eq '^[0-9]+(\.[0-9]+){3}$'; then
  SAN="IP:$HOST"
else
  SAN="DNS:$HOST"
fi

hr "1/5 CA（已存在就复用）"
if [ -f "$CERTS_DIR/ca.crt" ]; then
  say "复用 $CERTS_DIR/ca.crt"
else
  openssl genrsa -out "$CERTS_DIR/ca.key" 2048 >/dev/null 2>&1
  openssl req -x509 -new -key "$CERTS_DIR/ca.key" -sha256 -days 3650 \
    -subj "/CN=AO-Edge-Hub-CA" -out "$CERTS_DIR/ca.crt"
  say "新建 CA（10 年）"
fi

hr "2/5 broker 服务端证书（已存在就复用）"
if [ -f "$CERTS_DIR/broker.crt" ]; then
  say "复用 $CERTS_DIR/broker.crt（若换了 --host，请先删掉再跑）"
else
  openssl genrsa -out "$CERTS_DIR/broker.key" 2048 >/dev/null 2>&1
  openssl req -new -key "$CERTS_DIR/broker.key" -subj "/CN=$HOST" \
    -out "$CERTS_DIR/broker.csr"
  openssl x509 -req -in "$CERTS_DIR/broker.csr" -CA "$CERTS_DIR/ca.crt" \
    -CAkey "$CERTS_DIR/ca.key" -CAcreateserial -days 1825 -sha256 \
    -extfile <(printf 'subjectAltName=%s\nbasicConstraints=CA:FALSE\n' "$SAN") \
    -out "$CERTS_DIR/broker.crt"
  rm -f "$CERTS_DIR/broker.csr"
  say "新建 broker 证书（SAN=$SAN，5 年）"
fi

hr "3/5 客户端证书 $DEV（已存在就复用）"
if [ -f "$CERTS_DIR/$DEV.crt" ]; then
  say "复用 $CERTS_DIR/$DEV.crt"
else
  openssl genrsa -out "$CERTS_DIR/$DEV.key" 2048 >/dev/null 2>&1
  openssl req -new -key "$CERTS_DIR/$DEV.key" -subj "/CN=$DEV" -out "$CERTS_DIR/$DEV.csr"
  openssl x509 -req -in "$CERTS_DIR/$DEV.csr" -CA "$CERTS_DIR/ca.crt" \
    -CAkey "$CERTS_DIR/ca.key" -CAcreateserial -days 1825 -sha256 \
    -extfile <(printf 'basicConstraints=CA:FALSE\n') -out "$CERTS_DIR/$DEV.crt"
  rm -f "$CERTS_DIR/$DEV.csr"
  say "新建客户端证书（CN=$DEV，5 年）"
fi
chmod 600 "$CERTS_DIR"/*.key 2>/dev/null || true

hr "4/5 MQTT 账号"
if [ -z "$PASS" ]; then
  if [ -f "$STAGE/$DEV.pass" ]; then
    PASS=$(cat "$STAGE/$DEV.pass")
    say "复用 $STAGE/$DEV.pass"
  else
    PASS=$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-20)
    printf '%s' "$PASS" > "$STAGE/$DEV.pass"
    chmod 600 "$STAGE/$DEV.pass"
    say "生成口令（存 $STAGE/$DEV.pass，600）"
  fi
fi
mosquitto_passwd -b "$PASSWD_FILE" "$DEV" "$PASS"
say "passwd 里已有 user=$DEV"

hr "5/5 ACL 段"
if grep -q "^user $DEV\$" "$ACL_FILE" 2>/dev/null; then
  say "aclfile 里已有 user $DEV，跳过"
else
  cat >> "$ACL_FILE" <<EOF

# ---- $DEV · AO 远端 Agent 端点（1-make-certs.sh 追加）----
user $DEV
topic read  hub/command/$DEV
topic write hub/command/$DEV/ack
topic write hub/device/$DEV/status
EOF
  say "已追加（只碰自己的三个主题，不给 hub/chat/*、hub/alert/*、#）"
fi

cat <<EOF

== 完成。核对一眼再 reload：

  ls -l $CERTS_DIR
  grep -A4 "^user $DEV" $ACL_FILE

  sudo systemctl reload mosquitto && systemctl status mosquitto --no-pager | head -5

== 下一步

  口令在 $STAGE/$DEV.pass（600）。接着跑第 2 步打包：

  sudo bash 2-make-bundle.sh --dev $DEV --url mqtts://$HOST:8883
EOF
