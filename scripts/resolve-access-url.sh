#!/usr/bin/env bash
# resolve-access-url.sh — 探测当前平台对外访问地址
#
# 输出：一行 URL（stdout）。诊断信息走 stderr，可安全地用 $(...) 捕获。
#
# 用法：
#   bash scripts/resolve-access-url.sh           # 端口取自环境/..,默认 3000
#   bash scripts/resolve-access-url.sh 8080      # 显式指定端口
#   PUBLIC_URL=https://x.example.com bash scripts/resolve-access-url.sh
#
# 探测优先级：
#   1. PUBLIC_URL / ACCESS_URL 显式指定（最通用，任何平台可用）
#   2. CloudStudio / WorkBuddy 沙箱（X_IDE_SPACE_KEY）
#   3. GitHub Codespaces
#   4. Gitpod
#   5. Railway / Render / Fly.io / Zeabur / Koyeb 等平台注入变量
#   6. 公网 IP（VPS / 云主机，仅在 BIND_ADDR 非 127.0.0.1 时）
#   7. localhost 兜底
#
# 本脚本兼容 bash 3.2（macOS 自带版本）。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/../.env"

log() { printf '[resolve-url] %s\n' "$*" >&2; }
emit() { printf '%s\n' "$1"; exit 0; }

# ---------- 从 .env 读取单个变量（不覆盖已导出的环境变量）----------
# 输出变量值到 stdout；环境变量优先级高于 .env（与 docker compose 行为一致）
read_env_var() {
    local key="$1" cur val
    cur="$(printenv "$key" 2>/dev/null || true)"
    if [ -n "$cur" ]; then printf '%s\n' "$cur"; return 0; fi
    if [ ! -f "$ENV_FILE" ]; then return 0; fi
    val="$(grep -E "^${key}=" "$ENV_FILE" 2>/dev/null | tail -1 | cut -d= -f2- || true)"
    val="${val%\"}"; val="${val#\"}"
    val="${val%\'}"; val="${val#\'}"
    [ -n "$val" ] && printf '%s\n' "$val"
    return 0
}

PORT="${1:-}"
[ -z "$PORT" ] && PORT="$(read_env_var HTTP_PORT)"
[ -z "$PORT" ] && PORT="3000"

# 确认端口格式合法（防注入到 URL）
case "$PORT" in
    ''|*[!0-9]*) log "非法端口: '$PORT'，回退为 3000"; PORT=3000 ;;
esac

PUBLIC_URL="$(read_env_var PUBLIC_URL)"
BIND_ADDR="$(read_env_var BIND_ADDR)"

# ---------- 1. 显式指定 ----------
if [ -n "$PUBLIC_URL" ]; then
    log "使用 PUBLIC_URL 指定的地址"
    emit "$PUBLIC_URL"
fi
if [ -n "${ACCESS_URL:-}" ]; then
    log "使用 ACCESS_URL 指定的地址"
    emit "$ACCESS_URL"
fi

# ---------- 2. CloudStudio / WorkBuddy 沙箱 ----------
if [ -n "${X_IDE_SPACE_KEY:-}" ]; then
    if [ -n "${X_IDE_PREVIEW_DOMAIN:-}" ]; then
        log "检测到 CloudStudio 沙箱环境"
        emit "https://webview.e2b.${X_IDE_PREVIEW_DOMAIN}/?x-cs-sandbox-id=${X_IDE_SPACE_KEY}&x-cs-sandbox-port=${PORT}"
    fi
    log "检测到 X_IDE_SPACE_KEY 但 X_IDE_PREVIEW_DOMAIN 未设置，无法生成沙箱地址，继续探测..."
fi

# ---------- 3. GitHub Codespaces ----------
if [ "${CODESPACES:-}" = "true" ] && [ -n "${CODESPACE_NAME:-}" ] && [ -n "${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN:-}" ]; then
    log "检测到 GitHub Codespaces 环境"
    emit "https://${CODESPACE_NAME}-${PORT}.${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN}"
fi

# ---------- 4. Gitpod ----------
# 官方推荐用 `gp url <port>` 取地址；环境变量拼接仅作兜底
if [ -n "${GITPOD_WORKSPACE_ID:-}" ]; then
    if command -v gp >/dev/null 2>&1; then
        gitpod_url="$(gp url "$PORT" 2>/dev/null || true)"
        if [ -n "$gitpod_url" ]; then
            log "检测到 Gitpod 环境（gp url）"
            emit "$gitpod_url"
        fi
    fi
    if [ -n "${GITPOD_WORKSPACE_CLUSTER_HOST:-}" ]; then
        log "检测到 Gitpod 环境"
        emit "https://${PORT}-${GITPOD_WORKSPACE_ID}.${GITPOD_WORKSPACE_CLUSTER_HOST}"
    fi
