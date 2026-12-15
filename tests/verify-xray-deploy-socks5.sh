#!/usr/bin/env bash
# 回归：socks5 协议（2026-12-16 新增）
#
# 分层验证：
#   [A] 静态：触点齐全（对应「新增协议 11 处触点」清单）
#   [B] 配置生成：mock xray → 断言 socks inbound 形态（auth/users/udp/sniffing）
#   [C] 真实 xray -test：二进制在时用真二进制校验生成的 config
#   [D] 客户端片段：mihomo / sing-box 两种认证形态（password / noauth）+ udp 开关
#
# 用法: bash tests/verify-xray-deploy-socks5.sh
# 退出码: 0=全部通过
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="${REPO}/proxy/xray-deploy"
MAIN="${TOOL}/xray-deploy.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

PASS=0; FAIL=0
ck() {  # $1=名称 $2=实际 $3=期望
  if [[ "$2" == "$3" ]]; then printf '  [PASS] %s\n' "$1"; PASS=$((PASS+1))
  else printf '  [FAIL] %s\n         期望: %s\n         实际: %s\n' "$1" "$3" "$2"; FAIL=$((FAIL+1)); fi
}

echo "=== 回归：socks5 协议 ==="
echo

# ---------- A. 触点清单 ----------
echo "[A] 触点完整性"
ck "1) PROTO_REGISTRY 含 socks5" \
  "$(grep -c '"socks5|' "${TOOL}/lib/registry.sh")" "1"
ck "2) protocol_to_inbound 有 socks5 分支" \
  "$(grep -c '^    socks5)$' "${TOOL}/lib/inbound.sh")" "1"
ck "3) proto_wizard_socks5 已定义" \
  "$(grep -c '^proto_wizard_socks5()' "${TOOL}/lib/socks5.sh")" "1"
ck "4) gen_client_mihomo_socks5 已定义" \
  "$(grep -c '^gen_client_mihomo_socks5()' "${TOOL}/lib/client-socks5.sh")" "1"
ck "5) gen_client_singbox_socks5 已定义" \
  "$(grep -c '^gen_client_singbox_socks5()' "${TOOL}/lib/client-socks5.sh")" "1"
ck "6a) mihomo 分发含 socks5" \
  "$(grep -c 'socks5) gen_client_mihomo_socks5' "${TOOL}/lib/client-mihomo.sh")" "1"
ck "6b) singbox 分发含 socks5" \
  "$(grep -c 'socks5) gen_client_singbox_socks5' "${TOOL}/lib/client-singbox.sh")" "1"
ck "7) cmd_install 协议选择含 socks5" \
  "$(grep -c 'socks5)        params=' "${TOOL}/lib/cmd-lifecycle.sh")" "1"
ck "8) proto_add 含 socks5" \
  "$(grep -c 'socks5) params=' "${TOOL}/lib/proto-crud.sh")" "1"
ck "9) proto_list_names 显示 socks5" \
  "$(grep -c 'value.type == "socks5"' "${TOOL}/lib/proto-crud.sh")" "1"
ck "10) cmd_info 显示 socks5（显示+mihomo+singbox 三处分支）" \
  "$(grep -c 'type" == "socks5"' "${TOOL}/lib/cmd-info.sh")" "3"
ck "11) usage 帮助含 socks5" \
  "$(grep -c '^  socks5 ' "${TOOL}/lib/usage.sh")" "1"
ck "12) 入口脚本 source 了 socks5.sh（向导模块，非 client-socks5.sh）" \
  "$(grep -cE '^\. "\$\{LIB_DIR\}/socks5\.sh"$' "$MAIN")" "1"
ck "13) 入口脚本 source client-socks5.sh" \
  "$(grep -c 'client-socks5.sh"$' "$MAIN")" "1"
echo

# ---------- 准备：mock xray + 真 xray ----------
MOCKBIN="$TMP/bin"; mkdir -p "$MOCKBIN"
printf '#!/usr/bin/env bash\n[[ "$1" == version ]] && echo "Xray 0.0.0-mock (mock)"; exit 0\n' > "$MOCKBIN/xray"
chmod +x "$MOCKBIN/xray"

XRAY_BIN="${XRAY_BIN:-}"
if [[ -z "$XRAY_BIN" ]]; then
  for cand in /tmp/hermes-ss2022-e2e/xray "$(command -v xray 2>/dev/null || true)"; do
    [[ -n "$cand" && -x "$cand" ]] && { XRAY_BIN="$cand"; break; }
  done
