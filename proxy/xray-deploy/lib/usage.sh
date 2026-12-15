#!/usr/bin/env bash
# usage.sh — 帮助文本（usage() 函数）
#
# 帮助正文放函数里而非外部 .txt：正文含 ${VERSION}，需 heredoc 运行时展开，
# 直接 cat 文件会把 ${VERSION} 当字面量输出。
usage() {
  cat <<EOF
xray-deploy ${VERSION} — Xray 一键部署/管理（vps-tools 生态）

用法:
  xray-deploy                      交互式管理菜单
  sudo xray-deploy install         首次部署向导（选 Xray 版本 → 选协议 → 参数 → 服务；
                                   版本默认最新，可选最近 10 个版本之一）
  xray-deploy info                 查看节点信息（明文 + 客户端配置片段）
  xray-deploy config show|edit     查看/编辑服务端配置（edit 后自动 -test 校验并重载）
  xray-deploy fallback-test [域名] 测试回落域名握手延迟并排序（无参=本地区候选）
                                   本地区 = 本机所在国家（ipinfo/ip-api 自动识别）；
                                   跨地区要测全部候选时用 --all（121 条/10 地区，约半小时）；
                                   也可 --region <国家码> 指定地区，如 --region DE
                                   判定：TLS1.3 + H2 + X25519 + 非跳转 + 非 CF 前置
                                         （CF 用 cf-ray 头 / 解析 IP ∈ CF 段 / 证书签发者 三路判）
  xray-deploy fallback-cn-test [域名] 回落域名中国方向可达性检测（Globalping 探针；无参=全部 tier4 候选）
                                   需要外网访问 api.globalping.io；只读检测，不改部署状态
                                   **提交前需确认数据出境**（默认拒绝；自动化用 CN_TEST_ASSUME_YES=1）
  xray-deploy reality-check        REALITY 的 SNI（= dest）体检：CF 前置 / TLS1.3+H2 / 证书覆盖 / dest 可达
                                   只读不改配置。dest 套了 CF → 未鉴权流量被转发到 CF 边缘 IP，
                                   本机变成 CF 免费转发器（流量被盗刷 + GFW 回源取证）
                                   不合格时：sudo xray-deploy protocol edit <名称> → 选「改 SNI」
  sudo xray-deploy update-geo [--restart]  更新 geosite/geoip（原子替换：下载异常不覆盖线上文件）
                                   --restart = 更新后 xray -test 校验通过才重启服务（失败回滚）
  sudo xray-deploy geo-timer [install [OnCalendar]|status|remove]
                                  geo 数据每周自动更新（systemd timer，默认每周一 01:00 + ≤6h 抖动）
                                  install 省略表达式即用默认；install 也在首次部署时自动执行
  sudo xray-deploy upgrade [版本]   不带参数=升级到最新（失败自动回滚，含防降级）；
                                   带版本=切换/回退到指定内核版本，允许降级
                                   例: sudo xray-deploy upgrade v26.7.28
  sudo xray-deploy status|restart|uninstall
  sudo xray-deploy protocol add|remove|edit|list   多协议管理（vless-reality / vless-xhttp-reality / vless-xhttp / vless-xhttp3-nginx / hysteria2 / ss2022 / socks5）
  xray-deploy chain show|setup|import|export|test|remove
                                   中转 + 落地（链式代理）管理
  xray-deploy warp setup|show|test|remove
                                   WARP 回国出站（WireGuard）：导入 wgcf-profile.conf 后
                                   回国流量（geosite:cn + geoip:cn）不再 block，改走 WARP
  xray-deploy -v, --version        显示版本号
  xray-deploy -h, --help           显示本帮助

协议说明:
  vless-reality  VLESS-TCP-XTLS-Vision-REALITY（默认，无需证书，回落伪装）
  vless-xhttp-reality
                 VLESS-XHTTP-REALITY（XHTTP + REALITY + XMUX；无需证书，回落伪装）
                 相对 vless-reality 的优势：XHTTP 走 HTTP 语义（REALITY 下 mode=auto → stream-one），
                 配合 XMUX 多路复用降低连接数；适合 REALITY 下需要更好抗封锁/复用场景
                 约束：① 同端口不可再放第二个 REALITY inbound（SO_REUSEPORT 随机分发，实测 30% 串台）
                       ② mihomo 客户端必须带 support-x25519mlkem768: true（脚本生成的片段已含）
  vless-xhttp    VLESS-XHTTP-H2-TLS（真实证书落地，域名需解析到本机；证书可已有路径/acme.sh 自动签发/自签）
                 Xray 26.x 起 h2 transport 迁移至 XHTTP stream-up（HTTP/2）；mihomo 需 v1.19.23+，sing-box 需 extended/lx fork
                 （旧名 vless-h2 兼容，1.3.0 起统一为 vless-xhttp）
  vless-xhttp3-nginx
                 VLESS-XHTTP3-NGINX（HTTP/3 QUIC → nginx → h2c/gRPC over UDS → xray）
                 ⚠️ 需【先装好 nginx】≥1.25.0 且含 --with-http_v3_module（未装则向导直接退出，不代为安装）
                 xray 只监听 Unix socket（/run/xray-deploy/<name>.socket），不监听任何端口
                 TLS/QUIC 与证书全部由 nginx 终结（本工具不管理证书）；端口由 nginx 独占
                 nginx 配置由用户自行编写 —— \`info\` 会打印一份只读参考（含可粘贴的 grpc_pass 行）
                 客户端：mihomo 需 v1.19.23+（alpn: [h3]）；sing-box 上游不支持 XHTTP
  hysteria2      Hysteria2 (hy2)（QUIC/UDP，官方默认端口 443 模拟 HTTP/3；自签证书+客户端证书指纹 pin，无需 CF token）
                 TCP/UDP 端口独立：与 REALITY 的 TCP 443 可共存；UDP 端口被占时向导会提示是否卸载冲突协议
  ss2022         SS2022 (shadowsocks 2022)（TCP+UDP，2022-blake3-aes-256-gcm 等）
                 ⚠️ 定位=【中转机 → 落地机】一跳（境外↔境外）。**不要用于出境段**
                    （SS2022 无 TLS 外观，主动探测特征明显，跨境会被风控；出境请用 REALITY）
                 用于 xray-deploy chain 链路；密钥 32 字节 base64（openssl rand -base64 32）
  socks5         SOCKS5 标准 socks 代理（TCP+UDP，Xray inbound 协议名 socks）
                 兼容 SOCKS4/4a/5 + HTTP；认证方式 password（默认，用户名+密码）或 noauth
                 ⚠️ 无传输加密（Xray 官方：不适宜经公网中传输）→ 仅本机/内网/跳板用途
                    出境段请用 REALITY；本协议不参与 chain 落地

中转 + 落地（链式代理）:
  架构:  客户端 ──[REALITY]──→ 中转机 ──[SS2022]──→ 落地机 ──→ 目标
  落地机: sudo xray-deploy protocol add（选 ss2022）→ xray-deploy chain export
  中转机: xray-deploy chain import   （粘贴落地机 export 的 JSON）
          xray-deploy chain setup    （或手工输入落地参数）
          xray-deploy chain show     （查看拓扑与出口路径）
          xray-deploy chain test     （配置层自检，不发起跨境连接）
          xray-deploy chain remove   （拆链路回单机）
  客户端: 零改动 —— 仍使用中转机的 REALITY 参数

分流模式（哪些流量走落地机；安全底线 block 规则不受影响）:
  sudo xray-deploy chain mode list              查看全部模式
  sudo xray-deploy chain mode all               全部走落地（默认）
  sudo xray-deploy chain mode ai                AI 类走落地（category-ai-!cn + openai）
  sudo xray-deploy chain mode google            Google 走落地
  sudo xray-deploy chain mode youtube           YouTube 走落地
  sudo xray-deploy chain mode ai-google-youtube AI + Google + YouTube 走落地
  sudo xray-deploy chain mode none              全部直出（不用落地）
  sudo xray-deploy chain mode custom:geosite:netflix,geosite:spotify
  xray-deploy chain mode                        查看当前模式
  ⚠️ 底线 block 永远保留：广告 / BT / 私网 / 国内站点（cn）
  ⚠️ 新增 geosite 标签前须 curl 验证存在（MetaCubeX geo/geosite/<tag>.yaml）

WARP 回国出站（WireGuard，1.15.0+）:
  wgcf register && wgcf generate                 在任意机器生成 wgcf-profile.conf
  sudo xray-deploy warp setup                    交互导入：读文件 或 直接粘贴（单独一行 EOF 结束）
  sudo xray-deploy warp setup /root/wgcf-profile.conf
  cat wgcf-profile.conf | sudo xray-deploy warp setup -
  sudo xray-deploy warp setup <路径> --kernel-tun 改用内核 TUN（吞吐更高；LXC/容器里常建不起来）
  sudo xray-deploy warp setup <路径> --ipv6 on   强制保留 IPv6（默认 auto：本机无公网 IPv6 则剔除 v6）
  sudo xray-deploy warp show                     查看（私钥打码，末 4 位）
  sudo xray-deploy warp test [--net]             配置层自检；--net 额外临时探测真实出口（warp=on）
  sudo xray-deploy warp remove                   移除，回国流量回到 blackhole
  sudo xray-deploy warp cleanup                  清理内核 TUN 残留（IPv6 表 ≥10230 的 rule/route）
  说明: 只改 geosite:cn / geoip:cn 的目标出站（block → warp）；广告/BT/私网仍 block
        隧道内目标必须是 IP → 域名由 profile 的 DNS 行（remoteDNS）在隧道内解析
        网络栈默认 gVisor 用户态（noKernelTun: true）：不依赖 CAP_NET_ADMIN / /dev/net/tun，
        也不占内核 IPv6 策略路由表 10230 → LXC/OpenVZ/容器里兼容性最好；要峰值吞吐用 --kernel-tun
        本机无公网 IPv6 → 自动剔除 v6 隧道地址 / ::/0 路由 / v6 DNS（避免 TUN 建 v6 失败）
        判定「本机有公网 IPv6」时排除 Xray 自己的 wg0/wg1（旧 key 的隧道 v6 地址不算本机能力）

客户端兼容性:
  Xray >= v26.9.8 的 REALITY 服务端要求客户端 ClientHello 携带 X25519MLKEM768：
  · mihomo 1.19.30+  → 可用（脚本生成的片段已含 support-x25519mlkem768: true，勿删）
    症状（缺该字段时）：REALITY authentication failed / 服务端 accepted=0
  · sing-box（含最新稳定版 1.14.1）→ ❌ 连不上，且无任何客户端侧开关可解
    症状：reality verification failed（服务端日志只有 forwarded SNI，无鉴权阶段）
    上游 SagerNet/sing-box#4520 未修 → 客户端用 sing-box 请安装时选 v26.7.28 或更早
EOF
}