fi
# 备选：从 GITPOD_WORKSPACE_URL 派生（https://xxx.host -> https://PORT-xxx.host）
if [ -n "${GITPOD_WORKSPACE_URL:-}" ]; then
    host="${GITPOD_WORKSPACE_URL#https://}"
    if [ -n "$host" ] && [ "$host" != "$GITPOD_WORKSPACE_URL" ]; then
        log "检测到 Gitpod 环境（从 GITPOD_WORKSPACE_URL 派生）"
        emit "https://${PORT}-${host}"
    fi
fi

# ---------- 5. PaaS 平台注入变量 ----------
if [ -n "${RAILWAY_PUBLIC_DOMAIN:-}" ]; then
    log "检测到 Railway 环境"
    emit "https://${RAILWAY_PUBLIC_DOMAIN}"
fi
if [ -n "${RENDER_EXTERNAL_URL:-}" ]; then
    log "检测到 Render 环境"
    emit "${RENDER_EXTERNAL_URL}"
fi
if [ -n "${FLY_APP_NAME:-}" ]; then
    log "检测到 Fly.io 环境"
    emit "https://${FLY_APP_NAME}.fly.dev"
fi
if [ -n "${ZEABUR_WEB_URL:-}" ]; then
    log "检测到 Zeabur 环境"
    emit "${ZEABUR_WEB_URL}"
fi
if [ -n "${ZEABUR_WEB_DOMAIN:-}" ]; then
    log "检测到 Zeabur 环境（从 ZEABUR_WEB_DOMAIN 派生）"
    emit "https://${ZEABUR_WEB_DOMAIN}"
fi
if [ -n "${KOYEB_PUBLIC_DOMAIN:-}" ]; then
    log "检测到 Koyeb 环境"
    emit "https://${KOYEB_PUBLIC_DOMAIN}"
fi

# ---------- 6. 公网 IP（VPS / 云主机）----------
http_get() {
    # 跨平台取 URL 内容（curl -> wget），$2=超时秒数
    local url="$1" t="${2:-3}"
    if command -v curl >/dev/null 2>&1; then
        curl -fsS --connect-timeout "$t" --max-time "$t" "$url" 2>/dev/null
    elif command -v wget >/dev/null 2>&1; then
        wget -qO- --timeout="$t" "$url" 2>/dev/null
    fi
}

is_public_ip() {
    local ip="$1"
    case "$ip" in
        # IPv4 私有/保留段
        0.*|10.*|127.*|169.254.*|192.0.0.*) return 1 ;;
        100.6[4-9].*|100.[7-9][0-9].*|100.1[0-2][0-9].*) return 1 ;;  # CGNAT 100.64/10
        172.1[6-9].*|172.2[0-9].*|172.3[01].*) return 1 ;;
        192.168.*) return 1 ;;
        198.18.*|198.19.*) return 1 ;;
        # IPv6 回环/链路本地/ULA
        ::1|fe80:*|fe[cd][0-9a-fA-F]:*) return 1 ;;
    esac
    return 0
}

detect_public_ip() {
    local ip svc
    # 优先拿 IPv4：Docker 默认的 0.0.0.0 端口映射只绑定 IPv4，
    # api4.ipify.org 强制返回 A 记录；后续服务作为网络环境回退
    for svc in "https://api4.ipify.org" "https://ifconfig.me/ip" "https://ipinfo.io/ip"; do
        ip="$(http_get "$svc" 3 | tr -d '[:space:]' || true)"
        # 只接受点分十进制或冒号十六进制的合法 IP 形态
        case "$ip" in
            ''|*[!0-9a-fA-F:.]*) continue ;;
        esac
        if is_public_ip "$ip"; then
            printf '%s\n' "$ip"
            return 0
        fi
    done
    return 1
}

if [ "${BIND_ADDR:-}" != "127.0.0.1" ]; then
    public_ip="$(detect_public_ip || true)"
    if [ -n "$public_ip" ]; then
        port_suffix=":${PORT}"
        [ "$PORT" = "80" ] && port_suffix=""
        log "未匹配到已知云平台特征，按公网服务器处理（公网 IP: ${public_ip}）"
        case "$public_ip" in
            # IPv6 字面量在 URL 中必须带方括号
            *:*) emit "http://[${public_ip}]${port_suffix}" ;;
            *)   emit "http://${public_ip}${port_suffix}" ;;
        esac
    fi
fi

# ---------- 7. 兜底 ----------
if [ "${BIND_ADDR:-}" = "127.0.0.1" ]; then
    log "BIND_ADDR=127.0.0.1（仅本机监听）。若无反向代理，请在 .env 设置 PUBLIC_URL 供生成真实访问地址"
fi
log "无法确定公网地址，使用 localhost 兜底"
emit "http://localhost:${PORT}"