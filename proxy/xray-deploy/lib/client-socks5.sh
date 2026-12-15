#!/usr/bin/env bash
# client-socks5.sh — SOCKS5 客户端片段生成（mihomo / sing-box）
#
# 服务端是 Xray `protocol: "socks"` inbound（无传输加密，仅本机/内网/跳板用途）。
# mihomo: type: socks5（Socks5 代理，支持 username/password + udp）
# sing-box: type: socks（字段 server / server_port / version: "5" / username / password）
#
# ⚠️ noauth 部署（auth=noauth）：两边都不写 username/password 字段，
#    否则客户端会尝试用户名密码认证 → 服务端 NO_AUTH 拒绝（或反之）。

# mihomo 片段
# $1=name $2=ip $3=port $4=username $5=password $6=udp(true/false)
gen_client_mihomo_socks5() {
  local name="$1" ip="$2" port="$3" user="$4" pass="$5" udp="$6"
  cat <<EOF
  - name: "xray-${name}"
    type: socks5
    server: ${ip}
    port: ${port}
EOF
  if [[ -n "$user" ]]; then
    cat <<EOF
    username: "${user}"
    password: "${pass}"
EOF
  fi
  [[ "$udp" == "true" ]] && echo "    udp: true"
  return 0
}

# sing-box 片段
# $1=name $2=ip $3=port $4=username $5=password $6=udp(true/false)
# ⚠️ 字段以官方 outbound/socks 文档为准（2026-12-16 核对，sing-box.sagernet.org）：
#    type / server / server_port / version("5") / username / password / network
#    network 取 "tcp"|"udp"（默认两者都开）→ udp=false 时显式写 "tcp"
gen_client_singbox_socks5() {
  local name="$1" ip="$2" port="$3" user="$4" pass="$5" udp="$6"
  jq -n --arg tag "xray-${name}" --arg server "$ip" --argjson port "$port" \
    --arg user "$user" --arg pass "$pass" --argjson udp "$([[ "$udp" == "true" ]] && echo true || echo false)" '
    {
      type: "socks", tag: $tag, server: $server, server_port: $port, version: "5"
    }
    + (if $user != "" then { username: $user, password: $pass } else {} end)
    + (if $udp then {} else { network: "tcp" } end)'
}
