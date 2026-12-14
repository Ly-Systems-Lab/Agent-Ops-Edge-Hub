#!/usr/bin/env bash
# install.sh 的冒烟测试：**不需要手机、不需要 broker**。
#
#   bash integrations/dsh-go/enroll/pi/smoke-test-install.sh
#
# 做法：造一个假包（用真的 adapter/lib/index.js + 一份含 username 的 config.json），
# 用 AO_AUTH_DIR / AO_PLUGIN_DIR 把落点改到临时目录，然后跑模板里的 install.sh，
# 检查四条判据。
#
# ⚠️ 它测的是**脚本逻辑**（路径、备份、幂等、自检），不是「装上之后能不能连 broker」。
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../../../.." && pwd)
ADAPTER=$REPO/integrations/dsh-go/adapter
TPL=$HERE/../templates
T=$HERE/../out/_smoke
DEV=phone-01

rm -rf "$T"
mkdir -p "$T/bundle/adapter/lib" "$T/bundle/certs" "$T/auth" "$T/plugin/node_modules/mqtt"

# 假包：真代码 + 真形状的配置 + 三个空证书文件（内容不参与安装逻辑）
cp -f "$ADAPTER/lib/index.js" "$T/bundle/adapter/lib/"
cp -f "$ADAPTER/package.json" "$T/bundle/adapter/" 2>/dev/null
cp -f "$ADAPTER/cordis.patch.yml" "$T/bundle/adapter/" 2>/dev/null
cat > "$T/bundle/config.json" <<EOF
{ "device_id": "$DEV", "broker": { "url": "mqtts://x:8883", "username": "$DEV", "password": "p" } }
EOF
: > "$T/bundle/certs/ca.crt"
: > "$T/bundle/certs/$DEV.crt"
: > "$T/bundle/certs/$DEV.key"
sed "s/__DEV__/$DEV/g" "$TPL/install.sh" > "$T/bundle/install.sh"

echo "== 第 1 次安装"
AO_AUTH_DIR=$T/auth AO_PLUGIN_DIR=$T/plugin sh "$T/bundle/install.sh"
RC1=$?

echo
echo "== 第 2 次安装（幂等：应当再成功一次，且多一份 .bak）"
AO_AUTH_DIR=$T/auth AO_PLUGIN_DIR=$T/plugin sh "$T/bundle/install.sh" >/dev/null 2>&1
RC2=$?

echo
echo "== 判据"
FAIL=0
chk() { if eval "$2"; then echo "  PASS  $1"; else echo "  FAIL  $1"; FAIL=$((FAIL+1)); fi; }
chk "第一次退出码 0"          "[ $RC1 -eq 0 ]"
chk "第二次退出码 0（幂等）"  "[ $RC2 -eq 0 ]"
chk "代码落到 plugin/lib"     "[ -f $T/plugin/lib/index.js ]"
chk "证书 3 个都落位"         "[ -f $T/auth/ca.crt ] && [ -f $T/auth/$DEV.crt ] && [ -f $T/auth/$DEV.key ]"
chk "config.json 落位"        "[ -f $T/plugin/config.json ]"
chk "旧配置被备份过"          "ls $T/plugin/config.json.bak-* >/dev/null 2>&1"

# 权限只在真的支持 chmod 的文件系统上断言（Git Bash 的 NTFS 挂载报 644 —— 那是平台事实）
PROBE=$T/.probe; : > "$PROBE"; chmod 600 "$PROBE"
if [ "$(stat -c %a "$PROBE" 2>/dev/null || echo 600)" = "600" ]; then
  chk "私钥权限 600"          "[ \"\$(stat -c %a $T/auth/$DEV.key 2>/dev/null)\" = 600 ]"
else
  echo "  SKIP  私钥权限 600（本机文件系统不支持 chmod，只在手机上才有意义）"
fi
rm -f "$PROBE"

echo
if [ $FAIL -eq 0 ]; then echo "== 全过"; else echo "== $FAIL 条没过"; fi
exit $((FAIL > 0))