fi
HAS_XRAY=0; [[ -n "$XRAY_BIN" && -x "$XRAY_BIN" ]] && HAS_XRAY=1

# ---------- 生成器 ----------
GEN="$TMP/gen.sh"
cat > "$GEN" <<'GENPROBE'
set -uo pipefail
src="$1"; state="$2"; out="$3"; xray="$4"
tmp="$(dirname "$src")/.nodisp.$$.sh"
sed '/^# ============ 子命令分发/,$d' "$src" > "$tmp"
source "$tmp"; rm -f "$tmp"
STATE_FILE="$state"; CONFIG_FILE="$out"; BIN_PATH="$xray"
service_restart() { :; }
need_root() { :; }
build_config
GENPROBE

gen() {  # $1=state文件 $2=输出cfg $3=xray二进制
  bash "$GEN" "$MAIN" "$1" "$2" "$3" >/dev/null 2>&1
}

STATE="$TMP/state.json"; CFG="$TMP/cfg.json"
cat > "$STATE" <<'SJ'
{
  "schema_version": 1,
  "server_ip": "203.0.113.10",
  "protocols": [
    { "name": "socks5-01", "type": "socks5", "port": 1080,
      "auth": "password", "username": "socksuser",
      "password": "test-pass-123", "udp": true }
  ]
}
SJ

# ---------- B. 配置生成（mock） ----------
echo "[B] 配置生成 — password 认证 + UDP 开"
gen "$STATE" "$CFG" "$MOCKBIN/xray"
ck "cfg 生成成功" "$([[ -s "$CFG" ]] && echo yes || echo no)" "yes"
ck "inbound protocol=socks" \
  "$(jq -r '.inbounds[0].protocol' "$CFG" 2>/dev/null)" "socks"
ck "inbound listen=0.0.0.0" \
  "$(jq -r '.inbounds[0].listen' "$CFG" 2>/dev/null)" "0.0.0.0"
ck "inbound port=1080" \
  "$(jq -r '.inbounds[0].port' "$CFG" 2>/dev/null)" "1080"
ck "settings.auth=password" \
  "$(jq -r '.inbounds[0].settings.auth' "$CFG" 2>/dev/null)" "password"
ck "settings.users[0].user" \
  "$(jq -r '.inbounds[0].settings.users[0].user' "$CFG" 2>/dev/null)" "socksuser"
ck "settings.users[0].pass" \
  "$(jq -r '.inbounds[0].settings.users[0].pass' "$CFG" 2>/dev/null)" "test-pass-123"
ck "settings.udp=true" \
  "$(jq -r '.inbounds[0].settings.udp' "$CFG" 2>/dev/null)" "true"
ck "sniffing 已启用" \
  "$(jq -r '.inbounds[0].sniffing.enabled' "$CFG" 2>/dev/null)" "true"
echo

# ---------- B2. noauth + udp 关 ----------
echo "[B2] 配置生成 — noauth + UDP 关"
cat > "$STATE" <<'SJ'
{
  "schema_version": 1,
  "server_ip": "203.0.113.10",
  "protocols": [
    { "name": "socks5-02", "type": "socks5", "port": 1081,
      "auth": "noauth", "username": "", "password": "", "udp": false }
  ]
}
SJ
gen "$STATE" "$CFG" "$MOCKBIN/xray"
ck "settings.auth=noauth" \
  "$(jq -r '.inbounds[0].settings.auth' "$CFG" 2>/dev/null)" "noauth"
ck "noauth 不写 users 字段" \
  "$(jq -r '.inbounds[0].settings | has("users")' "$CFG" 2>/dev/null)" "false"
ck "settings.udp=false" \
  "$(jq -r '.inbounds[0].settings.udp' "$CFG" 2>/dev/null)" "false"
echo

# ---------- C. 真实 xray -test ----------
echo "[C] 真实 xray -test"
if [[ "$HAS_XRAY" -eq 1 ]]; then
  # password + udp
  cat > "$STATE" <<'SJ'
{
  "schema_version": 1,
  "server_ip": "203.0.113.10",
  "protocols": [
    { "name": "socks5-01", "type": "socks5", "port": 1080,
      "auth": "password", "username": "socksuser",
      "password": "test-pass-123", "udp": true }
  ]
}
SJ
  gen "$STATE" "$CFG" "$MOCKBIN/xray"
  out="$("$XRAY_BIN" run -test -format=json -config "$CFG" 2>&1 || true)"
  ck "真 xray -test 通过（password+udp）" "$([[ -z "$out" || "$out" == *"Configuration OK"* ]] && echo ok || echo "err: $out")" "ok"
  # noauth
  cat > "$STATE" <<'SJ'
{
  "schema_version": 1,
  "server_ip": "203.0.113.10",
  "protocols": [
    { "name": "socks5-02", "type": "socks5", "port": 1081,
      "auth": "noauth", "username": "", "password": "", "udp": false }
  ]
}
SJ
  gen "$STATE" "$CFG" "$MOCKBIN/xray"
  out="$("$XRAY_BIN" run -test -format=json -config "$CFG" 2>&1 || true)"
  ck "真 xray -test 通过（noauth）" "$([[ -z "$out" || "$out" == *"Configuration OK"* ]] && echo ok || echo "err: $out")" "ok"
