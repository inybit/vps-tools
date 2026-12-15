#!/usr/bin/env bash
# socks5.sh — SOCKS5 协议向导（Xray `protocol: "socks"` inbound）
#
# 定位：**本机/内网/跳板**用的标准 SOCKS 代理（Xray 同时兼容 SOCKS4/4a/5 + HTTP）。
# ⚠️ 架构约束：socks 协议【无传输加密】——Xray 官方文档明写「不适宜经公网中传输」。
#    出境段（客户端↔中转）必须用 REALITY；socks5 不实现 chain 落地（2026-12-16 用户确认）。
# ⚠️ 认证默认 `password`（用户指定）：`noauth` 仅限回环/内网使用。
#    认证方式选 password 时，发往该入站的 HTTP 请求也会要求同样的账号密码。
#
# 参数（state.json 的 protocols[]）：
#   { name, type:"socks5", port, auth:"password"|"noauth",
#     username, password,  udp:true|false }

# 生成 socks5 密码：随机 24 字符
# ⚠️ 不能用 `openssl rand -base64 18 | tr -d '=+/' | head -c 24`：base64 输出带换行，
#    `tr -d` 里的 `\n` 是字面反斜杠而非换行 → 删不干净 + `head` SIGPIPE(141)，
#    `printf %s "${raw:0:24}"` 在短串下长度还会随换行位置漂移（实测 21~24 不等）。
#    改用 hex：12 字节 → 固定 24 字符，无 `+/=`，粘贴无歧义。
gen_socks5_pass() {
  openssl rand -hex 12
}

proto_wizard_socks5() {  # $1=name → 输出 JSON 参数对象
  local name="$1" port auth username password udp_yn udp=false
  local yn conflict

  read -r -p "端口 [默认 1080]（SOCKS5 无传输加密，仅建议本机/内网/跳板使用）: " port
  port="${port:-1080}"
  [[ "$port" =~ ^[0-9]+$ ]] && [[ "$port" -ge 1 ]] && [[ "$port" -le 65535 ]] || die "无效端口"
  # 已有协议占用同端口（socks 会同时听 TCP+UDP，故两侧都要查）
  conflict="$(jq -r --argjson p "$port" \
    '.protocols[] | select(.port==$p) | .name' "$STATE_FILE" 2>/dev/null | head -1 || true)"
  if [[ -n "$conflict" ]]; then
    log_warn "端口 ${port} 已被协议 ${conflict} 占用"
    read_input "是否卸载协议 ${conflict} 后继续？[y/N]: " yn
    if [[ "${yn,,}" == "y" ]]; then
      state_set --arg n "$conflict" '.protocols = [.protocols[] | select(.name != $n)]'
      rebuild_and_reload
      log_info "已卸载 ${conflict}"
    else
      die "端口 ${port} 冲突，安装取消（可换端口重试）"
    fi
  else
    port_in_use "$port" tcp && die "端口 ${port}/TCP 已被占用"
    port_in_use "$port" udp && die "端口 ${port}/UDP 已被占用"
  fi
  ensure_firewall "$port" tcp
  ensure_firewall "$port" udp

  # 认证方式：默认 password（用户指定 2026-12-16）
  log_info "认证方式:"
  log_info "  1) password — 用户名+密码（推荐，默认）"
  log_info "  2) noauth   — 匿名（仅回环/内网，公网暴露等于开放代理）"
  read -r -p "选择 [1-2，回车默认 1]: " auth
  auth="${auth:-1}"
  case "$auth" in
    1|password)
      auth="password"
      read -r -p "用户名 [默认 socksuser]: " username
      username="${username:-socksuser}"
      [[ "$username" =~ ^[a-zA-Z0-9_-]+$ ]] || die "用户名只允许字母数字_-"
      read -r -p "密码 [回车自动生成 24 字符]: " password
      if [[ -z "$password" ]]; then
        password="$(gen_socks5_pass)"
        log_info "已生成密码: ${password}"
      fi
      ;;
    2|noauth)
      auth="noauth"
      username=""
      password=""
      log_warn "⚠️ noauth = 无认证。若监听公网，任何人都能拿它当代理，请确认这是内网/跳板用途"
      ;;
    *) die "无效选择" ;;
  esac

  read -r -p "开启 UDP（SOCKS5 UDP ASSOCIATE）？[Y/n]: " udp_yn
  [[ "${udp_yn,,}" == "n" ]] || udp=true

  jq -n --arg name "$name" --argjson port "$port" --arg auth "$auth" \
    --arg username "$username" --arg password "$password" --argjson udp "$udp" '
    {
      name: $name, type: "socks5", port: $port, auth: $auth,
      username: $username, password: $password, udp: $udp
    }'
}
