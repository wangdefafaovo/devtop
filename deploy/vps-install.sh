#!/usr/bin/env bash
# vps-install.sh — 公网 VPS / 云主机一键部署
#
# 自动完成：安装 Docker（如缺失）→ 部署 devtop → 放行防火墙 → 输出访问地址
#
# 用法：
#   sudo bash deploy/vps-install.sh                          # HTTP 直连（http://<公网IP>:3000）
#   sudo DOMAIN=dev.example.com bash deploy/vps-install.sh   # 自动 HTTPS（Caddy，推荐）
#
# 前置：
#   - 一台有公网 IP 的 Linux（Ubuntu / Debian / CentOS / Rocky / Alibaba Cloud Linux 等）
#   - 使用 DOMAIN 时需要该域名的 A 记录已解析到本机公网 IP
#   - 云厂商安全组（阿里云/腾讯云控制台）需放行 3000/tcp（HTTP 模式）
#     或 80+443/tcp（DOMAIN 模式）—— 控制台规则脚本无法代开，请手动确认
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

info() { printf '[vps] %s\n' "$*"; }
warn() { printf '[vps] ⚠️  %s\n' "$*" >&2; }
die()  { printf '[vps] ❌ %s\n' "$*" >&2; exit 1; }

# ---------- 1. 权限检查 ----------
if [ "$(id -u)" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1; then
        die "需要 root 权限。请改用: sudo bash deploy/vps-install.sh"
    else
        die "需要 root 权限且未找到 sudo。请以 root 用户运行。"
    fi
fi

# ---------- 2. 安装 Docker ----------
HAS_DOCKER=0
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    HAS_DOCKER=1
    info "Docker 已安装: $(docker --version)"
fi

if [ "$HAS_DOCKER" = "0" ]; then
    info "安装 Docker Engine..."
    if ! command -v curl >/dev/null 2>&1; then
        # 先确保有 curl
        if command -v apt-get >/dev/null 2>&1; then apt-get update -qq && apt-get install -y -qq curl
        elif command -v yum >/dev/null 2>&1; then yum install -y -q curl
        elif command -v dnf >/dev/null 2>&1; then dnf install -y -q curl
        else die "未找到 curl，也无法通过包管理器安装"
        fi
    fi
    # get.docker.com 官方脚本 + Aliyun 源加速（国内直连快很多；海外机器可去掉 --mirror 参数）
    curl -fsSL --connect-timeout 15 https://get.docker.com -o /tmp/get-docker.sh
    sh /tmp/get-docker.sh --mirror Aliyun
    rm -f /tmp/get-docker.sh
    systemctl enable --now docker >/dev/null 2>&1 || service docker start >/dev/null 2>&1 || true
    info "Docker 安装完成"
fi

# ---------- 3. 防火墙放行 ----------
open_ports() {
    local port
    for port in "$@"; do
        if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
            ufw allow "$port" >/dev/null 2>&1 && info "ufw 已放行 ${port}"
        fi
        if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active firewalld >/dev/null 2>&1; then
            firewall-cmd --permanent --add-port="${port}" >/dev/null 2>&1 || true
            firewall-cmd --reload >/dev/null 2>&1 || true
            info "firewalld 已放行 ${port}"
        fi
    done
}

# ---------- 4. 部署 ----------
if [ -n "${DOMAIN:-}" ]; then
    # HTTPS 模式：域名反代
    if command -v ss >/dev/null 2>&1 && ss -tln 2>/dev/null | grep -qE ':(80|443)\s'; then
        warn "检测到 80/443 端口已被占用，Caddy 无法监听。请先释放端口（如已有关闭的站点/反向代理）"
    fi
    info "HTTPS 模式：DOMAIN=${DOMAIN}"
    # 写入 .env（覆盖已有值）
    cd "$REPO_DIR"
    if [ -f .env ]; then
        grep -vE '^(DOMAIN|BIND_ADDR)=' .env > .env.vps.tmp || true
        mv .env.vps.tmp .env
    fi
    printf 'DOMAIN=%s\n' "$DOMAIN" >> .env
    printf 'BIND_ADDR=127.0.0.1\n' >> .env
    chmod 600 .env
    open_ports 80 443
    bash deploy.sh --tls
    info "证书首次签发约需 10-30 秒，之后访问 https://${DOMAIN}"
    warn "请确认云控制台安全组已放行 80/443；3000 端口已仅监听本机（安全）"
    # 证书就绪后可访问
    bash deploy.sh --status
else
    # HTTP 模式：直连公网 IP
    cd "$REPO_DIR"
    open_ports 3000
    bash deploy.sh
    warn "请确认云控制台安全组已放行 3000/tcp，否则公网无法访问"
    warn "HTTP 模式下登录凭据为明文传输。生产使用建议配 DOMAIN 走 HTTPS："
    warn "  sudo DOMAIN=dev.example.com bash deploy/vps-install.sh"
fi

info "完成。后续管理命令（在 ${REPO_DIR} 执行）: bash deploy.sh --status | docker compose ps | docker compose logs -f"