else
  echo "  [SKIP] 无真实 xray 二进制（XRAY_BIN 未设置且未探测到）"
fi
echo

# ---------- D. 客户端片段 ----------
echo "[D] 客户端片段"
# source 主脚本静态段 + 调用生成函数
CLI="$TMP/cli.sh"
cat > "$CLI" <<'CLIPROBE'
set -uo pipefail
src="$1"; shift
tmp="$(dirname "$src")/.nodisp.$$.sh"
sed '/^# ============ 子命令分发/,$d' "$src" > "$tmp"
source "$tmp"; rm -f "$tmp"
"$@"
CLIPROBE

mh_pw="$(bash "$CLI" "$MAIN" gen_client_mihomo_socks5 socks5-01 203.0.113.10 1080 socksuser secret true 2>/dev/null)"
ck "mihomo type: socks5" \
  "$(grep -c 'type: socks5' <<<"$mh_pw")" "1"
ck "mihomo 含 username" \
  "$(grep -c 'username: "socksuser"' <<<"$mh_pw")" "1"
ck "mihomo 含 password" \
  "$(grep -c 'password: "secret"' <<<"$mh_pw")" "1"
ck "mihomo udp: true（udp=true）" \
  "$(grep -c '^    udp: true$' <<<"$mh_pw")" "1"

mh_anon="$(bash "$CLI" "$MAIN" gen_client_mihomo_socks5 socks5-02 203.0.113.10 1081 '' '' false 2>/dev/null)"
ck "mihomo noauth 不写 username" \
  "$(grep -c 'username' <<<"$mh_anon")" "0"
ck "mihomo udp=false 不写 udp" \
  "$(grep -c 'udp:' <<<"$mh_anon")" "0"

sb_pw="$(bash "$CLI" "$MAIN" gen_client_singbox_socks5 socks5-01 203.0.113.10 1080 socksuser secret true 2>/dev/null)"
ck "singbox type: socks" \
  "$(jq -r '.type' <<<"$sb_pw" 2>/dev/null)" "socks"
ck "singbox version=5" \
  "$(jq -r '.version' <<<"$sb_pw" 2>/dev/null)" "5"
ck "singbox username" \
  "$(jq -r '.username' <<<"$sb_pw" 2>/dev/null)" "socksuser"
ck "singbox password" \
  "$(jq -r '.password' <<<"$sb_pw" 2>/dev/null)" "secret"
ck "singbox udp=true 不写 network" \
  "$(jq -r 'has("network") | tostring' <<<"$sb_pw" 2>/dev/null)" "false"

sb_anon="$(bash "$CLI" "$MAIN" gen_client_singbox_socks5 socks5-02 203.0.113.10 1081 '' '' false 2>/dev/null)"
ck "singbox noauth 不写 username" \
  "$(jq -r 'has("username") | tostring' <<<"$sb_anon" 2>/dev/null)" "false"
ck "singbox udp=false → network=tcp" \
  "$(jq -r '.network' <<<"$sb_anon" 2>/dev/null)" "tcp"
echo

# ---------- E. 向导函数基本可用 ----------
echo "[E] 向导函数"
ck "gen_socks5_pass 输出 24 字符" \
  "$(bash "$CLI" "$MAIN" gen_socks5_pass 2>/dev/null | tr -d '\n' | wc -c | tr -d ' ')" "24"
ck "gen_socks5_pass 两次不同（随机）" \
  "$(a="$(bash "$CLI" "$MAIN" gen_socks5_pass 2>/dev/null)"; b="$(bash "$CLI" "$MAIN" gen_socks5_pass 2>/dev/null)"; \
     [[ -n "$a" && "$a" != "$b" ]] && echo diff || echo same)" "diff"
echo

echo "==================================="
printf ' PASS=%d FAIL=%d\n' "$PASS" "$FAIL"
echo "==================================="
[[ "$FAIL" -eq 0 ]]
